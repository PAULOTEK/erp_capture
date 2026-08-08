-- fato_titulo_financeiro <- bronze.titulo_financeiro
-- Saldo e atraso são calculados aqui para que o financeiro não repita a regra em cada relatório.
INSERT INTO erp_silver.fato_titulo_financeiro
  (titulo_id, tipo, loja_id, cliente_id, fornecedor_id, documento, parcela, natureza,
   emissao, vencimento, liquidado_em, valor_original, valor_juros, valor_desconto,
   valor_pago, valor_saldo, dias_atraso, status, em_atraso, atualizado_em)
SELECT
  CAST(JSON_VALUE(payload, '$.id') AS UNSIGNED),
  JSON_VALUE(payload, '$.tipo'),
  CAST(JSON_VALUE(payload, '$.loja_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.cliente_id') AS UNSIGNED),
  CAST(JSON_VALUE(payload, '$.fornecedor_id') AS UNSIGNED),
  JSON_VALUE(payload, '$.documento'),
  COALESCE(CAST(JSON_VALUE(payload, '$.parcela') AS UNSIGNED), 1),
  NULLIF(TRIM(COALESCE(JSON_VALUE(payload, '$.natureza'), '')), ''),
  CAST(JSON_VALUE(payload, '$.emissao') AS DATE),
  CAST(JSON_VALUE(payload, '$.vencimento') AS DATE),
  DATE(CAST(JSON_VALUE(payload, '$.liquidado_em') AS DATETIME(6))),
  CAST(JSON_VALUE(payload, '$.valor_original') AS DECIMAL(14,2)),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_juros') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_desconto') AS DECIMAL(14,2)), 0),
  COALESCE(CAST(JSON_VALUE(payload, '$.valor_pago') AS DECIMAL(14,2)), 0),
  GREATEST(
    CAST(JSON_VALUE(payload, '$.valor_original') AS DECIMAL(14,2))
      + COALESCE(CAST(JSON_VALUE(payload, '$.valor_juros') AS DECIMAL(14,2)), 0)
      - COALESCE(CAST(JSON_VALUE(payload, '$.valor_desconto') AS DECIMAL(14,2)), 0)
      - COALESCE(CAST(JSON_VALUE(payload, '$.valor_pago') AS DECIMAL(14,2)), 0),
    0),
  -- COALESCE externo: título liquidado sem data de liquidação (ou sem vencimento) na origem
  -- não pode derrubar a carga; entra como zero dia de atraso.
  COALESCE(
    CASE
      WHEN JSON_VALUE(payload, '$.status') = 'LIQUIDADO'
        THEN GREATEST(DATEDIFF(DATE(CAST(JSON_VALUE(payload, '$.liquidado_em') AS DATETIME(6))),
                               CAST(JSON_VALUE(payload, '$.vencimento') AS DATE)), 0)
      WHEN JSON_VALUE(payload, '$.status') IN ('ABERTO', 'PARCIAL')
        THEN GREATEST(DATEDIFF(CURDATE(), CAST(JSON_VALUE(payload, '$.vencimento') AS DATE)), 0)
      ELSE 0
    END, 0),
  JSON_VALUE(payload, '$.status'),
  CASE WHEN JSON_VALUE(payload, '$.status') IN ('ABERTO', 'PARCIAL')
            AND CAST(JSON_VALUE(payload, '$.vencimento') AS DATE) < CURDATE()
       THEN 1 ELSE 0 END,
  CAST(JSON_VALUE(payload, '$.atualizado_em') AS DATETIME(6))
FROM erp_bronze.vw_registro_atual
WHERE _tabela = 'titulo_financeiro'
  AND _op <> 'D'
  AND JSON_VALUE(payload, '$.deletado_em') IS NULL
  AND _ingest_ts > %(desde)s
ON DUPLICATE KEY UPDATE
  tipo           = VALUES(tipo),
  loja_id        = VALUES(loja_id),
  cliente_id     = VALUES(cliente_id),
  fornecedor_id  = VALUES(fornecedor_id),
  documento      = VALUES(documento),
  parcela        = VALUES(parcela),
  natureza       = VALUES(natureza),
  emissao        = VALUES(emissao),
  vencimento     = VALUES(vencimento),
  liquidado_em   = VALUES(liquidado_em),
  valor_original = VALUES(valor_original),
  valor_juros    = VALUES(valor_juros),
  valor_desconto = VALUES(valor_desconto),
  valor_pago     = VALUES(valor_pago),
  valor_saldo    = VALUES(valor_saldo),
  dias_atraso    = VALUES(dias_atraso),
  status         = VALUES(status),
  em_atraso      = VALUES(em_atraso),
  atualizado_em  = VALUES(atualizado_em)
