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
        elif mv == "fall":      # from の高さから to まで落ちて、press まで押しこむ
            sp, q = self.spec, 1 / self.root.scale.z
            top, end, low, sec = sp.get("from", 4) * q, sp.get("to", 0) * q, sp.get("press", sp.get("to", 0)) * q, sp.get("time", 0.5)
            if a < sec:
                loc, rot = [0, 0, top + (end - top) * (a / sec) ** 1.7], [1.2 * S(t * 31), 1.0 * S(t * 27), 0]
            else:
                q = a - sec
                loc = [0, 0, low + (end - low) * math.exp(-q * 34) + 0.05 * math.exp(-q * 9) * abs(S(q * 32))]
        elif mv == "rise":
            loc = [0, 0, (self.spec.get("press", self.spec.get("to", 0)) + 30 * a * a) / self.root.scale.z]
        elif mv == "launch":
            rot, loc = [0, 5 * S(t * 33), 260 * a], [0.02 * S(t * 40), 0, 0.3 * a + 7.5 * a * a]
        elif mv == "away":      # 空のかなたへ小さくなる
            q = max(0.02, 1 - a / 0.95) ** 1.5
            loc, rot, k = [1.1 * a, 0, 1.5 * a], [120 * a, 0, 420 * a], [q] * 3
        elif mv == "gone":
            k = [0.0001] * 3
        g.location, g.scale = loc, k
        g.rotation_euler = [math.radians(v) for v in rot]
        for f in self.parts.get("flames", []):
            on = mv in ("fly", "shake", "launch", "away") or self.parts.get("lit")
            q = (0.85 + 0.25 * S(t * 60 + f.location.x * 9)) if on else 0.0001
            f.scale = (q ** 0.5, q ** 0.5, q)
        for i, (ob, r1, r2, r3) in enumerate(self.parts.get("sheets", [])):
            if mv == "party":       # クラッカー。上がって、ひらひら落ちる
                an, q = r2 * math.tau, 1 - math.exp(-a * 3.4)
                ob.location = ((0.5 + 2.3 * r1) * q * C(an), (0.3 + 1.2 * r1) * q * S(an) - 0.3, 0.5 + (0.9 + 2.0 * r3) * q - 0.55 * max(0, a - 0.3) ** 1.3)
            elif mv == "burst":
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
        for ob, r1, r2, r3 in self.parts.get("chunks", []):
            an, v = r2 * math.tau, 2.2 + 6.5 * r1
            on = mv == "burst"
            z = (1.5 + 7.5 * r3) * a - 7.5 * a * a if on else 0
            ob.location = (v * a * C(an), v * a * S(an) * 0.7, max(0.05, z)) if on else (0, 0, -50)
            if z > 0.05 and on:
                ob.rotation_euler = (a * 9 * r1, a * 8 * r2, a * 7 * r3)
        for ob, r1, r2, r3 in self.parts.get("puffs", []):
            an, q = r2 * math.tau, 1 - math.exp(-a * (2.2 + r1))
            size = (0.18 + 0.75 * r3) * (0.3 + q) * max(0.0, 1 - max(0, a - 0.12) / ((0.5 + 0.8 * r1) * self.spec.get("life", 1))) if mv == "burst" else 0
            ob.location = ((0.9 + 2.6 * r1) * q * C(an), (0.7 + 1.8 * r1) * q * S(an), 0.25 + 1.3 * r3 * q + 0.35 * a)
            ob.scale = [max(0.001, size)] * 3
        if self.parts.get("door"):
            q = 1 - math.exp(-a * 15) * math.cos(a * 19)
            self.parts["door"].rotation_euler.z = math.radians(118 * (q if mv == "open" else 0))
        for ob, at, i in self.parts.get("foam", []):
            ob.location = (at[0] + 0.05 * S(t * 9 + i), at[1], at[2] + 0.07 * S(t * 12 + i * 1.9))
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


