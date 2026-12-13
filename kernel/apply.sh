#!/bin/bash
# Make the kernel tree: Apple's xnu-12377.121.6, the dada port's patch, and this board's changes.
#
#   kernel/apply.sh DIR          DIR is created; build it the way base/xnu-build.sh does
#   kernel/apply.sh --linux DIR  ... and adjust the four places that only Apple's toolchain and
#                                    Apple's packaging accept, so upstream clang can build it:
#                                      -mno-implicit-sme (no LLVM knows it)
#                                      makesyscalls.sh's printf escapes (bash keeps them)
#                                      the DriverKit files the iig stand-in cannot generate
#                                      kextsymboltool writing to /dev/null (not mappable on Linux)
#
# Also applied, either way: kernel/board-unicorn.sh, which is what of the dada port belongs to this
# phone (the stub translation units, and the touch firmware header).
set -euo pipefail
K=$(cd "$(dirname "$0")" && pwd)

LINUX=
if [ "${1:-}" = "--linux" ]; then
	LINUX=1
	shift
fi
D=${1:?usage: apply.sh [--linux] DIR}
[ -e "$D" ] && { echo "apply.sh: $D already exists; not touching it" >&2; exit 1; }

git clone --depth 1 --branch xnu-12377.121.6 https://github.com/apple-oss-distributions/xnu.git "$D"
git -C "$D" apply --whitespace=nowarn "$K/xnu-12377.121.6-dada.patch"

# The board's own changes (what of the dada port is not this phone's hardware).
"$K/board-unicorn.sh" "$D"

if [ -n "$LINUX" ]; then
	#
	# The -mno-implicit-sme flag.
	#
	# xnu-12377 compiles every arm64 file with -mno-implicit-sme, which is Apple clang's switch for
	# "do not turn loops into SME vector code". Upstream LLVM does not know it -- 20, 21 and 22 all
	# answer "unknown argument" -- so the build stops on its first file. Dropping it is safe where
	# the compiler cannot emit SME anyway, which is the case here: the target is a Qualcomm core
	# with no SME, and no Apple clang is involved.
	#
	# Done with sed rather than a patch file because the line is long and full of make syntax
	# ("$(ARM64_EXTRA_BUILD_FLAGS)"); anchoring on the one flag is more robust against rebases.
	#
	f=makedefs/MakeInc.def
	grep -q -- '-mno-implicit-sme' "$D/$f" || {
		echo "apply.sh: $f no longer carries -mno-implicit-sme; check whether this step is still needed" >&2
		exit 1
	}
	sed -i 's/ -mno-implicit-sme / /' "$D/$f"
	echo "apply.sh: dropped -mno-implicit-sme for an upstream-clang (Linux) build"

	#
	# bsd/kern/makesyscalls.sh writes "\(sy_call_t *\)" into the generated bsd/init_sysent.c.
	# Apple's printf drops the backslashes and bash's keeps them, so the generated C does not
	# parse and every syscall entry is an error.
	#
	f=bsd/kern/makesyscalls.sh
	if grep -q -- '\\(sy_call_t \*\\)' "$D/$f"; then
		sed -i 's/\\(sy_call_t \*\\)/(sy_call_t *)/g' "$D/$f"
		echo "apply.sh: fixed the syscall-table printf escapes for bash's printf"
	fi

	#
	# DriverKit's C++ interfaces need the iig method tables Apple generates from the .iig
	# headers. xnu-deps/host/bin/iig is a stand-in that carries the tables xnu-8796 needed
	# (xnu-deps/iig-impl/), and it has no tables for the interfaces xnu-12377 added, so those
	# translation units fail on *_Impl definitions that no class declares. Drop the ones a
	# bring-up kernel does not need: the DriverKit panic-log driver, IOUserServer, and the
	# DriverKit test service. IOService, IORegistryEntry and the C++ IOKit the drivers use stay.
	#
	f=iokit/conf/files
	if [ -f "$D/$f" ]; then
		sed -i -E \
			-e 's|^(\./DriverKit/IOExtensiblePaniclog\.iig\.cpp)|# \1|' \
			-e 's|^(iokit/Kernel/IOExtensiblePaniclog\.cpp)|# \1|' \
			-e 's|^(\./DriverKit/IOUserServer\.iig\.cpp)|# \1|' \
			-e 's|^(iokit/Kernel/IOUserServer\.cpp)|# \1|' \
			-e 's|^(\./Tests/TestServices/TestDextRematch\.iig\.cpp)|# \1|' \
			-e 's|^(iokit/Tests/TestServices/TestDextRematchKernel\.cpp)|# \1|' \
			"$D/$f"
		echo "apply.sh: left out the DriverKit files the iig stand-in cannot generate"
	fi

	#
	# config/Makefile checks the export lists with kextsymboltool, writing to /dev/null. On Linux
	# that fails: the tool maps its output file and /dev/null cannot be mapped, so the check exits
	# with "couldn't write output" and the build stops after the kernel has already been linked.
	# Point it at a real file in the object directory instead.
	#
	f=config/Makefile
	if grep -q -- '-output /dev/null' "$D/$f"; then
		sed -i 's|-output /dev/null|-output $(OBJPATH)/check_all_exports.out|g' "$D/$f"
		echo "apply.sh: kextsymboltool writes to a real file instead of /dev/null"
	fi
fi

echo "kernel tree in $D"
echo "redwood only: tools/mk-focaltech-fw.py <your focaltech_ts_fw_m20.bin> $D/bsd/dev/redwood_focaltech_fw.h"
