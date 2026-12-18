#!/usr/bin/env python3
"""check_docs_claims.py -- fails when documentation says something the repo contradicts.
Usage (repo root):  python3 scripts/golden/check_docs_claims.py          exit 1 on any ERROR (warnings do not fail)
Checks: (1) assertion count in README == named assertions in rtl/common/display_sva.sv
        (2) README waiver count == number of lint_off pragmas in rtl/;  phrase 'zero waivers' only if count is 0
        (3) README Fmax == last row of docs/timing_log.md; no 'closure'/'0 WNS' claim while the target is not met
        (4) coverage numbers in README == docs/coverage_report.md; a toggle % may only be reported if the coverage build measures toggles
        (5) register offsets in docs/spark_integration_plan.md == ADDR_* localparams in rtl/csr/display_sink_csr.sv
        (6) every relative markdown link and every tb/ or scripts/ path mentioned in README exists; no file:/// links
        (7) banned/unsupported phrases: '0 WNS', 'zero waivers' (if waivers exist), 'formal' (unless docs/formal_report.md exists)
        (8) WARN: claims of QuestaSim verification (no run log can be produced by the sandbox flow)"""
import re, os, sys, glob
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
rd = lambda p: open(os.path.join(ROOT, p), errors='replace').read() if os.path.exists(os.path.join(ROOT, p)) else ''
README, TLOG, COV, PLAN = rd('README.md'), rd('docs/timing_log.md'), rd('docs/coverage_report.md'), rd('docs/spark_integration_plan.md')
errs, warns = [], []
E = lambda m: errs.append(m); W = lambda m: warns.append(m)

# (1) assertions
names = set(re.findall(r'\b(a_[a-z0-9_]+)\b', rd('rtl/common/display_sva.sv')))
for m in re.finditer(r'(\d+)\s+named assertions', README):
    if int(m.group(1)) != len(names): E(f"README says {m.group(1)} named assertions; display_sva.sv has {len(names)}")
# (2) waivers
n_wv = sum(len(re.findall(r'lint_off', open(f, errors='replace').read())) for f in glob.glob(os.path.join(ROOT, 'rtl/**/*.sv'), recursive=True))
for m in re.finditer(r'(\d+)\s+documented inline waivers', README):
    if int(m.group(1)) != n_wv: E(f"README says {m.group(1)} inline waivers; rtl/ has {n_wv} lint_off pragmas")
if n_wv and re.search(r'zero waivers', README, re.I): E(f"README claims 'zero waivers' but rtl/ has {n_wv} lint_off pragmas")
# (3) Fmax
rows = [l for l in TLOG.splitlines() if l.startswith('|') and re.search(r'\d+\.\d+ MHz', l)]
last = None
if rows:
    m = re.search(r'(\d+\.\d+) MHz', rows[-1].split('|')[3]); last = float(m.group(1)) if m else None
for m in re.finditer(r'Fmax[^0-9\n]{0,40}?(\d+\.\d+) MHz', README):
    if last is not None and abs(float(m.group(1)) - last) > 0.01: E(f"README Fmax {m.group(1)} MHz != last timing_log row {last} MHz")
if re.search(r'0 WNS', README + TLOG): E("'0 WNS' appears in README/timing log (nextpnr reports negative slack when the target fails)")
# (4) coverage
mr = re.search(r'(\d+)/(\d+)\s+points', README); mc = re.search(r'(\d+)\s*/\s*(\d+)', COV.split('RTL')[-1]) if COV else None
if mr and COV and not re.search(rf'{mr.group(1)}\s*/\s*{mr.group(2)}', COV): E(f"README coverage {mr.group(1)}/{mr.group(2)} not found in docs/coverage_report.md")
# (4b) toggle coverage must come from a build that measures toggles
mk = rd('scripts/run_merged_coverage.sh')
if mk and COV and '--coverage-line' in mk and '--coverage-toggle' not in mk and not re.search(r'--coverage(?![-\w])', mk):
    if re.search(r'toggle[^\n]*?\d+\.\d+\s*%', COV, re.I):
        E("docs/coverage_report.md states a toggle-coverage percentage, but scripts/run_merged_coverage.sh builds line coverage only (--coverage-line); "
          "a toggle figure cannot come from it. Measure toggles with a --coverage-toggle build, or remove/relabel the number (e.g. 'historical combined line+toggle').")
# (5) register map
csr = rd('rtl/csr/display_sink_csr.sv')
real = {k: int(v, 16) for k, v in re.findall(r"ADDR_([A-Z_]+)\s*=\s*12'h([0-9A-Fa-f]+)", csr)}
alias = {'CTRL': 'CTRL', 'COLOR': 'COLOR', 'COLOR_CTRL': 'COLOR', 'STATUS': 'STATUS', 'STAT_COORD': 'STATUS', 'FRAME_CNT': 'FRAME_CNT',
         'STAT_FRAME': 'FRAME_CNT', 'IRQ_EN': 'IRQ_EN', 'IRQ_STAT': 'IRQ_STAT'}
for nm, off in re.findall(r'#define\s+REG_([A-Z_]+)\s+\(\*\(volatile uint32_t \*\)\(\s*\w+\s*\+\s*(0x[0-9A-Fa-f]+)\)\)', PLAN):
    key = alias.get(nm)
    if key is None: E(f"plan register REG_{nm} @ {off} does not exist in the CSR (CSR has {sorted(real)})")
    elif key not in real: E(f"plan register REG_{nm} maps to {key}, absent in CSR")
    elif int(off, 16) != real[key]: E(f"plan REG_{nm} @ {off} but CSR ADDR_{key} = 0x{real[key]:03X}")
# (6) links and paths
if 'file:///' in README: E("README contains file:/// links")
for m in re.finditer(r'\]\((?!http|#|mailto)([^)\s#]+)', README):
    if not os.path.exists(os.path.join(ROOT, m.group(1))): E(f"README link target missing: {m.group(1)}")
for p in set(re.findall(r'`((?:tb|scripts|rtl|docs|sim|synth)/[A-Za-z0-9_./-]+\.[a-z]+)`', README)):
    if not os.path.exists(os.path.join(ROOT, p)): E(f"README mentions a path that does not exist: {p}")
# (7)(8) phrases
if re.search(r'\bformal\b', README, re.I) and not os.path.exists(os.path.join(ROOT, 'docs/formal_report.md')): W("README uses the word 'formal' but docs/formal_report.md (proof logs) does not exist; fine only for 'formal' used as an adjective like 'formal definition'")
if re.search(r'QuestaSim', README): W("README claims QuestaSim verification; the agent flow cannot produce a Questa log. Say 'Questa .do flows are provided' unless the owner supplies logs")
print("\n".join(f"ERROR: {e}" for e in errs)); print("\n".join(f"WARN:  {w}" for w in warns))
print(f"[DOCS_CLAIMS] errors={len(errs)} warnings={len(warns)}")
sys.exit(1 if errs else 0)
