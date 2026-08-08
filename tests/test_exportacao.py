from datetime import date
from decimal import Decimal

from openpyxl import Workbook, load_workbook

from erp_capture.exportacao import _escrever_aba, _formato_da_coluna, gerar_csv

COLUNAS = ["data", "loja_nome", "qtd_vendas", "valor_liquido"]
LINHAS = [
    {
        "data": date(2026, 3, 4),
        "loja_nome": "Matriz; Centro",
        "qtd_vendas": 12,
        "valor_liquido": Decimal("1234.50"),
    },
    {"data": date(2026, 3, 5), "loja_nome": "Filial", "qtd_vendas": 0, "valor_liquido": None},
]


def test_csv_usa_ponto_e_virgula_virgula_decimal_e_bom(tmp_path):
    destino = gerar_csv(tmp_path / "vendas.csv", COLUNAS, LINHAS)
    bruto = destino.read_bytes()
    assert bruto.startswith(b"\xef\xbb\xbf")

    texto = bruto.decode("utf-8-sig").splitlines()
    assert texto[0] == "data;loja_nome;qtd_vendas;valor_liquido"
    # O `;` dentro do valor é escapado com aspas, senão o Excel quebraria a coluna.
    assert texto[1] == '04/03/2026;"Matriz; Centro";12;1234,50'
    # Nulo vira célula vazia em vez de "None".
    assert texto[2] == "05/03/2026;Filial;0;"


def test_csv_cria_diretorio_inexistente(tmp_path):
    destino = gerar_csv(tmp_path / "2026-03-04" / "vendas.csv", COLUNAS, LINHAS)
    assert destino.is_file()


def test_formato_por_prefixo_da_coluna():
    assert _formato_da_coluna("valor_liquido") == "#,##0.00"
    assert _formato_da_coluna("qtd_vendas") == "#,##0"
    assert _formato_da_coluna("data") == "DD/MM/YYYY"
    assert _formato_da_coluna("loja_nome") is None


def test_aba_tem_cabecalho_congelado_autofiltro_e_decimal_como_numero(tmp_path):
    planilha = Workbook()
    _escrever_aba(planilha.active, COLUNAS, LINHAS)
    caminho = tmp_path / "saida.xlsx"
    planilha.save(caminho)

    aba = load_workbook(caminho).active
    assert [celula.value for celula in aba[1]] == COLUNAS
    assert aba.freeze_panes == "A2"
    assert aba.auto_filter.ref == "A1:D3"
    assert aba["D2"].value == 1234.5
    assert aba["D2"].number_format == "#,##0.00"


def test_aba_sem_linhas_nao_define_autofiltro(tmp_path):
    planilha = Workbook()
    _escrever_aba(planilha.active, COLUNAS, [])
    caminho = tmp_path / "vazio.xlsx"
    planilha.save(caminho)
    assert load_workbook(caminho).active.auto_filter.ref is None
