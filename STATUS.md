# Where this port is

An honest snapshot, kept current, so a session that starts tomorrow does not have to reconstruct it
from the git log.

## Done, and verified

| what | evidence |
|---|---|
| **arm64e is possible on this phone** | all 8 cores report `paca` and `pacg` in `/proc/cpuinfo` (the hardware register itself). `docs/UNICORN.md` |
| **Board facts** | live device tree, 904888 bytes: memory windows, GIC `0x17100000`/`0x17180000`+`0x200000`, UFS `0x1d84000`, framebuffer `0xb8000000`+`0x2b00000`, CPU topology (one MPIDF Aff1 cluster). `docs/UNICORN.md` |
| **Boot-chain memory map** | computed from that tree, not copied: `base/tools/free-memory.py`; `FD_BASE=0xb0000000`, `PAYLOAD_BASE=0xc0000000` in `base/common/devices/unicorn.conf` |
| **The kernel builds** | 20,004,512 bytes, `Mach-O 64-bit arm64e (caps: PAC00) ... NOUNDEFS`, `__DATA,__pac_keys` present (the five 128-bit keys the loader writes), 155 `redwood_*` drivers. Built on WSL2 with upstream clang 22 -- `base/tools/build-kernel-linux.sh` |
| **The kernel runs** | in QEMU (`base/qemu/run-unicorn.sh`): the loader makes the PAC keys, self-tests them, signs 7338 pointers and hands over; the kernel then boots through `bsd_init` -- kauth, the MAC framework, the buffer cache, IOKit time, the network stack with its socket filters and skywalk domains -- and stops at `Still waiting for root device`, which is where a kernel without a root filesystem belongs. That is the difference between a compiled kernel and a working one |
| **The loader builds** | 83,968-byte PE32+ AArch64 EFI application; `base/tools/unicorn-build.sh loader` |
| **The iOS 26 image** | IPSW `iPhone18,1` 26.6.2 (23G90), downloaded and checksum-verified; `identity.h` regenerated from its device tree is byte-identical to the one the dada port ships; the `.dmg`/`.dmg.aea` files are mapped to OS / Cryptex1,SystemOS / Cryptex1,AppOS (`base/tools/ipsw-volumes.py`) |
| **The repository** | https://github.com/zhouzhoublm/hakios-unicorn-ios26 -- board profile, platform struct, UEFI package derivation, build scripts, docs, CI |

## Not done, in the order they come

1. **A root filesystem.** The kernel waits for an `IOMedia` whose `Content` is `Apple_HFS`, and the
   QEMU run has none. A minimal one -- a small HFS+ image with `/sbin/launchd` -- would take the
   boot to PID 1 there, which is the next milestone. The real one needs the IPSW's volumes, which are
   `.aea` and need macOS (`aea`) to open.
2. **The kernel has not run on the phone**, only in QEMU. That needs the UEFI port.
3. **The UEFI port (`uefi-unicorn/`) has never been built.** `make-unicorn-pkg.sh` derives
   `unicornPkg` from Mu-Silicium's `ingresPkg` and writes `Resources/Configs/unicorn.toml`; it needs
   a Mu-Silicium checkout and Docker, and then the phone, because the memory map is confirmed by
   booting it.
4. **The phone has not been touched** beyond reading: `/proc/cpuinfo`, `/sys/firmware/fdt`, and
   `/vendor/firmware/st_fts_l2s.ftb` (the touch firmware, which stays off the repository).
5. Then: iOS user space (the DSU image and its `.aea` volumes, which need macOS for `aea`), the
   FocalTech touch driver, the Adreno 730 driver, audio, Wi-Fi.

## Traps already paid for

`docs/KERNEL_BUILD.md` has the measurements. In short:

- **clang 20 cannot build this tree**: it does not implement the `__ptrauth` type qualifier that
  XNU's arm64e headers are written with. Clang 22 does. With the qualifier off, the tree still
  compiles -- as a plain arm64 kernel that cannot run the iOS 26 arm64e user space. The build script
  fails the build if the result is not arm64e.
- `__PTRAUTH_INTRINSICS__` must be defined for the upstream compiler, or `ptrauth.h` hands out
  statement-expression stubs and every structure with an authenticated field fails to compile.
- The static libraries must be built for arm64e too: an arm64 archive contributes nothing to an
  arm64e link, silently.
- The framebuffer (`splash_region`) is reserved but not `no-map`; a tool that only subtracts
  `no-map` regions will place an image on top of the screen.
