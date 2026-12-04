CREATE TABLE housing_price_index (
  period_code  VARCHAR(10) PRIMARY KEY,
  period_start DATE NOT NULL,
  price_index  DECIMAL(8,2),
  avg_price    INT,
  sold_count   INT,
  loaded_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE VIEW kpi_housing AS
SELECT
  period_start,
  price_index,
  avg_price,
  ROUND((price_index / LAG(price_index, 1)  OVER (ORDER BY period_start) - 1) * 100, 2) AS mom_pct,
  ROUND((price_index / LAG(price_index, 12) OVER (ORDER BY period_start) - 1) * 100, 2) AS yoy_pct
FROM housing_price_index;
