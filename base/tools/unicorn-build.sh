#!/bin/bash
# Build for unicorn: "loader" (xnuloader, and the USB boot image if Docker is there), "kernel"
# (xnu-12377 arm64e, on Linux with base/tools/build-kernel-linux.sh), or both.
set -e
H=$(cd "$(dirname "$0")/.." && pwd)
S=${XNU12377:-$HOME/xnu12377}
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:$PATH
what=${1:-loader}

# The unicorn profile (common/devices/unicorn.conf) carries the boot-chain numbers; sourcing it here
# keeps this script from repeating them. FD_BASE / PAYLOAD_BASE come from the phone's own device
# tree (base/tools/free-memory.py) and are confirmed once uefi-unicorn's memory map is built.
. "$H/common/devices/unicorn.conf"

if [ "$what" = loader ] || [ "$what" = both ]; then
	cd "$H/xnuloader"
	clang --target=aarch64-unknown-windows -ffreestanding -fno-builtin -fno-stack-protector -fshort-wchar \
	    -mgeneral-regs-only -O1 -Wall -Wextra -Wno-unused-parameter \
	    -DPAYLOAD_BASE=${PAYLOAD_BASE}ULL -DPAYLOAD_MAX_SIZE=0x10000000ULL \
	    -c loader.c -o loader-unicorn.obj
	lld-link /subsystem:efi_application /entry:efi_main /nodefaultlib /base:0xA1000000 /out:loader-unicorn.efi loader-unicorn.obj
	ls -la loader-unicorn.efi
	cd "$H"
	python3 xnuloader/mkpayload.py -o out/unicorn-usb-payload.bin loader.efi=xnuloader/loader-unicorn.efi --usb
	ls -la out/unicorn-usb-payload.bin

	#
	# The boot image: the shim, the UEFI image and the payload, packed by mkxnuimg.py inside the
	# hakios-uefi container (uefi-unicorn/Dockerfile). Without Docker the loader above is still
	# useful -- QEMU boots it directly, and base/qemu/run-unicorn.sh does exactly that -- so a
	# missing Docker is a note, not a failure.
	#
	if command -v docker >/dev/null 2>&1; then
		docker run --rm -v "$H":/work -v $HOME/unicorn-uefi-build:/work/Mu-Silicium -w /work hakios-uefi bash -lc \
		    "export UEFI_TARGET=unicorn FD_BASE=$FD_BASE FD_SIZE=$FD_SIZE PAYLOAD_BASE=$PAYLOAD_BASE HEADER_VERSION=$HEADER_VERSION; python3 mkxnuimg.py -p out/unicorn-usb-payload.bin -o out/unicorn-usb.img" | tail -1
	else
		echo "unicorn-build.sh: no docker: the USB boot image was not packed."
		echo "  docker build -t hakios-uefi -f uefi-unicorn/Dockerfile \$HOME/unicorn-uefi-build"
		echo "  (the loader and the QEMU payload above are complete without it)"
	fi
fi
if [ "$what" = kernel ] || [ "$what" = both ]; then
	cd "$H"
	# The kernel needs clang 22 and builds on Linux: base/tools/build-kernel-linux.sh does the whole
	# chain (kernel tree, the two static libraries, xnu-build.sh) and checks the result is arm64e.
	# It also builds ath11k for this phone's WCN685x radio when WIFI_ATH11K is set.
	XNU_SRC=$S "$H/tools/build-kernel-linux.sh" --jobs "${JOBS:-8}" ${WIFI_ATH11K:+}
fi
