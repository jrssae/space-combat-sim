#!/usr/bin/env python3
"""Hands the textures one Linux runner imported to every CI job that runs the game: the test shards would each take up to 20 minutes
to import them, the Mac job an hour.

Godot's BPTC encoder takes eight blocks at a time on x86 and one at a time on ARM, so the high-quality maps take a Mac runner eight
times as long as a Linux one. Godot accepts a streamed texture imported elsewhere when the checksums of its source and its results
agree. The Mac imports the rest itself: meshes, scenes, sounds, and the few plain compressed textures, which Godot refuses without
the ETC2/ASTC copy that a macOS export makes the project ask for (a second or so each).

The other Linux jobs need no import of their own, so they get the rest as well (`pack --rest`).

Usage:
    python3 scripts/imported_textures.py pack --out DIR    # after an import: DIR gets the generated textures' imported files, laid out
                                                           # to be copied over a checkout that has the same generated assets
                                    [--rest DIR]           # and this one what else was imported, for a job on the same system
    python3 scripts/imported_textures.py check             # after the Mac's build: exit 1 if it encoded a streamed texture again
    --project DIR                                          # another project than this one
"""

from __future__ import annotations

import argparse
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEXTURE = re.compile(r'^importer="(?:streamed_texture_2d|texture)"$', re.MULTILINE)
STREAMED = 'importer="streamed_texture_2d"'
RESULTS = re.compile(r"^dest_files=\[(.*)\]$", re.MULTILINE)
FORMATS = re.compile(r'^"imported_formats": \[(.*)\]', re.MULTILINE)
# "<source name>-<hash>.<format>.stex": Godot keeps the checksums of source and results beside them as "<source name>-<hash>.md5".
BASE = re.compile(r"^(.+-[0-9a-f]{32})\.")


def textures(project: Path) -> dict[Path, str]:
    """The generated textures' `.import` files, with their text."""
    found = {path: path.read_text(encoding="utf-8") for path in sorted((project / "assets" / "generated").rglob("*.import"))}
    return {path: text for path, text in found.items() if TEXTURE.search(text)}


def results(project: Path, sidecar: str) -> list[Path]:
    """The files an import left for one texture and their checksums; empty if the texture has not been imported."""
    line = RESULTS.search(sidecar)
    files = [project / name for name in re.findall(r'"res://([^"]+)"', line[1])] if line else []
    base = BASE.match(files[0].name) if files else None
    return [*files, files[0].with_name(f"{base[1]}.md5")] if base else []


def others(project: Path, taken: dict[Path, str]) -> dict[Path, str]:
    """Every other `.import` file of the project whose results are there, with its text. What is missing Godot imports later."""
    top = [path for path in project.iterdir() if path.is_dir() and not path.is_symlink() and path.name not in {"reports", "build"}]
    found = [path for folder in top if not folder.name.startswith(".") for path in sorted(folder.rglob("*.import"))]
    texts = {path: path.read_text(encoding="utf-8") for path in [*found, *sorted(project.glob("*.import"))] if path not in taken}
    return {path: text for path, text in texts.items() if (files := results(project, text)) and all(file.is_file() for file in files)}


def pack(project: Path, out: Path, rest: Path | None = None) -> int:
    found = textures(project)
    if not found:
        print("imported_textures.py: no textures in assets/generated", file=sys.stderr)
        return 1
    packed = copy(project, found, out)
    return packed or (copy(project, others(project, found), rest) if rest else 0)


def copy(project: Path, found: dict[Path, str], out: Path) -> int:
    size = 0
    for sidecar, text in found.items():
        files = results(project, text)
        if not files or not all(path.is_file() for path in files):
            print(f"imported_textures.py: {sidecar.relative_to(project)} is not imported; run the import first", file=sys.stderr)
            return 1
        for path in [sidecar, *files]:
            target = out / path.relative_to(project)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.unlink(missing_ok=True)
            try:
                target.hardlink_to(path)  # gigabytes, on a runner with a small disk
            except OSError:
                shutil.copy2(path, target)
            size += path.stat().st_size
    print(f"imported_textures.py: {len(found)} imported files in {out.name}, {size / 1e6:.0f} MB")
    return 0


def check(project: Path) -> int:
    found = {sidecar: text for sidecar, text in textures(project).items() if STREAMED in text}
    bad = []
    for sidecar, text in found.items():
        # An import on a Mac makes both formats, one on Linux only the first.
        formats = FORMATS.search(text)
        if not results(project, text) or (formats and "etc2_astc" in formats[1]):
            bad.append(str(sidecar.relative_to(project)))
    if bad or not found:
        print(f"imported_textures.py: {len(bad)} of {len(found)} streamed textures were imported here, not taken from Linux:", file=sys.stderr)
        print(*bad, sep="\n", file=sys.stderr)
        return 1
    print(f"imported_textures.py: all {len(found)} streamed textures are the ones Linux imported")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("pack", "check"):
        command = commands.add_parser(name)
        command.add_argument("--project", type=Path, default=ROOT)
        if name == "pack":
            command.add_argument("--out", type=Path, required=True)
            command.add_argument("--rest", type=Path)
    args = parser.parse_args(argv)
    return pack(args.project, args.out, args.rest) if args.command == "pack" else check(args.project)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
