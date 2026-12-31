"""登場人物。大きな頭、小さな体、ぐにゃっと曲がる腕。"""
import math

from mathutils import Euler, Matrix, Vector

import looks as L
import moves

HIP = 0.30
NECK = 0.80
HEAD = (0.42, 0.37, 0.36)
HEAD_N = 2.7


def _face_y(x, z):
    """顔のこの場所が、どれだけ前に出ているか。"""
    a, b, c = HEAD
    k = 1 - abs(x / a) ** HEAD_N - abs(z / c) ** HEAD_N
    return -b * max(k, 0.0) ** (1 / HEAD_N)


class Character:
    def __init__(self, name, spec, root):
        self.name, self.root = name, root
        self.move, self.since, self.face = "idle", 0.0, "normal"
        self.late = spec.get("late", 0.0)       # 大勢がばらばらに動くように、時間をずらす
        self.last_pose, self.last_face = None, None
        self.flat, self.flat_from, self.flat_t, self.size = 1.0, 1.0, -9.0, root.scale.x
        skin = L.mat(L.COLORS.get(spec.get("skin", "skin"), spec.get("skin", "skin")), 0.5, coat=0.15)
        main = L.mat(spec.get("color", "sky"), 0.75)
        pants = L.mat(spec.get("pants", spec.get("color", "navy")), 0.75)
        shoe = L.mat(spec.get("shoes", "white"), 0.5)
        ink = L.mat("black", 0.12, coat=1.0)
        iris = L.mat(spec["eyes"], 0.3, glow=1.3) if spec.get("eyes") else ink

        self.body = L.empty(name + "_body", root, (0, 0, HIP))
        z = -HIP
        L.add("torso", L.blob(0.255, 0.20, 0.27, 2.5, 0.16), self.body, (0, 0, z + 0.55), material=main)
        L.add("hips", L.blob(0.235, 0.19, 0.13, 2.4), self.body, (0, 0, z + 0.36), material=pants)
        self._outfit(spec, z)

        self.head = L.empty(name + "_head", self.body, (0, 0, z + NECK))
        h = self.skull = L.empty("skull", self.head, (0, 0, 0.32))
        L.add("head", L.blob(*HEAD, HEAD_N, 0.03, 18), h, material=skin)
        for s in (1, -1):
            L.add("ear", L.blob(0.045, 0.075, 0.09), h, (s * 0.425, 0.02, -0.03), material=skin)
            L.add("cheek", L.blob(0.062, 0.012, 0.036), h, (s * 0.245, _face_y(0.245, -0.105) - 0.001, -0.105), (0, 0, s * 24),
                  L.mat("#f28f85", 0.7))
        L.add("nose", L.blob(0.026, 0.022, 0.020), h, (0, _face_y(0, -0.045) - 0.008, -0.045), material=skin)

        self.eyes, self.brows, self.mouths = [], [], {}
        for s in (1, -1):
            e = L.empty("eye", h, (s * 0.145, _face_y(0.145, 0.02) + 0.004, 0.02), (0, 0, s * 9))
            ball = L.add("ball", L.blob(0.046, 0.022, 0.066), e, material=iris)
            for (x, zz, r) in ((0.014, 0.024, 0.0145), (-0.014, -0.022, 0.0075)):
                L.add("glint", L.blob(r, 0.006, r), ball, (x, -0.0205, zz), material=L.mat("white", 0.3, glow=1.2))
            lid = L.tube(L.arc((-0.055, 0, 0.004), (0.055, 0, 0.004), (0, -0.004, -0.024)), 0.0085, ink, e, "lid")
            self.eyes.append((ball, lid))
            b = L.empty("brow", h, (s * 0.15, _face_y(0.15, 0.135) - 0.006, 0.135), (0, 0, s * 9))
            L.tube(L.arc((-0.055, 0, 0), (0.055, 0, 0), (0, 0.002, 0.014)), 0.0125, L.mat(self._hair_color(spec), 0.6), b, "brow")
            self.brows.append((b, s))
        self._mouths(h, ink)
        self._hair(spec, h)
        self._extras(spec, h)

        self.limbs = {}
        for k, s in (("l", 1), ("r", -1)):
            hand = L.empty("hand", self.body)
            L.add("palm", L.blob(0.078, 0.066, 0.078), hand, material=skin)
            L.add("thumb", L.blob(0.028, 0.045, 0.028), hand, (-s * 0.045, -0.055, 0.035), material=skin)
            arm = L.tube([(0, 0, 0)] * 12, 0.066, main, self.body, "arm")
            leg = L.tube([(0, 0, 0)] * 12, 0.080, pants, root, "leg")
            foot = L.empty("foot", root)
            L.add("shoe", L.blob(0.095, 0.145, 0.070, 2.5), foot, (0, -0.045, 0.068), material=shoe)
            self.limbs[k] = (s, hand, arm, leg, foot)
        self.apply(moves.idle(0), "normal", 0)

    @staticmethod
    def _hair_color(spec):
        return spec.get("hair_color", "brown")

    def _outfit(self, spec, z):
        kind, trim = spec.get("outfit", "tshirt"), L.mat(spec.get("trim", "white"), 0.7)
        front = lambda x, zz: -0.20 * max(0, 1 - abs(x / 0.255) ** 2.5 - abs((zz - 0.55) / 0.27) ** 2.5) ** 0.4
        if kind in ("pajamas", "shirt"):
            for zz in (0.48, 0.57, 0.66):
                L.add("button", L.blob(0.017, 0.010, 0.017), self.body, (0, front(0, zz) - 0.002, z + zz), material=trim)
            for s in (1, -1):
                L.add("collar", L.blob(0.085, 0.035, 0.040, 2.4), self.body, (s * 0.075, -0.125, z + 0.785), (-18, s * 26, s * 24), trim)
        elif kind == "suit":
            L.add("bib", L.blob(0.085, 0.03, 0.15, 2.2), self.body, (0, -0.165, z + 0.67), material=L.mat("white", 0.7))
            L.add("tie", L.blob(0.030, 0.014, 0.12, 2.0, -0.35), self.body, (0, -0.205, z + 0.62), (4, 0, 0), trim)
        elif kind == "hoodie":
            L.add("pocket", L.blob(0.13, 0.025, 0.065, 3), self.body, (0, front(0, 0.45) - 0.004, z + 0.45), material=trim)
            L.add("hood", L.torus(0.17, 0.055), self.body, (0, 0.05, z + 0.79), (12, 0, 0), L.mat(spec.get("color", "sky"), 0.75))
        elif kind == "apron":
            L.add("apron", L.blob(0.19, 0.03, 0.22, 3), self.body, (0, -0.183, z + 0.50), material=trim)
        elif kind == "tshirt":
            L.add("print", L.blob(0.07, 0.012, 0.07), self.body, (0, front(0, 0.60) - 0.001, z + 0.60), material=trim)

    def _mouths(self, h, ink):
        y = _face_y(0, -0.16) - 0.004
        red, tongue = L.mat("#7d2430", 0.5), L.mat("#ee7f7a", 0.5)

        def group(key):
            g = self.mouths[key] = L.empty("mouth_" + key, h, (0, y, -0.155), (-9, 0, 0))
            return g
        L.tube(L.arc((-0.045, 0.004, 0), (0.045, 0.004, 0), (0, -0.004, -0.006)), 0.0085, ink, group("flat"))
        L.tube(L.arc((-0.075, 0.012, 0.016), (0.075, 0.012, 0.016), (0, -0.012, -0.042)), 0.0090, ink, group("smile"))
        L.tube(L.arc((-0.060, 0.008, -0.022), (0.060, 0.008, -0.022), (0, -0.008, 0.034)), 0.0090, ink, group("frown"))
        L.tube(L.arc((-0.022, 0, 0), (0.022, 0, 0), (0, -0.002, -0.010)), 0.0085, ink, group("small"))
        L.add("o", L.blob(0.040, 0.016, 0.055), group("o"), material=red)
        for key, (w, d) in {"open": (0.062, 0.050), "grin": (0.092, 0.066), "wide": (0.105, 0.125)}.items():
            g = group(key)
            L.add(key, L.blob(w, 0.018, d, 2.2, keep=lambda x, yy, zz: zz < 0.012), g, (0, 0, 0.016), material=red)
            L.add("lip", L.blob(w * 0.97, 0.016, 0.006), g, (0, -0.001, 0.027), material=L.mat("white", 0.4))
            L.add("tongue", L.blob(w * 0.55, 0.008, d * 0.32), g, (0, -0.014, 0.016 - d * 0.62), material=tongue)

    def _hair(self, spec, h):
        style, m = spec.get("hair", "short"), L.mat(self._hair_color(spec), 0.42, coat=0.25, glow=spec.get("hair_glow", 0))
        if style == "none":
            return
        a, b, c = (v + 0.030 for v in HEAD)
        fringe = {"bowl": 0.15, "short": 0.20, "spiky": 0.20, "bob": 0.16, "bun": 0.19, "long": 0.17}.get(style, 0.18)
        side = {"bowl": 0.03, "short": 0.06, "spiky": 0.07, "bob": -0.22, "bun": 0.05, "long": -0.24}.get(style, 0.05)
        back = {"bowl": -0.10, "short": -0.14, "spiky": -0.14, "bob": -0.26, "bun": -0.12, "long": -0.34}.get(style, -0.14)

        def keep(x, y, z):
            f = max(0.0, min(1.0, (-y / b - 0.45) / 0.30))       # おでこで1
            k = max(0.0, min(1.0, (y / b + 0.05) / 0.5))         # 後ろで1
            line = side * (1 - f) * (1 - k) + back * k + (fringe + 0.035 * math.sin(x * 21 + 1.2)) * f
            if style == "bald":
                return y > 0.02 - 0.25 * z and -0.20 < z < 0.07
            return z > line
        shell = L.add("hair", L.blob(a, b, c, HEAD_N, 0.02, 34, keep), h, (0, 0.004, 0.006), material=m)
        mod = shell.modifiers.new("thick", "SOLIDIFY")
        mod.thickness, mod.offset = 0.045, -0.4
        sm = shell.modifiers.new("smooth", "SMOOTH")
        sm.factor, sm.iterations = 0.6, 5
        tuft = lambda at, rot, r=0.10, d=0.17: L.add("tuft", L.blob(r, r * 0.7, d, 1.8, 0.75), h, at, rot, m)
        if style == "bald":
            for i in range(5):
                L.tube(L.arc((-0.30, -0.10 + i * 0.045, 0.27), (0.30, -0.10 + i * 0.045, 0.27), (0, 0, 0.105)), 0.007, m, h)
        if style == "short":
            for i, x in enumerate((-0.20, -0.05, 0.11, 0.24)):
                tuft((x, -0.30, 0.31), (62, 0, -14 + 9 * i), 0.085, 0.13)
            tuft((0.03, 0.06, 0.41), (-24, 18, 0), 0.05, 0.10)
        elif style == "spiky":
            for i in range(9):
                an = i * 40
                tuft((0.24 * math.sin(math.radians(an)), 0.20 * -math.cos(math.radians(an)), 0.36),
                     (34 * math.cos(math.radians(an)), 34 * math.sin(math.radians(an)), 0), 0.095, 0.17)
            tuft((0, 0.02, 0.42), (0, 0, 0), 0.10, 0.18)
        elif style == "bowl":
            tuft((0.02, 0.04, 0.40), (-10, 14, 0), 0.035, 0.085)
        elif style == "bun":
            L.add("bun", L.blob(0.15, 0.14, 0.13), h, (0, 0.07, 0.47), material=m)
            L.add("band", L.torus(0.085, 0.022), h, (0, 0.055, 0.385), material=L.mat(spec.get("color", "red"), 0.6))
        elif style == "long":
            L.add("fall", L.blob(0.36, 0.13, 0.36, 2.6), h, (0, 0.27, -0.22), material=m)

    def _extras(self, spec, h):
        wear = spec.get("wear", [])
        wear = [wear] if isinstance(wear, str) else wear
        if "glasses" in wear:
            fr = L.mat("black", 0.3)
            for s in (1, -1):
                L.add("rim", L.torus(0.092, 0.010), h, (s * 0.145, _face_y(0.145, 0.02) - 0.045, 0.015), (90, 0, s * 9), fr)
                L.tube([(s * 0.235, -0.36, 0.02), (s * 0.40, -0.18, 0.02), (s * 0.43, 0.0, 0.02)], 0.009, fr, h)
            L.tube(L.arc((-0.055, -0.425, 0.02), (0.055, -0.425, 0.02), (0, -0.01, 0.012)), 0.009, fr, h)
        if "sunglasses" in wear:
            fr = L.mat("#15151b", 0.12, coat=1.0)
            for s in (1, -1):
                L.add("lens", L.blob(0.118, 0.022, 0.082, 3.0), h, (s * 0.145, _face_y(0.145, 0.02) - 0.040, 0.015), (0, 0, s * 9), fr)
                L.tube([(s * 0.245, -0.355, 0.03), (s * 0.40, -0.18, 0.03), (s * 0.43, 0.0, 0.03)], 0.011, fr, h)
            L.tube(L.arc((-0.055, -0.425, 0.035), (0.055, -0.425, 0.035), (0, -0.01, 0.012)), 0.012, fr, h)
        if "lei" in wear:
            for i in range(15):
                a = i / 15 * math.tau
                L.add("lei", L.blob(0.052, 0.052, 0.040), self.body, (0.245 * math.sin(a), 0.02 - 0.225 * math.cos(a), 0.80 - HIP - 0.085 * (1 + math.cos(a))),
                      material=L.mat(("pink", "yellow", "#ffffff", "orange")[i % 4], 0.7))
        if "earplugs" in wear:
            for s in (1, -1):
                L.add("plug", L.blob(0.055, 0.04, 0.04), h, (s * 0.475, -0.02, -0.02), material=L.mat("yellow", 0.6))
        if "mustache" in wear:
            for s in (1, -1):
                L.add("mustache", L.blob(0.075, 0.026, 0.030, 2.0), h, (s * 0.058, _face_y(0.06, -0.10) - 0.012, -0.098), (0, s * 16, s * 6),
                      L.mat(self._hair_color(spec), 0.6))
        if "nightcap" in wear:
            m = L.mat(spec.get("color", "sky"), 0.8)
            L.add("cuff", L.torus(0.345, 0.058), h, (0, 0.02, 0.235), (-6, 0, 0), L.mat("white", 0.9))
            pts = L.arc((0, 0.02, 0.24), (0.50, 0.10, 0.16), (0.02, 0, 0.42), 12)
            for i, p in enumerate(pts[:-1]):
                r = 0.335 * (1 - i / 11) ** 0.75 + 0.03
                L.add("cap", L.blob(r, r, r * 0.8 + 0.03), h, p, material=m)
            L.add("pom", L.blob(0.07, 0.07, 0.07), h, pts[-1], material=L.mat("white", 0.9))
        if "headphones" in wear:
            m = L.mat("red", 0.35, coat=0.6)
            L.tube(L.arc((-0.46, 0.02, 0.0), (0.46, 0.02, 0.0), (0, 0, 0.60), 20), 0.026, m, h)
            for s in (1, -1):
                L.add("cup", L.blob(0.06, 0.12, 0.13, 2.6), h, (s * 0.465, 0.02, -0.02), material=m)
        if "helmet" in wear:
            L.add("bubble", L.blob(0.60, 0.56, 0.55, 2.2, cuts=24), h, (0, 0, 0.02), material=L.glass()).visible_shadow = False
            L.add("collar", L.torus(0.30, 0.05), h, (0, 0, -0.36), material=L.mat("gray", 0.3, metal=0.8))
        if "cap" in wear:
            m = L.mat(spec.get("trim", "red"), 0.7)
            L.add("dome", L.blob(0.46, 0.41, 0.40, HEAD_N, keep=lambda x, y, z: z > 0.13), h, (0, 0, 0.02), material=m)
            L.add("brim", L.blob(0.30, 0.24, 0.022, 2.2), h, (0, -0.42, 0.155), (6, 0, 0), m)

    def pose_at(self, t):
        p = moves.MOVES[self.move](max(0.0, t - self.since) + self.late)
        if self.last_pose and t - self.since < 0.16:
            k = max(0.0, (t - self.since) / 0.16)
            p = moves.mix(self.last_pose, p, 1 - (1 - k) ** 2)
        return p

    def act(self, move, t):
        if move != self.move:
            self.last_pose = self.pose_at(t)
            self.move, self.since = move, t

    def press(self, flat, t):
        """縦につぶす。1でもとに戻る。"""
        self.flat_from, self.flat, self.flat_t = self.flat_now(t), flat, t

    def flat_now(self, t):
        a = max(0.0, t - self.flat_t)
        return max(0.06, self.flat + (self.flat_from - self.flat) * math.exp(-a * 16) * math.cos(a * 26))

    def update(self, t, face, mouth):
        q = self.flat_now(t)
        self.root.scale = (self.size * q ** -0.34, self.size * q ** -0.34, self.size * q)
        self.apply(self.pose_at(t), face, mouth, t)

    def apply(self, p, face, mouth, t=0.0):
        s = p["squash"]
        rot = Euler([math.radians(a) for a in p["tilt"]])
        self.body.location = Vector(p["off"]) + Vector((0, 0, HIP))
        self.body.rotation_euler = rot
        self.body.scale = (s ** -0.5, s ** -0.5, s)
        self.head.rotation_euler = [math.radians(a) for a in p["head"]]
        m = Matrix.Translation(self.body.location) @ rot.to_matrix().to_4x4() @ Matrix.Diagonal((*self.body.scale, 1))
        for k, (sd, hand, arm, leg, foot) in self.limbs.items():
            sh = Vector((sd * 0.215, 0, 0.70 - HIP))
            to = Vector(p["h" + k]) - Vector((0, 0, HIP))
            hand.location = to
            slack = max(0.0, 0.50 ** 2 - (to - sh).length ** 2) ** 0.5
            L.bend(arm, L.arc(sh, to, (sd * 0.42 * slack, 0.16 * slack, -0.10 * slack)))
            ft = Vector(p["f" + k])
            foot.location = ft
            hip = m @ Vector((sd * 0.115, 0, 0.35 - HIP))
            L.bend(leg, L.arc(hip, ft + Vector((0, 0, 0.09)), (0, -0.05, 0)))
        self._set_face(face, mouth, t)

    def _set_face(self, face, mouth, t):
        eye, up, angle, shape = moves.FACES[face]
        off = (sum(map(ord, self.name)) % 17) / 10
        if eye > 0.3 and face not in ("shock", "angry") and (t + off) % 3.1 < 0.11:
            eye = 0.0
        for ball, lid in self.eyes:
            ball.hide_render = eye < 0.2
            for g in ball.children:
                g.hide_render = eye < 0.35
            ball.scale = (1, 1, max(eye, 0.05))
            lid.hide_render = eye >= 0.2
            lid.scale = (1, 1, -1 if face == "joy" else 1)
        for b, s in self.brows:
            b.location.z = 0.135 + up
            b.rotation_euler.y = math.radians(s * angle)
        talking = mouth > 0.06
        show = (shape if shape in ("grin", "wide") else "open") if talking else shape
        for key, g in self.mouths.items():
            on = key == show
            for c in g.children:
                c.hide_render = not on
            k = 0.35 + 0.85 * min(1, mouth) if talking else 1.0
            g.scale = (1.12 - 0.22 * k if talking else 1, 1, k)
