#!/usr/bin/env python3
"""Seçilen yerin saat dilimi tablosu: Shared/mobile/src/constants/location-timezones.json.

Girdi: world-locations.json (Diyanet ülke/eyalet/ilçe) + /usr/share/zoneinfo/zone.tab + GeoNames cities500.zip
(CC BY 4.0, https://www.geonames.org; şehir adı -> saat dilimi. Yol verilmezse indirilir).
Çıktı (iOS ve Android ortak sözleşme):
  turkey    Türkiye iç listesinin zone'u
  countries Diyanet ülke kimliği -> ana (başkent) zone
  states    Diyanet eyalet kimliği -> zone (ABD/Kanada gibi çok dilimli ülkelerin eyaletleri)
  districts Diyanet ilçe kimliği -> zone: "multi" ülkelerin BÜTÜN ilçeleri; ABD/Kanada'da yalnız eyaletinden farklı
            olanlar (El Paso, Pensacola...). En önce buna bakılır.
  multi     Diyanet ülke kimliği -> [{zone, lat, lon}] (ülkede birden çok farklı UTC farkı varsa;
            tabloda olmayan ilçede koordinata en yakın zone tahmin edilir; sınırlarda yanılır, ör. Kazan)
Bir ilçe eşleşmezse betik hata verir: DISTRICTS'e elle ekleyin.
Harici paket gerekmez. Kullanım: python3 scripts/gen-location-timezones.py [cities500.zip]
"""
import collections
import datetime
import io
import json
import os
import re
import sys
import unicodedata
import urllib.request
import zipfile
import zoneinfo

HERE = os.path.dirname(os.path.abspath(__file__))
CONST = os.path.join(HERE, "..", "Shared", "mobile", "src", "constants")
ZONE_TAB = "/usr/share/zoneinfo/zone.tab"
GEONAMES = "https://download.geonames.org/export/dump/cities500.zip"

