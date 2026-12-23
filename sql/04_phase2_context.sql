-- PHASE 2: CONTEXTUAL OPTIMISATION

\echo '\n2.1 Claim premium on list price, within the same category and pack size'
-- One row per product. ln(list price) and the claim flag are demeaned inside each category x pack cell,
-- so the slope is a fixed-effects estimate. 12 claims are tested, so |t| must reach 2.9 to count (Bonferroni).
WITH p AS (
  SELECT p.*, LN(l.list_price) AS y, category || pack_size AS cell
  FROM ps.products p JOIN ps.list_prices l USING (product_id)
), c AS (SELECT DISTINCT UNNEST(claims) AS claim FROM ps.products),
x AS (
  SELECT claim, (claim = ANY(claims))::int AS has, cell,
         y - AVG(y) OVER w AS yd, (claim = ANY(claims))::int - AVG((claim = ANY(claims))::int) OVER w AS xd
  FROM p CROSS JOIN c WINDOW w AS (PARTITION BY claim, cell)
), r AS (
  SELECT claim, SUM(has) AS products, SUM(xd * yd) / SUM(xd * xd) AS b, SUM(xd * xd) AS sxx,
         SUM(yd * yd) AS syy, COUNT(*) - COUNT(DISTINCT cell) - 1 AS df
  FROM x GROUP BY claim
)
SELECT claim, products, ROUND(100 * (EXP(b) - 1), 1) AS premium_pct,
       ROUND(b / SQRT((syy - b * b * sxx) / df / sxx), 2) AS t_stat,
       CASE WHEN ABS(b / SQRT((syy - b * b * sxx) / df / sxx)) >= 2.9 THEN 'significant'
            WHEN ABS(b / SQRT((syy - b * b * sxx) / df / sxx)) >= 2.0 THEN 'borderline' ELSE 'not significant' END AS verdict
FROM r ORDER BY premium_pct DESC;

\echo '\n2.2 Pricing by state, city tier, occasion and channel'
-- "excl. rules" removes every order matched by a micro-segment rule: what is left of each effect.
SELECT d.dimension, d.value, COUNT(*) AS orders,
       ROUND(AVG(price_index), 3) AS price_index, ROUND(AVG(quantity), 2) AS packs_per_order,
       ROUND(AVG(revenue), 2) AS revenue_per_order,
       ROUND(AVG(price_index) FILTER (WHERE n_rules = 0), 3) AS price_index_excl_rules,
       ROUND(AVG(quantity)    FILTER (WHERE n_rules = 0), 2) AS packs_excl_rules
FROM ps.orders JOIN ps.rule_hits USING (order_id)
CROSS JOIN LATERAL (VALUES ('1 state', state), ('2 city tier', city_tier),
                           ('3 occasion', occasion), ('4 channel', channel)) AS d(dimension, value)
WHERE LOWER(d.value) <> 'unknown'
GROUP BY d.dimension, d.value ORDER BY d.dimension, price_index DESC;

\echo '\n2.3 Who pays above or below list? Price index for each side of a rule alone vs together'
-- Orders matched by any other rule are excluded. Neither trait matters alone; the combination does.
SELECT r.rule_id, r.rule_name, COUNT(*) FILTER (WHERE side_a AND side_b) AS orders,
       ROUND(AVG(price_index) FILTER (WHERE side_a AND NOT side_b), 2) AS only_a,
       ROUND(AVG(price_index) FILTER (WHERE side_b AND NOT side_a), 2) AS only_b,
       ROUND(AVG(price_index) FILTER (WHERE side_a AND side_b), 2)     AS both,
       ROUND(AVG(price_index) FILTER (WHERE side_a AND side_b AND ordered_at <  '2025-10-25'), 2) AS both_h1,
       ROUND(AVG(price_index) FILTER (WHERE side_a AND side_b AND ordered_at >= '2025-10-25'), 2) AS both_h2
FROM ps.order_rules r JOIN ps.rule_hits h USING (order_id)
WHERE h.n_rules - (side_a AND side_b)::int = 0
GROUP BY r.rule_id, r.rule_name ORDER BY r.rule_id DESC;

\echo '\n2.4 Do those segments react differently to price? Packs per order by zone (blank = under 30 orders)'
SELECT COALESCE(r.rule_name, '(no rule)') AS segment,
       CASE WHEN COUNT(*) FILTER (WHERE zone LIKE 'A%') >= 30 THEN ROUND(AVG(quantity) FILTER (WHERE zone LIKE 'A%'), 2) END AS below_085,
       CASE WHEN COUNT(*) FILTER (WHERE zone LIKE 'B%') >= 30 THEN ROUND(AVG(quantity) FILTER (WHERE zone LIKE 'B%'), 2) END AS from_085_to_120,
       CASE WHEN COUNT(*) FILTER (WHERE zone LIKE 'C%') >= 30 THEN ROUND(AVG(quantity) FILTER (WHERE zone LIKE 'C%'), 2) END AS above_120,
       ROUND(100.0 * COUNT(*) FILTER (WHERE zone LIKE 'C%') / COUNT(*)) AS pct_overpriced,
       ROUND(100 * AVG(price_index * quantity) / MAX(b.r0)) AS revenue_index
