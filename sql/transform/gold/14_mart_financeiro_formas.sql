-- Mix de formas de pagamento por dia/loja (fechamento de caixa e negociação de taxas).
-- O DELETE da janela vem antes do INSERT: um grupo que deixou de existir em silver
-- (ex.: todas as vendas do produto canceladas) precisa sair do mart, e
-- `ON DUPLICATE KEY UPDATE` sozinho nunca remove linha.
DELETE FROM erp_gold.mart_financeiro_formas WHERE data >= %(desde_data)s;
INSERT INTO erp_gold.mart_financeiro_formas
  (data, loja_id, forma, valor, valor_taxa, qtd)
SELECT
  data_pagamento,
  loja_id,
  forma,
  SUM(CASE WHEN status IN ('ESTORNADO', 'NEGADO') THEN 0 ELSE valor END),
  SUM(CASE WHEN status IN ('ESTORNADO', 'NEGADO') THEN 0 ELSE valor_taxa END),
  COUNT(*)
FROM erp_silver.fato_pagamento
WHERE data_pagamento >= %(desde_data)s
GROUP BY data_pagamento, loja_id, forma
ON DUPLICATE KEY UPDATE
  valor      = VALUES(valor),
  valor_taxa = VALUES(valor_taxa),
  qtd        = VALUES(qtd)
