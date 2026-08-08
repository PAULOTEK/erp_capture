-- fato_pagamento <- bronze.pagamento
-- Estorno/negado entram com valor_liquido zerado para não inflar o recebido do dia.
INSERT INTO erp_silver.fato_pagamento
  (pagamento_id, data_pagamento, loja_id, venda_id, titulo_id, forma, bandeira, adquirente,
   parcelas, status, valor, valor_taxa, valor_liquido, conciliado, atualizado_em)
SELECT
  CAST(JSON_VALUE(payload, '$.id') AS UNSIGNED),
  DATE(CAST(JSON_VALUE(payload, '$.data_pagamento') AS DATETIME(6))),
  CAST(JSON_VALUE(payload, '$.loja_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.venda_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.titulo_id') AS UNSIGNED),
  JSON_VALUE(payload, '$.forma'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.bandeira'), '')), ''),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.adquirente'), '')), ''),
  COALESCE(CAST(JSON_VALUE(payload, '$.parcelas') AS UNSIGNED), 1),
  JSON_VALUE(payload, '$.status'),
  CAST(JSON_VALUE(payload, '$.valor') AS DECIMAL(14,2)),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_taxa') AS DECIMAL(14,2)), 0),
  CASE WHEN JSON_VALUE(payload, '$.status') IN ('ESTORNADO', 'NEGADO') THEN 0
       ELSE CAST(JSON_VALUE(payload, '$.valor') AS DECIMAL(14,2))
            - COALESCE(CAST(JSON_VALUE(payload, '$.valor_taxa') AS DECIMAL(14,2)), 0)
  END,
  CASE WHEN JSON_VALUE(payload, '$.conciliado_em') IS NULL THEN 0 ELSE 1 END,
  CAST(JSON_VALUE(payload, '$.atualizado_em') AS DATETIME(6))
FROM erp_bronze.vw_registro_atual
WHERE _tabela = 'pagamento'
  AND _op <> 'D'
  AND JSON_VALUE(payload, '$.deletado_em') IS NULL
  AND _ingest_ts > %(desde)s
ON DUPLICATE KEY UPDATE
  data_pagamento = VALUES(data_pagamento),
  loja_id        = VALUES(loja_id),
  venda_id       = VALUES(venda_id),
  titulo_id      = VALUES(titulo_id),
  forma          = VALUES(forma),
  bandeira       = VALUES(bandeira),
  adquirente     = VALUES(adquirente),
  parcelas       = VALUES(parcelas),
  status         = VALUES(status),
  valor          = VALUES(valor),
  valor_taxa     = VALUES(valor_taxa),
  valor_liquido  = VALUES(valor_liquido),
  conciliado     = VALUES(conciliado),
  atualizado_em  = VALUES(atualizado_em)
