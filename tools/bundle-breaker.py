"""Bundle the original garage, plus the client-only Xiaoju panel, without network assets."""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1] / "prototypes/breaker"

def script(name):
    js = (root/name).read_text(encoding="utf-8")
    return "<script>\n" + js.replace("</script", r"<\/script") + "\n</script>"

page = (root/"index.html").read_text(encoding="utf-8")
page = re.sub(r'<script src="([^"]+)"></script>', lambda m: script(m[1]), page)
policy = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: blob:; base-uri 'none'; form-action 'none'"
page = page.replace("<head>", '<head><meta http-equiv="Content-Security-Policy" content="'+policy+'">')
page = page.replace("</head>", "<style>"+(root/"online.css").read_text(encoding="utf-8")+"</style></head>")
page = page.replace("</body>", script("online.js")+"</body>")
out = Path(sys.argv[1])
out.parent.mkdir(parents=True,exist_ok=True)
out.write_text(page,encoding="utf-8")
