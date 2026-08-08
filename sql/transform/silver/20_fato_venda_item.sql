-- fato_venda_item <- bronze.venda_item + bronze.venda
-- Venda cancelada ou item devolvido zera o valor líquido, mas a linha é mantida
-- (a diretoria precisa ver o volume cancelado).
INSERT INTO erp_silver.fato_venda_item
  (venda_item_id, venda_id, numero_venda, data_venda, hora_venda, loja_id, cliente_id,
   produto_id, canal, marketplace, status_venda, quantidade, preco_unitario, valor_bruto,
   valor_desconto, valor_liquido, custo_total, margem_bruta, devolvido, atualizado_em)
SELECT
  CAST(JSON_VALUE(i.payload, '$.id') AS UNSIGNED),
  CAST(JSON_VALUE(i.payload, '$.venda_id') AS UNSIGNED),
  JSON_VALUE(v.payload, '$.numero'),
  DATE(CAST(JSON_VALUE(v.payload, '$.data_venda') AS DATETIME(6))),
  TIME(CAST(JSON_VALUE(v.payload, '$.data_venda') AS DATETIME(6))),
  CAST(JSON_VALUE(v.payload, '$.loja_id') AS UNSIGNED),
  CAST(JSON_VALUE(v.payload, '$.cliente_id') AS UNSIGNED),
  CAST(JSON_VALUE(i.payload, '$.produto_id') AS UNSIGNED),
  COALESCE(JSON_VALUE(v.payload, '$.canal'), 'LOJA_FISICA'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(v.payload, '$.marketplace'), '')), ''),
  COALESCE(JSON_VALUE(v.payload, '$.status'), 'ABERTA'),
  CAST(JSON_VALUE(i.payload, '$.quantidade') AS DECIMAL(14,4)),
  CAST(JSON_VALUE(i.payload, '$.preco_unitario') AS DECIMAL(14,4)),
  ROUND(CAST(JSON_VALUE(i.payload, '$.quantidade') AS DECIMAL(14,4))
        * CAST(JSON_VALUE(i.payload, '$.preco_unitario') AS DECIMAL(14,4)), 2),
  COALESCE(CAST(JSON_VALUE(i.payload, '$.valor_desconto') AS DECIMAL(14,2)), 0),
  CASE
    WHEN JSON_VALUE(v.payload, '$.status') IN ('CANCELADA', 'DEVOLVIDA') THEN 0
    WHEN COALESCE(CAST(JSON_VALUE(i.payload, '$.devolvido') AS SIGNED), 0) = 1 THEN 0
    ELSE COALESCE(CAST(JSON_VALUE(i.payload, '$.valor_total') AS DECIMAL(14,2)), 0)
  END,
  ROUND(CAST(JSON_VALUE(i.payload, '$.quantidade') AS DECIMAL(14,4))
        * COALESCE(CAST(JSON_VALUE(i.payload, '$.custo_unitario') AS DECIMAL(14,4)), 0), 2),
  CASE
    WHEN JSON_VALUE(v.payload, '$.status') IN ('CANCELADA', 'DEVOLVIDA')
      OR COALESCE(CAST(JSON_VALUE(i.payload, '$.devolvido') AS SIGNED), 0) = 1 THEN 0
    ELSE COALESCE(CAST(JSON_VALUE(i.payload, '$.valor_total') AS DECIMAL(14,2)), 0)
         - ROUND(CAST(JSON_VALUE(i.payload, '$.quantidade') AS DECIMAL(14,4))
                 * COALESCE(CAST(JSON_VALUE(i.payload, '$.custo_unitario') AS DECIMAL(14,4)), 0), 2)
  END,
  COALESCE(CAST(JSON_VALUE(i.payload, '$.devolvido') AS SIGNED), 0),
  GREATEST(
    CAST(JSON_VALUE(i.payload, '$.atualizado_em') AS DATETIME(6)),
    CAST(JSON_VALUE(v.payload, '$.atualizado_em') AS DATETIME(6))
  )
FROM erp_bronze.vw_registro_atual i
JOIN erp_bronze.vw_registro_atual v
  ON v._tabela = 'venda'
 AND v._pk = JSON_VALUE(i.payload, '$.venda_id')
WHERE i._tabela = 'venda_item'
  AND i._op <> 'D'
  AND JSON_VALUE(i.payload, '$.deletado_em') IS NULL
  AND (i._ingest_ts > %(desde)s OR v._ingest_ts > %(desde)s)
ON DUPLICATE KEY UPDATE
  numero_venda   = VALUES(numero_venda),
  data_venda     = VALUES(data_venda),
  hora_venda     = VALUES(hora_venda),
  loja_id        = VALUES(loja_id),
  cliente_id     = VALUES(cliente_id),
  produto_id     = VALUES(produto_id),
  canal          = VALUES(canal),
  marketplace    = VALUES(marketplace),
  status_venda   = VALUES(status_venda),
  quantidade     = VALUES(quantidade),
  preco_unitario = VALUES(preco_unitario),
  valor_bruto    = VALUES(valor_bruto),
  valor_desconto = VALUES(valor_desconto),
  valor_liquido  = VALUES(valor_liquido),
  custo_total    = VALUES(custo_total),
  margem_bruta   = VALUES(margem_bruta),
  devolvido      = VALUES(devolvido),
  atualizado_em  = VALUES(atualizado_em)
