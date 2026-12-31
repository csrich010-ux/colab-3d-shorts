"""小物。関数の名前がそのまま台本で使える種類の名前になる。"""
import math

import looks as L

S, C = math.sin, math.cos


class Prop:
    def __init__(self, name, kind, root, spec):
        self.name, self.kind, self.root = name, kind, root
        self.g = L.empty(name + "_g", root)
        self.parts, self.move, self.since = {}, "still", 0.0
        self.color = spec.get("color")
        self.text = spec.get("text", "")
        self.spec = spec
        BUILD[kind](self)

    def m(self, default, **kw):
        return L.mat(self.color or default, **kw)

    def add(self, mesh, at=(0, 0, 0), rot=(0, 0, 0), m=None, parent=None):
        return L.add(self.name, mesh, parent or self.g, at, rot, m)

    def act(self, move, t):
        if move != self.move:
            self.move, self.since = move, t

    def update(self, t):
        a, g = t - self.since, self.g
        loc, rot, k = [0, 0, 0], [0, 0, 0], [1, 1, 1]
        mv = self.move
        if mv == "ring":
            w = S(t * 70)
            loc, rot = [0.012 * w, 0, 0.05 * abs(S(t * 16))], [0, 9 * w, 0]
        elif mv == "hop":
            j = abs(S(t * 7))
            loc, k = [0, 0, 0.22 * j], [1.08 - 0.12 * j, 1.08 - 0.12 * j, 0.88 + 0.16 * j]
        elif mv == "float":
            loc, rot = [0, 0, 0.09 * S(t * 1.7)], [2.5 * S(t * 1.1), 3 * S(t * 1.4), 0]
        elif mv == "drift":
            loc, rot = [0.10 * S(t * 0.7), 0, 0.12 * S(t * 0.9)], [6 * S(t * 0.8), 10 * S(t * 0.6), 8 * S(t * 0.5)]
        elif mv == "shake":
            loc, rot = [0.02 * S(t * 47), 0.012 * S(t * 61), 0.02 * abs(S(t * 53))], [0.8 * S(t * 43), 1.2 * S(t * 51), 0]
        elif mv == "fly":
            e = a * a * 1.9
            loc, rot = [0.03 * S(t * 40), 0, e], [0, 2 * S(t * 33), 0]
        elif mv == "arrive":
            e = math.exp(-a * 4.2)
            loc = [0, 0, 2.6 * e * max(0, C(a * 5))]
        elif mv == "spin":
            rot = [0, 0, t * 200]
        elif mv == "pop":
            q = 1 - math.exp(-a * 9) * C(a * 17)
            k = [max(0.001, q)] * 3
        elif mv == "squash":
            q = math.exp(-a * 6) * C(a * 22)
            k = [1 + 0.35 * q, 1 + 0.35 * q, max(0.2, 1 - 0.55 * q)]
        elif mv == "gone":
            k = [0.0001] * 3
        g.location, g.scale = loc, k
        g.rotation_euler = [math.radians(v) for v in rot]
        for f in self.parts.get("flames", []):
            on = mv in ("fly", "shake") or self.parts.get("lit")
            q = (0.85 + 0.25 * S(t * 60 + f.location.x * 9)) if on else 0.0001
            f.scale = (q ** 0.5, q ** 0.5, q)
        for i, (ob, r1, r2, r3) in enumerate(self.parts.get("sheets", [])):
            if mv == "burst":
                q = a * (3.2 + 5 * r1)
                an, up = r2 * math.tau, (r3 - 0.25) * 1.5
                ob.location = (q * C(an), q * S(an) * 0.6, 0.8 + q * up - 1.2 * a * a)
            elif mv == "storm":
                an, r = r2 * math.tau + t * (5 + 4 * r1), 0.95 + 1.0 * r3
                ob.location = (r * C(an), r * S(an) * 0.8 + 0.3, (r1 * 3 + t * (1.6 + r3)) % 3.0)
            else:
                ob.location = ((r1 - 0.5) * 5, (r2 - 0.5) * 3 + 0.4, 3.6 - (r3 * 3.6 + a * 1.3) % 3.7)
            ob.rotation_euler = (t * (4 + 9 * r1) + i, t * (3 + 8 * r2), i)
        for i, ob in enumerate(self.parts.get("rings", [])):
            q = (a * 2.2 + i / 4) % 1.0
            ob.location = (0, -0.5 - 1.9 * q, 0)
            ob.scale = [max(0.001, (0.12 + 1.5 * q) * (1 if mv == "pulse" else 0))] * 3
        for r in self.parts.get("rotor", []):
            r.rotation_euler.z = t * 38


