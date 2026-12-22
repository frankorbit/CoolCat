"""Ship the offline ticket UI as a single WebView2 document."""
from pathlib import Path
import base64
import sys

def bundle(out):
    src=Path(__file__).resolve().parents[2]/'windows/src/lottery'
    html=(src/'index.html').read_text(encoding='utf8')
    for asset in ['kitten','happy']:
        data=base64.b64encode((src/(asset+'.png')).read_bytes()).decode('ascii')
        html=html.replace(asset.upper(),'data:image/png;base64,'+data)
    html=html.replace('/*STYLE*/',(src/'lottery.css').read_text(encoding='utf8'))
    html=html.replace('/*SCRIPT*/',(src/'lottery.js').read_text(encoding='utf8'))
    folder=Path(out)/'Lottery'
    folder.mkdir(parents=True,exist_ok=True)
    (folder/'index.html').write_text(html,encoding='utf8')

if __name__=='__main__':
    bundle(sys.argv[1])
