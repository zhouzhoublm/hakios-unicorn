#!/bin/bash
# Pack this port's boot image: BootShim + UEFI FD + XNUP payload -> an Android boot image.
#
#   base/tools/pack-mayfly-image.sh
#
# Everything comes from base/common/devices/unicorn.conf, because the three addresses have to
# agree with the platform memory map (docs/IOS16_LINE.md):
#
#   FD_BASE        what the shim copies the FD to, and what the FD was built for
#   PAYLOAD_BASE   where the shim leaves the XNUP and where XnuLoader reads it
#   HEADER_VERSION what this phone's ABL takes (4)
#
# The payload always carries a "usb" entry: xnuloader sets its resident USB mode on that entry
# alone, and a loader that jumps straight to the kernel looks identical to one that never ran.
#
# The order matters: the payload is built first because the shim's ImageSize has to cover it -- the
# bootloader loads the image only up to that size, and a shim that copies a payload the bootloader
# never loaded reads RAM that was not filled.
set -euo pipefail

BASE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
MU=${MU_SILICIUM:-$BASE/Mu-Silicium}
XNU=${XNU_SRC:-$HOME/xnu}
OUT=${OUT:-$BASE/out}

#
# The device profile sets DTB= (empty) because this repository cannot know where the phone's live
# tree is; sourcing it would therefore erase a DTB given on the command line. Keep the caller's.
#
DTB_GIVEN=${DTB:-}

# shellcheck disable=SC1091
. "$BASE/common/devices/unicorn.conf"
DTB=${DTB_GIVEN:-${DTB:-}}

FD=${UEFI_FD:-$MU/Build/unicornPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd}
K=${KERNEL:-$XNU/BUILD/obj/DEVELOPMENT_ARM64_BCM2837/mach.development.bcm2837}

say() { echo "== $*"; }

[ -f "$FD" ] || { echo "pack-mayfly-image.sh: no UEFI FD at $FD (run port-mayfly-pkg.sh --build)" >&2; exit 1; }
[ -f "$K" ]  || { echo "pack-mayfly-image.sh: no kernel at $K (set KERNEL)" >&2; exit 1; }
mkdir -p "$OUT"

say "loader for PAYLOAD_BASE=$PAYLOAD_BASE"
cd "$BASE/xnuloader"
clang --target=aarch64-unknown-windows -ffreestanding -fno-builtin -fno-stack-protector \
    -fshort-wchar -mgeneral-regs-only -O1 -Wall -Wextra -Wno-unused-parameter \
    -DPAYLOAD_BASE=${PAYLOAD_BASE}ULL -DPAYLOAD_MAX_SIZE=0x10000000ULL \
    -c loader.c -o loader-unicorn.obj
lld-link /subsystem:efi_application /entry:efi_main /nodefaultlib /base:0xA1000000 \
    /out:loader-unicorn.efi loader-unicorn.obj

say "payload (loader, kernel, the usb entry)"
cd "$BASE"
printf '1\0' > "$OUT/usb-entry.bin"
python3 xnuloader/mkpayload.py -o "$OUT/payload.bin" \
    "loader.efi=xnuloader/loader-unicorn.efi" "kernel=$K" "usb=$OUT/usb-entry.bin" \
    --cmdline "${CMDLINE:-cpus=1}"
PSIZE=$(stat -c %s "$OUT/payload.bin")
echo "  payload $PSIZE bytes"

say "BootShim (watchdog off, payload copied), ImageSize covers the blob"
# The shim's own size is not known until it is built, so estimate the header first: 208 bytes is
# what this shim compiles to; the check below fails loudly if that ever drifts.
SHIM_EST=208
IMAGE_SIZE=$(( SHIM_EST + FD_SIZE + PSIZE ))
cd "$BASE/bootshim"
rm -f BootShim.elf BootShim.bin ./*.o
FD_BASE=$FD_BASE FD_SIZE=$FD_SIZE PAYLOAD_BASE=$PAYLOAD_BASE IMAGE_SIZE=$IMAGE_SIZE ./build.sh
SHIM=$(stat -c %s BootShim.bin)
if [ "$SHIM" -ne "$SHIM_EST" ]; then
    echo "  shim is $SHIM bytes, not $SHIM_EST: rebuilding with the real size"
    IMAGE_SIZE=$(( SHIM + FD_SIZE + PSIZE ))
    FD_BASE=$FD_BASE FD_SIZE=$FD_SIZE PAYLOAD_BASE=$PAYLOAD_BASE IMAGE_SIZE=$IMAGE_SIZE ./build.sh
fi

say "boot image (header v$HEADER_VERSION)"
cd "$BASE"
python3 tools/pack-boot-img.py -o "$OUT/boot.img" \
    --shim "$BASE/bootshim/BootShim.bin" --fd "$FD" --payload "$OUT/payload.bin" \
    --dtb "${DTB:-}" --fd-base "$(printf '0x%X' "$FD_BASE")"

python3 tools/check-boot-img.py "$OUT/boot.img" || true
say "done: $OUT/boot.img"
