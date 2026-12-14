#!/usr/bin/env python3
"""Find the UEFI firmware volume inside a compressed Qualcomm xbl.

    find-fv.py <xbl>

The xbl is an ELF of 32-bit ARM code with LZMA- (and sometimes gzip/xz-) compressed segments. The
DXE drivers Mu-Silicium needs live in a firmware volume, whose header carries "_FVH"; that string is
inside a compressed segment, so the raw search finds nothing. This decompresses the segments and
looks again.
"""
import gzip
import lzma
import sys
import zlib

path = sys.argv[1]
d = open(path, 'rb').read()


def report(where, blob, how):
    i = blob.find(b'_FVH')
    if i >= 0:
        print(f'  {how} at {where:#x}: {len(blob)} bytes, _FVH at +{i:#x} (FV base {i - 0x28:#x})')
        return True
    return False


found = False

# gzip members anywhere
for i in range(len(d)):
    if d[i:i + 3] == b'\x1f\x8b\x08':
        try:
            out = zlib.decompressobj(16 + zlib.MAX_WBITS).decompress(d[i:])
        except Exception:
            continue
        found |= report(i, out, 'gzip member')

# xz
i = 0
while True:
    i = d.find(b'\xfd7zXZ', i)
    if i < 0:
        break
    try:
        found |= report(i, lzma.decompress(d[i:]), 'xz stream')
    except Exception:
        pass
    i += 1

# LZMA "alone" streams: 13-byte header with an 8-byte size then data; try the common property byte 5d
for i in range(len(d)):
    if d[i:i + 3] != b'\x5d\x00\x00':
        continue
    for skip in (0,):
        try:
            out = lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress(d[i + skip:])
        except Exception:
            continue
        found |= report(i, out, 'lzma alone')
        break

if not found:
    print('  no firmware volume found in the compressed segments either')
    print('  => this xbl is not the UEFI source for this device (look for a separate uefi partition')
    print('     or for the DXE drivers under another partition such as uefi/uefisecapp)')
    sys.exit(1)
