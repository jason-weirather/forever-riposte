# Forever Riposte

A World of Warcraft: Forever addon that turns your character's readable state into Markdown you can select, copy, and paste into a chat or document.

**Version 0.4.0 adds a remembered character bank and automatic selection for copying.** It targets Forever's `1.60.1` API and interface `16001`. The previous release is reported working in game and published on CurseForge; this revision has offline Lua 5.1 tests and still requires its own in-game check. Missing or restricted information is reported explicitly rather than presented as an empty inventory, a zero stat, or completed progress.

## Install and try it

You only need the game and the addon files. Python, Lua development tools, and a simulator are **not** required to use the addon.

1. Close WoW. Extract the release ZIP. If you downloaded this repository's source instead, locate the **`ForeverRiposte` folder inside it**.
2. In Battle.net, select **World of Warcraft: Forever**, then use the settings menu's **Show in Finder / Show in Explorer** option to locate that installation. Find the selected client's `Interface/AddOns` directory; create `AddOns` inside `Interface` if necessary.
3. Copy the `ForeverRiposte` folder into `AddOns`. Check that the manifest is at exactly this depth:

   ```text
   <Forever client>/Interface/AddOns/ForeverRiposte/ForeverRiposte.toc
   ```

   The `.lua` files belong beside that `.toc` file. An extra enclosing repository or ZIP folder will prevent the game from finding the addon.
4. Start WoW, enable **Forever Riposte** in the AddOns list, and log in.
5. Out of combat, enter `/riposte`. Wait for collection to finish: the entire report is automatically focused and selected. Use your normal copy shortcut (`Ctrl+C` / `Cmd+C`) and paste into a text editor or chat. **Select All** remains available if you click elsewhere first. The report is in one edit box, without pagination. Verify the final `<!-- End of Forever Riposte snapshot -->` marker after pasting. If the client fails to retain the full document, copying is disabled and a warning is shown.

For this update, fully quit and restart WoW after replacing the addon folder: the manifest adds `Bank.lua` and a per-character SavedVariables declaration. Keep your normal `WTF` directory; it holds character settings and saved addon data.

The window contains Markdown source, ready to copy. Its appearance in the game is a plain text editor; a Markdown-aware destination renders its headings and tables.

## Commands

| Command | Action |
| --- | --- |
| `/riposte` | Collect a fresh compact report with less repeated metadata. |
| `/friposte` | Alias for `/riposte`. |
| `/riposte full` | Collect a fresh report including raw item variants, source metadata, and diagnostics. |
| `/riposte compact` | Explicitly select the compact view. |
| `/riposte refresh` | Collect again in the selected view. |
| `/riposte help` | Show command help. |

The **Full details / Compact view** button switches views by collecting a new snapshot. It does not reformat the previous frozen snapshot; gear, buffs and other state may have changed between exports. Both views are complete, single-copy documents.

Refresh after changing gear, accepting or progressing a quest, or changing talents. Collection briefly retries pending item, spell, bank and instance data, then keeps the report fixed. If information is still pending, let the client load it and refresh again. Starting combat cancels an in-progress collection and preserves the previous report; use `/riposte` again after combat. Closing the copy window while collection is running prevents the finished report from stealing focus.

## Include your bank anywhere

1. Visit a banker and open **this character's personal bank** out of combat. Leave it open briefly while the addon records and verifies the contents.
2. Run `/riposte` while it is open. Check **Character bank (last observed)** for the observation time, bank containers, item quantities and available details. If a refresh is still pending, leave the bank open and refresh the report.
3. Close the bank and travel elsewhere. `/riposte` now includes that saved observation without requiring another bank visit.

Bank changes observed while the bank is open trigger another capture. A completed capture is stored in the current character's native SavedVariables, which the game writes during a normal logout or `/reload`. Another character has a separate cache and must visit their own bank.

The bank section is always labeled **last observed**, with a UTC timestamp and age. It is not a live remote bank view. Item stats, durability and tooltip text also reflect that visit and are not recalculated from your current level, gear or talents. If an inventory read is incomplete, restricted, interrupted by combat, or cancelled by closing the bank, the last good snapshot is retained with a warning. A bank that has never been captured is reported as unavailable, not empty.

No BagBrother installation is needed. This version covers the personal bank and the contents of its bank bags, plus equipped bank-bag names and variants where exposed. Account/warband banks, guild banks and other characters are outside this feature. The capture uses short batches and bounded retries; it does not open the bank or move any items for you.

## What's in this version

The collectors request the following information through the client API. Availability varies with the installed build and character; an implemented section does not guarantee that every field is exposed.

| Section | Intended coverage |
| --- | --- |
| Character | Identity, level, location including permitted map coordinates, experience, and readable character statistics. |
| Resources and pet | Maximum resources and available details about the current pet. |
| Equipment | Equipped slots, item properties, readable tooltip text and associated spell descriptions. Full view includes raw variant strings; compact view references exact repeated set paragraphs once. |
| Bags | Carried items and details, grouped only when complete readable item records match; retains every observed slot and quantity. Separate totals can add quantities across distinct groups without merging those groups. |
| Character bank | Last verified observation of personal bank containers and their contents, retained per character; quantities, exact variants in full view, available stats and tooltip text, observation age and refresh warnings. |
| Quests | The active quest log, original log groups, objectives, and progress exposed by the client. |
| Completed quests | Returned completion IDs, sorted and deduplicated; no invented turn-in history. |
| Build | Available talents and known spells, reported cast times, base cooldowns and resource costs for known active spells. |
| Other progress | Skills/professions, reputation, and current instance saves where supported. |
| Auras | Readable current buffs/debuffs, durations, and tooltip text, with separate record and identified-effect coverage. |

