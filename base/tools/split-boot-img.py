#!/usr/bin/env python3
"""Split a working unicorn boot image into its parts, and describe the payload.

    split-boot-img.py <img> <outdir>

mkxnuimg.py packs `[BootShim][UEFI FD][XNUP payload]` and gzips the lot as the kernel of an Android
header v4 image. The image that boots on this phone is such a file, so its shim and FD are known-good
artefacts -- worth extracting instead of rebuilding a UEFI port from another board's memory map.

The XNUP payload is read with the same layout mkpayload.py writes: u32 magic "XNUP", u32 size,
then entries of char name[16], u32 size, u32 reserved, data padded to 16 bytes.
"""
import gzip
import struct
import sys
import zlib

path, outdir = sys.argv[1], sys.argv[2]
d = open(path, 'rb').read()

hver, = struct.unpack('<I', d[40:44])
kernel_size, = struct.unpack('<I', d[8:12])
print(f'image {path}: {len(d)} bytes, header v{hver}, kernel {kernel_size}')

# the kernel blob starts at the first page boundary for v4 too; find the gzip member instead of
# trusting an offset
at = d.find(b'\x1f\x8b\x08')
#
# One member only: the image is gzip(kernel blob) followed by the device tree, and a boot image that
# carries a ramdisk has a second member after that. Feeding the whole file to decompressobj walks
# through all of them, which produced a "payload" that began with 0xffffffff -- the ramdisk's fill.
#
z = zlib.decompressobj(16 + zlib.MAX_WBITS)
blob = z.decompress(d[at:])
consumed = len(d) - at - len(z.unused_data)
print(f'gzip at {at}: first member {consumed} bytes on disk -> {len(blob)} bytes')
if z.unused_data:
    nxt = z.unused_data.find(b'\x1f\x8b\x08')
    print(f'  {len(z.unused_data)} bytes follow the member (next gzip at {nxt})')
    open(f'{outdir}/after-kernel.bin', 'wb').write(z.unused_data)

# The shim comes first and is 112 bytes (its size is what mkxnuimg reports); the FD is the size the
# profile gives, 0x300000. The XNUP container follows, aligned, so it is found rather than assumed --
# the working image has it 96 bytes after the FD.
SHIM, FD = 112, 0x300000
shim, fd = blob[:SHIM], blob[SHIM:SHIM + FD]
xnup_at = blob.find(b'XNUP', SHIM + FD)
rest = blob[xnup_at:] if xnup_at >= 0 else blob[SHIM + FD:]
print(f'XNUP at {xnup_at} ({xnup_at - (SHIM + FD)} bytes after the FD)' if xnup_at >= 0 else 'no XNUP')
open(f'{outdir}/BootShim.bin', 'wb').write(shim)
open(f'{outdir}/SILICIUM_UEFI.fd', 'wb').write(fd)
print(f'shim {len(shim)} bytes -> BootShim.bin')
print(f'fd   {len(fd)} bytes -> SILICIUM_UEFI.fd')
print(f'  fd first bytes: {fd[:16].hex()}')
print(f'  _FVH present  : {fd.find(b"_FVH") >= 0}')

print(f'payload: {len(rest)} bytes, head {rest[:8]}')
if rest[:4] != b'XNUP':
    print('  (not an XNUP container; leaving it whole)')
    open(f'{outdir}/payload.bin', 'wb').write(rest)
    sys.exit(0)

size, = struct.unpack('<I', rest[4:8])
print(f'  declared size {size}')
pos = 8
while pos + 24 <= 8 + size:
    name = rest[pos:pos + 16].split(b'\0')[0].decode('ascii', 'replace')
    esz, _ = struct.unpack('<II', rest[pos + 16:pos + 24])
    pos += 24
    if not name:
        break
    data = rest[pos:pos + esz]
    pos += (esz + 15) & ~15
    print(f'  entry {name!r}: {esz} bytes')
    open(f'{outdir}/{name}.bin', 'wb').write(data)
    if name == 'cmdline':
        print(f'    {data.split(b"\0")[0].decode("ascii", "replace")}')
open(f'{outdir}/payload.bin', 'wb').write(rest)
