"""Build a shared 30 fps timeline. Each 3-second window is a continuous transition
between two positions. The native players hold the final pose until the voice ends.
Run through gen-prayer-guides.py to keep frame offsets and the catalog in sync.
"""
from pathlib import Path
import json
import math
import runpy

lib = runpy.run_path(str(Path(__file__).with_name("gen-learn-lottie.py")))
anim, layer, compose, solid, inked, ellipse, line, poly, rect, path = (
    lib[k] for k in "anim layer compose solid inked ellipse line poly rect path".split()
)
lib["DEFAULTS"].update(paper=0xFBF4DF, skin=0xCF9064, shade=0x945837, dark=0x183733,
                       pine=0x20594E, teal=0x317367, brass=0xC99943, thread=0xE5C788,
                       linen=0xF1DEB9, light=0xF7ECD4)
W, H, SPAN = 340, 220, 90


def scene():
    # A stationary reference for the feet and hands throughout the prayer.
    art = []
    for x in (34, 306):
        art += [inked("brass", [line(x, 0, x, 48), line(x-8, 57, x+8, 57),
                               line(x-7, 73, x+7, 73), line(x, 76, x, 85)], 1.2),
                solid("brass", [poly([(x, 46), (x+9, 55), (x-9, 55)]), ellipse(x, 85, 4)]),
                solid("pine", [poly([(x-8, 58), (x+8, 58), (x+6, 71), (x, 78), (x-6, 71)])]),
                solid("thread", [rect(x, 65, 5, 9, 2)])]
    art += [inked("brass", [line(x, 186, x-6, 202) for x in (66, 70, 74, 266, 270, 274)], 2),
            inked("thread", [poly([(78, 187), (262, 187), (257, 201), (73, 201)]),
                            poly([(144, 194), (170, 189), (196, 194), (170, 199)])], 1.2),
            solid("pine", [poly([(69, 184), (271, 184), (264, 204), (62, 204)])]),
            inked("brass", [line(0, 181, W, 181), line(0, 177, W, 177)], 1, 60)]
    for x in (84, 256):
        art += [solid("thread", [rect(x, 168, 16, 17, 2), rect(x, 90, 18, 7, 2)]),
                solid("linen", [rect(x, 130, 10, 80)])]
    for inset in (0, 6):
        arch = path([(84+inset, 87), (170, 6+inset), (256-inset, 87)],
                    [(0, 0), (-27, 27), (0, -49)], [(0, -49), (27, 27), (0, 0)], False)
        art.append(inked("brass", [arch], 1.4 if not inset else .8, 85))
    art += [solid("paper", [path([(85, 178), (85, 87), (170, 6), (255, 87), (255, 178)],
             [(0, 0), (0, 0), (-27, 27), (0, -49), (0, 0)],
             [(0, 0), (0, -49), (27, 27), (0, 0), (0, 0)])]),
            inked("brass", [poly([(x, y-12), (x+12, y), (x, y+12), (x-12, y)])
                for x in range(-10, 360, 24) for y in range(0, 178, 24)], .6, 18),
            solid("light", [rect(170, 110, W, H)])]
    return art


