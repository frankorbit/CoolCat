"""Use a loopback PHP site, three isolated players and a simulated update."""
import base64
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
cli, output = map(Path, sys.argv[1:3])
output = output.resolve()
with tempfile.TemporaryDirectory() as temp:
    work = Path(temp)
    env = dict(os.environ, TMPDIR=temp, COOLCAT_ARENA_PACKS_DIR=str(root / "Resources/ArenaPacks"),
               COOLCAT_VISIT_PACKS_DIR=str(root / "Resources/VisitPacks"))
    archive = subprocess.check_output(["sh", "package.sh"], cwd=php, env=env, text=True).strip()
    with zipfile.ZipFile(archive) as bundle:
        bundle.extractall(work)
    site = work / "public_html"
    packs = site / "static/arena-packs/v1"
    index = packs / "index.json"
    pet = "siamese-v2"
    entry = json.loads(index.read_bytes())[pet]
    blob = (packs / (entry["sha256"] + ".ccpack")).read_bytes()
    assert (site / "static/pet-packs/v1/index.json").exists()
    length = struct.unpack(">I", blob[:4])[0]

    def publish(number, invalid=False):
        header = json.loads(blob[4:4+length])
        header["revision"] = number
        # A new ID with existing art, unknown to the Swift binary.
        new = dict(header["skills"][2], id="meteor", title="流星试招", damageWeight=170,
                   pcm=base64.b64encode(bytes(3200)).decode())
        header["skills"].insert(1, new)
        if invalid:
            if invalid == "anchors":
                new["anchors"][0] = [0]
            else:
                new["contact"] = 999
        raw = json.dumps(header, separators=(",", ":")).encode()
        data = struct.pack(">I", len(raw)) + raw + blob[4+length:]
        record = dict(revision=number, bytes=len(data), sha256=hashlib.sha256(data).hexdigest())
        (packs / (record["sha256"] + ".ccpack")).write_bytes(data)
        index.write_text(json.dumps({pet: record}))

    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        address = "127.0.0.1:" + str(sock.getsockname()[1])
    base = "http://" + address + "/static/arena-packs/v1"

    def run(mode, cache=None, url=base, extra=()):
        subprocess.run([cli.resolve(), mode, url, output, work / (cache or mode), *extra],
                       check=True, timeout=180, cwd=root,
                       env=dict(os.environ, COOLCAT_TEST_PACK_REVISION=str(entry["revision"])))

    log = work / "http.log"
    with log.open("w") as out:
        server = subprocess.Popen(["php", "-S", address, "-t", site, php / "router.php"], stdout=out, stderr=out)
    try:
        for _ in range(100):
            if "started" in log.read_text():
                break
            if server.poll() is not None:
                raise RuntimeError(log.read_text())
            time.sleep(0.03)
        run("host")
        run("guest")
        run("watch")
        run("bundle", url="-")
        run("missing", url="-")
        assert log.read_text().count(entry["sha256"] + ".ccpack") == 3
        publish(entry["revision"] + 1)
        run("upgrade", cache="host")
        run("mismatch", cache="host", url="-")
        publish(entry["revision"] + 2, invalid=True)
        run("invalid")
        assert not (work / "invalid" / (pet + ".json")).exists()
        publish(entry["revision"] + 3, invalid="anchors")
        run("invalid", cache="bad-anchors")
        assert not (work / "bad-anchors" / (pet + ".json")).exists()
        print("PASS PHP, three installs, no app update, invalid manifest rejected")
    finally:
        server.terminate()
        server.wait(timeout=10)
    run("offline", cache="host", url="-")
    if "--movie" in sys.argv:
        run("guest", cache="guest", url="-", extra=["--movie"])
