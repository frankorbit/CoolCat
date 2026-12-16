"""Real local PHP server. Every receiver invocation starts a fresh process."""
import hashlib
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys
import tempfile
import time
import zipfile

root = Path(__file__).resolve().parents[2]
php = root / "server/xiaoju/php"
with tempfile.TemporaryDirectory() as temp:
    work = Path(temp)
    cli = work / "receiver"
    subprocess.run(["swiftc", "-swift-version", "5", "-module-cache-path", str(work / "cache"), "-O",
                    root / "Sources/VisitPack.swift", root / "Sources/VisitPackStore.swift",
                    root / "tests/visit-pack/main.swift", "-o", cli], check=True)
    env = dict(os.environ, TMPDIR=temp, COOLCAT_VISIT_PACKS_DIR=str(root / "Resources/VisitPacks"))
    archive = subprocess.check_output(["sh", "package.sh"], cwd=php, env=env, text=True).strip()
    with zipfile.ZipFile(archive) as bundle:
        bundle.extractall(work)
    site = work / "public_html"
    packs = site / "static/pet-packs/v1"
    index = packs / "index.json"
    name = "siamese-v2"
    entry = json.loads(index.read_bytes())[name]
    body = (packs / (entry["sha256"] + ".ccpack")).read_bytes()
    cache = work / "stored"
    log = work / "http.log"
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        address = "127.0.0.1:" + str(sock.getsockname()[1])
    base = "http://" + address + "/static/pet-packs/v1"
    def run(mode, path=cache, url=base, extra=()):
        subprocess.run([cli, path, url, mode, *extra], check=True, timeout=60)
    def revision(number):
        length = struct.unpack(">I", body[:4])[0]
        header = json.loads(body[4:4+length])
        header["revision"] = number
        raw = json.dumps(header, separators=(",", ":")).encode()
        blob = struct.pack(">I", len(raw)) + raw + body[4+length:]
        record = dict(sha256=hashlib.sha256(blob).hexdigest(), revision=number, bytes=len(blob))
        path = packs / (record["sha256"] + ".ccpack")
        path.write_bytes(blob)
        index.write_text(json.dumps({name: record}))
        return path
    with log.open("w") as out:
        server = subprocess.Popen(["php", "-S", address, "-t", site, php/"router.php"], stdout=out, stderr=out)
    try:
        for _ in range(100):
            if "started" in log.read_text(): break
            if server.poll() is not None: raise RuntimeError(log.read_text())
            time.sleep(0.05)
        run("invalid")
        assert "GET" not in log.read_text()
        extra = []
        if len(sys.argv) > 1:
            output = Path(sys.argv[1]).resolve()
            output.mkdir(parents=True, exist_ok=True)
            extra = [output]
        run("cold", extra=extra)
        assert log.read_text().count(".ccpack") == 1, log.read_text()
        run("1", url="-")
        run("miss", work / "blank", "-")
        revision(2)
        run("upgrade")
        assert len(list(cache.glob("*.ccpack"))) == 1
        damaged = revision(3)
        blob = damaged.read_bytes()
        damaged.write_bytes(blob[:-1] + bytes([blob[-1] ^ 1]))
        run("miss", work / "bad")
        run("stale")
        assert damaged.name in log.read_text()
        run("2", url="-")
        revision(1)
        hits = log.read_text().count(".ccpack")
        run("stale")
        assert log.read_text().count(".ccpack") == hits
        pointer = json.loads((cache / (name+".json")).read_bytes())
        (cache / (pointer["sha256"] + ".ccpack")).write_bytes(b"broken")
        run("miss", url="-")
        revision(2)
        run("2")
        print("PASS PHP + single concurrent fetch + atomic replacement + corrupt response + rollback + repair")
    finally:
        server.terminate()
        server.wait(timeout=5)
    run("2")
    print("PASS offline fresh process, with PHP stopped")
