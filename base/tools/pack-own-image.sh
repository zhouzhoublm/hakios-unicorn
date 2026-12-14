#!/bin/bash
# Pack the own-UEFI image with the device tree appended, and report what came out.
set -eu
B=/root/work/hakios-arm64e-unicorn/base
DTB=/mnt/d/iOS/unicorn-facts/unicorn-fdt-live.dtb
MU=$B/Mu-Silicium
FD=$MU/Build/unicornPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd

ls -la "$DTB" "$FD" "$MU/BootShim/BootShim.bin" "$B/out/payload-own.bin"
cd "$B"
python3 tools/pack-boot-img.py -o out/unicorn-own.img \
    --shim "$MU/BootShim/BootShim.bin" --fd "$FD" --payload out/payload-own.bin \
    --dtb "$DTB" --fd-base 0xA7100000
python3 tools/check-boot-img.py out/unicorn-own.img
cp out/unicorn-own.img /mnt/d/iOS/artifacts/
echo "copied to D:/iOS/artifacts/unicorn-own.img"
