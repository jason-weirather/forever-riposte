#!/usr/bin/env python3
"""Run the real addon Lua under Lua 5.1 with simulated WoW APIs."""
from __future__ import annotations

from pathlib import Path
import sys


def main() -> int:
    try:
        from lupa.lua51 import LuaRuntime
    except ImportError:
        print(
            "The tests need Lupa's Lua 5.1 runtime (development only).\n"
            "From the repository root, run:\n"
            "  python3 -m venv .venv\n"
            "  .venv/bin/python -m pip install -r requirements-dev.txt\n"
            "  .venv/bin/python scripts/run_tests.py",
            file=sys.stderr,
        )
        return 2

    root = Path(__file__).resolve().parents[1]
    addon = root / "ForeverRiposte"
    toc = addon / "ForeverRiposte.toc"
    sources = [addon / line.strip() for line in toc.read_text().splitlines()
               if line.strip() and not line.lstrip().startswith("#")]
    tests = sorted((root / "tests").glob("test_*.lua"))
    if not tests:
        print("No Lua test files found.", file=sys.stderr)
        return 1
    failures = 0
    for test in tests:
        try:
            lua = LuaRuntime(unpack_returned_tuples=True)
            assert lua.eval("_VERSION") == "Lua 5.1", "Tests require Lua 5.1"
            load = lua.eval("function(source, name) return assert(loadstring(source, name)) end")
            load((root / "tests" / "bootstrap.lua").read_text(), "@tests/bootstrap.lua")()
            namespace = lua.table()
            for source in sources:
                load(source.read_text(), "@" + str(source.relative_to(root)))("ForeverRiposte", namespace)
            load(test.read_text(), "@" + str(test.relative_to(root)))(namespace)
            print(f"PASS {test.name}")
        except Exception as error:
            failures += 1
            print(f"FAIL {test.name}: {error}", file=sys.stderr)
    print(f"{len(tests) - failures}/{len(tests)} suites passed under Lua 5.1. "
          "Simulated APIs; live-client validation is still required.")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
