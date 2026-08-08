-- fato_estoque_mov <- bronze.estoque_movimento
-- `quantidade_sinal` normaliza entrada (+) e saída (-) para permitir SUM() direto.
INSERT INTO erp_silver.fato_estoque_mov
  (movimento_id, data_movimento, loja_id, loja_destino_id, produto_id, tipo, origem,
   documento, quantidade, quantidade_sinal, custo_unitario, valor_movimento, eh_entrada,
   atualizado_em)
SELECT
  CAST(JSON_VALUE(payload, '$.id') AS UNSIGNED),
  DATE(CAST(JSON_VALUE(payload, '$.data_movimento') AS DATETIME(6))),
  CAST(JSON_VALUE(payload, '$.loja_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.loja_destino_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.produto_id') AS UNSIGNED),
  JSON_VALUE(payload, '$.tipo'),
  JSON_VALUE(payload, '$.origem'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.documento'), '')), ''),
  ABS(CAST(JSON_VALUE(payload, '$.quantidade') AS DECIMAL(14,4))),
  CASE WHEN JSON_VALUE(payload, '$.tipo') IN ('ENTRADA', 'DEVOLUCAO')
       THEN ABS(CAST(JSON_VALUE(payload, '$.quantidade') AS DECIMAL(14,4)))
       WHEN JSON_VALUE(payload, '$.tipo') IN ('SAIDA', 'TRANSFERENCIA')
       THEN -ABS(CAST(JSON_VALUE(payload, '$.quantidade') AS DECIMAL(14,4)))
       ELSE CAST(JSON_VALUE(payload, '$.quantidade') AS DECIMAL(14,4))
  END,
  COALESCE(CAST(JSON_VALUE(payload, '$.custo_unitario') AS DECIMAL(14,4)), 0),
  ROUND(ABS(CAST(JSON_VALUE(payload, '$.quantidade') AS DECIMAL(14,4)))
        * COALESCE(CAST(JSON_VALUE(payload, '$.custo_unitario') AS DECIMAL(14,4)), 0), 2),
  CASE WHEN JSON_VALUE(payload, '$.tipo') IN ('ENTRADA', 'DEVOLUCAO') THEN 1 ELSE 0 END,
  CAST(JSON_VALUE(payload, '$.atualizado_em') AS DATETIME(6))
FROM erp_bronze.vw_registro_atual
WHERE _tabela = 'estoque_movimento'
  AND _op <> 'D'
  AND JSON_VALUE(payload, '$.deletado_em') IS NULL
  AND _ingest_ts > %(desde)s
ON DUPLICATE KEY UPDATE
  data_movimento   = VALUES(data_movimento),
  loja_id          = VALUES(loja_id),
  loja_destino_id  = VALUES(loja_destino_id),
  produto_id       = VALUES(produto_id),
  tipo             = VALUES(tipo),
  origem           = VALUES(origem),
  documento        = VALUES(documento),
  quantidade       = VALUES(quantidade),
  quantidade_sinal = VALUES(quantidade_sinal),
  custo_unitario   = VALUES(custo_unitario),
  valor_movimento  = VALUES(valor_movimento),
  eh_entrada       = VALUES(eh_entrada),
  atualizado_em    = VALUES(atualizado_em)
