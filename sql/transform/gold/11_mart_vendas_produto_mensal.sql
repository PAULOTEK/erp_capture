-- Curva de produto por mês/loja: base do ranking ABC e do sortimento do marketplace.
-- O DELETE da janela vem antes do INSERT: um grupo que deixou de existir em silver
-- (ex.: todas as vendas do produto canceladas) precisa sair do mart, e
-- `ON DUPLICATE KEY UPDATE` sozinho nunca remove linha.
DELETE FROM erp_gold.mart_vendas_produto_mensal
 WHERE ano_mes >= DATE_FORMAT(%(desde_data)s, '%%Y-%%m');
INSERT INTO erp_gold.mart_vendas_produto_mensal
  (ano_mes, loja_id, produto_id, quantidade, valor_liquido, custo_total, margem_bruta)
SELECT
  DATE_FORMAT(data_venda, '%%Y-%%m'),
  loja_id,
  produto_id,
  SUM(quantidade),
  SUM(valor_liquido),
  SUM(custo_total),
  SUM(margem_bruta)
FROM erp_silver.fato_venda_item
WHERE data_venda >= %(desde_data)s
  AND status_venda NOT IN ('CANCELADA', 'DEVOLVIDA')
GROUP BY 1, 2, 3
ON DUPLICATE KEY UPDATE
  quantidade    = VALUES(quantidade),
  valor_liquido = VALUES(valor_liquido),
  custo_total   = VALUES(custo_total),
  margem_bruta  = VALUES(margem_bruta)
