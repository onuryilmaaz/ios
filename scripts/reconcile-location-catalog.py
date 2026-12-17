#!/usr/bin/env python3
"""Reconcile the native catalogs with İmsakiyem v1/v2 and the administrative district list.

Inputs: all v2 district pages (1.json … N.json), v1 district responses for provinces
with new IDs, and cities.csv/districts.csv from the CC0 e-İçişleri dataset mirror.
The catalog preserves existing IDs, including previously shipped aliases.
"""
import argparse
import csv
import json
import re
import unicodedata
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Shared/mobile/src/constants"


def load(path):
    return json.loads(path.read_text())


def key(value):
    value = unicodedata.normalize("NFD", value.replace("ı", "i").replace("İ", "I"))
    return "".join(char for char in value.upper() if char.isalnum())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ["v2", "v1", "cities", "districts"]:
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()

    first = load(args.v2 / "1.json")["meta"]["pagination"]
    official = {}
    for page in range(1, first["pages"] + 1):
        payload = load(args.v2 / f"{page}.json")
        assert payload["meta"]["pagination"]["page"] == page
        for row in payload["data"]:
            assert row["district_id"] not in official
            official[row["district_id"]] = row
    assert len(official) == first["total"]

    tr_path = OUT / "all-districts.json"
    text = tr_path.read_text()
    catalog = json.loads(text)
    states = load(OUT / "states.json")["data"]
    state_by_name = {key(s["name"]): s["_id"] for s in states}
    rows = {d["_id"]: d for d in catalog["districts"]}
    by_name = {(d["state_id"], key(d["name"])): d for d in rows.values()}
    centers = {s["_id"]: by_name[(s["_id"], key(s["name"]))]["_id"] for s in states}
    spelling = {
        ("4", "DOGUBAYAZIT"): "Doğubeyazıt",
        ("59", "MARMARAEREGLISI"): "M.Ereğlisi",
        ("67", "EREGLI"): "Karadeniz Ereğli",
    }

    additions = defaultdict(list)
    replacements = {}
    trusted = 0
    legacy_by_state = {}
    for district_id, row in official.items():
        if row["country"]["id"] != "2" or district_id in rows:
            continue
        state_id = row["state"]["id"]
        if state_id not in legacy_by_state:
            legacy_by_state[state_id] = {d["_id"]: d for d in load(args.v1 / f"{state_id}.json")["data"]}
        legacy = legacy_by_state[state_id][district_id]
        match = re.fullmatch(r"/tr-TR/(\d+)(?:/[^/]*)?/?", legacy["url"])
        if not match:
            raise ValueError(f"Unexpected timetable URL for {district_id}: {legacy['url']}")
        source = match[1]
        assert source in rows and rows[source]["state_id"] == state_id
        name = legacy["name"].strip()
        existing = by_name.get((state_id, key(name)))
        if existing and "prayer_time_id" not in existing:
            continue
        if existing:
            if existing["prayer_time_id"] != source:
                replacements[existing["_id"]] = existing | {"prayer_time_id": source}
            continue
        extra = dict(_id=district_id, name=name, name_en=row["names"].get("en") or name,
                     state_id=state_id, country_id="2", prayer_time_id=source)
        additions[state_id].append(extra)
        by_name[(state_id, key(name))] = extra
        trusted += 1

    with args.cities.open(newline="") as f:
        cities = {r["id"]: state_by_name[key(r["name"])] for r in csv.DictReader(f)}
    renamed = 0
    administrative_districts = []
    qualified_names = {
        (row["state_id"], key(re.sub(r"\s*\([A-ZÇĞİÖŞÜ]\)$", "", row["name"]))): row
        for row in rows.values()
        if re.search(r"\([A-ZÇĞİÖŞÜ]\)$", row["name"])
    }
    with args.districts.open(newline="") as f:
        for row in csv.DictReader(f):
            state_id = cities[row["city_id"]]
            name = row["name"].strip()
            k = key(name)
            administrative_districts.append((state_id, k))
            if (state_id, k) in by_name or k == "MERKEZ":
                continue
            known = spelling.get((row["city_id"], k))
            existing = by_name.get((state_id, key(known))) if known else qualified_names.get((state_id, k))
            if existing is None:
                raise ValueError(f"No verified timetable for {row['city_id']} / {name}")
            replacements[existing["_id"]] = existing | {"name": name}
            by_name[(state_id, k)] = existing
            renamed += 1

    # Keep the provider snapshot and formatting, changing only the app's flat list.
    flat_at = text.index('\n  "districts": [')
    for old_id, replacement in replacements.items():
        base = json.dumps(rows[old_id], indent=2, ensure_ascii=False)
        target = json.dumps(replacement, indent=2, ensure_ascii=False)
        indent = lambda obj: "\n".join("    " + line for line in obj.splitlines())
        text = text[:flat_at] + text[flat_at:].replace(indent(base), indent(target), 1)
    for state_id, extra in additions.items():
        marker = '    {\n      "_id": "' + centers[state_id] + '"'
        pos = text.index(marker, flat_at)
        block = "".join("\n".join("    " + s for s in json.dumps(row, ensure_ascii=False, indent=2).splitlines()) + ",\n" for row in extra)
        text = text[:pos] + block + text[pos:]
    text = re.sub(r'("totalDistricts":\s*)\d+', lambda m: m[1] + str(len(rows) + trusted), text, count=1)
    final = json.loads(text)["districts"]
    assert len({row["_id"] for row in final}) == len(rows) + trusted
    final_names = {(d["state_id"], key(d["name"])) for d in final}
    for state_id, name in administrative_districts:
        assert (state_id, name) in final_names or (name == "MERKEZ" and state_id in centers)

    world = load(OUT / "world-locations.json")
    foreign_ids = {r["district_id"] for r in official.values() if r["country"]["id"] not in {"2", "1216"}}
    existing_ids = {r["_id"] for r in world["districts"]}
    if foreign_ids != existing_ids:
        print(f"Foreign catalog delta: +{len(foreign_ids - existing_ids)}, -{len(existing_ids - foreign_ids)}; review before release")
        raise SystemExit(1)
    country_by_state = {s["_id"]: s["country_id"] for s in world["states"]}
    assert set(country_by_state.values()) == {c["id"] for c in world["countries"]}
    aliases = {}
    for row in world["districts"]:
        source = official[row["_id"]]
        source_state_id = (source.get("state") or {}).get("id")
        assert source_state_id is None or row["state_id"] == source_state_id
        assert country_by_state[row["state_id"]] == source["country"]["id"]
        locale_names = source["names"]
        seen = {key(row["name"])}
        values = []
        for lang in ["tr", "en", "local", "ar"]:
            value = locale_names.get(lang, "").strip()
            k = key(value)
            if k and k not in seen:
                values.append(value)
                seen.add(k)
        if values:
            aliases[row["_id"]] = values
    encoded = ",\n".join(f'  {json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}' for k, v in sorted(aliases.items()))
    tr_path.write_text(text)
    (OUT / "world-location-aliases.json").write_text("{\n" + encoded + "\n}\n")
    print(f"Turkey: {trusted} provider aliases, {renamed} administrative names normalized, {len(final)} entries covering {len(cities)} provinces and {len(administrative_districts)} administrative districts.")
    print(f"Abroad: {len(world['countries'])} countries/territories, {len(existing_ids)} matched cities, {len(aliases)} with aliases.")


if __name__ == "__main__":
    main()