def hanko(p):
    """ハンコ。text が印の文字。style は wood / steel / gold / giant。大きさは size で変える。"""
    style, text = p.spec.get("style", "wood"), p.text or "却下"
    body, trim = {"wood": (L.mat("#b9743a", 0.35, coat=0.6), L.mat("#8a4f24", 0.4, coat=0.5)),
                  "steel": (L.mat("#aeb6c0", 0.28, metal=0.9), L.mat("#4b525d", 0.35, metal=0.8)),
                  "gold": (L.mat("#f3bf3a", 0.22, metal=0.8, coat=0.4), L.mat("#c98a1c", 0.3, metal=0.8)),
                  "giant": (L.mat("#2b2730", 0.35, coat=0.7), L.mat("#d9a62e", 0.28, metal=0.8))}[style]
    ink = L.mat(p.color or ("#e0261c" if text != "承認" else "#e8431f"), 0.5, glow=1.6 if style == "giant" else 0.5)
    p.add(L.box(1.0, 1.0, 0.10, 0.02), (0, 0, 0.05), m=ink)
    p.add(L.box(1.06, 1.06, 0.62, 0.05), (0, 0, 0.42), m=body)
    p.add(L.box(1.12, 1.12, 0.09, 0.03), (0, 0, 0.17), m=trim)
    p.add(L.box(1.12, 1.12, 0.09, 0.03), (0, 0, 0.71), m=trim)
    p.add(L.cyl(0.24, 0.62, 0.17), (0, 0, 0.73), m=body)
    p.add(L.blob(0.30, 0.30, 0.26), (0, 0, 1.44), m=trim)
    pale = L.mat("#fff3e4", 0.5, glow=1.4)
    L.fit(text, 0.84, 0.80, pale, p.g, (0, 0, -0.004), (180, 0, 0), 0.004)
    for a in (0, 90, -90):
        q = math.radians(a)
        L.fit(text, 0.86, 0.44, L.mat("#ffffff", 0.5, glow=0.7), p.g, (0.536 * S(q), -0.536 * C(q), 0.43), (90, 0, a), 0.004)


def bossdesk(p):
    """えらい人の机。text は名札。"""
    m, dark = p.m("#7b4526", rough=0.3, coat=0.7), L.mat("#54301b", 0.35, coat=0.5)
    p.add(L.box(1.50, 0.70, 0.08, 0.025), (0, 0, 0.66), m=m)
    p.add(L.box(1.38, 0.06, 0.60, 0.02), (0, -0.26, 0.32), m=dark)
    for x in (-0.64, 0.64):
        p.add(L.box(0.14, 0.60, 0.62, 0.02), (x, 0, 0.31), m=m)
    p.add(L.box(1.10, 0.02, 0.42, 0.01), (0, -0.295, 0.34), m=m)
    if p.text:
        p.add(L.box(0.40, 0.10, 0.13, 0.015), (0.42, -0.24, 0.765), m=L.mat("#1f1d24", 0.3, coat=0.8))
        L.fit(p.text, 0.32, 0.095, L.mat("#ffd878", 0.4, glow=0.6), p.g, (0.42, -0.293, 0.768), depth=0.002)


def chair(p):
    """革の椅子。rocket: true で炎が出る。"""
    skin, met = p.m("#3a2a2c", rough=0.35, coat=0.6), L.mat("gray", 0.3, metal=0.8)
    p.add(L.blob(0.36, 0.34, 0.09, 3.4), (0, 0, 0.34), m=skin)
    p.add(L.blob(0.40, 0.09, 0.56, 3.6), (0, 0.33, 0.84), (-6, 0, 0), skin)
    for s in (1, -1):
        p.add(L.blob(0.06, 0.24, 0.05, 3), (s * 0.40, 0, 0.55), m=skin)
        p.add(L.cyl(0.025, 0.2), (s * 0.40, 0.05, 0.34), m=met)
    p.add(L.cyl(0.05, 0.26), (0, 0, 0.06), m=met)
    p.add(L.cyl(0.30, 0.05), (0, 0, 0.01), m=met)
    if p.spec.get("rocket"):
        fl = []
        for r, c, h, st in ((0.24, "orange", 1.05, 7), (0.13, "#fff0a8", 0.65, 14)):
            f = p.add(L.blob(r, r, h, 1.6), (0, 0, 0.02), m=L.mat(c, 0.6, glow=st))
            for v in f.data.vertices:
                v.co.z -= h * 0.8
            fl.append(f)
        p.parts["flames"] = fl


def letter(p):
    """紙1枚。text が題名、seal を書くと赤い印が押される。flat: true で寝かせる。"""
    g = L.empty("sheet", p.g, rot=(-90 if p.spec.get("flat") else 0, 0, 0))
    p.add(L.box(0.36, 0.008, 0.48, 0), m=L.mat("#fffdf6", 0.8), parent=g)
    L.fit(p.text, 0.29, 0.10, L.mat("#1d1d24", 0.6), g, (0, -0.006, 0.160), depth=0.001)
    for i in range(4):
        p.add(L.box(0.26 - 0.05 * (i == 3), 0.003, 0.010, 0), (-0.025 * (i == 3), -0.005, 0.06 - i * 0.048), m=L.mat("#aab0b8", 0.8), parent=g)
    if p.spec.get("seal"):
        red = L.mat("#dc2a1c", 0.5, glow=0.5)
        r = L.empty("seal", g, (0.05, -0.009, -0.12), (0, 12, 0))
        for x, z, w, h in ((0, 0.075, 0.25, 0.014), (0, -0.075, 0.25, 0.014), (0.125, 0, 0.014, 0.164), (-0.125, 0, 0.014, 0.164)):
            p.add(L.box(w, 0.003, h, 0), (x, 0, z), m=red, parent=r)
        L.fit(p.spec["seal"], 0.215, 0.115, red, r, (0, -0.001, 0), depth=0.001)


