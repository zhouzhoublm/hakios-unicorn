#!/usr/bin/env python3
"""Tests for base/tools/free-memory.py.

Two bugs this file exists for, both in the interval arithmetic and both found by hand before:

- the RAM windows came out of regs() as (base, size) while the interval code wanted (start, end),
  so every window looked empty and nothing was ever reported;
- the merge step treated its (start, end) input as (base, size) again and doubled every end, so
  the carve-outs covered the whole window and, again, nothing was reported.

Both produced the same silent output -- a header and no rows -- which is why the test builds a
device tree with known free space and checks the numbers.

The fixture is a device tree built here, not the phone's: a device tree is firmware and does not
belong in the repository (the validate workflow checks that).
"""

import importlib.util
import os
import struct
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, '..', 'free-memory.py')


def load_tool():
    spec = importlib.util.spec_from_file_location('free_memory', TOOL)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def build_dtb(root_props, nodes):
    """A minimal flattened device tree.

    root_props: [(name, bytes)] for the root node
    nodes:      [(name, [(prop, bytes)], [children...])] -- a node may have children
    """
    strings = bytearray()
    offsets = {}

    def str_off(name):
        if name not in offsets:
            offsets[name] = len(strings)
            strings.extend(name.encode() + b'\0')
        return offsets[name]

    def pad(b):
        return b + b'\0' * ((4 - len(b) % 4) % 4)

    body = bytearray()

    def emit(node_list):
        for name, props, children in node_list:
            body.extend(struct.pack('>I', 1))                    # FDT_BEGIN_NODE
            body.extend(pad(name.encode() + b'\0'))
            for pname, value in props:
                body.extend(struct.pack('>III', 3, len(value), str_off(pname)))
                body.extend(pad(value))
            emit(children)
            body.extend(struct.pack('>I', 2))                    # FDT_END_NODE

    body.extend(struct.pack('>I', 1))                            # root
    body.extend(pad(b'\0'))
    for pname, value in root_props:
        body.extend(struct.pack('>III', 3, len(value), str_off(pname)))
        body.extend(pad(value))
    emit(nodes)
    body.extend(struct.pack('>I', 2))
    body.extend(struct.pack('>I', 9))                            # FDT_END

    rsvmap = b'\0' * 16
    off_rsv = 40
    off_struct = off_rsv + len(rsvmap)
    off_strings = off_struct + len(body)
    header = struct.pack('>10I', 0xD00DFEED, off_strings + len(strings), off_struct,
                         off_strings, off_rsv, 17, 16, 0, len(strings), len(body))
    return header + rsvmap + bytes(body) + bytes(strings)


def be32(*values):
    return b''.join(struct.pack('>I', v) for v in values)


class FreeMemoryTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_tool()

    def write_tree(self):
        root = [('#address-cells', be32(2)), ('#size-cells', be32(2))]
        nodes = [
            ('memory@80000000', [('reg', be32(0x0, 0x80000000, 0x0, 0x10000000))], []),
            ('reserved-memory', [('#address-cells', be32(2)), ('#size-cells', be32(2))], [
                # no-map, at the bottom of the window
                ('hyp@80000000', [('reg', be32(0x0, 0x80000000, 0x0, 0x00100000)), ('no-map', b'')], []),
                # NOT no-map, in the middle: the framebuffer case
                ('splash@88000000', [('reg', be32(0x0, 0x88000000, 0x0, 0x08000000))], []),
                # no-map, at the top
                ('top@8f000000', [('reg', be32(0x0, 0x8F000000, 0x0, 0x01000000)), ('no-map', b'')], []),
            ]),
        ]
        data = build_dtb(root, nodes)
        fd, path = tempfile.mkstemp(suffix='.dtb')
        with os.fdopen(fd, 'wb') as f:
            f.write(data)
        self.addCleanup(os.unlink, path)
        return path

    def test_windows_and_carve_outs_are_read(self):
        path = self.write_tree()
        nodes = self.mod.parse_dtb(path)
        self.assertIn('/memory@80000000', nodes)
        self.assertIn('/reserved-memory/splash@88000000', nodes)
        # the framebuffer is reserved even though it is not no-map
        self.assertNotIn('no-map', nodes['/reserved-memory/splash@88000000'])

    def test_free_intervals_exclude_every_carve_out(self):
        path = self.write_tree()
        out = subprocess.run([sys.executable, TOOL, path, '--fd-size', '0x100000'],
                             capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        text = out.stdout
        # the window is 0x80000000..0x90000000; taken: 0x80000000+0x100000, 0x88000000+0x08000000,
        # 0x8f000000+0x01000000. Free: 0x80100000..0x88000000 and 0x90000000 is the end.
        self.assertIn('0x80100000', text, text)
        self.assertIn('0x87', text, text)
        # and the framebuffer interval must not be reported as free
        self.assertNotIn('0x88000000+0x08000000', text, text)

    def test_window_is_start_end_not_base_size(self):
        """The first bug: if windows were read as (base, size) the window would be empty."""
        path = self.write_tree()
        nodes = self.mod.parse_dtb(path)
        windows = [(b, b + s) for b, s in self.mod.regs(nodes, '/memory@80000000')]
        self.assertEqual(windows, [(0x80000000, 0x90000000)])
        taken = [(b, b + s) for b, s in self.mod.regs(nodes, '/reserved-memory/splash@88000000')]
        free = self.mod.free_within(windows[0], taken)
        # the carve-out runs to the end of the window, so one interval is left, below it
        self.assertEqual(free, [(0x80000000, 0x88000000)])

    def test_merge_does_not_double_sizes(self):
        """The second bug: merge() took (start, end) and added the end again."""
        merged = self.mod.merge([(0x1000, 0x2000), (0x1800, 0x3000), (0x4000, 0x5000)])
        self.assertEqual(merged, [(0x1000, 0x3000), (0x4000, 0x5000)])


if __name__ == '__main__':
    unittest.main()
