#!/bin/bash
# Board changes for unicorn, applied to the kernel tree after xnu-12377.121.6-dada.patch.
#
# The patch is the dada port's: its drivers are the Xiaomi 15's. This phone has different parts
# (FocalTech touch instead of Synaptics, Adreno 730 instead of the Adreno 830, an ASoC-generation
# ADSP instead of AudioReach, a WCN685x radio instead of the peach ath12k), so the tree is built
# without them until the unicorn drivers exist -- each references another driver's entry points,
# and linking them all would mean carrying code for hardware that is not here.
#
# What the kernel keeps: the whole redwood_* generic layer (GICv3, PSCI SMP, UFS, display
# framebuffer, input, the console) and the memory/VM/IPC of xnu-12377.
set -eu
D=${1:?usage: board-unicorn.sh <kernel tree>}
f=$D/bsd/conf/files

n=$(grep -c '^bsd/dev/hakios_dada_' "$f" || true)
echo "board-unicorn.sh: $n hakios_dada_* drivers stay in the build (they compile); only the"
echo "                  symbols this phone has no provider for are stubbed (unicorn-stubs.c)"

# The bring-up placeholders: the Wi-Fi/BT driver this phone does not have yet, and three DriverKit
# C symbols from the IOUserServer.cpp the Linux build leaves out.
stub=$D/bsd/dev/hakios_unicorn_stubs.c
cp "$(dirname "$0")/unicorn-stubs.c" "$stub"
if ! grep -q 'hakios_unicorn_stubs.c' "$f"; then
	printf 'bsd/dev/hakios_unicorn_stubs.c\tstandard\n' >> "$f"
fi
echo "board-unicorn.sh: installed the stub TU at bsd/dev/hakios_unicorn_stubs.c"

# The C++ companion: one virtual of IOUserServer that its metaclass's vtable needs (see the file).
cxx=$D/bsd/dev/hakios_unicorn_stubs_cxx.cpp
cp "$(dirname "$0")/unicorn-stubs-cxx.cpp" "$cxx"
if ! grep -q 'hakios_unicorn_stubs_cxx.cpp' "$f"; then
	printf 'bsd/dev/hakios_unicorn_stubs_cxx.cpp\tstandard\n' >> "$f"
fi
echo "board-unicorn.sh: installed the C++ stub at bsd/dev/hakios_unicorn_stubs_cxx.cpp"

# The touch driver's firmware is this phone's own, generated into the tree (never committed):
# tools/mk-focaltech-fw.py <this phone's fts firmware> bsd/dev/redwood_focaltech_fw.h
if [ ! -f "$D/bsd/dev/redwood_focaltech_fw.h" ]; then
	echo "board-unicorn.sh: note: bsd/dev/redwood_focaltech_fw.h is missing; the touch driver needs it"
fi
