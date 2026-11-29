#!/bin/sh
# Elif-Ba hoca kayıtlarını uygulamaya alır (iOS ve Android ortak teslim biçimi).
#
#   sh scripts/import-elifba-audio.sh <teslim-klasörü>
#
# Teslim klasöründeki <öğe-id>.wav dosyalarını store/kayit/elifba-kayit-listesi.csv ile karşılaştırır (eksik ve fazla
# listesi), her WAV'ı ffmpeg ile işler ve ios/Salah/Resources/elifba/<öğe-id>.m4a olarak yazar:
#   baş/son sessizlik kırpma (0.1 sn pay kalır), loudnorm (-16 LUFS), mono 44.1 kHz AAC 64 kbps.
# Android için: sh scripts/sync-shared.sh (m4a dosyalarını assets/elifba'ya kopyalar).
# Çıktı klasörü ELIFBA_OUT ortam değişkeniyle değiştirilebilir (deneme için).
set -eu

IN="${1:-}"
[ -n "$IN" ] && [ -d "$IN" ] || { echo "Kullanım: sh scripts/import-elifba-audio.sh <teslim-klasörü>" >&2; exit 2; }
command -v ffmpeg >/dev/null 2>&1 || { echo "ffmpeg yok (brew install ffmpeg)" >&2; exit 2; }

HERE="$(cd "$(dirname "$0")" && pwd)"
CSV="$HERE/../../store/kayit/elifba-kayit-listesi.csv"
OUT="${ELIFBA_OUT:-$HERE/../Salah/Resources/elifba}"
[ -f "$CSV" ] || { echo "Kayıt listesi yok: $CSV" >&2; exit 2; }
mkdir -p "$OUT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# Beklenen dosya adları (ikinci sütun); .wav uzantısı .m4a'ya çevrilir.
tail -n +2 "$CSV" | cut -d, -f2 | tr -d '\r' | sed 's/\.wav$//' | sort > "$TMP/expected"
( cd "$IN" && ls | grep -i '\.wav$' | sed 's/\.[wW][aA][vV]$//' | sort ) > "$TMP/given" || true

comm -23 "$TMP/expected" "$TMP/given" > "$TMP/missing"
comm -13 "$TMP/expected" "$TMP/given" > "$TMP/extra"
echo "Listede: $(wc -l < "$TMP/expected" | tr -d ' ')  Teslim: $(wc -l < "$TMP/given" | tr -d ' ')  Eksik: $(wc -l < "$TMP/missing" | tr -d ' ')  Fazla: $(wc -l < "$TMP/extra" | tr -d ' ')"
if [ -s "$TMP/missing" ]; then echo "Eksik (ilk 20):"; head -20 "$TMP/missing" | sed 's/^/  /'; fi
if [ -s "$TMP/extra" ]; then echo "Fazla (listede yok, atlanır):"; sed 's/^/  /' "$TMP/extra"; fi

# Baş ve sondaki sessizlik kırpılır (-50 dB altı), 0.1 sn pay bırakmak için kırpma eşiğinden önce/sonra 0.1 sn korunur.
FILTER='silenceremove=start_periods=1:start_duration=0.02:start_threshold=-50dB:start_silence=0.1,areverse,silenceremove=start_periods=1:start_duration=0.02:start_threshold=-50dB:start_silence=0.1,areverse,loudnorm=I=-16:TP=-1.5:LRA=11'

done_count=0
fail=0
while read -r id; do
  grep -qx "$id" "$TMP/extra" && continue
  src="$IN/$id.wav"; [ -f "$src" ] || src="$IN/$id.WAV"
  if ffmpeg -nostdin -loglevel error -y -i "$src" -af "$FILTER" -ac 1 -ar 44100 -c:a aac -b:a 64k "$OUT/$id.m4a"; then
    done_count=$((done_count + 1))
  else
    echo "Hata: $id" >&2; fail=$((fail + 1))
  fi
done < "$TMP/given"

echo "Çevrilen: $done_count  Hatalı: $fail"
echo "Çıktı: $OUT"
du -sh "$OUT" | cut -f1 | sed 's/^/Toplam boyut: /'
[ "$fail" -eq 0 ]
