-- Schema OLTP do ERP (`erp`).
-- Convenções que viabilizam a captura incremental:
--   * toda tabela tem `criado_em`, `atualizado_em` (ON UPDATE CURRENT_TIMESTAMP) e `deletado_em`;
--   * exclusão é sempre lógica (soft delete), nunca DELETE físico;
--   * índice em `atualizado_em` para a leitura por watermark.

USE erp;

CREATE TABLE IF NOT EXISTS loja (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  codigo          VARCHAR(20)     NOT NULL,
  nome            VARCHAR(120)    NOT NULL,
  cnpj            VARCHAR(14)     NULL,
  canal           ENUM('LOJA_FISICA','ECOMMERCE','MARKETPLACE','ATACADO') NOT NULL DEFAULT 'LOJA_FISICA',
  cidade          VARCHAR(80)     NULL,
  uf              CHAR(2)         NULL,
  centro_custo    VARCHAR(20)     NULL,
  ativo           TINYINT(1)      NOT NULL DEFAULT 1,
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_loja_codigo (codigo),
  KEY ix_loja_atualizado (atualizado_em)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS produto (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  sku             VARCHAR(40)     NOT NULL,
  ean             VARCHAR(14)     NULL,
  descricao       VARCHAR(200)    NOT NULL,
  categoria       VARCHAR(80)     NULL,
  marca           VARCHAR(80)     NULL,
  unidade         VARCHAR(6)      NOT NULL DEFAULT 'UN',
  ncm             VARCHAR(8)      NULL,
  cest            VARCHAR(7)      NULL,
  preco_lista     DECIMAL(14,4)   NOT NULL DEFAULT 0,
  custo_medio     DECIMAL(14,4)   NOT NULL DEFAULT 0,
  peso_kg         DECIMAL(10,3)   NULL,
  publicar_marketplace TINYINT(1) NOT NULL DEFAULT 0,
  ativo           TINYINT(1)      NOT NULL DEFAULT 1,
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_produto_sku (sku),
  KEY ix_produto_atualizado (atualizado_em)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS cliente (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  documento       VARCHAR(14)     NULL,
  nome            VARCHAR(160)    NOT NULL,
  tipo_pessoa     ENUM('PF','PJ') NOT NULL DEFAULT 'PF',
  email           VARCHAR(160)    NULL,
  cidade          VARCHAR(80)     NULL,
  uf              CHAR(2)         NULL,
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  KEY ix_cliente_documento (documento),
  KEY ix_cliente_atualizado (atualizado_em)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS fornecedor (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  documento       VARCHAR(14)     NULL,
  nome            VARCHAR(160)    NOT NULL,
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  KEY ix_fornecedor_atualizado (atualizado_em)
) ENGINE=InnoDB;

-- ------------------------------------------------------------------ vendas
CREATE TABLE IF NOT EXISTS venda (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  numero          VARCHAR(30)     NOT NULL,
  loja_id         BIGINT UNSIGNED NOT NULL,
  cliente_id      BIGINT UNSIGNED NULL,
  canal           ENUM('LOJA_FISICA','ECOMMERCE','MARKETPLACE','ATACADO') NOT NULL DEFAULT 'LOJA_FISICA',
  marketplace     VARCHAR(40)     NULL,
  vendedor        VARCHAR(80)     NULL,
  status          ENUM('ABERTA','FATURADA','CANCELADA','DEVOLVIDA') NOT NULL DEFAULT 'ABERTA',
  data_venda      DATETIME(6)     NOT NULL,
  valor_bruto     DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_desconto  DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_frete     DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_total     DECIMAL(14,2)   NOT NULL DEFAULT 0,
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_venda_loja_numero (loja_id, numero),
  KEY ix_venda_data (data_venda),
  KEY ix_venda_atualizado (atualizado_em),
  CONSTRAINT fk_venda_loja    FOREIGN KEY (loja_id)    REFERENCES loja (id),
  CONSTRAINT fk_venda_cliente FOREIGN KEY (cliente_id) REFERENCES cliente (id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS venda_item (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  venda_id        BIGINT UNSIGNED NOT NULL,
  sequencia       INT UNSIGNED    NOT NULL,
  produto_id      BIGINT UNSIGNED NOT NULL,
  quantidade      DECIMAL(14,4)   NOT NULL,
  preco_unitario  DECIMAL(14,4)   NOT NULL,
  valor_desconto  DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_total     DECIMAL(14,2)   NOT NULL,
  custo_unitario  DECIMAL(14,4)   NOT NULL DEFAULT 0,
  devolvido       TINYINT(1)      NOT NULL DEFAULT 0,
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_venda_item (venda_id, sequencia),
  KEY ix_venda_item_atualizado (atualizado_em),
  CONSTRAINT fk_item_venda   FOREIGN KEY (venda_id)   REFERENCES venda (id),
  CONSTRAINT fk_item_produto FOREIGN KEY (produto_id) REFERENCES produto (id)
) ENGINE=InnoDB;

-- ------------------------------------------------------------------ estoque
CREATE TABLE IF NOT EXISTS estoque_movimento (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  loja_id         BIGINT UNSIGNED NOT NULL,
  loja_destino_id BIGINT UNSIGNED NULL,
  produto_id      BIGINT UNSIGNED NOT NULL,
  tipo            ENUM('ENTRADA','SAIDA','TRANSFERENCIA','AJUSTE','DEVOLUCAO','INVENTARIO') NOT NULL,
  origem          ENUM('COMPRA','VENDA','TRANSFERENCIA','DEVOLUCAO_CLIENTE','DEVOLUCAO_FORNECEDOR','PERDA','INVENTARIO') NOT NULL,
  documento       VARCHAR(40)     NULL,
  venda_id        BIGINT UNSIGNED NULL,
  fornecedor_id   BIGINT UNSIGNED NULL,
  quantidade      DECIMAL(14,4)   NOT NULL COMMENT 'sempre positiva; o sinal vem de `tipo`',
  custo_unitario  DECIMAL(14,4)   NOT NULL DEFAULT 0,
  data_movimento  DATETIME(6)     NOT NULL,
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  KEY ix_mov_loja_produto (loja_id, produto_id, data_movimento),
  KEY ix_mov_atualizado (atualizado_em),
  CONSTRAINT fk_mov_loja    FOREIGN KEY (loja_id)    REFERENCES loja (id),
  CONSTRAINT fk_mov_produto FOREIGN KEY (produto_id) REFERENCES produto (id)
) ENGINE=InnoDB;

-- ------------------------------------------------------------------ financeiro
CREATE TABLE IF NOT EXISTS titulo_financeiro (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  tipo            ENUM('RECEBER','PAGAR') NOT NULL,
  loja_id         BIGINT UNSIGNED NOT NULL,
  cliente_id      BIGINT UNSIGNED NULL,
  fornecedor_id   BIGINT UNSIGNED NULL,
  venda_id        BIGINT UNSIGNED NULL,
  documento       VARCHAR(40)     NOT NULL,
  parcela         INT UNSIGNED    NOT NULL DEFAULT 1,
  natureza        VARCHAR(60)     NULL COMMENT 'plano de contas / natureza financeira',
  valor_original  DECIMAL(14,2)   NOT NULL,
  valor_juros     DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_desconto  DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_pago      DECIMAL(14,2)   NOT NULL DEFAULT 0,
  emissao         DATE            NOT NULL,
  vencimento      DATE            NOT NULL,
  liquidado_em    DATETIME(6)     NULL,
  status          ENUM('ABERTO','PARCIAL','LIQUIDADO','CANCELADO') NOT NULL DEFAULT 'ABERTO',
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_titulo (tipo, documento, parcela),
  KEY ix_titulo_vencimento (vencimento, status),
  KEY ix_titulo_atualizado (atualizado_em),
  CONSTRAINT fk_titulo_loja FOREIGN KEY (loja_id) REFERENCES loja (id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS pagamento (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  titulo_id       BIGINT UNSIGNED NULL,
  venda_id        BIGINT UNSIGNED NULL,
  loja_id         BIGINT UNSIGNED NOT NULL,
  forma           ENUM('DINHEIRO','PIX','DEBITO','CREDITO','BOLETO','TRANSFERENCIA','CARTEIRA_DIGITAL','CREDIARIO') NOT NULL,
  bandeira        VARCHAR(30)     NULL,
  adquirente      VARCHAR(30)     NULL,
  parcelas        INT UNSIGNED    NOT NULL DEFAULT 1,
  nsu             VARCHAR(40)     NULL,
  valor           DECIMAL(14,2)   NOT NULL,
  valor_taxa      DECIMAL(14,2)   NOT NULL DEFAULT 0,
  status          ENUM('AUTORIZADO','CAPTURADO','ESTORNADO','NEGADO','CONCILIADO') NOT NULL DEFAULT 'CAPTURADO',
  data_pagamento  DATETIME(6)     NOT NULL,
  conciliado_em   DATETIME(6)     NULL,
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  KEY ix_pagamento_data (data_pagamento),
  KEY ix_pagamento_atualizado (atualizado_em),
  CONSTRAINT fk_pagamento_loja   FOREIGN KEY (loja_id)   REFERENCES loja (id),
  CONSTRAINT fk_pagamento_titulo FOREIGN KEY (titulo_id) REFERENCES titulo_financeiro (id)
) ENGINE=InnoDB;

-- ------------------------------------------------------------------ logística
CREATE TABLE IF NOT EXISTS expedicao (
  id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  venda_id          BIGINT UNSIGNED NOT NULL,
  loja_id           BIGINT UNSIGNED NOT NULL,
  transportadora    VARCHAR(80)     NULL,
  modalidade        ENUM('CIF','FOB','RETIRA','ENTREGA_PROPRIA') NOT NULL DEFAULT 'CIF',
  status            ENUM('PENDENTE','SEPARADO','EXPEDIDO','EM_TRANSITO','ENTREGUE','DEVOLVIDO','EXTRAVIADO') NOT NULL DEFAULT 'PENDENTE',
  rastreio          VARCHAR(60)     NULL,
  peso_kg           DECIMAL(10,3)   NULL,
  volumes           INT UNSIGNED    NOT NULL DEFAULT 1,
  valor_frete       DECIMAL(14,2)   NOT NULL DEFAULT 0,
  separado_em       DATETIME(6)     NULL,
  expedido_em       DATETIME(6)     NULL,
  previsao_entrega  DATE            NULL,
  entregue_em       DATETIME(6)     NULL,
  criado_em         DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em     DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em       DATETIME(6)     NULL,
  PRIMARY KEY (id),
  KEY ix_expedicao_status (status, expedido_em),
  KEY ix_expedicao_atualizado (atualizado_em),
  CONSTRAINT fk_exp_venda FOREIGN KEY (venda_id) REFERENCES venda (id),
  CONSTRAINT fk_exp_loja  FOREIGN KEY (loja_id)  REFERENCES loja (id)
) ENGINE=InnoDB;

-- ------------------------------------------------------------------ fiscal
CREATE TABLE IF NOT EXISTS nota_fiscal (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  venda_id        BIGINT UNSIGNED NULL,
  expedicao_id    BIGINT UNSIGNED NULL,
  loja_id         BIGINT UNSIGNED NOT NULL,
  modelo          ENUM('NFE','NFCE','NFSE','CFE') NOT NULL DEFAULT 'NFE',
  serie           VARCHAR(3)      NOT NULL,
  numero          BIGINT UNSIGNED NOT NULL,
  chave_acesso    CHAR(44)        NULL,
  tipo_operacao   ENUM('SAIDA','ENTRADA') NOT NULL DEFAULT 'SAIDA',
  natureza_op     VARCHAR(60)     NULL,
  cfop            VARCHAR(4)      NULL,
  status          ENUM('PENDENTE','AUTORIZADA','REJEITADA','CANCELADA','DENEGADA','INUTILIZADA') NOT NULL DEFAULT 'PENDENTE',
  protocolo       VARCHAR(30)     NULL,
  motivo_rejeicao VARCHAR(255)    NULL,
  valor_produtos  DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_desconto  DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_frete     DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_icms      DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_ipi       DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_pis       DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_cofins    DECIMAL(14,2)   NOT NULL DEFAULT 0,
  valor_total     DECIMAL(14,2)   NOT NULL DEFAULT 0,
  emitida_em      DATETIME(6)     NULL,
  cancelada_em    DATETIME(6)     NULL,
  criado_em       DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  deletado_em     DATETIME(6)     NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uk_nf (loja_id, modelo, serie, numero),
  KEY ix_nf_emissao (emitida_em),
  KEY ix_nf_atualizado (atualizado_em),
  CONSTRAINT fk_nf_loja  FOREIGN KEY (loja_id)  REFERENCES loja (id),
  CONSTRAINT fk_nf_venda FOREIGN KEY (venda_id) REFERENCES venda (id)
) ENGINE=InnoDB;

-- Estoque atual por loja/produto: mantido pelo ERP, usado para conferência e marketplace.
CREATE TABLE IF NOT EXISTS estoque_saldo (
  loja_id         BIGINT UNSIGNED NOT NULL,
  produto_id      BIGINT UNSIGNED NOT NULL,
  quantidade      DECIMAL(14,4)   NOT NULL DEFAULT 0,
  reservado       DECIMAL(14,4)   NOT NULL DEFAULT 0,
  atualizado_em   DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (loja_id, produto_id),
  KEY ix_saldo_atualizado (atualizado_em)
) ENGINE=InnoDB;
