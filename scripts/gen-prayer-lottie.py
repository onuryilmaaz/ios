"""Generate the two-tone prayer lesson diagrams, then run sync-shared.sh for Android."""
from pathlib import Path
import json
import runpy

lib = runpy.run_path(str(Path(__file__).with_name("gen-learn-lottie.py")))
anim, layer, compose, solid, inked, ellipse, line, poly, path = (
    lib[k] for k in "anim layer compose solid inked ellipse line poly path".split()
)
A, G = "accent", "gold"
END = 150


def curve(*points):
    return poly(points, closed=False)


def emit(name, groups, trace, water=False):
    name = "learn_prayer_" + name
    layers = []
    if water:
        # Drops follow the highlighted area, not a fixed screen coordinate.
        x, y = trace[0]
        drop = path([(0, -9), (6, 2), (0, 8), (-6, 2)],
                    [(0, 0), (0, -3), (4, 0), (0, 4)], [(0, 0), (0, 4), (-4, 0), (0, -3)])
        for i in range(3):
            t = 4 + i * 30
            x1 = max(12, min(188, x + (i - 1) * 12))
            layers.append(layer("Su", [solid(G, [drop])], END, a=(0, 0),
                                p=anim([(t, [x1, max(10, y - 38), 0]), (t + 31, [x1, y, 0])]),
                                o=anim([(t, 0), (t + 8, 100), (t + 24, 100), (t + 31, 0)])))
    guide = curve(*trace)
    layers.append(layer("Vurgu", [inked(G, [guide], 6, trimmed=anim([(0, 0), (95, 100)]))], END))
    layers.append(layer("Çizim", groups, END))
    layers.append(layer("Çerçeve", [inked(G, [ellipse(100, 100, 190)], 1.4, 65),
                                     solid(A, [ellipse(100, 100, 179)], 5)], END))
    out = Path(lib["OUT"]) / (name + ".json")
    out.write_text(json.dumps(compose(name, END, layers, still=120), separators=(",", ":")))
    errors = lib["check_file"](out)[2]
    if errors:
        raise ValueError(errors)


# Profile drawings, in a local coordinate system anchored at the centre of the head.
def head(x, y, angle, scarf):
    from math import cos, sin, radians
    c, s = cos(radians(angle)), sin(radians(angle))

    def rotate(points):
        return [(x + c * a - s * b, y + s * a + c * b) for a, b in points]

    profile = [(-8, 21), (-7, 11), (-12, 3), (-12, -6), (-8, -12), (0, -15), (8, -13),
               (12, -8), (12, -2), (15, 3), (12, 4), (11, 10), (8, 12), (4, 12), (4, 21)]
    if scarf:
        hood = [(-23, 36), (-16, 6), (-15, -6), (-10, -13), (-2, -17), (7, -15), (13, -9),
                (10, 6), (18, 32), (-2, 41)]
        return [inked(G, [curve(*rotate([(11, -9), (4, -4), (2, 4), (8, 13), (15, 19)])),
                          curve(*rotate([(-19, 24), (-4, 30), (12, 26)]))], 1.6),
                solid(A, [poly(rotate(profile)), poly(rotate(hood))])]
    return [inked(G, [curve(*rotate([(-11, -5), (-1, -7), (11, -6)]))], 1.6),
            solid(A, [poly(rotate(profile))])]


def sleeve(shoulder, elbow, wrist, hand):
    return [inked(G, [curve(wrist, hand)], 5),
            inked(G, [curve(shoulder, elbow, wrist)], 2),
            inked(A, [curve(shoulder, elbow, wrist)], 12)]


