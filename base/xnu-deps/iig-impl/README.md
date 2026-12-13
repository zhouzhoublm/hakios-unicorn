# The iig stand-in

Apple's `iig` generates `<Class>.iig.cpp` from a DriverKit `.iig` interface: the RPC marshalling the
kernel side of a user-space driver needs. It is closed source and ships with Xcode, so a Linux build
uses `host/bin/iig`, which:

1. runs the real `iig` if Xcode's is there (on a Mac this is the whole story);
2. otherwise copies a pre-generated header from the macOS 13.3 SDK;
3. and takes the implementation from `iig-impl/<Class>.iig.cpp` here, or an empty translation unit.

## Why the file here is generated, and how to regenerate it

`OSObject.iig.cpp` is produced by `gen-iig-stubs.py` from the linker's list of undefined symbols.
It defines the metaclasses of the DriverKit classes and stubs every generated method with
`kIOReturnUnsupported`; the kernel then links and runs, but *user-space* DriverKit drivers cannot
work (there is no RPC behind them). For a bring-up kernel that has no DriverKit drivers to start,
that is the right trade; for a phone that is meant to run them, it is not.

The list has to be regenerated whenever the set changes -- a new XNU version, a file added to or
removed from the build:

```sh
# the kernel has to have been built (or attempted) once, so the linker said what it wants
grep -oE '"[^"]+", referenced from:' ~/xnu12377.build.log | sed 's/", referenced from:$//' | tr -d '"' | sort -u \
    > undefined.txt

cd base/xnu-deps
python3 gen-iig-stubs.py undefined.txt /tmp/iig
cp /tmp/iig/OSObject.iig.cpp iig-impl/OSObject.iig.cpp
```

Two things learned the hard way with xnu-12377:

- **Accumulate the list.** One round's undefined symbols are not the next round's: the stubs that
  resolve some of them expose others. Take the union over a few attempts, or the count oscillates
  (25 -> 45 -> 25) and never reaches zero.
- **Class list.** `gen-iig-stubs.py` has a `META` dict mapping each class to its superclass; a class
  it does not know only gets per-method stubs, and its metaclass then stays undefined. xnu-12377
  needed `IOUserServer` (base `IOUserClient2022`), `IOUserUserClient` (base `IOUserClient`) and
  `IOUserServerCheckInToken` (base `OSObject`) added.

A metaclass definition brings the class's vtable with it, so every virtual the class declares needs
a body. `kernel/unicorn-stubs-cxx.cpp` provides the one IOUserServer still owed the link.
