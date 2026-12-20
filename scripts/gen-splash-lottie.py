#!/usr/bin/env python3
"""Açılış animasyonu: kaynak Lottie'yi (scripts/splash/salah_splash_source.json) uygulama renklerine çevirir.

Çıktı: Shared/mobile/assets/lottie/splash.json (Android'e scripts/sync-shared.sh kopyalar).
Renkler varsayılan uygulama simgesiyle aynı: zemin accent-900 orman (#113C2F, LaunchScreen ve
splash_background), çizim ve logo gold-300, kemer zemin üstünde soluk altın.
"Derin Orman" kuralı gereği parlama (radyal gradyan) katmanı çıkarılır; zemin katmanı da çıkarılır,
zemini görünüm boyar (ekran oranı 9:16'dan uzun olduğundan boşluklar aynı renkte kalır).
Son kare varsayılan uygulama simgesindeki logodur (hilal ve kubbe, صلاة, Salah).

Kullanım: python3 scripts/gen-splash-lottie.py
"""
import copy
import json
import math
import os
import random

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "splash", "salah_splash_source.json")
OUT = os.path.join(HERE, "..", "Shared", "mobile", "assets", "lottie", "splash.json")


def rgb(hex_: str):
  h = hex_.lstrip("#")
  return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]


BG = rgb("113C2F")        # Accent forest 900
GOLD = rgb("E6BD62")      # Gold 300
GOLD_FAINT = [b + (g - b) * 0.36 for g, b in zip(GOLD, BG)]  # simgedeki halka tonu (~#5E6A40)
SPARK = rgb("FCF7EC")     # Gold 50

# Kaynaktaki renk -> yeni renk (ilk üç kanal, yuvarlanmış karşılaştırma).
SRC_GREEN = (0.122, 0.451, 0.337)   # #1F7356
SRC_RINGS = (0.64, 0.8, 0.73)       # #A3CCBA
SRC_WHITE = (1.0, 1.0, 1.0)

DROP_LAYERS = {"Glow", "BG", "Logo rings"}  # son karede logo çerçevesiz (halkalar yok)

# Kaynaktaki anahtar kareleri koru. 264 / 160 = 1,65 sn (iki platformda SplashSequence).
FPS = 160
END_FRAME = 264

# Cami kaynakta ekranı kenardan kenara dolduruyordu. Cami sahnesini taşıyan "Zoom" boş katmanı
# başlangıçta küçültülür ve cami ekranın ortasına alınır; yakınlaşmanın son değeri (hilalin logoya
# oturduğu yer ve boyut) değişmez. Çizgiler küçülmeyle incelmesin diye biraz kalınlaştırılır.
MOSQUE_SCALE = 0.58
MOSQUE_CENTER_Y = 960       # cami + yansımanın dikey ortası (kompozisyon 1080x1920)
# kaynakta minare ucu ile yansımanın alt ucunun ortası (yansıma 563.6..1380 arasının %62'si kadar)
MOSQUE_MID_Y = (563.6 + 1380 + 0.62 * 400) / 2
ZOOM_ANCHOR_Y = 695.6
STROKE_BOOST = 1.3

# Pencere ışıkları: cami çizildikten sonra pencerelerin içi kapıdan dışa doğru sırayla soluk altınla
# dolar (akşam ezanında yanan ışıklar). Parlama değil düz dolgu; cami katmanlarıyla birlikte söner.
LIGHT_START = 88          # ilk pencerenin yandığı kare (kaynak 60 fps karesi)
LIGHT_STEP = 3            # pencereler arası kare
LIGHT_FADE = 10           # bir pencerenin yanma süresi
LIGHT_OPACITY = 50        # dolgu opaklığı (%)
LIGHT_ORIGIN = (540, 1224)  # ışık ana kapıdan yayılır

# Logo halkaları: dönmeden, hafifçe büyüyerek sade biçimde belirir.
RING_START = 204
RING_FADE_END = 240
RING_SCALE_END = 248

# Gece ve yansıma: cami bir havuzun kıyısında, altında soluk ters yansıması ve su çizgileri; üstündeki
# gökte altın yıldızlar tek tek belirip hafifçe yanıp söner. Hepsi cami katmanlarıyla birlikte söner.
GROUND_Y = 1380           # zemin çizgisi (yansıma ekseni)
REFL_SCALE_Y = -62        # yansıma dikeyde basık
REFL_OPACITY = 0.22
REFL_LAYERS = ["Finial", "Windows", "Window lights", "Doors", "Dome", "Inner minarets", "Semi domes",
               "Outer minarets", "Walls"]