rug = inked(G, [line(43, 176, 157, 176), line(49, 180, 151, 180)], 2)
for female in (False, True):
    prefix = "woman_" if female else ""
    robe = [(87, 61), (101, 53), (111, 60), (115, 78), (111, 95)]
    robe += ([(125, 166), (74, 166), (85, 94)] if female else
             [(117, 131), (83, 131), (86, 95)])
    feet = poly([(88, 122), (108, 122), (105, 164), (121, 170), (121, 174), (88, 174)])
    hem = [(78, 160), (120, 160)] if female else [(86, 125), (114, 125)]
    for pose in ("stand", "takbir", "fold", "rise", "midfold", "lowfold", "qunut", "shoulder"):
        arm = [(95, 71), (95, 94), (99, 111), (101, 122)]
        trace = [(126, 75), (126, 115)]
        if pose == "rise":
            trace = [(138, 102), (138, 52), (130, 61), (138, 52), (146, 61)]
        if pose == "takbir":
            arm = ([(95, 71), (118, 91), (129, 77), (128, 64)] if female else
                   [(95, 71), (125, 84), (111, 54), (107, 42)])
            trace = [(143, 91), (144, 65)] if female else [(143, 80), (136, 58), (125, 40)]
        if pose == "fold":
            arm = ([(92, 70), (97, 91), (111, 77), (119, 76)] if female else
                   [(94, 70), (96, 97), (111, 101), (119, 101)])
            trace = [arm[2], arm[3]]
        if pose == "shoulder":
            arm = [(95, 71), (118, 91), (129, 77), (128, 64)]
            trace = [(143, 91), (144, 65)]
        if pose == "qunut":
            arm = [(94, 71), (103, 98), (132, 82), (145, 78)]
            trace = [(132, 82), (145, 78)]
        if pose in ("midfold", "lowfold"):
            y = 88 if pose == "midfold" else 101
            arm = [(94, 70), (96, 97), (111, y), (119, y)]
            trace = [arm[2], arm[3]]
        emit(prefix + pose, sleeve(*arm) + head(100, 39, 10, female) +
             [inked(G, [curve(*hem)], 1.5), solid(A, [poly(robe), feet]), rug], trace)

    if female:
        torso = [(53, 96), (58, 84), (116, 47), (129, 55), (128, 71), (85, 104),
                 (91, 129), (79, 166), (44, 166), (57, 128)]
        face = head(137, 48, 56, True)
        arm = sleeve((115, 64), (106, 94), (92, 115), (87, 127))
        trace = [(57, 75), (110, 41)]
    else:
        torso = [(57, 92), (59, 80), (66, 73), (126, 73), (136, 80), (134, 95),
                 (124, 100), (87, 98), (88, 130), (58, 130)]
        face = head(151, 85, 89, False)
        arm = sleeve((124, 86), (106, 103), (91, 119), (84, 130))
        trace = [(65, 65), (130, 65)]
    foot = [(61, 123), (81, 123), (78, 164), (94, 170), (94, 174), (59, 174)]
    emit(prefix + "bow", arm + face + [solid(A, [poly(torso), poly(foot)]), rug], trace)

    legs = ([(37, 171), (43, 164), (62, 156), (91, 145), (114, 158), (111, 173)] if female else
            [(44, 173), (45, 153), (51, 146), (63, 153), (100, 148), (113, 155), (114, 168), (110, 173)])
    seated = [(68, 85), (77, 72), (89, 74), (94, 90), (88, 122), (115, 146),
              (117, 156), (111, 165), (59, 154), (58, 144)]
    if female:
        seated[-2:] = [(105, 171), (48, 170), (58, 131)]
    emit(prefix + "kneel", sleeve((78, 87), (89, 118), (101, 139), (113, 146)) +
         head(82, 57, 14, female) + [inked(G, [curve((63, 153), (92, 158), (107, 157))], 1.6),
         solid(A, [poly(legs), poly(seated)]), rug], [(99, 137), (114, 146)])

    # Oblique view of the feet for the side-sitting demonstration.
    side = poly([(56, 171), (56, 149), (91, 146), (125, 151), (133, 143), (138, 149),
                 (137, 170), (119, 170), (109, 173)])
    emit(prefix + "side", sleeve((78, 87), (89, 118), (101, 139), (113, 146)) +
         head(82, 57, 14, female) + [inked(G, [curve((73, 150), (103, 159), (123, 157))], 2),
         solid(A, [poly(seated), side]), rug], [(104, 165), (126, 165), (132, 153)])

    back = ([(44, 133), (47, 120), (57, 115), (121, 133), (143, 154), (122, 156), (99, 168),
             (56, 165)] if female else [(52, 112), (55, 100), (70, 96), (121, 119), (145, 146),
             (134, 155), (90, 134), (110, 154), (101, 168), (58, 130)])
    arm = (sleeve((120, 143), (96, 161), (131, 170), (145, 170)) if female else
           sleeve((121, 131), (106, 144), (132, 170), (145, 170)))
    toes = poly([(42, 173), (43, 153), (48, 147), (60, 155), (100, 149), (112, 160), (108, 173)])
    emit(prefix + "sujud", arm + head(153, 158, 112, female) +
         [solid(A, [poly(back), toes]), rug], [(134, 170), (145, 170)])