def alarm(p):
    """顔のついた目覚まし時計。"""
    body, brass = p.m("red", rough=0.3, coat=0.6), L.mat("yellow", 0.25, metal=0.7)
    p.add(L.cyl(0.16, 0.12), (0, 0.06, 0.20), (90, 0, 0), body)
    p.add(L.cyl(0.135, 0.02), (0, -0.055, 0.20), (90, 0, 0), L.mat("white", 0.5))
    for s in (1, -1):
        p.add(L.blob(0.07, 0.07, 0.055, keep=lambda x, y, z: z > -0.012), (s * 0.095, 0, 0.365), (0, s * 28, 0), brass)
        p.add(L.cyl(0.018, 0.10, 0.012), (s * 0.10, 0, 0.0), (0, s * -16, 0), brass)
        p.add(L.blob(0.016, 0.008, 0.023), (s * 0.048, -0.078, 0.225), m=L.mat("black", 0.1, coat=1.0))
    p.add(L.blob(0.02, 0.02, 0.028), (0, 0, 0.385), m=brass)
    p.add(L.blob(0.024, 0.008, 0.017), (0, -0.078, 0.175), m=L.mat("#7d2430", 0.5))
    for a, r in ((-32, 0.075), (64, 0.10)):
        q = math.radians(a)
        L.tube([(0, -0.079, 0.20), (r * S(q), -0.079, 0.20 + r * C(q))], 0.006, L.mat("black", 0.4), p.g)


def propeller(p):
    alarm(p)
    L.tube([(0, 0, 0.38), (0, 0, 0.50)], 0.012, L.mat("gray", 0.3, metal=0.8), p.g)
    r = L.empty("rotor", p.g, (0, 0, 0.50))
    for s in (1, -1):
        p.add(L.blob(0.17, 0.035, 0.010), (s * 0.17, 0, 0), (12 * s, 0, 0), L.mat("sky", 0.4), r)
    p.parts["rotor"] = [r]


def bed(p):
    wood, sheet = L.mat("wood", 0.5, coat=0.2), L.mat("white", 0.85)
    quilt = p.m("blue", rough=0.9)
    p.add(L.box(1.30, 1.95, 0.20, 0.05), (0, 0, 0.26), m=wood)
    p.add(L.box(1.22, 1.88, 0.24, 0.09), (0, 0, 0.44), m=sheet)
    p.add(L.box(1.36, 0.11, 1.00, 0.05), (0, 0.98, 0.56), m=wood)
    p.add(L.box(1.36, 0.10, 0.50, 0.04), (0, -0.98, 0.32), m=wood)
    p.add(L.blob(0.48, 0.14, 0.27, 2.8), (0, 0.80, 0.80), (-14, 0, 0), sheet)
    p.add(L.blob(0.69, 0.80, 0.14, 4.0), (0, -0.22, 0.60), m=quilt)
    p.add(L.blob(0.38, 0.60, 0.20, 2.6), (0, -0.10, 0.66), m=quilt)
    p.add(L.blob(0.66, 0.10, 0.075, 3.0), (0, 0.42, 0.69), m=L.mat("white", 0.9))
    for x, y in ((0.58, 0.9), (-0.58, 0.9), (0.58, -0.92), (-0.58, -0.92)):
        p.add(L.cyl(0.045, 0.18), (x, y, 0), m=wood)


def rocketbed(p):
    bed(p)
    fl = []
    for s in (1, -1):
        p.add(L.cyl(0.17, 0.85, seg=32, r2=0.03), (s * 0.86, 0.15, 0.02), m=L.mat("white", 0.3, coat=0.5))
        p.add(L.cyl(0.172, 0.12), (s * 0.86, 0.15, 0.62), m=L.mat("red", 0.3, coat=0.5))
        p.add(L.blob(0.17, 0.17, 0.32, 2.0, keep=lambda x, y, z: z > 0), (s * 0.86, 0.15, 0.86), m=L.mat("red", 0.3, coat=0.5))
        p.add(L.cyl(0.13, 0.12, 0.08), (s * 0.86, 0.15, -0.08), m=L.mat("gray", 0.3, metal=0.8))
        for r, c, h, st in ((0.13, "orange", 0.75, 7), (0.075, "#fff0a8", 0.45, 14)):
            f = p.add(L.blob(r, r, h, 1.6, 0.0, keep=None), (s * 0.86, 0.15, -0.08), m=L.mat(c, 0.6, glow=st))
            for v in f.data.vertices:
                v.co.z -= h * 0.75
            fl.append(f)
        p.add(L.box(0.14, 0.10, 0.10), (s * 0.70, 0.15, 0.30), m=L.mat("gray", 0.4, metal=0.6))
    p.parts["flames"] = fl