def pose(name, woman):
    # ankle, knee, hip, shoulder, head, elbow, wrist, finger direction, head pitch, foot pitch
    a, k, h, s, n = (128,185), (128,146), (128,106), (128,62), (132,39)
    e, w, hand, tilt, foot = (128,86), (130,108), 82, 10, 0
    if name in ("takbir", "shoulder"):
        e, w, hand = ((150,82), (158,62), -94) if woman or name == "shoulder" else ((151,73), (138,51), -105)
    elif name in ("fold", "midfold", "lowfold"):
        y = 85 if name == "midfold" else 77 if name == "fold" and woman else 96
        e, w, hand = (120 if y > 90 else 125, 87), (141, y), 5
    elif name == "qunut":
        e, w, hand = (138,87), (159,74), -18
    elif name == "bow":
        h, s, n, e, w, hand, tilt = (120,106), (165,106), (187,107), (149,125), (133,142), 110, 90
        if woman:
            k, h, s, n = (137,147), (114,114), (153,91), (174,81)
            e, w, hand, tilt = (148,116), (139,137), 99, 63
    elif name == "bend":
        k, h, s, n = (151,154), (113,134), (145,103), (164,89)
        e, w, hand, tilt, foot = (152,126), (149,148), 75, 47, 0
    elif name in ("down", "reach", "kneel", "side", "sujud", "hands"):
        a, k, foot = (122,174), (162,183), 69
        h, s, n, e, w, hand = (126,166), (128,122), (131,100), (139,145), (153,164), 13
        if name == "side" or (woman and name == "kneel"):
            a, foot, h = (121,186), 0, (125,174)
        if name == "down":
            h, s, n, e, w, hand, tilt = (136,151), (155,111), (168,92), (158,136), (156,159), 70, 30
        if name == "reach":
            h, s, n, e, w, hand, tilt = (132,156), (169,132), (189,123), (173,157), (185,178), 40, 64
        if name == "hands":
            h, s, n, e, w, hand, tilt = (129,146), (165,122), (186,115), (174,151), (185,179), 41, 67
            k, a = (157,174), (125,178)
        if name == "sujud":
            h, s, n, e, w, hand, tilt = (137,149), (180,163), (199,179), (161,172), (183,191), 0, 110
            if woman:
                h, s, n, e, w = (125,161), (169,166), (190,179), (149,182), (174,191)
    return a, k, h, s, n, e, w, hand, tilt, foot


def frames(before, after, gesture, woman):
    keys = [(0, before)]
    seats = ("kneel", "side")
    if before == "sujud" and after not in seats:
        keys += [(13, "reach"), (25, "kneel"), (38, "down"), (53, "bend"), (70, "stand")]
    elif before in seats and after not in seats:
        keys += [(18, "down"), (39, "bend"), (61, "stand")]
        if gesture == "lift":
            keys += [(74, "shoulder")]
    elif after == "sujud" and before not in seats:
        keys += [(22, "bend"), (44, "hands" if gesture == "hands" else "down"), (62, "reach")]
    elif after == "sujud" or before == "sujud":
        keys += [(30, "reach")]
    elif gesture == "lift":
        keys += [(33 if after == "bow" else 54, "shoulder")]
    keys.append((89 if len(keys) > 2 else 52, after))
    result = [(t, pose(p, woman), 1) for t, p in keys]
    if gesture.startswith("salam"):
        # Turn to the viewer, then away, returning to rest.
        result = [(0, pose(after, woman), 1), (26, pose(after, woman), 0)]
        if gesture == "salam2":
            result += [(45, pose(after, woman), 1), (71, pose(after, woman), 2)]
    result.append((90, pose(after, woman), 1))
    return result


