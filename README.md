# hakios-arm64e-unicorn: iOS 26 on the Xiaomi 12S Pro

Boots Apple's open-source XNU kernel (xnu-12377.121.6, the kernel of iOS 26) on the Xiaomi 12S Pro
(codename `unicorn`, Snapdragon 8+ Gen 1, SM8475) and runs the iOS 26 arm64e user space on top of it.

Built on the [dada port](https://github.com/superboyyy/hakios-arm64e-dada) (Xiaomi 15, SM8750), which
is built on [HakiOS](https://github.com/oosexgang/hakios-xnu-kernel), with this phone's board support
added.

> Experimental, and currently at the beginning: the board facts and the build scaffolding are in
> place, the kernel has not yet run on this phone. Requires an unlocked bootloader and can cost you
> your data. Only try it if you are comfortable tinkering and can accept the risk.

## Status

| Part | Status |
| --- | --- |
| PAC / arm64e feasibility | **Confirmed on the phone**: all 8 cores report `paca` and `pacg`, so the `HAS_STD_PAC` arm64e kernel runs natively (`docs/UNICORN.md`) |
| Board facts | Measured from this phone's own live device tree: memory windows, GIC, UFS, splash, CPU topology |
| Kernels and loaders | Inherited from the dada port unchanged; unicorn's device profile registered in `xnuloader` |
| UEFI | `unicornPkg` scaffolded from Mu-Silicium's `ingresPkg` (same taro platform); memory map still to be confirmed on the phone |
| Kernel on the phone | Not yet |
| iOS image | Not yet built |

The dada port's own status (home screen, GPU, audio, Bluetooth working on that phone) is the ceiling
this port aims at; nothing of it is proven here yet.

## Layout

| Directory | Contents | Licence |
| --- | --- | --- |
| `kernel/` | `xnu-12377.121.6-dada.patch`: every kernel change against Apple's xnu-12377.121.6; `apply.sh` makes the kernel tree | APSL 2.0 |
| `base/` | HakiOS kernel repository with the dada changes: EFI loader (`xnuloader/`), build and flashing tools (`tools/unicorn-*.sh`), device configs, docs | HakiOS's (APSL 2.0) |
| `userland/` | HakiOS user space with the dada changes: iOS 26 bring-up, injection, Metal plug-in, audio HAL plug-in | HakiOS's (APSL 2.0) |
| `uefi-unicorn/` | unicorn's UEFI: derivation of `unicornPkg` from Mu-Silicium's `ingresPkg`, our patch that starts the XNU loader, build environment Dockerfile | BSD-2-Clause-Patent |
| `gpu2/` | GPU path: patches to metal2vulkan, UniXNU NativeMetal and Mesa Turnip, plus build scripts | Each patch keeps the licence of the project it changes (see NOTICE.md) |
| `tools/` | `export-from-work.sh` re-exports this repository from the working trees; `check-publishable.sh` looks for anything that must not be published before a commit | MIT |

## Start here

- `docs/UNICORN.md` -- everything measured on this phone, the PAC verdict, the board facts, and what
  is specific to it.
- `base/docs/PORTING.md` -- the porting method inherited from HakiOS.
- `base/docs/ARM64E.md` -- the arm64e work the kernel carries, and the IOS 26 rebase notes.

## Building

Kernel (Linux or WSL2; needs theos's cctools and the iPhoneOS 16.5 SDK):

```sh
cd base
xnu/apply.sh
xnu-deps/setup.sh
./xnu-build.sh -j8 -k
tools/unicorn-build.sh loader      # XNU loader and the boot image
```

UEFI:

```sh
uefi-unicorn/apply.sh
docker build -t hakios-uefi -f uefi-unicorn/Dockerfile $HOME/unicorn-uefi-build
```

The `kernel` and `uefi` GitHub workflows do the same on a runner; both are manual (`workflow_dispatch`).

## Not included

This repository contains no binaries or firmware from Apple, Qualcomm, Xiaomi or anyone else. The
device tree, the IPSW, the GPU/ADSP/Wi-Fi firmware and the iOS images are read from the phone and
prepared locally; `tools/check-publishable.sh` and the `validate` workflow look for anything that
must not be published.

## Acknowledgements

- [dada port](https://github.com/superboyyy/hakios-arm64e-dada): the architecture this repository is
  adapted from; its `HISTORY.txt` and `docs/ARM64E.md` are the map for a new board.
- [HakiOS](https://github.com/oosexgang/hakios-xnu-kernel): the foundation of that work.
- [ios-unicorn](https://github.com/zhouzhoublm/ios-unicorn): this phone's hardware facts, from its
  live device tree to its FocalTech touch and Adreno 730 bring-up notes.
- [Project-Silicium/Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium): the UEFI.
- Apple's open-source releases (xnu, IOHIDFamily, libpthread, hfs), BearSSL, and the Qualcomm/Xiaomi
  published Linux kernel sources for the hardware details.
