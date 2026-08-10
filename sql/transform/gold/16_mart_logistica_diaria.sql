-- Saída da logística por dia/loja/transportadora, com SLA de entrega.
-- O DELETE da janela vem antes do INSERT: um grupo que deixou de existir em silver
-- (ex.: todas as vendas do produto canceladas) precisa sair do mart, e
-- `ON DUPLICATE KEY UPDATE` sozinho nunca remove linha.
DELETE FROM erp_gold.mart_logistica_diaria WHERE data >= %(desde_data)s;
INSERT INTO erp_gold.mart_logistica_diaria
  (data, loja_id, transportadora, qtd_expedicoes, qtd_entregues, qtd_no_prazo,
   qtd_devolvidas, peso_total_kg, valor_frete, media_dias_transito, pct_sla)
SELECT
  data_expedicao,
  loja_id,
  COALESCE(transportadora, 'NAO_INFORMADA'),
  COUNT(*),
  SUM(CASE WHEN status = 'ENTREGUE' THEN 1 ELSE 0 END),
  SUM(CASE WHEN entregue_no_prazo = 1 THEN 1 ELSE 0 END),
  SUM(CASE WHEN status IN ('DEVOLVIDO', 'EXTRAVIADO') THEN 1 ELSE 0 END),
  COALESCE(SUM(peso_kg), 0),
  SUM(valor_frete),
  ROUND(AVG(dias_transito), 2),
  ROUND(100.0 * SUM(CASE WHEN entregue_no_prazo = 1 THEN 1 ELSE 0 END)
        / NULLIF(SUM(CASE WHEN entregue_no_prazo IS NOT NULL THEN 1 ELSE 0 END), 0), 2)
FROM erp_silver.fato_expedicao
WHERE data_expedicao IS NOT NULL
  AND data_expedicao >= %(desde_data)s
GROUP BY data_expedicao, loja_id, COALESCE(transportadora, 'NAO_INFORMADA')
ON DUPLICATE KEY UPDATE
  qtd_expedicoes      = VALUES(qtd_expedicoes),
  qtd_entregues       = VALUES(qtd_entregues),
  qtd_no_prazo        = VALUES(qtd_no_prazo),
  qtd_devolvidas      = VALUES(qtd_devolvidas),
  peso_total_kg       = VALUES(peso_total_kg),
  valor_frete         = VALUES(valor_frete),
  media_dias_transito = VALUES(media_dias_transito),
  pct_sla             = VALUES(pct_sla)
