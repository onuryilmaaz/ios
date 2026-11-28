#!/usr/bin/env python3
"""Elif-Ba kursunun ders verisini üretir: ios/Salah/Resources/elifba.json (Android'e scripts/sync-shared.sh kopyalar).

Harf, şekil ve hece öğeleri burada kuralla üretilir; kelimeler quran.com kelime verisinden (imlaei yazım, kelime sesi)
alınır, okunuşları elle yazılmıştır. Okunuşlar: `tr` Türkçe okunuş (â î û uzatma, ' ayn), `en` Latin okunuş
(tr dışındaki bütün dillerde bu gösterilir; Arapça sesi esastır). Harf adları 14 dilde (LANGS) kendi yazımıyla.
Ses gereken öğelere `audio` (elifba/<öğe-id>.m4a) eklenir; kayıt listesi store/kayit/elifba-kayit-listesi.csv de üretilir.
İçerik yayından önce bir hocaya kontrol ettirilmeli.

  python3 ios/scripts/gen-elifba.py
"""
import csv
import json
import os
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Salah", "Resources", "elifba.json")
CSV_OUT = os.path.join(os.path.dirname(ROOT), "store", "kayit", "elifba-kayit-listesi.csv")
LANGS = ["tr", "en", "ar", "de", "fr", "id", "ur", "ru", "es", "it", "ms", "bn", "hi", "th"]

FATHA, KASRA, DAMMA, SUKUN, SHADDA = "َ", "ِ", "ُ", "ْ", "ّ"
FATHATAN, KASRATAN, DAMMATAN = "ً", "ٍ", "ٌ"
TATWEEL = "ـ"

# id, harf, adlar (tr, en, ar, de), bitişir mi, Türkçe ünsüz, Türkçe üstün sesi, kalın mı, Latin ünsüz
LETTERS = [
    ("elif", "ا", ("Elif", "Alif", "ألف", "Alif"), False, "", "e", False, ""),
    ("be", "ب", ("Be", "Ba", "باء", "Ba"), True, "b", "e", False, "b"),
    ("te", "ت", ("Te", "Ta", "تاء", "Ta"), True, "t", "e", False, "t"),
    ("se", "ث", ("Se", "Tha", "ثاء", "Tha"), True, "s", "e", False, "th"),
    ("cim", "ج", ("Cim", "Jim", "جيم", "Dschim"), True, "c", "e", False, "j"),
    ("ha", "ح", ("Ha", "Ḥa", "حاء", "Ḥa"), True, "h", "a", False, "ḥ"),
    ("hi", "خ", ("Hı", "Kha", "خاء", "Cha"), True, "h", "a", True, "kh"),
    ("dal", "د", ("Dal", "Dal", "دال", "Dal"), False, "d", "e", False, "d"),
    ("zel", "ذ", ("Zel", "Dhal", "ذال", "Dhal"), False, "z", "e", False, "dh"),
    ("ra", "ر", ("Ra", "Ra", "راء", "Ra"), False, "r", "a", False, "r"),
    ("ze", "ز", ("Ze", "Zay", "زاي", "Zay"), False, "z", "e", False, "z"),
    ("sin", "س", ("Sin", "Sin", "سين", "Sin"), True, "s", "e", False, "s"),
    ("shin", "ش", ("Şın", "Shin", "شين", "Schin"), True, "ş", "e", False, "sh"),
    ("sad", "ص", ("Sad", "Ṣad", "صاد", "Ṣad"), True, "s", "a", True, "ṣ"),
    ("dad", "ض", ("Dad", "Ḍad", "ضاد", "Ḍad"), True, "d", "a", True, "ḍ"),
    ("ti", "ط", ("Tı", "Ṭa", "طاء", "Ṭa"), True, "t", "a", True, "ṭ"),
    ("zi", "ظ", ("Zı", "Ẓa", "ظاء", "Ẓa"), True, "z", "a", True, "ẓ"),
    ("ayn", "ع", ("Ayn", "ʿAyn", "عين", "ʿAyn"), True, "'", "a", False, "ʿ"),
    ("gayn", "غ", ("Gayn", "Ghayn", "غين", "Ghain"), True, "ğ", "a", True, "gh"),
    ("fe", "ف", ("Fe", "Fa", "فاء", "Fa"), True, "f", "e", False, "f"),
    ("kaf", "ق", ("Kaf", "Qaf", "قاف", "Qaf"), True, "k", "a", True, "q"),
    ("kef", "ك", ("Kef", "Kaf", "كاف", "Kaf"), True, "k", "e", False, "k"),
    ("lam", "ل", ("Lam", "Lam", "لام", "Lam"), True, "l", "e", False, "l"),
    ("mim", "م", ("Mim", "Mim", "ميم", "Mim"), True, "m", "e", False, "m"),
    ("nun", "ن", ("Nun", "Nun", "نون", "Nun"), True, "n", "e", False, "n"),
    ("vav", "و", ("Vav", "Waw", "واو", "Waw"), False, "v", "e", False, "w"),
    ("he", "ه", ("He", "Ha", "هاء", "Ha"), True, "h", "e", False, "h"),
    ("ye", "ي", ("Ye", "Ya", "ياء", "Ya"), True, "y", "e", False, "y"),
]
L = {row[0]: row for row in LETTERS}

