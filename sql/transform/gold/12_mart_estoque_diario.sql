-- Entradas e saídas de estoque por dia/loja (inclui transferências entre lojas).
-- O DELETE da janela vem antes do INSERT: um grupo que deixou de existir em silver
-- (ex.: todas as vendas do produto canceladas) precisa sair do mart, e
-- `ON DUPLICATE KEY UPDATE` sozinho nunca remove linha.
DELETE FROM erp_gold.mart_estoque_diario WHERE data >= %(desde_data)s;
INSERT INTO erp_gold.mart_estoque_diario
  (data, loja_id, qtd_entrada, qtd_saida, qtd_transferencia, qtd_ajuste, qtd_devolucao,
   valor_entrada, valor_saida, saldo_movimento)
SELECT
  data_movimento,
  loja_id,
  SUM(CASE WHEN tipo = 'ENTRADA'        THEN quantidade ELSE 0 END),
  SUM(CASE WHEN tipo = 'SAIDA'          THEN quantidade ELSE 0 END),
  SUM(CASE WHEN tipo = 'TRANSFERENCIA'  THEN quantidade ELSE 0 END),
  SUM(CASE WHEN tipo IN ('AJUSTE', 'INVENTARIO') THEN quantidade ELSE 0 END),
  SUM(CASE WHEN tipo = 'DEVOLUCAO'      THEN quantidade ELSE 0 END),
  SUM(CASE WHEN eh_entrada = 1 THEN valor_movimento ELSE 0 END),
  SUM(CASE WHEN eh_entrada = 0 THEN valor_movimento ELSE 0 END),
  SUM(quantidade_sinal)
FROM erp_silver.fato_estoque_mov
WHERE data_movimento >= %(desde_data)s
GROUP BY data_movimento, loja_id
ON DUPLICATE KEY UPDATE
  qtd_entrada       = VALUES(qtd_entrada),
  qtd_saida         = VALUES(qtd_saida),
  qtd_transferencia = VALUES(qtd_transferencia),
  qtd_ajuste        = VALUES(qtd_ajuste),
  qtd_devolucao     = VALUES(qtd_devolucao),
  valor_entrada     = VALUES(valor_entrada),
  valor_saida       = VALUES(valor_saida),
  saldo_movimento   = VALUES(saldo_movimento)
