"""Transformações bronze -> silver -> gold.

A lógica de conjunto fica em `sql/transform/**`, executada dentro do banco: mover milhões
de linhas para o Python só para reagregá-las seria mais lento e mais frágil. Este módulo
cuida da ordem, dos parâmetros incrementais, do lock e do log.
"""

from __future__ import annotations

import logging
import os
from datetime import date, datetime, timedelta
from pathlib import Path

import pymysql

from erp_capture.config import SCHEMA_BRONZE, Config
from erp_capture.db import (
    adquirir_lock,
    conectar,
    consultar,
    executar,
    finalizar_log,
    iniciar_log,
    liberar_lock,
    novo_batch_id,
)
from erp_capture.migracao import dividir_comandos

logger = logging.getLogger(__name__)

# Em container os SQLs são montados em /opt/erp_capture/sql; em dev, ficam no repositório.
RAIZ_SQL = Path(
    os.getenv("SQL_TRANSFORM_DIR") or Path(__file__).resolve().parents[2] / "sql" / "transform"
)
EPOCA = datetime(1970, 1, 1)
CONTROLE_SILVER = "_transform_silver"


def _scripts(camada: str) -> list[Path]:
    diretorio = RAIZ_SQL / camada
    if not diretorio.is_dir():
        raise FileNotFoundError(f"diretório de transformações não encontrado: {diretorio}")
    return sorted(diretorio.glob("*.sql"))


def _marca_silver(conexao: pymysql.connections.Connection) -> datetime:
    """Até onde silver já consumiu bronze (`_ingest_ts`)."""
    linhas = consultar(
        conexao,
        f"SELECT watermark FROM {SCHEMA_BRONZE}._captura_controle WHERE tabela = %(t)s",
        {"t": CONTROLE_SILVER},
    )
    return linhas[0]["watermark"] if linhas else EPOCA


def _gravar_marca_silver(
    conexao: pymysql.connections.Connection, marca: datetime, batch_id: str
) -> None:
    executar(
        conexao,
        f"""
        INSERT INTO {SCHEMA_BRONZE}._captura_controle (tabela, watermark, ultimo_batch_id)
        VALUES (%(t)s, %(marca)s, %(batch_id)s)
        ON DUPLICATE KEY UPDATE
          watermark       = GREATEST(watermark, VALUES(watermark)),
          ultimo_batch_id = VALUES(ultimo_batch_id)
        """,
        {"t": CONTROLE_SILVER, "marca": marca, "batch_id": batch_id},
    )


def _maior_ingest_ts(conexao: pymysql.connections.Connection) -> datetime | None:
    linhas = consultar(conexao, f"SELECT MAX(_ingest_ts) AS m FROM {SCHEMA_BRONZE}.registro_bruto")
    return linhas[0]["m"] if linhas else None


def transformar_silver(conexao: pymysql.connections.Connection, batch_id: str) -> int:
    """Aplica todos os scripts de silver sobre o que chegou em bronze desde a última marca."""
    desde = _marca_silver(conexao)
    limite = _maior_ingest_ts(conexao)
    afetadas = 0
    for script in _scripts("silver"):
        sql = script.read_text(encoding="utf-8")
        linhas = executar(conexao, sql, {"desde": desde})
        afetadas += max(linhas, 0)
        logger.info("silver %s: %s linhas", script.name, linhas)
    if limite is not None:
        _gravar_marca_silver(conexao, limite, batch_id)
    conexao.commit()
    return afetadas


def transformar_gold(conexao: pymysql.connections.Connection, desde_data: date) -> int:
    """Reagrega gold na janela informada (absorve correções retroativas do ERP)."""
    afetadas = 0
    for script in _scripts("gold"):
        # Cada script limpa a janela antes de reinserir, então tem mais de um comando; o
        # DELETE não entra na contagem para o total continuar significando linhas agregadas.
        gravadas = 0
        for comando in dividir_comandos(script.read_text(encoding="utf-8")):
            linhas = executar(conexao, comando, {"desde_data": desde_data})
            if not comando.upper().startswith("DELETE"):
                gravadas += max(linhas, 0)
        afetadas += gravadas
        logger.info("gold %s: %s linhas", script.name, gravadas)
    conexao.commit()
    return afetadas


def executar_transformacao(cfg: Config | None = None) -> int:
    cfg = cfg or Config()
    batch_id = novo_batch_id()
    desde_data = date.today() - timedelta(days=cfg.dias_reprocesso_gold)

    with conectar(cfg) as conexao:
        if not adquirir_lock(conexao, "transform", batch_id, cfg.lock_ttl_segundos):
            logger.warning("transformação já em execução (lock ativo); nada a fazer")
            return 0

        log_id = iniciar_log(conexao, "transform", batch_id)
        try:
            afetadas = transformar_silver(conexao, batch_id)
            afetadas += transformar_gold(conexao, desde_data)
        except Exception as erro:
            conexao.rollback()
            finalizar_log(conexao, log_id, status="ERRO", detalhe=repr(erro))
            raise
        else:
            finalizar_log(conexao, log_id, status="SUCESSO", escritas=afetadas)
        finally:
            liberar_lock(conexao, "transform", batch_id)

    return afetadas
