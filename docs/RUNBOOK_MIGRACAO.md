# Runbook — migração do servidor físico para Kubernetes on-prem

## 0. Pré-requisitos

- Cluster on-prem com CNI que suporte NetworkPolicy (Calico/Cilium), StorageClass com
  `ReadWriteOnce` para o banco e `ReadWriteMany` (NFS) para uploads/exports.
- Imagem do ERP construída e publicada no registry interno.
- Regras de firewall da matriz em `docs/SEGURANCA_REDE.md` já aplicadas e testadas.
- Backup full validado do servidor físico (restauração testada em ambiente de homologação).

## 1. Inventário do servidor físico (D-15)

```bash
# versões e serviços
mysql --version; systemctl list-units --type=service --state=running
# tamanho do banco por tabela
mysql -e "SELECT table_schema, ROUND(SUM(data_length+index_length)/1024/1024) mb
          FROM information_schema.tables GROUP BY 1 ORDER BY 2 DESC;"
# jobs de cron que precisam virar CronJob
crontab -l; ls -l /etc/cron.d/
# diretórios de dados fora do banco
du -sh /var/lib/erp/* /opt/erp/*
```

Saída vira o inventário anexado ao plano de mudança: schemas, jobs, integrações, portas em uso.

## 2. Ambiente paralelo (D-10)

1. `kubectl apply -k k8s/base` com `replicas: 1` e Ingress apontando para hostname de homologação.
2. Restaurar dump completo no MariaDB do cluster.
3. Aplicar `sql/` (camadas analíticas) e rodar o pipeline completo.
4. Validar: login no ERP, emissão de nota em ambiente de teste, fechamento de caixa,
   relatórios comparados 1:1 com o servidor físico.

## 3. Carga inicial e replicação (D-3)

```bash
# dump consistente, sem travar a operação
mariabackup --backup --target-dir=/backup/full --user=backup --password=***
mariabackup --prepare --target-dir=/backup/full

# restore no pod do MariaDB
kubectl -n erp exec -i mariadb-0 -- mbstream -x -C /var/lib/mysql < full.mbstream

# replicação do físico (master) para o pod (replica) para reduzir a janela de cutover
CHANGE MASTER TO MASTER_HOST='<ip-fisico>', MASTER_USER='repl',
  MASTER_USE_GTID=slave_pos, MASTER_SSL=1;
START SLAVE;  -- acompanhar Seconds_Behind_Master até 0
```

Carga histórica das camadas analíticas — a rotina normal só reagrega gold nos últimos
`GOLD_REPROCESS_DAYS` (7) dias, então o histórico precisa de uma execução única com a janela
aberta:

Os `CronJob`s ficam suspensos (o Airflow é o agendador; ver `docs/AIRFLOW.md`), mas servem
de molde para os jobs únicos da carga:

```bash
kubectl -n erp create job --from=cronjob/erp-capture   carga-inicial-capture
kubectl -n erp create job --from=cronjob/erp-transform carga-inicial-transform \
  --dry-run=client -o yaml \
  | yq '.spec.template.spec.containers[0].env += [{"name":"GOLD_REPROCESS_DAYS","value":"3650"}]' \
  | kubectl apply -f -
```

## 4. Cutover (janela ~30 min)

| # | Passo | Comando/verificação | Rollback |
| --- | --- | --- | --- |
| 1 | Avisar lojas e bloquear novos logins no ERP físico | banner + `iptables` na 443 do físico | remover bloqueio |
| 2 | Esperar drenar sessões e conferir `Seconds_Behind_Master=0` | `SHOW SLAVE STATUS\G` | — |
| 3 | Parar o serviço do ERP físico | `systemctl stop erp` | `systemctl start erp` |
| 4 | `STOP SLAVE; RESET SLAVE ALL;` no pod, promovendo o banco do cluster | `SHOW SLAVE STATUS` vazio | reconfigurar replicação invertida |
| 5 | Escalar o ERP no cluster | `kubectl -n erp scale deploy/erp --replicas=3` | `--replicas=0` |
| 6 | Apontar o DNS/VIP do ERP para o Ingress | `dig erp.empresa.local` | voltar DNS para o físico |
| 7 | Smoke test | login, venda, estoque, pagamento, NF, relatório | passos 3/6 invertidos |
| 8 | Despausar as DAGs no Airflow | `airflow dags unpause erp_ingestao && airflow dags unpause erp_relatorios` | `airflow dags pause ...` |
| 9 | Monitorar 2 h | erros HTTP 5xx, latência, `_execucao_log` | — |

Critérios de rollback: erro funcional bloqueante, perda de dados detectada por conferência
de totais, ou latência acima de 2x a do servidor físico após 30 min.

## 5. Conferência de integridade (pós-cutover)

```sql
-- totais por dia devem coincidir com o servidor físico congelado
SELECT DATE(criado_em) d, COUNT(*), SUM(valor_total) FROM erp.venda
WHERE criado_em >= CURDATE() - INTERVAL 30 DAY GROUP BY 1 ORDER BY 1;

-- bronze não pode estar atrasado
SELECT tabela, watermark, TIMESTAMPDIFF(MINUTE, watermark, NOW()) atraso_min
FROM erp_bronze._captura_controle ORDER BY atraso_min DESC;

-- nenhuma execução com falha nas últimas 24 h
SELECT * FROM erp_bronze._execucao_log
WHERE status <> 'SUCESSO' AND iniciado_em >= NOW() - INTERVAL 1 DAY;
```

## 6. Descomissionamento (D+15)

Só após 15 dias sem incidente: manter o servidor físico desligado (não formatado) por mais
60 dias, com o último backup arquivado e a documentação de acesso preservada.

## 7. Restauração (teste trimestral)

```bash
kubectl -n erp scale sts/mariadb --replicas=0
# restaurar full + incrementais no PVC e subir de novo
kubectl -n erp scale sts/mariadb --replicas=1
# validar contagem de linhas das tabelas críticas e rodar o pipeline
```