def balloonbed(p):
    bed(p)
    cols = ["red", "yellow", "mint", "pink", "sky", "orange", "purple"]
    for i in range(13):
        a = i * 2.399
        r = 0.23 * math.sqrt(i)
        x, y, z = r * C(a), 0.95 + r * S(a) * 0.6, 2.75 - 0.07 * i + 0.10 * S(i * 2.1)
        p.add(L.blob(0.25, 0.25, 0.31, 2.1, -0.06), (x, y, z), m=L.mat(cols[i % 7], 0.18, coat=1.0))
        L.tube([(x, y, z - 0.31), (0.1 * S(i), 0.98, 1.06)], 0.005, L.mat("white", 0.8), p.g)


def desk(p):
    m = p.m("wood", rough=0.5, coat=0.2)
    p.add(L.box(1.5, 0.7, 0.07), (0, 0, 0.62), m=m)
    for x in (-0.66, 0.66):
        p.add(L.box(0.08, 0.6, 0.60), (x, 0, 0.30), m=m)


def workdesk(p):
    """事務机。heat: 0〜3 でキーボードが熱くなる。rocket: true で飛べる。"""
    heat = p.spec.get("heat", 0)
    top, side = L.mat("#e9edf0", 0.4, coat=0.2), L.mat("#aab6bf", 0.5)
    p.add(L.box(1.55, 0.72, 0.06, 0.02), (0, 0, 0.62), m=top)
    p.add(L.box(1.45, 0.05, 0.46, 0.015), (0, -0.26, 0.36), m=side)
    for x in (-0.70, 0.70):
        p.add(L.box(0.07, 0.62, 0.60, 0.02), (x, 0, 0.30), m=side)
    glow = [("black", 0), ("orange", 1.0), ("#ff3b1f", 2.2), ("#4fd8ff", 2.0)][heat]
    p.add(L.box(0.62, 0.22, 0.035, 0.012), (0, 0.06, 0.668), m=L.mat("#3a3f4b", 0.5))
    for r in range(3):
        for c in range(9):
            p.add(L.box(0.052, 0.052, 0.022, 0.006), (-0.256 + c * 0.064, -0.004 + r * 0.064, 0.692), m=L.mat(glow[0] if heat else "white", 0.5, glow=glow[1]))
    p.add(L.box(0.40, 0.03, 0.27, 0.02), (-0.50, 0.16, 0.86), (0, 0, 28), L.mat("black", 0.3))
    p.add(L.box(0.36, 0.006, 0.23, 0.01), (-0.492, 0.144, 0.86), (0, 0, 28), L.mat(glow[0] if heat else "sky", 0.4, glow=max(1.2, glow[1])))
    p.add(L.cyl(0.03, 0.10), (-0.50, 0.17, 0.64), m=L.mat("gray", 0.4))
    fl = []
    if heat >= 2:
        for i in range(7):
            for r, c, h, st in ((0.055, "#ff7a1f" if heat == 2 else "#39c8ff", 0.20, 2.6), (0.030, "#fff0a8" if heat == 2 else "#c8f6ff", 0.12, 4)):
                f = p.add(L.blob(r, r * 0.7, h, 1.6), (-0.30 + i * 0.10, 0.20, 0.68), m=L.mat(c, 0.6, glow=st))
                for v in f.data.vertices:
                    v.co.z += h * 0.8
                fl.append(f)
        p.parts["lit"] = True
    if p.spec.get("rocket"):
        for s in (1, -1):
            p.add(L.cyl(0.15, 0.62, seg=32, r2=0.03), (s * 0.95, 0, 0.12), m=L.mat("white", 0.3, coat=0.5))
            p.add(L.blob(0.15, 0.15, 0.26, 2.0, keep=lambda x, y, z: z > 0), (s * 0.95, 0, 0.73), m=L.mat("red", 0.3, coat=0.5))
            for r, c, h, st in ((0.13, "orange", 0.75, 7), (0.075, "#fff0a8", 0.45, 14)):
                f = p.add(L.blob(r, r, h, 1.6), (s * 0.95, 0, 0.06), m=L.mat(c, 0.6, glow=st))
                for v in f.data.vertices:
                    v.co.z -= h * 0.75
                fl.append(f)
        p.parts["lit"] = True
    p.parts["flames"] = fl


