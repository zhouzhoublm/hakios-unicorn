#!/bin/bash
# Name a kernel address (or a list of them) from the kernel's own symbol table.
#
#   symbolize.sh 0xfffffff007b0c3e8 [more addresses...]
#   symbolize.sh --backtrace <panic log>     # every pc/lr/caller it can find in the log
#
# The panic prints raw addresses; the whole bring-up loop is "read the address, find the function,
# look at the source". The lookup is done in python because the awk on a minimal Linux (mawk) has no
# strtonum, which the obvious one-liner needs.
set -u
T=${CCTOOLS:-${THEOS:-$HOME/theos}/toolchain/linux/iphone/bin}
K=${K:-${XNU_SRC:-$HOME/xnu12377}/BUILD/obj/mach.development.bcm2837}

command -v "$T/nm" >/dev/null 2>&1 || { echo "symbolize.sh: no nm in $T" >&2; exit 1; }
K=$(readlink -f "$K")
[ -f "$K" ] || { echo "symbolize.sh: no kernel at $K" >&2; exit 1; }

SYMS=$(mktemp)
trap 'rm -f "$SYMS"' EXIT
"$T/nm" -n "$K" 2>/dev/null | awk 'NF==3 && $2 ~ /[tTsS]/ {print $1, $3}' > "$SYMS"

python3 - "$SYMS" "$@" <<'PY'
import re
import sys

syms = []
with open(sys.argv[1]) as f:
    for line in f:
        parts = line.split()
        if len(parts) == 2:
            syms.append((int(parts[0], 16), parts[1]))
syms.sort()

args = sys.argv[2:]
if args and args[0] == '--backtrace':
    text = open(args[1], encoding='utf-8', errors='replace').read()
    args = sorted(set(re.findall(r'0x[0-9a-f]{16}', text)))

def name(addr):
    lo, hi = 0, len(syms)
    while lo < hi:                       # last symbol at or below addr
        mid = (lo + hi) // 2
        if syms[mid][0] <= addr:
            lo = mid + 1
        else:
            hi = mid
    if lo == 0:
        return None
    base, sym = syms[lo - 1]
    return f'{sym} + 0x{addr - base:x}'

if not syms:
    sys.exit('symbolize.sh: no symbols in the kernel (is it stripped?)')

for a in args:
    addr = int(a, 16) if a.startswith(('0x', '0X')) else int(a, 16)
    n = name(addr)
    print(f'{a}  ->  {n}' if n else f'{a}  ->  (below the first symbol)')
PY
