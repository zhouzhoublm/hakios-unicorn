#!/bin/bash
# Derive unicornPkg from mayflyPkg and build this port's UEFI.
#
#   base/tools/port-mayfly-pkg.sh [--build]
#
# mayfly is the Xiaomi 12S: same SM8475/waipio SoC, same firmware generation, and its iOS 16.5
# build reaches the home screen. Its UEFI is what this phone's is derived from, and it is
# **blob-free** -- no Qualcomm DXE binaries out of a `Binaries/<device>` tree -- so nothing here
# has to be extracted from this phone's own `uefi` partition.
#
# Three changes come with it, and all three matter (docs/IOS16_LINE.md):
#
#   * Mu-Silicium's BootShim gets the watchdog-off SMC and the payload copy  (base/bootshim/ is
#     this port's own, and is what should be built -- this patch is what the *package* expects)
#   * BootManagerLib gets XnuLoader wired into PlatformBootManagerUnableToBoot()
#   * the package becomes blob-free with the DXE heap moved and the payload base at 0xb0000000
#
# Set MAYFLY to a checkout of cotunjr/hakios-mayfly; it is not vendored here.
set -euo pipefail

BASE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
REPO=$(cd "$BASE/.." && pwd)
MU=${MU_SILICIUM:-$BASE/Mu-Silicium}
MAY=${MAYFLY:-/root/work/hakios-mayfly}
LOG=${LOG:-$HOME/port-mayfly.log}
BUILD=${1:-}

[ -d "$MAY" ] || { echo "port-mayfly-pkg.sh: no mayfly checkout at $MAY (set MAYFLY)" >&2; exit 1; }
[ -d "$MU" ]  || { echo "port-mayfly-pkg.sh: no Mu-Silicium at $MU (set MU_SILICIUM)" >&2; exit 1; }

say() { echo "== $*"; }

say "mayfly's boot-path patch onto Mu-Silicium"
cd "$MU"
patch -p1 --dry-run --silent < "$MAY/uefi/patches/mu-silicium-worktree.diff" 2>/dev/null \
    && patch -p1 --silent < "$MAY/uefi/patches/mu-silicium-worktree.diff" \
    || { echo "  the patch does not apply cleanly; the tree has moved" >&2; exit 1; }

# The exception handler that makes SPMI external aborts survivable is debug scaffolding: the
# blob-free boot does not need it (mayfly's own README says so), so a failure here is not fatal.
cd "$MU/Mu_Basecore"
patch -p1 --dry-run --silent < "$MAY/uefi/patches/mu-basecore-worktree.diff" 2>/dev/null \
    && patch -p1 --silent < "$MAY/uefi/patches/mu-basecore-worktree.diff" \
    && echo "  mu_basecore: SPMI aborts survivable" \
    || echo "  mu_basecore: skipped (not needed for the blob-free boot)"

say "unicornPkg from mayflyPkg (same SoC)"
rm -rf "$MU/Platforms/Xiaomi/unicornPkg"
cp -a "$MAY/uefi/files/Platforms/Xiaomi/mayflyPkg" "$MU/Platforms/Xiaomi/unicornPkg"
cd "$MU/Platforms/Xiaomi/unicornPkg"
for f in mayfly.dec mayfly.dsc mayfly.fdf; do
    mv "$f" "unicorn${f#mayfly}"
done
grep -rl mayfly . | while read -r f; do
    sed -i -e 's/mayfly/unicorn/g' -e 's/MAYFLY/UNICORN/g' "$f"
done
# a fresh platform GUID, this phone's panel, and the payload base the shim and loader use
python3 - <<'PY'
import re
import uuid

s = open('unicorn.dsc').read()
s = re.sub(r'PLATFORM_GUID\s*=\s*[0-9A-Fa-f-]+',
           'PLATFORM_GUID = ' + str(uuid.uuid4()).upper(), s, count=1)
s = s.replace('PcdFrameBufferWidth|1080', 'PcdFrameBufferWidth|1440')
s = s.replace('PcdFrameBufferHeight|2400', 'PcdFrameBufferHeight|3200')
if 'XNU_PAYLOAD_BASE' not in s:
    raise SystemExit('unicorn.dsc has no XNU_PAYLOAD_BASE BuildOption: see docs/IOS16_LINE.md')
open('unicorn.dsc', 'w').write(s)
print('  dsc: new PLATFORM_GUID, panel 1440x3200, payload base kept')
PY

say "XnuLoader (the wiring mayfly published; this port's implementation)"
BM=$MU/Silicon/Silicium/SiliciumPkg/Library/BootManagerLib
cp "$MAY/uefi/patches/XnuLoader.h.mayfly" "$BM/XnuLoader.h"
cp "$BASE/uefi/XnuLoader.c" "$BM/XnuLoader.c"
grep -q 'XnuLoader.c' "$BM/BootManagerLib.inf" \
    || { echo "  BootManagerLib.inf does not list XnuLoader.c" >&2; exit 1; }

say "configuration and device tree"
mkdir -p "$MU/Resources/Configs" "$MU/Resources/DTBs"
cat > "$MU/Resources/Configs/unicorn.toml" <<'TOML'
[boot_shim]
requires_kernel_header = true

[uefi_fd]
base = 0xA7100000
size = 0x300000

[boot_image_kernel]
kernel_compression = "gzip"
append_dtb = true

[boot_image]
header_version = 4
TOML
if [ -f "${DTB:-}" ]; then
    cp "$DTB" "$MU/Resources/DTBs/unicorn.dtb"
    echo "  device tree: $DTB"
else
    echo "  device tree: none given (set DTB to this phone's live tree)"
fi

if [ "$BUILD" = --build ]; then
    say "build"
    cd "$MU"
    rm -rf Build/unicornPkg
    timeout 2400 python3 build_uefi.py -d unicorn -r RELEASE > "$LOG" 2>&1 \
        || { grep -E 'ERROR|error ' "$LOG" | tail -8; exit 1; }
    ls -la Build/unicornPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd
else
    say "derived; add --build to compile it"
fi
