#!/bin/sh
# Publish only the versioned narration archive, leaving the website and other packs untouched.
set -eu
cd "$(dirname "$0")/../.."
read_pack() {
  python3 -c 'import json,sys;print(json.load(open("ios/Salah/Resources/diyanet-packs.json"))["packs"]["prayer"][sys.argv[1]])' "$1"
}
url="$(read_pack url)"
sha="$(read_pack sha256)"
name="prayer-tr-$(printf '%.12s' "$sha").zip"
test "$url" = "https://salah-app.com/packs/$name"
archive="web-salah/public/packs/$name"
printf '%s  %s\n' "$sha" "$archive" | shasum -a 256 -c -
rsync -av --progress --timeout=90 --checksum --partial-dir=.rsync-partial \
  -e 'ssh -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=3 -S ~/.ssh/salah-pack-%C' "$archive" root@80.253.246.152:/var/www/salah-app/packs/
check="$(mktemp)"
trap 'rm -f "$check"' EXIT
printf '%s\n' 'Canlıdaki ses paketi doğrulanıyor…'
curl --fail --progress-bar --max-time 120 "$url?verify=$(date +%s)" -o "$check"
printf '%s  %s\n' "$sha" "$check" | shasum -a 256 -c -
printf '%s\n' "$url"
