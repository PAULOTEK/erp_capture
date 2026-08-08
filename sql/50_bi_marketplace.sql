-- Camada de consumo: views que o BI e o marketplace leem.
-- Só estas views são liberadas para a conta `bi_reader` (ver docs/SEGURANCA_REDE.md).
-- Nomes com prefixo `erp_bi_` (BI) e `erp_marketplace_` (publicação de catálogo).

USE erp_gold;

-- ------------------------------------------------------------------ BI: vendas
CREATE OR REPLACE VIEW erp_bi_vendas AS
SELECT
  m.data,
  YEAR(m.data)  AS ano,
  MONTH(m.data) AS mes,
  DATE_FORMAT(m.data, '%Y-%m') AS ano_mes,
  m.loja_id,
  l.codigo AS loja_codigo,
  l.nome   AS loja_nome,
  l.cidade,
  l.uf,
  m.canal,
  m.qtd_vendas,
  m.qtd_itens,
  m.valor_bruto,
  m.valor_desconto,
  m.valor_liquido,
  m.custo_total,
  m.margem_bruta,
  ROUND(100.0 * m.margem_bruta / NULLIF(m.valor_liquido, 0), 2) AS pct_margem,
  m.ticket_medio,
  m.qtd_cancelada,
  m.valor_cancelado
FROM mart_vendas_diarias m
LEFT JOIN erp_silver.dim_loja l ON l.loja_id = m.loja_id;

CREATE OR REPLACE VIEW erp_bi_vendas_produto AS
SELECT
  m.ano_mes,
  m.loja_id,
  l.nome AS loja_nome,
  m.produto_id,
  p.sku,
  p.descricao,
  p.categoria,
  p.marca,
  m.quantidade,
  m.valor_liquido,
  m.custo_total,
  m.margem_bruta,
  ROUND(100.0 * m.margem_bruta / NULLIF(m.valor_liquido, 0), 2) AS pct_margem
FROM mart_vendas_produto_mensal m
LEFT JOIN erp_silver.dim_produto p ON p.produto_id = m.produto_id
LEFT JOIN erp_silver.dim_loja    l ON l.loja_id    = m.loja_id;

-- ------------------------------------------------------------------ BI: estoque
CREATE OR REPLACE VIEW erp_bi_estoque_movimento AS
SELECT
  m.data,
  m.loja_id,
  l.nome AS loja_nome,
  m.qtd_entrada,
  m.qtd_saida,
  m.qtd_transferencia,
  m.qtd_ajuste,
  m.qtd_devolucao,
  m.valor_entrada,
  m.valor_saida,
  m.saldo_movimento
FROM mart_estoque_diario m
LEFT JOIN erp_silver.dim_loja l ON l.loja_id = m.loja_id;

CREATE OR REPLACE VIEW erp_bi_estoque_posicao AS
SELECT
  s.loja_id,
  l.nome AS loja_nome,
  s.produto_id,
  p.sku,
  p.descricao,
  p.categoria,
  s.quantidade,
  s.reservado,
  s.disponivel,
  p.custo_medio,
  ROUND(s.quantidade * p.custo_medio, 2) AS valor_estoque,
  s.atualizado_em
FROM erp_silver.fato_estoque_saldo s
LEFT JOIN erp_silver.dim_produto p ON p.produto_id = s.produto_id
LEFT JOIN erp_silver.dim_loja    l ON l.loja_id    = s.loja_id;

-- ------------------------------------------------------------------ BI: financeiro
CREATE OR REPLACE VIEW erp_bi_financeiro AS
SELECT
  f.data,
  f.loja_id,
  l.nome AS loja_nome,
  f.recebido_bruto,
  f.taxas,
  f.recebido_liquido,
  f.estornos,
  f.qtd_pagamentos,
  f.pct_conciliado
FROM mart_financeiro_diario f
LEFT JOIN erp_silver.dim_loja l ON l.loja_id = f.loja_id;

CREATE OR REPLACE VIEW erp_bi_financeiro_formas AS
SELECT
  f.data,
  f.loja_id,
  l.nome AS loja_nome,
  f.forma,
  f.valor,
  f.valor_taxa,
  f.qtd,
  ROUND(100.0 * f.valor_taxa / NULLIF(f.valor, 0), 2) AS pct_taxa
FROM mart_financeiro_formas f
LEFT JOIN erp_silver.dim_loja l ON l.loja_id = f.loja_id;

CREATE OR REPLACE VIEW erp_bi_financeiro_aging AS
SELECT
  a.data_referencia,
  a.loja_id,
  l.nome AS loja_nome,
  a.tipo,
  a.faixa,
  a.qtd_titulos,
  a.valor_saldo
FROM mart_financeiro_aging a
LEFT JOIN erp_silver.dim_loja l ON l.loja_id = a.loja_id;

-- ------------------------------------------------------------------ BI: logística e fiscal
CREATE OR REPLACE VIEW erp_bi_logistica AS
SELECT
  g.data,
  g.loja_id,
  l.nome AS loja_nome,
  g.transportadora,
  g.qtd_expedicoes,
  g.qtd_entregues,
  g.qtd_no_prazo,
  g.qtd_devolvidas,
  g.peso_total_kg,
  g.valor_frete,
  g.media_dias_transito,
  g.pct_sla