def confetti(p):
    """紙ふぶき。do に party / rain を書く。"""
    import random
    rnd = random.Random(12)
    cols = ["red", "yellow", "sky", "pink", "mint", "orange", "white"]
    p.parts["sheets"] = [(p.add(L.box(0.085, 0.055, 0.004, 0), m=L.mat(cols[i % 7], 0.6, glow=0.25)), rnd.random(), rnd.random(), rnd.random())
                         for i in range(int(p.spec.get("level", 110)))]


def blast(p):
    """がれきと土けむり。do に burst を書く。"""
    import random
    rnd = random.Random(21)
    for i in range(int(p.spec.get("level", 46))):
        q = rnd.uniform(0.08, 0.34)
        ob = p.add(L.box(q, q * rnd.uniform(.5, 1.1), q * rnd.uniform(.4, .9), 0.02), m=L.mat(rnd.choice(["#b9b2a6", "#8f8a86", "#d8cfbf", "#7b4526"]), 0.9))
        p.parts.setdefault("chunks", []).append((ob, rnd.random(), rnd.random(), rnd.random()))
    for i in range(int(p.spec.get("smoke", 34))):
        ob = p.add(L.blob(0.62, 0.62, 0.52, 2.0, cuts=8), m=L.mat("#efe6d6", 1.0))
        p.parts.setdefault("puffs", []).append((ob, rnd.random(), rnd.random(), rnd.random()))


def surfboard(p):
    p.add(L.blob(0.30, 1.05, 0.045, 2.2), (0, 0, 0.05), (0, 0, 78), p.m("#ff5a4a", rough=0.2, coat=1.0))
    p.add(L.blob(0.07, 1.04, 0.047, 2.2), (0, 0, 0.053), (0, 0, 78), L.mat("white", 0.2, coat=1.0))


def wave(p):
    """大きな波。"""
    p.add(L.blob(3.4, 1.0, 1.75, 2.2, 0.1), (0.2, 1.0, 0.1), (24, -9, 0), L.mat("#18a7c9", 0.12, coat=1.0))
    p.add(L.blob(3.1, 0.7, 1.25, 2.2, 0.1), (0.4, 0.5, 0.0), (18, -9, 0), L.mat("#4ed0dc", 0.12, coat=1.0))
    fl = []
    for i in range(24):
        x = -2.9 + i * 0.25
        r = 0.20 + 0.10 * S(i * 2.3)
        fl.append(p.add(L.blob(r, r, r * 0.8, cuts=6), (x, 0.62 + 0.12 * S(i * 1.7), 1.60 - 0.10 * abs(x) + 0.16 * x * 0.9), m=L.mat("#ffffff", 0.9)))
    for i in range(14):
        r = 0.10 + 0.06 * S(i * 3.1)
        fl.append(p.add(L.blob(r, r, r * 0.7, cuts=6), (-1.7 + i * 0.12, -0.10 - 0.10 * S(i * 2.1), 0.10 + 0.24 * abs(S(i * 1.3))), m=L.mat("#ffffff", 0.9)))
    p.parts["foam"] = [(f, tuple(f.location), i) for i, f in enumerate(fl)]


def lounger(p):
    m, st = L.mat("white", 0.4), p.m("#ffb42e", rough=0.8)
    p.add(L.box(0.74, 1.10, 0.09, 0.03), (0, -0.42, 0.30), m=st)
    p.add(L.box(0.74, 0.92, 0.09, 0.03), (0, 0.42, 0.56), (40, 0, 0), st)
    for x in (-0.32, 0.32):
        for y in (-0.85, 0.1):
            p.add(L.cyl(0.03, 0.28), (x, y, 0), m=m)
    p.add(L.blob(0.24, 0.10, 0.15, 2.6), (0, 0.62, 0.86), (-46, 0, 0), L.mat("white", 0.9))


def parasol(p):
    p.add(L.cyl(0.03, 2.3), m=L.mat("white", 0.4))
    for i in range(8):
        a0 = i * math.tau / 8
        def keep(x, y, z, a0=a0):
            return z > 0 and a0 <= math.atan2(y, x) % math.tau < a0 + math.tau / 8
        ob = p.add(L.blob(1.15, 1.15, 0.52, 2.0, cuts=31, keep=keep), (0, 0, 1.85), m=L.mat("red" if i % 2 else "white", 0.7))
        ob.modifiers.new("t", "SOLIDIFY").thickness = 0.02


