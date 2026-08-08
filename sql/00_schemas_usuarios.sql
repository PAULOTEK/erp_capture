-- Schemas e contas de serviço. Executar como root/DBA.
-- As senhas vêm de variáveis de ambiente na aplicação do script (nunca literais no Git).
-- Uso: envsubst < sql/00_schemas_usuarios.sql | mysql -h ... -u root -p

CREATE DATABASE IF NOT EXISTS erp            CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS erp_bronze     CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS erp_silver     CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS erp_gold       CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- Aplicação do ERP: só o OLTP.
CREATE USER IF NOT EXISTS '${ERP_APP_USER}'@'%' IDENTIFIED BY '${ERP_APP_PASSWORD}'
  REQUIRE SSL;
GRANT SELECT, INSERT, UPDATE, DELETE ON erp.* TO '${ERP_APP_USER}'@'%';

-- Captura: lê o OLTP, escreve bronze. Precisa dos privilégios de replicação no modo binlog.
CREATE USER IF NOT EXISTS '${CAPTURE_USER}'@'%' IDENTIFIED BY '${CAPTURE_PASSWORD}'
  REQUIRE SSL;
GRANT SELECT ON erp.* TO '${CAPTURE_USER}'@'%';
GRANT SELECT, INSERT, UPDATE ON erp_bronze.* TO '${CAPTURE_USER}'@'%';
GRANT REPLICATION SLAVE, REPLICATION CLIENT ON *.* TO '${CAPTURE_USER}'@'%';

-- Transformação: lê bronze, escreve silver/gold.
CREATE USER IF NOT EXISTS '${TRANSFORM_USER}'@'%' IDENTIFIED BY '${TRANSFORM_PASSWORD}'
  REQUIRE SSL;
GRANT SELECT ON erp_bronze.* TO '${TRANSFORM_USER}'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, DROP, ALTER, INDEX ON erp_silver.* TO '${TRANSFORM_USER}'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, DROP, ALTER, INDEX, CREATE VIEW ON erp_gold.* TO '${TRANSFORM_USER}'@'%';

-- BI / marketplace: somente leitura, e só nas views publicadas.
CREATE USER IF NOT EXISTS '${BI_USER}'@'%' IDENTIFIED BY '${BI_PASSWORD}'
  REQUIRE SSL;
GRANT SELECT ON erp_gold.* TO '${BI_USER}'@'%';
REVOKE SELECT ON erp.* FROM '${BI_USER}'@'%';

FLUSH PRIVILEGES;
