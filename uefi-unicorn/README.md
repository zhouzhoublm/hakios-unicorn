# UEFI for unicorn

The Xiaomi 12S Pro boots through Mu-Silicium UEFI, started from the stock bootloader with
`fastboot boot` (nothing is flashed). This directory turns a [Project-Silicium/Mu-Silicium]
checkout into a build for this phone.

What is here:

- `BASE`: the Mu-Silicium repository and commit our changes are made on;
- `make-unicorn-pkg.sh`: derives `Platforms/Xiaomi/unicornPkg` from the existing `ingresPkg`
  (POCO F4 GT -- same taro/SM8450 family, so the `WaipioPkg` silicon package, PEI/DXE composition
  and libraries carry over) with the board's name, identity, panel and GUIDs changed;
- `unicorn.patch`: the hook that starts our XNU loader instead of the boot menu. It is the same
  change the dada port carries and is device-independent:
  `BootShim/BootShim.S` (copies the "XNUP" payload that follows the UEFI image to `PAYLOAD_BASE`,
  and sizes the image so the bootloader loads the payload too) and `BootManagerLib`
  (`XnuLoader.[ch]`: starts the XNU loader from that payload);
- `apply.sh`: clones Mu-Silicium at `BASE` (with submodules), derives `unicornPkg`, applies the
  patch;
- `Dockerfile`: the build environment (`hakios-uefi`, used by `base/tools/unicorn-build.sh`).

## What is still missing (and why it is not guesswork)

A `unicornPkg` that boots has to agree with the phone's own firmware, and three of its inputs come
from the phone, not from this repository:

1. **Memory map.** `FD_BASE`, `FD_SIZE`, the UEFI stack, and where the kernel payload may go are
   read from the memory map of this phone's ABL/UEFI. `make-unicorn-pkg.sh` leaves `ingresPkg`'s
   numbers in place and marks them `TODO(unicorn)`, because a wrong value means the payload lands
   in RAM the firmware owns. Once the phone reaches the Mu-Silicium menu these numbers are printed
   there and can be pinned.
2. **Device tree.** `unicornPkg/FdtBlob/` wants the phone's own tree, which is already captured:
   take `unicorn-fdt.dtb` (see `docs/UNICORN.md`, "Board facts") or re-read it from the device.
3. **ACPI tables.** `ingres/AcpiTables.inf` lives in the `Silicium-ACPI` submodule; the unicorn
   equivalent has to be written from the live tree. Until then, copy the ingres tables as a
   starting point -- the display and UFS nodes are the ones that matter for a first boot.

None of these is in the repository: they are this phone's firmware, and they stay out of it.

## Building

```sh
uefi-unicorn/apply.sh                                 # -> $HOME/unicorn-uefi-build
docker build -t hakios-uefi -f uefi-unicorn/Dockerfile $HOME/unicorn-uefi-build
docker run --rm -v $HOME/unicorn-uefi-build:/work -w /work hakios-uefi \
    python3 build_uefi.py -d unicorn -r RELEASE       # -> Build/unicornPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd
```

Then `base/tools/unicorn-build.sh loader` builds the XNU loader and packs the shim, the UEFI image
and the loader into `base/out/unicorn-usb.img`. The addresses come from `base/common/devices/unicorn.conf`
and must match `unicornPkg`'s memory map.

## Licence

Mu-Silicium is BSD-2-Clause-Patent; the files here are under the same licence.

[Project-Silicium/Mu-Silicium]: https://github.com/Project-Silicium/Mu-Silicium
