-- Camada gold: marts agregados, prontos para relatório e BI.
-- Cada mart é reconstruível a partir de silver, com grão declarado na chave primária.

USE erp_gold;

CREATE TABLE IF NOT EXISTS mart_vendas_diarias (
  data           DATE         NOT NULL,
  loja_id        BIGINT UNSIGNED NOT NULL,
  canal          VARCHAR(20)  NOT NULL,
  qtd_vendas     BIGINT UNSIGNED NOT NULL DEFAULT 0,
  qtd_itens      DECIMAL(18,4) NOT NULL DEFAULT 0,
  valor_bruto    DECIMAL(18,2) NOT NULL DEFAULT 0,
  valor_desconto DECIMAL(18,2) NOT NULL DEFAULT 0,
  valor_liquido  DECIMAL(18,2) NOT NULL DEFAULT 0,
  custo_total    DECIMAL(18,2) NOT NULL DEFAULT 0,
  margem_bruta   DECIMAL(18,2) NOT NULL DEFAULT 0,
  ticket_medio   DECIMAL(18,2) NOT NULL DEFAULT 0,
  qtd_cancelada  BIGINT UNSIGNED NOT NULL DEFAULT 0,
  valor_cancelado DECIMAL(18,2) NOT NULL DEFAULT 0,
  atualizado_em  DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (data, loja_id, canal),
  KEY ix_mvd_loja (loja_id, data)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS mart_vendas_produto_mensal (
  ano_mes        CHAR(7)      NOT NULL,
  loja_id        BIGINT UNSIGNED NOT NULL,
  produto_id     BIGINT UNSIGNED NOT NULL,
  quantidade     DECIMAL(18,4) NOT NULL DEFAULT 0,
  valor_liquido  DECIMAL(18,2) NOT NULL DEFAULT 0,
  custo_total    DECIMAL(18,2) NOT NULL DEFAULT 0,
  margem_bruta   DECIMAL(18,2) NOT NULL DEFAULT 0,
  atualizado_em  DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (ano_mes, loja_id, produto_id),
  KEY ix_mvpm_produto (produto_id, ano_mes)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS mart_estoque_diario (
  data             DATE         NOT NULL,
  loja_id          BIGINT UNSIGNED NOT NULL,
  qtd_entrada      DECIMAL(18,4) NOT NULL DEFAULT 0,
  qtd_saida        DECIMAL(18,4) NOT NULL DEFAULT 0,
  qtd_transferencia DECIMAL(18,4) NOT NULL DEFAULT 0,
  qtd_ajuste       DECIMAL(18,4) NOT NULL DEFAULT 0,
  qtd_devolucao    DECIMAL(18,4) NOT NULL DEFAULT 0,
  valor_entrada    DECIMAL(18,2) NOT NULL DEFAULT 0,
  valor_saida      DECIMAL(18,2) NOT NULL DEFAULT 0,
  saldo_movimento  DECIMAL(18,4) NOT NULL DEFAULT 0,
  atualizado_em    DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (data, loja_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS mart_financeiro_diario (
  data              DATE         NOT NULL,
  loja_id           BIGINT UNSIGNED NOT NULL,
  recebido_bruto    DECIMAL(18,2) NOT NULL DEFAULT 0,
  taxas             DECIMAL(18,2) NOT NULL DEFAULT 0,
  recebido_liquido  DECIMAL(18,2) NOT NULL DEFAULT 0,
  estornos          DECIMAL(18,2) NOT NULL DEFAULT 0,
  qtd_pagamentos    BIGINT UNSIGNED NOT NULL DEFAULT 0,
  pct_conciliado    DECIMAL(6,2)  NOT NULL DEFAULT 0,
  atualizado_em     DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (data, loja_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS mart_financeiro_formas (
  data          DATE         NOT NULL,
  loja_id       BIGINT UNSIGNED NOT NULL,
  forma         VARCHAR(20)  NOT NULL,
  valor         DECIMAL(18,2) NOT NULL DEFAULT 0,
  valor_taxa    DECIMAL(18,2) NOT NULL DEFAULT 0,
  qtd           BIGINT UNSIGNED NOT NULL DEFAULT 0,
  atualizado_em DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (data, loja_id, forma)
) ENGINE=InnoDB;

-- Aging de títulos: snapshot recalculado a cada execução (grão = data de referência).
CREATE TABLE IF NOT EXISTS mart_financeiro_aging (
  data_referencia DATE        NOT NULL,
  loja_id         BIGINT UNSIGNED NOT NULL,
  tipo            VARCHAR(10) NOT NULL,
  faixa           VARCHAR(20) NOT NULL COMMENT 'A_VENCER, 1_30, 31_60, 61_90, ACIMA_90',
  qtd_titulos     BIGINT UNSIGNED NOT NULL DEFAULT 0,
  valor_saldo     DECIMAL(18,2) NOT NULL DEFAULT 0,
  atualizado_em   DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (data_referencia, loja_id, tipo, faixa)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS mart_logistica_diaria (
  data                DATE         NOT NULL,
  loja_id             BIGINT UNSIGNED NOT NULL,
  transportadora      VARCHAR(80)  NOT NULL DEFAULT 'NAO_INFORMADA',
  qtd_expedicoes      BIGINT UNSIGNED NOT NULL DEFAULT 0,
  qtd_entregues       BIGINT UNSIGNED NOT NULL DEFAULT 0,
  qtd_no_prazo        BIGINT UNSIGNED NOT NULL DEFAULT 0,
  qtd_devolvidas      BIGINT UNSIGNED NOT NULL DEFAULT 0,
  peso_total_kg       DECIMAL(18,3) NOT NULL DEFAULT 0,
  valor_frete         DECIMAL(18,2) NOT NULL DEFAULT 0,
  media_dias_transito DECIMAL(10,2) NULL,
  pct_sla             DECIMAL(6,2)  NULL,
  atualizado_em       DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (data, loja_id, transportadora)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS mart_fiscal_diario (
  data           DATE         NOT NULL,
  loja_id        BIGINT UNSIGNED NOT NULL,
  modelo         VARCHAR(10)  NOT NULL,
  qtd_notas      BIGINT UNSIGNED NOT NULL DEFAULT 0,
  qtd_autorizadas BIGINT UNSIGNED NOT NULL DEFAULT 0,
  qtd_canceladas BIGINT UNSIGNED NOT NULL DEFAULT 0,
  qtd_rejeitadas BIGINT UNSIGNED NOT NULL DEFAULT 0,
  valor_total    DECIMAL(18,2) NOT NULL DEFAULT 0,
  valor_tributos DECIMAL(18,2) NOT NULL DEFAULT 0,
  atualizado_em  DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (data, loja_id, modelo)
) ENGINE=InnoDB;
