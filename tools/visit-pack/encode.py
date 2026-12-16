"""Build a content-addressed visit pack from numbered transparent PNG frames."""
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys

source, destination, pet, revision, *options = sys.argv[1:]
arena = options == ["--arena"]
out = Path(destination)
out.mkdir(exist_ok=True, parents=True)
index = out / "index.json"
catalog = json.loads(index.read_bytes()) if index.exists() else {}
if not re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,47}", pet):
    raise ValueError("Invalid pet id")
if int(revision) <= catalog.get(pet, {}).get("revision", 0):
    raise ValueError("Increment the revision or use a new output directory")

def encode(path):
    return subprocess.check_output(["cwebp", "-quiet", "-q", "74" if arena else "90",
                                    "-alpha_q", "92" if arena else "100",
                                    "-m", "6" if arena else "4", str(path), "-o", "-"])

clips = {}
body = bytearray()
with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
    for folder in sorted(Path(source).iterdir()):
        if not folder.is_dir():
            continue
        frames = sorted(folder.glob("*.png"))
        if not 1 <= len(frames) <= 100:
            raise ValueError(folder)
        lengths = []
        for frame in pool.map(encode, frames):
            lengths.append(len(frame))
            body.extend(frame)
        clips[folder.name] = lengths

meta = dict(id=pet, revision=int(revision), clips=clips)
if arena:
    skills = json.loads((Path(source) / "skills.json").read_bytes())
    meta.update(format=2, size=1200, height=840, skills=skills)
else:
    walk, run = options
    if not {"stand", "walk", "run"}.issubset(clips):
        raise ValueError("Missing core clips")
    meta.update(format=1, size=380, walkStride=float(walk), runStride=float(run))
header = json.dumps(meta, separators=(",", ":")).encode()
if len(header) > 65536:
    raise ValueError("Header too large")
blob = struct.pack(">I", len(header)) + header + body
if len(blob) > 16 * 1024 * 1024:
    raise ValueError("Pack too large")
digest = hashlib.sha256(blob).hexdigest()
(out / (digest + ".ccpack")).write_bytes(blob)
catalog[pet] = dict(revision=int(revision), bytes=len(blob), sha256=digest)
draft = index.with_suffix(".new")
draft.write_text(json.dumps(catalog, sort_keys=True, indent=2) + "\n")
os.replace(draft, index)
print(pet, len(clips), "clips", sum(map(len, clips.values())), "frames", catalog[pet])
