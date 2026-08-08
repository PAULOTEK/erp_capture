"""Catálogo de relatórios de gerência e diretoria.

Cada relatório é uma consulta sobre a camada gold (nunca sobre o OLTP, para não competir
com a operação) com um período parametrizado em dias.
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class Relatorio:
    chave: str
    aba: str
    titulo: str
    sql: str
    publico: str = "GERENCIA"


RELATORIOS: tuple[Relatorio, ...] = (
    Relatorio(
        chave="painel_diretoria",
        aba="Painel Diretoria",
        titulo="Painel consolidado por dia e loja",
        publico="DIRETORIA",
        sql="""
            SELECT data, loja_nome, vendas_liquidas, margem_bruta, qtd_vendas, ticket_medio,
                   recebido_liquido, saldo_estoque_movimento, expedicoes, sla_logistica,
                   notas_autorizadas, tributos
              FROM erp_gold.erp_bi_painel_diretoria
             WHERE data >= CURDATE() - INTERVAL %(dias)s DAY
             ORDER BY data DESC, loja_nome
        """,
    ),
    Relatorio(
        chave="vendas_diarias",
        aba="Vendas Diarias",
        titulo="Vendas por dia, loja e canal",
        sql="""
            SELECT data, loja_codigo, loja_nome, uf, canal, qtd_vendas, qtd_itens,
                   valor_bruto, valor_desconto, valor_liquido, custo_total, margem_bruta,
                   pct_margem, ticket_medio, qtd_cancelada, valor_cancelado
              FROM erp_gold.erp_bi_vendas
             WHERE data >= CURDATE() - INTERVAL %(dias)s DAY
             ORDER BY data DESC, loja_nome, canal
        """,
    ),
    Relatorio(
        chave="ranking_produtos",
        aba="Ranking Produtos",
        titulo="Produtos por faturamento no mês corrente",
        sql="""
            SELECT ano_mes, sku, descricao, categoria, marca,
                   SUM(quantidade)    AS quantidade,
                   SUM(valor_liquido) AS valor_liquido,
                   SUM(margem_bruta)  AS margem_bruta
              FROM erp_gold.erp_bi_vendas_produto
             WHERE ano_mes >= DATE_FORMAT(CURDATE() - INTERVAL %(dias)s DAY, '%%Y-%%m')
             GROUP BY ano_mes, sku, descricao, categoria, marca
             ORDER BY ano_mes DESC, valor_liquido DESC
        """,
    ),
    Relatorio(
        chave="estoque_posicao",
        aba="Estoque Posicao",
        titulo="Posição de estoque por loja e produto",
        sql="""
            SELECT loja_nome, sku, descricao, categoria, quantidade, reservado, disponivel,
                   custo_medio, valor_estoque, atualizado_em
              FROM erp_gold.erp_bi_estoque_posicao
             WHERE quantidade <> 0
             ORDER BY loja_nome, valor_estoque DESC
        """,
    ),
    Relatorio(
        chave="estoque_movimento",
        aba="Estoque Mov",
        titulo="Entradas e saídas de estoque por dia e loja",
        sql="""
            SELECT data, loja_nome, qtd_entrada, qtd_saida, qtd_transferencia, qtd_ajuste,
                   qtd_devolucao, valor_entrada, valor_saida, saldo_movimento
              FROM erp_gold.erp_bi_estoque_movimento
             WHERE data >= CURDATE() - INTERVAL %(dias)s DAY
             ORDER BY data DESC, loja_nome
        """,
    ),
    Relatorio(
        chave="financeiro_diario",
        aba="Financeiro Diario",
        titulo="Recebimentos, taxas e conciliação por dia",
        sql="""
            SELECT data, loja_nome, recebido_bruto, taxas, recebido_liquido, estornos,
                   qtd_pagamentos, pct_conciliado
              FROM erp_gold.erp_bi_financeiro
             WHERE data >= CURDATE() - INTERVAL %(dias)s DAY
             ORDER BY data DESC, loja_nome
        """,
    ),
    Relatorio(
        chave="financeiro_formas",
        aba="Formas Pagamento",
        titulo="Mix de formas de pagamento",
        sql="""
            SELECT data, loja_nome, forma, qtd, valor, valor_taxa, pct_taxa
              FROM erp_gold.erp_bi_financeiro_formas
             WHERE data >= CURDATE() - INTERVAL %(dias)s DAY
             ORDER BY data DESC, loja_nome, valor DESC
        """,
    ),
    Relatorio(
        chave="financeiro_aging",
        aba="Aging Titulos",
        titulo="Contas a receber e a pagar por faixa de atraso",
        publico="DIRETORIA",
        sql="""
            SELECT data_referencia, loja_nome, tipo, faixa, qtd_titulos, valor_saldo
              FROM erp_gold.erp_bi_financeiro_aging
             WHERE data_referencia = (SELECT MAX(data_referencia)
                                        FROM erp_gold.mart_financeiro_aging)
             ORDER BY tipo, loja_nome,
                      FIELD(faixa, 'A_VENCER', '1_30', '31_60', '61_90', 'ACIMA_90')
        """,
    ),
    Relatorio(
        chave="logistica",
        aba="Logistica",
        titulo="Expedições, frete e SLA de entrega",
        sql="""
            SELECT data, loja_nome, transportadora, qtd_expedicoes, qtd_entregues,
                   qtd_no_prazo, qtd_devolvidas, peso_total_kg, valor_frete,
                   media_dias_transito, pct_sla
              FROM erp_gold.erp_bi_logistica
             WHERE data >= CURDATE() - INTERVAL %(dias)s DAY
             ORDER BY data DESC, loja_nome, transportadora
        """,
    ),
    Relatorio(
        chave="fiscal",
        aba="Notas Fiscais",
        titulo="Geração de notas, rejeições e tributos",
        sql="""
            SELECT data, loja_nome, modelo, qtd_notas, qtd_autorizadas, qtd_canceladas,
                   qtd_rejeitadas, valor_total, valor_tributos, pct_autorizacao
              FROM erp_gold.erp_bi_fiscal
             WHERE data >= CURDATE() - INTERVAL %(dias)s DAY
             ORDER BY data DESC, loja_nome, modelo
        """,
    ),
    Relatorio(
        chave="marketplace",
        aba="Marketplace",
        titulo="Vendas por marketplace/canal digital",
        sql="""
            SELECT data, marketplace, qtd_pedidos, qtd_itens, valor_liquido, margem_bruta
              FROM erp_gold.erp_marketplace_vendas
             WHERE data >= CURDATE() - INTERVAL %(dias)s DAY
             ORDER BY data DESC, valor_liquido DESC
        """,
    ),
)

RELATORIOS_POR_CHAVE = {relatorio.chave: relatorio for relatorio in RELATORIOS}
