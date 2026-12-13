#!/usr/bin/env python3
"""Find where a UEFI image and the XNUP payload can safely live, from the phone's own device tree.

    free-memory.py <live fdt> [--fd-size 0x300000] [--payload-size 0x10000000]

Mu-Silicium's memory map is not something to guess: the FD and the payload must sit in RAM the
firmware has already mapped and that neither the hypervisor, the other subsystems' carve-outs nor
the Android kernel will touch.  The live device tree says exactly what is taken (reserved-memory
nodes, no-map ones above all) and what the RAM windows are, so the free intervals can be computed
instead of copied from another phone.

Regions are reported from the high end down, because the low end of the first window is where
Android's own kernel and ramdisk go.
"""

import struct
import sys


def parse_dtb(path):
    with open(path, 'rb') as f:
        data = f.read()
    if struct.unpack('>I', data[:4])[0] != 0xD00DFEED:
        sys.exit(f'{path}: not a device tree')
    _, total, off_struct, off_strings, _, _, _, _, size_strings, size_struct = struct.unpack('>10I', data[:40])
    strings = data[off_strings:off_strings + size_strings]
    pos, stack, nodes = off_struct, [], {}

    def name_at(off):
        return strings[off:strings.index(b'\0', off)].decode()

    def path_of(stack):
        # the root node is a BEGIN_NODE with an empty name, so the stack always has a leading ''
        parts = [s for s in stack if s]
        return '/' + '/'.join(parts)

    while pos < off_struct + size_struct:
        tok = struct.unpack('>I', data[pos:pos + 4])[0]
        pos += 4
        if tok == 1:
            end = data.index(b'\0', pos)
            stack.append(data[pos:end].decode())
            pos += (end - pos + 1 + 3) & ~3
        elif tok == 2:
            stack.pop()
        elif tok == 3:
            ln, noff = struct.unpack('>II', data[pos:pos + 8])
            pos += 8
            val = data[pos:pos + ln]
            pos += (ln + 3) & ~3
            nodes.setdefault(path_of(stack), {})[name_at(noff)] = val
        elif tok == 9:
            break
    return nodes


def cells(nodes, path, prop, default):
    raw = nodes.get(path, {}).get(prop)
    if not raw or len(raw) % 4:
        return default
    return struct.unpack('>%dI' % (len(raw) // 4), raw)


def regs(nodes, path, max_pairs=16):
    """(base, size) pairs of a node, using the parent's #address-cells/#size-cells."""
    parent = path.rsplit('/', 1)[0] or '/'
    ac = cells(nodes, parent, '#address-cells', cells(nodes, '/', '#address-cells', (2,)))
    sc = cells(nodes, parent, '#size-cells', cells(nodes, '/', '#size-cells', (1,)))
    ac, sc = ac[0], sc[0]
    raw = nodes.get(path, {}).get('reg')
    if not raw:
        return []
    stride = (ac + sc) * 4
    out = []
    for off in range(0, min(len(raw), max_pairs * stride), stride):
        if off + stride > len(raw):
            break
        base = int.from_bytes(raw[off:off + ac * 4], 'big')
        size = int.from_bytes(raw[off + ac * 4:off + ac * 4 + sc * 4], 'big')
        if size:
            out.append((base, size))
    return out


def merge(intervals):
    """Merge (start, end) intervals that touch or overlap."""
    out = []
    for start, end in sorted(intervals):
        if end <= start:
            continue
        if out and start <= out[-1][1]:
            out[-1] = (out[-1][0], max(out[-1][1], end))
        else:
            out.append((start, end))
    return out


def free_within(window, taken):
    lo, hi = window
    out, cur = [], lo
    for a, b in merge(taken):
        a, b = max(a, lo), min(b, hi)
        if b <= a:
            continue
        if a > cur:
            out.append((cur, a))
        cur = max(cur, b)
    if cur < hi:
        out.append((cur, hi))
    return out


def main():
    path = sys.argv[1]
    fd_size = int(sys.argv[sys.argv.index('--fd-size') + 1], 0) if '--fd-size' in sys.argv else 0x300000
    pl_size = int(sys.argv[sys.argv.index('--payload-size') + 1], 0) if '--payload-size' in sys.argv else 0x10000000

    nodes = parse_dtb(path)
    if '--debug' in sys.argv:
        print('root props:', {k: v[:8].hex() for k, v in nodes.get('/', {}).items()})
        memnodes = [p for p in nodes if p.count('/') == 1 and p.rsplit('/', 1)[-1].startswith('memory')]
        for p in memnodes:
            print(' memory node', p, [(hex(b), hex(s)) for b, s in regs(nodes, p)])
    mem = [p for p in nodes if p.count('/') == 1 and p.rsplit('/', 1)[-1].startswith('memory')]
    windows = []
    for p in mem:
        windows += [(base, base + size) for base, size in regs(nodes, p)]   # (start, end)
    #
    # Every reserved-memory carve-out counts, not only the no-map ones. The framebuffer
    # (splash_region) is reserved for the boot chain but not no-map, and it is exactly where the
    # loader draws: putting an image there is the mistake this tool exists to prevent.
    #
    reserved = [(0, 0)]
    for p in nodes:
        if p.startswith('/reserved-memory/') and p.count('/') == 2:
            # regs() gives (base, size); the interval arithmetic below wants (start, end)
            reserved += [(base, base + size) for base, size in regs(nodes, p)]

    print(f'{len(windows)} RAM windows, {len(reserved) - 1} no-map carve-outs')
    print(f'\nneeds: FD {fd_size:#x} ({fd_size/2**20:.1f} MB), payload {pl_size:#x} ({pl_size/2**20:.0f} MB)\n')

    print(f'{"window":<28} {"free interval":<28} {"MB":>8}  fits')
    for w in sorted(windows, reverse=True):
        for f in free_within(w, reserved):
            size = f[1] - f[0]
            fits = []
            if size >= fd_size:
                fits.append('FD')
            if size >= pl_size:
                fits.append('payload')
            print(f'{w[0]:#012x}+{w[1]-w[0]:#012x}'.ljust(28),
                  f'{f[0]:#012x}+{size:#012x}'.ljust(28),
                  f'{size/2**20:8.0f}  {",".join(fits) or "-"}')

    print('\nFD candidates (top of each interval, 2 MB aligned, above the Android kernel area):')
    for w in sorted(windows, reverse=True):
        for f in free_within(w, reserved):
            if f[1] - f[0] >= fd_size:
                base = (f[1] - fd_size) & ~0x1FFFFF
                if base >= f[0] and base >= 0x80000000:
                    print(f'  FD_BASE={base:#x}   (in {f[0]:#x}..{f[1]:#x})')


if __name__ == '__main__':
    main()
