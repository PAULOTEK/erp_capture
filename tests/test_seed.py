from datetime import date

from erp_capture.seed import FORMAS, LOJAS, PRODUTOS, _chave_acesso


def test_chave_de_acesso_tem_44_digitos():
    chave = _chave_acesso(date(2026, 3, 4), 1)
    assert len(chave) == 44
    assert chave.isdigit()
    assert chave.startswith("312603")


def test_catalogo_de_seed_cobre_os_canais_do_negocio():
    canais = {canal for _, _, canal, _, _ in LOJAS}
    assert {"LOJA_FISICA", "ECOMMERCE", "MARKETPLACE"} <= canais
    assert len({sku for sku, *_ in PRODUTOS}) == len(PRODUTOS)
    assert {"PIX", "CREDITO", "BOLETO"} <= set(FORMAS)


def test_preco_de_venda_acima_do_custo():
    assert all(preco > custo for *_, preco, custo in PRODUTOS)
