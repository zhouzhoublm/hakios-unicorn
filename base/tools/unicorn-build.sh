#!/bin/bash
# Build for unicorn: "loader" (xnuloader + USB boot image), "kernel" (xnu-12377 arm64e), or both.
set -e
H=$(cd "$(dirname "$0")/.." && pwd)
S=${XNU12377:-$HOME/hakios-gpu2/xnu12377}
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:$PATH
what=${1:-both}

# The unicorn profile (common/devices/unicorn.conf) carries the boot-chain numbers; sourcing it here
# keeps this script from repeating them. FD_BASE / PAYLOAD_BASE / HEADER_VERSION are provisional until
# the uefi-unicorn port boots (see the TODO lines in that file).
. "$H/common/devices/unicorn.conf"

if [ "$what" = loader ] || [ "$what" = both ]; then
	cd "$H/xnuloader"
	clang --target=aarch64-unknown-windows -ffreestanding -fno-builtin -fno-stack-protector -fshort-wchar \
	    -mgeneral-regs-only -O1 -Wall -Wextra -Wno-unused-parameter \
	    -DPAYLOAD_BASE=${PAYLOAD_BASE}ULL -DPAYLOAD_MAX_SIZE=0x10000000ULL \
	    -c loader.c -o loader-unicorn.obj
	lld-link /subsystem:efi_application /entry:efi_main /nodefaultlib /base:0xA1000000 /out:loader-unicorn.efi loader-unicorn.obj
	cd "$H"
	python3 xnuloader/mkpayload.py -o out/unicorn-usb-payload.bin loader.efi=xnuloader/loader-unicorn.efi --usb
	docker run --rm -v "$H":/work -v $HOME/unicorn-uefi-build:/work/Mu-Silicium -w /work hakios-uefi bash -lc \
	    "export UEFI_TARGET=unicorn FD_BASE=$FD_BASE FD_SIZE=$FD_SIZE PAYLOAD_BASE=$PAYLOAD_BASE HEADER_VERSION=$HEADER_VERSION; python3 mkxnuimg.py -p out/unicorn-usb-payload.bin -o out/unicorn-usb.img" | tail -1
fi
if [ "$what" = kernel ] || [ "$what" = both ]; then
	cd "$H"
	# unicorn's Wi-Fi radio is a WCN685x: the ath11k/MHI/QMI path (mk-ath11k.sh), not dada's ath12k.
	if [ "$WIFI_ATH11K" = 1 ]; then
		"$H/tools/mk-ath11k.sh" || { echo "ath11k build failed"; exit 1; }
	fi
	L=$(dirname "$S")/xnu12377-build.log
	XNU_SRC=$S XNU_ARCH=arm64e MACHINE=BCM2837 RC_DARWIN_KERNEL_VERSION=12377.121.6 ./xnu-build.sh -j10 -k > "$L" 2>&1 || { grep -m5 "error:" "$L"; echo "kernel build failed (see $L)"; exit 1; }
	if grep -n 'error:' "$L" | grep -v kextsymboltool; then
		echo "kernel build: errors (see $L)"
		exit 1
	fi
	ls -laL "$S/BUILD/obj/mach.development.bcm2837" | awk '{print "kernel:", $5, $6, $7, $8}'
fi
