"""Orquestração dos jobs de dados do ERP no Airflow.

Substitui os CronJobs do Kubernetes (que ficam suspensos) por DAGs com dependência
explícita, retry, SLA e backfill: `capture -> transform -> export` deixa de ser
"três relógios independentes" e passa a ser um fluxo com ordem garantida.

Em produção cada tarefa vira um pod efêmero com a imagem do pipeline
(`KubernetesPodOperator`); em dev, dentro do compose, o mesmo comando roda no próprio
container do Airflow (`BashOperator`). O modo é escolhido por `ERP_AIRFLOW_EXECUCAO`.
"""

from __future__ import annotations

import os
from datetime import datetime, timedelta
from typing import Any

from airflow import DAG
from airflow.operators.bash import BashOperator

FUSO = "America/Sao_Paulo"
MODO = os.getenv("ERP_AIRFLOW_EXECUCAO", "kubernetes").lower()
IMAGEM = os.getenv("ERP_AIRFLOW_IMAGEM", "registry.interno.local/erp/erp-capture:0.1.0")
NAMESPACE = os.getenv("ERP_AIRFLOW_NAMESPACE", "erp")

PADROES: dict[str, Any] = {
    "owner": "dados",
    "retries": 2,
    "retry_delay": timedelta(minutes=2),
    "depends_on_past": False,
    "email_on_failure": False,
}


def tarefa(nome: str, argumentos: list[str], segredo: str, **kwargs: Any) -> Any:
    """Uma tarefa = uma execução do CLI `erp-capture`, com as credenciais do seu papel."""
    if MODO == "local":
        return BashOperator(
            task_id=nome,
            bash_command="erp-capture " + " ".join(argumentos),
            **kwargs,
        )

    from airflow.providers.cncf.kubernetes.operators.pod import KubernetesPodOperator
    from kubernetes.client import models as k8s

    return KubernetesPodOperator(
        task_id=nome,
        name=f"erp-{nome}",
        namespace=NAMESPACE,
        image=IMAGEM,
        arguments=argumentos,
        service_account_name="erp-pipeline",
        # O rótulo é o que as NetworkPolicies usam para liberar o acesso ao MariaDB.
        labels={"app.kubernetes.io/part-of": "erp-pipeline", "app.kubernetes.io/name": nome},
        env_from=[
            k8s.V1EnvFromSource(config_map_ref=k8s.V1ConfigMapEnvSource(name="erp-pipeline-config"))
        ],
        env_vars=[
            k8s.V1EnvVar(
                name=chave,
                value_from=k8s.V1EnvVarSource(
                    secret_key_ref=k8s.V1SecretKeySelector(name=segredo, key=chave)
                ),
            )
            for chave in ("DB_USER", "DB_PASSWORD")
        ],
        container_security_context={
            "allowPrivilegeEscalation": False,
            "readOnlyRootFilesystem": True,
            "runAsNonRoot": True,
            "runAsUser": 10001,
            "capabilities": {"drop": ["ALL"]},
        },
        security_context={"runAsNonRoot": True, "runAsUser": 10001, "fsGroup": 10001},
        is_delete_operator_pod=True,
        get_logs=True,
        **kwargs,
    )


with DAG(
    dag_id="erp_ingestao",
    description="OLTP -> bronze -> silver -> gold",
    schedule="*/15 * * * *",
    start_date=datetime(2026, 1, 1),
    catchup=False,
    max_active_runs=1,
    default_args=PADROES,
    tags=["erp", "medallion"],
) as dag_ingestao:
    captura = tarefa("capture", ["capture"], "erp-capture-credenciais")
    transformacao = tarefa("transform", ["transform"], "erp-transform-credenciais")
    captura >> transformacao


with DAG(
    dag_id="erp_relatorios",
    description="XLSX/CSV para gerência e diretoria",
    # 06:00 antes do início do dia e 19:00 após o fechamento das lojas.
    schedule="0 6,19 * * *",
    start_date=datetime(2026, 1, 1),
    catchup=False,
    max_active_runs=1,
    default_args=PADROES,
    tags=["erp", "relatorios"],
) as dag_relatorios:
    tarefa(
        "export",
        ["export", "--dias", "30"],
        "erp-transform-credenciais",
        execution_timeout=timedelta(minutes=30),
    )
