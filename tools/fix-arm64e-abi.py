#!/usr/bin/env python3
"""Danh dau slice arm64e la ABI moi (cpusubtype 0x80000002) nhu Xcode 12+.
Chi can khi build tren Linux bang toolchain clang cua Apple (>= 12)."""
import struct, sys

def fix(path):
    b = bytearray(open(path, 'rb').read())
    if struct.unpack('>I', b[:4])[0] != 0xcafebabe:
        return False
    changed = False
    n = struct.unpack('>I', b[4:8])[0]
    for i in range(n):
        o = 8 + i * 20
        ct, st, off, _sz, _al = struct.unpack('>5I', b[o:o + 20])
        if ct == 0x0100000c and st == 2:
            b[o + 4:o + 8] = struct.pack('>I', 0x80000002)
            if struct.unpack('<I', b[off + 8:off + 12])[0] == 2:
                b[off + 8:off + 12] = struct.pack('<I', 0x80000002)
            changed = True
    if changed:
        open(path, 'wb').write(b)
    return changed

for p in sys.argv[1:]:
    print(('patched ' if fix(p) else 'skip ') + p)
