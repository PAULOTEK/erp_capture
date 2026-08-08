-- dim_calendario: 2020-01-01 a 2035-12-31, gerada por produto cartesiano de dígitos.
-- Não usa WITH RECURSIVE porque o MariaDB limita a recursão a max_recursive_iterations
-- (1000 por padrão), abaixo dos ~5.844 dias do intervalo.
-- Idempotente: reexecutar não duplica nem altera datas já existentes.
INSERT INTO erp_silver.dim_calendario
  (data, ano, mes, dia, trimestre, semana_ano, dia_semana, nome_mes, fim_de_semana, ano_mes)
SELECT
  d,
  YEAR(d),
  MONTH(d),
  DAY(d),
  QUARTER(d),
  WEEK(d, 3),
  DAYOFWEEK(d),
  ELT(MONTH(d), 'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
      'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'),
  CASE WHEN DAYOFWEEK(d) IN (1, 7) THEN 1 ELSE 0 END,
  DATE_FORMAT(d, '%%Y-%%m')
FROM (
  SELECT DATE('2020-01-01') + INTERVAL (m.n * 1000 + c.n * 100 + dz.n * 10 + u.n) DAY AS d
    FROM (SELECT 0 AS n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL
          SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL
          SELECT 8 UNION ALL SELECT 9) u
   CROSS JOIN (SELECT 0 AS n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL
          SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL
          SELECT 8 UNION ALL SELECT 9) dz
   CROSS JOIN (SELECT 0 AS n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL
          SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL
          SELECT 8 UNION ALL SELECT 9) c
   CROSS JOIN (SELECT 0 AS n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL
          SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6) m
) calendario
WHERE d <= DATE('2035-12-31')
ON DUPLICATE KEY UPDATE data = VALUES(data)
