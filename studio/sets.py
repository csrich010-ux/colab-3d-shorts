"""場所。背景と照明と空を作る。動く背景は、1コマごとに呼ぶ関数を返す。"""
import math
import random

import bpy
from mathutils import Vector

import looks as L

S, C = math.sin, math.cos


def light(kind, at, to, energy, color="white", size=1.0, angle=6):
    d = bpy.data.lights.new("light", kind)
    d.color = L.rgb(color)[:3]
    d.energy = energy
    if kind == "AREA":
        d.shape, d.size = "DISK", size
    elif kind == "SUN":
        d.angle = math.radians(angle)
    else:
        d.shadow_soft_size = size
    ob = bpy.data.objects.new("light", d)
    bpy.context.collection.objects.link(ob)
    ob.location = at
    ob.rotation_euler = (Vector(to) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    return ob


def sky(low, high=None, strength=1.0):
    """1色、または上下2色の空。"""
    w = bpy.data.worlds.new("sky")
    bpy.context.scene.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = nt.nodes["Background"]
    bg.inputs["Strength"].default_value = strength
    bg.inputs["Color"].default_value = L.rgb(low)
    if high:
        co, sep, ramp = (nt.nodes.new("ShaderNode" + n) for n in ("TexCoord", "SeparateXYZ", "ValToRGB"))
        ramp.color_ramp.elements[0].color, ramp.color_ramp.elements[1].color = L.rgb(low), L.rgb(high)
        ramp.color_ramp.elements[1].position = 0.55
        nt.links.new(co.outputs["Generated"], sep.inputs[0])
        nt.links.new(sep.outputs["Z"], ramp.inputs[0])
        nt.links.new(ramp.outputs[0], bg.inputs["Color"])


def put(mesh, at=(0, 0, 0), rot=(0, 0, 0), color="white", parent=None, **kw):
    return L.add("set", mesh, parent, at, rot, L.mat(color, **kw))


def _room(wall, floor, trim="white"):
    put(L.box(9, 7, 0.1, 0), (0, 0, -0.05), color=floor, rough=0.55)
    put(L.box(9, 0.1, 5, 0), (0, 1.75, 2.5), color=wall, rough=0.9)
    put(L.box(0.1, 7, 5, 0), (-3.1, 0, 2.5), color=wall, rough=0.9)
    put(L.box(9, 0.05, 0.16, 0.015), (0, 1.69, 0.08), color=trim, rough=0.6)


def _window(x, z, w, h, day):
    put(L.box(w + 0.16, 0.10, h + 0.16, 0.03), (x, 1.69, z), color="white", rough=0.5)
    put(L.box(w, 0.02, h, 0), (x, 1.635, z), color="#bfe6ff" if day else "#1b2a52", glow=2.2 if day else 0.6)
    put(L.box(0.05, 0.04, h, 0.01), (x, 1.62, z), color="white")
    put(L.box(w, 0.04, 0.05, 0.01), (x, 1.62, z), color="white")
    for s in (1, -1):
        for i in range(4):
            put(L.blob(0.075, 0.06, h * 0.62, 3), (x + s * (w / 2 + 0.02 + i * 0.10), 1.58, z), color="#f7b6a0", rough=0.9)


def bedroom(o):
    day = o.get("time", "day") == "day"
    _room("#f2d6a6" if day else "#5a6a9c", "#c98f5e")
    _window(-1.25, 2.15, 1.05, 1.15, day)
    put(L.cyl(1.5, 0.03, r2=0.01), (0, -0.6, 0.0), color="#e98f7a", rough=0.95)
    put(L.cyl(1.2, 0.034, r2=0.01), (0, -0.6, 0.0), color="#f6d9b8", rough=0.95)
    put(L.box(0.62, 0.05, 0.78, 0.02), (1.05, 1.68, 2.15), color="wood")
    put(L.box(0.52, 0.02, 0.68, 0), (1.05, 1.65, 2.15), color="#8fd6bd", rough=0.8)
    put(L.blob(0.15, 0.01, 0.15), (1.08, 1.635, 2.24), color="#f7c945")
    put(L.blob(0.32, 0.01, 0.17), (1.0, 1.637, 1.93), color="#3f8f6a")
    put(L.box(1.5, 0.30, 0.05, 0.015), (1.35, 1.56, 1.50), color="wood")
    for i, (h, c) in enumerate(((0.32, "red"), (0.27, "blue"), (0.34, "mint"), (0.29, "yellow"), (0.31, "purple"))):
        put(L.box(0.075, 0.20, h, 0.01), (1.0 + i * 0.085, 1.56, 1.525 + h / 2), color=c, rough=0.7)
    sky("#cfe6ff" if day else "#34406e", strength=0.6 if day else 0.35)
    light("AREA", (-2.4, -2.6, 3.8), (0, 0.3, 0.9), 165 if day else 60, "#fff0d2" if day else "#9fb4ff", 1.6)
    light("AREA", (2.6, -2.2, 2.6), (0, 0.3, 0.9), 60 if day else 25, "#cfe0ff", 2.2)
    light("AREA", (0.4, 1.2, 3.8), (0, 0.4, 0.9), 40, "#ffe3c0", 1.0)


def office(o):
    day = o.get("time", "day") == "day"
    _room("#a9c4c6" if day else "#4a5878", "#6f7f92", "#e8edf0")
    _window(-1.3, 2.2, 1.5, 1.2, day)
    for x in (0.55, 1.45, 2.35):
        put(L.box(0.80, 0.42, 1.9, 0.02), (x, 1.48, 0.95), color="#8fa3ad", rough=0.5)
        for z in (0.45, 0.95, 1.45):
            put(L.box(0.70, 0.02, 0.40, 0.01), (x, 1.265, z), color="#a7b8c0", rough=0.5)
            put(L.box(0.16, 0.03, 0.03, 0.01), (x, 1.25, z), color="gray", metal=0.6, rough=0.3)
    put(L.box(0.95, 0.04, 0.34, 0.01), (1.05, 1.66, 2.55), color="#f4efe2", rough=0.8)
    L.label(o.get("motto", "整理整頓"), 0.15, L.mat("#c22a20", 0.6), None, (1.05, 1.63, 2.55), depth=0.004)
    sky("#dbe9f5" if day else "#3a4670", strength=0.45 if day else 0.3)
    light("AREA", (-1.8, -2.6, 3.8), (0, 0.2, 0.9), 135 if day else 95, "#fff6e8", 1.6)
    light("AREA", (2.6, -2.0, 2.8), (0, 0.2, 0.9), 45 if day else 30, "#ffe2c0" if day else "#ff9a6a", 2.0)


def kitchen(o):
    _room("#cfe7dc", "#d9b98c")
    _window(-1.35, 2.25, 0.9, 0.9, o.get("time", "day") == "day")
    put(L.box(4.6, 0.62, 0.90, 0.02), (0.6, 1.40, 0.45), color="#f3efe6", rough=0.5)
    put(L.box(4.7, 0.70, 0.07, 0.02), (0.6, 1.38, 0.935), color="wood", rough=0.4)
    for i in range(4):
        put(L.box(0.04, 0.03, 0.22, 0.01), (-1.0 + i * 0.95, 1.08, 0.62), color="gray", metal=0.6, rough=0.3)
    put(L.box(1.9, 0.36, 0.62, 0.02), (0.9, 1.52, 2.35), color="#f08a6c", rough=0.5)
    put(L.cyl(0.17, 0.20, 0.19), (0.75, 1.32, 0.97), color="red", rough=0.25, coat=0.8)
    put(L.blob(0.03, 0.03, 0.03), (0.75, 1.32, 1.2), color="black")
    sky("#e6f2ff", strength=0.6)
    light("AREA", (-2.2, -2.6, 3.7), (0, 0.2, 0.9), 150, "#fff1d6", 1.7)
    light("AREA", (2.6, -2.0, 2.6), (0, 0.2, 0.9), 65, "#d6e6ff", 2.0)


def street(o):
    rnd, speed = random.Random(4), o.get("speed", 0)
    put(L.box(60, 5, 0.1, 0), (0, -0.4, -0.05), color="#6d7480", rough=0.9)
    put(L.box(60, 4, 0.22, 0.02), (0, 3.7, 0.02), color="#d9d2c4", rough=0.9)
    movers = []
    for i in range(12):
        x = i * 2.5 - 15
        h, col = rnd.uniform(2.6, 5.2), rnd.choice(["#f2a38c", "#f6d58a", "#9fd3c0", "#a9bdf0", "#e8b7d2", "#f4ead7"])
        g = L.empty("house", None, (x, 4.6, 0.1))
        put(L.box(2.2, 1.6, h, 0.03), (0, 0, h / 2), color=col, rough=0.8, parent=g)
        put(L.box(2.35, 1.75, 0.16, 0.03), (0, 0, h), color="#7a5a4a", rough=0.8, parent=g)
        for r in range(int(h // 1.05)):
            for s in (-0.52, 0.52):
                put(L.box(0.52, 0.06, 0.56, 0.02), (s, -0.80, 1.0 + r * 1.0), color="#cfeaf7", rough=0.15, coat=1.0, parent=g)
        movers.append((g, x, 30))
    for i in range(15):
        g = L.empty("dash", None, (i * 2 - 15, -1.2, 0.0))
        put(L.box(0.9, 0.12, 0.012, 0.002), color="white", rough=0.8, parent=g)
        movers.append((g, i * 2 - 15, 30))
    for i in range(6):
        g = L.empty("tree", None, (i * 5 - 14, 2.5, 0.1))
        put(L.cyl(0.08, 0.9), color="brown", rough=0.9, parent=g)
        for q in ((0, 0, 1.3, .52), (.28, 0, 1.05, .36), (-.28, .1, 1.1, .38)):
            put(L.blob(q[3], q[3], q[3]), q[:3], color="#5fae5b", rough=0.9, parent=g)
        movers.append((g, i * 5 - 14, 30))
    sky("#a9defc", "#3f97ee", 0.9)
    light("SUN", (-3, -6, 5), (0, 0, 0), 3.4, "#fff0d0")

    def update(t):
        for g, x, span in movers:
            g.location.x = (x - speed * t + span / 2) % span - span / 2
    return update


def clouds(o):
    rnd, speed = random.Random(9), o.get("speed", 1.0)
    puffs = []
    for i in range(20):
        far = i % 3 != 0
        x = rnd.uniform(-7, 7) if far else rnd.choice([-1, 1]) * rnd.uniform(2.2, 4.4)
        g = L.empty("cloud", None, (x, rnd.uniform(3.5, 9) if far else rnd.uniform(-0.5, 2.2), 0))
        for k in range(6):
            r = rnd.uniform(0.32, 0.66)
            put(L.blob(r * 1.15, r, r * 0.85), ((k - 2.5) * 0.42, rnd.uniform(-.2, .2), rnd.uniform(-.05, .28)), color="#ffffff", rough=1.0, parent=g)
        puffs.append((g, rnd.uniform(0, 16)))
    sky("#8fd3ff", "#2f86ea", 1.0)
    light("SUN", (-3, -6, 4), (0, 0, 0), 3.0, "#fff0d0")
    light("AREA", (0.5, -7, 1.6), (0, 0, 1.2), 290, "#fff4e2", 3.0)

    def update(t):
        for g, z in puffs:
            g.location.z = (z - speed * t) % 16 - 7
    return update


def moon(o):
    rnd = random.Random(2)
    g = L.add("ground", L.blob(26, 26, 8, 2.0, 0, 60), None, (0, 9, -8.0), material=L.mat("#cfcbd6", 0.95))
    for v in g.data.vertices:
        x, y, z = v.co
        if z > 0:
            v.co.z += 0.10 * S(x * 1.1) * C(y * 0.9) + 0.05 * S(x * 2.7 + y * 1.9)
    base = 0.02
    for i in range(16):
        x, y, r = rnd.uniform(-6, 6), rnd.uniform(1.8, 9), rnd.uniform(0.25, 0.8)
        put(L.torus(r, r * 0.20), (x, y, base - 0.02 * y), color="#bdb8c8", rough=0.95)
    for i in range(9):
        r = rnd.uniform(0.06, 0.2)
        put(L.blob(r, r, r * 0.7, 2.4), (rnd.choice([-1, 1]) * rnd.uniform(1.1, 3.2), rnd.uniform(-1.2, 1.6), 0.05), color="#a9a4b6", rough=0.95)
    e = L.empty("earth", None, (2.7, 13, 4.3), (20, 0, 0))
    put(L.blob(1.9, 1.9, 1.9, cuts=30), color="#3f86e0", rough=0.5, glow=0.25, parent=e)
    for i in range(12):
        a, b, r = rnd.uniform(0, 6.28), rnd.uniform(-1.1, 1.1), rnd.uniform(0.35, 0.8)
        n = Vector((C(b) * C(a), C(b) * S(a), S(b)))
        ob = put(L.blob(r, r * rnd.uniform(.6, 1), 0.09), n * 1.87, color="green" if i % 3 else "white", rough=0.8, glow=0.12, parent=e)
        ob.rotation_euler = n.to_track_quat("Z", "Y").to_euler()
    for i in range(170):
        a, b = rnd.uniform(0.25, 2.9), rnd.uniform(0.02, 1.3)
        r = rnd.choice([0.03, 0.04, 0.07])
        put(L.blob(r, r, r, cuts=2), (30 * C(b) * C(a), 30 * C(b) * S(a), 30 * S(b) - 1), color="#ffffff", glow=6)
    sky("#070a1c", strength=1.0)
    light("SUN", (-5, -5, 5), (0, 0, 0), 3.6, "#fff6e6", angle=2)
    light("AREA", (1.6, -4.5, 2.6), (0, 0.2, 0.9), 150, "#c9d6ff", 2.5)
    light("AREA", (-1.0, 3.0, 3.5), (0, 0.2, 1.0), 60, "#a9c4ff", 1.5)

    def update(t):
        e.rotation_euler.z = t * 0.08
    return update


def studio(o):
    """1色の背景。"""
    c = o.get("color", "#ffd36b")
    put(L.box(40, 40, 0.1, 0), (0, 0, -0.05), color=c, rough=0.9)
    put(L.box(40, 0.1, 20, 0), (0, 5, 8), color=c, rough=0.9)
    sky(c, strength=0.8)
    light("AREA", (-2.4, -3.0, 4.0), (0, 0, 0.9), 260, "#fff4e0", 1.6)
    light("AREA", (2.8, -2.0, 2.6), (0, 0, 0.9), 70, "#dfe8ff", 2.0)


SETS = {f.__name__: f for f in (bedroom, office, kitchen, street, clouds, moon, studio)}