RIPPLES = [(1418, 250, 830), (1452, 330, 750), (1486, 410, 670), (1520, 470, 610)]  # (y, sol, sağ)
STAR_COUNT = 16
STAR_SEED = 7
STAR_START = 30
STAR_STEP = 5

EIO = (0.45, 0, 0.25, 1)
EOUT = (0.15, 0.6, 0.2, 1)


def key(c):
  return tuple(round(v, 3) for v in c[:3])


def recolor(node):
  if isinstance(node, dict):
    if node.get("ty") in ("fl", "st") and isinstance(node.get("c"), dict) and node["c"].get("a") == 0:
      c = node["c"]["k"]
      k = key(c)
      new = {key(SRC_GREEN): GOLD, key(SRC_RINGS): GOLD_FAINT, key(SRC_WHITE): SPARK}.get(k)
      if new is None:
        raise SystemExit(f"bilinmeyen renk: {c}")
      node["c"]["k"] = [round(v, 4) for v in new] + [1]
    for v in node.values():
      recolor(v)
  elif isinstance(node, list):
    for v in node:
      recolor(v)


def boost_strokes(node):
  if isinstance(node, dict):
    if node.get("ty") == "st" and node["w"].get("a") == 0:
      node["w"]["k"] = round(node["w"]["k"] * STROKE_BOOST, 3)
    for v in node.values():
      boost_strokes(v)
  elif isinstance(node, list):
    for v in node:
      boost_strokes(v)


def shrink_mosque(layers):
  zoom = next(l for l in layers if l["nm"] == "Zoom")
  # Zoom çapası hilalin yeri; ölçek s iken caminin ortası p_y + (MOSQUE_MID_Y - çapa) * s olur.
  start_y = MOSQUE_CENTER_Y - (MOSQUE_MID_Y - ZOOM_ANCHOR_Y) * MOSQUE_SCALE
  p0 = zoom["ks"]["p"]["k"][0]
  p0["s"] = [p0["s"][0], round(start_y, 3), 0]
  s0 = zoom["ks"]["s"]["k"][0]
  s0["s"] = [MOSQUE_SCALE * 100] * 2 + [100]
  for l in layers:
    if l.get("parent") == zoom["ind"]:
      boost_strokes(l.get("shapes", []))


def mosque_fade(layers):
  """Cami katmanlarının sönme opaklığı (hepsi aynı)."""
  return copy.deepcopy(next(l for l in layers if l["nm"] == "Windows")["ks"]["o"])


def add_window_lights(layers):
  idx, windows = next((i, l) for i, l in enumerate(layers) if l["nm"] == "Windows")
  paths = [it for it in windows["shapes"][0]["it"] if it["ty"] == "sh" and it["ks"]["k"]["c"]]

  def dist(sh):
    v = sh["ks"]["k"]["v"]
    x = sum(p[0] for p in v) / len(v)
    y = sum(p[1] for p in v) / len(v)
    return math.hypot(x - LIGHT_ORIGIN[0], (y - LIGHT_ORIGIN[1]) * 0.8)

  groups = []
  for n, sh in enumerate(sorted(paths, key=dist)):
    t0 = LIGHT_START + n * LIGHT_STEP
    groups.append({
      "ty": "gr", "nm": f"light{n}",
      "it": [
        copy.deepcopy(sh),
        {"ty": "fl", "c": {"a": 0, "k": [round(v, 4) for v in GOLD] + [1]}, "o": {"a": 0, "k": LIGHT_OPACITY}, "r": 1},
        {"ty": "tr", "p": {"a": 0, "k": [0, 0]}, "a": {"a": 0, "k": [0, 0]}, "s": {"a": 0, "k": [100, 100]},
         "r": {"a": 0, "k": 0},
         "o": {"a": 1, "k": [
           {"t": t0, "s": [0], "o": {"x": [0.4], "y": [0]}, "i": {"x": [0.2], "y": [1]}},
           {"t": t0 + LIGHT_FADE, "s": [100]},
         ]}},
      ],
    })
  light = {
    "ddd": 0, "ind": 18, "ty": 4, "nm": "Window lights", "sr": 1,
    "ks": {"o": mosque_fade(layers), "r": {"a": 0, "k": 0}, "p": {"a": 0, "k": [0, 0, 0]},
           "a": {"a": 0, "k": [0, 0, 0]}, "s": {"a": 0, "k": [100, 100, 100]}},
    "ao": 0, "ip": windows["ip"], "op": windows["op"], "st": 0, "bm": 0, "parent": windows["parent"],
    "shapes": groups,
  }
  # Listede sonraki katman altta çizilir: ışık pencere çizgilerinin altında kalır.
  layers.insert(idx + 1, light)


