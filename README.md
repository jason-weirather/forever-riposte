# Forever Riposte

A World of Warcraft: Forever addon that turns your character's readable state into Markdown you can select, copy, and paste into a chat or document.

**This is version 0.2.0, an iteration on the first MVP.** It targets Forever's `1.60.1` API and interface `16001`. The previous build produced a live-client export; this revision still requires live validation. Missing or restricted information should be reported explicitly rather than presented as an empty inventory, a zero stat, or completed progress.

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
5. Out of combat, enter `/riposte`. Click **Select All**, then use your normal copy shortcut (`Ctrl+C` / `Cmd+C`) and paste into a text editor or chat. The entire report is in one edit box, without pagination. Verify the final `<!-- End of Forever Riposte snapshot -->` marker after pasting. If the client fails to retain the full document, copying is disabled and a warning is shown.

The window contains Markdown source, ready to copy. Its appearance in the game is a plain text editor; a Markdown-aware destination renders its headings and tables.

## Commands

| Command | Action |
| --- | --- |
| `/riposte` | Open the export window and collect a fresh report. |
| `/friposte` | Alias for `/riposte`. |
| `/riposte refresh` | Collect a fresh report. |
| `/riposte help` | Show command help. |

Refresh after changing gear, accepting or progressing a quest, or changing talents. Collection briefly retries pending item and instance data, then keeps the report fixed. If information is still pending, let the client load it and refresh again. Starting combat cancels an in-progress collection and preserves the previous report; use `/riposte` again after combat.

## What's in this version

The collectors request the following information through the client API. Availability varies with the installed build and character; an implemented section does not guarantee that every field is exposed.

| Section | Intended coverage |
| --- | --- |
| Character | Identity, level, location including permitted map coordinates, experience, and readable character statistics. |
| Resources and pet | Maximum resources and available details about the current pet. |
| Equipment | Equipped slots, exact item variants, available item properties, readable native tooltip text, and associated spell descriptions when exposed. |
| Bags | Carried items and available details, grouped only when complete readable item records match; retains every observed slot and quantity. |
| Quests | The active quest log, original log groups, objectives, and progress exposed by the client. |
| Completed quests | Returned completion IDs, sorted and deduplicated; no invented turn-in history. |
| Build | Available talents and known spells, reported cast times, base cooldowns and resource costs for known active spells. |
| Other progress | Skills/professions, reputation, and current instance saves where supported. |
| Auras | Readable current buffs/debuffs, durations, and tooltip text. |

This version does **not** reconstruct past dungeon runs or provide a bank cache. A current instance save is not a complete dungeon history. A quest ready for turn-in is not the same as a quest already handed in. Combat restrictions and secret values remain restrictions even if other fields are readable out of combat.

The report includes your character information. Review it before sharing; copy and paste are under your control. The addon does not require an account, an AI service, or a companion application.

## Changes in 0.2.0

- One copy operation, including long reports. No arbitrary 24 KB page limit.
- Read only tooltip text fields and documented text arguments, ignoring opaque display metadata. Native typed lines may still be incomplete; associated spell descriptions are supplemental, not a guarantee of full item effects.
- Compact inventory records without dropping different item variants, binding, durability or slot quantities. Redundant item metadata and zero combat ratings are omitted; spell descriptions and full item variant strings remain.
- Distinguish native current/effective attributes and the two health-regeneration returns. Mana regeneration is not duplicated as combat regeneration.
- Map coordinates, quest-log groups, and spell mechanics where exposed. No current cooldown, forbidden health, or gameplay action queries.

## Troubleshooting

**The addon is missing from the AddOns list.** Check the exact folder depth above and that you used the Forever installation, then fully restart the game after the first installation.

**The addon is out of date, or a section is unavailable.** Check the build with:

```text
/run print(GetBuildInfo())
```

Record all values printed, including the interface number. This MVP targets interface `16001`; being allowed to load on another build does not establish compatibility with it.

**A report is incomplete.** Run it out of combat and refresh once item data has loaded. A value marked unavailable, pending, or restricted is not zero. If something still looks wrong, include the build, the affected report section, and any error when reporting it.

**You changed an existing Lua file.** Use `/reload` to load the changes. After adding the addon for the first time, restart the game.

**You need to capture a Lua error.** Enable the game's error display, reload, and reproduce the problem:

```text
/console scriptErrors 1
/reload
```

Use `/console scriptErrors 0` afterward if you want to hide that display again. Copy the first error and its stack trace rather than only the final symptom.

## Development and releases

The source repository includes `DEVELOPMENT.md` with local checks, the packaging command, and the live-client verification checklist, plus `COVERAGE.md` describing each collector. The addon has no runtime dependencies. Python is used only by developer scripts.

The project is licensed under [Apache-2.0](LICENSE). No Blizzard art, game data, or simulator code is included.

Development follows [Blizzard's addon policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534). A future CurseForge release also needs to meet the [submission guidelines](https://support.curseforge.com/support/solutions/articles/9000199552-project-submission-guide-and-tips) and [WoW archive requirements](https://support.curseforge.com/support/solutions/articles/9000210425-curseforge-file-processor-errors-per-game). Local tests and a successful ZIP build do not establish live-client compatibility or platform approval.
