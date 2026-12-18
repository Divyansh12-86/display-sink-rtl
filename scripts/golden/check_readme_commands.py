#!/usr/bin/env python3
"""check_readme_commands.py -- Verify executable commands documented in README.md.

Parses fenced ```bash code blocks in README.md, tracks block-local `cd`
commands, skips interactive/Questa-only/user-media-placeholder commands, and
executes the remaining non-interactive verification/lint commands.
Exits 0 iff all executed commands pass (errors=0).
"""
from __future__ import annotations

import os
import re
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
README = os.path.join(ROOT, "README.md")

SKIP_PREFIXES = (
    "make regress",       # Questa flow (requires vsim)
    "make sim-pattern",   # Questa flow
    "make sim-tcon",      # Questa flow
    "make sim-scaler",    # Questa flow
    "make sim-color",     # Questa flow
    "make sim-csr",       # Questa flow
    "make sim-top",       # Questa flow
    "make sim-crv",       # Questa flow
    "make view",          # Interactive SDL2 GUI
    "make build-view",    # Requires libsdl2-dev GUI build
    "make wave",          # Interactive gtkwave
    "make synth",         # Slow Yosys target (tested separately)
)

SKIP_SUBSTRINGS = (
    "my_animation.gif",
    "path/to/my_frames",
    "my_video.mp4",
    "load_video.py --demo",
    "load_video.py --clear",
)


def extract_bash_blocks(text: str) -> list[list[str]]:
    blocks: list[list[str]] = []
    in_block = False
    cur: list[str] = []
    for line in text.splitlines():
        s = line.strip()
        if not in_block and s.startswith("```bash"):
            in_block = True
            cur = []
        elif in_block and s.startswith("```"):
            in_block = False
            blocks.append(cur)
        elif in_block:
            cur.append(line)
    return blocks


def should_skip(cmd: str) -> str | None:
    for p in SKIP_PREFIXES:
        if cmd == p or cmd.startswith(p + " "):
            return f"interactive/Questa-only ({p})"
    for sub in SKIP_SUBSTRINGS:
        if sub in cmd:
            return f"user-media helper ({sub})"
    return None


def main() -> int:
    if not os.path.isfile(README):
        print(f"ERROR: missing {README}")
        return 2

    with open(README, encoding="utf-8") as fh:
        text = fh.read()

    blocks = extract_bash_blocks(text)
    executed = 0
    skipped = 0
    errors = 0

    for b_idx, lines in enumerate(blocks, 1):
        cwd = ROOT
        for raw in lines:
            # Strip inline comments outside quotes
            cmd = raw.split("#", 1)[0].strip()
            if not cmd:
                continue
            m = re.match(r"^cd\s+(\S+)$", cmd)
            if m:
                target = os.path.abspath(os.path.join(cwd, m.group(1)))
                if os.path.isdir(target):
                    cwd = target
                else:
                    print(f"[FAIL] block {b_idx}: cd target missing: {target}")
                    errors += 1
                continue

            reason = should_skip(cmd)
            if reason is not None:
                skipped += 1
                print(f"[SKIP] ({reason}) {cmd}")
                continue

            executed += 1
            print(f"[RUN ] ({os.path.relpath(cwd, ROOT)}) {cmd}")
            res = subprocess.run(
                ["bash", "-lc", cmd],
                cwd=cwd,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                timeout=900,
            )
            if res.returncode != 0:
                errors += 1
                tail = "\n".join(res.stdout.splitlines()[-10:])
                print(f"[FAIL] rc={res.returncode}: {cmd}\n{tail}")
            else:
                last = res.stdout.strip().splitlines()[-1] if res.stdout.strip() else "(no output)"
                print(f"[PASS] {cmd} -> {last}")

    print(f"check_readme_commands: executed={executed} skipped={skipped} errors={errors}")
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