# Harf adları: tr en ar de yukarıdaki tuple'da; öbür 10 dil burada (LETTERS sırasıyla, 28 ad).
# Aynı sesi paylaşan harfler (ح/ه, ت/ط vb.) dil içinde birbirinden ayırt edilebilir yazılır (sınav seçenekleri için).
NAMES_EXTRA = {
    "fr": "Alif Ba Ta Tha Jim Ḥa Kha Dal Dhal Ra Zay Sin Chin Ṣad Ḍad Ṭa Ẓa ʿAyn Ghayn Fa Qaf Kaf Lam Mim Nun Waw Ha Ya",
    "id": "Alif Ba Ta Tsa Jim Ḥa Kha Dal Dzal Ra Zai Sin Syin Shad Dhad Tha Zha ʿAin Ghain Fa Qaf Kaf Lam Mim Nun Wau Ha Ya",
    "ur": "الف|بے|تے|ثے|جیم|بڑی حے|خے|دال|ذال|رے|زے|سین|شین|صاد|ضاد|طوئے|ظوئے|عین|غین|فے|قاف|کاف|لام|میم|نون|واؤ|چھوٹی ہے|یے",
    "ru": "Алиф|Ба|Та|Са|Джим|Ҳа|Кха|Даль|Заль|Ра|Зайн|Син|Шин|Сад|Дад|Тоа|Зоа|Айн|Гайн|Фа|Къаф|Каф|Лям|Мим|Нун|Вав|Ха|Йа",
    "es": "Alif Ba Ta Tha Yim Ḥa Ja Dal Zal Ra Zay Sin Shin Ṣad Ḍad Ṭa Ẓa ʿAin Gain Fa Qaf Kaf Lam Mim Nun Waw Ha Ya",
    "it": "Alif Ba Ta Tha Gim Ḥa Kha Dal Dhal Ra Zay Sin Shin Ṣad Ḍad Ṭa Ẓa ʿAyn Ghayn Fa Qaf Kaf Lam Mim Nun Waw Ha Ya",
    "ms": "Alif Ba Ta Tha Jim Ḥa Kha Dal Zal Ra Zai Sin Syin Ṣad Ḍad Ṭa Ẓa ʿAin Ghain Fa Qaf Kaf Lam Mim Nun Wau Ha Ya",
    "bn": "আলিফ|বা|তা|ছা|জীম|বড় হা|খা|দাল|যাল|রা|যা|সীন|শীন|ছোয়াদ|দোয়াদ|তোয়া|জোয়া|আইন|গাইন|ফা|ক্বাফ|কাফ|লাম|মীম|নূন|ওয়াও|হা|ইয়া",
    "hi": "अलिफ़|बा|ता|सा|जीम|हा|ख़ा|दाल|ज़ाल|रा|ज़ा|सीन|शीन|साद|ज़ाद|तोए|ज़ोए|ऐन|ग़ैन|फ़ा|क़ाफ़|काफ़|लाम|मीम|नून|वाव|हे|या",
    "th": "อลิฟ|บา|ตา|ษา|ญีม|หา|คอ|ดาล|ซาล|รอ|ซาย|สีน|ชีน|ซอด|ดอด|ตอ|ซอ|อัยน์|ฆอยน์|ฟา|ก็อฟ|กาฟ|ลาม|มีม|นูน|วาว|ฮา|ยา",
}
NAMES_EXTRA = {k: (v.split("|") if "|" in v else v.split(" ")) for k, v in NAMES_EXTRA.items()}
for _k, _v in NAMES_EXTRA.items():
    assert len(_v) == len(LETTERS), _k
    assert len(set(_v)) == len(_v), f"{_k}: aynı harf adı iki kez"

