#!/usr/bin/env python3
"""Kur'an Öğren Lottie animasyonları (kendi çizimimiz). Çıktı: Shared/mobile/assets/lottie/learn_<ad>.json
Android aynı dosyaları kullanır (android/scripts/sync-shared.sh kopyalar). Tasarım: .orkestra/learn-tasarim.md bölüm 4.

Yalnız iki renk rolü vardır; her dolgu/çizgi, adı tam `accent` ya da `gold` olan bir şekil grubunun içindedir:
  accent  accent-800  (iOS Accent.s800, forest 0x154a39)
  gold    gold-300    (iOS Gold.s300, 0xe6bd62)
Uygulama çalışırken keypath `**.accent.**.Color` / `**.gold.**.Color` ile Öğren tokenlarına boyar (Tezhip/Çini, gece).
Gradyan, parıltı, gölge, bulanıklık, görsel, metin yok; yalnız düz dolgu ve çizgi. 60 fps, 200x200 kare tuval.
Tek seferlik animasyonların (ders/ünite/kurs girişleri) son karesi nihai görüntüdür; döngülerde ilk ve son kare aynıdır.
"Hareketi azalt": tek seferliklerde son kare, döngülerde `still` işaretinin karesi (markers) durağan gösterilir.

Çalıştır:  python3 scripts/gen-learn-lottie.py          (üretir, sonra denetler)
           python3 scripts/gen-learn-lottie.py --check  (yalnız denetler)
"""
import json
import math
import os
import sys

W = H = 200
FR = 60
C = 100  # merkez
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Shared", "mobile", "assets", "lottie")
PREFIX = "learn_"
MAX_BYTES = 40 * 1024

# Tezhip varsayılanı: Palette.swift (AppColor.forest scales.accent[8], Gold.s300)
DEFAULTS = {"accent": 0x154A39, "gold": 0xE6BD62}


def rgb(role):
    h = DEFAULTS[role]
    return [round(((h >> 16) & 255) / 255, 4), round(((h >> 8) & 255) / 255, 4), round((h & 255) / 255, 4), 1]


# MARK: - Özellikler

def static(v):
    return {"a": 0, "k": v}


def anim(kfs, ease=True, hold=False):
    """kfs: [(kare, değer)]; değer sayı ya da liste."""
    out = []
    for n, (t, v) in enumerate(kfs):
        s = v if isinstance(v, list) else [v]
        k = {"t": t, "s": s}
        if n < len(kfs) - 1:
            d = len(s)
            if hold:
                k["h"] = 1
            elif ease:
                k["o"] = {"x": [0.42] * d, "y": [0] * d}
                k["i"] = {"x": [0.58] * d, "y": [1] * d}
            else:
                k["o"] = {"x": [0] * d, "y": [0] * d}
                k["i"] = {"x": [1] * d, "y": [1] * d}
        out.append(k)
    return {"a": 1, "k": out}


def prop(v):
    return v if isinstance(v, dict) else static(v)


def v3(x, y):
    return [x, y, 100]


# MARK: - Şekiller

def ellipse(cx, cy, w, h=None):
    return {"ty": "el", "p": static([cx, cy]), "s": static([w, w if h is None else h]), "d": 1}


def rect(cx, cy, w, h, r=0):
    return {"ty": "rc", "p": static([cx, cy]), "s": static([w, h]), "r": static(r), "d": 1}


def path(vs, ins=None, outs=None, closed=True):
    n = len(vs)
    return {"ty": "sh", "d": 1, "ks": static({
        "c": closed, "v": [[round(a, 2) for a in v] for v in vs],
        "i": [list(x) for x in (ins or [[0, 0]] * n)], "o": [list(x) for x in (outs or [[0, 0]] * n)],
    })}


def poly(points, closed=True):
    return path(points, closed=closed)


def line(x1, y1, x2, y2):
    return poly([[x1, y1], [x2, y2]], closed=False)


