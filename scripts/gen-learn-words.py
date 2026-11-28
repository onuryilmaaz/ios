#!/usr/bin/env python3
"""Kur'an Öğren / Kelimeler verisi -> ios/Salah/Resources/learn-words.json

Kaynaklar (scratchpad-learn/kaynak/ altında, depoya girmez):
  maqam/data/MAQAM Dataset.csv   CAMeL-Lab MAQAM (CC BY 4.0): lemma (lex), kök (root), kelime sırası
  qcom-cache/{1..114}.json       quran.com API v4 önbelleği (yoksa indirilir, istek arası bekleme)

Her konum {"s","a","w"}: w = quran.com kelime sırası (1'den, ayet sonu işareti hariç).
MAQAM kelimesi ile quran.com kelimesinin harekesiz yazımı eşleşmeyen konumlar kullanılmaz.

Çalıştır: python3 ios/scripts/gen-learn-words.py
"""
import collections
import csv
import json
import os
import sys
import time
import unicodedata
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "scratchpad-learn", "kaynak")
CACHE = os.path.join(SRC, "qcom-cache")
OUT = os.path.join(ROOT, "ios", "Salah", "Resources", "learn-words.json")

PRAYER_SURAHS = [1, 103, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114]
FREQUENT_N = 300
EXAMPLES = 3


def fetch_chapter(ch):
    path = os.path.join(CACHE, f"{ch}.json")
    if os.path.exists(path):
        return json.load(open(path, encoding="utf-8"))
    os.makedirs(CACHE, exist_ok=True)
    out, page = [], 1
    while page:
        url = (f"https://api.quran.com/api/v4/verses/by_chapter/{ch}?words=true"
               f"&word_fields=text_uthmani,text_imlaei&per_page=50&page={page}")
        for attempt in range(6):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": "salah-learn-data"})
                data = json.load(urllib.request.urlopen(req, timeout=40))
                break
            except Exception as e:  # noqa: BLE001
                print("retry", ch, page, e, file=sys.stderr)
                time.sleep(3 * (attempt + 1))
        else:
            sys.exit(f"quran.com {ch} indirilemedi")
        for v in data["verses"]:
            out.append({"key": v["verse_key"], "words": [
                {"pos": w["position"], "type": w["char_type_name"],
                 "uth": w["text_uthmani"], "imla": w.get("text_imlaei", "")} for w in v["words"]]})
        page = data["pagination"].get("next_page")
        time.sleep(0.4)
    json.dump(out, open(path, "w", encoding="utf-8"), ensure_ascii=False)
    return out


def norm(t):
    """Harekesiz, durak işaretsiz, harf çeşitleri birleştirilmiş yazım."""
    t = "".join(c for c in unicodedata.normalize("NFD", t) if unicodedata.category(c)[0] == "L")
    for a, b in (("ٱ", "ا"), ("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ى", "ا"), ("ة", "ه"),
                 ("ؤ", "و"), ("ئ", "ي"), ("ء", "")):
        t = t.replace(a, b)
    return t


