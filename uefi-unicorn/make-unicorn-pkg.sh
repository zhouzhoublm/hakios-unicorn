#!/bin/bash
# Derive Platforms/Xiaomi/unicornPkg from Platforms/Xiaomi/ingresPkg inside a Mu-Silicium checkout.
#
# ingress is the POCO F4 GT -- the closest existing Mu-Silicium package to this phone: both are the
# taro platform (SM8450 family, WaipioPkg), so the silicon package, the PEI/DXE composition and the
# library layout carry over unchanged. What differs is the board: name, SMBIOS identity, panel
# geometry and, above all, the memory map. The substitutions below do the mechanical part; the
# values marked TODO(...) are the ones that must come from this phone (docs/UNICORN.md explains
# how to read them) and are deliberately left as ingres's until someone measures them.
set -eu
DST=${1:?usage: make-unicorn-pkg.sh <Mu-Silicium checkout>}
SRC=$DST/Platforms/Xiaomi/ingresPkg
OUT=$DST/Platforms/Xiaomi/unicornPkg
[ -d "$SRC" ] || { echo "no $SRC in $DST" >&2; exit 1; }
[ -e "$OUT" ] && { echo "$OUT exists already" >&2; exit 1; }

cp -a "$SRC" "$OUT"

#
# The ACPI tables live in the Silicium-ACPI submodule, one directory per board
# (Silicium-ACPI/Platforms/<vendor>/<device>), and unicorn.dsc will name unicorn's. Without it the
# build stops on a missing inf. The tables describe the board, so for the first build this is a copy
# of ingress's -- the same platform family -- to be regenerated from this phone's own tree once the
# port boots far enough to need them.
#
ACPI_SRC=$DST/Silicium-ACPI/Platforms/Xiaomi/ingres
ACPI_OUT=$DST/Silicium-ACPI/Platforms/Xiaomi/unicorn
if [ -d "$ACPI_SRC" ] && [ ! -d "$ACPI_OUT" ]; then
	cp -a "$ACPI_SRC" "$ACPI_OUT"
	find "$ACPI_OUT" -type f | while read -r f; do
		sed -i -e 's/ingresPkg/unicornPkg/g' -e 's/\bingres\b/unicorn/g' "$f"
	done
	echo "make-unicorn-pkg.sh: Silicium-ACPI/Platforms/Xiaomi/unicorn copied from ingres"
fi

# 1. Rename the package everywhere: filenames, then contents.
#    ingress -> unicorn (the SoC-level include is WaipioPkg and stays: SM8450 family).
cd "$OUT"
for f in ingres.dec ingres.dsc ingres.fdf; do
    [ -e "$f" ] && mv "$f" "unicorn${f#ingres}"
done
find . -type f | while read -r f; do
    sed -i \
        -e 's/ingresPkg/unicornPkg/g' \
        -e 's/\bingres\b/unicorn/g' \
        -e 's/Ingres/Unicorn/g' \
        "$f"
done

# 2. New GUIDs: two platforms that share a package GUID confuse the build and the FV.
newguid() { python3 -c 'import uuid; print(str(uuid.uuid4()).upper())'; }
sed -i "s/PLATFORM_GUID                  = .*/PLATFORM_GUID                  = $(newguid)/" unicorn.dsc
sed -i "s/FvNameGuid         = .*/FvNameGuid         = $(newguid)/" unicorn.fdf

# 3. Board identity (docs/UNICORN.md: Xiaomi 12S Pro, 1440x3200 panel).
sed -i \
    -e 's/PcdSmbiosSystemModel|"[^"]*"/PcdSmbiosSystemModel|"Xiaomi 12S Pro"/' \
    -e 's/PcdSmbiosSystemRetailModel|"[^"]*"/PcdSmbiosSystemRetailModel|"unicorn"/' \
    -e 's/PcdSmbiosSystemRetailSku|"[^"]*"/PcdSmbiosSystemRetailSku|"Xiaomi_12S_Pro_unicorn"/' \
    -e 's/PcdSmbiosSystemBoardModel|"[^"]*"/PcdSmbiosSystemBoardModel|"Xiaomi 12S Pro"/' \
    -e 's/PcdFrameBufferWidth|[0-9]*/PcdFrameBufferWidth|1440/' \
    -e 's/PcdFrameBufferHeight|[0-9]*/PcdFrameBufferHeight|3200/' \
    unicorn.dsc

# 4. Leave markers for what must be measured rather than copied.
python3 - "$OUT/unicorn.dsc" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
note = ("  # TODO(unicorn): confirm every address in this block against this phone's own UEFI\n"
        "  # memory map before trusting a boot (docs/UNICORN.md, 'Board facts').\n")
s = s.replace("  gArmTokenSpaceGuid.PcdSystemMemoryBase|", note + "  gArmTokenSpaceGuid.PcdSystemMemoryBase|", 1)
open(p, "w").write(s)
PY

echo "make-unicorn-pkg.sh: wrote $OUT"
echo "  next: put the phone's device tree in unicornPkg/FdtBlob/ (the .dtb next to its .inf),"
echo "        and build with -d unicorn once the memory map is confirmed."

# 5. The build's own description of the board: Resources/Configs/unicorn.toml is what
#    build_uefi.py reads for the boot shim and the FD, and what mkxnuimg.py reads for the Android
#    boot image header. The numbers come from base/common/devices/unicorn.conf, which derives them
#    from this phone's device tree (base/tools/free-memory.py), so there is one place to change.
CONF=${UNICORN_CONF:-$(cd "$DST/../.." && pwd)/base/common/devices/unicorn.conf}
if [ -f "$CONF" ]; then
    # shellcheck disable=SC1090
    . "$CONF"
    cfg=$DST/Resources/Configs
    if [ -d "$cfg" ]; then
        cat > "$cfg/unicorn.toml" <<EOF
#
# Boot Shim Configs
#
[boot_shim]
requires_kernel_header = true

#
# UEFI FD Configs
#
# From base/common/devices/unicorn.conf, which derives them from this phone's device tree
# (base/tools/free-memory.py): inside the first RAM window, clear of Android's kernel below and of
# the framebuffer (0xb8000000+0x2b00000) above.
[uefi_fd]
base = ${FD_BASE}
size = ${FD_SIZE}

#
# Android Boot Image Kernel Configs
#
[boot_image_kernel]
kernel_compression = "gzip"
append_dtb         = true

#
# Android Boot Image Configs
#
[boot_image]
header_version = ${HEADER_VERSION}
EOF
        echo "make-unicorn-pkg.sh: wrote $cfg/unicorn.toml (FD ${FD_BASE}+${FD_SIZE}, header v${HEADER_VERSION})"
    else
        echo "make-unicorn-pkg.sh: no Resources/Configs in $DST; skipped unicorn.toml"
    fi
else
    echo "make-unicorn-pkg.sh: no $CONF; skipped unicorn.toml"
fi
