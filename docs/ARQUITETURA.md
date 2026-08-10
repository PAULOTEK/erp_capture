# Arquitetura

## 1. Visão geral

Dois planos independentes no mesmo cluster on-prem. Ambos vivem no namespace `erp`; o
isolamento é feito por NetworkPolicy sobre os rótulos dos pods (`app.kubernetes.io/name=erp-app`,
`app.kubernetes.io/name=mariadb`, `app.kubernetes.io/part-of=erp-pipeline`), o que mantém o
MariaDB alcançável por ClusterIP sem abrir tráfego entre namespaces:

- **Plano transacional**: aplicação do ERP + MariaDB OLTP. Único plano exposto a
  usuários, via Ingress TLS.
- **Plano analítico**: pipeline de captura/transformação, camadas
  bronze/silver/gold e geração de relatórios. Não é exposto a usuários; só o BI lê, por
  uma conta somente-leitura.

```
                    Internet / WAN                       LAN corporativa
                          |                                    |
                     [ Firewall perimetral ]            [ Firewall interno ]
                          | 443                                | 443
                    +-----v------------------------------------v-----+
                    |            Ingress NGINX (TLS 1.2+)            |
                    +--------------------+---------------------------+
                                         | 8080 (ClusterIP)
                              +----------v----------+
        ns: erp (tudo)        |   Deployment erp    |  (3 réplicas, HPA)
                              +----------+----------+
                                         | 3306 (somente do pod do ERP)
                              +----------v----------+
                              | StatefulSet mariadb |  PVC em storage local/NFS
                              |   (OLTP: erp)       |  binlog ROW ligado
                              +----------+----------+
                                         | 3306 (somente do pipeline, usuário replicador)
        pipeline              +----------v-------------------------+
     (pods efêmeros criados   | capture  (bronze)                  |
      pelo Airflow)           | transform (silver -> gold)         |
                              | export   (XLSX/CSV)                |
                              +----------+-------------------------+
                                         | 3306 (leitura das views erp_bi_*)
                                   [ BI / Marketplace ]
```

## 2. Migração da aplicação: físico -> container

| Aspecto no servidor físico | Como fica em container |
| --- | --- |
| Binários/app instalados no SO | Imagem imutável versionada (`docker/Dockerfile.erp`), tag = release |
| Configuração em arquivos no disco | ConfigMap + Secret montados; nada de config dentro da imagem |
| Uploads/anexos em disco local | PVC `erp-uploads` (RWX, NFS) montado em `/var/lib/erp/uploads` |
| MariaDB instalado no mesmo host | StatefulSet dedicado com PVC próprio e recursos garantidos |
| Cron do SO | DAG do Airflow (`CronJob` do Kubernetes suspenso, como fallback) |
| Logs em `/var/log` | stdout/stderr, coletados pelo agente de log do cluster |
| Restart manual | `livenessProbe`/`readinessProbe` + `RollingUpdate` com `maxUnavailable: 0` |

Regras de imagem: usuário não-root (UID 10001), filesystem raiz somente leitura,
`allowPrivilegeEscalation: false`, todas as capabilities dropadas, `seccompProfile: RuntimeDefault`.

## 3. Arquitetura de dados (medalhão em MariaDB)

Quatro schemas no mesmo servidor MariaDB (ou em uma segunda instância analítica quando o
volume exigir; o pipeline só depende da string de conexão):

- **`erp`** — OLTP escrito pelo ERP. Toda tabela transacional tem `criado_em`,
  `atualizado_em` (ON UPDATE CURRENT_TIMESTAMP) e chave natural, o que viabiliza captura
  incremental sem gatilhos.
- **`erp_bronze`** — cópia append-only do OLTP, sem regra de negócio. Colunas de controle:
  `_ingest_ts`, `_ingest_batch_id`, `_op` (`I`/`U`/`D`), `_row_hash` (SHA-256 do payload).
  Nada é atualizado nem apagado: o histórico completo de mudanças fica aqui.
- **`erp_silver`** — versão limpa e conformada: dedup por `_row_hash`, tipos corrigidos,
  `NULL`s tratados, dimensões (`dim_loja`, `dim_produto`, `dim_cliente`, `dim_calendario`)
  e fatos (`fato_venda_item`, `fato_estoque_mov`, `fato_pagamento`, `fato_titulo_financeiro`,
  `fato_expedicao`, `fato_nota_fiscal`).
- **`erp_gold`** — marts agregados por dia/loja/produto, prontos para consumo, mais as views
  `erp_bi_*` (BI) e `erp_marketplace_*` (catálogo/preço/estoque publicável).

### Estratégia de captura

1. **Watermark (padrão)**: por tabela, guarda-se em `erp_bronze._captura_controle` o maior
   `atualizado_em` já lido. Cada execução lê `WHERE atualizado_em > watermark` em páginas de
   N mil linhas. Idempotente: reprocessar o mesmo intervalo não duplica em silver porque a
   dedup usa `_row_hash`.
2. **Binlog ROW (opcional, para near-real-time)**: mesmo destino bronze, incluindo deletes
   (`_op='D'`), lendo o binlog com um usuário que só tem `REPLICATION SLAVE, REPLICATION CLIENT`.
   Ligado por `CAPTURE_MODE=binlog`.

Deletes no modo watermark são capturados por *soft delete* (`deletado_em`) no OLTP — o ERP
não deve remover linhas fisicamente em tabelas transacionais.

### Granularidade dos fatos

| Fato | Grão | Origem |
| --- | --- | --- |
| `fato_venda_item` | item de venda | `erp.venda` + `erp.venda_item` |
| `fato_estoque_mov` | movimento (entrada/saída/transferência/ajuste) | `erp.estoque_movimento` |
| `fato_pagamento` | pagamento/parcela recebida ou paga | `erp.pagamento` |
| `fato_titulo_financeiro` | título a receber/pagar | `erp.titulo_financeiro` |
| `fato_expedicao` | expedição/entrega logística | `erp.expedicao` |
| `fato_nota_fiscal` | nota fiscal emitida | `erp.nota_fiscal` |

## 4. Orquestração

Apache Airflow on-prem é o agendador primário (`docs/AIRFLOW.md`). Cada tarefa vira um pod
efêmero via `KubernetesPodOperator`, então o Airflow não toca no MariaDB — quem toca é o
pod da tarefa. Além disso as execuções são protegidas por *lock* em
`erp_bronze._execucao_lock`, o que evita concorrência mesmo com atraso.

| DAG / tarefa | Frequência | Ação |
| --- | --- | --- |
| `erp_ingestao` / `capture` | a cada 15 min | OLTP -> bronze |
| `erp_ingestao` / `transform` | após `capture` | bronze -> silver -> gold |
| `erp_relatorios` / `export` | 06:00 e 19:00 | gold -> XLSX/CSV em PVC/compartilhamento |

Os `CronJob`s equivalentes seguem versionados com `suspend: true`: são o fallback para
indisponibilidade do Airflow.

Cada execução registra linha em `erp_bronze._execucao_log` (job, início, fim, linhas lidas,
linhas gravadas, status, erro), o que dá rastreabilidade e alimenta o painel de saúde.

## 5. Backup e retenção

- MariaDB: `mariabackup` full diário + incremental de hora em hora no PVC de backup, com
  cópia para o storage de backup corporativo; binlog retido 7 dias (permite PITR).
- Bronze: retenção de 24 meses particionada por mês; silver/gold são reconstruíveis a
  partir de bronze, então não precisam de backup próprio.
- Restauração é testada trimestralmente (procedimento em `docs/RUNBOOK_MIGRACAO.md`).
