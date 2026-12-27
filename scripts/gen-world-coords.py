#!/usr/bin/env python3
"""Yurtdışı Diyanet ilçelerinin koordinatı: Shared/mobile/src/constants/world-location-coords.json.

Şehir adı eşleşmeyince konuma en yakın ilçe bununla bulunur. Girdi: world-locations.json, world-location-aliases.json
ve GeoNames cities500.zip (CC BY 4.0, https://www.geonames.org; yol verilmezse indirilir).
Çıktı: {ilçe kimliği: [enlem, boylam]} (2 ondalık, ~1 km). Adı bulunmayan ya da ülkede aynı adlı, birbirinden uzak
ve nüfusu yakın yerlerle karışan ilçe YAZILMAZ: yanlış koordinat, eksik koordinattan kötüdür.
Kullanım: python3 scripts/gen-world-coords.py [cities500.zip]
"""
import collections
import importlib.util
import io
import json
import math
import os
import re
import sys
import unicodedata
import urllib.request
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("tz", os.path.join(HERE, "gen-location-timezones.py"))
tz = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tz)

# Aynı adlı yerler bu mesafeden yakınsa aynı şehir sayılır (km).
SAME_PLACE_KM = 25
# Uzak adaşlardan seçilen yerin nüfusu en az bu kat büyük olmalı.
DOMINANT = 8


def norm(name):
    name = unicodedata.normalize("NFKD", re.sub(r"\(.*?\)", "", name)).lower()
    return "".join(c for c in name if c.isalpha())


def km(a, b):
    r = math.pi / 180
    h = math.sin((b[0] - a[0]) * r / 2) ** 2 + math.cos(a[0] * r) * math.cos(b[0] * r) * math.sin((b[1] - a[1]) * r / 2) ** 2
    return 12742 * math.asin(math.sqrt(h))


def load_cities():
    raw = open(sys.argv[1], "rb").read() if len(sys.argv) > 1 else urllib.request.urlopen(tz.GEONAMES, timeout=60).read()
    index = collections.defaultdict(dict)
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        for line in io.TextIOWrapper(z.open("cities500.txt"), encoding="utf-8"):
            f = line.rstrip("\n").split("\t")
            main = {norm(f[1]), norm(f[2])}
            for n in (main | {norm(a) for a in f[3].split(",")}) - {""}:
                index[f[8], n][f[0]] = (n in main, int(f[14]), f[10], (float(f[4]), float(f[5])), f[17])
    return index


def pick(hits, strict):
    """Tek yer ya da açık ara büyük olan; karışıyorsa None. Önce asıl adı tutanlar. `strict`: uzak adaşı olan hiç alınmaz."""
    for group in ([h for h in hits if h[0]], hits):
        if not group:
            continue
        group = sorted(group, key=lambda h: -h[1])
        best = group[0]
        rivals = [h for h in group[1:] if km(best[3], h[3]) > SAME_PLACE_KM]
        if not rivals or not strict and best[1] >= DOMINANT * max(1, rivals[0][1]):
            return best[3]
    return None


def main():
    world = json.load(open(os.path.join(tz.CONST, "world-locations.json"), encoding="utf-8"))
    aliases = json.load(open(os.path.join(tz.CONST, "world-location-aliases.json"), encoding="utf-8"))
    zones = json.load(open(os.path.join(tz.CONST, "location-timezones.json"), encoding="utf-8"))
    cities = load_cities()
    iso = {c["id"]: c.get("geo") or c.get("iso") for c in world["countries"]}
    states = {s["_id"]: s for s in world["states"]}
    out, missing = {}, collections.Counter()
    for d in world["districts"]:
        state = states[d["state_id"]]
        cc = iso[state["country_id"]]
        zone = zones["districts"].get(d["_id"]) or zones["states"].get(state["_id"]) or zones["countries"].get(state["country_id"])
        point = None
        for name in [d["name"]] + aliases.get(d["_id"], []):
            hits = list(cities.get((cc, norm(name)), {}).values())
            if state["name"] in tz.ADMIN1:
                hits = [h for h in hits if h[2] == tz.ADMIN1[state["name"]]]
            # Saat dilimi tutmayan adaş elenir.
            hits = [h for h in hits if zone and tz.offsets(tz.OLD_ANDROID.get(h[4], h[4])) == tz.offsets(zone)]
            # "Neudorf (Germersheim)" gibi ayırıcı adlar ve Çin (Latin yazımı çok adaş üretir).
            point = pick(hits, strict="(" in d["name"] or cc == "CN")
            if point:
                break
        if point:
            out[d["_id"]] = [round(point[0], 2), round(point[1], 2)]
        else:
            missing[cc] += 1
    path = os.path.join(tz.CONST, "world-location-coords.json")
    with open(path, "w", encoding="utf-8") as f:
        f.write("{\n" + ",\n".join(f'"{k}":{json.dumps(v, separators=(",", ":"))}' for k, v in sorted(out.items())) + "\n}\n")
    print(f"{len(out)}/{len(world['districts'])} ilçe; eksik: {missing.most_common(25)}")


if __name__ == "__main__":
    main()
