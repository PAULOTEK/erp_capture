-- dim_produto <- bronze.produto
INSERT INTO erp_silver.dim_produto
  (produto_id, sku, ean, descricao, categoria, marca, unidade, ncm, preco_lista,
   custo_medio, peso_kg, publicar_marketplace, ativo, atualizado_em)
SELECT
  CAST(JSON_VALUE(payload, '$.id') AS UNSIGNED),
  JSON_VALUE(payload, '$.sku'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.ean'), '')), ''),
  JSON_VALUE(payload, '$.descricao'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.categoria'), '')), ''),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.marca'), '')), ''),
  COALESCE(JSON_VALUE(payload, '$.unidade'), 'UN'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.ncm'), '')), ''),
  COALESCE(CAST(JSON_VALUE(payload, '$.preco_lista') AS DECIMAL(14,4)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.custo_medio') AS DECIMAL(14,4)), 0),
  CAST(JSON_VALUE(payload, '$.peso_kg') AS DECIMAL(10,3)),
  COALESCE(CAST(JSON_VALUE(payload, '$.publicar_marketplace') AS SIGNED), 0),
  CASE
    WHEN _op = 'D' OR JSON_VALUE(payload, '$.deletado_em') IS NOT NULL THEN 0
    ELSE COALESCE(CAST(JSON_VALUE(payload, '$.ativo') AS SIGNED), 1)
  END,
  CAST(JSON_VALUE(payload, '$.atualizado_em') AS DATETIME(6))
FROM erp_bronze.vw_registro_atual
-- Deletados/soft deletes entram como `ativo = 0`; excluí-los deixaria a dimensão desatualizada.
WHERE _tabela = 'produto'
  AND _ingest_ts > %(desde)s
ON DUPLICATE KEY UPDATE
  sku                  = VALUES(sku),
  ean                  = VALUES(ean),
  descricao            = VALUES(descricao),
  categoria            = VALUES(categoria),
  marca                = VALUES(marca),
  unidade              = VALUES(unidade),
  ncm                  = VALUES(ncm),
  preco_lista          = VALUES(preco_lista),
  custo_medio          = VALUES(custo_medio),
  peso_kg              = VALUES(peso_kg),
  publicar_marketplace = VALUES(publicar_marketplace),
  ativo                = VALUES(ativo),
  atualizado_em        = VALUES(atualizado_em)
