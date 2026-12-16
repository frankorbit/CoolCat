"""Compile the project's RCDATA, manifest and version into standard Win32 RES records."""
from pathlib import Path
from struct import pack
import sys, re, plistlib

def align(b):
    return b + b'\0'*(-len(b)%4)

def text(s):
    return (s+'\0').encode('utf-16le')

def atom(s):
    return pack('<HH',65535,s) if isinstance(s,int) else text(s)

def item(kind,name,value):
    ids=align(atom(kind)+atom(name))
    header=pack('<II',len(value),24+len(ids))+ids+pack('<IHHII',0,0x30,0x409,0,0)
    return header+align(value)

def block(key,value=b'',children=b'',strings=True):
    node=align(pack('<HHH',0,len(value)//(2 if strings else 1),int(strings))+text(key))+value
    if children: node=align(node)+children
    return pack('<H',len(node))+node[2:]

root=Path(__file__).resolve().parents[2]
info=plistlib.loads((root/'Resources/Info.plist').read_bytes())
version=info['CFBundleShortVersionString']
a,b,c=map(int,version.split('.'))
build=int(info['CFBundleVersion'])
ms=(a<<16)|b
ls=(c<<16)|build
fixed=pack('<13I',0xfeef04bd,0x10000,ms,ls,ms,ls,0x3f,0,0x40004,1,0,0,0)
values={'FileDescription':'CoolCat','ProductName':'CoolCat','InternalName':'CoolCat','OriginalFilename':'CoolCat.exe',
        'FileVersion':version+'.'+str(build),'ProductVersion':version}
table=block('040904B0',children=b''.join(align(block(k,text(v))) for k,v in values.items()))
strings=block('StringFileInfo',children=table)
var=block('VarFileInfo',children=block('Translation',pack('<HH',0x409,1200),strings=False))
vs=block('VS_VERSION_INFO',fixed,align(strings)+var,False)
win=root/'windows'
with open(sys.argv[1],'wb') as f:
    f.write(pack('<IIHHHHIIII',0,32,65535,0,65535,0,0,0,0,0))
    for line in (win/'PaperIcons.rc').read_text().splitlines():
        if not line.strip(): continue
        match=re.fullmatch(r'(PAPER[0-9A-F]+) RCDATA "([^"]+)"',line)
        assert match,line
        f.write(item(10,match[1],(win/match[2]).read_bytes()))
    f.write(item(24,1,(win/'app.manifest').read_bytes()))
    f.write(item(16,1,vs))
