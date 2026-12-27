"""Record missing Turkish prayer narration clips with the same ElevenLabs voice and settings.
The API key is read from ELEVENLABS_KEY_FILE and never printed. Run pack-prayer-voice.py afterwards.
"""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import urllib.request

root = Path(__file__).resolve().parents[2]
out = root / "scratchpad-learn/audio/prayer-voice"
key = Path(os.environ["ELEVENLABS_KEY_FILE"]).expanduser().read_text().strip()
guides = json.loads((root / "ios/Salah/Resources/learn-prayer-tr.json").read_text())
texts = {s[k] for g in guides for s in g["steps"] for k in ("narration", "alternateNarration") if k in s}
for text in sorted(texts):
    target = out / ("muhammet-yolcu-" + hashlib.sha256(text.encode()).hexdigest()[:16] + ".mp3")
    if target.exists():
        continue
    body = json.dumps(dict(text=text, model_id="eleven_multilingual_v2",
                           voice_settings=dict(stability=.5, similarity_boost=.75, style=0, use_speaker_boost=True, speed=.95)))
    request = urllib.request.Request(
        "https://api.elevenlabs.io/v1/text-to-speech/n5PHgpDCSLDd8lzlFmbt?output_format=mp3_44100_128",
        body.encode(), {"xi-api-key": key, "Content-Type": "application/json"})
    raw = out / (target.stem + ".raw")
    raw.write_bytes(urllib.request.urlopen(request, timeout=60).read())
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", raw, "-af", "loudnorm=I=-17.5:TP=-2.5:LRA=7",
                    "-ar", "44100", "-ac", "1", "-b:a", "128k", "-f", "mp3", target], check=True)
    raw.unlink()
    print(target.name, text[:60], flush=True)
