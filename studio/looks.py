"""色、質感、基本の形。すべての物はここの部品でできている。"""
import math

import bmesh
import bpy
from mathutils import Euler, Vector

COLORS = {
    "white": "#f4f1ea", "black": "#23232a", "gray": "#8d9199", "red": "#e2483d",
    "orange": "#f08a3c", "yellow": "#f7c945", "green": "#5fae5b", "mint": "#8fd6bd",
    "sky": "#7cc4ee", "blue": "#3f72d9", "navy": "#2f3f6b", "purple": "#8b6fd1",
    "pink": "#f39ab5", "brown": "#7a4b30", "beige": "#e3c9a2", "wood": "#c08a55",
    "skin": "#f6c9a4", "tan": "#d99a6c", "dark": "#8a5a3c",
}
_mats = {}


def rgb(color):
    code = COLORS.get(color, color).lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(code[i:i + 2], 16) / 255
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (*out, 1.0)


def mat(color, rough=0.45, glow=0.0, coat=0.0, metal=0.0):
    key = (color, rough, glow, coat, metal)
    if key in _mats:
        return _mats[key]
    m = bpy.data.materials.new(str(key))
    m.use_nodes = True
    n = m.node_tree.nodes["Principled BSDF"].inputs
    n["Base Color"].default_value = rgb(color)
    n["Roughness"].default_value = rough
    n["Metallic"].default_value = metal
    n["Coat Weight"].default_value = coat
    if glow:
        n["Emission Color"].default_value = rgb(color)
        n["Emission Strength"].default_value = glow
    _mats[key] = m
    return m


def glass():
    """透明な玉。ふちと反射だけが見える。"""
    if "glass" in _mats:
        return _mats["glass"]
    m = _mats["glass"] = bpy.data.materials.new("glass")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out, mix, both, clear, shine, haze, rim, less = (nt.nodes.new("ShaderNode" + n) for n in (
        "OutputMaterial", "MixShader", "AddShader", "BsdfTransparent", "BsdfGlossy", "Emission", "LayerWeight", "Math"))
    shine.inputs["Roughness"].default_value = 0.03
    haze.inputs["Color"].default_value = rgb("#bfe4ff")
    haze.inputs["Strength"].default_value = 0.55
    rim.inputs["Blend"].default_value = 0.35
    less.operation = "MULTIPLY"
    less.inputs[1].default_value = 0.42
    nt.links.new(rim.outputs["Facing"], less.inputs[0])
    nt.links.new(shine.outputs[0], both.inputs[0])
    nt.links.new(haze.outputs[0], both.inputs[1])
    nt.links.new(less.outputs[0], mix.inputs[0])
    nt.links.new(clear.outputs[0], mix.inputs[1])
    nt.links.new(both.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs[0])
    return m


def reset():
    _mats.clear()


def add(name, data, parent=None, at=(0, 0, 0), rot=(0, 0, 0), material=None):
    ob = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(ob)
    ob.parent = parent
    ob.location = at
    ob.rotation_euler = [math.radians(a) for a in rot]
    if material is not None:
        data.materials.append(material)
    return ob


def empty(name, parent=None, at=(0, 0, 0), rot=(0, 0, 0)):
    return add(name, None, parent, at, rot)


def _finish(bm, name, smooth=True):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = smooth
    return me


def blob(a, b, c, n=2.0, taper=0.0, cuts=14, keep=None):
    """丸い箱、または卵形。n=2 で楕円、大きいほど四角くなる。
    taper は上を細くする。keep(x, y, z) が真の面だけを残す。"""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=cuts, use_grid_fill=True)
    for v in bm.verts:
        d = Vector([math.tan(x * math.pi / 4) for x in v.co]).normalized()
        r = (abs(d.x / a) ** n + abs(d.y / b) ** n + abs(d.z / c) ** n) ** (-1 / n)
        p = d * r
        k = 1 - taper * (p.z / c)
        v.co = (p.x * k, p.y * k, p.z)
    if keep:
        gone = [f for f in bm.faces if not keep(*f.calc_center_median())]
        bmesh.ops.delete(bm, geom=gone, context="FACES")
    return _finish(bm, "blob")


