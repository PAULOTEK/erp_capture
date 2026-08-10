-- Vendas por dia/loja/canal. Recalculado para a janela a partir de %(desde_data)s.
-- O DELETE da janela vem antes do INSERT: um grupo que deixou de existir em silver
-- (ex.: todas as vendas do produto canceladas) precisa sair do mart, e
-- `ON DUPLICATE KEY UPDATE` sozinho nunca remove linha.
DELETE FROM erp_gold.mart_vendas_diarias WHERE data >= %(desde_data)s;
INSERT INTO erp_gold.mart_vendas_diarias
  (data, loja_id, canal, qtd_vendas, qtd_itens, valor_bruto, valor_desconto, valor_liquido,
   custo_total, margem_bruta, ticket_medio, qtd_cancelada, valor_cancelado)
SELECT
  data_venda,
  loja_id,
  canal,
  COUNT(DISTINCT venda_id),
  SUM(quantidade),
  SUM(valor_bruto),
  SUM(valor_desconto),
  SUM(valor_liquido),
  SUM(custo_total),
  SUM(margem_bruta),
  ROUND(SUM(valor_liquido) / NULLIF(COUNT(DISTINCT venda_id), 0), 2),
  COUNT(DISTINCT CASE WHEN status_venda IN ('CANCELADA', 'DEVOLVIDA') THEN venda_id END),
  SUM(CASE WHEN status_venda IN ('CANCELADA', 'DEVOLVIDA')
           THEN valor_bruto - valor_desconto ELSE 0 END)
FROM erp_silver.fato_venda_item
WHERE data_venda >= %(desde_data)s
GROUP BY data_venda, loja_id, canal
ON DUPLICATE KEY UPDATE
  qtd_vendas      = VALUES(qtd_vendas),
  qtd_itens       = VALUES(qtd_itens),
  valor_bruto     = VALUES(valor_bruto),
  valor_desconto  = VALUES(valor_desconto),
  valor_liquido   = VALUES(valor_liquido),
  custo_total     = VALUES(custo_total),
  margem_bruta    = VALUES(margem_bruta),
  ticket_medio    = VALUES(ticket_medio),
  qtd_cancelada   = VALUES(qtd_cancelada),
  valor_cancelado = VALUES(valor_cancelado)
