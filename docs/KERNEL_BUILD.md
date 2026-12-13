# Kernel builds

## What compiles the arm64e kernel

**clang 22, on Linux (WSL2) or macOS.** Not clang 20, and the distinction is the whole story of
this file.

XNU's arm64e headers describe pointer fields with Apple clang's `__ptrauth(...)` type qualifier:

```c
/* osfmk/mach/message.h, the IPC descriptor ABI */
unsigned int __ipc_desc_sign() field[2];      /* -> __ptrauth(ptrauth_key_..., 1, 0x9a01) t */
```

Support for that qualifier landed in upstream LLVM during the 21/22 cycle. Measured here:

```
                                     clang 20.1.8   clang 22.1.8
int *__ptrauth(2, 1, 0x9a01) p;      FAIL           OK
```

Clang 20 answers `expected parameter declarator`; clang 22 accepts it with `-fptrauth-calls`.
(The first probe of this was wrong twice over: it used clang 20, and it wrote the qualifier on an
`unsigned long` instead of a pointer, so it looked as if no LLVM supported it at all. The
`base/xnu/README.md` note "tested with clang 22.1" was right.)

Two flags the kernel build needs, which Apple's clang turns on by itself and upstream clang does
not -- `base/xnu-deps/host/bin/xnu-clang` adds them for arm64e:

| flag | what it turns on |
| --- | --- |
| `-fptrauth-calls` | `__has_feature(ptrauth_calls)`: the arm64e code paths (`struct task`'s `shared_region_id`, the PAC asm) and the `__ptrauth` qualifier itself |
| `-fptrauth-intrinsics` | `__builtin_ptrauth_*`, which the HAS_STD_PAC kernel signs with |

Without the first, the tree still compiles -- as a **plain arm64** kernel with no PAC, which cannot
run the iOS 26 arm64e user space. That is the trap this file exists to record.

## The Linux build, step by step

```sh
# once, in the WSL2 distribution:
sudo apt-get install -y clang-22 lld-22 llvm-22 libuuid1 uuid-dev libelf-dev autoconf automake
sudo update-alternatives --set clang /usr/bin/clang-22
sudo update-alternatives --set clang++ /usr/bin/clang++-22

cd base
xnu-deps/setup.sh --stage1        # mig, unifdef, tcsh, the SDK overlay (needs theos's cctools)
```

Then the kernel itself, from the repository root:

```sh
./kernel/apply.sh --linux ~/xnu12377     # xnu-12377.121.6 + the dada patch, minus -mno-implicit-sme
cd base
XNU_SRC=~/xnu12377 RC_DARWIN_KERNEL_VERSION=12377.121.6 ./xnu-deps/setup.sh --stage2
XNU_SRC=~/xnu12377 XNU_ARCH=arm64e MACHINE=BCM2837 RC_DARWIN_KERNEL_VERSION=12377.121.6 \
    ./xnu-build.sh -j8 -k
```

`--linux` is for `-mno-implicit-sme` only: no LLVM (20, 21 or 22) accepts that flag, and it only
means something to Apple's compiler.

## Fixes the Linux build needed, and why

All four are in the tree, each documented where it is done:

| where | what |
| --- | --- |
| `kernel/apply.sh --linux` | drop `-mno-implicit-sme` from `makedefs/MakeInc.def` |
| `base/xnu-deps/setup.sh` | build the firehose/pthread objects with `XNU_KERNEL_PRIVATE=1` (as Apple does; `lock_rw.h` needs it) and add clang's resource include directory (for `stdatomic.h` under `-nostdinc`) |
| `base/xnu-deps/host/bin/xnu-clang` | `-fptrauth-calls` and `-fptrauth-intrinsics` for arm64e |
| `base/xnu-env.sh` | a failing `[ test ]` as the last line of a sourced file aborted callers running under `set -e` |

A fifth is in the tree the build makes, not in this repository: `bsd/kern/makesyscalls.sh` writes
`\(sy_call_t *\)` into `init_sysent.c`, which Apple's `printf` turns into `(sy_call_t *)` and
bash/GNU `printf` does not, leaving the generated C unparsable. `kernel/apply.sh --linux` fixes
that too.

## The loader is independent of all this

`xnuloader/loader.c` is plain C for the `aarch64-unknown-windows` target; it uses no Apple
extension and links with `lld-link`. Measured on WSL2 with clang 20: an 83,968-byte PE32+ AArch64
EFI application, packed by `mkpayload.py` into the USB payload. It builds on Linux whatever clang
the kernel needs.

## macOS

The same scripts work on a Mac with Xcode, without theos: `xnu-env.sh` sees `uname -s` = Darwin,
sets `XNU_HOST_DARWIN`, and `xnu-deps/setup.sh` takes cctools, mig and the SDK from Xcode instead
of fetching and building them.

The `kernel` workflow in `.github/workflows` builds on a macOS runner. On the account this port was
prepared for, `macos-14` jobs are cancelled the moment they are dispatched and `macos-13` ones stay
queued, so the Linux path above is the one that actually runs.