def main():
    quran = {}
    for ch in range(1, 115):
        for v in fetch_chapter(ch):
            quran[v["key"]] = [w for w in v["words"] if w["type"] == "word"]

    maqam = collections.defaultdict(list)
    with open(os.path.join(SRC, "maqam", "data", "MAQAM Dataset.csv"), encoding="utf-8") as f:
        for r in csv.DictReader(f):
            maqam[f"{r['surah_index']}:{r['verse_index']}"].append(r)

    # Doğrulama: aynı ayette aynı sıradaki kelimenin harekesiz yazımı eşleşmeli.
    verified = {}  # (key, w) -> maqam satırı
    total = bad_count = bad_words = 0
    for key, qw in quran.items():
        mw = maqam[key]
        total += len(mw)
        if len(qw) != len(mw):
            bad_count += 1
            continue
        for i, (q, m) in enumerate(zip(qw, mw), 1):
            if norm(q["imla"]) == norm(m["tanzil_imlaay"]):
                verified[(key, i)] = m
            else:
                bad_words += 1
    print(f"MAQAM kelime: {total}; doğrulanan: {len(verified)}; "
          f"eşleşmeyen: {bad_words}; kelime sayısı farklı ayet: {bad_count}")

    def root_of(m):
        return None if m["root"] in ("NTWS", "", "0") else m["root"]

    # --- prayer ---
    verses = []
    for s in PRAYER_SURAHS:
        verses += [(s, a) for a in range(1, 300) if f"{s}:{a}" in quran]
    verses.append((2, 255))
    groups, skipped = [], 0
    for gid, s_list in (("fatiha", [1]), *[(f"s{s}", [s]) for s in PRAYER_SURAHS[1:]], ("ayat_kursi", [2])):
        words = []
        ayahs = []
        for (s, a) in verses:
            if s not in s_list or (s == 2 and a != 255):
                continue
            ayahs.append({"s": s, "a": a})
            for w in range(1, len(quran[f"{s}:{a}"]) + 1):
                m = verified.get((f"{s}:{a}", w))
                if not m:
                    skipped += 1
                    continue
                words.append({"s": s, "a": a, "w": w, "lemma": m["lex"], "root": root_of(m), "pos": m["pos"]})
        groups.append({"id": gid, "ayahs": ayahs, "words": words})

    # --- frequent ---
    cnt = collections.Counter((m["lex"], m["root"]) for key in maqam for m in maqam[key])
    pos_c = collections.defaultdict(collections.Counter)
    occ = collections.defaultdict(list)
    for (key, w), m in verified.items():
        occ[(m["lex"], m["root"])].append((len(quran[key]), *map(int, key.split(":")), w))
    for key in maqam:
        for m in maqam[key]:
            pos_c[(m["lex"], m["root"])][m["pos"]] += 1
    all_tokens = sum(cnt.values())
    ranked = sorted(cnt.items(), key=lambda kv: (-kv[1], kv[0][0], kv[0][1]))
    frequent, cum = [], 0
    for rank, ((lex, root), c) in enumerate(ranked[:FREQUENT_N], 1):
        cum += c
        picks, seen = [], set()
        for (_n, s, a, w) in sorted(occ[(lex, root)]):
            if (s, a) in seen:
                continue
            seen.add((s, a))
            picks.append({"s": s, "a": a, "w": w})
            if len(picks) == EXAMPLES:
                break
        if len(picks) < EXAMPLES:
            sys.exit(f"{lex}: yeterli doğrulanmış örnek yok")
        frequent.append({
            "rank": rank, "lemma": lex, "root": None if root == "NTWS" else root,
            "pos": pos_c[(lex, root)].most_common(1)[0][0], "count": c,
            "cumPercent": round(100 * cum / all_tokens, 2), "examples": picks})

    def cover(n):
        return round(100 * sum(c for _, c in ranked[:n]) / all_tokens, 2)

    data = {
        "version": 1,
        "meta": {
            "totalWords": all_tokens,
            "distinctLemmas": len(cnt),
            "coverage": {"top50": cover(50), "top125": cover(125), "top300": cover(300)},
            "note": ("Lemma = MAQAM 'lex' (gövde). Önek ve ekler (prc*/enc*: ve, fe, bi, li, el- ve zamir ekleri) "
                     "ayrı lemma sayılmaz, kelimeyle birlikte gövdenin sayısına yazılır. Kök yoksa (edat, "
                     "zamir vb.) root null. Anlam veride yok: quran.com kelime meali çalışırken çekilir."),
            "verification": {"mismatchedWords": bad_words, "versesWithDifferentWordCount": bad_count},
        },
        "prayer": groups,
        "frequent": frequent,
    }
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
        f.write("\n")
    pw = sum(len(g["words"]) for g in groups)
    print(f"prayer: {pw} kelime ({skipped} atlandı), frequent: {len(frequent)}")
    print("kapsama:", data["meta"]["coverage"], "tekil lemma:", len(cnt))


if __name__ == "__main__":
    main()