items = {}


def names(lid):
    tr, en, ar, de = L[lid][2]
    out = {"tr": tr, "en": en, "ar": ar, "de": de}
    idx = [row[0] for row in LETTERS].index(lid)
    for lang, lst in NAMES_EXTRA.items():
        out[lang] = lst[idx]
    return out


# Mahreç (sesin çıktığı yer): grup ve boğazdan dudaklara 0-1 arası konum. Sadeleştirilmiş; hoca kontrolü gerekir.
MAKHRAJ = {
    "elif": ("cavity", 0.5), "he": ("deepThroat", 0.04), "ayn": ("midThroat", 0.14), "ha": ("midThroat", 0.17),
    "gayn": ("nearThroat", 0.27), "hi": ("nearThroat", 0.3), "kaf": ("tongueBack", 0.4), "kef": ("tongueBack", 0.45),
    "cim": ("tongueMiddle", 0.52), "shin": ("tongueMiddle", 0.55), "ye": ("tongueMiddle", 0.58), "dad": ("tongueSide", 0.62),
    "lam": ("tongueSide", 0.67), "nun": ("tongueTip", 0.71), "ra": ("tongueTip", 0.73), "ti": ("tongueTip", 0.77),
    "dal": ("tongueTip", 0.78), "te": ("tongueTip", 0.79), "sad": ("tongueTipTeeth", 0.82), "ze": ("tongueTipTeeth", 0.83),
    "sin": ("tongueTipTeeth", 0.84), "zi": ("tongueTipEdge", 0.87), "zel": ("tongueTipEdge", 0.88), "se": ("tongueTipEdge", 0.89),
    "fe": ("lipTeeth", 0.93), "be": ("lips", 0.97), "mim": ("lips", 0.97), "vav": ("lips", 0.98),
}

# Harfin geçtiği örnek Kur'an kelimesi (sesli): (sure:ayet.kelime, Türkçe, Latin)
EXAMPLES = {
    "elif": ("109:4.2", "enâ", "anā"), "be": ("100:4.2", "bihî", "bihi"), "te": ("105:1.2", "tera", "tara"),
    "se": ("102:4.1", "summe", "thumma"), "cim": ("104:2.2", "ceme'a", "jamaʿa"), "ha": ("111:5.3", "hablun", "ḥablun"),
    "hi": ("113:2.4", "halaka", "khalaqa"), "dal": ("109:6.4", "dîni", "dīni"), "zel": ("90:15.2", "zâ", "dhā"),
    "ra": ("106:3.2", "rabbe", "rabba"), "ze": ("94:2.3", "vizrake", "wizraka"), "sin": ("102:3.2", "sevfe", "sawfa"),
    "shin": ("113:2.2", "şerri", "sharri"), "sad": ("89:22.4", "saffen", "ṣaffan"), "dad": ("100:1.2", "dabhan", "ḍabḥan"),
    "ti": ("105:3.3", "tayran", "ṭayran"), "zi": ("94:3.3", "zahrake", "ẓahraka"), "ayn": ("102:5.4", "'ilme", "ʿilma"),
    "gayn": ("1:7.5", "ğayri", "ghayri"), "fe": ("97:1.3", "fî", "fī"), "kaf": ("112:1.1", "kul", "qul"),
    "kef": ("97:4.8", "kulli", "kulli"), "lam": ("96:19.2", "lâ", "lā"), "mim": ("96:5.3", "mâ", "mā"),
    "nun": ("96:6.2", "inne", "inna"), "vav": ("102:5.2", "lev", "law"), "he": ("107:5.2", "hum", "hum"),
    "ye": ("111:1.2", "yedâ", "yadā"),
}