def papers(p):
    """書類の山。level で高さが変わる。"""
    import random
    rnd, n = random.Random(5), int(p.spec.get("level", 14))
    z = 0.0
    for i in range(n):
        h = rnd.uniform(0.035, 0.06)
        p.add(L.box(0.34, 0.25, h, 0.006), (rnd.uniform(-.02, .02), rnd.uniform(-.02, .02), z + h / 2), (0, 0, rnd.uniform(-11, 11)),
              L.mat(rnd.choice(["#ffffff", "#f3eee0", "#ffffff", "#dfe9f5"]), 0.8))
        if i % 4 == 1:
            p.add(L.box(0.05, 0.02, 0.012, 0.002), (rnd.uniform(-.1, .1), -0.135, z + h / 2), m=L.mat(rnd.choice(["red", "yellow", "sky"]), 0.6))
        z += h


def rings(p):
    """声の波。do に pulse を書くと広がる。"""
    p.parts["rings"] = [p.add(L.torus(0.5, 0.022), rot=(90, 0, 0), m=L.mat(p.color or "yellow", 0.5, glow=1.2)) for _ in range(4)]


def paperstorm(p):
    """飛び散る書類。do に storm / burst / rain を書く。"""
    import random
    rnd = random.Random(8)
    p.parts["sheets"] = [(p.add(L.box(0.21, 0.15, 0.004, 0), m=L.mat("white" if i % 5 else "#ffe08a", 0.8)), rnd.random(), rnd.random(), rnd.random())
                         for i in range(int(p.spec.get("level", 70)))]


def table(p):
    m = p.m("wood", rough=0.5, coat=0.2)
    p.add(L.cyl(0.30, 0.05), (0, 0, 0.50), m=m)
    p.add(L.cyl(0.045, 0.50), (0, 0, 0.0), m=m)
    p.add(L.cyl(0.18, 0.04), (0, 0, 0.0), m=m)


def laptop(p):
    p.add(L.box(0.46, 0.32, 0.025, 0.01), (0, 0, 0.0125), m=L.mat("gray", 0.35, metal=0.5))
    p.add(L.box(0.46, 0.02, 0.30, 0.01), (0, 0.18, 0.165), (-12, 0, 0), L.mat("gray", 0.35, metal=0.5))
    p.add(L.box(0.42, 0.006, 0.26, 0.004), (0, 0.166, 0.165), (-12, 0, 0), L.mat("sky", 0.4, glow=1.5))


def phone(p):
    p.add(L.box(0.20, 0.03, 0.38, 0.03), (0, 0, 0.20), m=L.mat("black", 0.2, coat=1.0))
    p.add(L.box(0.175, 0.006, 0.33, 0.015), (0, -0.016, 0.20), m=p.m("sky", glow=1.2))
    if p.text:
        L.label(p.text, 0.055, L.mat("black"), p.g, (0, -0.024, 0.20), depth=0.002)


def rocket(p):
    p.add(L.blob(0.28, 0.28, 0.85, 2.2), (0, 0, 0.95), m=L.mat("white", 0.3, coat=0.5))
    p.add(L.blob(0.29, 0.29, 0.87, 2.2, keep=lambda x, y, z: z > 0.42), (0, 0, 0.95), m=p.m("red", rough=0.3, coat=0.5))
    p.add(L.torus(0.115, 0.03), (0, -0.265, 1.12), (90, 0, 0), L.mat("gray", 0.3, metal=0.8))
    p.add(L.blob(0.105, 0.02, 0.105), (0, -0.262, 1.12), m=L.mat("sky", 0.1, coat=1.0))
    for i in range(3):
        a = math.radians(90 + 120 * i)
        p.add(L.blob(0.20, 0.035, 0.26, 2.4), (0.27 * C(a), 0.27 * S(a), 0.32), (0, 0, math.degrees(a)), p.m("red", rough=0.3, coat=0.5))
    f = p.add(L.blob(0.16, 0.16, 0.7, 1.6), (0, 0, 0.12), m=L.mat("orange", 0.6, glow=7))
    for v in f.data.vertices:
        v.co.z -= 0.5
    p.parts["flames"] = [f]