# Çok dilimli ülkelerde ana zone (başkent ya da en kalabalık dilim); zone.tab'ın ilk satırı değil.
CAPITAL = {
    "RU": "Europe/Moscow", "BR": "America/Sao_Paulo", "AU": "Australia/Sydney", "KZ": "Asia/Almaty",
    "ID": "Asia/Jakarta", "MX": "America/Mexico_City", "CL": "America/Santiago", "ES": "Europe/Madrid",
    "PT": "Europe/Lisbon", "EC": "America/Guayaquil", "CD": "Africa/Kinshasa", "MN": "Asia/Ulaanbaatar",
    "NZ": "Pacific/Auckland", "PG": "Pacific/Port_Moresby", "FM": "Pacific/Pohnpei", "GL": "America/Nuuk",
    "US": "America/New_York", "CA": "America/Toronto", "UA": "Europe/Kyiv", "AR": "America/Argentina/Buenos_Aires",
    "CN": "Asia/Shanghai", "FR": "Europe/Paris", "GB": "Europe/London", "NL": "Europe/Amsterdam",
    "DK": "Europe/Copenhagen", "NO": "Europe/Oslo", "SE": "Europe/Stockholm", "MY": "Asia/Kuala_Lumpur",
    "UZ": "Asia/Tashkent", "PS": "Asia/Gaza", "MH": "Pacific/Majuro", "KI": "Pacific/Tarawa",
    "CY": "Asia/Nicosia", "XK": "Europe/Belgrade", "AC": "Atlantic/St_Helena", "FI": "Europe/Helsinki", "IT": "Europe/Rome", "DE": "Europe/Berlin",
    "ZA": "Africa/Johannesburg", "TZ": "Africa/Dar_es_Salaam", "TL": "Asia/Dili",
}
# ISO kodu olmayan Diyanet kayıtları (Diyanet ülke adı -> zone).
SPECIAL_NAMES = {
    "Kuzey Kıbrıs": "Asia/Nicosia",
    "Ukrayna-Kırım": "Europe/Simferopol",
    "Çeçenistan": "Europe/Moscow",
    "Kudüs": "Asia/Jerusalem",
}
# Çok dilimli ülkelerin eyaletleri: Diyanet eyalet adı -> zone (bölünmüş eyalette çoğunluk zone'u).
US_STATES = {
    "Alabama": "America/Chicago", "Alaska": "America/Anchorage", "Arizona": "America/Phoenix",
    "Arkansas": "America/Chicago", "California": "America/Los_Angeles", "Colorado": "America/Denver",
    "Connecticut": "America/New_York", "D.C": "America/New_York", "Delaware": "America/New_York",
    "Florida": "America/New_York", "Georgia": "America/New_York", "Havai Adalari": "Pacific/Honolulu",
    "Idaho": "America/Boise", "Illinois": "America/Chicago", "Indiana": "America/Indiana/Indianapolis",
    "Iowa": "America/Chicago", "Kansas": "America/Chicago", "Kentucky": "America/New_York",
    "Louisiana": "America/Chicago", "Maine": "America/New_York", "Maryland": "America/New_York",
    "Massachusetts": "America/New_York", "Michigan": "America/Detroit", "Minnesota": "America/Chicago",
    "Mississippi": "America/Chicago", "Missouri": "America/Chicago", "Montana": "America/Denver",
    "Nebraska": "America/Chicago", "Nevada": "America/Los_Angeles", "New Hampshire": "America/New_York",
    "New Jersey": "America/New_York", "New Mexico": "America/Denver", "New York": "America/New_York",
    "North Carolina": "America/New_York", "North Dakota": "America/Chicago", "Ohio": "America/New_York",
    "Oklahoma": "America/Chicago", "Oregon": "America/Los_Angeles", "Pennsylvania": "America/New_York",
    "Rhode Island": "America/New_York", "South Carolina": "America/New_York", "South Dakota": "America/Chicago",
    "Tennessee": "America/Chicago", "Texas": "America/Chicago", "Utah": "America/Denver",
    "Vermont": "America/New_York", "Virginia": "America/New_York", "Washington": "America/Los_Angeles",
    "West Virginia": "America/New_York", "Wisconsin": "America/Chicago", "Wyoming": "America/Denver",
}
CA_STATES = {
    "Alberta": "America/Edmonton", "British Colombia": "America/Vancouver", "Manitoba": "America/Winnipeg",
    "N.A.L.": "America/St_Johns", "New Brunswick": "America/Halifax", "Northwest Territories": "America/Edmonton",
    "Nova Scotia": "America/Halifax", "Nunavut": "America/Iqaluit", "Ontorio": "America/Toronto",
    "P.E.I.": "America/Halifax", "Quebec": "America/Toronto", "Saskatchewan": "America/Regina",
}
STATE_TABLES = {"US": US_STATES, "CA": CA_STATES}
# Eyalet tablosu olan ülkeler "multi"ye girmez (eyalet tablosu yeter).
NO_MULTI = set(STATE_TABLES) | {"UA"}  # Kırım ayrı Diyanet kaydı (Europe/Simferopol)