FROM ps.orders o JOIN ps.rule_hits h USING (order_id)
LEFT JOIN (SELECT DISTINCT rule_id, rule_name FROM ps.order_rules) r ON r.rule_id = h.first_rule
CROSS JOIN (SELECT AVG(price_index * quantity) AS r0 FROM ps.orders JOIN ps.rule_hits USING (order_id) WHERE n_rules = 0) b
WHERE h.n_rules <= 1
GROUP BY r.rule_id, r.rule_name ORDER BY r.rule_id DESC NULLS LAST;

\echo '\n2.5 Revenue vs volume vs profit: price points per order, by unit cost as % of list (list price = 100)'
-- No cost data was supplied, so profit is a sensitivity table, not a forecast.
-- Assumes the number of orders does not change with price, which this data cannot test.
WITH z AS (SELECT LEFT(zone, 1) AS z, AVG(quantity) AS q FROM ps.orders GROUP BY 1),
pts(label, p, z) AS (VALUES ('0.75x (too deep)', 0.75, 'A'), ('0.84x (volume price)', 0.84, 'A'),
                            ('0.90x (wasted discount)', 0.90, 'B'), ('1.00x (list)', 1.00, 'B'),
                            ('1.19x (margin price)', 1.19, 'B'), ('1.25x (over the cliff)', 1.25, 'C')),
e AS (SELECT label, p, q, MAX(q) FILTER (WHERE p = 1) OVER () AS q0 FROM pts JOIN z USING (z))
SELECT label, ROUND(100 * q / q0) AS volume, ROUND(100 * p * q / q0) AS revenue,
       ROUND(100 * (p - .3) * q / (.7 * q0)) AS profit_cost30, ROUND(100 * (p - .4) * q / (.6 * q0)) AS profit_cost40,
       ROUND(100 * (p - .5) * q / (.5 * q0)) AS profit_cost50, ROUND(100 * (p - .6) * q / (.4 * q0)) AS profit_cost60,
       ROUND(100 * (p - .7) * q / (.3 * q0)) AS profit_cost70
FROM e ORDER BY p;

WITH z AS (SELECT AVG(quantity) FILTER (WHERE zone LIKE 'A%') AS qa,
                  AVG(quantity) FILTER (WHERE zone LIKE 'B%') AS qb FROM ps.orders)
SELECT ROUND(100 * (0.84 * qa - 1.19 * qb) / (qa - qb)) AS volume_price_beats_margin_price_if_cost_below_pct,
       ROUND(100 * (0.84 * qa - 1.00 * qb) / (qa - qb)) AS volume_price_beats_list_if_cost_below_pct
FROM z;

\echo '\n2.6 Pass mark for the A/B test: % of orders each price can lose and still match list-price profit'
-- Conversion is not in the data, so this gives the test a decision rule. Negative = it must GAIN that % of orders.
WITH z AS (SELECT AVG(quantity) FILTER (WHERE zone LIKE 'A%') AS qa,
                  AVG(quantity) FILTER (WHERE zone LIKE 'B%') AS qb FROM ps.orders)
SELECT cost AS unit_cost_pct_of_list,
       ROUND(100 * (1 - (100 - cost) * qb / ((119 - cost) * qb))) AS margin_price_can_lose_pct,
       ROUND(100 * (1 - (100 - cost) * qb / ((84 - cost) * qa)))  AS volume_price_can_lose_pct
FROM z CROSS JOIN GENERATE_SERIES(30, 80, 10) AS cost ORDER BY cost;

\echo '\n2.7 Launch price starting points: catalogue list prices and the two test prices (USD)'
SELECT pack_size, CASE WHEN 'clean-label' = ANY(claims) THEN 'clean-label' ELSE 'other' END AS claim_group,
       COUNT(*) AS products,
       ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY list_price)::numeric, 2) AS p25,
       ROUND(PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY list_price)::numeric, 2) AS median,
       ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY list_price)::numeric, 2) AS p75,
       ROUND(0.84 * PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY list_price)::numeric, 2) AS volume_price_084x,
       ROUND(1.19 * PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY list_price)::numeric, 2) AS margin_price_119x
FROM ps.products JOIN ps.list_prices USING (product_id)
GROUP BY 1, 2, units_in_pack ORDER BY units_in_pack, 2;

\echo '\n2.8 Competitor price range (USD; no pack size supplied, so not comparable per unit)'
WITH m AS (
  SELECT competitor_product_id, PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY price)::numeric AS price
  FROM ps.competitors GROUP BY 1
)
SELECT COUNT(*) AS products, ROUND(MIN(price), 2) AS lowest,
       ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY price)::numeric, 2) AS median, ROUND(MAX(price), 2) AS highest
FROM m;
