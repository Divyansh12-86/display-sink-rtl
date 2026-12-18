#!/usr/bin/env python3
"""check_repo_hygiene.py -- is the repository minimal, presentable on GitHub, and small enough to upload for review?
Usage (repo root):  python3 scripts/golden/check_repo_hygiene.py [--max-total-kb 1024] [--max-file-kb 300] [--max-files 250]
Looks at the files that would be committed or zipped (git ls-files -co --exclude-standard, or a directory walk with the same excludes).
ERRORS: generated/build artifacts present; any file over --max-file-kb unless listed in scripts/hygiene_allowlist.txt ('path  # reason');
        total size over --max-total-kb; absolute personal paths (/home/<user>/, C:\\Users\\) in text files; missing LICENSE/README/.gitignore/CI workflow;
        .gitignore missing the build patterns; release zip (../display-sink-rtl_release.zip) over 1 MB or not equal to the file list.
WARNINGS: more than --max-files files; byte-identical duplicate files over 1 KB; README lacks expected sections; docs/agent_log.md over 60 KB."""
import os, re, sys, hashlib, subprocess, fnmatch, zipfile
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
arg = lambda k, d: type(d)(sys.argv[sys.argv.index(k) + 1]) if k in sys.argv else d
MAX_TOTAL, MAX_FILE, MAX_FILES = arg('--max-total-kb', 1024), arg('--max-file-kb', 300), arg('--max-files', 250)
EXC = ['.git', 'sim/build_', 'sim/run_', 'sim/annot', 'sim/obj_dir', 'sim/work', 'synth/build_timing', '__pycache__']
def files():
    if os.path.isdir(os.path.join(ROOT, '.git')):
        r = subprocess.run(['git', 'ls-files', '-co', '--exclude-standard'], cwd=ROOT, capture_output=True, text=True)
        if r.returncode == 0: return sorted(x for x in r.stdout.split('\n') if x and os.path.isfile(os.path.join(ROOT, x)))
    out = []
    for d, ds, fs in os.walk(ROOT):
        rel = os.path.relpath(d, ROOT).replace('\\', '/')
        ds[:] = [x for x in ds if not any(((rel + '/' + x).lstrip('./')).startswith(e) or x == e for e in EXC)]
        for f in fs: out.append(os.path.normpath(os.path.join(rel, f)).replace('\\', '/'))
    return sorted(out)
F = files(); errs, warns = [], []; E = errs.append; W = warns.append
FORBID = ['sim/build_*', 'sim/run_*', 'sim/annot*', 'sim/obj_dir/*', 'sim/work/*', 'sim/crv_*', 'synth/build_timing/*', '*.vcd', '*.fst', '*.wlf', '*.dat', '*.pyc',
          '*__pycache__*', '*.log', '*.bak', '*.orig', '*.rej', '*.swp', '.DS_Store', 'transcript', 'modelsim.ini', '*.o', '*.a']
bad = [f for f in F if any(fnmatch.fnmatch(f, p) or fnmatch.fnmatch(os.path.basename(f), p) for p in FORBID)]
if bad: E(f"{len(bad)} generated/build files would be committed or zipped, e.g. {bad[:6]}")
allow = set()
ap = os.path.join(ROOT, 'scripts/hygiene_allowlist.txt')
if os.path.exists(ap): allow = {l.split('#')[0].strip() for l in open(ap) if l.strip() and not l.startswith('#')}
sizes = {f: os.path.getsize(os.path.join(ROOT, f)) for f in F}
big = [(f, s // 1024) for f, s in sizes.items() if s > MAX_FILE * 1024 and f not in allow]
if big: E(f"files over {MAX_FILE} KB (not in scripts/hygiene_allowlist.txt): {sorted(big, key=lambda x: -x[1])[:6]}")
total = sum(sizes.values()) // 1024
if total > MAX_TOTAL: E(f"total size {total} KB exceeds {MAX_TOTAL} KB")
if len(F) > MAX_FILES: W(f"{len(F)} files (more than {MAX_FILES}); remove what a reader does not need")
pat = re.compile(r'/home/[A-Za-z0-9_.-]+/|C:\\Users\\|/Users/[A-Za-z0-9_.-]+/')
leak = []
for f in F:
    if sizes[f] < 2_000_000 and not f.endswith(('.png', '.jpg', '.jpeg', '.zip', '.gif', '.mp4', '.pdf', '.bin')):
        try:
            for i, l in enumerate(open(os.path.join(ROOT, f), errors='ignore'), 1):
                if pat.search(l): leak.append(f"{f}:{i}"); break
        except OSError: pass
if leak: E(f"absolute personal paths in {len(leak)} files, e.g. {leak[:5]}")
for need in ('README.md', 'LICENSE', '.gitignore'):
    if need not in F and not os.path.exists(os.path.join(ROOT, need)): E(f"missing {need}")
if not any(f.startswith('.github/workflows/') and f.endswith(('.yml', '.yaml')) for f in F): E("no CI workflow in .github/workflows/")
gi = open(os.path.join(ROOT, '.gitignore')).read() if os.path.exists(os.path.join(ROOT, '.gitignore')) else ''
for must in ('sim/build_', 'annot', '.dat', '__pycache__'):
    if must not in gi: E(f".gitignore does not cover '{must}'")
seen = {}
for f in F:
    if sizes[f] > 1024:
        h = hashlib.sha256(open(os.path.join(ROOT, f), 'rb').read()).hexdigest(); seen.setdefault(h, []).append(f)
dups = [v for v in seen.values() if len(v) > 1]
if dups: W(f"{len(dups)} sets of identical files, e.g. {dups[0]}")
rm = open(os.path.join(ROOT, 'README.md'), errors='ignore').read() if os.path.exists(os.path.join(ROOT, 'README.md')) else ''
for sec, kw in (('overview', r'overview|introduction|what is'), ('quick start', r'quick ?start|getting started|usage|how to run'), ('verification', r'verification|testing|regression'),
                ('results', r'results|benchmarks|evidence|scorecard'), ('limitations', r'limitations|known issues'), ('repository layout', r'layout|structure|directory|repository')):
    if not re.search(r'^#{1,4} .*(' + kw + ')', rm, re.I | re.M): W(f"README has no heading for '{sec}'")
if os.path.exists(os.path.join(ROOT, 'docs/agent_log.md')) and sizes.get('docs/agent_log.md', 0) > 60 * 1024: W("docs/agent_log.md is over 60 KB; keep a short summary, not the full transcript")
zp = os.path.join(ROOT, '..', 'display-sink-rtl_release.zip')
if os.path.exists(zp):
    zs = os.path.getsize(zp)
    if zs > 5 * 1024 * 1024: E(f"release zip is {zs // 1024} KB (over 5 MB)")
    elif zs > 1024 * 1024: W(f"release zip is {zs // 1024} KB (target under 1 MB)")
    names = {n for n in zipfile.ZipFile(zp).namelist() if not n.endswith('/')}
    pre = {n.split('/', 1)[1] if '/' in n and n.split('/', 1)[0] not in ('rtl', 'tb', 'sim', 'scripts', 'docs', 'synth', 'models', 'media', '.github') else n for n in names}
    extra, missing = sorted(pre - set(F)), sorted(set(F) - pre)
    if extra or missing: E(f"release zip differs from the file list: extra {extra[:4]}, missing {missing[:4]}")
print("\n".join(f"ERROR: {e}" for e in errs)); print("\n".join(f"WARN:  {w}" for w in warns))
print(f"[REPO_HYGIENE] errors={len(errs)} warnings={len(warns)} files={len(F)} size={total} KB"); sys.exit(1 if errs else 0)
