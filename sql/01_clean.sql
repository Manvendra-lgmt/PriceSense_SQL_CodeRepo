-- 01 CLEAN & STAGE
DROP SCHEMA IF EXISTS ps CASCADE;
CREATE SCHEMA ps;

-- 1. Typed and de-duplicated transactions (the export repeats 150 rows exactly).
CREATE TABLE ps.txn_typed AS
SELECT DISTINCT order_id, user_id, product_id,
       price::numeric AS price, quantity::numeric::int AS quantity,
       "timestamp"::timestamp AS ordered_at, channel
FROM raw.transactions;

-- 2. Products: fix category spelling/case, turn claims into an array, count units per pack.
CREATE TABLE ps.products AS
SELECT product_id,
       CASE WHEN category IS NULL THEN 'Unknown'
            ELSE INITCAP(REPLACE(LOWER(TRIM(category)), 'proten', 'protein')) END AS category,
       COALESCE(REGEXP_SPLIT_TO_ARRAY(TRIM(claims), '\s*,\s*'), '{}')             AS claims,
       pack_size,
       CASE pack_size WHEN 'Single' THEN 1 WHEN '4-Pack' THEN 4 WHEN '12-Pack' THEN 12 END AS units_in_pack
FROM raw.product_metadata;

-- 3. List price = the most frequent valid price of each product.
--    Dividing by it (price_index) compares like with like across a $5 single and a $140 12-pack.
CREATE TABLE ps.list_prices AS
SELECT product_id, MODE() WITHIN GROUP (ORDER BY price) AS list_price
FROM ps.txn_typed
WHERE price > 0 AND quantity > 0
GROUP BY product_id;

-- 4. Label every row with the reason it is dropped, so cleaning is auditable.
--    Price errors are judged against the product's own list price. A flat "price < 200" rule
--    can drop genuine 12-pack sales. Real ratios here end at 2.7x; the errors start at 58x.
CREATE TABLE ps.txn_flagged AS
SELECT t.*, l.list_price, t.price / l.list_price AS price_index,
       CASE WHEN t.quantity <= 0                                      THEN 'return (quantity <= 0)'
            WHEN t.price <= 0                                         THEN 'refund (price <= 0)'
            WHEN t.quantity >= 100                                    THEN 'bulk/entry error (quantity >= 100)'
            WHEN t.price NOT BETWEEN 0.25 * l.list_price AND 4 * l.list_price
                                                                      THEN 'price error (outside 0.25x-4x list)'
            ELSE 'kept' END AS row_status
FROM ps.txn_typed t
JOIN ps.list_prices l USING (product_id);

-- 5. One analysis table. LEFT JOINs keep orders with no geography or persona.
CREATE TABLE ps.orders AS
SELECT t.order_id, t.user_id, t.product_id, t.ordered_at, t.channel,
       t.price, t.quantity, t.price * t.quantity AS revenue, t.list_price, t.price_index,
       p.category, p.claims, p.pack_size, p.units_in_pack,
       COALESCE(c.persona, 'unknown')  AS persona,
       c.age_group, c.income_bracket, c.dietary_restriction,
       CASE g.state WHEN 'Calfornia' THEN 'California' WHEN 'NY' THEN 'New York'
                    ELSE COALESCE(g.state, 'Unknown') END AS state,
       COALESCE(g.city_tier, 'Unknown') AS city_tier,
       COALESCE(g.occasion, 'unknown')  AS occasion
FROM ps.txn_flagged t
JOIN      ps.products            p USING (product_id)
LEFT JOIN raw.consumer_insights  c USING (user_id)
LEFT JOIN raw.geography_occasion g USING (order_id)
WHERE t.row_status = 'kept';

CREATE TABLE ps.competitors AS
SELECT competitor_product_id, price::numeric AS price
FROM raw.competitor_pricing
WHERE price IS NOT NULL AND price::numeric > 0;

-- 6. Demand zones. Cut-offs are measured in query 1.2, not assumed.
ALTER TABLE ps.orders ADD COLUMN zone text GENERATED ALWAYS AS (
  CASE WHEN price_index < 0.85 THEN 'A: below 0.85x'
       WHEN price_index <= 1.20 THEN 'B: 0.85x-1.20x'
       ELSE 'C: above 1.20x' END) STORED;

-- 7. Micro-segment rules. Each is a customer/context trait (side_a) x a product/channel trait (side_b).
--    They describe who PAID above or below list. Found by exploring this data, so treat as hypotheses.
CREATE VIEW ps.order_rules AS
SELECT o.*, r.rule_id, r.rule_name, r.kind, r.side_a, r.side_b
FROM ps.orders o
CROSS JOIN LATERAL (VALUES
  ('P1','Dietary restriction x kosher/halal/jain/nut-free','premium',
      COALESCE(dietary_restriction <> 'None', false), claims && ARRAY['kosher','halal','jain-friendly','nut-free']),
  ('P2','CA/NY/CO x plant-based/vegan','premium',
      state IN ('California','New York','Colorado'), claims && ARRAY['plant-based','vegan']),
  ('P3','Age 45+ x diabetic-friendly','premium',
      COALESCE(age_group IN ('45-54','55+'), false), 'diabetic-friendly' = ANY(claims)),
  ('P4','High income x App','premium',
      COALESCE(income_bracket = 'High', false), channel = 'App'),
  ('P5','Gym occasion x Gym Kiosk','premium',
      occasion = 'gym', channel = 'Gym Kiosk'),
  ('D1','TX/GA x plant-based/vegan','discount',
      state IN ('Texas','Georgia'), claims && ARRAY['plant-based','vegan']),
  ('D2','Age 18-24 x diabetic-friendly','discount',
      COALESCE(age_group = '18-24', false), 'diabetic-friendly' = ANY(claims)),
  ('D3','Low income x Marketplace','discount',
      COALESCE(income_bracket = 'Low', false), channel = 'Marketplace'),
  ('D4','Tier 3 x 12-Pack','discount',
      city_tier = 'Tier 3', pack_size = '12-Pack')
) AS r(rule_id, rule_name, kind, side_a, side_b);

CREATE TABLE ps.rule_hits AS
SELECT order_id, COUNT(*) FILTER (WHERE side_a AND side_b) AS n_rules,
       MIN(rule_id) FILTER (WHERE side_a AND side_b)       AS first_rule
FROM ps.order_rules GROUP BY order_id;
ANALYZE;
