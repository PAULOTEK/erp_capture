"""Regras puras usadas pela captura: serialização canônica, hash e chave de registro.

Ficam isoladas de banco e de I/O para poderem ser testadas diretamente.
"""

from __future__ import annotations

import hashlib
import json
from collections.abc import Mapping, Sequence
from datetime import date, datetime, time, timedelta
from decimal import Decimal
from typing import Any

COLUNAS_IGNORADAS_NO_HASH = frozenset({"atualizado_em"})


def normalizar_valor(valor: Any) -> Any:
    """Converte tipos do driver para tipos serializáveis em JSON, sem perder precisão."""
    if isinstance(valor, Decimal):
        return format(valor, "f")
    if isinstance(valor, datetime):
        return valor.isoformat(sep=" ", timespec="microseconds")
    if isinstance(valor, date):
        return valor.isoformat()
    if isinstance(valor, time):
        return valor.isoformat()
    if isinstance(valor, timedelta):
        return str(valor)
    if isinstance(valor, bytes):
        return valor.decode("utf-8", errors="replace")
    return valor


def normalizar_registro(registro: Mapping[str, Any]) -> dict[str, Any]:
    return {chave: normalizar_valor(valor) for chave, valor in registro.items()}


def serializar_payload(registro: Mapping[str, Any]) -> str:
    """JSON canônico (chaves ordenadas) para que o hash seja estável entre execuções."""
    return json.dumps(normalizar_registro(registro), sort_keys=True, ensure_ascii=False)


def calcular_row_hash(registro: Mapping[str, Any]) -> str:
    """SHA-256 do payload sem `atualizado_em`: mudança só no timestamp não gera nova versão."""
    relevante = {
        chave: valor
        for chave, valor in normalizar_registro(registro).items()
        if chave not in COLUNAS_IGNORADAS_NO_HASH
    }
    canonico = json.dumps(relevante, sort_keys=True, ensure_ascii=False)
    return hashlib.sha256(canonico.encode("utf-8")).hexdigest()


def montar_pk(registro: Mapping[str, Any], colunas_chave: Sequence[str]) -> str:
    """Serializa a chave primária da origem. `|` separa as partes de chaves compostas."""
    faltando = [coluna for coluna in colunas_chave if coluna not in registro]
    if faltando:
        raise KeyError(f"registro sem as colunas de chave {faltando}")
    return "|".join(str(normalizar_valor(registro[coluna])) for coluna in colunas_chave)


def classificar_operacao(registro: Mapping[str, Any]) -> str:
    """Soft delete na origem é capturado como delete lógico em bronze."""
    return "D" if registro.get("deletado_em") else "U"
