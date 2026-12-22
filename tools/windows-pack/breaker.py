"""Prepare pinned WebView2 SDK, loader and both offline views."""
import hashlib
import io
import os
from pathlib import Path
import subprocess
import sys
import zipfile

root=Path(__file__).resolve().parents[2]
out=Path(sys.argv[1]).resolve()
sdk=out/'WebView2SDK'
sdk.mkdir(exist_ok=True,parents=True)
archive=Path(os.environ.get('WEBVIEW2_ARCHIVE',sdk/'webview2.zip'))
version='1.0.2903.40'
digest='ef128016dd1e51c59178c827ed5b8aa3322c57afa8675d930f8109505542ad74'
if not archive.is_file():
    url=f'https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/{version}/microsoft.web.webview2.{version}.nupkg'
    data=subprocess.check_output(['curl','-fsSL','--retry','2',url])
else:
    data=archive.read_bytes()
if hashlib.sha256(data).hexdigest()!=digest:
    sys.exit('Unexpected WebView2 SDK checksum')
if not archive.exists():
    archive.write_bytes(data)
with zipfile.ZipFile(io.BytesIO(data)) as z:
    header=z.read('build/native/include/WebView2.h')
    (sdk/'WebView2.h').write_bytes(header.replace(b'"EventToken.h"',b'"eventtoken.h"'))
    (out/'WebView2Loader.dll').write_bytes(z.read('build/native/x64/WebView2Loader.dll'))
    for name in ['LICENSE.txt','NOTICE.txt']:
        (out/('WebView2-'+name)).write_bytes(z.read(name))
subprocess.run([sys.executable,str(root/'tools/bundle-breaker.py'),str(out/'Breaker/index.html')],check=True)
subprocess.run([sys.executable,str(root/'tools/windows-pack/lottery.py'),str(out)],check=True)