def audio(key):
    """Hoca kaydı: elifba/<öğe-id>.m4a (WAV teslim, uygulamaya m4a/AAC)."""
    return f"elifba/{key}.m4a"


def letter_item(lid):
    _, c, _, joins, *_ = L[lid]
    forms = [c, c + TATWEEL, TATWEEL + c + TATWEEL, TATWEEL + c] if joins else [c, c, TATWEEL + c, TATWEEL + c]
    key = f"l.{lid}"
    group, point = MAKHRAJ[lid]
    items[key] = {"ar": c, "r": names(lid), "letter": lid, "forms": forms, "makhraj": group, "point": point,
                  "example": word(*EXAMPLES[lid]), "audio": audio(key)}
    return key


def form_items(lid):
    _, c, _, joins, *_ = L[lid]
    out = []
    shapes = [("i", c + TATWEEL), ("m", TATWEEL + c + TATWEEL), ("f", TATWEEL + c)] if joins else [("f", TATWEEL + c)]
    for pos, text in shapes:
        key = f"f.{lid}.{pos}"
        items[key] = {"ar": text, "r": names(lid), "letter": lid, "audio": audio(f"l.{lid}")}  # harfin adı kaydı
        out.append(key)
    return out


def vowels(lid):
    """Türkçe: üstün/esre/ötre sesleri (kalın harfte esre ı)."""
    _, _, _, _, _, v, thick, _ = L[lid]
    return {"a": v, "i": "ı" if thick else "i", "u": "u"}


def syllable(lid, mark):
    _, c, _, _, tc, _, _, ec = L[lid]
    if lid == "elif":
        text = {"a": "أَ", "i": "إِ", "u": "أُ"}[mark]
    else:
        text = c + {"a": FATHA, "i": KASRA, "u": DAMMA}[mark]
    key = f"s.{lid}.{mark}"
    items[key] = {"ar": text, "r": {"tr": tc + vowels(lid)[mark], "en": ec + mark}, "audio": audio(key)}
    return key


ELIF_MARK = {"a": "أَ", "i": "إِ", "u": "أُ"}


def sukun(lid, mark):
    """Elif + harekeli + cezmli harf: أَبْ eb."""
    _, c, _, _, tc, _, _, ec = L[lid]
    v = vowels(lid)[mark]
    key = f"c.{lid}.{mark}"
    items[key] = {"ar": ELIF_MARK[mark] + c + SUKUN, "r": {"tr": v + tc, "en": mark + ec}, "audio": audio(key)}
    return key


def shadda(lid, mark):
    """Üstünlü elif + şeddeli harf: أَبَّ ebbe."""
    _, c, _, _, tc, _, _, ec = L[lid]
    vs = vowels(lid)
    key = f"d.{lid}.{mark}"
    items[key] = {"ar": "أَ" + c + SHADDA + {"a": FATHA, "i": KASRA, "u": DAMMA}[mark],
                  "r": {"tr": vs["a"] + tc + tc + vs[mark], "en": "a" + ec + ec + mark}, "audio": audio(key)}
    return key


