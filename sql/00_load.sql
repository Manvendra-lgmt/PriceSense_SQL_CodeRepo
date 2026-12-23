-- 00 LOAD: every column lands as text, so bad values are handled explicitly in 01.
SET client_min_messages = warning;
DROP SCHEMA IF EXISTS raw CASCADE;
CREATE SCHEMA raw;

CREATE TABLE raw.transactions (order_id text, user_id text, product_id text, price text,
                               quantity text, "timestamp" text, channel text);
CREATE TABLE raw.consumer_insights (user_id text, persona text, trend_affinity text, age_group text,
                               gender_identity text, income_bracket text, dietary_restriction text);
CREATE TABLE raw.geography_occasion (order_id text, state text, city_tier text, occasion text);
CREATE TABLE raw.product_metadata (product_id text, category text, claims text,
                               ingredient_tags text, pack_size text);
CREATE TABLE raw.competitor_pricing (competitor_product_id text, price text, "timestamp" text);

-- Blank CSV fields become NULL.
\copy raw.transactions       FROM 'data/transactions.csv'       WITH (FORMAT csv, HEADER)
\copy raw.consumer_insights  FROM 'data/consumer_insights.csv'  WITH (FORMAT csv, HEADER)
\copy raw.geography_occasion FROM 'data/geography_occasion.csv' WITH (FORMAT csv, HEADER)
\copy raw.product_metadata   FROM 'data/product_metadata.csv'   WITH (FORMAT csv, HEADER)
\copy raw.competitor_pricing FROM 'data/competitor_pricing.csv' WITH (FORMAT csv, HEADER)
