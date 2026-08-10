"""Aplicação dos DDLs de `sql/` (schemas OLTP, bronze, silver, gold e views).

Os arquivos são idempotentes (`CREATE TABLE IF NOT EXISTS`, `CREATE OR REPLACE VIEW`), então
podem ser aplicados a cada deploy — é o que o Job de migração do Kubernetes faz.
"""

from __future__ import annotations

import logging
import os
from pathlib import Path

from erp_capture.config import Config
from erp_capture.db import conectar, executar

logger = logging.getLogger(__name__)

RAIZ_SQL = Path(os.getenv("SQL_DIR") or Path(__file__).resolve().parents[2] / "sql")


def dividir_comandos(sql: str) -> list[str]:
    """Divide o arquivo em comandos.

    O `;` só termina um comando fora de literais, identificadores com acento grave e
    comentários — cláusulas `COMMENT 'sempre positiva; ...'` são comuns nos DDLs.
    """
    comandos: list[str] = []
    atual: list[str] = []
    delimitador: str | None = None
    comentario_linha = False
    comentario_bloco = False
    indice = 0
    while indice < len(sql):
        caractere = sql[indice]
        proximos = sql[indice : indice + 2]

        if comentario_linha:
            if caractere == "\n":
                comentario_linha = False
                atual.append(caractere)
            indice += 1
            continue
        if comentario_bloco:
            if proximos == "*/":
                comentario_bloco = False
                indice += 2
                continue
            indice += 1
            continue
        if delimitador is None:
            if proximos == "--" or caractere == "#":
                comentario_linha = True
                indice += 1
                continue
            if proximos == "/*":
                comentario_bloco = True
                indice += 2
                continue
            if caractere in "'\"`":
                delimitador = caractere
            elif caractere == ";":
                comandos.append("".join(atual))
                atual = []
                indice += 1
                continue
        else:
            if caractere == "\\":
                atual.append(sql[indice : indice + 2])
                indice += 2
                continue
            if caractere == delimitador:
                # `''` dentro de um literal é um escape, não o fim dele.
                if sql[indice + 1 : indice + 2] == delimitador:
                    atual.append(caractere * 2)
                    indice += 2
                    continue
                delimitador = None

        atual.append(caractere)
        indice += 1

    comandos.append("".join(atual))
    return [comando.strip() for comando in comandos if comando.strip()]


def arquivos_ddl() -> list[Path]:
    """`00_schemas_usuarios.sql` fica de fora: cria contas com senha e é aplicado pelo DBA,
    com as variáveis resolvidas fora do pipeline."""
    return sorted(
        arquivo
        for arquivo in RAIZ_SQL.glob("[0-9][0-9]_*.sql")
        if not arquivo.name.startswith("00_")
    )


def aplicar_ddl(cfg: Config | None = None) -> int:
    cfg = cfg or Config()
    aplicados = 0
    with conectar(cfg) as conexao:
        for arquivo in arquivos_ddl():
            for comando in dividir_comandos(arquivo.read_text(encoding="utf-8")):
                executar(conexao, comando)
                aplicados += 1
            conexao.commit()
            logger.info("aplicado %s", arquivo.name)
    return aplicados
