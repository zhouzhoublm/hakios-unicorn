#!/usr/bin/env python3
"""Extract the payload of an IM4P file (Apple's firmware container).

    im4p.py DeviceTree.v53ap.im4p payload.bin     # the OCTET STRING inside, still compressed
    im4p.py DeviceTree.v53ap.im4p -i              # just say what is inside

The file is DER: SEQUENCE { IA5String "IM4P", IA5String <type>, IA5String <description>,
OCTET STRING <payload>, ... }.  The payload of a device tree is LZFSE ("bvx2") or LZSS
("complzss"); this only unwraps the container, `lzfse -decode` (or the LZSS decoder) does the rest.
"""
import sys

def read_der(data, pos):
    tag = data[pos]
    pos += 1
    length = data[pos]
    pos += 1
    if length & 0x80:
        nbytes = length & 0x7F
        length = int.from_bytes(data[pos:pos + nbytes], "big")
        pos += nbytes
    return tag, data[pos:pos + length], pos + length

def main():
    path = sys.argv[1]
    data = open(path, "rb").read()
    tag, seq, _ = read_der(data, 0)
    if tag != 0x30:
        sys.exit(f"{path}: not a DER SEQUENCE (tag 0x{tag:02x})")
    pos = 0
    fields = []
    while pos < len(seq):
        tag, value, pos = read_der(seq, pos)
        fields.append((tag, value))
    magic = fields[0][1].decode("ascii", "replace")
    if magic != "IM4P":
        sys.exit(f"{path}: not an IM4P (magic {magic!r})")
    kind = fields[1][1].decode("ascii", "replace")
    desc = fields[2][1].decode("ascii", "replace")
    print(f"IM4P type={kind} description={desc}", file=sys.stderr)
    payload = next(v for t, v in fields[3:] if t == 0x04)
    print(f"payload {len(payload)} bytes, tag {payload[:4]!r}", file=sys.stderr)
    if len(sys.argv) > 2 and sys.argv[2] != "-i":
        open(sys.argv[2], "wb").write(payload)
        print(f"wrote {sys.argv[2]}", file=sys.stderr)

if __name__ == "__main__":
    main()