def octagram(cx, cy, r):
    """8 köşeli yıldız: 45 derece döndürülmüş iki kare (iOS OctagramShape). Tek grupta, düz dolguyla birleşir."""
    squares = []
    for offset in (0, 45):
        pts = [[cx + r * math.cos(math.radians(offset + 45 + k * 90)), cy + r * math.sin(math.radians(offset + 45 + k * 90))]
               for k in range(4)]
        squares.append(poly(pts))
    return squares


def fill(role, opacity=100):
    return {"ty": "fl", "nm": role, "c": static(rgb(role)), "o": prop(opacity), "r": 1}


def stroke(role, width, opacity=100):
    return {"ty": "st", "nm": role, "c": static(rgb(role)), "o": prop(opacity), "w": static(width), "lc": 2, "lj": 2, "ml": 4}


def trim(end, start=0):
    return {"ty": "tm", "s": prop(start), "e": prop(end), "o": static(0), "m": 1}


def tr():
    return {"ty": "tr", "p": static([0, 0]), "a": static([0, 0]), "s": static([100, 100]), "r": static(0), "o": static(100),
            "sk": static(0), "sa": static(0)}


def solid(role, shapes, opacity=100):
    """Düz dolgulu grup; adı rol adıdır."""
    return {"ty": "gr", "nm": role, "it": list(shapes) + [fill(role, opacity), tr()]}


def inked(role, shapes, width, opacity=100, trimmed=None):
    """Çizgili grup (isteğe bağlı trim); adı rol adıdır."""
    extra = [trim(trimmed)] if trimmed is not None else []
    return {"ty": "gr", "nm": role, "it": list(shapes) + extra + [stroke(role, width, opacity), tr()]}


# MARK: - Katman

def layer(name, shapes, op, p=(C, C), a=(C, C), s=100, r=0, o=100, mask=None):
    sv = s if isinstance(s, dict) else static([s, s, 100])
    pv = p if isinstance(p, dict) else static([p[0], p[1], 0])
    av = a if isinstance(a, dict) else static([a[0], a[1], 0])
    l = {"ddd": 0, "ty": 4, "nm": name, "sr": 1, "ao": 0, "ip": 0, "op": op, "st": 0, "bm": 0,
         "ks": {"o": prop(o), "r": prop(r), "p": pv, "a": av, "s": sv}, "shapes": shapes}
    if mask is not None:
        l["hasMask"] = True
        l["masksProperties"] = [{"inv": False, "mode": "a", "nm": "mask", "pt": mask, "o": static(100), "x": static(0)}]
    return l


def compose(name, op, layers, still=None):
    for i, l in enumerate(layers):
        l["ind"] = i + 1
    d = {"v": "5.7.4", "fr": FR, "ip": 0, "op": op, "w": W, "h": H, "nm": name, "ddd": 0, "assets": [], "layers": layers}
    if still is not None:
        d["markers"] = [{"tm": still, "cm": "still", "dr": 0}]
    return d


def pop(t0, op, over=112, dur=22, settle=8):
    """Merkezden büyüyerek belirme ölçeği: t0'da 0, taşma, 100."""
    return anim([(0, [0, 0, 100]), (t0, [0, 0, 100]), (t0 + dur, v3(over, over)), (t0 + dur + settle, v3(100, 100)), (op, v3(100, 100))])


def fade_in(t0, dur, op):
    return anim([(0, 0), (t0, 0), (t0 + dur, 100), (op, 100)])


# MARK: - Animasyonlar

def hero():
    """Yıldız yavaş döner; çevresinde 8 nokta sırayla büyüyüp söner (döngü 3 sn, ilk=son kare)."""
    op = 180
    spin = anim([(0, 0), (op, 360)], ease=False)
    star = layer("star", [solid("accent", octagram(C, C, 58)), inked("gold", octagram(C, C, 58), 3),
                          solid("gold", octagram(C, C, 24)), solid("accent", [ellipse(C, C, 14)])], op, r=spin)
    dots = []
    for i in range(8):
        a = math.radians(i * 45 - 90)
        x, y = C + 86 * math.cos(a), C + 86 * math.sin(a)
        tp = 20 + i * 18  # tepe karesi; sönüş en geç 176'da biter, ilk/son değer aynı
        ks = [(0, 30), (tp - 20, 30), (tp, 100), (tp + 30, 30), (op, 30)]
        sc = [(k, 55 if v == 30 else 100) for k, v in ks]
        dots.append(layer(f"dot{i}", [solid("gold", [ellipse(x, y, 11)])], op, p=(x, y), a=(x, y),
                          o=anim(ks), s=anim([(k, [v, v, 100]) for k, v in sc])))
    return compose("learn_hero", op, [star] + dots, still=0)


