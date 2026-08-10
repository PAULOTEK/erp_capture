# Orquestração dos jobs de dados (Apache Airflow)

O Airflow é o agendador primário do pipeline. Os `CronJob`s do Kubernetes continuam
versionados em `k8s/base/50-pipeline-cronjobs.yaml`, mas com `suspend: true` — são o
fallback caso o Airflow fique indisponível (ver "Fallback" no fim).

## DAGs

| DAG | Agenda | Tarefas | Observações |
| --- | --- | --- | --- |
| `erp_ingestao` | `*/15 * * * *` | `capture` → `transform` | OLTP → bronze → silver → gold |
| `erp_relatorios` | `0 6,19 * * *` | `export --dias 30` | XLSX/CSV em `EXPORT_DIR`; timeout de 30 min |

Ambas com `catchup=False`, `max_active_runs=1` (não sobrepõe execuções), 2 retries com
2 min de intervalo e timezone `America/Sao_Paulo`.

Arquivo: `airflow/dags/erp_dados.py`. Os dois modos de execução são escolhidos por
`ERP_AIRFLOW_EXECUCAO`:

- `local` — `BashOperator` chamando o CLI dentro do próprio container (docker compose);
- `kubernetes` (padrão) — `KubernetesPodOperator`: cada tarefa vira um pod efêmero com a
  imagem `ERP_AIRFLOW_IMAGEM`, ou seja, o Airflow **não** fala com o MariaDB; quem fala é o
  pod da tarefa, que carrega o rótulo `app.kubernetes.io/part-of: erp-pipeline` exigido
  pelas NetworkPolicies.

## Local (docker compose)

```bash
cp .env.example .env         # defina AIRFLOW_PASSWORD e AIRFLOW_UID=$(id -u)
docker compose up -d mariadb airflow
docker compose exec airflow erp-capture migrate
open http://127.0.0.1:8080   # UI publicada só em localhost
```

Execução manual de uma DAG inteira, sem depender do agendamento:

```bash
docker compose exec airflow airflow dags test erp_ingestao 2026-08-09
docker compose exec airflow airflow dags test erp_relatorios 2026-08-09
```

`AIRFLOW_UID` faz o container rodar com o uid do host para que `./exports` continue
legível fora do container. A metadb local é um SQLite em `/opt/airflow/estado` (volume
próprio: um volume montado em `/opt/airflow` esconderia as DAGs assadas na imagem).

## Kubernetes on-prem

Manifests em `k8s/base/70-airflow.yaml`:

- `airflow-metadb`: PostgreSQL 16 dedicado (nunca o MariaDB operacional);
- `airflow-db-migrate`: Job de `airflow db migrate`;
- `airflow-scheduler` e `airflow-webserver` com `LocalExecutor` — como as tarefas já viram
  pods via `KubernetesPodOperator`, o `KubernetesExecutor` só acrescentaria um pod worker
  intermediário para criar outro pod;
- `ServiceAccount airflow` + Role restrita a `pods`, `pods/log` e `pods/exec` no namespace
  `erp` (criar, ver, apagar) — nada de cluster-wide.

As DAGs são assadas na imagem do Airflow (`docker/airflow/Dockerfile`), não montadas por
ConfigMap: publique-a como `registry.interno.local/erp/airflow:2.10.5`.

```bash
docker build -f docker/airflow/Dockerfile -t registry.interno.local/erp/airflow:2.10.5 .
docker push registry.interno.local/erp/airflow:2.10.5
kubectl apply -k k8s/base
kubectl -n erp logs job/airflow-db-migrate
```

### Secrets necessários (criados pelo operador, fora do Git)

```bash
kubectl -n erp create secret generic airflow-metadb-credenciais \
  --from-literal=usuario=airflow --from-literal=senha='...'
kubectl -n erp create secret generic airflow-webserver-credenciais \
  --from-literal=secret-key="$(openssl rand -hex 32)" \
  --from-literal=usuario=admin --from-literal=senha='...'
kubectl -n erp create secret tls airflow-tls --cert=airflow.crt --key=airflow.key
# já existentes para o pipeline:
kubectl -n erp create secret generic erp-capture-credenciais   --from-literal=usuario=erp_capture   --from-literal=senha='...'
kubectl -n erp create secret generic erp-transform-credenciais --from-literal=usuario=erp_transform --from-literal=senha='...'
```

### Acesso à UI

Só pelo Ingress TLS `airflow.interno.local`, com
`whitelist-source-range: 10.20.30.0/28` (rede administrativa). Não há NodePort nem
LoadBalancer. Ajuste o CIDR ao seu ambiente antes de aplicar.

### Egress do Airflow

A NetworkPolicy `18-egress-airflow` libera apenas DNS, o PostgreSQL da metadb e a API do
Kubernetes. **O endereço `10.20.10.10/32:6443` é um placeholder** — troque pelo IP real do
control plane, senão o `KubernetesPodOperator` não cria pods.

## Operação

| Situação | Comando |
| --- | --- |
| Rodar agora | `kubectl -n erp exec deploy/airflow-scheduler -- airflow dags trigger erp_ingestao` |
| Reprocessar período | `airflow dags backfill erp_ingestao -s 2026-08-01 -e 2026-08-07` |
| Recarga histórica do gold | rode `transform` com `GOLD_REPROCESS_DAYS=3650` (fora da DAG) |
| Ver log de uma tarefa | `airflow tasks logs erp_ingestao transform <run_id>` |
| Pausar a ingestão | `airflow dags pause erp_ingestao` |

Retentativa: as tarefas são idempotentes (captura por watermark e marts reagregados por
janela), então repetir uma execução falha é seguro — não gera duplicidade.

## Fallback

Se o Airflow ficar indisponível, reative os CronJobs:

```bash
kubectl -n erp patch cronjob erp-capture   -p '{"spec":{"suspend":false}}'
kubectl -n erp patch cronjob erp-transform -p '{"spec":{"suspend":false}}'
kubectl -n erp patch cronjob erp-export    -p '{"spec":{"suspend":false}}'
```

Ao voltar o Airflow, suspenda-os de novo (`suspend:true`) para não duplicar execução —
não há dano de dados, mas há disputa pelo lock em `erp_bronze._execucao_lock`.
