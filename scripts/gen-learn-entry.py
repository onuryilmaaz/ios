"""Original book, mosque and misbaha vignettes for the Learn chooser."""
from pathlib import Path
import runpy, json, math

art = runpy.run_path(str(Path(__file__).with_name('gen-learn-lottie.py')))
ellipse, rect, solid, inked, poly, line, anim, layer, compose, octagram = (
    art[k] for k in "ellipse rect solid inked poly line anim layer compose octagram".split())
a, g = "accent", "gold"

def emit(key, shapes):
    end = 48
    stars = octagram(48,44,7) + octagram(159,30,5) + octagram(117,19,3)
    layers = [layer('Stars',[solid(g,stars)],end,o=anim([(0,10),(32,100)])),
              layer('Illustration',shapes,end,p=anim([(0,[100,107,0]),(30,[100,100,0])])),
              layer('Frame',[inked(g,[ellipse(100,103,167), ellipse(100,103,154)],1.4,40),
                             solid(g,[ellipse(100,103,147)],8)],end)]
    name = "learn_entry_"+key
    (Path(art['OUT'])/(name+'.json')).write_text(json.dumps(compose(name,end,layers),separators=(',',':')))

book = [solid(g,[poly([(98,76),(91,68),(91,126),(96,120),(101,127),(101,78)])])]
for side in [1,-1]:
    def mirror(x,y):
        return (100+(x-100)*side,y)
    def points(*coords):
        return [mirror(x,y) for x,y in coords]
    book += [inked(a,[poly(points((110,y),(136,y-9),(154,y-10)),False) for y in [87,96,105]],3),
             inked(g,[poly(points((103,74),(120,64),(141,58),(164,56),(164,111),(142,113),(120,119),(103,127)),True)],4),
             inked(a,[poly(points((101,136),(140,122),(175,118),(175,66)),False)],5),
             solid(g,[poly(points((142,123),(67,169),(50,169),(113,129)))]),
             solid(a,[poly(points((142,133),(128,142),(151,158),(169,158)))])]
emit("quran",book)
mosque = [inked(g,[line(100,45,100,61)],3),solid(g,[ellipse(100,44,9)]),
          solid(a,[poly([(100,54),(125,68),(140,82),(145,96),(55,96),(60,82),(75,68)])]),
          inked(g,[line(56,101,144,101),line(20,157,180,157)],4),
          solid(g,[rect(x,118,6,13,3) for x in [70,81,119,130]]),
          solid(a,[poly([(58,105),(142,105),(142,151),(115,151),(115,132),(110,124),(100,117),(90,124),(85,132),(85,151),(58,151)])])]
for x in [39,161]:
    mosque.extend([solid(g,[rect(x,94,21,5,2),poly([(x-8,74),(x,47),(x+8,74)])]),
                   solid(a,[rect(x,114,12,74,1)])])
emit("prayer",mosque)
beads = []
for j in range(23):
    t = math.radians(119+14*j)
    x,y = 94+62*math.cos(t),88+46*math.sin(t)
    beads.append(solid(g if j%6==0 else a,[ellipse(round(x,2),round(y,2),14 if j%6==0 else 12)]))
beads += [inked(a,[poly([(63,128),(68,142),(94,148),(124,148)],False)],4),
          solid(g,[rect(117,148,32,13,6),ellipse(139,148,13)]),
          solid(a,[poly([(146,145),(181,137),(181,162),(146,152)])]),
          solid(g,octagram(94,88,22)),inked(g,[ellipse(94,88,57)],2)]
emit("memory",beads)

# Companion illustrations for the daily alarm and translation cards.
clock = [solid(g,[ellipse(100,106,14)]),
         inked(a,[poly([(100,68),(100,106),(127,120)],False)],8),
         inked(g,[ellipse(100,106,118)],6),
         inked(a,[ellipse(100,106,103)],2)]
for side in [-1,1]:
    clock.extend([solid(a,[poly([(100+side*x,y) for x,y in [(24,42),(36,30),(50,26),(64,30),(74,42),(77,55),(68,65)]])]),
                  inked(a,[line(100+side*36,155,100+side*47,171)],9)])
clock.append(solid(g,[rect(100,33,24,9,4),rect(100,40,7,14,2)]))
emit("alarm",clock)

page = [solid(g,[poly([(114,35),(139,35),(139,85),(126,75),(114,85)])]),
        inked(a,[rect(97,100,109,133,10),line(61,36,61,164)],6),
        inked(g,[line(77,63,99,63),line(77,106,132,106),line(77,121,132,121),line(77,136,111,136)],5),
        solid(a,octagram(89,84,9))]
emit("translation",page)

# Sunrise for morning/evening remembrance and a journal with a pencil.
rays = []
for degree in range(0,181,30):
    t = math.radians(degree)
    def ray_point(r):
        return (round(100+r*math.cos(t),2),round(109-r*math.sin(t),2))
    rays.append(poly([ray_point(54),ray_point(68)],False))
arc = [(round(100+42*math.cos(math.radians(t)),2),round(109-42*math.sin(math.radians(t)),2)) for t in range(0,181,6)]
emit("dawn", [inked(g,rays,6),solid(g,[poly(arc)]),
              inked(a,[line(27,117,173,117),line(50,133,150,133),line(76,149,124,149)],6)])
emit("journal", [solid(g,[poly([(100,123),(110,100),(161,48),(175,62),(124,114)]),
                           poly([(165,44),(172,37),(186,51),(179,58)])]),
                 inked(a,[poly([(137,56),(137,42),(46,42),(46,158),(137,158),(137,111)],False),
                          line(65,42,65,158),line(81,72,115,72),line(81,88,104,88)],6),
                 solid(g,[poly([(80,144),(95,144),(95,170),(87,163),(80,170)])])])
