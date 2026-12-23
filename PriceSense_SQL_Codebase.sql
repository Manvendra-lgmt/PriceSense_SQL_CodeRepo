-- PriceSense: entry point. PostgreSQL 14+, run with psql from the repo root:
--   psql -d pricesense -f PriceSense_SQL_Codebase.sql
-- Rebuilds schemas "raw" and "ps" from data/*.csv, then prints every result.
\set ON_ERROR_STOP on
\pset pager off
\pset footer off
\i sql/00_load.sql
\i sql/01_clean.sql
\i sql/02_checks.sql
\i sql/03_phase1_sensitivity.sql
\i sql/04_phase2_context.sql
