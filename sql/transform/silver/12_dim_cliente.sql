-- dim_cliente <- bronze.cliente
INSERT INTO erp_silver.dim_cliente
  (cliente_id, documento, nome, tipo_pessoa, cidade, uf, atualizado_em)
SELECT
  CAST(JSON_VALUE(payload, '$.id') AS UNSIGNED),
  NULLIF(REGEXP_REPLACE(COALESCE(JSON_VALUE(payload, '$.documento'), ''), '[^0-9]', ''), ''),
  JSON_VALUE(payload, '$.nome'),
  COALESCE(JSON_VALUE(payload, '$.tipo_pessoa'), 'PF'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.cidade'), '')), ''),
  NULLIF(UPPER(TRIM(COALESCE(JSON_VALUE(payload, '$.uf'), ''))), ''),
  CAST(JSON_VALUE(payload, '$.atualizado_em') AS DATETIME(6))
FROM erp_bronze.vw_registro_atual
WHERE _tabela = 'cliente'
  AND _op <> 'D'
  AND JSON_VALUE(payload, '$.deletado_em') IS NULL
  AND _ingest_ts > %(desde)s
ON DUPLICATE KEY UPDATE
  documento     = VALUES(documento),
  nome          = VALUES(nome),
  tipo_pessoa   = VALUES(tipo_pessoa),
  cidade        = VALUES(cidade),
  uf            = VALUES(uf),
  atualizado_em = VALUES(atualizado_em)
