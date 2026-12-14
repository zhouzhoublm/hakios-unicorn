# hakios-unicorn: iOS 16 on the Xiaomi 12S Pro

Boots Apple's open-source Darwin kernel (XNU) on the Xiaomi 12S Pro (codename `unicorn`,
Snapdragon 8+ Gen 1, SM8475, waipio family) from RAM, with the iOS 16.5 user space on top.

This is a device port, not a kernel: the kernel, the loader and the user space come from
[HakiOS](https://github.com/oosexgang/hakios-xnu-kernel), and the boot chain and its fixes come
from the [Xiaomi 12S port](https://github.com/cotunjr/hakios-mayfly) -- the same SoC, running
iOS 16.5 to the home screen as a daily device.

> Experimental. An unlocked bootloader is required, and it can cost you your data. Only try it if
> you are comfortable tinkering and can accept the risk.

## Status

| Part | State |
| --- | --- |
| Board facts | Measured from this phone's own live device tree: memory windows, GIC, UFS, splash, CPU topology |
| `unicornPkg` (UEFI) | Builds, blob-free (no Qualcomm DXE binaries), 3,145,728-byte FD |
| BootShim | Builds: watchdog off, FD and XNUP payload copied -- 208 bytes |
| `XnuLoader` | Written from the mayfly port's header; starts the payload's `loader.efi` |
| Boot image packaging | Works (Android header v4, device tree appended) |
| Reaching the loader on the phone | Not yet: the panel lights and the phone returns to Android |
| iOS 16.5 user space | From this phone's own archive (`system.apfs`), written to `userdata` |

The iOS 26 / arm64e work this repository began with is kept in the **`ios26-archive`** branch:
an arm64e kernel that initialises BSD in QEMU, the IPSW tooling, and the memory analysis.

## Why the line changed

See [docs/IOS16_LINE.md](docs/IOS16_LINE.md): the iOS 26 line never got a kernel running on this
phone, while the iOS 16 line is proven one SoC away and was already furthest on this phone.

## Layout

| Path | Contents |
| --- | --- |
| `base/bootshim/` | `BootShim.S` -- the three things Mu-Silicium's shim does not do |
| `base/uefi/` | `XnuLoader.c`; `uefi-unicorn/` derives `unicornPkg` from `mayflyPkg` |
| `base/xnuloader/` | HakiOS's loader, with this device's profile |
| `base/common/devices/unicorn.conf` | Every number that moves with the boot chain |
| `base/tools/` | Build, package and inspection tools (`port-mayfly-pkg.sh`, `pack-mayfly-image.sh`, `check-boot-img.py`, `split-boot-img.py`) |
| `docs/` | `IOS16_LINE.md` (this line), `UNICORN.md` (measured hardware), `KERNEL_BUILD.md` |

## Start here

- [docs/IOS16_LINE.md](docs/IOS16_LINE.md) -- the boot chain, the three defects that keep a
  phone in a reset loop, the memory map, and how to build.
- [docs/UNICORN.md](docs/UNICORN.md) -- everything measured on this phone.
- `base/common/devices/unicorn.conf` -- the addresses, and why each is what it is.
