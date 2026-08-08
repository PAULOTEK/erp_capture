"""Geração dos arquivos para gerência e diretoria: uma pasta de trabalho XLSX com uma aba
por relatório e um CSV por relatório (para quem consome em ferramenta própria).

Os arquivos são gravados em `EXPORT_DIR` (PVC/compartilhamento de rede on-prem), em
subpasta por data, o que dá histórico sem sobrescrever entregas anteriores.
"""

from __future__ import annotations

import csv
import logging
from collections.abc import Sequence
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path
from typing import Any

from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.worksheet import Worksheet

from erp_capture.config import Config
from erp_capture.db import conectar, consultar, finalizar_log, iniciar_log, novo_batch_id
from erp_capture.relatorios import RELATORIOS, Relatorio

logger = logging.getLogger(__name__)

LARGURA_MAXIMA = 42
FORMATO_MOEDA = "#,##0.00"
FORMATO_INTEIRO = "#,##0"
FORMATO_DATA = "DD/MM/YYYY"
COR_CABECALHO = "FF1F3864"


def _formato_da_coluna(nome: str) -> str | None:
    if nome.startswith(("valor", "custo", "margem", "recebido", "taxas", "ticket", "preco")):
        return FORMATO_MOEDA
    if nome.startswith(("qtd", "notas", "expedicoes")):
        return FORMATO_INTEIRO
    if nome.startswith(("data", "vencimento", "emissao")):
        return FORMATO_DATA
    return None


def _escrever_aba(
    planilha: Worksheet, colunas: Sequence[str], linhas: Sequence[dict[str, Any]]
) -> None:
    planilha.append(list(colunas))
    for celula in planilha[1]:
        celula.font = Font(bold=True, color="FFFFFFFF")
        celula.fill = PatternFill("solid", fgColor=COR_CABECALHO)
        celula.alignment = Alignment(horizontal="center", vertical="center")

    for linha in linhas:
        planilha.append([_valor_para_planilha(linha.get(coluna)) for coluna in colunas])

    for indice, coluna in enumerate(colunas, start=1):
        letra = get_column_letter(indice)
        maior = max([len(coluna)] + [len(str(linha.get(coluna, ""))) for linha in linhas[:500]])
        planilha.column_dimensions[letra].width = min(maior + 2, LARGURA_MAXIMA)
        formato = _formato_da_coluna(coluna)
        if formato:
            for celula in planilha[letra][1:]:
                celula.number_format = formato

    planilha.freeze_panes = "A2"
    if linhas:
        planilha.auto_filter.ref = planilha.dimensions


def _valor_para_planilha(valor: Any) -> Any:
    if isinstance(valor, Decimal):
        return float(valor)
    return valor


def _valor_para_csv(valor: Any) -> str:
    if valor is None:
        return ""
    if isinstance(valor, Decimal):
        # Vírgula decimal: o Excel em pt-BR abre o CSV sem precisar de importação manual.
        return f"{valor:.2f}".replace(".", ",")
    if isinstance(valor, datetime):
        return valor.strftime("%d/%m/%Y %H:%M:%S")
    if isinstance(valor, date):
        return valor.strftime("%d/%m/%Y")
    return str(valor)


def _executar_relatorio(cfg: Config, relatorio: Relatorio, dias: int) -> list[dict[str, Any]]:
    with conectar(cfg) as conexao:
        return consultar(conexao, relatorio.sql, {"dias": dias})


def gerar_csv(destino: Path, colunas: Sequence[str], linhas: Sequence[dict[str, Any]]) -> Path:
    """CSV com `;` e vírgula decimal (padrão pt-BR) e BOM, para abrir direto no Excel."""
    destino.parent.mkdir(parents=True, exist_ok=True)
    with destino.open("w", encoding="utf-8-sig", newline="") as arquivo:
        escritor = csv.writer(arquivo, delimiter=";", quoting=csv.QUOTE_MINIMAL)
        escritor.writerow(colunas)
        for linha in linhas:
            escritor.writerow([_valor_para_csv(linha.get(coluna)) for coluna in colunas])
    return destino


def exportar(
    cfg: Config | None = None,
    *,
    dias: int = 30,
    publico: str | None = None,
    apenas: Sequence[str] | None = None,
) -> list[Path]:
    """Gera XLSX + CSVs e devolve os caminhos criados."""
    cfg = cfg or Config()
    batch_id = novo_batch_id()
    hoje = date.today()
    pasta = cfg.diretorio_export / hoje.isoformat()
    pasta.mkdir(parents=True, exist_ok=True)

    selecionados = [
        relatorio
        for relatorio in RELATORIOS
        if (publico is None or relatorio.publico == publico)
        and (apenas is None or relatorio.chave in apenas)
    ]
    if not selecionados:
        raise ValueError("nenhum relatório selecionado para exportação")

    with conectar(cfg) as conexao:
        log_id = iniciar_log(conexao, "export", batch_id)

    gerados: list[Path] = []
    total_linhas = 0
    try:
        planilha_geral = Workbook()
        planilha_geral.remove(planilha_geral.active)

        for relatorio in selecionados:
            linhas = _executar_relatorio(cfg, relatorio, dias)
            colunas = list(linhas[0].keys()) if linhas else []
            total_linhas += len(linhas)

            aba = planilha_geral.create_sheet(relatorio.aba[:31])
            if colunas:
                _escrever_aba(aba, colunas, linhas)
            else:
                aba.append([f"{relatorio.titulo}: sem dados no período"])

            gerados.append(gerar_csv(pasta / f"{relatorio.chave}.csv", colunas, linhas))
            logger.info("relatório %s: %s linhas", relatorio.chave, len(linhas))

        sufixo = (publico or "COMPLETO").lower()
        caminho_xlsx = pasta / f"relatorio_{sufixo}_{hoje.strftime('%Y%m%d')}.xlsx"
        planilha_geral.save(caminho_xlsx)
        gerados.append(caminho_xlsx)
    except Exception as erro:
        with conectar(cfg) as conexao:
            finalizar_log(conexao, log_id, status="ERRO", detalhe=repr(erro))
        raise
    else:
        with conectar(cfg) as conexao:
            finalizar_log(conexao, log_id, status="SUCESSO", lidas=total_linhas)

    return gerados
