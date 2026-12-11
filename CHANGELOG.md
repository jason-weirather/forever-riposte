# Changelog

## 0.4.0 — 2026-12-11

- Add the current character's personal bank to Markdown exports. Visit the bank once to capture it; subsequent exports can use the saved observation anywhere, with its own UTC timestamp and age.
- Persist bounded, public bank inventory and item details in per-character SavedVariables. Bank bag contents are included through the client-reported containers. Account/warband banks, guild banks and other characters are outside this cache.
- Refresh after observed bank changes using short batches, bounded retries and a second inventory verification. Keep the last good snapshot when inventory data is incomplete, restricted or interrupted. Missing optional item details are explicit rather than treated as missing items.
- Automatically focus and select the entire finished report after successful exact text readback. Keep the Select All button; do not steal focus after the window closes or select a busy, empty or failed display.
- Retain all 0.3.0 compact/full and tooltip behavior; advance the Markdown format to 4. Add Lua 5.1 regression coverage for bank lifecycle, saved observations, stale/incomplete data and automatic selection.
- Validation: offline tests and archive checks; this update still needs its own live-client bank and clipboard smoke test.

## 0.3.0 — 2026-12-05

- Add compact default output and `/riposte full`, with a view button and refresh that preserves the selected mode. Each view remains one verified, frozen copy document.
- Consolidate item metadata, omit an exact duplicate typed item-title line, round displayed item stats and retain full precision for variant comparisons. Preserve ambiguous stat/effect text, distinct variants and incomplete item records; add separate quantity totals across repeated item IDs.
- Share exact multiline tooltip paragraphs only for the same reported item-set ID, retaining per-item references and literal set/bonus wording. No inferred activation or quality-based effect deletion.
- Supplement readable structured tooltips with public text from an invisible addon-owned native tooltip. Denied structured fields block this path; secret native text is omitted and marked incomplete. Full output includes collection provenance.
- Add bounded, deduplicated requests for missing descriptions of observed spells; no arbitrary spell catalog scan and no retry after description access denial.
- Separate aura-record coverage from identified effect-text coverage. Keep unresolved typed lines and unclassified native additions explicitly uncertain.
- Move health regeneration to full diagnostics with API function, return index and raw value. Remove physical armor from the magic-school table without changing the armor fields.
- Consolidate identical skill rows only with authoritative matching or parent-linked IDs. Full output retains all source records. Clarify quest completion flags and cast time versus effect duration.
- Clean simple English plural markup conservatively, preserving alternatives where locale or grammar is ambiguous.
- Fix missing item links being displayed as `No`; they now remain unavailable and cannot merge.
- Do not request item-cache loads after denied or failed item-property reads.
- Expand offline regression coverage and keep the source snapshot, patch application and release archive reproducible. Live-client verification of this revision is pending.

## 0.2.0 — 2026-12-05

- Removed 24 KB pagination: one verified complete edit-box document, with explicit failure on unexpected widget truncation.
- Project readable tooltip text only, including documented text arguments; add public item-location-specific or generic associated spell descriptions.
- Group complete matching carried stacks with exact variant identity, binding, transaction-lock and durability details; retain original slot quantities. Remove redundant metadata.
- Clarify stat terminology, omit reported zero combat ratings, separate native health/combat-health regeneration and avoid duplicated mana regeneration.
- Add permitted map coordinates, quest-log group labels and known active spell cost/cast/base cooldown metadata.
- Update fixtures and format version to 2. Live verification of this revision is pending.

## 0.1.0 — 2026-12-05

First MVP for manual Forever client testing, targeting interface 16001.

- Native Lua collectors for character state, gear/bags, progression and readable tooltip text.
- Markdown coverage/status table, literal-text escaping, and explicit unavailable/restricted values.
- Native frozen copy window, exact UTF-8-safe pagination, refresh and close controls.
- Bounded asynchronous item/cache refresh and cancellation on combat.
- Lua 5.1 simulated-API tests and deterministic installable ZIP packaging.
- Existing Apache-2.0 license preserved.

Offline tests pass. This version has not yet been tested in the actual game client or published to CurseForge.
