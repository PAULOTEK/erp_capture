"""Captura near-real-time pelo binlog ROW do MariaDB.

Alternativa ao modo watermark quando a operação exige latência de segundos. Cobre DELETE
físico (`_op='D'`), que a leitura por watermark não vê. O usuário do banco precisa apenas
de `REPLICATION SLAVE, REPLICATION CLIENT` — nunca de privilégio de escrita no OLTP.
"""

from __future__ import annotations

import logging
from typing import Any

from pymysqlreplication import BinLogStreamReader
from pymysqlreplication.row_event import DeleteRowsEvent, UpdateRowsEvent, WriteRowsEvent

from erp_capture.captura import SQL_INSERE_BRONZE, ResultadoCaptura
from erp_capture.config import SCHEMA_BRONZE, SCHEMA_OLTP, TABELAS_ORIGEM, Config
from erp_capture.db import conectar, consultar, executar, novo_batch_id
from erp_capture.regras import calcular_row_hash, montar_pk, serializar_payload

logger = logging.getLogger(__name__)

TABELAS_POR_NOME = {tabela.nome: tabela for tabela in TABELAS_ORIGEM}


def _posicao_salva(conexao: Any) -> tuple[str | None, int | None]:
    linhas = consultar(
        conexao,
        f"""
        SELECT binlog_arquivo, binlog_posicao
          FROM {SCHEMA_BRONZE}._captura_controle
         WHERE tabela = '_binlog'
        """,
    )
    if not linhas:
        return None, None
    return linhas[0]["binlog_arquivo"], linhas[0]["binlog_posicao"]


def _salvar_posicao(conexao: Any, arquivo: str, posicao: int, batch_id: str) -> None:
    executar(
        conexao,
        f"""
        INSERT INTO {SCHEMA_BRONZE}._captura_controle
          (tabela, watermark, ultimo_batch_id, binlog_arquivo, binlog_posicao)
        VALUES ('_binlog', NOW(6), %(batch_id)s, %(arquivo)s, %(posicao)s)
        ON DUPLICATE KEY UPDATE
          watermark       = NOW(6),
          ultimo_batch_id = VALUES(ultimo_batch_id),
          binlog_arquivo  = VALUES(binlog_arquivo),
          binlog_posicao  = VALUES(binlog_posicao)
        """,
        {"batch_id": batch_id, "arquivo": arquivo, "posicao": posicao},
    )


def _exigir_metadados_de_coluna(conexao: Any) -> None:
    """Sem `binlog_row_metadata=FULL` o binlog não carrega os nomes das colunas e o payload
    sai sem a chave primária — melhor falhar dizendo o que ajustar no servidor."""
    linhas = consultar(conexao, "SELECT @@binlog_row_metadata AS m, @@binlog_format AS f")
    metadata = str(linhas[0]["m"]).upper()
    formato = str(linhas[0]["f"]).upper()
    if formato != "ROW" or metadata != "FULL":
        raise RuntimeError(
            "CAPTURE_MODE=binlog exige binlog_format=ROW e binlog_row_metadata=FULL no "
            f"servidor (atual: format={formato}, row_metadata={metadata}). "
            "Ajuste docker/mariadb/erp.cnf (ou o my.cnf do servidor) e reinicie o MariaDB."
        )


def _operacao(evento: Any) -> str:
    if isinstance(evento, WriteRowsEvent):
        return "I"
    if isinstance(evento, DeleteRowsEvent):
        return "D"
    return "U"


def _valores(evento: Any, linha: dict[str, Any]) -> dict[str, Any]:
    if isinstance(evento, UpdateRowsEvent):
        return dict(linha["after_values"])
    return dict(linha["values"])


def executar_captura_binlog(
    cfg: Config | None = None, limite_eventos: int = 10_000
) -> ResultadoCaptura:
    """Consome até `limite_eventos` eventos e retorna. O CronJob/Deployment reexecuta a
    partir da posição salva, o que dá reinício seguro sem perder eventos."""
    cfg = cfg or Config()
    batch_id = novo_batch_id()
    resultado = ResultadoCaptura()

    with conectar(cfg) as conexao:
        _exigir_metadados_de_coluna(conexao)
        arquivo, posicao = _posicao_salva(conexao)
        stream = BinLogStreamReader(
            connection_settings={
                "host": cfg.host,
                "port": cfg.porta,
                "user": cfg.usuario,
                "passwd": cfg.senha,
            },
            server_id=cfg.server_id_binlog,
            only_schemas=[SCHEMA_OLTP],
            only_tables=list(TABELAS_POR_NOME),
            only_events=[WriteRowsEvent, UpdateRowsEvent, DeleteRowsEvent],
            log_file=arquivo,
            log_pos=posicao,
            resume_stream=bool(arquivo),
            blocking=False,
        )
        try:
            for contador, evento in enumerate(stream, start=1):
                tabela = TABELAS_POR_NOME.get(evento.table)
                if tabela is None:
                    continue
                operacao = _operacao(evento)
                parametros = []
                for linha in evento.rows:
                    registro = _valores(evento, linha)
                    parametros.append(
                        (
                            tabela.nome,
                            montar_pk(registro, tabela.chave),
                            operacao,
                            registro.get(tabela.coluna_watermark),
                            batch_id,
                            calcular_row_hash(registro),
                            serializar_payload(registro),
                        )
                    )
                with conexao.cursor() as cursor:
                    cursor.executemany(SQL_INSERE_BRONZE, parametros)
                    resultado.escritas += max(cursor.rowcount, 0)
                resultado.lidas += len(parametros)

                _salvar_posicao(conexao, stream.log_file, stream.log_pos, batch_id)
                conexao.commit()

                if contador >= limite_eventos:
                    break
        finally:
            stream.close()

    logger.info("binlog: lidas=%s escritas=%s", resultado.lidas, resultado.escritas)
    return resultado