FROM mart_logistica_diaria g
LEFT JOIN erp_silver.dim_loja l ON l.loja_id = g.loja_id;

CREATE OR REPLACE VIEW erp_bi_fiscal AS
SELECT
  f.data,
  f.loja_id,
  l.nome AS loja_nome,
  f.modelo,
  f.qtd_notas,
  f.qtd_autorizadas,
  f.qtd_canceladas,
  f.qtd_rejeitadas,
  f.valor_total,
  f.valor_tributos,
  ROUND(100.0 * f.qtd_autorizadas / NULLIF(f.qtd_notas, 0), 2) AS pct_autorizacao
FROM mart_fiscal_diario f
LEFT JOIN erp_silver.dim_loja l ON l.loja_id = f.loja_id;

-- Painel único para a diretoria: um registro por dia/loja com os cinco blocos.
CREATE OR REPLACE VIEW erp_bi_painel_diretoria AS
SELECT
  d.data,
  d.loja_id,
  l.nome AS loja_nome,
  d.valor_liquido       AS vendas_liquidas,
  d.margem_bruta,
  d.qtd_vendas,
  d.ticket_medio,
  COALESCE(f.recebido_liquido, 0) AS recebido_liquido,
  COALESCE(e.saldo_movimento, 0)  AS saldo_estoque_movimento,
  COALESCE(g.qtd_expedicoes, 0)   AS expedicoes,
  g.pct_sla                       AS sla_logistica,
  COALESCE(n.qtd_autorizadas, 0)  AS notas_autorizadas,
  COALESCE(n.valor_tributos, 0)   AS tributos
FROM mart_vendas_diarias d
LEFT JOIN erp_silver.dim_loja l ON l.loja_id = d.loja_id
LEFT JOIN mart_financeiro_diario f ON f.data = d.data AND f.loja_id = d.loja_id
LEFT JOIN mart_estoque_diario    e ON e.data = d.data AND e.loja_id = d.loja_id
LEFT JOIN (
  SELECT data, loja_id, SUM(qtd_expedicoes) qtd_expedicoes, AVG(pct_sla) pct_sla
  FROM mart_logistica_diaria GROUP BY data, loja_id
) g ON g.data = d.data AND g.loja_id = d.loja_id
LEFT JOIN (
  SELECT data, loja_id, SUM(qtd_autorizadas) qtd_autorizadas, SUM(valor_tributos) valor_tributos
  FROM mart_fiscal_diario GROUP BY data, loja_id
) n ON n.data = d.data AND n.loja_id = d.loja_id;

-- ------------------------------------------------------------------ marketplace
-- Catálogo publicável: só produto ativo, marcado para publicação e com preço válido.
CREATE OR REPLACE VIEW erp_marketplace_catalogo AS
SELECT
  p.produto_id,
  p.sku,
  p.ean,
  p.descricao,
  p.categoria,
  p.marca,
  p.unidade,
  p.ncm,
  p.peso_kg,
  p.preco_lista AS preco_venda,
  p.atualizado_em
FROM erp_silver.dim_produto p
WHERE p.ativo = 1
  AND p.publicar_marketplace = 1
  AND p.preco_lista > 0;

-- Estoque consolidado para publicação (soma das lojas habilitadas ao canal).
CREATE OR REPLACE VIEW erp_marketplace_estoque AS
SELECT
  c.produto_id,
  c.sku,
  c.preco_venda,
  COALESCE(SUM(s.disponivel), 0) AS quantidade_disponivel,
  CASE WHEN COALESCE(SUM(s.disponivel), 0) > 0 THEN 'DISPONIVEL' ELSE 'INDISPONIVEL' END AS situacao,
  MAX(s.atualizado_em) AS estoque_atualizado_em
FROM erp_marketplace_catalogo c
LEFT JOIN erp_silver.fato_estoque_saldo s ON s.produto_id = c.produto_id
LEFT JOIN erp_silver.dim_loja l ON l.loja_id = s.loja_id
                              AND l.ativo = 1
                              AND l.canal IN ('MARKETPLACE', 'ECOMMERCE', 'LOJA_FISICA')
GROUP BY c.produto_id, c.sku, c.preco_venda;

-- Desempenho por marketplace: o que cada canal vendeu.
CREATE OR REPLACE VIEW erp_marketplace_vendas AS
SELECT
  data_venda AS data,
  COALESCE(marketplace, 'PROPRIO') AS marketplace,
  loja_id,
  COUNT(DISTINCT venda_id) AS qtd_pedidos,
  SUM(quantidade)          AS qtd_itens,
  SUM(valor_liquido)       AS valor_liquido,
  SUM(margem_bruta)        AS margem_bruta
FROM erp_silver.fato_venda_item
WHERE canal IN ('MARKETPLACE', 'ECOMMERCE')
GROUP BY data_venda, COALESCE(marketplace, 'PROPRIO'), loja_id;

-- Saúde do pipeline: atraso de cada tabela e última execução de cada job.
CREATE OR REPLACE VIEW erp_bi_pipeline_saude AS
SELECT
  c.tabela,
  c.watermark,
  TIMESTAMPDIFF(MINUTE, c.watermark, NOW()) AS atraso_minutos,
  c.linhas_ultimo,
  c.atualizado_em
FROM erp_bronze._captura_controle c;
