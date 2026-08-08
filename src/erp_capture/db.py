"""Conexão com o MariaDB e utilitários de execução, lock e log de execução."""

from __future__ import annotations

import contextlib
import logging
import uuid
from collections.abc import Iterator, Sequence
from datetime import datetime, timedelta
from typing import Any

import pymysql
from pymysql.cursors import DictCursor

from erp_capture.config import SCHEMA_BRONZE, Config

logger = logging.getLogger(__name__)


@contextlib.contextmanager
def conectar(cfg: Config, schema: str | None = None) -> Iterator[pymysql.connections.Connection]:
    conexao = pymysql.connect(cursorclass=DictCursor, **cfg.dsn(schema))
    try:
        yield conexao
    finally:
        conexao.close()


def novo_batch_id() -> str:
    return str(uuid.uuid4())


def executar(
    conexao: pymysql.connections.Connection,
    sql: str,
    parametros: dict[str, Any] | Sequence[Any] | None = None,
) -> int:
    with conexao.cursor() as cursor:
        cursor.execute(sql, parametros)
        return cursor.rowcount


def consultar(
    conexao: pymysql.connections.Connection,
    sql: str,
    parametros: dict[str, Any] | Sequence[Any] | None = None,
) -> list[dict[str, Any]]:
    with conexao.cursor() as cursor:
        cursor.execute(sql, parametros)
        return list(cursor.fetchall())


def adquirir_lock(
    conexao: pymysql.connections.Connection, job: str, batch_id: str, ttl_segundos: int
) -> bool:
    """Lock cooperativo por job. Locks expirados são retomados, o que evita travar o
    pipeline quando um pod morre no meio da execução."""
    agora = datetime.now()
    expira = agora + timedelta(seconds=ttl_segundos)
    linhas = executar(
        conexao,
        f"""
        INSERT INTO {SCHEMA_BRONZE}._execucao_lock (job, batch_id, adquirido_em, expira_em)
        VALUES (%(job)s, %(batch_id)s, %(agora)s, %(expira)s)
        ON DUPLICATE KEY UPDATE
          batch_id     = IF(expira_em < %(agora)s, VALUES(batch_id), batch_id),
          adquirido_em = IF(expira_em < %(agora)s, VALUES(adquirido_em), adquirido_em),
          expira_em    = IF(expira_em < %(agora)s, VALUES(expira_em), expira_em)
        """,
        {"job": job, "batch_id": batch_id, "agora": agora, "expira": expira},
    )
    conexao.commit()
    if linhas == 0:
        return False
    atual = consultar(
        conexao,
        f"SELECT batch_id FROM {SCHEMA_BRONZE}._execucao_lock WHERE job = %(job)s",
        {"job": job},
    )
    return bool(atual) and atual[0]["batch_id"] == batch_id


def liberar_lock(conexao: pymysql.connections.Connection, job: str, batch_id: str) -> None:
    executar(
        conexao,
        f"DELETE FROM {SCHEMA_BRONZE}._execucao_lock "
        "WHERE job = %(job)s AND batch_id = %(batch_id)s",
        {"job": job, "batch_id": batch_id},
    )
    conexao.commit()


def iniciar_log(conexao: pymysql.connections.Connection, job: str, batch_id: str) -> int:
    with conexao.cursor() as cursor:
        cursor.execute(
            f"""
            INSERT INTO {SCHEMA_BRONZE}._execucao_log (job, batch_id, iniciado_em, status)
            VALUES (%(job)s, %(batch_id)s, NOW(6), 'EXECUTANDO')
            """,
            {"job": job, "batch_id": batch_id},
        )
        log_id = int(cursor.lastrowid)
    conexao.commit()
    return log_id


def finalizar_log(
    conexao: pymysql.connections.Connection,
    log_id: int,
    *,
    status: str,
    lidas: int = 0,
    escritas: int = 0,
    detalhe: str | None = None,
) -> None:
    executar(
        conexao,
        f"""
        UPDATE {SCHEMA_BRONZE}._execucao_log
           SET finalizado_em = NOW(6), status = %(status)s, linhas_lidas = %(lidas)s,
               linhas_escritas = %(escritas)s, detalhe = %(detalhe)s
         WHERE id = %(log_id)s
        """,
        {
            "status": status,
            "lidas": lidas,
            "escritas": escritas,
            "detalhe": (detalhe or "")[:60000] or None,
            "log_id": log_id,
        },
    )
    conexao.commit()
