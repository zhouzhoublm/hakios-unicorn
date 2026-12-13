#!/bin/bash
# Boot the kernel under QEMU, without the phone.
#
#   base/qemu/run-unicorn.sh [seconds] [extra qemu args...]
#
# It packs the kernel this repository built (or the one given in K) into the XNUP payload the XNU
# loader consumes, drops the loader into the ESP QEMU boots from, and starts the qemu virt machine
# with GICv3 and UEFI at EL1. The kernel's console comes out on the serial port.
#
# Why this exists before the phone: the UEFI port is the part that must be tried over and over on
# the hardware (its memory map is confirmed by booting it). The kernel's own boot path -- the
# vectors, the timers, GICv3, the loader hand-off -- can be exercised here first, where a mistake
# costs a second instead of a phone reboot.
#
# Environment:
#   K            the kernel to boot (default: the one build-kernel-linux.sh left in $XNU_SRC)
#   QEMU_CPU     default max: cortex-a76 has no pointer authentication and the arm64e kernel needs
#                a core that does (PAC instructions would fault)
#   QEMU_MEM     default 6G
#   CMDLINE      kernel boot args (default "-v": the boot as text, which is the point of running it)
#   LOADER       the EFI loader (default: xnuloader/loader.efi, else prebuilt/loader.efi)
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BASE=$(cd "$HERE/.." && pwd)
SECS=${1:-30}
[ $# -gt 0 ] && shift

K=${K:-${XNU_SRC:-$HOME/xnu12377}/BUILD/obj/mach.development.bcm2837}
LOADER=${LOADER:-$BASE/xnuloader/loader.efi}
[ -f "$LOADER" ] || LOADER=$BASE/prebuilt/loader.efi

command -v qemu-system-aarch64 >/dev/null || {
	echo "run-unicorn.sh: no qemu-system-aarch64 (apt-get install qemu-system-arm qemu-efi-aarch64)" >&2
	exit 1
}
[ -f "$K" ] || {
	echo "run-unicorn.sh: no kernel at $K" >&2
	echo "  build one: base/tools/build-kernel-linux.sh" >&2
	exit 1
}
[ -f "$LOADER" ] || {
	echo "run-unicorn.sh: no loader at $LOADER" >&2
	echo "  build one: base/tools/unicorn-build.sh loader" >&2
	exit 1
}

CMDLINE=${CMDLINE:--v loader_return_after=$SECS}
mkdir -p "$HERE/esp/EFI/BOOT"
cp "$LOADER" "$HERE/esp/EFI/BOOT/BOOTAA64.EFI"

echo "== payload"
"$BASE/xnuloader/mkpayload.py" -o "$HERE/payload.bin" "kernel=$K" --cmdline "$CMDLINE"
ls -la "$HERE/payload.bin"

echo "== qemu ($SECS s, cpu ${QEMU_CPU:-max})"
cd "$HERE"
# payload.bin has to be at PAYLOAD_BASE; run.sh's default (0xF0000000) is the qemu-virt board's
# value, and qemu-virt.conf is where the loader's platform_qemu_virt comes from.
QEMU_CPU=${QEMU_CPU:-max} QEMU_SMP=${QEMU_SMP:-1} QEMU_MEM=${QEMU_MEM:-6G} \
	exec ./run.sh "$SECS" "$@" 2>&1 | tee "$HERE/last-boot.log"
