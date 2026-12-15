# BDO Crafting Tool — Initial Product Spec

## Vision
A definitive, free-to-use Black Desert Online crafting calculator that dominates bdolytics by being accurate, transparent, and actually useful for players at every skill tier.

---

## Core Principles

1. **Everything is crawlable** — SSR/prerender on all data pages; no SPA walls
2. **Realistic by default** — calculations reflect the user's actual character, not a theoretical max build
3. **Open data, closed paywalls** — all calculations free; premium adds collaboration/convenience
4. **Fresh always** — automated update pipeline tied to game patches

---

## MVP Scope (V1)

MVP = **F1 + F2 + F3 + F6 + F8**

- Recipe Browser (with filters, search, sorting)
- Single-Recipe Calculator (realistic skill levels, failure-adjusted counts)
- Cascade Chain Expander (visual tree + table toggle)
- Patch-Aware Transparency (version tags, changelog page)
- Tier-Gated Scoring + Grind Path (the engine — this is what "realistic" means)

Post-MVP features shipped in order:
1. Bulk Production Planner (F4)
2. Price Tracking & Trends (F7)
3. Inventory Integration (F5) — V2 stretch goal

---

## Feature Surface Area

### F1: Recipe Browser (Landing Experience)
- Browsable list of cooking, alchemy, and processing recipes
- Filters: skill level required, materials available in inventory, profit range
- Search by ingredient name or recipe name
- Sort by profit/unit, profit/time, market demand, success rate
- Each recipe has its own URL for sharing/bookmarking

### F2: Single-Recipe Calculator
- Select a recipe → enter desired quantity
- Shows inputs needed, expected outputs, failure-adjusted material counts
- Profit calculation using current market prices
- Displays success rate at user's skill level (not assume-max)
- "Compare with alternatives" — shows next-best recipes by profit

### F3: Cascade Chain Expander (Killer Feature — MVP)
- User selects a final product and target quantity
- Tool expands the full cascade chain from raw materials → final product
- Shows every intermediate tier, bottleneck nodes, total raw material cost
- Failure rates compounded across all tiers at user's skill level
- Identifies which processing steps need the most attempts (highest waste)
- **Dual view mode with toggle**:
  - Visual tree: vertical flow diagram — raw materials at bottom → final product at top, arrows show conversion ratios, red/green highlights for failure-prone steps
  - Detailed table: each tier is a row with inputs, outputs, success rate, attempts needed

### F4: Bulk Production Planner (Post-MVP)
- Build a multi-product production plan ("I want X of item A, Y of item B")
- Aggregates all ingredient requirements across products
- Estimates total processing time and cost
- Export plan to CSV for spreadsheet reference

### F5: Inventory Integration (V2 Stretch Goal — not in MVP)
- Pushed to V2 to keep scope tight
- Will later include manual storage entry, "what can I craft right now", best-use suggestions

### F6: Patch-Aware Data Transparency
- Every recipe/ingredient shows patch version when it was last verified
- Changelog page for each game update (what recipes changed, new items added)
- Visual flags on affected pages when a player's current plan references modified recipes
- Timestamps on market price data

### F7: Price Tracking & Trends
- Historical price graphs for any ingredient or product
- Simple moving average indicators
- Buy-low/sell-high alerts (optional email notification)
- Price volatility score (stable vs. wild swings per item)

### F8: Tier-Gated Scoring + Grind Path (the engine — in MVP)

This is what makes "realistic by default" a defensible claim instead of a checkbox. Implemented and tested (`engine.ps1`, ported to `lib/strata_scoring.rb`).

Three rules the engine enforces that competitors do not:

1. **Hard tier gate.** A recipe above the player's tier is LOCKED, not "expensive." A tier-1 player must never be shown a tier-10 recommendation. (Before this rule was added, the engine recommended Bottle of Five Rivers to a tier-1 player — it reproduced the exact bdolytics failure.)
2. **Profit vs training are different questions.** A recipe that runs at a loss is not a profit pick, but it is often the best answer to "how do I reach the next tier." The engine separates them.
3. **Two scores, not one.**
   - **PW (Personal Worth)** — gain + cost at the player's tier. Answers "what should I craft right now."
   - **WI (Worth-It Score)** — gain + cost + broadness. Answers "what should the site feature for the widest audience." Broadness is the share of the player base that can actually attempt the recipe (tier 1 = 100%, tier 10 = 2%). Broadness must not enter a personal decision; it only drives what the site surfaces.

**Why this is the wedge:** the divergence between engine ranking and max-tier ranking is largest at low tiers — tier 1 through 3 is 53% of the player base, and it is also where every competitor is most wrong. The fix lands where the audience is biggest.

**Unverified assumptions in the current engine (must be resolved before shipping):**
- `attempts_per_tier = 120` is a placeholder, not the real mastery XP curve
- Whether mastery XP accrues from recipes *below* the player's tier. If it does not, the grind path must restrict to the player's tier band — at tier 5 the engine currently suggests Bread, which is likely wrong in-game
- The success-vs-tier curve (0.55 + 0.45 × tier/10) is a shape, not measured data

