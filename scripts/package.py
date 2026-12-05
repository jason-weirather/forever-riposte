#!/usr/bin/env python3
"""Build the installable addon ZIP with only Python's standard library."""

from __future__ import annotations

import argparse
import os
from pathlib import Path, PurePosixPath
import re
import stat
import sys
import tempfile
import zipfile


ADDON_NAME = "ForeverRiposte"
ZIP_TIMESTAMP = (1980, 1, 1, 0, 0, 0)
VERSION_PATTERN = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,79}\Z")
EXCLUDED_PARTS = {"__macosx", "node_modules", "tests", "test", "scripts", "sim", "dist"}


def checked_file(base: Path, relative: str) -> Path:
    """Resolve a manifest path without permitting traversal or symlink inputs."""
    normalized = relative.replace("\\", "/")
    parts = normalized.split("/")
    if (
        not normalized
        or PurePosixPath(normalized).is_absolute()
        or any(part in {"", ".", ".."} or ":" in part or "\x00" in part for part in parts)
        or any(part.startswith(".") or part.lower() in EXCLUDED_PARTS for part in parts)
    ):
        raise ValueError(f"Unsafe or development-only archive input: {relative!r}")
    if base.is_symlink():
        raise ValueError(f"Symlinked input directory is not allowed: {base}")
    path = base
    for part in parts:
        path = path / part
        if path.is_symlink():
            raise ValueError(f"Symlinked archive input is not allowed: {path}")
    if not path.is_file() or not stat.S_ISREG(path.stat().st_mode):
        raise ValueError(f"Archive input is missing or not a regular file: {path}")
    if not path.resolve().is_relative_to(base.resolve()):
        raise ValueError(f"Archive input escapes its directory: {relative!r}")
    return path


def collect_files(root: Path) -> tuple[str, dict[str, bytes], set[Path]]:
    """Read and validate every release input before writing any output."""
    addon = root / ADDON_NAME
    toc_name = f"{ADDON_NAME}.toc"
    toc = checked_file(addon, toc_name)
    toc_bytes = toc.read_bytes()
    versions: list[str] = []
    lua_paths: list[str] = []
    for line in toc_bytes.decode("utf-8-sig").splitlines():
        line = line.strip()
        match = re.fullmatch(r"##\s*Version\s*:\s*(.*?)\s*", line, re.IGNORECASE)
        if match:
            versions.append(match.group(1))
        elif line and not line.startswith("#"):
            lua_paths.append(line.replace("\\", "/"))
    if len(versions) != 1 or not VERSION_PATTERN.fullmatch(versions[0]):
        raise ValueError("The TOC must contain exactly one safe, nonempty '## Version:' value")
    if not lua_paths:
        raise ValueError("The TOC must list at least one Lua file")

    files = {f"{ADDON_NAME}/{toc_name}": toc_bytes}
    source_paths = {toc.resolve()}
    seen: set[str] = set()
    for relative in lua_paths:
        if PurePosixPath(relative).suffix.lower() != ".lua":
            raise ValueError(f"Unsupported TOC entry (only Lua is packaged): {relative!r}")
        if relative.casefold() in seen:
            raise ValueError(f"Duplicate TOC entry: {relative!r}")
        path = checked_file(addon, relative)
        seen.add(relative.casefold())
        files[f"{ADDON_NAME}/{relative}"] = path.read_bytes()
        source_paths.add(path.resolve())

    for name in ("LICENSE", "README.md"):
        path = checked_file(root, name)
        files[f"{ADDON_NAME}/{name}"] = path.read_bytes()
        source_paths.add(path.resolve())
    return versions[0], files, source_paths


def build_archive(root: Path, output: Path | None = None) -> tuple[Path, int]:
    version, files, source_paths = collect_files(root)
    output = output or root / "dist" / f"{ADDON_NAME}-{version}.zip"
    output = output.absolute()
    if output.suffix.lower() != ".zip":
        raise ValueError("The output filename must end in .zip")
    if output.is_symlink():
        raise ValueError(f"A symlink cannot be used as the archive output: {output}")
    if output.resolve() in source_paths:
        raise ValueError("The archive output would replace a release input")

    output.parent.mkdir(parents=True, exist_ok=True)
    temporary: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            prefix=f".{ADDON_NAME}-", suffix=".tmp", dir=output.parent, delete=False
        ) as handle:
            temporary = Path(handle.name)
        with zipfile.ZipFile(temporary, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
            for name, data in sorted(files.items()):
                info = zipfile.ZipInfo(name, ZIP_TIMESTAMP)
                info.create_system = 3
                info.external_attr = (stat.S_IFREG | 0o644) << 16
                archive.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        with zipfile.ZipFile(temporary) as archive:
            if archive.namelist() != sorted(files) or archive.testzip() is not None:
                raise ValueError("The generated archive failed validation")
        os.replace(temporary, output)
        temporary = None
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)
    return output, len(files)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, help="ZIP path (default: dist/ForeverRiposte-<version>.zip)")
    args = parser.parse_args(argv)
    root = Path(__file__).resolve().parents[1]
    try:
        output, count = build_archive(root, args.output)
    except (OSError, UnicodeError, ValueError, zipfile.BadZipFile) as error:
        print(f"Packaging failed: {error}", file=sys.stderr)
        return 1
    print(f"Built {output} ({count} files)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