def course_elifba():
    """Elif (düz çizgi) ve be (kavis + nokta) çizilerek belirir; tek sefer, 2.5 sn."""
    op = 150
    ex = 152
    elif_l = layer("elif", [inked("accent", [line(ex, 48, ex, 148)], 11, trimmed=anim([(0, 0), (8, 0), (62, 100), (op, 100)]))], op)
    be_path = path([[30, 94], [64, 128], [104, 128], [118, 100]],
                   [[0, 0], [-18, 0], [-14, 0], [0, 14]], [[0, 20], [18, 0], [10, 0], [0, 0]], closed=False)
    be_l = layer("be", [inked("accent", [be_path], 11, trimmed=anim([(0, 0), (50, 0), (112, 100), (op, 100)]))], op)
    dot = layer("dot", [solid("gold", [ellipse(66, 158, 15)])], op, p=(66, 158), a=(66, 158), s=pop(108, op, over=125, dur=12, settle=8))
    base = layer("baseline", [inked("gold", [line(24, 176, 176, 176)], 3, opacity=90,
                                    trimmed=anim([(0, 0), (op - 40, 100), (op, 100)]))], op)
    return compose("learn_course_elifba", op, [dot, be_l, elif_l, base])


def course_tajweed():
    """Üç sıra kısa çizgi dalga gibi akar: accent, gold, accent (soluk). Döngü 2 sn."""
    op = 120
    ls = []
    rows = [(70, "accent", 100), (100, "gold", 100), (130, "accent", 55)]
    for ri, (y0, role, opac) in enumerate(rows):
        for ci in range(4):
            x = 44 + ci * 37
            ph = ci * 0.14 + ri * 0.11
            pts = []
            for t in range(0, op + 1, 10):
                pts.append((t, [x, y0 - 14 * math.sin(2 * math.pi * (t / op - ph)), 0]))
            ls.append(layer(f"w{ri}{ci}", [solid(role, [rect(x, y0, 26, 9, 4.5)], opac)], op, p=anim(pts), a=(x, y0)))
    return compose("learn_course_tajweed", op, ls, still=0)


def course_words():
    """Kartuş ortadan açılır, içinde üç satır soldan belirir; tek sefer, 2 sn."""
    op = 120
    cw, ch = 156, 108
    open_x = anim([(0, [4, 100, 100]), (6, [4, 100, 100]), (30, [106, 100, 100]), (40, [100, 100, 100]), (op, [100, 100, 100])])
    card = layer("cartouche", [solid("accent", [rect(C, C, cw, ch, 28)]),
                               inked("gold", [rect(C, C, cw - 14, ch - 14, 22)], 3)], op, s=open_x)
    caps = []
    for side in (-1, 1):
        x = C + side * (cw / 2)
        p = anim([(0, [C, C, 0]), (6, [C, C, 0]), (30, [x, C, 0]), (op, [x, C, 0])])
        caps.append(layer(f"cap{side}", [solid("gold", [ellipse(0, 0, 12)])], op, p=p, a=(0, 0),
                          o=fade_in(8, 6, op)))
    rows = []
    for i, (w, y) in enumerate([(92, 70), (76, 100), (54, 130)]):
        left = C - 46
        t0 = 42 + i * 14
        sx = anim([(0, [0, 100, 100]), (t0, [0, 100, 100]), (t0 + 16, [100, 100, 100]), (op, [100, 100, 100])])
        rows.append(layer(f"line{i}", [solid("gold", [rect(left + w / 2, y, w, 9, 4.5)])], op, p=(left, y), a=(left, y), s=sx))
    return compose("learn_course_words", op, rows + caps + [card])


