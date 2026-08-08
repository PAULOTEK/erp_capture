"""Gera dados sintéticos no OLTP para validar o fluxo ponta a ponta (dev/homologação).

Não é usado em produção: o OLTP real é escrito pelo ERP.
"""

from __future__ import annotations

import logging
import random
from datetime import date, datetime, timedelta

from erp_capture.config import SCHEMA_OLTP, Config
from erp_capture.db import conectar, executar

logger = logging.getLogger(__name__)

LOJAS = [
    ("001", "Matriz Centro", "LOJA_FISICA", "Belo Horizonte", "MG"),
    ("002", "Filial Shopping", "LOJA_FISICA", "Contagem", "MG"),
    ("003", "Loja Online", "ECOMMERCE", "Belo Horizonte", "MG"),
    ("004", "Canal Marketplace", "MARKETPLACE", "Belo Horizonte", "MG"),
]

PRODUTOS = [
    ("SKU-1001", "Furadeira de impacto 750W", "Ferramentas", "BlackTools", 349.90, 210.00),
    ("SKU-1002", "Parafusadeira sem fio 12V", "Ferramentas", "BlackTools", 289.90, 165.00),
    ("SKU-2001", "Tinta acrílica branca 18L", "Tintas", "CorViva", 219.90, 140.00),
    ("SKU-2002", "Rolo de pintura 23cm", "Tintas", "CorViva", 24.90, 11.00),
    ("SKU-3001", "Cimento CP-II 50kg", "Construção", "MassaForte", 39.90, 28.00),
    ("SKU-3002", "Argamassa AC-III 20kg", "Construção", "MassaForte", 32.90, 21.50),
    ("SKU-4001", "Torneira monocomando", "Hidráulica", "AquaLine", 189.90, 98.00),
    ("SKU-4002", "Chuveiro elétrico 5500W", "Hidráulica", "AquaLine", 159.90, 92.00),
]

FORMAS = ["DINHEIRO", "PIX", "DEBITO", "CREDITO", "BOLETO"]
TRANSPORTADORAS = ["TransRápido", "LogMinas", "Entrega Própria"]
MARKETPLACES = ["MERCADO_LIVRE", "MAGALU", "AMAZON"]


def povoar(cfg: Config | None = None, *, dias: int = 30, vendas_por_dia: int = 12) -> int:
    """Cria cadastros e movimenta `dias` de operação. Retorna o total de vendas geradas."""
    cfg = cfg or Config()
    aleatorio = random.Random(42)
    total_vendas = 0

    with conectar(cfg, SCHEMA_OLTP) as conexao:
        for codigo, nome, canal, cidade, uf in LOJAS:
            executar(
                conexao,
                """
                INSERT INTO loja (codigo, nome, canal, cidade, uf, centro_custo)
                VALUES (%s, %s, %s, %s, %s, %s)
                ON DUPLICATE KEY UPDATE nome = VALUES(nome)
                """,
                (codigo, nome, canal, cidade, uf, f"CC{codigo}"),
            )
        for sku, descricao, categoria, marca, preco, custo in PRODUTOS:
            executar(
                conexao,
                """
                INSERT INTO produto (sku, descricao, categoria, marca, preco_lista,
                                     custo_medio, peso_kg, publicar_marketplace)
                VALUES (%s, %s, %s, %s, %s, %s, %s, 1)
                ON DUPLICATE KEY UPDATE preco_lista = VALUES(preco_lista)
                """,
                (
                    sku,
                    descricao,
                    categoria,
                    marca,
                    preco,
                    custo,
                    round(aleatorio.uniform(0.3, 25), 3),
                ),
            )
        for indice in range(1, 41):
            executar(
                conexao,
                """
                INSERT INTO cliente (documento, nome, tipo_pessoa, cidade, uf)
                VALUES (%s, %s, %s, %s, %s)
                ON DUPLICATE KEY UPDATE nome = VALUES(nome)
                """,
                (
                    f"{10000000000 + indice}",
                    f"Cliente Teste {indice:03d}",
                    "PF" if indice % 4 else "PJ",
                    "Belo Horizonte",
                    "MG",
                ),
            )
        conexao.commit()

        lojas = _ids(conexao, "SELECT id, canal FROM loja")
        produtos = _ids(conexao, "SELECT id, preco_lista, custo_medio FROM produto")
        clientes = [linha["id"] for linha in _consulta(conexao, "SELECT id FROM cliente")]

        for dia_offset in range(dias, 0, -1):
            dia = date.today() - timedelta(days=dia_offset)
            _entradas_estoque(conexao, aleatorio, lojas, produtos, dia)
            for sequencia in range(vendas_por_dia):
                _venda_completa(conexao, aleatorio, lojas, produtos, clientes, dia, sequencia)
                total_vendas += 1
            conexao.commit()

        _atualizar_saldos(conexao)
        conexao.commit()

    logger.info("seed concluído: %s vendas em %s dias", total_vendas, dias)
    return total_vendas