This version does **not** reconstruct past dungeon runs. A current instance save is not a complete dungeon history. A quest ready for turn-in is not the same as a quest already handed in. Combat restrictions and secret values remain restrictions even if other fields are readable out of combat.

The report includes your character information. Review it before sharing; copy and paste are under your control. The addon does not require an account, an AI service, or a companion application.

## Changes in 0.4.0

- Add a per-character bank observation, available in exports anywhere after a permitted bank visit, with a separate timestamp and freshness warnings.
- Verify container layout, quantities and exact item variants before replacing the saved inventory. An incomplete capture preserves the previous snapshot; optional missing item details remain marked partial.
- Automatically focus and select the complete report after exact edit-box readback succeeds. This applies to `/riposte`, Refresh and view changes. Hidden, busy, empty or failed displays are not selected.
- Preserve the compact/full output and tooltip improvements from 0.3.0. The Markdown format is now version 4.

## Changes retained from 0.3.0

- Compact output is the default. It consolidates item properties, removes an exact duplicate title only when the client identifies it as the item-name line, shortens bag summaries, and hides raw item strings. Full details remain available through `/riposte full`.
- Exact repeated multiline tooltip paragraphs can be shared by equipped items with the same client-reported set ID. Their text and counts are preserved; set bonus activation is not inferred.
- Different item variants and incomplete records stay separate. A quantity summary can show the total across those groups, with unknown quantities explicitly counted separately. Full-precision item stats are used internally even when display values are rounded.
- After a readable structured tooltip query, an invisible addon-owned native tooltip can contribute additional public text. No alternate read is attempted after denied fields or failed queries. Missing or unclassified effect text remains a gap; this is not a guarantee that all live item effects are recovered.
- Empty descriptions can trigger bounded loads for spell IDs already observed on the character or carried items. Requests are deduplicated, capped, and share the existing three-pass collection limit.
- Aura-record coverage and identified effect-text coverage are separate. Names and timers alone no longer imply that buff effects were captured.
- Health regeneration moves to full-view diagnostics with exact function names, return indices and unscaled values. Armor is separate from magical resistance. No correction is guessed for unusual regeneration values.
- Matching profession rows can be consolidated when the client exposes the same ID or a direct parent relationship. Full view retains all source rows and IDs. Different states and unverified relationships remain separate.
- Quest completion follows the client's explicit flag even when objectives say `1/1`. Zero cast time is not described as an immediately completed effect. English plural fragments are cleaned conservatively, and item DPS display precision is reduced.

Poor quality or a cosmetic slot alone does not cause an item's text to be discarded. Stat values may still appear both in a table and in tooltip text: matching numbers do not prove that a line is redundant, especially inside a conditional effect. The compact view retains those lines and uncertainty. Recipes, inactive talent loadouts and historical dungeon runs remain future work.

## Troubleshooting

**The addon is missing from the AddOns list.** Check the exact folder depth above and that you used the Forever installation, then fully restart the game after the first installation.

**The addon is out of date, or a section is unavailable.** Check the build with:

```text
/run print(GetBuildInfo())
```

Record all values printed, including the interface number. This MVP targets interface `16001`; being allowed to load on another build does not establish compatibility with it.

**A report is incomplete.** Run it out of combat and refresh once item/spell data has loaded. A value marked unavailable, pending, or restricted is not zero. If an effect is still missing, compare the normal hovered tooltip with `/riposte full`; include the build, affected report section and first Lua error, if any. Full view reports the tooltip text source and whether the additional native pass was available. The addon never fills a denied field by guessing from another API.

**The bank is missing or older than expected.** Open the personal bank out of combat, leave it open, and refresh the report. Account-only storage does not grant access to the character bank. A warning explains when the previous snapshot was retained. After a successful capture, use a normal logout or `/reload` before testing persistence across sessions. Deleting this addon's per-character SavedVariables removes its remembered bank.

**You changed an existing Lua file.** Use `/reload` to load the changes. After first installation, adding a file or changing the manifest, fully restart the game.

**You need to capture a Lua error.** Enable the game's error display, reload, and reproduce the problem:

```text
/console scriptErrors 1
/reload
```

Use `/console scriptErrors 0` afterward if you want to hide that display again. Copy the first error and its stack trace rather than only the final symptom.

## Development and releases

The source repository includes `DEVELOPMENT.md` with local checks, the packaging command, and the live-client verification checklist, plus `COVERAGE.md` describing each collector. The addon has no runtime dependencies. Python is used only by developer scripts.

The project is licensed under [Apache-2.0](LICENSE). No Blizzard art, game data, or simulator code is included.

Development follows [Blizzard's addon policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534). CurseForge updates also need to meet the [submission guidelines](https://support.curseforge.com/support/solutions/articles/9000199552-project-submission-guide-and-tips) and [WoW archive requirements](https://support.curseforge.com/support/solutions/articles/9000210425-curseforge-file-processor-errors-per-game). Local tests and a successful ZIP build do not establish live-client compatibility or platform approval.