def tanwin(lid, mark):
    _, c, _, _, tc, _, _, ec = L[lid]
    text = c + {"a": FATHATAN + "ا", "i": KASRATAN, "u": DAMMATAN}[mark]
    key = f"t.{lid}.{mark}"
    items[key] = {"ar": text, "r": {"tr": tc + vowels(lid)[mark] + "n", "en": ec + mark + "n"}, "audio": audio(key)}
    return key


def madd(lid, mark):
    _, c, _, _, tc, _, _, ec = L[lid]
    text = c + {"a": FATHA + "ا", "i": KASRA + "ي", "u": DAMMA + "و"}[mark]
    long_tr = {"a": "â", "e": "â", "i": "î", "ı": "î", "u": "û"}
    long_en = {"a": "ā", "i": "ī", "u": "ū"}
    key = f"m.{lid}.{mark}"
    items[key] = {"ar": text, "r": {"tr": tc + long_tr[vowels(lid)[mark]], "en": ec + long_en[mark]}, "audio": audio(key)}
    return key


# Kelimeler: (sure:ayet.kelime, Türkçe okunuş, Latin okunuş)
WORDS = {
    "harakatWords": [
        ("96:1.5", "halaka", "khalaqa"), ("96:12.2", "emera", "amara"), ("111:2.6", "kesebe", "kasaba"),
        ("113:5.5", "hasede", "ḥasada"), ("113:3.5", "vekabe", "waqaba"), ("105:1.4", "fe'ale", "faʿala"),
        ("114:2.1", "meliki", "maliki"), ("112:1.2", "huve", "huwa"), ("105:1.2", "tera", "tara"),
        ("97:5.2", "hiye", "hiya"), ("109:6.3", "veliye", "waliya"),
    ],
    "sukunWords": [
        ("112:1.1", "kul", "qul"), ("112:3.1", "lem", "lam"), ("96:2.3", "min", "min"), ("112:3.2", "yelid", "yalid"),
        ("105:1.1", "elem", "alam"), ("96:5.5", "ya'lem", "yaʿlam"), ("109:6.1", "lekum", "lakum"), ("107:5.2", "hum", "hum"),
        ("105:1.3", "keyfe", "kayfa"), ("96:12.1", "ev", "aw"), ("1:5.2", "na'budu", "naʿbudu"), ("105:2.2", "yec'al", "yajʿal"),
    ],
    "shaddaWords": [
        ("1:2.3", "rabbi", "rabbi"), ("96:6.2", "inne", "inna"), ("96:4.2", "'alleme", "ʿallama"), ("113:2.2", "şerri", "sharri"),
        ("111:1.1", "tebbet", "tabbat"), ("96:1.3", "rabbike", "rabbika"), ("111:1.5", "vetebbe", "watabba"),
        ("97:4.8", "kulli", "kulli"), ("110:3.1", "fesebbih", "fasabbiḥ"), ("96:13.3", "kezzebe", "kadhdhaba"),
    ],
    "tanwinWords": [
        ("112:1.4", "ehadun", "aḥadun"), ("96:2.4", "'alakın", "ʿalaqin"), ("111:1.4", "lehebin", "lahabin"),
        ("111:5.3", "hablun", "ḥablun"), ("96:10.1", "'abden", "ʿabdan"), ("97:3.3", "hayrun", "khayrun"),
        ("112:4.4", "kufuven", "kufuwan"), ("105:3.3", "tayran", "ṭayran"), ("97:4.9", "emrin", "amrin"), ("97:3.6", "şehrin", "shahrin"),
    ],
    "maddWords": [
        ("96:5.3", "mâ", "mā"), ("96:19.2", "lâ", "lā"), ("97:1.3", "fî", "fī"), ("96:11.3", "kâne", "kāna"),
        ("109:6.4", "dîni", "dīni"), ("110:1.1", "izâ", "idhā"), ("109:4.2", "enâ", "anā"), ("1:4.1", "mâliki", "māliki"),
        ("111:1.3", "ebî", "abī"), ("111:1.2", "yedâ", "yadā"), ("97:4.4", "fîhâ", "fīhā"), ("114:5.4", "sudûri", "ṣudūri"),
        ("113:1.2", "e'ûzu", "aʿūdhu"), ("107:5.5", "sâhûne", "sāhūna"),
    ],
    "reading1": [
        ("112:1.1", "kul", "qul"), ("112:1.2", "huve", "huwa"), ("112:2.1", "Allâhu", "Allāhu"), ("112:1.4", "ehadun", "aḥadun"),
        ("112:3.2", "yelid", "yalid"), ("112:3.3", "velem", "walam"), ("112:3.4", "yûled", "yūlad"), ("112:4.4", "kufuven", "kufuwan"),
    ],
    "reading2": [
        ("1:1.1", "bismi", "bismi"), ("1:2.1", "elhamdu", "al-ḥamdu"), ("1:2.2", "lillâhi", "lillāhi"), ("1:2.3", "rabbi", "rabbi"),
        ("1:4.1", "mâliki", "māliki"), ("1:4.2", "yevmi", "yawmi"), ("1:5.1", "iyyâke", "iyyāka"), ("1:5.2", "na'budu", "naʿbudu"),
        ("1:5.4", "neste'înu", "nastaʿīnu"), ("1:7.1", "sırâta", "ṣirāṭa"), ("1:7.4", "'aleyhim", "ʿalayhim"),
        ("1:7.5", "ğayri", "ghayri"), ("1:7.8", "velâ", "walā"),
    ],
    "reading3": [
        ("113:1.2", "e'ûzu", "aʿūdhu"), ("113:1.3", "birabbi", "birabbi"), ("113:2.2", "şerri", "sharri"), ("113:2.4", "halaka", "khalaqa"),
        ("113:3.3", "ğâsikın", "ghāsiqin"), ("113:3.4", "izâ", "idhā"), ("113:3.5", "vekabe", "waqaba"), ("113:5.3", "hâsidin", "ḥāsidin"),
        ("114:2.1", "meliki", "maliki"), ("114:5.4", "sudûri", "ṣudūri"), ("114:5.2", "yuvesvisu", "yuwaswisu"), ("114:6.1", "mine", "mina"),
    ],
}

