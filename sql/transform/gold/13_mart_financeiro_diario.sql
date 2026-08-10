-- Acompanhamento financeiro diário: recebimento, taxas de adquirente e conciliação.
-- O DELETE da janela vem antes do INSERT: um grupo que deixou de existir em silver
-- (ex.: todas as vendas do produto canceladas) precisa sair do mart, e
-- `ON DUPLICATE KEY UPDATE` sozinho nunca remove linha.
DELETE FROM erp_gold.mart_financeiro_diario WHERE data >= %(desde_data)s;
INSERT INTO erp_gold.mart_financeiro_diario
  (data, loja_id, recebido_bruto, taxas, recebido_liquido, estornos, qtd_pagamentos,
   pct_conciliado)
SELECT
  data_pagamento,
  loja_id,
  SUM(CASE WHEN status IN ('ESTORNADO', 'NEGADO') THEN 0 ELSE valor END),
  SUM(CASE WHEN status IN ('ESTORNADO', 'NEGADO') THEN 0 ELSE valor_taxa END),
  SUM(valor_liquido),
  SUM(CASE WHEN status = 'ESTORNADO' THEN valor ELSE 0 END),
  COUNT(*),
  ROUND(100.0 * SUM(conciliado) / NULLIF(COUNT(*), 0), 2)
FROM erp_silver.fato_pagamento
WHERE data_pagamento >= %(desde_data)s
GROUP BY data_pagamento, loja_id
ON DUPLICATE KEY UPDATE
  recebido_bruto   = VALUES(recebido_bruto),
  taxas            = VALUES(taxas),
  recebido_liquido = VALUES(recebido_liquido),
  estornos         = VALUES(estornos),
  qtd_pagamentos   = VALUES(qtd_pagamentos),
  pct_conciliado   = VALUES(pct_conciliado)
