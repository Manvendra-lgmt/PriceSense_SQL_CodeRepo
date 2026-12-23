# PriceSense: SQL pricing intelligence for a high-protein snack launch

Built for the E-Cell IIT Guwahati × Ai Palette Summer Project 2026. The brief: use raw sales data to find
the price points where demand breaks, compare price sensitivity across personas, and say how prices should
vary by claim, state, city tier and occasion.

**Every number below is printed by the SQL in this repo.** See [`results/output.txt`](results/output.txt);
query numbers are in brackets.
The 9-slide summary is
[`deliverables/PriceSense_Pricing_Strategy_Memo.pptx`](deliverables/PriceSense_Pricing_Strategy_Memo.pptx).

## The answer

1. **Demand has two cliffs, not a slope [1.2, 1.3].** Measured against each product's own list price:

   | Price paid vs list | Packs per order |
   |---|---|
   | Below 0.85× | 4.5 |
   | 0.85× to 1.20× | 2.0 |
   | Above 1.20× | 1.5 |

   Inside each zone, order size does not respond to price (elasticity about 0) [1.5].
2. **Only two price points are worth testing [2.5].** About **0.84×** list for volume, about **1.19×** for margin.
   A 10% discount gives away price and gains nothing. Going past 1.20× loses a quarter of the packs.
3. **Unit cost decides between them [2.5].** The volume price wins if cost is below about 56% of list; above that,
   the margin price wins. The dataset has no costs, so the brand must supply this number.
4. **Personas do not differ [1.4].** Budget, casual, fitness and premium shoppers pay the same prices and react
   the same way. Persona-based pricing has no support in this data.
5. **Clean-label is the claim that carries a premium: +69%** within the same category and pack size [2.1].
   Keto-friendly (+26%) is borderline. High-protein (+3%) is not significant.
6. **State, city tier and occasion have no pricing effect of their own [2.2, 2.3].** Every gap comes from nine
   combinations, such as TX/GA × plant-based (0.85×) or gym occasion × gym kiosk (1.15×).

## Launch prices to test (USD) [2.7]

Reference = median list price of comparable catalogue products.

| Product | Reference | Volume price (0.84×) | Margin price (1.19×) |
|---|---|---|---|
| Single, clean-label | $18.45 | $15.50 | $21.96 |
| Single, other | $9.98 | $8.38 | $11.88 |
| 4-pack, other | $32.91 | $27.64 | $39.16 |
| 12-pack, other | $117.00 | $98.28 | $139.23 |

**Where to use each**
- **Volume price:** Marketplace, 12-packs in Tier 3 cities, plant-based in Texas and Georgia. Low-income Marketplace
  shoppers already pay 0.80× and Tier 3 12-pack buyers 0.72× [2.3]. That is deeper than needed: volume is the same at 0.84×.
- **Margin price:** gym kiosks, the app (where high-income shoppers already pay 1.18×), plant-based in California, New York and Colorado, and products certified
  kosher, halal, jain-friendly or nut-free. Three in four orders from the certified group's core shoppers (people with
  a dietary restriction) are already above the 1.20× cliff [2.4].
- Set prices by product, channel and region. The data also shows gaps by age, income and diet, but charging
  individuals differently on those traits is a legal and reputational risk.

## Limits

- **Orders only.** The data cannot show people who saw a price and left. Each product gets about 318 orders at any
  price [1.1], so conversion is unknown. A/B test the prices before rollout, with this pass mark [2.6]:
  at a unit cost of 50% of list, the margin price can lose up to 28% of orders, and the volume price 34%, before
  list price would earn more.
- **Observational and probably simulated.** The cliffs are unusually clean. The nine combinations were found by
  exploring this data; they hold in both half-years, but that is not independent proof.
- **Competitor prices have no pack size**, so they give a range ($11 to $54), not a like-for-like benchmark [2.8].

## Data cleaning

| Issue | Treatment |
|---|---|
| 150 exact duplicate rows | Removed |
| 509 orders with quantity of 100+ (1% of rows, **50% of revenue**) | Removed as bulk or entry errors |
| 497 prices at 58× to 191× list | Removed, judged per product instead of by a flat cut-off |
| 1,312 returns and refunds | Removed |
| `Calfornia`, `NY`, `Proten Shake`, `Protein bar` | Standardised (8 real states, not 10) |
| Missing persona or geography | Kept, labelled unknown |

47,682 of 50,150 rows remain. [`sql/02_checks.sql`](sql/02_checks.sql) stops the run if any of this breaks.

## Run it

Needs PostgreSQL 14+ and the five competition CSVs in `data/` (not redistributed here).

```bash
createdb pricesense
```

```bash
psql -d pricesense -f PriceSense_SQL_Codebase.sql
```

| File | Purpose |
|---|---|
| `PriceSense_SQL_Codebase.sql` | Entry point, runs everything in order |
| `sql/00_load.sql` | Load CSVs as text |
| `sql/01_clean.sql` | Types, cleaning, list prices, demand zones, combination rules |
| `sql/02_checks.sql` | Data checks and cleaning audit |
| `sql/03_phase1_sensitivity.sql` | Thresholds, demand curve, personas, elasticity |
| `sql/04_phase2_context.sql` | Claims, geography, occasion, trade-offs, A/B pass mark, launch prices |
| `results/output.txt` | Saved output of a full run |
| `deliverables/` | Pricing strategy memo (slides) |

## Revision note

This replaces the June 2026 version (SQL and slides), which recommended ₹119 / ₹149 / ₹179 and a +14% revenue gain. Those figures,
and its per-persona elasticities, were not produced by its SQL. The bulk orders were also left in, and the
"thresholds" it found reflected how many products sat in each price band.