_chapters = {}


def chapter(n):
    if n not in _chapters:
        url = f"https://api.quran.com/api/v4/verses/by_chapter/{n}?words=true&word_fields=text_imlaei&per_page=300"
        req = urllib.request.Request(url, headers={"User-Agent": "salah-gen"})
        with urllib.request.urlopen(req) as r:
            _chapters[n] = json.load(r)["verses"]
    return _chapters[n]


def word(ref, tr, en):
    verse_key, pos = ref.split(".")
    surah = int(verse_key.split(":")[0])
    verse = next(v for v in chapter(surah) if v["verse_key"] == verse_key)
    w = next(w for w in verse["words"] if w["position"] == int(pos))
    key = f"w.{ref}"
    items[key] = {"ar": w["text_imlaei"].strip(), "r": {"tr": tr, "en": en}, "audio": w["audio_url"], "ref": verse_key}
    return key


MARKS = ["a", "i", "u"]
ALL = [row[0] for row in LETTERS]
NO_ELIF = [x for x in ALL if x != "elif"]
NO_ELIF_AYN = [x for x in NO_ELIF if x != "ayn"]

LETTER_GROUPS = [
    ["elif", "be", "te", "se"], ["cim", "ha", "hi"], ["dal", "zel", "ra", "ze"], ["sin", "shin", "sad", "dad"],
    ["ti", "zi", "ayn", "gayn"], ["fe", "kaf", "kef", "lam"], ["mim", "nun", "vav", "he", "ye"],
]
FORM_GROUPS = [
    ["be", "te", "se", "nun", "ye"], ["cim", "ha", "hi", "ayn", "gayn"], ["sin", "shin", "sad", "dad", "ti", "zi"],
    ["fe", "kaf", "kef", "lam", "mim", "he"], ["elif", "dal", "zel", "ra", "ze", "vav"],
]


