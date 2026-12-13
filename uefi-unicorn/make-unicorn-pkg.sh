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
