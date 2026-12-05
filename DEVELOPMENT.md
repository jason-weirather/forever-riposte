# Development

Forever Riposte is a native Lua addon for World of Warcraft: Forever. The initial target is interface `16001` / game version `1.60.1`; record the exact build used for every live-client check. This iteration emphasizes a reliable Markdown export and explicit gaps. It is not yet the exhaustive character archive described in the broader project plan.

## Working layout

| Path | Purpose |
| --- | --- |
| `ForeverRiposte/` | Installable addon; its `.toc` determines Lua load order. |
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

Useful fixtures include missing APIs, restricted values, uncached items, an empty bag or quest log, long Unicode text, unexpected widget truncation, matching/distinct item stacks, tooltip projections, and a failing collector. A failure in one section should leave the rest of the report usable and explain the gap.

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
3. Open `/riposte` out of combat. Check identity and several stats against the character panel, equipment against tooltips, bags against inventory, and quests against the quest log.
4. Change a piece of gear or a quest objective, refresh, and confirm the report changes. Check that missing item data has an explicit status and resolves on a later refresh when the client supplies it.
5. Select and copy the report into a plain text editor. For a long report, select once and copy once; verify that the end marker is present and text was not silently cut off. Compare item effects against normal hovered tooltips (especially crates, elixirs and consumables). Verify native coordinates, spell costs and regeneration labels against the character/spellbook UI. Check non-ASCII names and normal Mac/Windows copy shortcuts.
6. Check a character without an active pet, an empty or small quest log, and a character with more equipment/talents/spells. Confirm that empty and unavailable states are distinguishable.
7. Attempt to open or refresh during combat and verify the addon's stated behavior without protected-action or secret-value errors. Leave combat and confirm normal export works again.
8. Test alongside the player's usual addons, then with only Forever Riposte enabled if an error appears. Save the first error and exact reproduction steps.

Record failures and the build tested. Do not describe mocked checks as a successful in-game test. Simulator testing can shorten iteration, but the real client remains the compatibility check.

## API and release boundaries

Use client-specific Blizzard API documentation and capability checks. A matching function name from Retail or Classic Era is insufficient evidence of Forever behavior. Check for restricted values before comparing, formatting, serializing, or storing them. A protected call wrapper does not make secret values readable.

Exports are initiated by the player. Use supported read APIs and bounded work. Keep bank caches, dungeon history, account-wide collection, and other future features out of the MVP's advertised coverage until implemented and verified. Publish source-readable, free addon files and preserve the existing Apache-2.0 license.

No simulator, Blizzard assets, or external game data belong in the release archive. Optional development tools remain separate installations with their own licenses. The local test suite requires no external account or live game connection.

Before publishing, update the version and release notes, verify the clean archive, repeat the relevant real-client checks, and tag only the Forever builds actually tested. Follow [Blizzard's addon policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534) and [CurseForge's moderation policies](https://support.curseforge.com/support/solutions/articles/9000197279-moderation-policies).
