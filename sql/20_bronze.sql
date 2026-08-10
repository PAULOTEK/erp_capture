-- Camada bronze: cópia append-only e imutável do OLTP, sem regra de negócio.
-- O payload fica em JSON para que a captura seja genérica (dirigida por configuração):
-- incluir uma tabela nova no pipeline não exige DDL nesta camada.

USE erp_bronze;

CREATE TABLE IF NOT EXISTS registro_bruto (
  _id                  BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  _tabela              VARCHAR(64)     NOT NULL,
  _pk                  VARCHAR(128)    NOT NULL COMMENT 'chave primária da origem, serializada',
  _op                  ENUM('I','U','D') NOT NULL DEFAULT 'U',
  _fonte_atualizado_em DATETIME(6)     NULL COMMENT 'atualizado_em na origem: base do watermark',
  _ingest_ts           DATETIME(6)     NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  _batch_id            CHAR(36)        NOT NULL,
  _row_hash            CHAR(64)        NOT NULL COMMENT 'SHA-256 do payload: dedup e detecção de mudança',
  payload              LONGTEXT        NOT NULL CHECK (JSON_VALID(payload)),
  PRIMARY KEY (_id),
  UNIQUE KEY uk_bronze_versao (_tabela, _pk, _row_hash, _op),
  KEY ix_bronze_tabela_fonte (_tabela, _fonte_atualizado_em),
  KEY ix_bronze_ingest (_ingest_ts),
  KEY ix_bronze_batch (_batch_id)
) ENGINE=InnoDB;

-- Watermark por tabela. `INSERT ... ON DUPLICATE KEY UPDATE` garante avanço monotônico.
CREATE TABLE IF NOT EXISTS _captura_controle (
  tabela            VARCHAR(64)  NOT NULL,
  watermark         DATETIME(6)  NOT NULL DEFAULT '1970-01-01 00:00:00',
  ultimo_batch_id   CHAR(36)     NULL,
  linhas_ultimo     BIGINT UNSIGNED NOT NULL DEFAULT 0,
  binlog_arquivo    VARCHAR(120) NULL,
  binlog_posicao    BIGINT UNSIGNED NULL,
  atualizado_em     DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (tabela)
) ENGINE=InnoDB;

-- Log de execução: rastreabilidade e base do painel de saúde do pipeline.
CREATE TABLE IF NOT EXISTS _execucao_log (
  id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  job            VARCHAR(40)     NOT NULL,
  batch_id       CHAR(36)        NOT NULL,
  iniciado_em    DATETIME(6)     NOT NULL,
  finalizado_em  DATETIME(6)     NULL,
  linhas_lidas   BIGINT UNSIGNED NOT NULL DEFAULT 0,
  linhas_escritas BIGINT UNSIGNED NOT NULL DEFAULT 0,
  status         ENUM('EXECUTANDO','SUCESSO','ERRO') NOT NULL DEFAULT 'EXECUTANDO',
  detalhe        TEXT            NULL,
  PRIMARY KEY (id),
  KEY ix_log_job (job, iniciado_em),
  KEY ix_log_status (status)
) ENGINE=InnoDB;

-- Lock cooperativo: impede duas execuções do mesmo job em paralelo (CronJob atrasado).
CREATE TABLE IF NOT EXISTS _execucao_lock (
  job          VARCHAR(40)  NOT NULL,
  batch_id     CHAR(36)     NOT NULL,
  adquirido_em DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  expira_em    DATETIME(6)  NOT NULL,
  PRIMARY KEY (job)
) ENGINE=InnoDB;

-- Registros rejeitados pela validação (não entram em silver, ficam para análise).
CREATE TABLE IF NOT EXISTS registro_quarentena (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  _tabela     VARCHAR(64)     NOT NULL,
  _pk         VARCHAR(128)    NOT NULL,
  motivo      VARCHAR(255)    NOT NULL,
  payload     LONGTEXT        NOT NULL,
  detectado_em DATETIME(6)    NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  PRIMARY KEY (id),
  KEY ix_quarentena_tabela (_tabela, detectado_em)
) ENGINE=InnoDB;

-- Última versão conhecida de cada registro: base de leitura das transformações de silver.
CREATE OR REPLACE VIEW vw_registro_atual AS
SELECT b._tabela, b._pk, b._op, b._fonte_atualizado_em, b._ingest_ts, b.payload
FROM registro_bruto b
JOIN (
  SELECT _tabela, _pk, MAX(_id) AS _id_max
  FROM registro_bruto
  GROUP BY _tabela, _pk
) u ON u._tabela = b._tabela AND u._pk = b._pk AND u._id_max = b._id;
