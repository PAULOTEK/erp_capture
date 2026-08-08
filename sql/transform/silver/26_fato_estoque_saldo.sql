-- fato_estoque_saldo <- bronze.estoque_saldo (snapshot mantido pelo ERP)
INSERT INTO erp_silver.fato_estoque_saldo
  (loja_id, produto_id, quantidade, reservado, disponivel, atualizado_em)
SELECT
  CAST(JSON_VALUE(payload, '$.loja_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.produto_id') AS UNSIGNED),
  COALESCE(CAST(JSON_VALUE(payload, '$.quantidade') AS DECIMAL(14,4)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.reservado') AS DECIMAL(14,4)), 0),
  GREATEST(COALESCE(CAST(JSON_VALUE(payload, '$.quantidade') AS DECIMAL(14,4)), 0)
           - COALESCE(CAST(JSON_VALUE(payload, '$.reservado') AS DECIMAL(14,4)), 0), 0),
  CAST(JSON_VALUE(payload, '$.atualizado_em') AS DATETIME(6))
FROM erp_bronze.vw_registro_atual
WHERE _tabela = 'estoque_saldo'
  AND _op <> 'D'
  AND _ingest_ts > %(desde)s
ON DUPLICATE KEY UPDATE
  quantidade    = VALUES(quantidade),
  reservado     = VALUES(reservado),
  disponivel    = VALUES(disponivel),
  atualizado_em = VALUES(atualizado_em)