def st(v):
  return {"a": 0, "k": v}


def anim(keys):
  out = []
  for n, (t, v, e) in enumerate(keys):
    v = v if isinstance(v, list) else [v]
    k = {"t": t, "s": v}
    if n < len(keys) - 1:
      k["o"] = {"x": [e[0]] * len(v), "y": [e[1]] * len(v)}
      k["i"] = {"x": [e[2]] * len(v), "y": [e[3]] * len(v)}
    out.append(k)
  return {"a": 1, "k": out}


def gold(o):
  return [round(v, 4) for v in GOLD] + [1], o


def group(items, p=(0, 0), s=None, o=None):
  t = {"ty": "tr", "p": st(list(p)), "a": st([0, 0]), "s": s or st([100, 100]), "r": st(0), "o": o or st(100)}
  return {"ty": "gr", "it": items + [t]}


def line(a, b):
  return {"ty": "sh", "ks": st({"v": [list(a), list(b)], "i": [[0, 0]] * 2, "o": [[0, 0]] * 2, "c": False})}


def next_ind(layers):
  return max(l["ind"] for l in layers) + 1


def shape_layer(layers, nm, shapes, parent):
  return {"ddd": 0, "ind": next_ind(layers), "ty": 4, "nm": nm, "sr": 1,
          "ks": {"o": mosque_fade(layers), "r": st(0), "p": st([0, 0, 0]), "a": st([0, 0, 0]),
                 "s": st([100, 100, 100])},
          "ao": 0, "ip": 0, "op": 285, "st": 0, "bm": 0, **({"parent": parent} if parent is not None else {}), "shapes": shapes}


def fade_rings(layers):
  rings = next((l for l in layers if l["nm"] == "Logo rings"), None)
  if rings is None:
    return
  ks = rings["ks"]
  ks["r"] = st(0)
  ks["o"] = anim([(RING_START, 0, EOUT), (RING_FADE_END, 100, EOUT)])
  ks["s"] = anim([(RING_START, [88, 88, 100], EOUT), (RING_SCALE_END, [93.75, 93.75, 100], EOUT)])


def add_reflection(layers):
  zoom = next(l for l in layers if l["nm"] == "Zoom")["ind"]
  null = {"ddd": 0, "ind": next_ind(layers), "ty": 3, "nm": "Reflection", "sr": 1, "parent": zoom,
          "ks": {"o": st(0), "r": st(0), "p": st([0, GROUND_Y, 0]), "a": st([0, GROUND_Y, 0]),
                 "s": st([100, REFL_SCALE_Y, 100])},
          "ao": 0, "ip": 0, "op": 285, "st": 0, "bm": 0}
  copies = []
  ind = null["ind"]
  for nm in REFL_LAYERS:
    c = copy.deepcopy(next(l for l in layers if l["nm"] == nm))
    ind += 1
    c["ind"] = ind
    c["nm"] = nm + " refl"
    c["parent"] = null["ind"]
    for k in c["ks"]["o"]["k"]:
      k["s"] = [v * REFL_OPACITY for v in k["s"]]
    copies.append(c)
  ripples = []
  for n, (y, x0, x1) in enumerate(RIPPLES):
    t0 = 30 + n * 6
    c, o = gold(45 - n * 8)
    ripples.append(group([line((540, y), (x0, y)), line((540, y), (x1, y)),
                          {"ty": "st", "c": st(c), "o": st(o), "w": st(4), "lc": 2, "lj": 2},
                          {"ty": "tm", "s": st(0), "e": anim([(t0, 0, EIO), (t0 + 30, 100, EIO)]), "o": st(0), "m": 1}]))
  water = shape_layer(layers, "Water", ripples, zoom)
  water["ind"] = ind + 1
  i = next(n for n, l in enumerate(layers) if l["nm"] == "Ground") + 1
  layers[i:i] = [water] + copies + [null]


