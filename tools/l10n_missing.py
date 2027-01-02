# Extract zh literals passed to Text(...) / tr(...) in lib/ui (joining adjacent
# string literals, which Dart concatenates at compile time) that have no
# exact entry in custom_l10n.dart / official_l10n.g.dart and are not
# covered by _L10nPattern regexes.
#
# Usage:
#   python tools/l10n_missing.py           # full report (exact + interpolated)
#   python tools/l10n_missing.py --check   # CI guard: fail on missing exact keys or duplicate keys
import argparse
import collections
import glob
import io
import re
import sys

if hasattr(sys.stdout, 'reconfigure'):
    sys.stdout.reconfigure(encoding='utf-8')

ap = argparse.ArgumentParser()
ap.add_argument(
    '--check',
    action='store_true',
    help='Exit non-zero if any exact zh UI literal is missing or _customEn has duplicate keys.',
)
args = ap.parse_args()

cust = io.open('app/lib/core/custom_l10n.dart', encoding='utf-8').read()
off = io.open('app/lib/core/official_l10n.g.dart', encoding='utf-8').read()
patterns = re.findall(r"_L10nPattern\(RegExp\(\s*r'([^']*)'\)", cust)


def extract_custom_exact_keys(source):
    m = re.search(r'const\s+_customEn\s*=\s*<String,\s*String>\{([\s\S]*?)\n\};', source)
    if not m:
        return []
    body = m.group(1)
    keys = []
    for km in re.finditer(r"^\s*(['\"])((?:[^'\"\\\n]|\\.)*)\1\s*:", body, re.M):
        keys.append(km.group(2))
    return keys


def has_exact(key):
    escaped_double = key.replace('"', '\\"')
    single_needle = "'" + key + "':"
    double_needle = '"' + escaped_double + '":'
    return (
        single_needle in cust
        or double_needle in cust
        or single_needle in off
        or double_needle in off
    )


def covered_by_pattern(key):
    for p in patterns:
        try:
            if re.match(p, key):
                return True
        except re.error:
            continue
    return False


LIT = re.compile(r"'((?:[^'\\\n]|\\.)*)'")


def combined_literals(s, start):
    """Collect adjacent '...' literals from `start` (at first literal),
    stopping at the first non-literal/non-whitespace token."""
    out = []
    i = start
    while True:
        m = LIT.match(s, i)
        if not m:
            break
        out.append(m.group(1))
        i = m.end()
        j = i
        while j < len(s) and s[j] in ' \t\n':
            j += 1
        if j < len(s) and s[j] == "'":
            i = j
            continue
        i = j
        break
    return ''.join(out), i


custom_keys = extract_custom_exact_keys(cust)
dup_keys = sorted(
    (k, c) for k, c in collections.Counter(custom_keys).items() if c > 1
)

missing_exact = {}
missing_interp = {}
files = glob.glob('app/lib/ui/**/*.dart', recursive=True)
for f in files:
    s = io.open(f, encoding='utf-8').read()
    for mm in re.finditer(r"(?:Text\(\s*|tr\(\s*)'", s):
        start = mm.end() - 1
        key, _end = combined_literals(s, start)
        if not re.search(r'[\u4e00-\u9fff]', key):
            continue
        rel = f.replace('app' + '/', '').replace('\\', '/')
        line = s[: mm.start()].count('\n') + 1
        loc = f'{rel}:{line}'
        if '$' in key:
            if not covered_by_pattern(key):
                missing_interp.setdefault(key, []).append(loc)
            continue
        if has_exact(key):
            continue
        missing_exact.setdefault(key, []).append(loc)

print('== duplicate exact keys in _customEn:', len(dup_keys), '==')
for k, c in dup_keys:
    print(f'{k!r} x{c}')
print()
print('== missing exact entries:', len(missing_exact), '==')
for k in sorted(missing_exact):
    print(repr(k), '@', ','.join(missing_exact[k][:1]))

if not args.check:
    print()
    print('== interpolated without pattern:', len(missing_interp), '==')
    for k in sorted(missing_interp):
        print(repr(k), '@', ','.join(missing_interp[k][:1]))

if args.check and (missing_exact or dup_keys):
    sys.exit(1)
