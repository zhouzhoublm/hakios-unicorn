#!/bin/bash
# Disassemble around an address in the kernel (a window either side of it).
#
#   disasm-at.sh 0xfffffff007b0c3e8 [instructions-before] [instructions-after]
#
# With BACKTRACE=1 the file is first searched for a list of addresses: the bring-up loop is "the
# panic printed 8 addresses, which function is each".
#
# cctools' otool prints an empty __text for an arm64e kernel (it does not know the PAC
# instructions), so llvm-objdump does the work when it is there.
set -u
K=${K:-${XNU_SRC:-$HOME/xnu12377}/BUILD/obj/mach.development.bcm2837}
K=$(readlink -f "$K")
ADDR=${1:?usage: disasm-at.sh 0xADDR [before] [after]}
BEFORE=${2:-20}
AFTER=${3:-6}

OD=$(command -v llvm-objdump-22 || command -v llvm-objdump || command -v objdump)
[ -n "$OD" ] || { echo "disasm-at.sh: no llvm-objdump/objdump" >&2; exit 1; }

# objdump prints "  0fffffff007b0c3e8:\t<instruction>"; compare on the hex only
TARGET=$(printf '%x' "0x${ADDR#0x}")
OUT=$(mktemp); trap 'rm -f "$OUT"' EXIT
"$OD" -d --no-show-raw-insn --arch=arm64e "$K" 2>/dev/null > "$OUT" || "$OD" -d --no-show-raw-insn "$K" > "$OUT" 2>/dev/null
[ -s "$OUT" ] || { echo "disasm-at.sh: $OD produced nothing" >&2; exit 1; }

LINE=$(grep -n -m1 -i "\b$TARGET:" "$OUT" | cut -d: -f1)
if [ -z "${LINE:-}" ]; then
	echo "disasm-at.sh: address $TARGET not found (executable section only)" >&2
	echo "  nearby symbol:" >&2
	"$(dirname "$0")/symbolize.sh" "0x$TARGET" >&2
	exit 1
fi
START=$(( LINE - BEFORE )); [ $START -lt 1 ] && START=1
sed -n "${START},$(( LINE + AFTER ))p" "$OUT"
