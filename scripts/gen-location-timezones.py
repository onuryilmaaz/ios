#!/usr/bin/env python3
"""Seçilen yerin saat dilimi tablosu: Shared/mobile/src/constants/location-timezones.json.

Girdi: world-locations.json (Diyanet ülke/eyalet/ilçe) + /usr/share/zoneinfo/zone.tab.
Çıktı (iOS ve Android ortak sözleşme):
  turkey    Türkiye iç listesinin zone'u
  countries Diyanet ülke kimliği -> ana (başkent) zone
  states    Diyanet eyalet kimliği -> zone (ABD/Kanada gibi çok dilimli ülkelerin eyaletleri)
  multi     Diyanet ülke kimliği -> [{zone, lat, lon}] (ülkede birden çok farklı UTC farkı varsa;
            koordinata en yakın zone seçilir)
Harici paket gerekmez. Kullanım: python3 scripts/gen-location-timezones.py
"""
import datetime
import json
import os
import zoneinfo

HERE = os.path.dirname(os.path.abspath(__file__))
CONST = os.path.join(HERE, "..", "Shared", "mobile", "src", "constants")
ZONE_TAB = "/usr/share/zoneinfo/zone.tab"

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

    out = {"turkey": "Europe/Istanbul", "countries": countries, "states": states, "multi": multi}
    path = os.path.join(CONST, "location-timezones.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")
    print(f"{len(countries)} ülke, {len(states)} eyalet, {len(multi)} çok dilimli ülke -> {os.path.relpath(path)}")


if __name__ == "__main__":
    main()
