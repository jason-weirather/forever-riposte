# Changelog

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