def build(timeline, woman):
    data = []
    for i, segment in enumerate(timeline):
        for t, coords, turn in frames(*segment, woman):
            data.append((i * 92 + t, coords, turn))
    end = len(timeline)*92
    layers = []

    def track(fn):
        seq = [(t, fn(p, turn)) for t,p,turn in data]
        # Drop redundant interior keys, retaining hold boundaries.
        keys = [v for i,v in enumerate(seq) if i in (0,len(seq)-1) or not seq[i-1][1] == v[1] == seq[i+1][1]]
        return anim(keys) if any(v != keys[0][1] for _,v in keys) else lib["static"](keys[0][1])

    def add(name, shapes, joint, rotation=0, opacity=None):
        rot = track(lambda p,_: p[rotation]) if rotation else 0
        opacity = track(lambda p,t: 100 if t == opacity else 0) if opacity is not None else 100
        layers.append(layer(name, shapes, end, a=(0,0), p=track(lambda p,_: [*p[joint],0]), r=rot, o=opacity))

    def bone(name, start, finish, shapes):
        # Draw in local coordinates, then articulate around the proximal joint.
        def vec(p):
            return p[finish][0]-p[start][0],p[finish][1]-p[start][1]
        def rotation(p,_):
            x,y=vec(p)
            angle=math.degrees(math.atan2(y,x))
            if start == 1 and angle < 0: angle += 360
            return round(angle,2)
        item = layer(name,shapes,end,a=(0,0),p=track(lambda p,_:[*p[start],0]),r=track(rotation),
                     s=track(lambda p,_:[round(math.hypot(*vec(p))*5,2),100,100]))
        layers.append(item)

    def strip(width, color, trim=False):
        return ([inked("thread", [line(17,-width*.47,17,width*.47)],1)] if trim else []) + [
            solid(color,[rect(10,0,24,width,4)])]
    add("El", [solid("skin",[rect(5,0,14,6,3),rect(4,-3,6,3,1)])],6,7)
    bone("Ön kol",5,6,strip(11,"teal",True))
    bone("Kol",3,5,[solid("teal",[ellipse(1,0,13),ellipse(20,0,11)])]+strip(12,"teal"))
    # Head turning for the closing salutation.
    for facing in range(3):
        features=[]
        if facing==1:
            features=[inked("dark",[line(6,0,8,0)],1.1),solid("skin",[poly([(8,-2),(12,3),(8,4)])])]
        if facing==0:
            features=[inked("dark",[line(-5,0,-3,0),line(3,0,5,0)],1.2)]
        if facing!=2:
            features += [solid("skin",[ellipse(3 if facing==1 else 0,1,14 if woman else 18,21)])]
        if woman:
            features += [inked("thread",[poly([(-14,18),(-2,23),(12,19)],False)],1.5),
                         solid("pine",[ellipse(0,-1,24,27)]), solid("pine",[poly([(-11,-4),(-17,25),(-4,33),(14,23),(9,-7)])])]
        else:
            features += [inked("brass",[line(-10,-7,9,-7)],1.5),solid("linen",[rect(0,-10,21,7,3)]),
                         solid("dark",[ellipse(-1,-1,20,22)])]
            if facing==1:
                features.insert(0,solid("dark",[poly([(-10,-6),(1,-6),(-2,3),(2,9),(9,8),(6,13),(-1,12),(-8,5)])]))
        add("Baş "+str(facing),features,4,8,facing)
    bone("Boyun",3,4,strip(11,"shade"))
    bone("Gövde",3,2,[inked("thread",[line(1,-7,4,-7)],1.2),
                      solid("pine",[ellipse(1,0,9,23)]), solid("pine",[poly([(0,-11),(0,11),(20,14),(20,-14)])]), solid("pine",[ellipse(20,0,10,28)])])
    bone("Üst bacak",2,1,strip(26 if woman else 23,"pine",True))
    bone("Alt bacak",1,0,strip(23 if woman else 15,"pine" if woman else "dark",woman))
    add("Ayak",[solid("shade",[rect(5,2,22,9,4)])],0,9)
    # Leave room in front of the standing figure to prostrate.
    for part in layers:
        pos = part["ks"]["p"]
        if pos["a"]:
            for key in pos["k"]:
                key["s"][0] += 15
        else:
            pos["k"][0] += 15
    layers.append(layer("Mihrap",scene(),end))
    name="learn_prayer_flow_"+("woman" if woman else "man")
    out=compose(name,end,layers)
    out.update(w=W,h=H,fr=30)
    (Path(lib["OUT"])/(name+".json")).write_text(json.dumps(out,separators=(",",":")))


def generate(guides):
    segments={}
    for guide in guides:
        if not guide.get("rakats"):
            continue
        before="stand"
        school=guide["school"]
        for step in guide["steps"]:
            after=step["diagram"].removeprefix("learn_prayer_")
            gesture=""
            if school in ("shafii","hanbali") and after in ("bow","rise"):
                gesture="lift"
            if school=="shafii" and step["title"]=="Ayağa kalkış" and step["rakat"]==3:
                gesture="lift"
            if school=="maliki" and after=="sujud":
                gesture="hands"
            if step["title"]=="Selam":
                gesture="salam1" if school=="maliki" else "salam2"
            token=(before,after,gesture)
            step["motion"]=segments.setdefault(token,len(segments))*92
            before=after
    for woman in (False, True):
        build(segments,woman)