def course_recite():
    """Mihrap kemeri içinde üç çubuk (ses dalgası) yükselip alçalır; döngü 2 sn."""
    op = 120
    arch = path([[48, 166], [48, 98], [100, 30], [152, 98], [152, 166]],
                [[0, 0], [0, 24], [-26, 22], [-8, -34], [0, 0]], [[0, -24], [8, -34], [26, 22], [0, 24], [0, 0]], closed=False)
    arch_l = layer("arch", [inked("accent", [arch], 8)], op)
    base = layer("sill", [inked("gold", [line(36, 166, 164, 166)], 6)], op)
    bars = []
    for i, (x, hmax, ph) in enumerate([(78, 62, 0.0), (100, 96, 0.33), (122, 72, 0.66)]):
        by = 146
        pts = []
        for t in range(0, op + 1, 10):
            k = 0.5 + 0.5 * math.sin(2 * math.pi * (t / op - ph))
            sy = 28 + 72 * k
            pts.append((t, [100, sy, 100]))
        bars.append(layer(f"bar{i}", [solid("gold", [rect(x, by - hmax / 2, 13, hmax, 6.5)])], op, p=(x, by), a=(x, by), s=anim(pts)))
    return compose("learn_course_recite", op, bars + [base, arch_l], still=30)


def download():
    """Yıldız ana hattı (gold) alttan yukarı accent ile dolar; döngü 2 sn. Dolgu sert kenarlı dikdörtgen maskeyle."""
    op = 120

    def mask_shape(top):
        return {"c": True, "v": [[0, 200], [200, 200], [200, top], [0, top]], "i": [[0, 0]] * 4, "o": [[0, 0]] * 4}

    def kf(t, top, last=False):
        k = {"t": t, "s": [mask_shape(top)]}
        if not last:
            k["o"] = {"x": [0.42], "y": [0]}
            k["i"] = {"x": [0.58], "y": [1]}
        return k

    mask = {"a": 1, "k": [kf(0, 168), kf(80, 28), kf(op, 28, True)]}
    body = layer("fill", [solid("accent", octagram(C, C, 68))], op, mask=mask,
                 o=anim([(0, 100), (92, 100), (op, 0)]))
    outline = layer("outline", [inked("gold", octagram(C, C, 68), 4)], op)
    core = layer("core", [solid("gold", [ellipse(C, C, 14)])], op, p=(C, C), a=(C, C),
                 s=anim([(0, v3(100, 100)), (60, v3(130, 130)), (op, v3(100, 100))]))
    return compose("learn_download", op, [core, outline, body], still=88)


def lesson_done():
    """Yıldız dönerek büyüyüp açılır, 8 gold kıvılcım dışa saçılır; tek sefer, 1.6 sn."""
    op = 96
    star = layer("star", [solid("accent", octagram(C, C, 52)), inked("gold", octagram(C, C, 52), 3),
                          solid("gold", octagram(C, C, 22))], op,
                 s=pop(0, op, over=114, dur=30, settle=10), r=anim([(0, -45), (40, 0), (op, 0)]))
    ls = [star]
    for i in range(8):
        a = math.radians(i * 45 + 22.5)
        x1, y1 = C + 84 * math.cos(a), C + 84 * math.sin(a)
        t0 = 14 + (i % 2) * 4
        p = anim([(0, [C, C, 0]), (t0, [C, C, 0]), (t0 + 44, [x1, y1, 0]), (op, [x1, y1, 0])], ease=True)
        o = anim([(0, 0), (t0, 0), (t0 + 2, 100), (t0 + 30, 100), (t0 + 52, 0), (op, 0)])
        s = anim([(0, v3(0, 0)), (t0, v3(0, 0)), (t0 + 10, v3(110, 110)), (t0 + 52, v3(40, 40)), (op, v3(40, 40))])
        ls.append(layer(f"spark{i}", [solid("gold", octagram(0, 0, 9))], op, p=p, a=(0, 0), o=o, s=s))
    return compose("learn_lesson_done", op, ls)


