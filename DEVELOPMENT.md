# Development

Forever Riposte is a native Lua addon for World of Warcraft: Forever. The initial target is interface `16001` / game version `1.60.1`; record the exact build used for every live-client check. This iteration emphasizes a reliable Markdown export and explicit gaps. It is not yet the exhaustive character archive described in the broader project plan.

## Working layout

| Path | Purpose |
| --- | --- |
| `ForeverRiposte/` | Installable addon; its `.toc` determines Lua load order. |
| `ForeverRiposte/Bank.lua` | Permitted bank capture, validation, per-character persistence and cached report collector. |
| `scripts/run_tests.py` | Runs the local Lua checks. |
| `scripts/package.py` | Builds a distributable ZIP using the Python standard library. |
| `tests/` | Simulated API inputs and tests; never shipped in the addon ZIP. |
| `dist/` | Generated release archives; never loaded by WoW. |

Keep data collection, report formatting, and the copy window separate. The production code must run against the actual game API; simulated data belongs in tests. Avoid a second HTML implementation of the addon that can drift from the Lua UI.

## Local checks

Use Python 3.10 or newer for the developer scripts. Create a local environment once; the pinned Lupa package supplies Lua 5.1, so a separate Lua installation is unnecessary:

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements-dev.txt
```

From the repository root:

```sh
.venv/bin/python scripts/run_tests.py
python3 scripts/package.py
```

The test runner loads the actual TOC-listed addon files in Lua 5.1 with simulated WoW APIs. Each suite gets a fresh runtime. Lupa is a development dependency only and is excluded from the addon ZIP. These checks can catch collection and formatting errors, but they do not prove that a particular Forever build exposes the same APIs or reproduces a simulator's widget behavior. No local server or game connection is used.

Useful fixtures include missing APIs, restricted values, uncached items/spells, an empty bag or quest log, long Unicode text, unexpected widget truncation, matching/distinct item stacks, tooltip projections, and a failing collector. Version 0.3.0 adds owned-native-tooltip restrictions/cleanup, mode selection, bounded spell loading, raw-regeneration provenance, separate aura-effect coverage, parent-linked profession records, and conservative compact item rendering. Conditional effects remain intact even when their numbers match a stat table. A failure in one section should leave the rest of the report usable and explain the gap.

Version 0.4.0 adds bank lifecycle and SavedVariables fixtures, complete-versus-incomplete inventory verification, cached item rendering without live queries, and automatic selection/focus checks. Keep malformed, restricted or delayed bank reads distinct from an empty bank. Test close/combat cancellation and an account-only banker without overwriting the last known character bank. The bank uses a separate bounded capture, not a request to fetch bank contents remotely.

## Package the addon

The packager reads `## Version:` from `ForeverRiposte/ForeverRiposte.toc` and produces `dist/ForeverRiposte-<version>.zip`:

```sh
python3 scripts/package.py
python3 scripts/package.py --output /tmp/ForeverRiposte-test.zip
```

It includes the manifest and its explicitly listed Lua files, plus this repository's unchanged `LICENSE` and user-facing `README.md`, all inside one `ForeverRiposte/` folder. It validates manifest paths, refuses symlinked inputs and traversal, and never recursively includes the repository. Tests, simulator files, development tools, and Mac archive metadata are excluded. Entries have fixed timestamps and permissions, and a stable order, so identical inputs produce the same bytes with the same Python/compression runtime.

The current packager supports Lua manifest entries only. If the addon gains XML or other runtime assets, extend the packager and validate those dependencies before releasing; silently omitting an asset is not acceptable.

Do not distribute a generic source-repository ZIP as the installable addon. CurseForge expects a folder with a matching `.toc` file. Its documentation also identifies Mac archive metadata as a cause of rejected uploads: use the packaging script instead of Finder's archive action. See [WoW archive processing](https://support.curseforge.com/support/solutions/articles/9000210425-curseforge-file-processor-errors-per-game) and [file submission details](https://support.curseforge.com/support/solutions/articles/9000197242-file-project-types-and-additional-fields).

## Verify in the real Forever client

1. Install into the selected client's actual `Interface/AddOns` folder as described in [README.md](README.md), restart, and enable the addon.
2. Capture `/run print(GetBuildInfo())` and enable `/console scriptErrors 1` while testing.
3. Open `/riposte` out of combat. Check identity and several stats against the character panel, equipment against tooltips, bags against inventory, and quests against the quest log. Confirm the header says version `0.4.0`, format `4`, and `Compact`.
4. Change a piece of gear or a quest objective, refresh, and confirm the report changes. Check that missing item data has an explicit status and resolves on a later refresh when the client supplies it.
5. Once collection finishes, copy immediately without clicking or selecting again. Verify that the complete report and final end marker paste into a plain text editor. Repeat with `/riposte full`, Refresh and the view button. Closing during collection must not later reopen the window or steal keyboard focus. Refresh preserves the selected mode; bare `/riposte` returns to compact. Switching modes collects again, so comparisons should be made while standing still with unchanged gear/buffs.
6. Check a character without an active pet, an empty or small quest log, and a character with more equipment/talents/spells. Confirm that empty and unavailable states are distinguishable.
7. Attempt to open or refresh during combat and verify the addon's stated behavior without protected-action or secret-value errors. Leave combat and confirm normal export works again.
8. Test alongside the player's usual addons, then with only Forever Riposte enabled if an error appears. Save the first error and exact reproduction steps.