# Diyanet eyalet adı -> GeoNames admin1 kodu (ABD/Kanada ilçeleri yalnız kendi eyaletinde aranır).
ADMIN1 = {
    "Alabama": "AL", "Alaska": "AK", "Arizona": "AZ", "Arkansas": "AR", "California": "CA", "Colorado": "CO",
    "Connecticut": "CT", "D.C": "DC", "Delaware": "DE", "Florida": "FL", "Georgia": "GA", "Havai Adalari": "HI",
    "Idaho": "ID", "Illinois": "IL", "Indiana": "IN", "Iowa": "IA", "Kansas": "KS", "Kentucky": "KY",
    "Louisiana": "LA", "Maine": "ME", "Maryland": "MD", "Massachusetts": "MA", "Michigan": "MI", "Minnesota": "MN",
    "Mississippi": "MS", "Missouri": "MO", "Montana": "MT", "Nebraska": "NE", "Nevada": "NV", "New Hampshire": "NH",
    "New Jersey": "NJ", "New Mexico": "NM", "New York": "NY", "North Carolina": "NC", "North Dakota": "ND",
    "Ohio": "OH", "Oklahoma": "OK", "Oregon": "OR", "Pennsylvania": "PA", "Rhode Island": "RI",
    "South Carolina": "SC", "South Dakota": "SD", "Tennessee": "TN", "Texas": "TX", "Utah": "UT", "Vermont": "VT",
    "Virginia": "VA", "Washington": "WA", "West Virginia": "WV", "Wisconsin": "WI", "Wyoming": "WY",
    "Alberta": "01", "British Colombia": "02", "Manitoba": "03", "New Brunswick": "04", "N.A.L.": "05",
    "Nova Scotia": "07", "Ontorio": "08", "P.E.I.": "09", "Quebec": "10", "Saskatchewan": "11",
    "Northwest Territories": "13", "Nunavut": "14",
}
# Eski Android saat dilimi verisinde bulunmayabilecek yeni kimlikler -> bugün aynı saati kullanan eski kimlik.
OLD_ANDROID = {"America/Ciudad_Juarez": "America/Denver", "America/Coyhaique": "America/Punta_Arenas"}
# Ülkenin tamamı tek resmi saatte: Diyanet Çin'in batısını da Pekin saatiyle (UTC+8) verir.
SINGLE = {"CN": "Asia/Shanghai"}
# GeoNames'te adı bulunmayan ya da aynı adlı başka yerle karışan ilçeler: zone -> Diyanet ilçe kimlikleri.
DISTRICTS = {
    "Europe/Madrid": "14225 14227 17821",  # Alcala De Henr., Santiago De Co., Gibraltar
    "Europe/Lisbon": "15892",  # Caminha
    "America/Mexico_City": "15366 15392 15397 15448 15449",
    "Australia/Darwin": "22185 11417 11313 11314 11315 11324 11325",
    "Australia/Adelaide": "11257 11273 11307 11308 11378 11385",
    "Australia/Perth": "11265 11350 11341 11348",
    "Australia/Brisbane": "11303 11226 11256 11261 11284 11290 11297",
    "Australia/Sydney": "11404 11402 11407 11406",
    "Australia/Melbourne": "11336 11391 11254",
    "Australia/Hobart": "11384 11330 11237 11328",
    "Asia/Hovd": "15477 15480 15481 15536 15487 15489 15490 15491 15495 15516 15518 33413 15483 15514 15519 15485 "
                 "15517 15486 15492",
    "Asia/Ulaanbaatar": "20130 15503 15525 15511 15527 15520 22186 22187 33349 15529 15497 15499 15505 15507 15524",
    "Asia/Jakarta": "12766",
    "America/Sao_Paulo": "12194 12201 12081 12202 12082 12182",
    "America/Maceio": "12039 12136 12138 12113",
    "Africa/Kinshasa": "12657 12661",  # Brazzaville, Pointe Noire (Kongo; Diyanet burada listeler)
    "Africa/Lubumbashi": "12668",
    "Pacific/Port_Moresby": "15808 15812",
    "Pacific/Auckland": "16621 16637",
    "America/Santiago": "16203",
    "Europe/Moscow": "15990 16181 16131 16015 16136 15997 15960 15961 16115 16025 33354 16004 16164 16116",
    "Asia/Yekaterinburg": "20038 16160 16035 16049 16036",
    "Asia/Krasnoyarsk": "16709",
    "Asia/Yakutsk": "20037",  # Amur
}


def norm(name):
    name = unicodedata.normalize("NFKD", re.sub(r"\(.*?\)", "", name))
    return re.sub(r"[^a-z]", "", "".join(c for c in name if not unicodedata.combining(c)).lower())


def load_cities():
    """(ülke, ad) -> [(asıl ad mı, nüfus, admin1, zone)], en iyi eşleşme başta."""
    if len(sys.argv) > 1:
        raw = open(sys.argv[1], "rb").read()
    else:
        raw = urllib.request.urlopen(GEONAMES, timeout=60).read()
    index = collections.defaultdict(list)
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        for line in io.TextIOWrapper(z.open("cities500.txt"), encoding="utf-8"):
            f = line.rstrip("\n").split("\t")
            main_names = {norm(f[1]), norm(f[2])}
            for n in (main_names | {norm(a) for a in f[3].split(",")}) - {""}:
                index[f[8], n].append((n in main_names, int(f[14]), f[10], f[17]))
    for v in index.values():
        v.sort(reverse=True)
    return index