def cocktail(p):
    p.add(L.cyl(0.075, 0.20, 0.10), m=p.m("#ff7a3d", rough=0.1, coat=1.0, glow=0.5))
    p.add(L.cyl(0.10, 0.05, 0.105), (0, 0, 0.19), m=L.mat("#ffd23d", 0.1, coat=1.0, glow=0.5))
    L.tube([(0.02, 0, 0.1), (0.07, -0.02, 0.38)], 0.010, L.mat("pink", 0.4), p.g)
    p.add(L.cyl(0.065, 0.018), (-0.09, -0.02, 0.24), (90, 20, 0), L.mat("yellow", 0.4))


def floatring(p):
    m = [L.mat("red", 0.3, coat=0.8), L.mat("white", 0.3, coat=0.8)]
    p.add(L.torus(0.36, 0.11), m=m[1])
    for i in range(4):
        a = math.radians(45 + 90 * i)
        p.add(L.blob(0.14, 0.135, 0.13, 2.6), (0.36 * C(a), 0.36 * S(a), 0), (0, 0, math.degrees(a)), m[0])


def twinkle(p):
    """きらっと光る星。do に pop を書く。"""
    m = L.mat("#fff7c8", 0.4, glow=9)
    for w, h in ((0.5, 0.055), (0.055, 0.5), (0.13, 0.13)):
        p.add(L.blob(w, 0.05, h, 1.3), m=m)


def bubble(p):
    """飛んでくるセリフ。text が中の文字。"""
    n = max(3, len(p.text))
    w = 0.30 * n + 0.34
    p.add(L.box(w, 0.16, 0.62, 0.14), (0, 0, 0), m=p.m("white", rough=0.35, coat=0.6))
    p.add(L.box(w + 0.09, 0.10, 0.71, 0.17), (0, 0.05, 0), m=L.mat("#1b1b22", 0.4))
    p.add(L.cyl(0.13, 0.34, 0.005), (w * 0.26, 0.0, -0.26), (180, -24, 0), p.m("white", rough=0.35, coat=0.6))
    L.fit(p.text, w - 0.26, 0.34, L.mat("#d8231a", 0.4, glow=0.5), p.g, (0, -0.084, 0), depth=0.006)


def locker(p):
    """そうじ用具入れ。do に open を書くと開く。"""
    m, dark = p.m("#7f97a5", rough=0.35, coat=0.3), L.mat("#2d3840", 0.7)
    for x in (-0.55, 0.55):
        p.add(L.box(0.05, 0.86, 2.1, 0.01), (x, 0, 1.05), m=m)
    p.add(L.box(1.15, 0.05, 2.1, 0.01), (0, 0.42, 1.05), m=dark)
    p.add(L.box(1.15, 0.90, 0.06, 0.015), (0, 0, 2.12), m=m)
    p.add(L.box(1.10, 0.86, 0.05, 0.01), (0, 0, 0.03), m=dark)
    h = L.empty("hinge", p.g, (0.55, -0.44, 0))
    p.add(L.box(1.10, 0.045, 2.04, 0.015), (-0.55, 0, 1.06), m=m, parent=h)
    for i in range(4):
        p.add(L.box(0.50, 0.02, 0.035, 0.005), (-0.55, -0.025, 1.72 + i * 0.07), m=dark, parent=h)
    p.add(L.box(0.06, 0.06, 0.22, 0.02), (-0.98, -0.04, 1.02), m=L.mat("gray", 0.3, metal=0.8), parent=h)
    p.parts["door"] = h


def shards(p):
    """割れたガラス。do に burst を書く。"""
    import random
    rnd = random.Random(31)
    for i in range(int(p.spec.get("level", 70))):
        q = rnd.uniform(0.05, 0.24)
        ob = p.add(L.box(q, 0.012, q * rnd.uniform(.5, 1.6), 0), m=L.mat(rnd.choice(["#dff4ff", "#a9dcf5", "#ffffff"]), 0.05, coat=1.0, glow=0.35))
        p.parts.setdefault("chunks", []).append((ob, rnd.random(), rnd.random(), rnd.random()))


def torch(p):
    """懐中電灯。顔の下から照らす。"""
    p.add(L.cyl(0.045, 0.20), (0, 0, 0), m=L.mat("#22222a", 0.4))
    p.add(L.cyl(0.05, 0.07, 0.085), (0, 0, 0.19), m=L.mat("#fff3b0", 0.4, glow=9))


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


BUILD = {f.__name__: f for f in (bubble, locker, shards, torch, hanko, bossdesk, chair, letter, confetti, blast, surfboard, wave, lounger, parasol, cocktail, floatring, twinkle, workdesk, papers, paperstorm, rings, alarm, propeller, bed, rocketbed, balloonbed, desk, table, laptop, phone, rocket, parcel, plant,
                                 lamp, mug, cup, sign, flag, star, car)}
