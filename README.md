# erp_capture

Migração do ERP de servidor físico para containers (Docker / Kubernetes on-premises) com
hardening de rede/firewall, mais a plataforma de dados que captura no MariaDB as operações
de vendas, estoque, lojas, pagamentos, financeiro, logística e notas fiscais, entrega
relatórios em Excel/CSV para gerência e diretoria e expõe camadas prontas para BI e
marketplace.

Tudo roda on-premises: nenhum componente depende de serviço em nuvem.

## Componentes

| Caminho | O que é |
| --- | --- |
| `docker/` | Imagens do ERP e do pipeline, `docker-compose.yml` para ambiente de testes/staging |
| `k8s/` | Manifests de produção on-prem (namespaces, StatefulSet MariaDB, Deployment ERP, NetworkPolicies default-deny, Ingress TLS, Airflow, CronJobs de fallback) |
| `airflow/dags/` | DAGs de orquestração dos jobs de dados (`erp_ingestao`, `erp_relatorios`) |
| `sql/` | DDL: OLTP do ERP, camadas `erp_bronze` / `erp_silver` / `erp_gold`, views de marketplace/BI |
| `src/erp_capture/` | Pipeline Python: captura incremental (CDC por watermark/binlog), transformações e exports |
| `docs/` | Arquitetura, matriz de portas/firewall, runbook de migração e cutover |
| `tests/` | Testes unitários das transformações e do gerador de exports |

## Fluxo de dados

```
ERP (app em container) --escreve--> MariaDB OLTP  (erp)
                                        |
                     captura incremental (watermark updated_at + binlog opcional)
                                        v
                                  erp_bronze  (append-only, imutável, com _ingest_ts)
                                        |
                        dedup + tipagem + regras de negócio
                                        v
                                  erp_silver  (fatos e dimensões conformados)
                                        |
                                  agregações
                                        v
                                   erp_gold   (marts: vendas, estoque, financeiro, logística, fiscal)
                                     /     \
                        exports XLSX/CSV     views erp_bi_* / erp_marketplace_*
                        (gerência/diretoria)  (Power BI / Metabase / marketplace)
```

## Uso rápido (ambiente local/staging)

```bash
cp .env.example .env          # ajuste as senhas antes de subir
make up                       # sobe mariadb + erp + pipeline
make migrate                  # aplica os DDLs de sql/ na ordem
make seed                     # dados sintéticos para validar o fluxo ponta a ponta
make pipeline                 # bronze -> silver -> gold
make export                   # gera XLSX/CSV em ./exports
docker compose up -d airflow  # orquestrador em http://127.0.0.1:8080
make down
```

## Produção (Kubernetes on-prem)

```bash
kubectl apply -k k8s/base
kubectl -n erp get pods,netpol,ingress
```

Antes de aplicar, leia `docs/SEGURANCA_REDE.md` (matriz de portas liberadas no firewall) e
`docs/RUNBOOK_MIGRACAO.md` (dump/restore do servidor físico, janela de cutover e rollback).

## Documentação

- [docs/ARQUITETURA.md](docs/ARQUITETURA.md) — arquitetura de aplicação e de dados
- [docs/SEGURANCA_REDE.md](docs/SEGURANCA_REDE.md) — portas, firewall, NetworkPolicies, TLS, segredos
- [docs/RUNBOOK_MIGRACAO.md](docs/RUNBOOK_MIGRACAO.md) — migração do servidor físico e cutover
- [docs/MODELO_DADOS.md](docs/MODELO_DADOS.md) — dicionário das tabelas OLTP e das camadas
- [docs/RELATORIOS.md](docs/RELATORIOS.md) — relatórios de gerência/diretoria e camada de BI
- [docs/AIRFLOW.md](docs/AIRFLOW.md) — orquestração dos jobs de dados, DAGs, secrets e fallback