def lesson(id, kind, item_keys, tip=None, example=None, intro=None, count=10, build=False):
    out = {"id": id, "kind": kind, "items": item_keys, "count": count}
    if tip:
        out["tip"] = tip
    if example:
        out["example"] = example
    if intro:
        out["intro"] = intro
    if build:
        out["build"] = True
    return out


units = []

lessons = []
for i, group in enumerate(LETTER_GROUPS, 1):
    keys = [letter_item(x) for x in group]
    lessons.append(lesson(f"letters{i}", "letters", keys, tip=f"letters{i}", intro=keys, count=min(12, 2 * len(keys) + 2)))
lessons.append(lesson("lettersReview", "letters", [f"l.{x}" for x in ALL], tip="lettersReview", count=12))
units.append({"id": "letters", "lessons": lessons})

lessons = []
for i, group in enumerate(FORM_GROUPS, 1):
    keys = [k for x in group for k in form_items(x)]
    lessons.append(lesson(f"forms{i}", "forms", keys, tip=f"forms{i}", intro=[f"l.{x}" for x in group]))
units.append({"id": "forms", "lessons": lessons})

units.append({"id": "harakat", "lessons": [
    lesson("fatha", "syllables", [syllable(x, "a") for x in ALL], tip="fatha", example="بَ تَ ثَ"),
    lesson("kasra", "syllables", [syllable(x, "i") for x in ALL], tip="kasra", example="بِ تِ ثِ"),
    lesson("damma", "syllables", [syllable(x, "u") for x in ALL], tip="damma", example="بُ تُ ثُ"),
    lesson("heavy", "syllables", [f"s.{x}.{m}" for x in ALL for m in MARKS], tip="heavy", example="خَ صَ ضَ طَ ظَ غَ قَ", count=12),
    lesson("harakatWords", "words", [word(*w) for w in WORDS["harakatWords"]], tip="harakatWords"),
]})
units.append({"id": "sukun", "lessons": [
    lesson("sukun", "syllables", [sukun(x, m) for x in NO_ELIF_AYN for m in MARKS], tip="sukun", example="أَبْ إِبْ أُبْ"),
    lesson("sukunWords", "words", [word(*w) for w in WORDS["sukunWords"]], tip="sukunWords"),
]})
units.append({"id": "shadda", "lessons": [
    lesson("shadda", "syllables", [shadda(x, m) for x in NO_ELIF_AYN for m in MARKS], tip="shadda", example="أَبَّ أَبِّ أَبُّ"),
    lesson("shaddaWords", "words", [word(*w) for w in WORDS["shaddaWords"]], tip="shaddaWords"),
]})
units.append({"id": "tanwin", "lessons": [
    lesson("tanwin", "syllables", [tanwin(x, m) for x in NO_ELIF for m in MARKS], tip="tanwin", example="بًا بٍ بٌ"),
    lesson("tanwinWords", "words", [word(*w) for w in WORDS["tanwinWords"]], tip="tanwinWords"),
]})
units.append({"id": "madd", "lessons": [
    lesson("madd", "syllables", [madd(x, m) for x in NO_ELIF for m in MARKS], tip="madd", example="بَا بِي بُو"),
    lesson("maddWords", "words", [word(*w) for w in WORDS["maddWords"]], tip="maddWords"),
]})
units.append({"id": "reading", "lessons": [
    lesson(f"reading{i}", "words", [word(*w) for w in WORDS[f"reading{i}"]], tip=f"reading{i}", build=True, count=12)
    for i in (1, 2, 3)
]})

