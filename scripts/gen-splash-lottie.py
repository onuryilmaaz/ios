#!/usr/bin/env python3
"""Açılış animasyonu: kaynak Lottie'yi (scripts/splash/salah_splash_source.json) uygulama renklerine çevirir.

Çıktı: Shared/mobile/assets/lottie/splash.json (Android'e scripts/sync-shared.sh kopyalar).
Renkler varsayılan uygulama simgesiyle aynı: zemin accent-900 orman (#113C2F, LaunchScreen ve
splash_background), çizim ve logo gold-300, logo halkaları zemin üstünde soluk altın.
"Derin Orman" kuralı gereği parlama (radyal gradyan) katmanı çıkarılır; zemin katmanı da çıkarılır,
zemini görünüm boyar (ekran oranı 9:16'dan uzun olduğundan boşluklar aynı renkte kalır).
Son kare varsayılan uygulama simgesindeki logodur (halkalar, hilal ve kubbe, صلاة, Salah).

Kullanım: python3 scripts/gen-splash-lottie.py
"""
import copy
import json
import math
import os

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

DROP_LAYERS = {"Glow", "BG"}

# Kaynak 60 fps, 285 kare (4,75 sn): soğuk açılış için uzun. Kareler aynı kalır, oynatma hızı
# 1,3 kat (78 fps, ~3,65 sn). Değişirse SplashSequence.animationMs (iOS ve Android) de değişir.
FPS = 78

# Cami kaynakta ekranı kenardan kenara dolduruyordu. Cami sahnesini taşıyan "Zoom" boş katmanı
# başlangıçta küçültülür ve cami ekranın ortasına alınır; yakınlaşmanın son değeri (hilalin logoya
# oturduğu yer ve boyut) değişmez. Çizgiler küçülmeyle incelmesin diye biraz kalınlaştırılır.
MOSQUE_SCALE = 0.66
MOSQUE_CENTER_Y = 960       # caminin dikey ortası (kompozisyon 1080x1920)
MOSQUE_MID_Y = (563.6 + 1380) / 2  # kaynakta minare ucu ile zemin çizgisinin ortası
ZOOM_ANCHOR_Y = 695.6
STROKE_BOOST = 1.3

# Pencere ışıkları: cami çizildikten sonra pencerelerin içi kapıdan dışa doğru sırayla soluk altınla
# dolar (akşam ezanında yanan ışıklar). Parlama değil düz dolgu; cami katmanlarıyla birlikte söner.
LIGHT_START = 88          # ilk pencerenin yandığı kare (kaynak 60 fps karesi)
LIGHT_STEP = 3            # pencereler arası kare
LIGHT_FADE = 10           # bir pencerenin yanma süresi
LIGHT_OPACITY = 50        # dolgu opaklığı (%)
LIGHT_ORIGIN = (540, 1224)  # ışık ana kapıdan yayılır

# Logo halkaları: dönerek belirmek yerine tepeden saat yönünde pergelle çizilir gibi açılır
# (caminin çizgi diliyle aynı). Halkalar dolgu olduğundan çizgi kırpma değil, büyüyen dilim maskesi.
RING_START = 204
RING_END = 258
RING_CENTER = (512, 512)  # logo katmanı uzayında
RING_MASK_R = 720         # halkalardan (~414) büyük: dilim kirişleri halkaya değmez
RING_MASK_POINTS = 24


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


def wedge(theta):
  cx, cy = RING_CENTER
  pts = [[cx, cy]]
  for k in range(RING_MASK_POINTS):
    a = math.radians(-90 + theta * k / (RING_MASK_POINTS - 1))
    pts.append([round(cx + RING_MASK_R * math.cos(a), 2), round(cy + RING_MASK_R * math.sin(a), 2)])
  zero = [[0, 0]] * len(pts)
  return [{"i": zero, "o": zero, "v": pts, "c": True}]


def draw_rings(layers):
  rings = next(l for l in layers if l["nm"] == "Logo rings")
  ks = rings["ks"]
  ks["r"] = {"a": 0, "k": 0}
  ks["s"] = {"a": 0, "k": [93.75, 93.75, 100]}
  ks["o"] = {"a": 1, "k": [
    {"t": RING_START, "s": [0], "o": {"x": [0.4], "y": [0]}, "i": {"x": [0.2], "y": [1]}},
    {"t": RING_START + 6, "s": [100]},
  ]}
  frames = list(range(RING_START, RING_END, 2)) + [RING_END]
  keys = []
  for t in frames:
    u = (t - RING_START) / (RING_END - RING_START)
    e = u * u * (3 - 2 * u)  # yumuşak başla, yumuşak bitir
    keys.append({"t": t, "s": wedge(360.5 * e), "o": {"x": 0, "y": 0}, "i": {"x": 1, "y": 1}})
  keys[-1] = {"t": RING_END, "s": wedge(360.5)}
  rings["hasMask"] = True
  rings["masksProperties"] = [{
    "inv": False, "mode": "a", "nm": "sweep",
    "pt": {"a": 1, "k": keys}, "o": {"a": 0, "k": 100}, "x": {"a": 0, "k": 0},
  }]


def main():
  with open(SRC, encoding="utf-8") as f:
    d = json.load(f)
  d["nm"] = "Salah Splash"
  d["fr"] = FPS
  d["layers"] = [l for l in d["layers"] if l["nm"] not in DROP_LAYERS]
  recolor(d["layers"])
  shrink_mosque(d["layers"])
  add_window_lights(d["layers"])
  draw_rings(d["layers"])
  os.makedirs(os.path.dirname(OUT), exist_ok=True)
  with open(OUT, "w", encoding="utf-8") as f:
    json.dump(d, f, separators=(",", ":"), ensure_ascii=False)
  print(f"{os.path.relpath(OUT)}: {d['op']} kare, {d['fr']} fps, {len(d['layers'])} katman")


if __name__ == "__main__":
  main()
