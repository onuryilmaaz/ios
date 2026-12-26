#!/usr/bin/env python3
"""Öğren ses eşlemesini düzeltir (yinelenebilir). gen-diyanet-elifba.py extract ve import-learn-quran.ts sonrasında çalıştır.

1. Kelime sesi: quran.com `audio_url` durak işaretini de saydığı için bazı ayetlerde bir ya da birkaç dosya ileri kayar.
   Doğru dosya her zaman kelimenin sırasıdır: learnwords/SSS_AAA_KKK.mp3.
2. Karşılaştırma dersleri: Diyanet'in tek kaydı harfin bütün biçimlerini art arda okur. Her karo, o biçimi tek okuyan
   temel dersin kaydına bağlanır (aynı ses paketi).
3. "Harflerin şekilleri" ve "Pekiştirme": kayıt kelimeyi değil harflerin adlarını okur; ders başına açıklama konur.
Sonra katalogdaki sha256/size güncellenir ve dosyalar sunucu tohumuna ve Android'e kopyalanır.
"""
import hashlib, json, os, shutil

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../.."))
RES = os.path.join(ROOT, "ios/Salah/Resources")
SEED = os.path.join(ROOT, "Node-Ts/src/modules/learn/seed/content")
ANDROID = os.path.join(ROOT, "android/app/src/main/assets/data")
BASE = ("fetha", "fethanin-uzatilmasi", "fetha-tenvin", "kesra", "kesranin-uzatilmasi", "kesranin-tenvini",
        "damme", "dammenin-uzatilmasi", "dammenin-tenvini")
SPELLED = {
    "tr": "Bu derste kelimeler harf harf okunur: ses, kelimedeki harflerin adlarını sırayla söyler.",
    "en": "In this lesson words are spelled out: the audio says the names of the letters in order.",
    "ar": "في هذا الدرس تُقرأ الكلمات حرفًا حرفًا: يذكر الصوت أسماء الحروف بالترتيب.",
    "de": "In dieser Lektion werden die Wörter buchstabiert: Der Ton nennt die Namen der Buchstaben der Reihe nach.",
    "fr": "Dans cette leçon, les mots sont épelés : l'audio donne le nom des lettres dans l'ordre.",
    "id": "Di pelajaran ini kata dieja huruf demi huruf: audio menyebut nama huruf secara berurutan.",
    "ur": "اس سبق میں الفاظ حرف بہ حرف پڑھے جاتے ہیں: آواز حروف کے نام ترتیب سے بتاتی ہے۔",
    "ru": "В этом уроке слова читаются по буквам: в записи по порядку звучат названия букв.",
    "es": "En esta lección las palabras se deletrean: el audio dice los nombres de las letras en orden.",
    "it": "In questa lezione le parole vengono compitate: l'audio pronuncia i nomi delle lettere in ordine.",
    "ms": "Dalam pelajaran ini perkataan dieja huruf demi huruf: audio menyebut nama huruf mengikut urutan.",
    "bn": "এই পাঠে শব্দগুলো অক্ষর ধরে পড়া হয়: অডিওতে অক্ষরগুলোর নাম পরপর বলা হয়।",
    "hi": "इस पाठ में शब्द अक्षर-अक्षर पढ़े जाते हैं: ऑडियो अक्षरों के नाम क्रम से बताता है।",
    "th": "บทเรียนนี้อ่านคำทีละตัวอักษร: เสียงจะบอกชื่อตัวอักษรตามลำดับ",
}


def norm(s):
    return s.replace("ـ", "").replace("ء", "ا").replace(" ", "")


def tiles(lesson):
    return [t for g in lesson["groups"] for r in g["rows"] for t in r["tiles"] if t.get("ar") and t.get("sound")]


def fix_words(data):
    n = 0
    for key, words in data["verses"].items():
        s, a = map(int, key.split(":"))
        for w in words:
            path = f'learnwords/{s:03}_{a:03}_{w["position"]:03}.mp3'
            if w.get("audio") and w["audio"] != path:
                w["audio"], n = path, n + 1
    return n


def fix_elifba(data):
    lessons = [l for p in data["parts"] for c in p["chapters"] for l in c["lessons"]]
    base = {}
    for l in lessons:
        if l["key"] in BASE:
            for t in tiles(l):
                for form in t["ar"].split("-"):
                    base.setdefault(norm(form), t["sound"])
    # Yalnız karşılaştırmada geçen yazım: uzatılan "î" (kesranin-uzatilmasi ilk karo).
    base["ا۪"] = "diyanet/elifba/kesranin-uzatilmasi/kesranin-uzatilmasi/btn_1.m4a"
    n = 0
    for l in lessons:
        if l["key"] == "karsilastirma":
            # Diyanet'te kaydı eksik olan karo da (kesra: zı) temel dersten seslenir.
            for t in (t for g in l["groups"] for r in g["rows"] for t in r["tiles"] if t.get("ar") and not t.get("header")):
                if t.get("sound") != base[norm(t["ar"])]:
                    t["sound"], n = base[norm(t["ar"])], n + 1
        if l["soundBase"] in ("elifba/harfler/sekilleri", "elifba/harfler/pekistirme"):
            l["groups"][0]["preNote"] = SPELLED
    return n


def write(name, text):
    for folder in (RES, SEED, ANDROID):
        open(os.path.join(folder, name), "w", encoding="utf-8").write(text)


def main():
    info = {}
    for key, fix, end in (("learn-quran-words", fix_words, "\n"), ("diyanet-elifba", fix_elifba, "")):
        data = json.load(open(os.path.join(RES, key + ".json"), encoding="utf-8"))
        print(key, "düzeltilen ses:", fix(data))
        text = json.dumps(data, ensure_ascii=False, indent=1) + end
        write(key + ".json", text)
        raw = text.encode()
        info[key] = (hashlib.sha256(raw).hexdigest(), len(raw))
    # Katalog biçimi korunur: yalnız eski sha/size yazısı değişir.
    path = os.path.join(RES, "learn-catalog.json")
    text = open(path, encoding="utf-8").read()
    for key, (sha, size) in info.items():
        old = json.loads(text)["content"][key]
        text = text.replace(old["sha256"], sha)
        at = text.index(f'"{key}"')
        text = text[:at] + text[at:].replace(str(old["size"]), str(size), 1)
        now = json.loads(text)["content"][key]
        assert (now["sha256"], now["size"]) == (sha, size), key
    open(path, "w", encoding="utf-8").write(text)
    shutil.copy(path, os.path.join(ANDROID, "learn-catalog.json"))


if __name__ == "__main__":
    main()
