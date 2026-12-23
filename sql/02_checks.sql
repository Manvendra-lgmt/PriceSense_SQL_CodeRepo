-- 02 CHECKS: stop the run if cleaning went wrong, then show what was removed.
DO $$
BEGIN
  ASSERT (SELECT COUNT(*) = COUNT(DISTINCT order_id) FROM ps.orders), 'orders table has duplicate order_id';
  ASSERT (SELECT COUNT(*) FROM ps.txn_flagged) = (SELECT COUNT(*) FROM ps.txn_typed), 'rows lost before flagging';
  ASSERT (SELECT COUNT(*) FROM ps.orders) = (SELECT COUNT(*) FROM ps.txn_flagged WHERE row_status = 'kept'),
         'joins changed the row count';
  ASSERT (SELECT MAX(quantity) FROM ps.orders) < 100, 'bulk quantity survived cleaning';
  ASSERT (SELECT COUNT(DISTINCT state) FROM ps.orders WHERE state <> 'Unknown') = 8, 'expected 8 states';
  ASSERT NOT EXISTS (SELECT 1 FROM ps.products WHERE units_in_pack IS NULL), 'unmapped pack size';
  ASSERT NOT EXISTS (SELECT 1 FROM ps.orders WHERE persona NOT IN ('budget','casual','fitness','premium','unknown')),
         'unexpected persona';
END $$;

\echo '\n0.0 Exact duplicate rows removed'
SELECT (SELECT COUNT(*) FROM raw.transactions) AS raw_rows, (SELECT COUNT(*) FROM ps.txn_typed) AS distinct_rows,
       (SELECT COUNT(*) FROM raw.transactions) - (SELECT COUNT(*) FROM ps.txn_typed) AS duplicates_removed;

\echo '\n0.1 Cleaning audit (after removing exact duplicates)'
SELECT row_status, COUNT(*) AS rows, ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_rows,
       ROUND(MIN(price_index), 2) AS min_price_vs_list, ROUND(MAX(price_index), 2) AS max_price_vs_list
FROM ps.txn_flagged GROUP BY row_status ORDER BY rows DESC;

\echo '\n0.2 Why the bulk rows matter: share of revenue if they are left in'
SELECT COUNT(*) FILTER (WHERE quantity >= 100) AS bulk_rows,
       ROUND(100.0 * COUNT(*) FILTER (WHERE quantity >= 100) / COUNT(*), 2) AS pct_rows,
       ROUND(100.0 * SUM(price * quantity) FILTER (WHERE quantity >= 100) / SUM(price * quantity), 1) AS pct_revenue
FROM ps.txn_flagged WHERE quantity > 0 AND price_index BETWEEN 0.25 AND 4;

\echo '\n0.3 Clean base'
SELECT COUNT(*) AS orders, SUM(quantity) AS packs, ROUND(SUM(revenue)) AS revenue_usd,
       ROUND(AVG(revenue), 2) AS avg_order_usd FROM ps.orders;
