#!/usr/bin/env python3
"""Check an Android boot image this port produces: header, kernel blob, and what is inside it.

    check-boot-img.py <img>

mkxnuimg.py packs `gzip(BootShim + UEFI FD + XNUP payload)` as the kernel of a header v0/v1 boot
image, and appends the device tree. This reads that back, so the image can be checked before it is
handed to a phone -- a wrong FD base or a missing payload is much cheaper to see here.
"""
import struct
import sys
import zlib

path = sys.argv[1]
d = open(path, 'rb').read()
print(f'file        : {path} ({len(d)} bytes)')

assert d[:8] == b'ANDROID!', 'not an Android boot image'
#
# Two layouts matter here. Version 1 is the old one: kernel_addr, ramdisk_addr, page_size, and the
# kernel starts on the next page boundary. Version 4 drops those addresses, has a 1536-byte command
# line, and puts the kernel right after a fixed 0x600-byte header -- which is what this phone's ABL
# wants (the image that boots on it is v4).
#
ksize, kaddr, rsize, raddr, ssize, saddr, tags = struct.unpack('<7I', d[8:36])
(page, hver, osver) = struct.unpack('<3I', d[36:48])
name = d[48:64].rstrip(b'\0').decode('ascii', 'replace')
if hver >= 3:
    cmdline = d[64:64 + 1536].rstrip(b'\0').decode('ascii', 'replace')
    off = 0x600
else:
    cmdline = d[64:64 + 512].rstrip(b'\0').decode('ascii', 'replace')
    off = (48 + 16 + 512 + 32 + 1024 + page - 1) // page * page
print(f'header      : version {hver}, page {page}, name {name!r}')
print(f'kernel      : {ksize} bytes at {kaddr:#x}')
print(f'ramdisk     : {rsize} bytes at {raddr:#x}')
print(f'second      : {ssize} bytes')
print(f'cmdline     : {cmdline!r}')

k = d[off:off + ksize]
try:
    # The kernel blob is gzip followed by the device tree (mkxnuimg.py writes
    # gzip.compress(...) + dtb), so only the first gzip member is decompressed here: gzip.decompress
    # would try to read the tree as another member and refuse.
    blob = zlib.decompressobj(16 + zlib.MAX_WBITS).decompress(k)
except Exception as e:                     # noqa: BLE001 - report, do not raise
    print(f'kernel blob  : not gzip ({e})')
    sys.exit(1)
print(f'kernel blob : gunzip ok, {len(blob)} bytes')

# BootShim first, then the UEFI FD (its base is a linker-time constant), then the XNUP payload
print(f'  shim      : {blob[:16].hex()}')
fd_base = struct.unpack('<I', blob[112:116])[0] if len(blob) > 120 else 0
print(f'  first 4 bytes after the shim: {blob[112:120].hex()}')
xnup = blob.rfind(b'XNUP')
print(f'  XNUP at   : {xnup} (payload {"present" if xnup >= 0 else "MISSING"})')
if xnup >= 0:
    size, = struct.unpack('<I', blob[xnup + 4:xnup + 8])
    print(f'  XNUP size : {size} bytes, ends at {xnup + 8 + size} (blob is {len(blob)})')
dtb = d[off + ksize + max(page, 1):off + ksize + max(page, 1) + 8]
print(f'dtb section : {dtb.hex()}')
print('OK' if xnup >= 0 else 'PROBLEM: no XNUP payload in the image')
