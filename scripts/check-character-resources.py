#!/usr/bin/env python3
"""Verify all character PNG bytes are embedded in a Windows PE executable (no external dependencies)."""
import hashlib, struct, sys
from pathlib import Path
root = Path(__file__).resolve().parents[1]
exe = Path(sys.argv[1])
b = exe.read_bytes()
u16 = lambda pos: struct.unpack_from('<H', b, pos)[0]
u32 = lambda pos: struct.unpack_from('<I', b, pos)[0]
pe = u32(0x3c)
assert b[pe:pe+4] == b'PE\0\0' and u16(pe+4) == 0x8664, 'Expected Windows x64 PE'
opt = pe + 24
assert u16(opt) == 0x20b
sections = []
for i in range(u16(pe+6)):
    p = opt + u16(pe+20) + i * 40
    sections.append((u32(p+12), max(u32(p+8), u32(p+16)), u32(p+20)))
def offset(rva):
    for start, size, raw in sections:
        if start <= rva < start + size: return raw + rva - start
    raise AssertionError('Invalid RVA')
base = offset(u32(opt+112+2*8))
resources = {}
def visit(rel, path=()):
    p = base + rel
    for i in range(u16(p+12)+u16(p+14)):
        name, data = u32(p+16+i*8), u32(p+20+i*8)
        key = path+(name,)
        if data & 0x80000000: visit(data & 0x7fffffff, key)
        else:
            entry = base + data
            start, size = offset(u32(entry)), u32(entry+4)
            resources[key] = b[start:start+size]
visit(0)
for ident, name in [(301,'chi-atlas.png'),(302,'xiaohei-cat-v2.png'),(303,'xiaohei-human-v2.png'),(304,'nailong-atlas.png'),(305,'siamese-mocha-atlas.png'),(306,'shiro-atlas.png')]:
    matches = [data for path, data in resources.items() if path[:2] == (10,ident)]
    expected = (root/'Resources/characters'/name).read_bytes()
    assert len(matches) == 1 and matches[0] == expected, name+' resource missing or corrupt'
    print('PASS embedded', name, len(expected), hashlib.sha256(expected).hexdigest())
for name in ['小起 · Chi','罗小黑','奶龙','摩卡 · 暹罗','小白 · Shiro']:
    assert name.encode() in b, name+' built-in entry missing'
print('PASS Windows x64 executable includes all character built-in names and complete atlases')
