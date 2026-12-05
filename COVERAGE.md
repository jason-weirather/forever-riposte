# Export coverage

Version **0.2.0** implements 13 collectors. It is an inspectable starting point for a broader exporter, not a claim to expose every field or reconstruct a character's history. The actual installed client controls availability.

| Collector | Implemented fields | Boundaries |
| --- | --- | --- |
| Character and location | Name, realm, race, class, faction, level, XP, rested XP, money, zone, subzone, bind location, map/instance context, guild, readable normalized map X/Y on the current map | Current character only; no account roster; coordinates may be unavailable inside instances |
| Character statistics | Maximum health/resources, attributes, armor, melee/ranged attack power, weapon speed/damage, crit/haste/avoidance/hit, healing, regeneration, spell-school damage/crit/resistance, supported nonzero combat ratings, native health/combat health and optional spirit health-regeneration returns | Current health is deliberately not requested because the target API declares it secret; live resource amounts are not collected. No unbuffed-stat reconstruction or proc simulation |
| Readable buffs and debuffs | Names, spell IDs, application counts, remaining duration, readable native tooltip lines | Restricted fields remain unavailable; bounded at 255 entries per filter |
| Current pet | Summoned pet's name, level, family, maximum health/resource | No stables, collection catalog, or live health |
| Equipment and item details | All standard equipment slots, optional ammunition slot, IDs, complete item variant strings, counts, quality/levels/types/binding category/vendor value, structured stats, associated spells and their public descriptions, durability, readable tooltip lines and text arguments | Enchant/set/effect text is retained when readable; some native typed lines require additional UI processing. Redundant item metadata is omitted |
| Carried bags and items | Backpack, four ordinary bags, reagent bag when its supported identifier is present; slots/free slots, item records and counts, instance bound and transaction-lock flags, same available item details as equipment, complete matching records grouped with all slot quantities retained | No bank, account storage, keyring, mailbox, or auctions; 200-slot cap per bag is explicit if reached |
| Active quests | Accepted IDs/titles/levels, suggested group, tracked status, complete/failed flags, type tags, objective text/counts, required money, original quest-log group headings | Log headings are not verified objective locations or turn-in NPCs. No quest selection or header changes. Full narrative, reward details, and available-but-unaccepted quests deferred |
| Completed quest flags | All readable returned IDs, sorted and deduplicated | No turn-in dates, repeated-completion counts, or inferred never-completed status |
| Talents | Active config, selected modern trait nodes and ranks, current/staged differences, available descriptions and unspent points; legacy purchased-talent fallback | Does not activate loadouts or commit edits. Inactive loadouts deferred |
| Spellbook | Returned player/pet entries, names/subtext, spell/action IDs, known/passive/off-spec state and descriptions, reported power costs/conditions, cast times, base cooldowns and base GCD for known active spells | No live cooldown values; flyouts retained as action records, not expanded. Temporary abilities outside spellbook not exhaustively enumerated |
| Professions and skills | Returned skill lines, IDs, categories, ranks/maxima/modifiers | No recipe catalog, reagent list, craftability, or UI header expansion |
| Reputation | Returned factions, IDs, standing/thresholds, watched and at-war flags | Collapsed headers can hide descendants and mark the section partial; no UI changes |
| Dungeon and raid lockouts | Saved instances, difficulty, raid flag, reset time, lock/extension flags, encounter totals and available killed states | Current saved state, not lifetime clears. A bounded request refreshes the instance cache; unconfirmed freshness is flagged |

## Status and copy contract

- `complete`: the implemented collector completed without an identified gap; this does not mean every conceivable character property exists in the report.
- `empty`: the supported query returned no records for that scope.
- `partial`: something was restricted, missing, still loading, inconsistent, or beyond an explicit scan bound.
- `unsupported`: the collector's required API is absent.
- `error`: the collector failed; following sections still run.

Zero and false remain real values. Unavailable information is never substituted with zero. Restrictions are checked before results are inspected or rendered. Inaccessible tables/fields are omitted and identified as incomplete. `pcall` only isolates errors; it does not make protected data readable.

Collection starts on `/riposte` or Refresh, runs only out of combat, and yields between sections. The addon makes at most three collection passes for loading data, requests each observed missing item ID at most once per export (up to 500 unique IDs), and requests instance data once. It does not query arbitrary item or quest catalogs.

The result is one frozen Markdown string in a single edit box, without an arbitrary page limit. Exact widget text readback is checked; if it fails, the original document is retained in memory, the incomplete display is cleared and the Select All control is disabled. Actual OS clipboard behavior still requires live-client verification. The report ends with `<!-- End of Forever Riposte snapshot -->`. There is no saved history or automatic transmission.

## API evidence and validation

The initial target is **Forever 1.60.1, interface 16001**. API signatures were checked against Blizzard's shipped API declarations and UI usage in the [pinned Forever source mirror](https://github.com/Gethe/wow-ui-source/tree/e52e9b10ac9a55e7e3a7956f407da0872bf8a922), whose commit identifies build 71309. This is a source-reference build, not a claim about the user's installed build.

Relevant primary declarations are under `Interface/AddOns/Blizzard_APIDocumentationGenerated`: `UnitDocumentation.lua`, `ItemDocumentation.lua`, `ContainerDocumentation.lua`, `TooltipInfoDocumentation.lua`, `UnitAuraDocumentation.lua`, `QuestLogDocumentation.lua`, `SharedTraitsDocumentation.lua`, `ClassTalentsDocumentation.lua`, `SpellBookDocumentation.lua`, `SkillInfoDocumentation.lua`, and `ReputationInfoDocumentation.lua`. Version 0.2.0 also uses public `TooltipDataArg` text fields, `SpellBookDocumentation.lua`, `SpellDocumentation.lua`, and `SpellSharedDocumentation.lua` in that mirror. `GetHealthRegen`, `GetPowerRegen`, `GetSpellBaseCooldown` and `C_Map.GetPlayerMapPosition` return conventions were cross-checked against the Forever API listings. Saved-instance tuple meanings were cross-checked with Blizzard's `RaidInfoFrameSocialView.lua`.

The repository tests run the production Lua in Lua 5.1 against simulated APIs. They cover formatting, restrictions, data fixtures, retries/cancellation, copy-window behavior, and failure isolation. They cannot reproduce the actual client VM's secret enforcement, game renderer, server cache timing, or platform clipboard shortcuts. Those require the live-client smoke test described in `DEVELOPMENT.md`.
