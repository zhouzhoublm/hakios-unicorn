#!/bin/bash
# Make the kernel tree: Apple's xnu-12377.121.6 with xnu-12377.121.6-dada.patch applied.
#
#   kernel/apply.sh DIR              DIR is created; build it the way base/xnu-build.sh does
#   kernel/apply.sh --linux DIR      ... and make it buildable by upstream clang instead of
#                                       Apple's (see "The -mno-implicit-sme flag" below)
set -euo pipefail
K=$(cd "$(dirname "$0")" && pwd)

LINUX=
if [ "${1:-}" = "--linux" ]; then
	LINUX=1
	shift
fi
D=${1:?usage: apply.sh [--linux] DIR}

git clone --depth 1 --branch xnu-12377.121.6 https://github.com/apple-oss-distributions/xnu.git "$D"
git -C "$D" apply --whitespace=nowarn "$K/xnu-12377.121.6-dada.patch"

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
fi

echo "kernel tree in $D"
echo "redwood only: tools/mk-focaltech-fw.py <your focaltech_ts_fw_m20.bin> $D/bsd/dev/redwood_focaltech_fw.h"
