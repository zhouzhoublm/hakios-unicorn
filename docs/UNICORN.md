# unicorn: the Xiaomi 12S Pro port

Everything measured on the phone itself, and the plan that follows from it. `dada` is the
reference port (Xiaomi 15, SM8750) this one is built on: same architecture, same boot chain,
same `HAS_STD_PAC` arm64e kernel. What changes is the SoC configuration below.

## The phone

| | |
|---|---|
| Model | Xiaomi 12S Pro, `2206122SC`, codename `unicorn` |
| SoC | Qualcomm SM8475, Snapdragon 8+ Gen 1, platform `taro` |
| RAM | 12 GB (`MemTotal: 11427820 kB`) |
| Cores | 4x Cortex-A510 (`0xd46`), 3x Cortex-A710 (`0xd47`), 1x Cortex-X2 (`0xd48`) |
| Bootloader | unlocked (orange state), Magisk root available over adb |

## PAC verdict: arm64e is possible

The single fact that decides the whole approach. Read from `/proc/cpuinfo`, which the Linux
kernel fills from `ID_AA64ISAR1_EL1` -- the hardware register itself, not a guess:

```
cpu0..cpu3  Cortex-A510  paca=True pacg=True lrcpc=True ilrcpc=True
cpu4..cpu6  Cortex-A710  paca=True pacg=True lrcpc=True ilrcpc=True
cpu7        Cortex-X2    paca=True pacg=True lrcpc=True ilrcpc=True
```

