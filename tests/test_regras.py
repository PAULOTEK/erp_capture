from datetime import date, datetime
from decimal import Decimal

import pytest

from erp_capture.regras import (
    calcular_row_hash,
    classificar_operacao,
    montar_pk,
    normalizar_valor,
    serializar_payload,
)


def registro(**extra):
    base = {
        "id": 7,
        "valor_total": Decimal("1234.50"),
        "data_venda": datetime(2026, 3, 4, 10, 30, 0),
        "emissao": date(2026, 3, 4),
        "status": "FATURADA",
        "deletado_em": None,
        "atualizado_em": datetime(2026, 3, 4, 10, 31, 0),
    }
    base.update(extra)
    return base


def test_decimal_preserva_escala():
    assert normalizar_valor(Decimal("10.50")) == "10.50"
    assert normalizar_valor(Decimal("0.0000")) == "0.0000"


def test_payload_e_canonico_independente_da_ordem():
    a = serializar_payload({"b": 1, "a": 2})
    b = serializar_payload({"a": 2, "b": 1})
    assert a == b


def test_hash_ignora_apenas_o_timestamp_de_atualizacao():
    original = calcular_row_hash(registro())
    so_timestamp = calcular_row_hash(registro(atualizado_em=datetime(2026, 3, 5, 8, 0, 0)))
    com_mudanca = calcular_row_hash(registro(valor_total=Decimal("1234.51")))
    assert original == so_timestamp
    assert original != com_mudanca


def test_hash_distingue_decimal_de_string_equivalente():
    assert calcular_row_hash({"v": Decimal("1.0")}) != calcular_row_hash({"v": "1"})


def test_pk_simples_e_composta():
    assert montar_pk({"id": 42}, ("id",)) == "42"
    assert montar_pk({"loja_id": 3, "produto_id": 9}, ("loja_id", "produto_id")) == "3|9"


def test_pk_exige_colunas_de_chave():
    with pytest.raises(KeyError):
        montar_pk({"loja_id": 3}, ("loja_id", "produto_id"))


def test_soft_delete_virou_operacao_de_delete():
    assert classificar_operacao(registro()) == "U"
    assert classificar_operacao(registro(deletado_em=datetime(2026, 3, 6, 9, 0))) == "D"
