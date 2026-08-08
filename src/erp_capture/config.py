"""Configuração do pipeline, lida do ambiente (12-factor)."""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

SCHEMA_OLTP = "erp"
SCHEMA_BRONZE = "erp_bronze"
SCHEMA_SILVER = "erp_silver"
SCHEMA_GOLD = "erp_gold"


@dataclass(frozen=True)
class TabelaOrigem:
    """Tabela do OLTP capturada para bronze."""

    nome: str
    chave: tuple[str, ...] = ("id",)
    coluna_watermark: str = "atualizado_em"


# Ordem importa: dimensões antes dos fatos, para que silver encontre as chaves.
TABELAS_ORIGEM: tuple[TabelaOrigem, ...] = (
    TabelaOrigem("loja"),
    TabelaOrigem("produto"),
    TabelaOrigem("cliente"),
    TabelaOrigem("fornecedor"),
    TabelaOrigem("venda"),
    TabelaOrigem("venda_item"),
    TabelaOrigem("estoque_movimento"),
    TabelaOrigem("estoque_saldo", chave=("loja_id", "produto_id")),
    TabelaOrigem("titulo_financeiro"),
    TabelaOrigem("pagamento"),
    TabelaOrigem("expedicao"),
    TabelaOrigem("nota_fiscal"),
)


def _int_env(nome: str, padrao: int) -> int:
    valor = os.getenv(nome)
    return int(valor) if valor else padrao


@dataclass(frozen=True)
class Config:
    host: str = field(default_factory=lambda: os.getenv("DB_HOST", "127.0.0.1"))
    porta: int = field(default_factory=lambda: _int_env("DB_PORT", 3306))
    usuario: str = field(default_factory=lambda: os.getenv("DB_USER", "erp_capture"))
    senha: str = field(default_factory=lambda: os.getenv("DB_PASSWORD", ""))
    ssl_ca: str | None = field(default_factory=lambda: os.getenv("DB_SSL_CA") or None)
    modo_captura: str = field(default_factory=lambda: os.getenv("CAPTURE_MODE", "watermark"))
    tamanho_lote: int = field(default_factory=lambda: _int_env("BATCH_SIZE", 5000))
    # Reprocessa os últimos N dias em gold para absorver correções retroativas no ERP.
    dias_reprocesso_gold: int = field(default_factory=lambda: _int_env("GOLD_REPROCESS_DAYS", 7))
    lock_ttl_segundos: int = field(default_factory=lambda: _int_env("LOCK_TTL_SECONDS", 3600))
    server_id_binlog: int = field(default_factory=lambda: _int_env("BINLOG_SERVER_ID", 4242))
    diretorio_export: Path = field(
        default_factory=lambda: Path(os.getenv("EXPORT_DIR", "./exports"))
    )

    def dsn(self, schema: str | None = None) -> dict[str, Any]:
        conexao: dict[str, Any] = {
            "host": self.host,
            "port": self.porta,
            "user": self.usuario,
            "password": self.senha,
            "charset": "utf8mb4",
            "autocommit": False,
        }
        if schema:
            conexao["database"] = schema
        if self.ssl_ca:
            conexao["ssl"] = {"ca": self.ssl_ca}
        return conexao