def iso6709(s):
    """+4230+00131 / +404251-0740023 -> (derece, derece)."""
    i = max(s.rfind("+"), s.rfind("-"))
    lat, lon = s[:i], s[i:]

    def part(v, deg_digits):
        sign = -1 if v[0] == "-" else 1
        v = v[1:]
        d = int(v[:deg_digits])
        m = int(v[deg_digits:deg_digits + 2])
        sec = int(v[deg_digits + 2:deg_digits + 4]) if len(v) > deg_digits + 2 else 0
        return sign * (d + m / 60 + sec / 3600)

    return round(part(lat, 2), 3), round(part(lon, 3), 3)


def offsets(zone):
    tz = zoneinfo.ZoneInfo(zone)
    return tuple(tz.utcoffset(datetime.datetime(2026, m, 15, 12)) for m in (1, 7))


def main():
    world = json.load(open(os.path.join(CONST, "world-locations.json"), encoding="utf-8"))
    by_iso = {}
    for line in open(ZONE_TAB, encoding="utf-8"):
        if line.startswith("#") or not line.strip():
            continue
        cc, coord, zone = line.rstrip("\n").split("\t")[:3]
        lat, lon = iso6709(coord)
        by_iso.setdefault(cc, []).append({"zone": zone, "lat": lat, "lon": lon})

    countries, multi, states = {}, {}, {}
    for c in world["countries"]:
        iso = c.get("iso") or c.get("geo")
        zone = None
        if c.get("iso") is None and c["name"] in SPECIAL_NAMES:
            zone = SPECIAL_NAMES[c["name"]]
        elif iso in CAPITAL:
            zone = CAPITAL[iso]
        elif iso in by_iso:
            zone = by_iso[iso][0]["zone"]
        if zone is None:
            print("zone yok:", c)
            continue
        zoneinfo.ZoneInfo(zone)
        countries[c["id"]] = zone
        zones = by_iso.get(iso, []) if c.get("iso") else []
        if len({offsets(z["zone"]) for z in zones}) > 1 and iso not in NO_MULTI:
            multi[c["id"]] = zones

    iso_by_id = {c["id"]: c.get("iso") for c in world["countries"]}
    for s in world["states"]:
        table = STATE_TABLES.get(iso_by_id.get(s["country_id"]))
        if table is None:
            continue
        if s["name"] not in table:
            print("eyalet tabloda yok:", s)
            continue
        zoneinfo.ZoneInfo(table[s["name"]])
        states[s["_id"]] = table[s["name"]]

    # İlçeler: çok dilimli ülkede hepsi, eyalet tablolu ülkede yalnız eyaletinden farklı olanlar.
    cities = load_cities()
    manual = {i: zone for zone, ids in DISTRICTS.items() for i in ids.split()}
    state_by_id = {s["_id"]: s for s in world["states"]}
    districts, missing = {}, []
    for d in world["districts"]:
        state = state_by_id[d["state_id"]]
        cid, iso = state["country_id"], iso_by_id.get(state["country_id"])
        state_zone = states.get(state["_id"])
        if cid not in multi and state_zone is None:
            continue
        hits = cities.get((iso, norm(d["name"])), [])
        if state_zone is not None:
            hits = [h for h in hits if h[2] == ADMIN1[state["name"]]]
        zone = manual.pop(d["_id"], None) or SINGLE.get(iso) or (hits[0][3] if hits else None)
        zone = OLD_ANDROID.get(zone, zone)
        if zone is None:
            if state_zone is None:
                missing.append((iso, d["_id"], d["name"]))
            continue
        if state_zone is None or offsets(zone) != offsets(state_zone):
            zoneinfo.ZoneInfo(zone)
            districts[d["_id"]] = zone
    if missing or manual:
        sys.exit(f"DISTRICTS düzeltilmeli. Eşleşmeyen: {missing} Artık olmayan: {manual}")

    out = {"turkey": "Europe/Istanbul", "countries": countries, "states": states, "districts": districts, "multi": multi}
    path = os.path.join(CONST, "location-timezones.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")
    print(f"{len(countries)} ülke, {len(states)} eyalet, {len(districts)} ilçe, {len(multi)} çok dilimli ülke -> {os.path.relpath(path)}")


if __name__ == "__main__":
    main()
