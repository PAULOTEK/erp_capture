# Imagem do orquestrador: Airflow oficial + DAGs versionadas + CLI do pipeline.
# Em produção (KubernetesPodOperator) o CLI nem é usado aqui — cada tarefa roda em pod
# próprio com a imagem erp-capture; ele fica instalado para o modo `local` do compose.
FROM apache/airflow:2.10.5-python3.12

COPY --chown=airflow:root airflow/dags /opt/airflow/dags

# Diretório do estado local (sqlite do compose): criado com dono airflow para que o
# volume nomeado herde a permissão e o uid 50000 consiga escrever.
USER root
RUN install -d -o airflow -g root -m 0775 /opt/airflow/estado /opt/airflow/exports
USER airflow

COPY --chown=airflow:root pyproject.toml README.md /opt/erp_capture/
COPY --chown=airflow:root src /opt/erp_capture/src
COPY --chown=airflow:root sql /opt/erp_capture/sql

RUN pip install --no-cache-dir /opt/erp_capture

ENV SQL_DIR=/opt/erp_capture/sql \
    SQL_TRANSFORM_DIR=/opt/erp_capture/sql/transform \
    AIRFLOW__CORE__DAGS_FOLDER=/opt/airflow/dags \
    AIRFLOW__CORE__LOAD_EXAMPLES=False
