#!/usr/bin/env python3
"""What is inside a Qualcomm xbl image?

    xbl-shape.py <xbl file>

Mu-Silicium's UEFIReader wants a UEFI volume (an FV whose header contains "_FVH") and refuses
anything else. This phone's xbl has no _FVH, so before deciding the drivers cannot be taken from it,
look at what the file actually is: ELF or MBN, and which compression the payload uses.
"""
import sys

path = sys.argv[1]
d = open(path, 'rb').read()
print(f'{path}: {len(d)} bytes')
print(f'  first 32 bytes: {d[:32].hex()}')
print(f'  ascii          : {d[:32]!r}')

magics = {
    'ELF': b'\x7fELF',
    'gzip': b'\x1f\x8b\x08',
    'xz': b'\xfd7zXZ',
    'lz4 frame': b'\x04\x22\x4d\x18',
    'zstd': b'\x28\xb5\x2f\xfd',
    'LZMA alone': b'\x5d\x00\x00',
    'FV (_FVH)': b'_FVH',
    'MBN (40-byte QC hdr + FV)': b'\x00\x00\x00\x00',
    'PE/MZ': b'MZ',
    'DTB': b'\xd0\r\xfe\xed',
}
for name, magic in magics.items():
    hits, i = [], 0
    while len(hits) < 5:
        i = d.find(magic, i)
        if i < 0:
            break
        hits.append(i)
        i += 1
    if hits:
        print(f'  {name:26} {len(hits)}+ at {hits}')

# ELF header details, if it is one
if d[:4] == b'\x7fELF':
    import struct
    ei_class, ei_data = d[4], d[5]
    e_type, e_machine = struct.unpack_from('<HH', d, 16)
    e_phoff = struct.unpack_from('<Q', d, 32)[0]
    e_phnum = struct.unpack_from('<H', d, 56)[0]
    print(f'  ELF class={ei_class} data={ei_data} type={e_type} machine={e_machine:#x} phoff={e_phoff:#x} phnum={e_phnum}')
    for i in range(min(e_phnum, 8)):
        off = e_phoff + i * 56
        if off + 56 > len(d):
            break
        p_type, p_flags = struct.unpack_from('<II', d, off)
        p_offset, p_vaddr, p_paddr, p_filesz, p_memsz = struct.unpack_from('<QQQQQ', d, off + 8)
        print(f'    ph{i}: type={p_type} off={p_offset:#x} vaddr={p_vaddr:#x} filesz={p_filesz:#x} memsz={p_memsz:#x}')
