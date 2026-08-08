from erp_capture.relatorios import RELATORIOS, RELATORIOS_POR_CHAVE

# Relatórios de foto do momento (posição atual), não de período.
SNAPSHOTS = {"estoque_posicao", "financeiro_aging"}


def test_chaves_e_abas_unicas():
    chaves = [relatorio.chave for relatorio in RELATORIOS]
    abas = [relatorio.aba for relatorio in RELATORIOS]
    assert len(chaves) == len(set(chaves))
    assert len(abas) == len(set(abas))
    assert set(RELATORIOS_POR_CHAVE) == set(chaves)


def test_nome_de_aba_cabe_no_limite_do_excel():
    assert all(len(relatorio.aba) <= 31 for relatorio in RELATORIOS)


def test_relatorios_leem_gold_e_recebem_o_periodo():
    for relatorio in RELATORIOS:
        assert "erp_gold." in relatorio.sql, relatorio.chave
        assert "erp." not in relatorio.sql.replace("erp_gold.", ""), relatorio.chave
        if relatorio.chave not in SNAPSHOTS:
            assert "%(dias)s" in relatorio.sql, relatorio.chave


def test_publicos_validos_e_cobertura_da_diretoria():
    publicos = {relatorio.publico for relatorio in RELATORIOS}
    assert publicos <= {"GERENCIA", "DIRETORIA"}
    assert "DIRETORIA" in publicos