def box(x, y, z, r=0.03):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = (v.co.x * x, v.co.y * y, v.co.z * z)
    r = min(r, x * 0.49, y * 0.49, z * 0.49)
    if r > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=r, segments=4, profile=0.5, affect="EDGES")
    me = _finish(bm, "box")
    return me


def cyl(r, h, top=None, seg=40, r2=0.015):
    """角を丸めた円柱か円すい。底が z=0。"""
    top = r if top is None else top
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r, radius2=top, depth=h)
    for v in bm.verts:
        v.co.z += h / 2
    rims = [e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-6 and len(e.link_faces) == 2]
    r2 = min(r2, h * 0.4, max(min(r, top or r) * 0.4, 0.002))
    if rims and top > 1e-4:
        bmesh.ops.bevel(bm, geom=rims, offset=r2, segments=3, profile=0.5, affect="EDGES")
    return _finish(bm, "cyl")


def torus(R, r):
    bm = bmesh.new()
    n, m = 40, 14
    rows = []
    for i in range(n):
        a = 2 * math.pi * i / n
        rows.append([bm.verts.new(((R + r * math.cos(2 * math.pi * j / m)) * math.cos(a),
                                   (R + r * math.cos(2 * math.pi * j / m)) * math.sin(a),
                                   r * math.sin(2 * math.pi * j / m))) for j in range(m)])
    for i in range(n):
        for j in range(m):
            bm.faces.new((rows[i][j], rows[(i + 1) % n][j], rows[(i + 1) % n][(j + 1) % m], rows[i][(j + 1) % m]))
    return _finish(bm, "torus")


def tube(points, r, material, parent=None, name="tube"):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = r
    cu.bevel_resolution = 6
    cu.use_fill_caps = True
    sp = cu.splines.new("POLY")
    sp.points.add(len(points) - 1)
    ob = add(name, cu, parent, material=material)
    bend(ob, points)
    return ob


def bend(ob, points):
    for p, co in zip(ob.data.splines[0].points, points):
        p.co = (*co, 1.0)


def arc(a, b, bulge, n=12):
    """a から b まで、bulge の方向にふくらむ曲線の点。"""
    a, b = Vector(a), Vector(b)
    m = (a + b) / 2 + Vector(bulge)
    c = 2 * m - (a + b) / 2
    return [(1 - t) ** 2 * a + 2 * (1 - t) * t * c + t * t * b for t in (i / (n - 1) for i in range(n))]


_font = None


def label(text, size, material, parent=None, at=(0, 0, 0), rot=(90, 0, 0), depth=0.01):
    global _font
    cu = bpy.data.curves.new("label", "FONT")
    cu.body = text
    cu.size = size
    cu.extrude = depth
    cu.align_x, cu.align_y = "CENTER", "CENTER"
    if any(ord(ch) > 0x2000 for ch in text):
        import glob
        if _font is None or _font.name not in bpy.data.fonts:
            paths = glob.glob("/usr/share/fonts/**/NotoSansCJK-B*.ttc", recursive=True)
            _font = bpy.data.fonts.load(sorted(paths)[-1]) if paths else None
        if _font:
            cu.font = _font
    return add("label", cu, parent, at, rot, material)


def fit(text, wide, high, material, parent=None, at=(0, 0, 0), rot=(90, 0, 0), depth=0.01):
    """幅と高さにちょうど収まる大きさで文字を置く。"""
    ob = label(text, 1.0, material, parent, at, rot, depth)
    bpy.context.view_layer.update()
    xs, ys = [c[0] for c in ob.bound_box], [c[1] for c in ob.bound_box]
    k = min(wide / max(1e-4, max(xs) - min(xs)), high / max(1e-4, max(ys) - min(ys)))
    ob.data.size, ob.data.extrude = k, depth
    q = Euler([math.radians(a) for a in rot]).to_matrix()      # 真ん中にそろえる
    ob.location = Vector(at) - q @ Vector(((max(xs) + min(xs)) / 2 * k, (max(ys) + min(ys)) / 2 * k, 0))
    return ob
