#!/usr/bin/env python3
"""Pack a BootShim, a UEFI FD and an XNUP payload into an Android boot image header v4.

    pack-boot-img.py -o out.img --shim BootShim.bin --fd SILICIUM_UEFI.fd --payload payload.bin \\
                     [--dtb device.dtb] [--cmdline "..."]

mkxnuimg.py does this for a Mu-Silicium tree it can build; this one takes the three pieces as files,
which is what is useful when the UEFI FD is an artefact that already boots on the phone and only the
payload (loader, kernel, ramdisk) is being changed.

Header v4 (what this phone's ABL wants -- the image that boots on it is v4):

    magic "ANDROID!", kernel_size, ramdisk_size, os_version, header_size(0x600),
    reserved[4], header_version, cmdline[1536]

and the kernel blob -- gzip(shim + fd + payload) -- starts on the first 4096-byte boundary, followed
by the device tree. The shim must be built for the same FD base as the FD (it copies it there), so
the two are checked against each other before packing.
"""
import argparse
import gzip
import struct
import sys

PAGE = 4096
HEADER = 0x600

ap = argparse.ArgumentParser()
ap.add_argument('-o', '--output', required=True)
ap.add_argument('--shim', required=True)
ap.add_argument('--fd', required=True)
ap.add_argument('--payload', required=True)
ap.add_argument('--dtb', default='')
ap.add_argument('--cmdline', default='')
ap.add_argument('--fd-base', default='0xAA000000')
args = ap.parse_args()

fd_base = int(args.fd_base, 0)
shim = open(args.shim, 'rb').read()
fd = open(args.fd, 'rb').read()
payload = open(args.payload, 'rb').read()

if payload[:4] != b'XNUP':
    sys.exit(f'{args.payload}: not an XNUP payload (mkpayload.py makes one)')

#
# The shim has the FD base as an immediate (an .quad and a `ldr x5, =FD_BASE`), so its bytes can be
# checked: a shim left from an earlier FD_BASE is a phone reboot spent learning nothing.
#
lo, hi = fd_base & 0xFFFF, (fd_base >> 16) & 0xFFFF
found_lo = found_hi = False
for (w,) in struct.iter_unpack('<I', shim[:len(shim) // 4 * 4]):
    if ((w >> 5) & 0xFFFF) == lo:
        found_lo = True
    if ((w >> 5) & 0xFFFF) == hi:
        found_hi = True
if not (found_lo and found_hi):
    print(f'warning: the shim does not carry FD base {fd_base:#x} (lo={found_lo} hi={found_hi}); '
          'it will copy the FD somewhere else', file=sys.stderr)

blob = shim + fd
blob += b'\0' * ((16 - len(blob) % 16) % 16)        # the working image has the payload 16-aligned
blob += payload
print(f'shim {len(shim)} + fd {len(fd)} + payload {len(payload)} -> blob {len(blob)}')

compressed = gzip.compress(blob, 6)
dtb = open(args.dtb, 'rb').read() if args.dtb else b''
kernel = compressed + dtb

cmdline = args.cmdline.encode()
header = bytearray(HEADER)
header[0:8] = b'ANDROID!'
struct.pack_into('<I', header, 8, len(kernel))          # kernel_size
struct.pack_into('<I', header, 12, 0)                   # ramdisk_size (in the payload)
struct.pack_into('<I', header, 16, 0)                   # os_version
struct.pack_into('<I', header, 20, HEADER)              # header_size
struct.pack_into('<I', header, 40, 4)                   # header_version
header[44:44 + min(len(cmdline), 1536)] = cmdline[:1536]

out = bytes(header) + kernel
out += b'\0' * ((PAGE - len(out) % PAGE) % PAGE)
open(args.output, 'wb').write(out)
print(f'{args.output}: {len(out)} bytes (header v4, kernel {len(kernel)}, dtb {len(dtb)})')
