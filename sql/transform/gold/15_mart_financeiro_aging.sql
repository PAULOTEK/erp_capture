-- Aging de contas a receber/pagar na data de hoje. Snapshot diário: a diretoria compara
-- a evolução da inadimplência sem depender de consulta ao vivo.
-- O DELETE da janela vem antes do INSERT: um grupo que deixou de existir em silver
-- (ex.: a faixa de atraso que ficou vazia) precisa sair do mart, e
-- `ON DUPLICATE KEY UPDATE` sozinho nunca remove linha.
DELETE FROM erp_gold.mart_financeiro_aging WHERE data_referencia = CURDATE();
INSERT INTO erp_gold.mart_financeiro_aging
  (data_referencia, loja_id, tipo, faixa, qtd_titulos, valor_saldo)
SELECT
  CURDATE(),
  loja_id,
  tipo,
  CASE
    WHEN vencimento >= CURDATE() THEN 'A_VENCER'
    WHEN dias_atraso BETWEEN 1 AND 30  THEN '1_30'
    WHEN dias_atraso BETWEEN 31 AND 60 THEN '31_60'
    WHEN dias_atraso BETWEEN 61 AND 90 THEN '61_90'
    ELSE 'ACIMA_90'
  END,
  COUNT(*),
  SUM(valor_saldo)
FROM erp_silver.fato_titulo_financeiro
WHERE status IN ('ABERTO', 'PARCIAL')
GROUP BY 1, 2, 3, 4
ON DUPLICATE KEY UPDATE
  qtd_titulos = VALUES(qtd_titulos),
  valor_saldo = VALUES(valor_saldo)
