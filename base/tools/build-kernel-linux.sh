#!/bin/bash
# Build the iOS 26 kernel on Linux (WSL2 is fine) with upstream clang.
#
#   base/tools/build-kernel-linux.sh [--rebuild-deps] [--jobs N]
#
# What it does, in order. Each step is idempotent, so running it again after a change resumes
# instead of starting over:
#
#   1. kernel/apply.sh --linux <dir>   Apple's xnu-12377.121.6 + the dada patch, minus what only
#                                      Apple's compiler or its macOS-only packaging accepts
#   2. xnu-deps/setup.sh --stage1      mig, unifdef, tcsh, the SDK overlay (theos's cctools and
#                                      the iPhoneOS 16.5 SDK are found through $THEOS)
#   3. xnu-deps/setup.sh --stage2      libfirehose_kernel.a and libpthread_kext.a, for arm64e
#   4. xnu-build.sh                    the kernel
#
# Requirements, once: clang 22 and lld 22 (clang 20 cannot parse the __ptrauth qualifier the arm64e
# headers are written with -- docs/KERNEL_BUILD.md has the measurement), uuid-dev, libelf-dev,
# autoconf, automake, and theos with its Linux toolchain in $THEOS or ~/theos.
#
# Environment: XNU_SRC (where the kernel tree goes; default ~/xnu12377), THEOS, JOBS.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)      # base/
ROOT=$(cd "$HERE/.." && pwd)                              # the repository
SRC=${XNU_SRC:-$HOME/xnu12377}
JOBS=$(nproc 2>/dev/null || echo 4)
REBUILD_DEPS=
KERNEL_TARBALL=${KERNEL_TARBALL:-}

while [ $# -gt 0 ]; do
	case "$1" in
	--rebuild-deps) REBUILD_DEPS=1; shift;;
	--jobs) JOBS=$2; shift 2;;
	-h|--help) sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0;;
	*) echo "build-kernel-linux.sh: unknown argument $1" >&2; exit 2;;
	esac
done

say() { echo "== $*"; }
die() { echo "build-kernel-linux.sh: $*" >&2; exit 1; }

#
# Build from a Linux filesystem, not from the Windows copy of the repository.
#
# xnu-deps/ holds cloned and compiled third-party trees that live only in the machine doing the
# build; on /mnt/c or /mnt/d those are absent (and the 9p filesystem makes the build several times
# slower), so setup.sh would try to fetch everything again. The repository is the source; working
# copies belong in the Linux side.
#
case "$HERE" in
/mnt/*)
	die "this is the Windows copy ($HERE); build from a clone in the Linux filesystem instead,
  e.g.:  cp -a $ROOT ~/hakios-arm64e-unicorn && cd ~/hakios-arm64e-unicorn && base/tools/build-kernel-linux.sh" ;;
esac

# --- the compiler -------------------------------------------------------------------------------
CLANG=${CLANG:-clang}
cv=$($CLANG -dumpversion 2>/dev/null | cut -d. -f1 || echo 0)
[ "${cv:-0}" -ge 22 ] 2>/dev/null || die "clang 22 or newer is needed (this is $cv); see docs/KERNEL_BUILD.md"
say "clang $cv"
if ! printf 'int *__ptrauth(2, 1, 0x9a01) p;\n' > /tmp/ptrauth-probe.c 2>/dev/null ||
     ! $CLANG -target arm64e-apple-ios16.5 -fptrauth-calls -fsyntax-only /tmp/ptrauth-probe.c 2>/dev/null; then
	die "this clang cannot parse the __ptrauth type qualifier; the arm64e tree needs 22+"
fi

[ -x "${THEOS:-$HOME/theos}/toolchain/linux/iphone/bin/ld" ] ||
	die "no cctools in ${THEOS:-$HOME/theos}/toolchain/linux/iphone/bin (install theos with its Linux toolchain)"
[ -d "${THEOS:-$HOME/theos}/sdks/iPhoneOS16.5.sdk/usr/include" ] ||
	die "no iPhoneOS16.5.sdk in ${THEOS:-$HOME/theos}/sdks (github.com/theos/sdks)"

# --- 1. the kernel tree -------------------------------------------------------------------------
if [ ! -d "$SRC/.git" ]; then
	say "making the kernel tree in $SRC"
	"$ROOT/kernel/apply.sh" --linux "$SRC"
else
	say "kernel tree already at $SRC"
	# the board's changes are cheap and idempotent; reapply so a fresh clone of the repository
	# cannot leave an older tree without them
	"$ROOT/kernel/board-unicorn.sh" "$SRC" >/dev/null
fi

# --- 2 and 3. the dependencies ------------------------------------------------------------------
cd "$HERE"
export XNU_SRC=$SRC
export RC_DARWIN_KERNEL_VERSION=${RC_DARWIN_KERNEL_VERSION:-12377.121.6}
export XNU_ARCH=${XNU_ARCH:-arm64e}
say "stage 1 (host tools, SDK overlay)"
./xnu-deps/setup.sh --stage1
say "stage 2 (the two static libraries, for $XNU_ARCH)"
if [ -n "$REBUILD_DEPS" ]; then
	./xnu-deps/setup.sh --rebuild-libs
else
	./xnu-deps/setup.sh --stage2
fi

# --- 4. the kernel ------------------------------------------------------------------------------
say "the kernel (jobs=$JOBS)"
if ! ./xnu-build.sh -j"$JOBS" -k > "$SRC.build.log" 2>&1; then
	grep -m 20 'error:' "$SRC.build.log" || tail -30 "$SRC.build.log"
	die "the build failed; the whole log is $SRC.build.log"
fi
K=$SRC/BUILD/obj/mach.development.bcm2837
[ -f "$K" ] || die "no kernel at $K (log: $SRC.build.log)"
# mach.development.bcm2837 is a symlink into the per-configuration directory
KREAL=$(readlink -f "$K")

say "built $KREAL"
ls -la "$K"
# One definition of "the kernel this port expects", shared with CI and with anyone checking a
# kernel someone else built: arm64e with PAC, the __pac_keys section, no undefined symbols, the
# boot-path symbols, the redwood drivers.
"$HERE/tools/verify-kernel.sh" "$K" || die "the kernel is not the one this port expects (see above)"

if [ -n "$KERNEL_TARBALL" ]; then
	tar -czf "$KERNEL_TARBALL" -C "$(dirname "$KREAL")" "$(basename "$KREAL")"
	say "saved $KERNEL_TARBALL"
fi
say "next: base/tools/unicorn-build.sh loader, or qemu/run-unicorn.sh to boot it without the phone"