---

## Technical Architecture

### Frontend
- **Framework**: Next.js (React-based, SSR by default, supports ISR for data pages)
- **Styling**: Tailwind CSS for utility-first styling
- **State management**: React context + useReducer for calculator state (no heavy Redux needed)
- **Charts**: Lightweight charting library for price trends (e.g., lightweight-charts or Chart.js)

### Backend
- **Runtime**: Node.js with Next.js API routes or a separate Express/Fastify service
- **Database**: PostgreSQL for recipe data, inventory records, user accounts (optional), price history
- **Caching**: Redis for market price cache (prices change frequently, stale = useless)
- **Scheduling**: cron jobs or GitHub Actions for automated data refresh on patch days

### Data Pipeline
- **Scrape BDO Codex** static HTML pages → extract recipe ingredients, failure rates, requirements
- **Community formulas** → implement known success rate / mastery calculation math
- **Price aggregator** → pull from Central Market APIs or existing aggregator sites
- **Automated update** → on game patch, trigger pipeline to pull new recipe/item data and diff against current DB

### SEO & Accessibility
- Every page SSR-rendered — Google sees full HTML immediately
- Open Graph tags for recipe pages (social sharing preview)
- Semantic HTML structure (nav, main, article, table for recipe data)
- Keyboard navigable — no click-only interactions
- Sitemap.xml + robots.txt optimized for recipe taxonomy
- Canonical URLs on all pages

---

## Pages

| Page | Purpose | Crawlable? |
|------|---------|-----------|
| `/` | Landing with featured recipes and search | Yes |
| `/recipes/cooking` | Cooking recipe browser with filters | Yes |
| `/recipes/alchemy` | Alchemy recipe browser | Yes |
| `/recipes/processing` | Processing recipe browser | Yes |
| `/recipe/[id]` | Individual recipe detail page | Yes |
| `/calculator` | Single-recipe calculator (SSR result, JS-enhanced) | Yes |
| `/cascade` | Cascade chain expander | Partial (JS needed for interactivity) |
| `/bulk-planner` | Multi-product production plan builder | Partial |
| `/inventory` | Manual inventory input and "best use" suggestions | Partial |
| `/prices/[item]` | Price history and trend chart | Yes |
| `/changelog` | Patch-by-patch change log | Yes |
| `/about` | What this tool is, data sources, patch cadence | Yes |

---

## Data Model (Initial Schema)

### `recipes`
- id (PK)
- name
- type (cooking | alchemy | processing)
- required_cooking_level (nullable)
- required_skill_level (nullable — for alchemy/processing)
- base_success_rate (decimal %)
- patch_version_added (string)
- last_verified_patch (string)

### `recipe_ingredients`
- id (PK)
- recipe_id (FK → recipes)
- item_name
- quantity_required (integer)
- material_type (raw | processed — for cascade classification)

### `market_prices`
- id (PK)
- item_name
- price (decimal)
- timestamp
- source (central_market | user_reported)

### `price_history`
- id (PK)
- item_name (indexed)
- price
- recorded_at

### `inventory_entries` (per-user, optional later)
- id (PK)
- session_id or user_id
- item_name
- quantity
- location (storage | central_market)

### `patch_log`
- id (PK)
- patch_version
- release_date
- changes (text — summary of recipe/item modifications)

---

## Monetization Strategy

### Free Tier (everything listed above)
- All calculators, cascade expansion, bulk planner
- Recipe database with all filters and search
- Price tracking for any item
- Historical price charts

### Premium Add-Ons
- **Multi-user teams** — share crafting plans across a guild/partnership
- **Alerts & notifications** — email/push when prices hit thresholds or patches drop
- **Export & API** — CSV export of all data, REST API for addon developers
- **Advanced analytics** — ROI trend analysis, portfolio optimization recommendations
- **Ad-free** — if site runs useful ads, premium removes them

### Pricing Target
- $3–5/month for premium
- Free tier must remain fully functional (no "try before you buy" gimmicks)

---

## Success Metrics (Post-Launch)

1. **Search visibility** — rank #1 or #2 for "BDO cooking calculator", "BDO cascade planner", etc.
2. **Retention** — users returning weekly (patch cycles create recurring usage)
3. **Community trust** — mentioned positively on Reddit/Discord, not flagged as misleading
4. **Data freshness** — patch-day data updated within 24 hours of game update

---

## Open Questions

- [ ] How detailed should inventory management be? Just manual entry, or also Central Market API integration?
- [ ] Do we need user accounts at all, or is session-based storage sufficient for MVP?
- [ ] What's the minimum viable cascade chain depth? (3 tiers? 5? full game support?)
- [ ] Should we support pet skill bonuses in calculations? (pets affect gathering/processing speed)
- [ ] Price data sources — which aggregator sites are reliable, and can we legally scrape them?
- [ ] Community contributions — allow users to report prices or flag incorrect recipe data?