def parcel(p):
    p.add(L.box(0.62, 0.52, 0.46, 0.02), (0, 0, 0.23), m=p.m("#c99b66", rough=0.8))
    p.add(L.box(0.10, 0.53, 0.47, 0.008), (0, 0, 0.23), m=L.mat("beige", 0.4))


def plant(p):
    p.add(L.cyl(0.13, 0.24, 0.17), (0, 0, 0), m=p.m("orange", rough=0.7))
    for i in range(11):
        a = i * 2.4
        L.tube(L.arc((0, 0, 0.22), (0.26 * C(a), 0.26 * S(a), 0.62 + 0.13 * S(i * 3.1)), (0, 0, 0.12)), 0.012, L.mat("green", 0.6), p.g)
        p.add(L.blob(0.075, 0.12, 0.018), (0.28 * C(a), 0.28 * S(a), 0.62 + 0.13 * S(i * 3.1)), (-20, 0, math.degrees(a) - 90), L.mat("green", 0.5))


def lamp(p):
    p.add(L.cyl(0.12, 0.03), m=L.mat("wood", 0.5))
    p.add(L.cyl(0.016, 0.30), m=L.mat("wood", 0.5))
    p.add(L.cyl(0.17, 0.20, 0.11, r2=0.006), (0, 0, 0.26), m=L.mat("#ffe2a0", 0.8, glow=1.6))


def mug(p):
    m = p.m("white", rough=0.2, coat=0.8)
    p.add(L.cyl(0.07, 0.15), m=m)
    p.add(L.torus(0.042, 0.012), (0.082, 0, 0.075), (90, 0, 0), m)
    p.add(L.cyl(0.060, 0.004), (0, 0, 0.148), m=L.mat("brown", 0.2))


def cup(p):
    """カップ麺。"""
    p.add(L.cyl(0.13, 0.30, 0.18), m=L.mat("white", 0.5))
    p.add(L.cyl(0.150, 0.13, 0.170), (0, 0, 0.085), m=p.m("red", rough=0.5))
    p.add(L.cyl(0.19, 0.018), (0, 0, 0.295), m=L.mat("beige", 0.4))


def sign(p):
    p.add(L.cyl(0.03, 1.2), m=L.mat("gray", 0.4, metal=0.5))
    p.add(L.box(1.1, 0.05, 0.5, 0.03), (0, -0.03, 1.2), m=p.m("blue", rough=0.5))
    if p.text:
        L.label(p.text, min(0.26, 1.5 / max(4, len(p.text))), L.mat("white", 0.5), p.g, (0, -0.062, 1.2))


def flag(p):
    p.add(L.cyl(0.018, 1.25), m=L.mat("gray", 0.3, metal=0.7))
    p.add(L.box(0.58, 0.02, 0.36, 0.008), (0.30, 0, 1.05), (0, 3, 0), p.m("red", rough=0.7))


def star(p):
    p.add(L.blob(0.2, 0.2, 0.2), m=p.m("yellow", glow=2.5))


def car(p):
    m = p.m("yellow", rough=0.25, coat=1.0)
    p.add(L.blob(0.55, 1.05, 0.30, 3.6), (0, 0, 0.45), m=m)
    p.add(L.blob(0.46, 0.58, 0.32, 3.2, 0.2), (0, 0.1, 0.82), m=m)
    p.add(L.blob(0.40, 0.605, 0.20, 3.2, 0.2), (0, 0.1, 0.86), m=L.mat("#22303f", 0.08, coat=1.0))
    for x in (-0.5, 0.5):
        for y in (-0.62, 0.62):
            p.add(L.cyl(0.21, 0.16), (x - 0.08, y, 0.21), (0, 90, 0), L.mat("black", 0.7))
        p.add(L.blob(0.09, 0.03, 0.08), (x * 0.68, -1.03, 0.48), m=L.mat("#fff3c8", 0.3, glow=3))


BUILD = {f.__name__: f for f in (workdesk, papers, paperstorm, rings, alarm, propeller, bed, rocketbed, balloonbed, desk, table, laptop, phone, rocket, parcel, plant,
                                 lamp, mug, cup, sign, flag, star, car)}
