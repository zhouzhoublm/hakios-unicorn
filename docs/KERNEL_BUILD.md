# Kernel builds: macOS, not Linux

## The finding

XNU's arm64e headers describe pointer fields with Apple clang's `__ptrauth(...)` type qualifier:

```c
/* osfmk/mach/message.h, the IPC descriptor ABI */
unsigned int __ipc_desc_sign() field[2];      /* -> __ptrauth(ptrauth_key_..., 1, 0x9a01) t */
```

Upstream LLVM does not implement that qualifier. Measured here with LLVM 20.1.8, 21 and 22:

```
$ clang -target arm64e-apple-ios16.5 -fptrauth-calls -c q.c
q.c:2:26: error: expected parameter declarator
    unsigned long __ptrauth(1, 0, 0x9a01) field;
```

So an arm64e kernel cannot be compiled with upstream clang, whatever the flags. What *does* work
with upstream clang is the plain arm64 build: with `__has_feature(ptrauth_calls)` off the tree
compiles -- and that is the trap. Such a kernel has no PAC instructions, and the iOS 26 arm64e
user space cannot execute on it. The whole point of this port is the arm64e path.

Two consequences for the build:

1. **The kernel is built with Apple's clang, on a macOS runner** (`.github/workflows/kernel.yml`).
   The workflow checks the result really is arm64e, so a silently-plain build cannot pass.
2. **The loader still builds on Linux.** `xnuloader/loader.c` is plain C for the
   `aarch64-unknown-windows` target; it uses no Apple extension and links with `lld-link`:

   ```
   clang --target=aarch64-unknown-windows ... -c loader.c
   lld-link /subsystem:efi_application /entry:efi_main ...
   ```

   Measured on WSL2 with clang 20: a 83,968-byte PE32+ AArch64 EFI application, and
   `mkpayload.py` packs it into the USB payload.

## What the Linux work still bought

The WSL2 path was not wasted, and these fixes are in the tree:

- `base/xnu-env.sh`: a failing `[ test ]` as the last line of a sourced file aborts callers that
  run under `set -e`.
- `kernel/apply.sh --linux`: drops `-mno-implicit-sme`, which upstream clang rejects and which only
  means something to Apple's compiler.
- `base/xnu-deps/setup.sh`: builds the firehose/pthread objects with `XNU_KERNEL_PRIVATE=1` (as
  Apple does) and adds clang's resource include directory, so `stdatomic.h` resolves under
  `-nostdinc`.
- `base/xnu-deps/host/bin/xnu-clang`: adds `-fptrauth-intrinsics`/`-fptrauth-calls` for arm64e, so
  the honourable failure is at the qualifier and not at every builtin.

They make the tree compile further on Linux than it did, and they document where Apple's toolchain
is genuinely required.