`paca` is FEAT_PAuth address authentication (APA/API), `pacg` is FEAT_PACGA generic
authentication (GA). The arm64e exec gate in `base/docs/ARM64E.md` ("exec only accepts
`CPU_SUBTYPE_ARM64E` when `ID_AA64ISAR1_EL1` reports address auth *and* generic auth") is
satisfied on every core, so the `HAS_STD_PAC` kernel from the dada port runs natively and the
iOS 26 arm64e userland can be executed.

This contradicts `zhouzhoublm/ios-unicorn`'s `NOTES.md` ("these cores have neither RCpc nor
pointer authentication"). That project's conclusion came from a compile failure, not from a
PAC probe: its `shim/pac.c` gate was never run on a unicorn device. Both `lrcpc`/`ilrcpc` and
`paca`/`pacg` are in fact present, so the iOS 16 port there is plain arm64 by choice, not by
hardware limit. Our measurement is the authoritative one.

## Board facts (live device tree)

### Free memory, computed not guessed

`base/tools/free-memory.py <live fdt>` takes the RAM windows and subtracts every reserved-memory
carve-out, then reports what is actually free and which intervals are big enough for a UEFI image
and a payload. Measured on this phone (904888-byte tree, 38 carve-outs):

| window | free interval | size | fits |
|---|---|---|---|
| `0x900000000` | whole window | 6144 MB | FD, payload |
| `0x840000000` | whole window | 3072 MB | FD, payload |
| `0x800000000` | whole window | 885 MB | FD, payload |
| `0x80000000` | `0xa7400000`..`0xb8000000` | 268 MB | FD, payload |
| `0x80000000` | `0xbab00000`..`0xe0000000` | 597 MB | FD, payload |

The last two are the useful ones: inside the first (sub-4 GB) window, clear of Android's kernel at
the bottom and clear of the framebuffer `0xb8000000`+`0x2b00000` in the middle, and ending at the
QHEE carve-out `0xe0000000`. That is where `base/common/devices/unicorn.conf` puts `FD_BASE`
(`0xb0000000`) and `PAYLOAD_BASE` (`0xc0000000`), as candidates to confirm against `unicornPkg`'s
own memory map.

Note that the framebuffer is **not** `no-map`, so a tool that only subtracts the no-map regions
will happily place an image on top of the screen. It is subtracted here because it is reserved.

From this phone's own firmware:

```sh
adb shell "su -c 'cat /sys/firmware/fdt'" > unicorn-fdt.dtb     # 904888 bytes here
tools/facts-from-dtb.py unicorn-fdt.dtb --reserved
```

Note the size: `904888` bytes off this phone against the `895141` bytes the ios-unicorn port
recorded. The firmware differs, so **re-measure after an Android update** instead of copying
these numbers blindly.

Memory windows (the kernel's `mem_reg`):

| base | size | note |
|---|---|---|
| `0x80000000` | `0x6a000000` | first 1.66 GB |
| `0xf4600000` | `0x0ba00000` | |
| `0x800000000` | `0x37500000` | above 4 GB |
| `0x900000000` | `0x180000000` | 6 GB DDR window |
| `0x840000000` | `0xc0000000` | |
| `0x837b00000` | `0x01e00000` | |

Peripherals and display:

| what | address | source |
|---|---|---|
| GIC distributor | `0x17100000` + `0x10000` | `/soc/interrupt-controller@17100000` |
| GIC redistributors | `0x17180000`, size `0x200000` | same node |
| redistributor stride | `0x40000` | `0x200000 / 8 cores` |
| UFS host controller | `0x1d84000` | `/soc/ufshc@1d84000` |
| splash / framebuffer | `0xb8000000` + `0x2b00000` | `/reserved-memory/splash_region` |

CPU topology: `cpu@0 .. cpu@700`, all with `reg = 0x000, 0x100, ... 0x700` -- a **single
cluster in MPIDR Aff1**, unlike dada's two-cluster layout. `core_shift = 8` reaches all eight
cores, so the loader's single-shift core model needs no extension.

`small_cores = 0x0f`: cpu0..cpu3 are the Cortex-A510s.

The splash framebuffer is tagged `no-map`, so it stays with us for the console exactly as on
the other boards. The `hyp_region` at `0x80000000` and the `qheebsp_reserved_region` at
`0xe0000000` mean a Qualcomm hypervisor is present: expect the same Gunyah/QHEE behaviours
dada documents (part of RAM as Device memory, `GICR_TYPER.VLPIS` reading 0 -- hence the
explicit `gic_redist_size`/`gic_redist_stride` above).

## What carries over from dada unchanged

### The two earlier attempts on this phone, and what they settled

Both predate this port and are worth reading before repeating them.

**The UEFI route (`12spro-ios`).** ABL → BootShim → Mu-Silicium → xnuloader → XNU, with the root
pushed from a PC (`fastboot boot`, `oem ramdisk`, `stage system.apfs`, `oem run`). It reached the
iOS 16.5 desktop that way, but was abandoned on the firmware side of the kernel: the kernel wedged
early in `arm_vm_init`, and the last known regression was a change to memory initialisation (the
`maxmem` limit removed) that hung the framebuffer mapping. The image archives in that package now
stop at a lit-but-black panel and return to Android, which is what a kernel that dies before it can
print looks like; the BootShim and the UEFI are not what fails there.

**The shim route (`zhouzhoublm/ios-unicorn`).** No UEFI: the shim reads the live device tree, unpacks
the payload, builds the Apple device tree and jumps, with `fastboot boot shim-boot.img`. This is the
line that got furthest -- SpringBoard alive, lock screen passable, CoreAnimation submitting frames,
the panel showing the Apple logo and a progress bar -- and it stopped one step short: `launchd` never
completed its boot, so iOS's boot UI stayed on top. It runs a plain arm64 kernel, so it cannot host
the iOS 26 arm64e user space as it stands.

What that leaves for this port: the UEFI chain is not the problem (its own history shows it handing
over to a kernel), and the kernel is no longer the unknown (this repository builds an arm64e one that
gets through `bsd_init` in QEMU). The step nobody has done here is an **arm64e kernel on this
phone**, and it needs the PAC work from the dada port's loader -- either inside the UEFI loader, or
ported into the shim that is already proven to jump.

### Hardware the unicorn drivers will target

Measured from the live device tree (`base/xnu-deps/../tools/dtb-dump.py` from the ios-unicorn tree,
which reads the same trees) and from the phone over adb. These are the numbers a driver has to be
written against, so they are recorded before the drivers exist.

| part | fact | source |
|---|---|---|
| touch controller | `fts@0` under `spi@990000` (`qcom,spi-geni`, 50 MHz, `qcom,rt`), `compatible = "st,spi"` | `/soc/spi@990000/fts@0` |
| touch interrupt | GPIO 21 (`fts,irq-gpio`, flags `0x2008`) | as above |
| touch reset | GPIO 20 (`fts,reset-gpio`, flags `0x0`) | as above |
| touch firmware | `st_fts_l2s.ftb`, and the super-resolution variant `st_fts_l2s_thp.ftb` in `/vendor/firmware` | as above; pulled to the working directory only |
| touch coordinate space | 10x the panel: the fingerprint-on-display area is `lx 5860 ly 23460`, `2680x2660`, i.e. 14400x32000 | as above |
| UFS | `qcom,ufshc` at `0x1d84000`, **2 lanes per direction**, interrupt 265, top clock `0x32a9f880` | `/soc/ufshc@1d84000` |
| panel | physical **1440x3200**, density 560 (the phone currently has a 1080x2400 / 420 *override* set) | `wm size`, `wm density` |
| panel supplies | four different power-rail sets in the tree (`L1`, `L2s`, `L3s`, `0b_m16t`), so the panel variant has to be identified, not assumed | `/soc/dsi_panel_pwr_supply*` |
| audio | sound card `waipio-mtp-snd-card`: the Waipio (SM8450-family) ASoC generation, not AudioReach | `/proc/bus/input/devices` (its jacks) |
| haptics | `awinic_haptic` | same |

The touch facts match what the ios-unicorn port recorded, and the firmware names match the blobs
`/vendor/firmware` carries -- which is the image `kernel/board-unicorn.sh` packs into
`redwood_focaltech_fw.h` when `UNICORN_TOUCH_FW` points at it.

- the whole `kernel/` patch set for xnu-12377.121.6 including the `HAS_STD_PAC` work
- `xnuloader/` (PAC key generation, Apple device tree, watchdog, USB log)
- the redwood_* generic driver layer (GICv3, PSCI SMP, UFSHC, GLINK/QRTR/SMP2P/QMI)
- `userland/` and the iOS 26 arm64e image (nothing device-specific in it)
- the DSU install and run/watchdog tooling

## What is unicorn-specific

| area | dada | unicorn | state |
|---|---|---|---|
| device profile | `dada.conf` / `.platform.c` | `unicorn.conf` / `.platform.c` | written from live-tree facts |
| UEFI package | `dadaPkg` (upstream) | `unicornPkg` (from `ingresPkg`, same taro platform) | scaffolded, memory map unconfirmed |
| boot header version | 4 | unknown | **measure at first boot** |
| touch controller | Synaptics (`hakios_dada_touch.c`) | FocalTech FTS, SPI `0x990000`, IRQ GPIO21 / reset GPIO20 | not written |
| volume keys | TLMM | TLMM GPIO6 | not written |
| GPU | Adreno 830 | Adreno 730 (a7xx, GMU) | not written |
| Wi-Fi | peach ath12k | WCN685x (ath11k/MHI/QMI) | `WIFI_ATH11K=1` |
| audio DSP | AudioReach | ASoC-generation ADSP | not written |
| CPU frequency | SCMI/CPUCP | EPSS | not written |

The ios-unicorn port already worked through the Adreno 730 bring-up (its patches 0290-0307:
zap/PAS/SCM/TZ), including the finding that the zap command needs the fast + SMC64 form
(`0xC2000201`) instead of yielding (`0x42000201`). Those notes are the starting point for
`hakios_unicorn_gpu.c`.

## Build

```sh
# kernel, on Linux (WSL2 is fine):
cd base
xnu/apply.sh                 # xnu-12377.121.6 + the patch series
xnu-deps/setup.sh            # theos cctools + iPhoneOS16.5 SDK + mig/unifdef/tcsh + libs
./xnu-build.sh -j8 -k        # -> BUILD/obj/mach.development.bcm2837

# loader and boot image:
tools/unicorn-build.sh loader

# the iOS 26 image and the DSU image: userland/build.sh, tools/unicorn-dsu.sh
```

## Milestones

1. **PAC verdict** -- done, arm64e confirmed (above).
2. **UEFI**: build `unicornPkg`, get Mu-Silicium to Stage 1 (framebuffer, menu, UFS) on the
   phone, read its memory map, pin `FD_BASE` / `PAYLOAD_BASE` / boot header version.
3. **Loader**: xnuloader's own screen and the USB log on the phone.
4. **Kernel**: `-v` to PID 1 on one core, then all eight.
5. **iOS**: DSU image installed and mounted, launchd, then the lock screen.
6. **Interaction**: FTS touch, volume keys, GPU.
7. **Peripherals**: audio, Wi-Fi, Bluetooth, battery.

## Where the QEMU boot stops, and why

The kernel boots through the whole of `bsd_init` in QEMU and then does not get to run init:

```
bsd_init: vfs_mountroot -> VFS_ROOT -> devfs_kernel_mount -> siginit
bsd_init: bsd_utaskbootstrap -> mountroot_post_hook -> done
VM Swap Subsystem is ON
bsd_init: bsd_do_post - done
load_init_program: attempting to load /usr/appleinternal/sbin/launchd.development
```

`load_init_program()` allocates one page in `current_map()`, `copyout()`s the program path and the
argv block into it, and calls `execve()`. The copy takes a data abort storing to `0x4000`:

```
== PANIC: Kernel data abort. at pc <__bcopyout+0xc0>
   x0: <the path in kernel memory>   x1: 0x4000   x2: 0x1c
```

The page the allocation returned is not resident, and `copyout()` -- which only clears PAN around a
plain store loop -- does not fault one in.

Two variants were tried; both are wrong, and recording them saves the next attempt:

- **allocating in `kernel_map`**: the strings then live at kernel addresses, `execve()`'s copyin of
  the argument block answers `EFAULT`, and the boot ends with
  `Process 1 exec of /sbin/launchd failed, errno 14`.
- **`mach_vm_allocate()` instead of `mach_vm_allocate_kernel()`**: the same data abort, so the
  difference is not which call creates the entry but the page not being resident when the copy
  arrives.

The tree is back to xnu-12377's own code. The next thing to look at is how the address space is
switched for the first process, i.e. whether `current_map()`'s pmap is really the active one at that
point on this board.

This is a QEMU-only question for now: the phone's user space is the iOS `launchd` from the DSU image,
which reaches this path with a real root and a real pmap. The UEFI port -- the next milestone that
matters -- does not depend on it.
# What this phone is (read with docs/IOS16_LINE.md)

The port this document was written for is the iOS 26 / arm64e line, which is kept in the
`ios26-archive` branch. Everything below is measurements of *this phone*, and they hold whichever
line runs on it: the PAC verdict is what makes arm64e possible, and the board facts (GIC, UFS,
splash, memory windows, panel) are what any line needs. The boot chain that is actually being
worked on now is the iOS 16 one; see [IOS16_LINE.md](IOS16_LINE.md).
