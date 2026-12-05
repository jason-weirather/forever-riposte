# Forever Riposte

This repository builds a World of Warcraft: Forever addon that exports readable character state as Markdown through an in-game copy window. The installable addon is `ForeverRiposte/`. The initial client target is interface `16001`; verify the exact build when changing API assumptions.

## Implementation

- Write native addon Lua. Keep collection, Markdown rendering, and the window separable; use the `.toc` as the runtime load-order manifest.
- Use supported, client-specific APIs. Feature-detect missing functions and report unavailable, pending, or restricted data accurately. Never interpret missing information as zero, an empty collection, or completed progress.
- Check secret values before operations on them. Do not bypass restrictions, automate gameplay, or add network services, accounts, telemetry, or external executables to the addon.
- Bound collection work. Present the complete frozen report in a single edit box; verify exact text readback and fail visibly rather than silently truncating. Do not reintroduce arbitrary pagination.
- Keep mock state, test helpers, and optional simulators outside the installable addon. Do not include Blizzard assets or simulator source in releases.
- Preserve the repository's Apache-2.0 `LICENSE` and any third-party notices required by future dependencies.

## Verification and documentation

- Run `python3 scripts/run_tests.py` for the relevant local checks and `python3 scripts/package.py` to validate the release archive.
- Distinguish mock/simulator verification from testing inside WoW. Record a live client's build and actual results before claiming compatibility.
- Keep `README.md` installation steps and supported scope consistent with the implementation. Bank caching and historical dungeon tracking are future work. Preserve exact item variants and never merge incomplete item details.
- The packager includes only TOC-listed Lua files plus the license and README. Extend its explicit asset support when adding a new runtime file type.
- See `DEVELOPMENT.md` for the developer workflow and manual client checks. No CI or external service is required for local development.
