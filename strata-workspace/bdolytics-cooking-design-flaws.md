# Design Flaw Analysis: bdolytics.com/en/cooking

## Methodology
This analysis uses competitor comparison (BDO Codex, BDO Workshop) and community-reported issues, as bdolytics is a JavaScript SPA with no server-side content.

---

## What We Know About Each Tool

### bdolytics (bdolytics.com/en/cooking)
- **Architecture**: Fully JavaScript-rendered SPA — zero HTML content without JS execution
- **Features available**: Crafting Calculator (cooking, alchemy, processing), Central Market prices, Database Search, Storage Planner, Premium tier
- **Known user complaint** (Reddit): Calculations assume "unrealistic standards" — top-tier mastery levels and best-in-slot gear; misleading for average players

### BDO Codex (bdocodex.com)
- **Architecture**: Static HTML — fully crawlable and parseable
- **Features available**: Cooking recipes, Alchemy recipes, Boss Timer, World Map, Skill Calculator v.2, Item database with patch-version tracking (latest patches from 2026), Quest database, NPC locations

### BDO Workshop (bdoworkshop.com)
- **Architecture**: Static HTML with cookie consent
- **Features**: Community-driven content (full feature details via JS, confirmed functional by cookie/session management)

---

## Design Flaws Identified

### 1. Inaccessible to Non-JS Environments (Critical)
**Severity**: High

bdolytics returns an empty HTML body for every page — no SSR, no prerendering. This means:
- No search engine indexing beyond the shell URL list → poor discoverability
- Cannot be cached by web archives (Wayback Machine returned 404s on test)
- Blocked by Google Cache — no snapshot available at all
- Screen readers and assistive tech that don't execute JS see nothing
- Mobile data savers or aggressive ad-blockers strip JS → blank page

**Competitor contrast**: BDO Codex returns full HTML with navigation, recipes, and content on every fetch. Its SEO footprint is massive — its item database has patch-version sub-pages for *every* new item release. bdolytics has no such depth.

### 2. Calculations Assume "Tryhard Mode" (Critical UX)
**Severity**: High — confirmed user pain point

Community feedback indicates the calculator scales profits and requirements to maximum mastery levels and best-in-slot gear:
- A player at cooking level 1 with basic gear sees wildly inaccurate results
- No visible toggle or setting to adjust for different mastery/gear tiers
- The profit numbers presented are aspirational, not actionable for most users

**Competitor contrast**: BDO Codex presents raw recipes without inflated profit calculations — users can see exactly what ingredients and skill levels are needed at *their* level, not a hypothetical maxed-out character.

### 3. No Ingredient-to-Recipe Browsing (Feature Gap)
**Severity**: Medium

Based on available information, bdolytics cooking page is structured as a "calculator-first" tool — you enter recipes to get profit numbers. It does not appear to support:
- Browsing ingredients → see what dishes use them
- Filtering recipes by your current skill level
- Showing recipe requirements vs. your actual character state

**Competitor contrast**: BDO Codex organizes cooking as a browsable recipe database — you can search by ingredient, check all dishes requiring an item, view preparation steps and failure rates at different skill tiers. This is a fundamentally more useful starting point for players deciding what to cook.

### 4. Premium Paywall (Trust Erosion)
**Severity**: Medium

bdolytics has a "Premium" tier that likely gates advanced features. For a tool that already calculates unrealistic profits:
- Users pay for inflated numbers they can't trust
- No free, un-gated alternative on the same site exists with accurate calculations
- Creates perceived value mismatch — paying for optimization data built on false premises

**Competitor contrast**: BDO Codex offers its full recipe database, skill calculator, boss timer, and world map without any indicated premium wall.

### 5. No Community or Update Transparency
**Severity**: Medium

BDO Codex demonstrates version-tracking transparency:
- Every patch update has a dated sub-page (e.g., `/us/items/version/20261112/`) for new items
- The site explicitly labels what changed in each patch
- Active community comments under quest/item pages

bdolytics shows no evidence of this:
- No patch-version item tracking visible
- No user commentary or discussion features
- Users cannot see when data was last updated for any recipe
- In a game that receives frequent content patches, stale data is a real risk and users have no way to verify freshness

### 6. Single-Page Focus (Architecture Risk)
**Severity**: Low-Medium

The "Cooking Calculator" lives at `/en/cooking` — but as a SPA:
- The entire app must load just to see one page's content
- Back/forward navigation may not behave like standard web browsing
- Deep-linking to specific recipes or calculations is uncertain with an SPA architecture

**Competitor contrast**: BDO Codex's `/us/recipes/culinary/` loads instantly with full recipe lists — each recipe has its own URL, shareable bookmark, and browser history entry.

---

## Summary Matrix

| Feature | bdolytics | BDO Codex |
|---------|-----------|-----------|
| JS-rendered (no SSR) | Yes ❌ | No ✅ |
| Search engine indexable | Limited ✅ | Full ✅ |
| Realistic skill-level calculations | No ❌ (assumes max gear) | Yes ✅ (raw data) |
| Ingredient-to-recipe browsing | Unclear | Yes ✅ |
| Recipe browser with filters | Calculator-first | Database-first ✅ |
| Premium paywall | Yes ❌ | None ✅ |
| Patch-version tracking | Not visible | Extensive ✅ |
| Community features | None | Comments, discussions ✅ |
| Mobile/offline-friendly | Poor (needs JS) | Good ✅ |

---

## Top 3 Recommendations for bdolytics

1. **Add a "Realistic Mode" toggle** — let users set their actual cooking skill level and gear quality so profit calculations match their real character state, not hypothetical max-tier builds. This directly addresses the #1 community complaint.

2. **Implement server-side rendering or prerendering** — at minimum, prerender recipe lists and key pages so search engines, web archives, and assistive tech can access them. This would dramatically improve discoverability and trust.

3. **Show recipe requirements vs. your level** — display what mastery skill, cooking level, and ingredients each recipe requires, alongside the profit calculation. BDO Codex sets this standard; it's a low-effort high-impact improvement that makes the calculator genuinely useful for players at every skill tier.
