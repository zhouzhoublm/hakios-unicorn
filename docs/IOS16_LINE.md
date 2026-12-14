# The iOS 16 line

This port targets iOS 16, not iOS 26. The arm64e work is kept in the `ios26-archive`
branch; this document is why the line changed and what it runs on.

## Why iOS 16

The iOS 26 line never got a kernel to run on this phone. It produced an arm64e kernel that
initialises BSD in QEMU (`bsd_init: done`) and a full boot chain built from scratch, but on
the phone every image -- ours and the archived ones -- ended the same way: the panel lit, the
phone reset, Android came back.

The iOS 16 line has been further, on hardware one step away from this one, and on this phone
itself:

- **Xiaomi 12S (`cotunjr/hakios-mayfly`, same SM8475/waipio SoC)** runs iOS 16.5 (20F66) to the
  home screen and is used as a daily test device. Display at 120 Hz, touch, buttons, seven
  cores, Adreno 730 through Mesa, UFS root on `userdata`, both speakers, Wi-Fi, Bluetooth.
  It also documents the whole boot chain and the three defects that keep a phone in a
  reset loop, which is exactly the stage this phone is stuck at.
- **This phone's own iOS 16.5 work** (the `12spro-ios` archive, Gen 1) reached the iOS desktop
  with the root pushed from a PC over `fastboot stage`. That is the furthest this phone has
  been, and it is an archive to build on rather than a line to re-derive.

## Two references, and which to take what from

| From | Take |
| --- | --- |
| `cotunjr/hakios-mayfly` | The boot chain and its three fixes, the blob-free UEFI recipe, the memory map, the boot arguments, the driver set from the same SoC |
| The `12spro-ios` archive | This phone's numbers: the loader source that ran here, `unicornPkg`'s module lists, the iOS 16.5 root (`system.apfs`), the firmware set, the boot procedure that worked |
| `zhouzhoublm/ios-unicorn` | The shim line: a boot path with no UEFI at all, which reached SpringBoard and CoreAnimation |

## The boot chain, and the three defects

```
ABL (unlocked)
  └─ fastboot boot <image>              RAM only; nothing of the boot chain is written
      └─ BootShim                       208 bytes: watchdog off, FD and payload copied
          └─ Mu-Silicium UEFI           unicornPkg, derived from mayflyPkg
              └─ BootManager            PlatformBootManagerUnableToBoot() -> XnuLoaderMain()
                  └─ XnuLoader          LoadImage/StartImage the payload's loader.efi
                      └─ xnuloader      UFS, its own USB device, the Apple device tree
                          └─ XNU + Darwin root on userdata -> launchd -> SpringBoard
```

Mu-Silicium's stock shim copies the FD and jumps. On this phone that ends ten seconds later
with Android back and no loader on USB, and three things cause it:

1. **The Gunyah watchdog is left armed.** `SMC 0x86000005` with `x1 = 2` turns it off, as
   Linux's `gh_wdt_stop()` does. With `x1 = 0` the call does nothing.
2. **The XNUP payload is never copied.** The bootloader loads the image up to the header's
   `ImageSize`, and the shim must then copy what follows the FD to `PAYLOAD_BASE`. Without
   both, the loader and the kernel are not in memory where anything looks for them.
3. **The UEFI never starts the loader.** Nothing in stock Mu-Silicium calls the XNU loader;
   `XnuLoaderMain()` has to be wired into `PlatformBootManagerUnableToBoot()`.

`base/bootshim/BootShim.S` carries 1 and 2, `base/uefi/XnuLoader.c` is 3, and
`base/tools/port-mayfly-pkg.sh` brings mayfly's UEFI patch and package across.

## Memory map

From `unicornPkg`'s `MemoryMapLib` (mayfly's, same SoC). The shim, the UEFI and the loader all
name these, so they move together:

| What | Address | In the map |
| --- | --- | --- |
| UEFI FD | `0xa7100000` + `0x300000` | "UEFI FD" |
| Payload | `0xb0000000` | inside "Kernel", `0xa8000000` + `0x10000000` |
| DXE heap | `0xc7000000` + `0x18000000` | "DXE Heap", carved out of the MTE region |
| Framebuffer | `0xb8000000` + `0x2b00000` | "Display Reserved", the splash ABL leaves live |

The payload base is not the `0xf0000000` the loader's header defaults to: that collides with
the waipio TZ apps carve-out, so the DSC passes `-DXNU_PAYLOAD_BASE=0xB0000000ULL`.

Carve-outs this VM does not own stay out of the page tables. A cacheable mapping of one lets
the XPU's speculative reads reset the SoC, which looks like a freeze at a random point.

## Where it stands

| Step | State |
| --- | --- |
| Board facts from the live device tree | done |
| Blob-free `unicornPkg` from `mayflyPkg` | builds, 3,145,728-byte FD |
| BootShim with the watchdog off and the payload copied | builds, 208 bytes |
| `XnuLoader` | written from mayfly's header |
| Image packaging (header v4, device tree appended) | works |
| Reaching the loader on the phone | **not yet** -- see below |

The last image tried boots, lights the panel and returns to Android within twenty seconds,
which is the symptom of defect 1 or 2 still being live in the image that ran. The probe image
settles which: `HAKIOS_WDT_PROBE` paints the panel blue if the hypervisor accepts the
watchdog-off call and magenta if it does not, holds fifteen seconds, then paints white and
stops. Nothing else runs, so the colour on the screen names the layer.

## Build

```sh
bash base/tools/port-mayfly-pkg.sh      # mayfly's patch + package -> unicornPkg, then build
bash base/tools/pack-mayfly-image.sh    # shim + FD + payload -> an Android boot image
```

The kernel and the Darwin root are not built here: the kernel comes from the HakiOS tree with
this device's drivers, and the root is iOS 16.5's `system.apfs` written to `userdata`.