# Close-ups for ablution.
head = curve((84, 139), (84, 122), (72, 105), (68, 72), (72, 53), (84, 42),
             (100, 38), (116, 42), (128, 53), (132, 72), (128, 105), (116, 122),
             (107, 129), (93, 129), (84, 122))
face = [head, curve((116, 122), (116, 139), (146, 150), (152, 159)),
        curve((84, 139), (54, 150), (48, 159)), curve((86, 142), (100, 153), (114, 142)),
        curve((68, 78), (60, 74), (59, 88), (64, 98), (70, 98)),
        curve((132, 78), (140, 74), (141, 88), (136, 98), (130, 98))]
features = [curve((80, 80), (85, 82), (90, 80)), curve((110, 80), (115, 82), (120, 80)),
            curve((100, 84), (96, 96), (103, 96)), curve((92, 109), (100, 111), (108, 109))]
for name, trace in {
    "mouth": [(91, 109), (100, 111), (109, 109)],
    "nose": [(100, 84), (96, 96), (104, 96)],
    "face": [(74, 55), (70, 73), (74, 103), (85, 120), (99, 127), (114, 120), (126, 103), (130, 73), (126, 55), (111, 49), (89, 49), (74, 55)],
    "head": [(78, 48), (88, 41), (100, 38), (113, 41), (123, 48)],
    "ears": [(60, 77), (60, 88), (66, 98)],
    "neck": [(84, 127), (100, 130), (116, 127)],
}.items():
    groups = [inked(A, face, 4)]
    if name != "neck":
        groups.append(inked(A, features, 3))
    else:
        # Rear view: hairline above the nape, no chin or front collar.
        groups = [inked(A, [curve((84, 140), (84, 109), (116, 109), (116, 140)),
                           curve((84, 140), (54, 150), (48, 159)),
                           curve((116, 140), (146, 150), (152, 159)), *face[4:]], 4),
                  solid(A, [poly([(83, 114), (70, 92), (66, 68), (71, 51), (82, 40),
                                 (100, 36), (118, 40), (129, 51), (134, 68), (130, 92), (117, 114)])])]
    if name == "ears":
        groups.append(inked(G, [curve((140, 77), (140, 88), (134, 98))], 6))
    emit(name, groups, trace, True)

hand = curve((78, 167), (78, 145), (48, 101), (48, 94), (55, 91), (75, 111),
             (66, 60), (68, 53), (75, 52), (81, 59), (88, 90), (86, 43), (91, 37),
             (98, 39), (100, 45), (103, 88), (109, 49), (115, 45), (122, 50), (118, 95),
             (131, 68), (138, 67), (142, 74), (134, 110), (125, 141), (125, 167))
emit("hands", [inked(A, [hand, curve((80, 117), (92, 122), (99, 131))], 4)], [(78, 146), (125, 146)], True)
emit("arms", [inked(A, [curve((41, 107), (54, 132), (71, 145), (91, 140), (122, 84),
      (149, 69), (162, 50), (154, 46), (131, 58), (135, 45), (128, 43), (109, 66), (75, 106), (67, 89)),
      line(109, 66, 122, 84), line(41, 107, 67, 89)], 4)],
      [(112, 84), (81, 134), (70, 136), (60, 126)], True)
emit("feet", [inked(A, [curve((61, 52), (64, 90), (50, 132), (51, 145), (60, 151), (99, 147),
      (130, 152), (160, 149), (162, 139), (152, 132), (139, 132), (99, 101), (99, 52)),
      curve((68, 115), (76, 121), (83, 115)), line(145, 146, 158, 144)], 4)],
     [(147, 135), (133, 133), (97, 106), (82, 109), (66, 103), (53, 132), (57, 146)], True)
