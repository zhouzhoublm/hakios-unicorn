#!/bin/bash
# Build this port's own UEFI FD from this phone's drivers, then the whole boot image around it.
#
#   base/tools/build-own-uefi.sh [what]      what: fd | image | both (default both)
#
# The package definition is the device's own (unicorn.fdf plus its APRIORI/DXE/RAW lists, from the
# 12spro-ios archive) and the drivers are this phone's (from its uefi partition, extracted by
# UEFIReader into Binaries/unicorn). One component it names is not available -- a local
# UnicornUsbPowerDxe the earlier work wrote -- so it is left out with USB_POWER=0, which is the
# control experiment: does the UEFI itself come up?
#
# All addresses come from base/common/devices/unicorn.conf; the shim, the FD and the loader all have
# to agree or the image puts the FD where the platform's memory map does not expect it.
set -euo pipefail

BASE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
REPO=$(cd "$BASE/.." && pwd)
MU=${MU_SILICIUM:-$BASE/Mu-Silicium}
PKG=$MU/Platforms/Xiaomi/unicornPkg
LOG=$HOME/own-uefi-build.log
WHAT=${1:-both}
USB_POWER=${USB_POWER:-0}

# shellcheck disable=SC1091
. "$BASE/common/devices/unicorn.conf"

say() { echo "== $*"; }

if [ "$WHAT" = fd ] || [ "$WHAT" = both ]; then
    say "package definition: the device's own"
    [ -f "$PKG/unicorn.fdf" ] || { echo "build-own-uefi.sh: no $PKG/unicorn.fdf" >&2; exit 1; }

    if [ "$USB_POWER" = 0 ]; then
        # leave the missing local driver out, but say so where the next reader looks
        python3 - "$PKG/unicorn.fdf" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
line = '  INF unicornPkg/Drivers/UnicornUsbPowerDxe/UnicornUsbPowerDxe.inf'
if line in s and ('# ' + line) not in s:
    open(p, 'w').write(s.replace(line, '# ' + line + '   # not in the archive: see base/tools/build-own-uefi.sh'))
    print('left out UnicornUsbPowerDxe (source not available)')
elif ('# ' + line) in s:
    print('UnicornUsbPowerDxe already left out')
PY
    fi

    say "FD $FD_BASE + $FD_SIZE from $UEFI_TARGET drivers"
    cd "$MU"
    rm -rf Build/unicornPkg
    set +e
    UEFI_TARGET=$UEFI_TARGET FD_BASE=$FD_BASE FD_SIZE=$FD_SIZE HEADER_VERSION=$HEADER_VERSION \
        timeout 2400 python3 build_uefi.py -d unicorn -r RELEASE > "$LOG" 2>&1
    rc=$?
    set -e
    echo "  build exit=$rc (log: $LOG)"
    if [ "$rc" -ne 0 ]; then
        grep -E 'ERROR|error |not found' "$LOG" | tail -8
        exit 1
    fi
    FD=$MU/Build/unicornPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd
    ls -la "$FD"
fi

if [ "$WHAT" = image ] || [ "$WHAT" = both ]; then
    FD=${FD:-$MU/Build/unicornPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd}
    [ -f "$FD" ] || { echo "build-own-uefi.sh: no FD at $FD" >&2; exit 1; }

    say "shim for FD base $FD_BASE"
    cd "$MU/BootShim"
    rm -f BootShim.elf BootShim.bin ./*.o
    make REQUIRES_KERNEL_HEADER=1 FD_BASE=$FD_BASE FD_SIZE=$FD_SIZE \
        CFLAGS="--target=aarch64-linux-gnu -DPAYLOAD_BASE=$PAYLOAD_BASE -DHAKIOS_GH_WDT_OFF" \
        > "$HOME/shim-build.log" 2>&1 || { tail -5 "$HOME/shim-build.log"; exit 1; }
    ls -la BootShim.bin

    say "loader (PAYLOAD_BASE=$PAYLOAD_BASE) and payload"
    cd "$BASE/xnuloader"
    clang --target=aarch64-unknown-windows -ffreestanding -fno-builtin -fno-stack-protector -fshort-wchar \
        -mgeneral-regs-only -O1 -Wall -Wextra -Wno-unused-parameter \
        -DPAYLOAD_BASE=${PAYLOAD_BASE}ULL -DPAYLOAD_MAX_SIZE=0x10000000ULL \
        -c loader.c -o loader-unicorn.obj
    lld-link /subsystem:efi_application /entry:efi_main /nodefaultlib /base:0xA1000000 \
        /out:loader-unicorn.efi loader-unicorn.obj
    cd "$BASE"
    K=${KERNEL:-${XNU_SRC:-$HOME/xnu12377}/BUILD/obj/DEVELOPMENT_ARM64_BCM2837/mach.development.bcm2837}
    [ -f "$K" ] || { echo "build-own-uefi.sh: no kernel at $K" >&2; exit 1; }
    printf '1\0' > /tmp/usb-entry.bin
    python3 xnuloader/mkpayload.py -o out/payload-own.bin \
        "loader.efi=xnuloader/loader-unicorn.efi" "kernel=$K" "usb=/tmp/usb-entry.bin" \
        --cmdline "${CMDLINE:--v cpus=1 loader_return_after=90}"
    ls -la out/payload-own.bin

    say "boot image (header v$HEADER_VERSION)"
    python3 tools/pack-boot-img.py -o out/unicorn-own.img \
        --shim "$MU/BootShim/BootShim.bin" --fd "$FD" --payload out/payload-own.bin \
        --dtb "${DTB:-}" --fd-base $(printf '0x%X' "$FD_BASE")
    say "done: $BASE/out/unicorn-own.img"
fi
