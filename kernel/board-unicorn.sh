#!/bin/bash
# Board changes for unicorn, applied to the kernel tree after xnu-12377.121.6-dada.patch.
#
# The patch is the dada port's, and its drivers are the Xiaomi 15's. They compile here, so they
# stay in the build -- what the kernel cannot get from them is stubbed instead, in one place
# (unicorn-stubs.c): this phone's radio is a WCN685x, not the peach ath12k the dada driver expects,
# and its Bluetooth bootstrapping differs, so nothing provides those entry points yet.
#
# The drivers that will be replaced rather than stubbed, when the time comes, are the ones keyed to
# other silicon: FocalTech touch instead of Synaptics, Adreno 730 instead of the Adreno 830, an
# ASoC-generation ADSP instead of AudioReach.
#
# What the kernel keeps from the port unchanged: the whole redwood_* generic layer (GICv3, PSCI
# SMP, UFS, display framebuffer, input, the console) and the memory/VM/IPC of xnu-12377.
#
# Environment:
#   UNICORN_TOUCH_FW   this phone's FocalTech firmware, packed into bsd/dev/redwood_focaltech_fw.h
#                      (a file of this phone's, so never in the repository). Without it the touch
#                      driver gets an empty firmware image and the build still works.
set -eu
D=${1:?usage: board-unicorn.sh <kernel tree>}
HERE=$(cd "$(dirname "$0")" && pwd)
f=$D/bsd/conf/files

n=$(grep -c '^bsd/dev/hakios_dada_' "$f" || true)
echo "board-unicorn.sh: $n hakios_dada_* drivers stay in the build; the symbols nothing provides"
echo "                  yet come from unicorn-stubs.c"

# The bring-up placeholders: the Wi-Fi/BT driver this phone does not have yet, and the DriverKit C
# symbols from the IOUserServer.cpp the Linux build leaves out.
cp "$HERE/unicorn-stubs.c" "$D/bsd/dev/hakios_unicorn_stubs.c"
if ! grep -q 'hakios_unicorn_stubs.c' "$f"; then
	printf 'bsd/dev/hakios_unicorn_stubs.c\tstandard\n' >> "$f"
fi

#
# The C++ companion lives in the iokit component, not in bsd: it implements IOKit-internal classes
# (IOSystemStateNotification) and needs iokit/Kernel/IOKitKernelInternal.h, which only that
# component's include path has.
#
f2=$D/iokit/conf/files
cp "$HERE/unicorn-stubs-cxx.cpp" "$D/iokit/Kernel/hakios_unicorn_stubs_cxx.cpp"
if ! grep -q 'hakios_unicorn_stubs_cxx.cpp' "$f2"; then
	printf 'iokit/Kernel/hakios_unicorn_stubs_cxx.cpp\tstandard\n' >> "$f2"
fi
echo "board-unicorn.sh: installed the two stub translation units (C in bsd/dev, C++ in iokit/Kernel)"

#
# The touch firmware. The HakiOS touch driver includes this header, so it has to exist for the build
# to work at all; the image inside it is this phone's own and is not ours to distribute.
#
fw=$D/bsd/dev/redwood_focaltech_fw.h
if [ -n "${UNICORN_TOUCH_FW:-}" ] && [ -f "$UNICORN_TOUCH_FW" ]; then
	python3 "$HERE/../tools/mk-focaltech-fw.py" "$UNICORN_TOUCH_FW" "$fw"
	echo "board-unicorn.sh: touch firmware from $(basename "$UNICORN_TOUCH_FW")"
elif [ -f "$fw" ]; then
	echo "board-unicorn.sh: keeping the touch firmware header already in the tree"
else
	cat > "$fw" <<'EOF'
/* Placeholder: no touch firmware was generated for this build.
 *
 * The image is the phone's own -- tools/mk-focaltech-fw.py writes it from the FocalTech blob in
 * /vendor/firmware (see docs/UNICORN.md) -- and is not in the repository. With this empty image the
 * kernel builds and boots; the touch screen is simply not driven until it is generated:
 *
 *   UNICORN_TOUCH_FW=<this phone's fts firmware> kernel/board-unicorn.sh <kernel tree>
 */
#ifndef _REDWOOD_FOCALTECH_FW_H
#define _REDWOOD_FOCALTECH_FW_H

#define FOCALTECH_FW_LENGTH 0

static const unsigned char focaltech_fw[1] = { 0 };

#endif
EOF
	echo "board-unicorn.sh: no touch firmware (UNICORN_TOUCH_FW unset); wrote the empty placeholder"
fi
