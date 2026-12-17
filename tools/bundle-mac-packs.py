"""Keep the wire identity of known vector animations. Other revisions ship intact."""
import hashlib
import json
from pathlib import Path
import shutil
import sys

# Pin by content, not just pet name. A later revision may add WebP-only effects.
NATIVE = {
    # The original Siamese visitor predates the revised walk and tricks. Keep its actual frames.
    ('VisitPacks', 'calico-v2'): '13577db441e9aef12045a82c0402f563f4b53280774671b33fa875ac62c44711',
    ('ArenaPacks', 'siamese-v2'): '569a3403328cc4d5776f2f911a87c72263846f02e657e94d56e086a5a7468060',
    ('ArenaPacks', 'calico-v2'): 'f46d7dda3c2218f9681cffc68577a5331c442f01799a55417ac4478b03202604',
}


def bundle(source, output):
    for kind in ('VisitPacks', 'ArenaPacks'):
        index = source / kind / 'index.json'
        if not index.is_file():
            continue
        folder = output / kind
        folder.mkdir(parents=True, exist_ok=True)
        for pet, entry in json.loads(index.read_bytes()).items():
            digest = entry['sha256']
            if len(digest) != 64 or not all(c in '0123456789abcdef' for c in digest):
                raise ValueError(f'Invalid digest for {kind}/{pet}')
            file = source / kind / (digest + '.ccpack')
            data = file.read_bytes()
            if len(data) != entry['bytes'] or hashlib.sha256(data).hexdigest() != digest:
                raise ValueError(f'Invalid {kind}/{pet}')
            if NATIVE.get((kind, pet)) == digest:
                length = int.from_bytes(data[:4], 'big')
                (folder / (digest + '.native')).write_bytes(data[:4 + length])
            else:
                shutil.copyfile(file, folder / file.name)
        shutil.copyfile(index, folder / index.name)


if __name__ == '__main__':
    bundle(*map(Path, sys.argv[1:]))
