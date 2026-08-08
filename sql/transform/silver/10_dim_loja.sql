-- dim_loja <- bronze.loja
INSERT INTO erp_silver.dim_loja
  (loja_id, codigo, nome, canal, cidade, uf, centro_custo, ativo, atualizado_em)
SELECT
  CAST(JSON_VALUE(payload, '$.id') AS UNSIGNED),
  JSON_VALUE(payload, '$.codigo'),
  JSON_VALUE(payload, '$.nome'),
  COALESCE(JSON_VALUE(payload, '$.canal'), 'LOJA_FISICA'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.cidade'), '')), ''),
  NULLIF(UPPER(TRIM(COALESCE(JSON_VALUE(payload, '$.uf'), ''))), ''),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.centro_custo'), '')), ''),
  CASE
    WHEN _op = 'D' OR JSON_VALUE(payload, '$.deletado_em') IS NOT NULL THEN 0
    ELSE COALESCE(CAST(JSON_VALUE(payload, '$.ativo') AS SIGNED), 1)
  END,
  CAST(JSON_VALUE(payload, '$.atualizado_em') AS DATETIME(6))
FROM erp_bronze.vw_registro_atual
-- Deletados/soft deletes entram como `ativo = 0`; excluí-los deixaria a dimensão desatualizada.
WHERE _tabela = 'loja'
  AND _ingest_ts > %(desde)s
ON DUPLICATE KEY UPDATE
  codigo        = VALUES(codigo),
  nome          = VALUES(nome),
  canal         = VALUES(canal),
  cidade        = VALUES(cidade),
  uf            = VALUES(uf),
  centro_custo  = VALUES(centro_custo),
  ativo         = VALUES(ativo),
  atualizado_em = VALUES(atualizado_em)
