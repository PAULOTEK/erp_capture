import re

import pytest

from erp_capture import transformacao
from erp_capture.migracao import dividir_comandos
from erp_capture.transformacao import _scripts


def test_scripts_silver_e_gold_em_ordem_numerica():
    silver = [caminho.name for caminho in _scripts("silver")]
    gold = [caminho.name for caminho in _scripts("gold")]
    assert silver == sorted(silver)
    assert gold == sorted(gold)
    # Calendário e dimensões antes dos fatos.
    assert silver[0].endswith("dim_calendario.sql")
    assert silver.index("20_fato_venda_item.sql") > silver.index("11_dim_produto.sql")
    assert gold, "nenhum script de gold encontrado"


def test_scripts_silver_sao_incrementais_e_idempotentes():
    for caminho in _scripts("silver"):
        conteudo = caminho.read_text(encoding="utf-8")
        assert "ON DUPLICATE KEY UPDATE" in conteudo, caminho.name
        if not caminho.name.endswith("dim_calendario.sql"):
            assert "%(desde)s" in conteudo, caminho.name


def test_scripts_gold_recebem_janela_de_reprocesso():
    for caminho in _scripts("gold"):
        conteudo = caminho.read_text(encoding="utf-8")
        # O aging é um snapshot do saldo em aberto na data de hoje, não uma janela.
        if not caminho.name.endswith("mart_financeiro_aging.sql"):
            assert "%(desde_data)s" in conteudo, caminho.name
        assert "ON DUPLICATE KEY UPDATE" in conteudo, caminho.name


def test_scripts_gold_limpam_a_janela_antes_de_reagregar():
    # Sem o DELETE, um grupo que sumiu de silver (venda cancelada) ficaria eterno no mart.
    for caminho in _scripts("gold"):
        comandos = dividir_comandos(caminho.read_text(encoding="utf-8"))
        assert len(comandos) >= 2, caminho.name
        assert comandos[0].upper().startswith("DELETE FROM ERP_GOLD."), caminho.name
        assert comandos[1].upper().startswith("INSERT INTO ERP_GOLD."), caminho.name


def test_dimensoes_marcam_soft_delete_em_vez_de_ignorar():
    for nome in ("10_dim_loja.sql", "11_dim_produto.sql"):
        conteudo = (transformacao.RAIZ_SQL / "silver" / nome).read_text(encoding="utf-8")
        assert "JSON_VALUE(payload, '$.deletado_em') IS NULL" not in conteudo, nome
        assert "THEN 0" in conteudo, nome
        assert re.search(r"ativo\s+= VALUES\(ativo\)", conteudo), nome


def test_dias_atraso_nunca_e_nulo():
    # Título LIQUIDADO sem `liquidado_em` na origem faria DATEDIFF virar NULL numa coluna NOT NULL.
    conteudo = (transformacao.RAIZ_SQL / "silver" / "23_fato_titulo_financeiro.sql").read_text(
        encoding="utf-8"
    )
    assert re.search(r"COALESCE\(\s*CASE.*?\$\.liquidado_em", conteudo, re.S)


def test_camada_inexistente_falha_explicitamente():
    with pytest.raises(FileNotFoundError):
        _scripts("platinum")


def test_raiz_dos_sql_aponta_para_o_diretorio_de_transformacoes():
    assert transformacao.RAIZ_SQL.is_dir()
    assert (transformacao.RAIZ_SQL / "silver").is_dir()
    assert (transformacao.RAIZ_SQL / "gold").is_dir()
