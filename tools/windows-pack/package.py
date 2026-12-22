"""Create a self-contained portable archive. Keep the application and Resources together."""
from pathlib import Path
import hashlib,json,plistlib,sys,zipfile,struct
root=Path(__file__).resolve().parents[2]
resources=root/'Resources'
info=plistlib.loads((resources/'Info.plist').read_bytes())
version=info['CFBundleShortVersionString']
exe=Path(sys.argv[1])
out=Path(sys.argv[2])
out.mkdir(exist_ok=True,parents=True)
data=exe.read_bytes()
pe=struct.unpack_from('<I',data,60)[0]
assert data[pe:pe+6]==b'PE\0\0\x64\x86' and struct.unpack_from('<H',data,pe+24+68)[0]==2
assert version.encode('utf-16le') in data and b'siamese-v2' in data and b'calico-v2' in data
for key in (b'/static/arena-packs/v1/',b'/static/pet-packs/v1/'):
    assert key in data, 'Missing WebP pack support. Compile with COOLCAT_WEBP.'
assert b'lotteryVersion' in data, 'Missing fish lottery support'
files={'CoolCat.exe':exe}
for name in ('WebView2Loader.dll','WebView2-LICENSE.txt','WebView2-NOTICE.txt','Breaker/index.html','Lottery/index.html'):
    files[name]=exe.parent/name
for name in ('Rise.ccr', 'Rise.wav'):
    files['Resources/'+name] = resources/name
for i in range(10):
    name=f'ArenaTitles/{i}.webp'
    files['Resources/'+name]=resources/name
for license_file in ['COPYING','PATENTS']:
    files['licenses/libwebp/'+license_file]=resources/'Windows'/license_file
for folder in ['ArenaPacks','VisitPacks']:
    src=resources/folder
    idx=src/'index.json'
    files[f'Resources/{folder}/index.json']=idx
    for e in json.loads(idx.read_bytes()).values():
        blob=src/(e['sha256']+'.ccpack')
        b=blob.read_bytes()
        assert len(b)==e['bytes'] and hashlib.sha256(b).hexdigest()==e['sha256']
        files[f'Resources/{folder}/{blob.name}']=blob
dst=out/f'CoolCat-{version}-Windows-x64.zip'
prefix='CoolCat-'+version+'/'
with zipfile.ZipFile(dst,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=6) as z:
    for name,path in files.items(): z.write(path,prefix+name)
    z.writestr(prefix+'使用说明.txt',('\ufeffCoolCat '+version+' · Windows x64\r\n\r\n请先将整个文件夹解压到本地，再双击 CoolCat.exe。\r\n请将 Resources 文件夹与程序放在一起。启动时和每 6 小时自动检查新版，确认后更新并重启。手动安装前请先从托盘退出旧版。\r\n在设置的外观页面选择“新版暹罗猫”或“新版三花猫”，两只猫均实时绘制。\r\n此包没有 Windows 代码签名。联机功能取决于小聚服务器支持。\r\n').encode())
with zipfile.ZipFile(dst) as z:
    assert z.testzip() is None
    assert not any(n.endswith(('/Siamese.ccpack','/Calico.ccpack')) for n in z.namelist())
    for name,path in files.items(): assert z.read(prefix+name)==path.read_bytes()
print(dst,dst.stat().st_size,hashlib.sha256(dst.read_bytes()).hexdigest())
