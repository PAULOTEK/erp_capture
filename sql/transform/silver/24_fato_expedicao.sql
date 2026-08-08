-- fato_expedicao <- bronze.expedicao
-- SLA de entrega: `entregue_no_prazo` só é definido quando há entrega e previsão.
INSERT INTO erp_silver.fato_expedicao
  (expedicao_id, venda_id, loja_id, transportadora, modalidade, status, rastreio, peso_kg,
   volumes, valor_frete, data_expedicao, previsao_entrega, data_entrega, horas_separacao,
   dias_transito, entregue_no_prazo, atualizado_em)
SELECT
  CAST(JSON_VALUE(payload, '$.id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.venda_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.loja_id') AS UNSIGNED),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.transportadora'), '')), ''),
  COALESCE(JSON_VALUE(payload, '$.modalidade'), 'CIF'),
  JSON_VALUE(payload, '$.status'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.rastreio'), '')), ''),
  CAST(JSON_VALUE(payload, '$.peso_kg') AS DECIMAL(10,3)),
  COALESCE(CAST(JSON_VALUE(payload, '$.volumes') AS UNSIGNED), 1),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_frete') AS DECIMAL(14,2)), 0),
  DATE(CAST(JSON_VALUE(payload, '$.expedido_em') AS DATETIME(6))),
  CAST(JSON_VALUE(payload, '$.previsao_entrega') AS DATE),
  DATE(CAST(JSON_VALUE(payload, '$.entregue_em') AS DATETIME(6))),
  ROUND(TIMESTAMPDIFF(MINUTE,
        CAST(JSON_VALUE(payload, '$.separado_em') AS DATETIME(6)),
        CAST(JSON_VALUE(payload, '$.expedido_em') AS DATETIME(6))) / 60.0, 2),
  DATEDIFF(DATE(CAST(JSON_VALUE(payload, '$.entregue_em') AS DATETIME(6))),
           DATE(CAST(JSON_VALUE(payload, '$.expedido_em') AS DATETIME(6)))),
  CASE
    WHEN JSON_VALUE(payload, '$.entregue_em') IS NULL
      OR JSON_VALUE(payload, '$.previsao_entrega') IS NULL THEN NULL
    WHEN DATE(CAST(JSON_VALUE(payload, '$.entregue_em') AS DATETIME(6)))
         <= CAST(JSON_VALUE(payload, '$.previsao_entrega') AS DATE) THEN 1
    ELSE 0
  END,
  CAST(JSON_VALUE(payload, '$.atualizado_em') AS DATETIME(6))
FROM erp_bronze.vw_registro_atual
WHERE _tabela = 'expedicao'
  AND _op <> 'D'
  AND JSON_VALUE(payload, '$.deletado_em') IS NULL
  AND _ingest_ts > %(desde)s
ON DUPLICATE KEY UPDATE
  venda_id          = VALUES(venda_id),
  loja_id           = VALUES(loja_id),
  transportadora    = VALUES(transportadora),
  modalidade        = VALUES(modalidade),
  status            = VALUES(status),
  rastreio          = VALUES(rastreio),
  peso_kg           = VALUES(peso_kg),
  volumes           = VALUES(volumes),
  valor_frete       = VALUES(valor_frete),
  data_expedicao    = VALUES(data_expedicao),
  previsao_entrega  = VALUES(previsao_entrega),
  data_entrega      = VALUES(data_entrega),
  horas_separacao   = VALUES(horas_separacao),
  dias_transito     = VALUES(dias_transito),
  entregue_no_prazo = VALUES(entregue_no_prazo),
  atualizado_em     = VALUES(atualizado_em)
