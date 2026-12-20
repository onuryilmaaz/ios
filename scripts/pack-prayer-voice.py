"""Build an uncompressed, reproducible archive compatible with both Learn pack stores."""
import hashlib
import json
from pathlib import Path
import zipfile

root = Path(__file__).resolve().parents[2]
resources = root / 'ios/Salah/Resources'
guides = json.loads((resources / 'learn-prayer-tr.json').read_text())
clips = sorted({step[key] for guide in guides for step in guide['steps']
                for key in ('audio', 'alternateAudio') if key in step})
target = root / 'web-salah/public/packs'
target.mkdir(parents=True, exist_ok=True)
tmp = target / 'prayer-tr.zip.part'
with zipfile.ZipFile(tmp, 'w') as archive:
    for clip in clips:
        audio = (root / 'scratchpad-learn/audio/prayer-voice' / (clip + '.mp3')).read_bytes()
        if not clip.startswith('muhammet-yolcu-') or len(audio) < 2000:
            raise ValueError(clip)
        archive.writestr(zipfile.ZipInfo(f'diyanet/prayer/{clip}.mp3'), audio)
digest = hashlib.sha256(tmp.read_bytes()).hexdigest()
name = f'prayer-tr-{digest[:12]}.zip'
tmp.replace(target / name)
manifest = resources / 'diyanet-packs.json'
data = json.loads(manifest.read_text())
data['packs']['prayer'] = dict(url='https://salah-app.com/packs/' + name,
                               size=(target / name).stat().st_size, sha256=digest, files=len(clips))
manifest.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n')
print(data['packs']['prayer'])
# Keep the bundled fallback consistent with the pack manifest, preserving catalog formatting.
catalog = resources / 'learn-catalog.json'
original = catalog.read_text()
record = json.loads(original)
record['packs']['prayer'] = data['packs']['prayer']
packs = json.dumps(record['packs'], ensure_ascii=False, sort_keys=True, indent=2, separators=(',', ' : '))
start = original.index('{', original.index('"packs" : '))
_, length = json.JSONDecoder().raw_decode(original[start:])
updated = original[:start] + packs.replace('\n', '\n  ') + original[start+length:]
assert json.loads(updated) == record
catalog.write_text(updated)
