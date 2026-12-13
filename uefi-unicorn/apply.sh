#!/bin/bash
# Make the unicorn UEFI tree: a clone of Project-Silicium/Mu-Silicium at the commit in BASE with
#   - Platforms/Xiaomi/unicornPkg, derived from ingresPkg (POCO F4 GT: same taro/SM8450 platform),
#   - our hook that starts the XNU loader (unicorn.patch).
# base/tools/unicorn-build.sh expects it at $HOME/unicorn-uefi-build.
set -e
cd "$(dirname "$(readlink -f "$0")")"
HERE=$PWD
DST=${1:-$HOME/unicorn-uefi-build}
[ -e "$DST" ] && { echo "uefi-unicorn/apply.sh: $DST already exists"; exit 1; }
read -r url commit < BASE
git clone "$url" "$DST"
git -C "$DST" checkout -q "$commit"
git -C "$DST" submodule update --init --recursive

echo "== deriving unicornPkg from ingresPkg"
"$HERE/make-unicorn-pkg.sh" "$DST"

echo "== applying the XnuLoader hook"
git -C "$DST" apply --whitespace=nowarn "$HERE/unicorn.patch"
echo "uefi-unicorn/apply.sh: done in $DST; next: uefi-unicorn/README.md"