letters = [{"id": row[0], "c": row[1], "joins": row[3]} for row in LETTERS]
meta = {"langs": LANGS, "readingLangs": ["tr", "en"], "readingFallback": "en"}
data = {"version": 2, "meta": meta, "letters": letters, "units": units, "items": dict(sorted(items.items()))}
with open(OUT, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    f.write("\n")

# Kayıt listesi: ders sırasıyla, her kayıt gereken öğe bir kez (ilk geçtiği ders). Kelimeler (w.*) quran.com sesidir,
# şekiller (f.*) harf adı kaydını kullanır; ikisi de listede yok.
TYPES = {"l": "harf", "s": "hece", "c": "cezm", "d": "sedde", "t": "tenvin", "m": "med"}
MARK_TR = {"a": "üstün", "i": "esre", "u": "ötre"}
HEAVY = {"hi", "sad", "dad", "ti", "zi", "gayn", "kaf"}


def note(key, lid, mark):
    kind = key[0]
    t = L[lid][2][0]
    thick = " Kalın (tefhim) harf: dolgun oku." if lid in HEAVY else ""
    if kind == "l":
        extra = " Elif harf olarak adıyla okunur (hemze değil)." if lid == "elif" else ""
        return (f"Harfin ADI okunur: {t}. Harfin SESİ ayrı klip değil: s.{lid}.a (üstünlü hece) kaydı kullanılır." + extra + thick).strip()
    if kind == "s":
        if lid == "elif":
            return f"Hemzeli elif, {MARK_TR[mark]}: tek kısa hece, kısa ünlü (1 hareke)."
        return f"Harf + {MARK_TR[mark]}: tek kısa hece, 1 hareke.{thick}"
    if kind == "c":
        return f"Harekeli elif + {t} cezmli: tek nefeste iki harf, ünsüz sakin ve kısa kesilir.{thick}"
    if kind == "d":
        return f"Üstünlü elif + şeddeli {t}: şeddeli harf iki kez okunur, kısa duraksama (yaklaşık 2 hareke), tek nefes.{thick}"
    if kind == "t":
        if mark == "a":
            return f"İki üstün (fethatan) + elif: sonda n sesi, elif okunmaz (uzatma yok).{thick}"
        return f"{'İki esre' if mark == 'i' else 'İki ötre'}: sonda n sesi.{thick}"
    if kind == "m":
        return f"Harf + {MARK_TR[mark]} + uzatma harfi: tam 2 hareke uzat, fazla çekme.{thick}"
    return ""


seen = set()
rows = []
for u in units:
    for les in u["lessons"]:
        for key in les["items"]:
            if key in seen or key[0] not in TYPES or key.startswith("w.") or key.startswith("f."):
                continue
            seen.add(key)
            it = items[key]
            parts = key.split(".")
            lid = parts[1]
            mark = parts[2] if len(parts) > 2 else None
            rows.append([len(rows) + 1, f"{key}.wav", it["ar"], it["r"]["tr"] if key[0] != "l" else L[lid][2][0],
                         it["r"]["en"] if key[0] != "l" else L[lid][2][1], les["id"], TYPES[key[0]], note(key, lid, mark)])
os.makedirs(os.path.dirname(CSV_OUT), exist_ok=True)
with open(CSV_OUT, "w", encoding="utf-8", newline="") as f:
    w = csv.writer(f)
    w.writerow(["sira", "dosya_adi", "arapca", "turkce_okunus", "latin_okunus", "ders", "tur", "not"])
    w.writerows(rows)
recorded = {k for k, v in items.items() if "audio" in v and not k.startswith("w.")}
missing = [k for k in items if not k.startswith("w.") and "audio" not in items[k]]
assert not missing, missing
assert len(rows) == len([k for k in recorded if not k.startswith("f.")]), (len(rows), len(recorded))
print(f"{OUT}: {sum(len(u['lessons']) for u in units)} ders, {len(items)} öğe")
print(f"{CSV_OUT}: {len(rows)} kayıt")
