-- fato_nota_fiscal <- bronze.nota_fiscal
INSERT INTO erp_silver.fato_nota_fiscal
  (nota_id, venda_id, expedicao_id, loja_id, modelo, serie, numero, chave_acesso,
   tipo_operacao, cfop, status, data_emissao, data_cancelamento, valor_produtos, valor_frete,
   valor_desconto, valor_icms, valor_ipi, valor_pis, valor_cofins, valor_tributos,
   valor_total, autorizada, atualizado_em)
SELECT
  CAST(JSON_VALUE(payload, '$.id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.venda_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.expedicao_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.loja_id') AS UNSIGNED),
  JSON_VALUE(payload, '$.modelo'),
  JSON_VALUE(payload, '$.serie'),
  CAST(JSON_VALUE(payload, '$.numero') AS UNSIGNED),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.chave_acesso'), '')), ''),
  JSON_VALUE(payload, '$.tipo_operacao'),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.cfop'), '')), ''),
  JSON_VALUE(payload, '$.status'),
  DATE(CAST(JSON_VALUE(payload, '$.emitida_em') AS DATETIME(6))),
  DATE(CAST(JSON_VALUE(payload, '$.cancelada_em') AS DATETIME(6))),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_produtos') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_frete') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_desconto') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_icms') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_ipi') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_pis') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_cofins') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_icms') AS DECIMAL(14,2)), 0)
    + COALESCE(CAST(JSON_VALUE(payload, '$.valor_ipi') AS DECIMAL(14,2)), 0)
    + COALESCE(CAST(JSON_VALUE(payload, '$.valor_pis') AS DECIMAL(14,2)), 0)
    + COALESCE(CAST(JSON_VALUE(payload, '$.valor_cofins') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_total') AS DECIMAL(14,2)), 0),
  CASE WHEN JSON_VALUE(payload, '$.status') = 'AUTORIZADA' THEN 1 ELSE 0 END,
  CAST(JSON_VALUE(payload, '$.atualizado_em') AS DATETIME(6))
FROM erp_bronze.vw_registro_atual
WHERE _tabela = 'nota_fiscal'
  AND _op <> 'D'
  AND JSON_VALUE(payload, '$.deletado_em') IS NULL
  AND _ingest_ts > %(desde)s
ON DUPLICATE KEY UPDATE
  venda_id          = VALUES(venda_id),
  expedicao_id      = VALUES(expedicao_id),
  loja_id           = VALUES(loja_id),
  modelo            = VALUES(modelo),
  serie             = VALUES(serie),
  numero            = VALUES(numero),
  chave_acesso      = VALUES(chave_acesso),
  tipo_operacao     = VALUES(tipo_operacao),
  cfop              = VALUES(cfop),
  status            = VALUES(status),
  data_emissao      = VALUES(data_emissao),
  data_cancelamento = VALUES(data_cancelamento),
  valor_produtos    = VALUES(valor_produtos),
  valor_frete       = VALUES(valor_frete),
  valor_desconto    = VALUES(valor_desconto),
  valor_icms        = VALUES(valor_icms),
  valor_ipi         = VALUES(valor_ipi),
  valor_pis         = VALUES(valor_pis),
  valor_cofins      = VALUES(valor_cofins),
  valor_tributos    = VALUES(valor_tributos),
  valor_total       = VALUES(valor_total),
  autorizada        = VALUES(autorizada),
  atualizado_em     = VALUES(atualizado_em)
