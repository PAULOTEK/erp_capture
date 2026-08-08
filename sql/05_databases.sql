-- Criação dos schemas (sem segredos, aplicado pelo pipeline no `migrate`).
CREATE DATABASE IF NOT EXISTS erp        CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS erp_bronze CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS erp_silver CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS erp_gold   CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