def add_stars(layers):
  zoom = next(l for l in layers if l["nm"] == "Zoom")["ind"]
  rnd = random.Random(STAR_SEED)
  spots = []
  while len(spots) < STAR_COUNT:
    x, y = rnd.uniform(70, 1010), rnd.uniform(250, 640)
    # Minare ve kubbe çizgilerinden uzak dur.
    if any(abs(x - mx) < 40 for mx in (98, 322, 758, 982)) or (380 < x < 700 and y > 600):
      continue
    if any(math.hypot(x - a, y - b) < 110 for a, b in spots):
      continue
    spots.append((x, y))
  groups = []
  for n, (x, y) in enumerate(spots):
    t = STAR_START + n * STAR_STEP
    big = n % 4 == 0
    shape = ({"ty": "sr", "sy": 1, "pt": st(4), "p": st([0, 0]), "r": st(0), "ir": st(3), "is": st(0),
              "or": st(16), "os": st(0)} if big else {"ty": "el", "p": st([0, 0]), "s": st([9, 9])})
    c, o = gold(90 if big else 70)
    tw = rnd.randint(0, 20)
    groups.append(group([shape, {"ty": "fl", "c": st(c), "o": st(o), "r": 1}], p=(x, y),
                        s=anim([(t, [0, 0], EOUT), (t + 10, [120, 120], EIO), (t + 16, [100, 100], EIO)]),
                        o=anim([(t, 0, EOUT), (t + 8, 100, EIO), (t + 40 + tw, 45, EIO), (t + 70 + tw, 100, EIO),
                                (t + 100 + tw, 55, EIO)])))
  i = next(n for n, l in enumerate(layers) if l["nm"] == "Finial")
  layers.insert(i, shape_layer(layers, "Stars", groups, zoom))


def add_arch(layers):
  """Kemer kamera hareketinden bağımsız kalır. İki kanat tepeden birlikte çizilir."""
  shapes = []
  color, _ = gold(100)

  def stroke(width, opacity):
    return {"ty": "st", "c": st(color), "o": st(opacity), "w": st(width), "lc": 2, "lj": 2}

  def draw(start, end):
    return {"ty": "tm", "s": st(0), "e": anim([(start, 0, EIO), (end, 100, EIO)]), "o": st(0), "m": 1}

  def jewel(x, y, size, start, opacity):
    star = {"ty": "sr", "sy": 1, "pt": st(4), "p": st([0, 0]), "r": st(0),
            "ir": st(size * .32), "is": st(0), "or": st(size), "os": st(0)}
    shapes.append(group([star, {"ty": "fl", "c": st(color), "o": st(opacity), "r": 1}], p=(x, y),
                        s=anim([(start, [0, 0], EOUT), (start + 30, [115, 145], EIO),
                                (start + 54, [90, 115], EIO)])))

  for side in (-1, 1):
    for offset, width, opacity, start in [(0, 3, 53, 0), (22, 2, 24, 12)]:
      x = 540 + side * (334 + offset)
      path = {"v": [[540, 428 - offset], [x, 820], [x, 1240], [540 + side * 150, 1410 + offset]],
              "i": [[0, 0], [0, -254], [0, 0], [side * 120, 0]],
              "o": [[side * 92, 105], [0, 0], [0, 116], [0, 0]], "c": False}
      shapes.append(group([{"ty": "sh", "ks": st(path)}, stroke(width, opacity), draw(start, start + 130)]))
    shapes.append(group([line((540 + side * 150, 1410), (540 + side * 36, 1410)),
                         stroke(3, 53), draw(129, 174)]))
    jewel(540 + side * 356, 1010, 15, 86, 95)
    jewel(540 + side * 124, 657, 11, 166, 70)
    jewel(540 + side * 202, 840, 16, 185, 88)
    jewel(540 + side * 178, 1138, 9, 205, 70)
  shapes.append(group([line((540, 431), (540, 538)), stroke(3, 55), draw(8, 62)]))
  jewel(540, 572, 25, 42, 100)
  jewel(540, 1410, 19, 148, 100)
  frame = shape_layer(layers, "Mihrab", shapes, None)
  frame["ks"]["o"] = anim([(0, 0, EOUT), (42, 100, EOUT)])
  layers.append(frame)


def main():
  with open(SRC, encoding="utf-8") as f:
    d = json.load(f)
  d["nm"] = "Salah Splash"
  d["fr"] = FPS
  d["op"] = END_FRAME
  d["layers"] = [l for l in d["layers"] if l["nm"] not in DROP_LAYERS]
  recolor(d["layers"])
  shrink_mosque(d["layers"])
  add_window_lights(d["layers"])
  fade_rings(d["layers"])
  add_reflection(d["layers"])
  add_stars(d["layers"])
  add_arch(d["layers"])
  os.makedirs(os.path.dirname(OUT), exist_ok=True)
  with open(OUT, "w", encoding="utf-8") as f:
    json.dump(d, f, separators=(",", ":"), ensure_ascii=False)
  print(f"{os.path.relpath(OUT)}: {d['op']} kare, {d['fr']} fps, {len(d['layers'])} katman")


if __name__ == "__main__":
  main()