Record failures and the build tested. Do not describe mocked checks as a successful in-game test. Simulator testing can shorten iteration, but the real client remains the compatibility check.

### Focused checks for 0.4.0

1. Before visiting a bank, verify that the report asks for a bank visit and does not claim the bank is empty.
2. Open the personal bank out of combat and wait briefly. Export while it remains open. Compare every container capacity, several stacks and item variants with the bank UI; include extra bank bags and a purchased socket with no bag if available.
3. Deposit, withdraw or split a stack, then wait and export again. Check the new count and observation time. Replacing a bank bag must update its capacity and contents without dropping other containers.
4. Move away from the bank and export again. The last-observed contents and timestamp must remain; the report must not describe them as live or carried items.
5. Use a normal `/reload` or logout/login and export before revisiting the bank. Confirm the same observation survives. A different character must have its own cache.
6. Trigger a refresh and close the bank promptly. Verify that an unfinished refresh preserves the previous observation with a warning. Reopen, allow capture to finish, and check recovery. Repeat only if naturally feasible with a combat interruption; do not force a protected interaction.
7. Compare at least one bank item's tooltip/stat detail with the observed bank visit. Missing optional details should be partial. Later changes in your gear or talents must not silently recalculate cached bank detail.
8. Check an account-only bank interaction if the client offers one. It must not erase or relabel the personal bank cache.

Record the exact build and results. Local fixtures cannot establish the game's real bank-loading order or platform clipboard behavior. Test the ZIP in game before publishing the update; use a Beta release while those checks are incomplete.

### Earlier tooltip and compact-output acceptance checks

The feedback came from a v0.2.0 export. These are acceptance checks for the changed behavior, not claims that the mock suite reproduced those live items:

| Check | What to compare |
| --- | --- |
| Missing item effects | Hover Really Sticky Glue, Faintly Glowing Skull, Troll's Blood Elixir, a mana potion, Rough Dynamite and a Waylaid Crate if owned. Compare actual wording, magnitudes, durations and crate requirements with both exports. Full view records the tooltip text source and native-pass outcome. Refresh after loading; unresolved text must remain marked unavailable/partial. |
| Buff effect coverage | Compare Kings/Wisdom/Arcane Intellect when present. A name and duration alone must leave identified effect-text coverage partial. Native-only text may remain unclassified rather than being certified complete. |
| Compact set text | Check that shared paragraphs match the original tooltip exactly and that each item points to the shared entry. Literal counts such as `4/5` must not become a claim that every printed bonus is active. |
| Variant and quantity handling | Differently bound, enchanted, suffixed or incomplete items stay separate. Known quantity totals may span those groups; all original bag/slot counts remain visible. |
| Professions | A linked parent/child pair can consolidate only when the client reports the relationship and the displayed states match. Inspect source IDs/parents in full view if rows still repeat. |
| Regeneration | Full view must identify `GetHealthRegen()` versus `GetHealthRegenFromSpirit()`, return indices 1/2 and unscaled values. Do not publish the suspicious combat return as a health-per-second rate or divide it by a guessed factor. |
| Quest flags and timing | Preserve an explicitly incomplete quest even when an objective says `1/1`. Confirm zero cast time is accompanied by the duration/channel caveat. |
| Formatting | Check item DPS precision, English plural text, non-ASCII names, Mac copy shortcuts and the final end marker in both modes. |

Record the actual client version/build/interface and any failures alongside the date. The offline fixtures do not establish a new live export size, collection speed, effect recovery rate or platform approval. Select only the game build actually checked.

### Applying the 0.4.0 patch

The delivered cumulative patch targets the uploaded v0.2.0 snapshot at `1ab676603f9a1adfc40de404d057b53915162b93`. It includes the earlier 0.3.0 improvements and the new 0.4.0 changes. From that repository, first inspect `git status --short` and `git rev-parse --short HEAD`. Preserve local changes before applying; do not reset or discard them to force a patch through. Do not apply this cumulative patch on top of an already-applied 0.3.0 patch.

```sh
git apply --check ~/Downloads/forever-riposte-1ab6766-v0.4.0.patch
git apply ~/Downloads/forever-riposte-1ab6766-v0.4.0.patch
.venv/bin/python scripts/run_tests.py
python3 scripts/package.py
```

`git apply --check` makes no changes. If it fails, inspect the differences between the current checkout and the uploaded snapshot before proceeding. The provided ZIP is independently installable; the patch is for updating the source repository.

## API and release boundaries

Use client-specific Blizzard API documentation and capability checks. A matching function name from Retail or Classic Era is insufficient evidence of Forever behavior. Check for restricted values before comparing, formatting, serializing, or storing them. A protected call wrapper does not make secret values readable.

Exports are initiated by the player. Bank observations also refresh in response to a permitted bank interaction and observed changes, only outside combat. Use supported read APIs, native per-character SavedVariables and bounded work. Keep dungeon history, account-wide storage and other unimplemented features out of advertised coverage. Publish source-readable, free addon files and preserve the existing Apache-2.0 license. Do not copy other addons' source unless their license permits it; BagBrother was used as a design reference only.

No simulator, Blizzard assets, or external game data belong in the release archive. Optional development tools remain separate installations with their own licenses. The local test suite requires no external account or live game connection.

Before publishing, update the version and release notes, verify the clean archive, repeat the relevant real-client checks, and tag only the Forever builds actually tested. Follow [Blizzard's addon policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534) and [CurseForge's moderation policies](https://support.curseforge.com/support/solutions/articles/9000197279-moderation-policies).
