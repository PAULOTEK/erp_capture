-- Camada silver: dados limpos, tipados e conformados (modelo estrela).
-- Chaves de negócio preservadas (id da origem) para reprocessamento idempotente via UPSERT.

USE erp_silver;

CREATE TABLE IF NOT EXISTS dim_calendario (
  data          DATE        NOT NULL,
  ano           SMALLINT    NOT NULL,
  mes           TINYINT     NOT NULL,
  dia           TINYINT     NOT NULL,
  trimestre     TINYINT     NOT NULL,
  semana_ano    TINYINT     NOT NULL,
  dia_semana    TINYINT     NOT NULL,
  nome_mes      VARCHAR(12) NOT NULL,
  fim_de_semana TINYINT(1)  NOT NULL,
  ano_mes       CHAR(7)     NOT NULL,
  PRIMARY KEY (data),
  KEY ix_cal_ano_mes (ano_mes)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS dim_loja (
  loja_id       BIGINT UNSIGNED NOT NULL,
  codigo        VARCHAR(20)  NOT NULL,
  nome          VARCHAR(120) NOT NULL,
  canal         VARCHAR(20)  NOT NULL,
  cidade        VARCHAR(80)  NULL,
  uf            CHAR(2)      NULL,
  centro_custo  VARCHAR(20)  NULL,
  ativo         TINYINT(1)   NOT NULL DEFAULT 1,
  atualizado_em DATETIME(6)  NULL,
  PRIMARY KEY (loja_id),
  KEY ix_dim_loja_codigo (codigo)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS dim_produto (
  produto_id    BIGINT UNSIGNED NOT NULL,
  sku           VARCHAR(40)  NOT NULL,
  ean           VARCHAR(14)  NULL,
  descricao     VARCHAR(200) NOT NULL,
  categoria     VARCHAR(80)  NULL,
  marca         VARCHAR(80)  NULL,
  unidade       VARCHAR(6)   NOT NULL DEFAULT 'UN',
  ncm           VARCHAR(8)   NULL,
  preco_lista   DECIMAL(14,4) NOT NULL DEFAULT 0,
  custo_medio   DECIMAL(14,4) NOT NULL DEFAULT 0,
  peso_kg       DECIMAL(10,3) NULL,
  publicar_marketplace TINYINT(1) NOT NULL DEFAULT 0,
  ativo         TINYINT(1)   NOT NULL DEFAULT 1,
  atualizado_em DATETIME(6)  NULL,
  PRIMARY KEY (produto_id),
  KEY ix_dim_produto_sku (sku),
  KEY ix_dim_produto_categoria (categoria)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS dim_cliente (
  cliente_id    BIGINT UNSIGNED NOT NULL,
  documento     VARCHAR(14)  NULL,
  nome          VARCHAR(160) NOT NULL,
  tipo_pessoa   CHAR(2)      NOT NULL DEFAULT 'PF',
  cidade        VARCHAR(80)  NULL,
  uf            CHAR(2)      NULL,
  atualizado_em DATETIME(6)  NULL,
  PRIMARY KEY (cliente_id)
) ENGINE=InnoDB;

-- ------------------------------------------------------------------ fatos
CREATE TABLE IF NOT EXISTS fato_venda_item (
  venda_item_id   BIGINT UNSIGNED NOT NULL,
  venda_id        BIGINT UNSIGNED NOT NULL,
  numero_venda    VARCHAR(30)  NOT NULL,
  data_venda      DATE         NOT NULL,
  hora_venda      TIME         NULL,
  loja_id         BIGINT UNSIGNED NOT NULL,
  cliente_id      BIGINT UNSIGNED NULL,
  produto_id      BIGINT UNSIGNED NOT NULL,
  canal           VARCHAR(20)  NOT NULL,
  marketplace     VARCHAR(40)  NULL,
  status_venda    VARCHAR(20)  NOT NULL,
  quantidade      DECIMAL(14,4) NOT NULL,
  preco_unitario  DECIMAL(14,4) NOT NULL,
  valor_bruto     DECIMAL(14,2) NOT NULL,
  valor_desconto  DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_liquido   DECIMAL(14,2) NOT NULL COMMENT 'zerado quando a venda é cancelada/devolvida',
  custo_total     DECIMAL(14,2) NOT NULL DEFAULT 0,
  margem_bruta    DECIMAL(14,2) NOT NULL DEFAULT 0,
  devolvido       TINYINT(1)   NOT NULL DEFAULT 0,
  atualizado_em   DATETIME(6)  NULL,
  PRIMARY KEY (venda_item_id),
  KEY ix_fvi_data (data_venda),
  KEY ix_fvi_loja_data (loja_id, data_venda),
  KEY ix_fvi_produto_data (produto_id, data_venda),
  KEY ix_fvi_canal (canal, data_venda)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS fato_estoque_mov (
  movimento_id     BIGINT UNSIGNED NOT NULL,
  data_movimento   DATE         NOT NULL,
  loja_id          BIGINT UNSIGNED NOT NULL,
  loja_destino_id  BIGINT UNSIGNED NULL,
  produto_id       BIGINT UNSIGNED NOT NULL,
  tipo             VARCHAR(20)  NOT NULL,
  origem           VARCHAR(30)  NOT NULL,
  documento        VARCHAR(40)  NULL,
  quantidade       DECIMAL(14,4) NOT NULL COMMENT 'sempre positiva',
  quantidade_sinal DECIMAL(14,4) NOT NULL COMMENT 'positiva para entrada, negativa para saída',
  custo_unitario   DECIMAL(14,4) NOT NULL DEFAULT 0,
  valor_movimento  DECIMAL(14,2) NOT NULL DEFAULT 0,
  eh_entrada       TINYINT(1)   NOT NULL,
  atualizado_em    DATETIME(6)  NULL,
  PRIMARY KEY (movimento_id),
  KEY ix_fem_data (data_movimento),
  KEY ix_fem_loja_produto (loja_id, produto_id, data_movimento),
  KEY ix_fem_tipo (tipo, data_movimento)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS fato_pagamento (
  pagamento_id    BIGINT UNSIGNED NOT NULL,
  data_pagamento  DATE         NOT NULL,
  loja_id         BIGINT UNSIGNED NOT NULL,
  venda_id        BIGINT UNSIGNED NULL,
  titulo_id       BIGINT UNSIGNED NULL,
  forma           VARCHAR(20)  NOT NULL,
  bandeira        VARCHAR(30)  NULL,
  adquirente      VARCHAR(30)  NULL,
  parcelas        INT UNSIGNED NOT NULL DEFAULT 1,
  status          VARCHAR(20)  NOT NULL,
  valor           DECIMAL(14,2) NOT NULL,
  valor_taxa      DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_liquido   DECIMAL(14,2) NOT NULL,
  conciliado      TINYINT(1)   NOT NULL DEFAULT 0,
  atualizado_em   DATETIME(6)  NULL,
  PRIMARY KEY (pagamento_id),
  KEY ix_fp_data (data_pagamento),
  KEY ix_fp_loja_forma (loja_id, forma, data_pagamento)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS fato_titulo_financeiro (
  titulo_id       BIGINT UNSIGNED NOT NULL,
  tipo            VARCHAR(10)  NOT NULL,
  loja_id         BIGINT UNSIGNED NOT NULL,
  cliente_id      BIGINT UNSIGNED NULL,
  fornecedor_id   BIGINT UNSIGNED NULL,
  documento       VARCHAR(40)  NOT NULL,
  parcela         INT UNSIGNED NOT NULL DEFAULT 1,
  natureza        VARCHAR(60)  NULL,
  emissao         DATE         NOT NULL,
  vencimento      DATE         NOT NULL,
  liquidado_em    DATE         NULL,
  valor_original  DECIMAL(14,2) NOT NULL,
  valor_juros     DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_desconto  DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_pago      DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_saldo     DECIMAL(14,2) NOT NULL,
  dias_atraso     INT          NOT NULL DEFAULT 0,
  status          VARCHAR(20)  NOT NULL,
  em_atraso       TINYINT(1)   NOT NULL DEFAULT 0,
  atualizado_em   DATETIME(6)  NULL,
  PRIMARY KEY (titulo_id),
  KEY ix_ftf_venc (vencimento, status),
  KEY ix_ftf_tipo_loja (tipo, loja_id, vencimento)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS fato_expedicao (
  expedicao_id     BIGINT UNSIGNED NOT NULL,
  venda_id         BIGINT UNSIGNED NOT NULL,
  loja_id          BIGINT UNSIGNED NOT NULL,
  transportadora   VARCHAR(80)  NULL,
  modalidade       VARCHAR(20)  NOT NULL,
  status           VARCHAR(20)  NOT NULL,
  rastreio         VARCHAR(60)  NULL,
  peso_kg          DECIMAL(10,3) NULL,
  volumes          INT UNSIGNED NOT NULL DEFAULT 1,
  valor_frete      DECIMAL(14,2) NOT NULL DEFAULT 0,
  data_expedicao   DATE         NULL,
  previsao_entrega DATE         NULL,
  data_entrega     DATE         NULL,
  horas_separacao  DECIMAL(10,2) NULL,
  dias_transito    INT          NULL,
  entregue_no_prazo TINYINT(1)  NULL,
  atualizado_em    DATETIME(6)  NULL,
  PRIMARY KEY (expedicao_id),
  KEY ix_fe_status (status, data_expedicao),
  KEY ix_fe_loja_data (loja_id, data_expedicao)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS fato_nota_fiscal (
  nota_id         BIGINT UNSIGNED NOT NULL,
  venda_id        BIGINT UNSIGNED NULL,
  expedicao_id    BIGINT UNSIGNED NULL,
  loja_id         BIGINT UNSIGNED NOT NULL,
  modelo          VARCHAR(10)  NOT NULL,
  serie           VARCHAR(3)   NOT NULL,
  numero          BIGINT UNSIGNED NOT NULL,
  chave_acesso    CHAR(44)     NULL,
  tipo_operacao   VARCHAR(10)  NOT NULL,
  cfop            VARCHAR(4)   NULL,
  status          VARCHAR(20)  NOT NULL,
  data_emissao    DATE         NULL,
  data_cancelamento DATE       NULL,
  valor_produtos  DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_frete     DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_desconto  DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_icms      DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_ipi       DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_pis       DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_cofins    DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_tributos  DECIMAL(14,2) NOT NULL DEFAULT 0,
  valor_total     DECIMAL(14,2) NOT NULL DEFAULT 0,
  autorizada      TINYINT(1)   NOT NULL DEFAULT 0,
  atualizado_em   DATETIME(6)  NULL,
  PRIMARY KEY (nota_id),
  KEY ix_fnf_emissao (data_emissao),
  KEY ix_fnf_status (status, data_emissao),
  KEY ix_fnf_loja (loja_id, data_emissao)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS fato_estoque_saldo (
  loja_id       BIGINT UNSIGNED NOT NULL,
  produto_id    BIGINT UNSIGNED NOT NULL,
  quantidade    DECIMAL(14,4) NOT NULL DEFAULT 0,
  reservado     DECIMAL(14,4) NOT NULL DEFAULT 0,
  disponivel    DECIMAL(14,4) NOT NULL DEFAULT 0,
  atualizado_em DATETIME(6)   NULL,
  PRIMARY KEY (loja_id, produto_id)
) ENGINE=InnoDB;
