"""Run the chat app and its single, remotely managed Cloudflare Tunnel."""
import os
from pathlib import Path
import platform
import signal
import subprocess
import sys
import time
import urllib.request

ROOT=Path(__file__).resolve().parent
TOKEN=ROOT/'data'/'tunnel-token.txt'
BINARY=ROOT/'bin'/'cloudflared'
children=[]

def shutdown(*_args):
 for child in children:
  if child.poll() is None: child.terminate()
 for child in children:
  try: child.wait(timeout=10)
  except subprocess.TimeoutExpired: child.kill()
 raise SystemExit(0 if _args else 1)

signal.signal(signal.SIGTERM,shutdown)
signal.signal(signal.SIGINT,shutdown)
if not TOKEN.exists() or not TOKEN.read_text().strip():
 print('Missing data/tunnel-token.txt. Add the Cloudflare tunnel token before starting launch.py.',flush=True)
 raise SystemExit(1)
TOKEN.chmod(0o600)
if not BINARY.exists():
 arch={'x86_64':'amd64','aarch64':'arm64'}.get(platform.machine())
 if not arch: raise RuntimeError('Unsupported architecture: '+platform.machine())
 BINARY.parent.mkdir(mode=0o700,exist_ok=True)
 url='https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-'+arch
 print('Downloading cloudflared from the official Cloudflare release...',flush=True)
 temp=BINARY.with_suffix('.download')
 try:
  with urllib.request.urlopen(url,timeout=120) as source, temp.open('wb') as dest:
   while True:
    block=source.read(1024*1024)
    if not block: break
    dest.write(block)
  if temp.stat().st_size<1000000: raise RuntimeError('Incomplete cloudflared download')
  temp.chmod(0o700);temp.replace(BINARY)
 finally:
  if temp.exists():temp.unlink()
subprocess.run([str(BINARY),'--version'],check=True)
env=dict(os.environ,CHAT_HOST='127.0.0.1')
children.append(subprocess.Popen([sys.executable,'-u',str(ROOT/'app.py')],cwd=str(ROOT),env=env))
# Token stays in a private file, never in logs, source or the process command line.
children.append(subprocess.Popen([str(BINARY),'tunnel','--no-autoupdate','--protocol','http2','run','--token-file',str(TOKEN)],cwd=str(ROOT)))
try:
 while all(child.poll() is None for child in children):time.sleep(1)
 print('A service stopped; stopping both processes so the panel can restart them.',flush=True)
finally:
 shutdown()
