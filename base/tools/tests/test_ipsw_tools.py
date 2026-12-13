#!/usr/bin/env python3
"""Tests for base/xnuloader/im4p.py (the IM4P container) and base/tools/ipsw-volumes.py (the IPSW's
own manifest).

Both read files this repository must not contain -- an Apple firmware container and an IPSW's
BuildManifest.plist -- so the fixtures are built here: an IM4P written as DER by hand, and a
manifest with the component/path pairs the tool has to turn into "which file is which volume".
"""

import os
import plistlib
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
IM4P = os.path.join(HERE, '..', '..', 'xnuloader', 'im4p.py')
VOLUMES = os.path.join(HERE, '..', 'ipsw-volumes.py')


def der(tag, value):
    """One DER TLV. Lengths under 128 are one byte, as the tool's reader expects."""
    if len(value) < 0x80:
        return bytes([tag, len(value)]) + value
    n = (len(value).bit_length() + 7) // 8
    return bytes([tag, 0x80 | n]) + len(value).to_bytes(n, 'big') + value


def make_im4p(kind=b'dtre', desc=b'EmbeddedDeviceTrees-test', payload=b'bvx2' + bytes(range(64))):
    body = b''.join([
        der(0x16, b'IM4P'),
        der(0x16, kind),
        der(0x16, desc),
        der(0x04, payload),
    ])
    return der(0x30, body)


class Im4pTest(unittest.TestCase):
    def run_tool(self, data, *args):
        fd, path = tempfile.mkstemp(suffix='.im4p')
        with os.fdopen(fd, 'wb') as f:
            f.write(data)
        self.addCleanup(os.unlink, path)
        return subprocess.run([sys.executable, IM4P, path, *args], capture_output=True, text=True)

    @staticmethod
    def read(path):
        with open(path, 'rb') as f:
            return f.read()

    def test_payload_is_extracted(self):
        payload = b'bvx2' + bytes(range(32))
        data = make_im4p(payload=payload)
        out = tempfile.mktemp()
        self.addCleanup(lambda: os.path.exists(out) and os.unlink(out))
        r = self.run_tool(data, out)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.read(out), payload)
        self.assertIn('type=dtre', r.stderr)

    def test_a_long_payload_uses_a_multibyte_length(self):
        payload = b'bvx2' + bytes(400)          # over 0x80 bytes: the DER length becomes two bytes
        out = tempfile.mktemp()
        self.addCleanup(lambda: os.path.exists(out) and os.unlink(out))
        r = self.run_tool(make_im4p(payload=payload), out)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len(self.read(out)), len(payload))

    def test_something_that_is_not_im4p_is_refused(self):
        r = self.run_tool(der(0x30, der(0x16, b'NOPE')))
        self.assertNotEqual(r.returncode, 0)
        self.assertIn('not an IM4P', r.stderr)

    def test_inspect_only_writes_nothing(self):
        r = self.run_tool(make_im4p(), '-i')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn('payload', r.stderr)


class VolumesTest(unittest.TestCase):
    def build_manifest(self):
        return {
            'ProductVersion': '26.6.2',
            'ProductBuildVersion': '23G90',
            'BuildIdentities': [{
                'Info': {'DeviceClass': 'v53ap', 'Variant': 'Customer Erase Install (IPSW)'},
                'Manifest': {
                    'OS': {'Info': {'Path': '094-95416-090.dmg.aea'}},
                    'Cryptex1,SystemOS': {'Info': {'Path': '094-97238-092.dmg.aea'}},
                    'Cryptex1,AppOS': {'Info': {'Path': '094-96441-094.dmg'}},
                    'RestoreRamDisk': {'Info': {'Path': '094-95379-094.dmg'}},
                },
            }],
        }

    def test_component_to_file(self):
        fd, path = tempfile.mkstemp(suffix='.plist')
        with os.fdopen(fd, 'wb') as f:
            plistlib.dump(self.build_manifest(), f)
        self.addCleanup(os.unlink, path)
        r = subprocess.run([sys.executable, VOLUMES, path], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn('094-95416-090.dmg.aea', r.stdout)
        self.assertIn('OS', r.stdout)
        # the system volume is the one the dyld cache lives in: saying it is AppOS would be wrong
        line = [l for l in r.stdout.splitlines() if '094-97238-092' in l][0]
        self.assertIn('Cryptex1,SystemOS', line)
        self.assertIn('23G90', r.stdout)


if __name__ == '__main__':
    unittest.main()
