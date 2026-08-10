"""Checagens estáticas das DAGs.

O Airflow não é dependência do pipeline (ele roda em outra imagem), então aqui a
verificação é feita sobre a AST: garante que os DAGs existem, têm agenda, não fazem
catchup e mantêm a ordem `capture -> transform`.
"""

import ast
from pathlib import Path

DAG_ARQUIVO = Path(__file__).resolve().parents[1] / "airflow" / "dags" / "erp_dados.py"
ARVORE = ast.parse(DAG_ARQUIVO.read_text(encoding="utf-8"))


def _chamadas_dag() -> list[ast.Call]:
    return [
        no
        for no in ast.walk(ARVORE)
        if isinstance(no, ast.Call)
        and isinstance(no.func, ast.Name)
        and no.func.id == "DAG"
        or isinstance(no, ast.Call)
        and isinstance(no.func, ast.Attribute)
        and no.func.attr == "DAG"
    ]


def _argumentos(chamada: ast.Call) -> dict[str, ast.expr]:
    return {palavra.arg: palavra.value for palavra in chamada.keywords if palavra.arg}


def test_dags_tem_id_agenda_e_sem_catchup():
    chamadas = _chamadas_dag()
    assert len(chamadas) == 2, "esperados os DAGs de ingestão e de relatórios"
    ids = set()
    for chamada in chamadas:
        argumentos = _argumentos(chamada)
        for obrigatorio in ("dag_id", "schedule", "start_date", "catchup", "max_active_runs"):
            assert obrigatorio in argumentos, obrigatorio
        assert argumentos["catchup"].value is False
        ids.add(argumentos["dag_id"].value)
    assert ids == {"erp_ingestao", "erp_relatorios"}


def test_ingestao_roda_capture_antes_de_transform():
    codigo = DAG_ARQUIVO.read_text(encoding="utf-8")
    assert "captura >> transformacao" in codigo
    assert codigo.index('tarefa("capture"') < codigo.index('tarefa("transform"')


def test_tarefa_usa_o_rotulo_liberado_pela_networkpolicy():
    # Sem `part-of: erp-pipeline` o pod da tarefa não alcança o MariaDB (default-deny).
    codigo = DAG_ARQUIVO.read_text(encoding="utf-8")
    assert '"app.kubernetes.io/part-of": "erp-pipeline"' in codigo
    assert "erp-capture-credenciais" in codigo
    assert "erp-transform-credenciais" in codigo


def test_cronjobs_do_pipeline_ficam_suspensos_em_favor_do_airflow():
    manifesto = (
        Path(__file__).resolve().parents[1] / "k8s" / "base" / "50-pipeline-cronjobs.yaml"
    ).read_text(encoding="utf-8")
    assert manifesto.count("suspend: true") == manifesto.count("schedule:")
