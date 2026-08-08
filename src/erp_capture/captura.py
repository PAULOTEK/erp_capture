"""Captura incremental do OLTP para a camada bronze.

Modo `watermark` (padrão): lê `WHERE atualizado_em > watermark` em páginas, sem impacto de
gatilho na aplicação. Modo `binlog`: consome o binlog ROW, cobrindo também DELETE físico.
Os dois gravam no mesmo destino (`erp_bronze.registro_bruto`) e são idempotentes — a chave
única (_tabela, _pk, _row_hash) descarta reprocessamento.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass
from datetime import datetime
from typing import Any

import pymysql

from erp_capture.config import SCHEMA_BRONZE, SCHEMA_OLTP, TABELAS_ORIGEM, Config, TabelaOrigem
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
from erp_capture.regras import (
    calcular_row_hash,
    classificar_operacao,
    montar_pk,
    serializar_payload,
)

logger = logging.getLogger(__name__)

EPOCA = datetime(1970, 1, 1)

SQL_INSERE_BRONZE = f"""
INSERT IGNORE INTO {SCHEMA_BRONZE}.registro_bruto
  (_tabela, _pk, _op, _fonte_atualizado_em, _batch_id, _row_hash, payload)
VALUES (%s, %s, %s, %s, %s, %s, %s)
"""


@dataclass
class ResultadoCaptura:
    lidas: int = 0
    escritas: int = 0

    def __iadd__(self, outro: ResultadoCaptura) -> ResultadoCaptura:
        self.lidas += outro.lidas
        self.escritas += outro.escritas
        return self


def _watermark(conexao: pymysql.connections.Connection, tabela: str) -> datetime:
    linhas = consultar(
        conexao,
        f"SELECT watermark FROM {SCHEMA_BRONZE}._captura_controle WHERE tabela = %(tabela)s",
        {"tabela": tabela},
    )
    return linhas[0]["watermark"] if linhas else EPOCA


def _gravar_watermark(
    conexao: pymysql.connections.Connection,
    tabela: str,
    watermark: datetime,
    batch_id: str,
    linhas: int,
) -> None:
    executar(
        conexao,
        f"""
        INSERT INTO {SCHEMA_BRONZE}._captura_controle
          (tabela, watermark, ultimo_batch_id, linhas_ultimo)
        VALUES (%(tabela)s, %(watermark)s, %(batch_id)s, %(linhas)s)
        ON DUPLICATE KEY UPDATE
          watermark       = GREATEST(watermark, VALUES(watermark)),
          ultimo_batch_id = VALUES(ultimo_batch_id),
          linhas_ultimo   = VALUES(linhas_ultimo)
        """,
        {"tabela": tabela, "watermark": watermark, "batch_id": batch_id, "linhas": linhas},
    )


def _linha_para_parametros(
    tabela: TabelaOrigem, registro: dict[str, Any], batch_id: str
) -> tuple[Any, ...]:
    return (
        tabela.nome,
        montar_pk(registro, tabela.chave),
        classificar_operacao(registro),
        registro.get(tabela.coluna_watermark),
        batch_id,
        calcular_row_hash(registro),
        serializar_payload(registro),
    )


def capturar_tabela(
    conexao: pymysql.connections.Connection,
    tabela: TabelaOrigem,
    cfg: Config,
    batch_id: str,
) -> ResultadoCaptura:
    """Lê páginas da tabela de origem e grava as versões novas em bronze."""
    resultado = ResultadoCaptura()
    watermark = _watermark(conexao, tabela.nome)
    ordenacao = ", ".join([tabela.coluna_watermark, *tabela.chave])

    while True:
        registros = consultar(
            conexao,
            f"""
            SELECT * FROM {SCHEMA_OLTP}.{tabela.nome}
             WHERE {tabela.coluna_watermark} > %(watermark)s
             ORDER BY {ordenacao}
             LIMIT {int(cfg.tamanho_lote)}
            """,
            {"watermark": watermark},
        )
        if not registros:
            break

        parametros = [_linha_para_parametros(tabela, registro, batch_id) for registro in registros]
        with conexao.cursor() as cursor:
            cursor.executemany(SQL_INSERE_BRONZE, parametros)
            resultado.escritas += max(cursor.rowcount, 0)
        resultado.lidas += len(registros)

        watermark = registros[-1][tabela.coluna_watermark]
        _gravar_watermark(conexao, tabela.nome, watermark, batch_id, len(registros))
        conexao.commit()
        logger.info(
            "tabela=%s lidas=%s escritas=%s watermark=%s",
            tabela.nome,
            resultado.lidas,
            resultado.escritas,
            watermark,
        )

        if len(registros) < cfg.tamanho_lote:
            break

    return resultado


def executar_captura(cfg: Config | None = None) -> ResultadoCaptura:
    cfg = cfg or Config()
    batch_id = novo_batch_id()
    total = ResultadoCaptura()

    with conectar(cfg) as conexao:
        if not adquirir_lock(conexao, "capture", batch_id, cfg.lock_ttl_segundos):
            logger.warning("captura já em execução (lock ativo); nada a fazer")
            return total

        log_id = iniciar_log(conexao, "capture", batch_id)
        try:
            for tabela in TABELAS_ORIGEM:
                total += capturar_tabela(conexao, tabela, cfg, batch_id)
        except Exception as erro:
            conexao.rollback()
            finalizar_log(
                conexao,
                log_id,
                status="ERRO",
                lidas=total.lidas,
                escritas=total.escritas,
                detalhe=repr(erro),
            )
            raise
        else:
            finalizar_log(
                conexao,
                log_id,
                status="SUCESSO",
                lidas=total.lidas,
                escritas=total.escritas,
            )
        finally:
            liberar_lock(conexao, "capture", batch_id)

    return total
