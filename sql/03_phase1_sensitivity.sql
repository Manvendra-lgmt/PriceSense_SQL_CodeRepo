-- PHASE 1: SENSITIVITY FRAMEWORK

\echo '\n1.1 Demand by absolute price band'
-- orders_per_product is flat, so band volume reflects how many products are listed there, not willingness to pay.
WITH b AS (
  SELECT *, WIDTH_BUCKET(list_price, ARRAY[0,10,20,30,50,80]::numeric[]) AS band FROM ps.orders
)
SELECT (ARRAY['<$10','$10-20','$20-30','$30-50','$50-80','$80+'])[band] AS list_price_band,
       COUNT(DISTINCT product_id) AS products, COUNT(*) AS orders,
       ROUND(100.0 * (COUNT(*) - LAG(COUNT(*)) OVER w) / LAG(COUNT(*)) OVER w, 1) AS naive_change_pct,
       ROUND(COUNT(*)::numeric / COUNT(DISTINCT product_id), 1) AS orders_per_product,
       ROUND(100.0 * COUNT(*) FILTER (WHERE pack_size = 'Single') / COUNT(*)) AS pct_single_packs
FROM b GROUP BY band WINDOW w AS (ORDER BY band) ORDER BY band;

\echo '\n1.2 Where exactly are the thresholds? Largest drop in packs per order, scanned in 0.01 steps'
-- For each candidate cut, compare the 0.03-wide windows just below and just above it.
WITH cuts AS (SELECT g / 100.0 AS cut FROM GENERATE_SERIES(75, 140) g),
scan AS (
  SELECT cut, AVG(quantity) FILTER (WHERE price_index <  cut) AS below,
              AVG(quantity) FILTER (WHERE price_index >= cut) AS above
  FROM cuts JOIN ps.orders ON price_index >= cut - 0.03 AND price_index < cut + 0.03
  GROUP BY cut
)
SELECT DISTINCT ON (cut < 1) CASE WHEN cut < 1 THEN 'below list' ELSE 'above list' END AS side,
       ROUND(cut, 2) AS price_vs_list, ROUND(below, 2) AS packs_just_below, ROUND(above, 2) AS packs_just_above,
       ROUND(100 * (above / below - 1)) AS change_pct
FROM scan ORDER BY cut < 1 DESC, above / below;

\echo '\n1.3 Demand curve: flat, cliff, flat, cliff'
WITH b AS (
  SELECT quantity, price_index,
         WIDTH_BUCKET(price_index, ARRAY[0,.75,.80,.85,.90,.95,1.05,1.10,1.15,1.20001,1.25,1.30]::numeric[]) AS band
  FROM ps.orders
), s AS (
  SELECT band, COUNT(*) AS orders, AVG(quantity) AS qty, AVG(price_index * quantity) AS rev FROM b GROUP BY band
)
SELECT (ARRAY['<0.75','0.75-0.80','0.80-0.85','0.85-0.90','0.90-0.95','0.95-1.05 (list)','1.05-1.10',
              '1.10-1.15','1.15-1.20','1.20-1.25','1.25-1.30','1.30+'])[band] AS price_vs_list,
       orders, ROUND(qty, 2) AS packs_per_order,
       ROUND(100 * (qty / LAG(qty) OVER (ORDER BY band) - 1), 1) AS change_vs_prev_pct,
       ROUND(100 * rev / MAX(rev) FILTER (WHERE band = 6) OVER ()) AS revenue_per_order_index,
       CASE WHEN qty / LAG(qty) OVER (ORDER BY band) < 0.80 THEN 'THRESHOLD' ELSE '' END AS flag
FROM s ORDER BY band;

\echo '\n1.4 Price sensitivity by persona: packs per order in each zone, and price paid'
SELECT persona, COUNT(*) AS orders,
       ROUND(AVG(quantity) FILTER (WHERE zone LIKE 'A%'), 2) AS packs_below_085,
       ROUND(AVG(quantity) FILTER (WHERE zone LIKE 'B%'), 2) AS packs_085_to_120,
       ROUND(AVG(quantity) FILTER (WHERE zone LIKE 'C%'), 2) AS packs_above_120,
       ROUND(AVG(price_index), 3) AS avg_price_index,
       ROUND((1.96 * STDDEV(price_index) / SQRT(COUNT(*)))::numeric, 3) AS price_moe_95
FROM ps.orders WHERE persona <> 'unknown' GROUP BY persona ORDER BY persona;

\echo '\n1.5 Order-size elasticity: one overall number hides the cliffs (log-log slope, 95% CI)'
-- Observational: it cannot see shoppers who saw a price and did not buy.
WITH v AS (
  SELECT g.scope, LN(price_index)::float8 AS x, LN(quantity)::float8 AS y
  FROM ps.orders CROSS JOIN LATERAL (VALUES ('persona: ' || persona), ('within zone ' || zone)) AS g(scope)
  WHERE persona <> 'unknown'
), r AS (
  SELECT scope, COUNT(*) AS n, REGR_SLOPE(y, x) AS e,
         SQRT((REGR_SYY(y, x) - POWER(REGR_SXY(y, x), 2) / REGR_SXX(y, x)) / (COUNT(*) - 2) / REGR_SXX(y, x)) AS se
  FROM v GROUP BY scope
)
SELECT scope, n AS orders, ROUND(e::numeric, 2) AS elasticity,
       ROUND((e - 1.96 * se)::numeric, 2) AS ci_low, ROUND((e + 1.96 * se)::numeric, 2) AS ci_high
FROM r ORDER BY scope;
