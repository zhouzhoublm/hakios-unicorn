#!/bin/bash
# Check that the kernel is the one this port needs, before anyone tries to boot it.
#
#   base/tools/verify-kernel.sh [kernel]
#
# What is checked, and why each one has caught something during this port:
#
#   arm64e, with PAC   -- the tree compiles as plain arm64 if __has_feature(ptrauth_calls) is off,
#                         which produces a kernel that cannot run the iOS 26 arm64e user space.
#                         That is the trap docs/KERNEL_BUILD.md is about.
#   __DATA,__pac_keys  -- the loader writes the five 128-bit keys it signs the kernel with into this
#                         section; without it, or with the wrong size, the loader and the kernel
#                         disagree about where the keys live and every signed pointer fails.
#   no undefined symbols -- the loader hands control to a kernel that must not need a symbol.
#   the boot-path symbols -- psci_smp_start_cpu (the other cores), gic_v3_irq_cpu_init (the
#                         interrupt controller), ml_parse_cpu_topology (the cores), loader_return
#                         (handing the log back), pac_std_keys.
#
# Exit status is 1 if anything is missing, so a build script can depend on it.
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
K=${1:-${XNU_SRC:-$HOME/xnu12377}/BUILD/obj/mach.development.bcm2837}
fail=0
bad() { echo "  MISSING: $*"; fail=1; }

[ -e "$K" ] || { echo "verify-kernel.sh: no kernel at $K" >&2; exit 1; }
K=$(readlink -f "$K")          # mach.development.bcm2837 is a symlink into its objdir

# The Mach-O tools: theos's cctools on Linux, the system's on macOS.
T=${CCTOOLS:-${THEOS:-$HOME/theos}/toolchain/linux/iphone/bin}
for t in otool nm; do
	[ -x "$T/$t" ] && continue
	if command -v "$t" >/dev/null 2>&1; then T=$(dirname "$(command -v "$t")"); break; fi
	echo "verify-kernel.sh: no $t (set CCTOOLS or THEOS)" >&2
	exit 1
done

echo "kernel: $K"
echo "  size: $(stat -c %s "$K" 2>/dev/null || stat -f %z "$K") bytes"

case "$(file -b "$K")" in
*arm64e*PAC*) echo "  arch: arm64e with PAC" ;;
*arm64e*)     echo "  arch: arm64e";;
*)            bad "not an arm64e Mach-O: $(file -b "$K")";;
esac

# __DATA,__pac_keys: 5 keys x 16 bytes
sect=$("$T/otool" -l "$K" 2>/dev/null | grep -A5 'sectname __pac_keys')
if [ -z "$sect" ]; then
	bad "__DATA,__pac_keys (the loader has nowhere to write its keys)"
else
	size=$(echo "$sect" | awk '/^ *size/ {print $2; exit}')
	if [ "${size:-0}" = "0x0000000000000050" ] || [ "${size:-0}" = "0x50" ]; then
		echo "  pac_keys: 0x50 (five 128-bit keys)"
	else
		bad "__pac_keys is $size bytes, expected 0x50"
	fi
fi

#
# One nm run, kept in a file: `nm ... | grep -q` under `set -o pipefail` fails even when grep
# matches, because grep -q exits early and nm then dies of SIGPIPE, which pipefail reports.
#
SYMS=$(mktemp)
trap 'rm -f "$SYMS"' EXIT
"$T/nm" "$K" > "$SYMS" 2>/dev/null

undef=$("$T/nm" -u "$K" 2>/dev/null | wc -l)
[ "$undef" -eq 0 ] || bad "$undef undefined symbols"

for s in pac_std_keys loader_return loader_log_line ml_parse_cpu_topology \
         gic_v3_irq_cpu_init psci_smp_start_cpu pe_init_fiq; do
	if grep -q " _*$s\$" "$SYMS"; then
		echo "  symbol: $s"
	else
		bad "$s"
	fi
done

n=$(grep -c ' _redwood_' "$SYMS")
echo "  redwood drivers: $n symbols"
[ "$n" -gt 50 ] || bad "only $n redwood_* symbols (the driver layer is not linked)"

if [ "$fail" -eq 0 ]; then
	echo "OK: this kernel is the one the port expects"
	exit 0
fi
echo "FAILED: see the lines above" >&2
exit 1
