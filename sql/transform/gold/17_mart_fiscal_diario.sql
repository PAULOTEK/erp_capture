-- Geração de notas por dia/loja/modelo, com rejeições e tributos.
-- O DELETE da janela vem antes do INSERT: um grupo que deixou de existir em silver
-- (ex.: todas as vendas do produto canceladas) precisa sair do mart, e
-- `ON DUPLICATE KEY UPDATE` sozinho nunca remove linha.
DELETE FROM erp_gold.mart_fiscal_diario WHERE data >= %(desde_data)s;
INSERT INTO erp_gold.mart_fiscal_diario
  (data, loja_id, modelo, qtd_notas, qtd_autorizadas, qtd_canceladas, qtd_rejeitadas,
   valor_total, valor_tributos)
SELECT
  data_emissao,
  loja_id,
  modelo,
  COUNT(*),
  SUM(CASE WHEN status = 'AUTORIZADA' THEN 1 ELSE 0 END),
  SUM(CASE WHEN status = 'CANCELADA'  THEN 1 ELSE 0 END),
  SUM(CASE WHEN status IN ('REJEITADA', 'DENEGADA') THEN 1 ELSE 0 END),
  SUM(CASE WHEN status = 'AUTORIZADA' THEN valor_total ELSE 0 END),
  SUM(CASE WHEN status = 'AUTORIZADA' THEN valor_tributos ELSE 0 END)
FROM erp_silver.fato_nota_fiscal
WHERE data_emissao IS NOT NULL
  AND data_emissao >= %(desde_data)s
GROUP BY data_emissao, loja_id, modelo
ON DUPLICATE KEY UPDATE
  qtd_notas       = VALUES(qtd_notas),
  qtd_autorizadas = VALUES(qtd_autorizadas),
  qtd_canceladas  = VALUES(qtd_canceladas),
  qtd_rejeitadas  = VALUES(qtd_rejeitadas),
  valor_total     = VALUES(valor_total),
  valor_tributos  = VALUES(valor_tributos)
