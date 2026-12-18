#!/usr/bin/env bash
# source_digest.sh -- one SHA-256 digest over the files whose change would invalidate a stored test/coverage/timing result.
# Usage (repo root): bash scripts/source_digest.sh          prints:  <digest>  (<N> files)
# Record the digest next to every result a script produces (mutation report, coverage run, timing log) and compare it with the
# current digest before calling a carried result valid: equal = "inputs unchanged since that run", different = "not valid, re-run".
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT" || exit 2
LIST=$(find rtl models tb scripts sim/Makefile sim/files.f synth -type f ! -path '*/build_*' ! -path '*/run_*' ! -path '*/annot*' ! -path '*/__pycache__/*' ! -path 'synth/build_timing/*' ! -name '*.pyc' ! -name '*.dat' 2>/dev/null | LC_ALL=C sort)
N=$(echo "$LIST" | wc -l)
D=$(echo "$LIST" | while IFS= read -r f; do sha256sum "$f"; done | sha256sum | cut -d' ' -f1)
echo "$D  ($N files)"
