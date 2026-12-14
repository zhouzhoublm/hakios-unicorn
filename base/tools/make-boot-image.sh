#!/bin/bash
# Rebuild the whole unicorn boot image: loader -> payload -> (with the UEFI FD) the Android boot image.
#
#   base/tools/make-boot-image.sh
#
# Everything the image contains is a product of this repository or of the UEFI build; the addresses
# all come from base/common/devices/unicorn.conf, which is why they are read here rather than typed.
set -euo pipefail

BASE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
REPO=$(cd "$BASE/.." && pwd)
MU=${MU_SILICIUM:-$BASE/Mu-Silicium}
THEOS=${THEOS:-$HOME/theos}
DTB=${DTB:-$HOME/unicorn-fdt-live.dtb}

# shellcheck disable=SC1091
. "$BASE/common/devices/unicorn.conf"

echo "== profile: FD $FD_BASE+$FD_SIZE, payload $PAYLOAD_BASE, header v$HEADER_VERSION"

echo "== loader (EFI application, plain C for aarch64-unknown-windows)"
cd "$BASE/xnuloader"
clang --target=aarch64-unknown-windows -ffreestanding -fno-builtin -fno-stack-protector -fshort-wchar \
    -mgeneral-regs-only -O1 -Wall -Wextra -Wno-unused-parameter \
    -DPAYLOAD_BASE=${PAYLOAD_BASE}ULL -DPAYLOAD_MAX_SIZE=0x10000000ULL \
    -c loader.c -o loader-unicorn.obj
lld-link /subsystem:efi_application /entry:efi_main /nodefaultlib /base:0xA1000000 \
    /out:loader-unicorn.efi loader-unicorn.obj
cp loader-unicorn.efi loader.efi
ls -la loader-unicorn.efi

echo "== payload (loader, resident, for the USB protocol)"
cd "$BASE"
python3 xnuloader/mkpayload.py -o out/unicorn-usb-payload.bin loader.efi=xnuloader/loader-unicorn.efi --usb
ls -la out/unicorn-usb-payload.bin

echo "== boot image (BootShim + UEFI FD + payload, with the device tree)"
FD=${UEFI_FD:-$MU/Build/unicornPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd}
[ -f "$FD" ] || { echo "make-boot-image.sh: no UEFI FD at $FD (build uefi-unicorn first)" >&2; exit 1; }
#
# mkxnuimg.py rebuilds BootShim.bin from BootShim.S, but make's own stamps outlive a changed FD_BASE:
# a shim built with the previous address is what made the second phone attempt pointless (the UEFI
# was copied to where the platform's memory map does not put it). Clear the tree, then check the
# bytes that come out.
#
rm -f "$MU/BootShim/BootShim.elf" "$MU/BootShim/BootShim.bin" "$MU/BootShim"/*.o
UEFI_TARGET=unicorn UEFI_FD="$FD" DTB="${DTB:-}" \
    FD_BASE=$FD_BASE FD_SIZE=$FD_SIZE PAYLOAD_BASE=$PAYLOAD_BASE HEADER_VERSION=$HEADER_VERSION \
    python3 mkxnuimg.py -p out/unicorn-usb-payload.bin -o out/unicorn-usb.img

#
# Two constants, in two places: the shim copies the FD to FD_BASE (BootShim.S has an .quad for it),
# and the loader finds the XNUP payload at PAYLOAD_BASE (compiled into loader.efi). Checking the
# right file for each is the point -- a shim left over from a previous FD_BASE was a wasted phone
# reboot, and looking for the payload address in the shim says nothing.
#
echo "== the shim carries the profile's FD_BASE"
python3 - "$MU/BootShim/BootShim.bin" "$FD_BASE" <<'PY'
import struct, sys
path, fd_base = sys.argv[1], int(sys.argv[2], 0)
d = open(path, 'rb').read()
words = struct.unpack(f'<{len(d)//4}I', d[:len(d)//4*4])
def present(value):
    halves = (value & 0xFFFF, (value >> 16) & 0xFFFF)
    return all(any(((w >> 5) & 0xFFFF) == h for w in words) for h in halves)
print(f'  FD_BASE {fd_base:#x}: {"present" if present(fd_base) else "MISSING"}')
sys.exit(0 if present(fd_base) else 1)
PY

echo "== the loader carries the profile's PAYLOAD_BASE"
if python3 - "$BASE/out/unicorn-usb-payload.bin" "$PAYLOAD_BASE" <<'PY'
import struct, sys
path, payload = sys.argv[1], int(sys.argv[2], 0)
d = open(path, 'rb').read()
words = struct.unpack(f'<{len(d)//4}I', d[:len(d)//4*4])
halves = (payload & 0xFFFF, (payload >> 16) & 0xFFFF)
ok = all(any(((w >> 5) & 0xFFFF) == h for w in words) for h in halves)
print(f'  PAYLOAD_BASE {payload:#x}: {"present" if ok else "MISSING"}')
sys.exit(0 if ok else 1)
PY
then :; else echo "make-boot-image.sh: the payload's base is not in the loader (stale loader.efi?)" >&2; fi

echo "== what came out"
python3 tools/check-boot-img.py out/unicorn-usb.img || true
