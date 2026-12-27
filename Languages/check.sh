#!/bin/zsh
# Compares the texts in the code, as the compiler sees them, with en.lproj.
set -e
cd "$(dirname "$0")/.."
T=.build-texts; rm -rf $T/texts; mkdir -p $T/texts
touch Sources/SayPillKit/*.swift  # the compiler writes the list only for files it compiles
swift build --product SayPill --scratch-path $T -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$PWD/$T/texts" | tail -1
plutil -convert json -o $T/en.json Languages/en.lproj/Localizable.strings
python3 - $T <<'P'
import json,glob,sys
T=sys.argv[1]; have=set(json.load(open(T+'/en.json'))); code=set()
for f in glob.glob(T+'/texts/*.stringsdata'):
    d=json.load(open(f))
    if '/SayPillKit/' in d['source']: code|={e['key'] for t in d['tables'].values() for e in t}
code-={'','%@'}; new,old=code-have,have-code
for k in sorted(new): print('missing: ',k)
for k in sorted(old): print('not used:',k)
print('All texts are listed.' if not new|old else 'Change every language in the same way.'); sys.exit(bool(new|old))
P