def unit_done():
    """Kartuş iki yandan açılır, uçlara gold başlıklar iner, ortada yıldız belirir; tek sefer, 2.4 sn."""
    op = 144
    cw, ch = 164, 80
    sx = anim([(0, [3, 100, 100]), (6, [3, 100, 100]), (50, [104, 100, 100]), (62, [100, 100, 100]), (op, [100, 100, 100])])
    card = layer("cartouche", [solid("accent", [rect(C, C, cw, ch, 40)]), inked("gold", [rect(C, C, cw - 12, ch - 12, 34)], 3)],
                 op, s=sx)
    ls = []
    for side in (-1, 1):
        x = C + side * (cw / 2)
        p = anim([(0, [C, C, 0]), (6, [C, C, 0]), (50, [x, C, 0]), (op, [x, C, 0])])
        ls.append(layer(f"cap{side}", [solid("gold", [ellipse(0, 0, 14)])], op, p=p, a=(0, 0), o=fade_in(8, 6, op)))
    star = layer("star", [solid("gold", octagram(C, C, 30)), solid("accent", octagram(C, C, 14))], op,
                 s=pop(66, op, over=125, dur=22, settle=10), r=anim([(0, 0), (66, -45), (98, 0), (op, 0)]))
    return compose("learn_unit_done", op, [star] + ls + [card])


ANIMS = {
    "hero": hero, "course_elifba": course_elifba, "course_tajweed": course_tajweed, "course_words": course_words,
    "course_recite": course_recite, "download": download, "lesson_done": lesson_done, "unit_done": unit_done,
}


# MARK: - Denetim

def check_node(items, parent, errors, where):
    for it in items:
        ty = it.get("ty")
        if ty in ("fl", "st"):
            if parent not in ("accent", "gold"):
                errors.append(f"{where}: {ty} grup '{parent}' altında (accent/gold olmalı)")
            if it.get("nm") != parent:
                errors.append(f"{where}: {ty} adı {it.get('nm')} != grup {parent}")
        elif ty in ("gf", "gs"):
            errors.append(f"{where}: gradyan yasak")
        elif ty == "gr":
            check_node(it["it"], it.get("nm"), errors, where)


def check_file(fn):
    errors = []
    size = os.path.getsize(fn)
    with open(fn) as f:
        d = json.load(f)
    for k in ("v", "fr", "ip", "op", "w", "h", "layers"):
        if k not in d:
            errors.append(f"{k} yok")
    if size >= MAX_BYTES:
        errors.append(f"boyut {size} >= {MAX_BYTES}")
    if d.get("fr") != FR:
        errors.append("fr 60 değil")
    for l in d.get("layers", []):
        if l.get("ty") != 4:
            errors.append(f"katman {l.get('nm')} şekil katmanı değil (görsel/metin yasak)")
        if l.get("ef"):
            errors.append(f"katman {l.get('nm')}: efekt yasak")
        for m in l.get("masksProperties", []):
            if m.get("x", {}).get("k") != 0:
                errors.append(f"katman {l.get('nm')}: maske yumuşatması yasak")
        check_node(l.get("shapes", []), None, errors, f"{os.path.basename(fn)}/{l.get('nm')}")
    return size, d, errors


def run_check():
    bad = False
    names = [f"{PREFIX}{n}.json" for n in ANIMS]
    for n in names:
        fn = os.path.join(OUT, n)
        if not os.path.exists(fn):
            print(n, "YOK")
            bad = True
            continue
        size, d, errors = check_file(fn)
        print(f"{n}: {size} bayt, {d['op']} kare ({d['op'] / d['fr']:.2f} sn), {len(d['layers'])} katman, "
              f"{d['w']}x{d['h']}, {'TAMAM' if not errors else 'HATA'}")
        for e in errors[:10]:
            print("   ", e)
        bad = bad or bool(errors)
    return not bad


if __name__ == "__main__":
    if "--check" not in sys.argv:
        os.makedirs(OUT, exist_ok=True)
        for name, make in ANIMS.items():
            with open(os.path.join(OUT, f"{PREFIX}{name}.json"), "w") as f:
                json.dump(make(), f, separators=(",", ":"))
    sys.exit(0 if run_check() else 1)