def _consulta(conexao, sql: str) -> list[dict]:
    with conexao.cursor() as cursor:
        cursor.execute(sql)
        return list(cursor.fetchall())


def _ids(conexao, sql: str) -> list[dict]:
    return _consulta(conexao, sql)


def _entradas_estoque(conexao, aleatorio, lojas, produtos, dia: date) -> None:
    for loja in lojas:
        for produto in aleatorio.sample(produtos, k=3):
            quantidade = aleatorio.randint(10, 60)
            executar(
                conexao,
                """
                INSERT INTO estoque_movimento (loja_id, produto_id, tipo, origem, documento,
                                               quantidade, custo_unitario, data_movimento)
                VALUES (%s, %s, 'ENTRADA', 'COMPRA', %s, %s, %s, %s)
                """,
                (
                    loja["id"],
                    produto["id"],
                    f"NFC-{dia:%Y%m%d}-{loja['id']}",
                    quantidade,
                    produto["custo_medio"],
                    datetime.combine(dia, datetime.min.time()) + timedelta(hours=7),
                ),
            )


def _venda_completa(
    conexao, aleatorio, lojas, produtos, clientes, dia: date, sequencia: int
) -> None:
    loja = aleatorio.choice(lojas)
    canal = loja["canal"]
    momento = datetime.combine(dia, datetime.min.time()) + timedelta(
        hours=aleatorio.randint(8, 21), minutes=aleatorio.randint(0, 59)
    )
    status = "CANCELADA" if aleatorio.random() < 0.05 else "FATURADA"
    itens = [
        (produto, aleatorio.randint(1, 5))
        for produto in aleatorio.sample(produtos, k=aleatorio.randint(1, 4))
    ]
    valor_bruto = sum(float(produto["preco_lista"]) * quantidade for produto, quantidade in itens)
    desconto = round(valor_bruto * aleatorio.choice([0, 0, 0.05, 0.1]), 2)
    frete = round(aleatorio.uniform(0, 45), 2) if canal != "LOJA_FISICA" else 0.0
    total = round(valor_bruto - desconto + frete, 2)

    venda_id = _inserir(
        conexao,
        """
        INSERT INTO venda (numero, loja_id, cliente_id, canal, marketplace, vendedor, status,
                           data_venda, valor_bruto, valor_desconto, valor_frete, valor_total)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        """,
        (
            f"{dia:%Y%m%d}-{loja['id']}-{sequencia:03d}",
            loja["id"],
            aleatorio.choice(clientes),
            canal,
            aleatorio.choice(MARKETPLACES) if canal == "MARKETPLACE" else None,
            f"Vendedor {aleatorio.randint(1, 6)}",
            status,
            momento,
            round(valor_bruto, 2),
            desconto,
            frete,
            total,
        ),
    )

    for indice, (produto, quantidade) in enumerate(itens, start=1):
        valor_item = round(float(produto["preco_lista"]) * quantidade, 2)
        executar(
            conexao,
            """
            INSERT INTO venda_item (venda_id, sequencia, produto_id, quantidade,
                                    preco_unitario, valor_desconto, valor_total, custo_unitario)
            VALUES (%s, %s, %s, %s, %s, 0, %s, %s)
            """,
            (
                venda_id,
                indice,
                produto["id"],
                quantidade,
                produto["preco_lista"],
                valor_item,
                produto["custo_medio"],
            ),
        )
        executar(
            conexao,
            """
            INSERT INTO estoque_movimento (loja_id, produto_id, tipo, origem, documento,
                                           venda_id, quantidade, custo_unitario, data_movimento)
            VALUES (%s, %s, 'SAIDA', 'VENDA', %s, %s, %s, %s, %s)
            """,
            (
                loja["id"],
                produto["id"],
                f"VD-{venda_id}",
                venda_id,
                quantidade,
                produto["custo_medio"],
                momento,
            ),
        )

    if status == "CANCELADA":
        return

    # Um único sorteio decide liquidação, valor pago e data: um título LIQUIDADO sempre
    # tem `liquidado_em` e `valor_pago`, como no ERP.
    liquidado = aleatorio.random() < 0.8
    titulo_id = _inserir(
        conexao,
        """
        INSERT INTO titulo_financeiro (tipo, loja_id, venda_id, documento, parcela, natureza,
                                       valor_original, valor_pago, emissao, vencimento,
                                       liquidado_em, status)
        VALUES ('RECEBER', %s, %s, %s, 1, 'Venda de mercadoria', %s, %s, %s, %s, %s, %s)
        """,
        (
            loja["id"],
            venda_id,
            f"TIT-{venda_id}",
            total,
            total if liquidado else 0,
            dia,
            dia + timedelta(days=aleatorio.choice([0, 15, 30, 45])),
            momento if liquidado else None,
            "LIQUIDADO" if liquidado else "ABERTO",
        ),
    )

    forma = aleatorio.choice(FORMAS)
    taxa = round(total * (0.029 if forma == "CREDITO" else 0.01 if forma == "DEBITO" else 0), 2)
    executar(
        conexao,
        """
        INSERT INTO pagamento (titulo_id, venda_id, loja_id, forma, bandeira, adquirente,
                               parcelas, valor, valor_taxa, status, data_pagamento, conciliado_em)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        """,
        (
            titulo_id,
            venda_id,
            loja["id"],
            forma,
            "VISA" if forma in ("CREDITO", "DEBITO") else None,
            "Cielo" if forma in ("CREDITO", "DEBITO") else None,
            aleatorio.choice([1, 1, 2, 3]) if forma == "CREDITO" else 1,
            total,
            taxa,
            "ESTORNADO" if aleatorio.random() < 0.02 else "CAPTURADO",
            momento,
            momento + timedelta(days=1) if aleatorio.random() < 0.7 else None,
        ),
    )

    expedido = momento + timedelta(hours=aleatorio.randint(2, 30))
    entregue = expedido + timedelta(days=aleatorio.randint(1, 6))
    previsao = (expedido + timedelta(days=aleatorio.randint(2, 5))).date()
    expedicao_id = _inserir(
        conexao,
        """
        INSERT INTO expedicao (venda_id, loja_id, transportadora, modalidade, status, rastreio,
                               peso_kg, volumes, valor_frete, separado_em, expedido_em,
                               previsao_entrega, entregue_em)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        """,
        (
            venda_id,
            loja["id"],
            aleatorio.choice(TRANSPORTADORAS),
            aleatorio.choice(["CIF", "FOB", "RETIRA"]),
            "ENTREGUE" if entregue.date() <= date.today() else "EM_TRANSITO",
            f"BR{venda_id:08d}",
            round(aleatorio.uniform(1, 80), 3),
            aleatorio.randint(1, 4),
            frete,
            momento + timedelta(hours=1),
            expedido,
            previsao,
            entregue if entregue.date() <= date.today() else None,
        ),
    )

    tributos = round(total * 0.18, 2)
    executar(
        conexao,
        """
        INSERT INTO nota_fiscal (venda_id, expedicao_id, loja_id, modelo, serie, numero,
                                 chave_acesso, tipo_operacao, natureza_op, cfop, status,
                                 valor_produtos, valor_frete, valor_icms, valor_pis,
                                 valor_cofins, valor_total, emitida_em)
        VALUES (%s, %s, %s, %s, '001', %s, %s, 'SAIDA', 'Venda de mercadoria', '5102', %s,
                %s, %s, %s, %s, %s, %s, %s)
        """,
        (
            venda_id,
            expedicao_id,
            loja["id"],
            "NFE" if canal != "LOJA_FISICA" else "NFCE",
            venda_id,
            _chave_acesso(dia, venda_id),
            "AUTORIZADA" if aleatorio.random() < 0.97 else "REJEITADA",
            round(valor_bruto, 2),
            frete,
            tributos,
            round(total * 0.0165, 2),
            round(total * 0.076, 2),
            total,
            momento + timedelta(minutes=5),
        ),
    )


def _chave_acesso(dia: date, venda_id: int) -> str:
    """Chave de 44 dígitos no formato da NF-e (UF+AAMM+CNPJ+modelo+série+número+...)."""
    base = f"31{dia:%y%m}1234567800019955001{venda_id:09d}1{venda_id:08d}"
    return base[:44].ljust(44, "0")


def _atualizar_saldos(conexao) -> None:
    executar(
        conexao,
        """
        INSERT INTO estoque_saldo (loja_id, produto_id, quantidade, reservado)
        SELECT loja_id, produto_id,
               SUM(CASE WHEN tipo IN ('ENTRADA', 'DEVOLUCAO') THEN quantidade ELSE -quantidade END),
               0
          FROM estoque_movimento
         GROUP BY loja_id, produto_id
        ON DUPLICATE KEY UPDATE quantidade = VALUES(quantidade)
        """,
    )


def _inserir(conexao, sql: str, parametros: tuple) -> int:
    with conexao.cursor() as cursor:
        cursor.execute(sql, parametros)
        return int(cursor.lastrowid)
