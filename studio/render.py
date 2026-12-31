"""Blender の中で動く: blender -b --python render.py -- plan.json 出力先 [コマ番号 ...]"""
import json
import math
import sys
import time
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import looks as L
from cast import Character
from props import Prop
from sets import SETS

# in: で入る場所
SEATS = {"bed": (0, 0.46, 0.33), "workdesk": (0, 0.52, 0.06), "chair": (0, -0.02, 0.17), "lounger": (0, -0.10, 0.22), "surfboard": (0, 0, 0.09)}
SHOTS = {"face": 1.05, "close": 1.45, "medium": 2.1, "wide": 3.3, "far": 4.5}


def engine(scene, plan):
    r, c = scene.render, scene.cycles
    r.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    gpu = None
    for kind in ("OPTIX", "CUDA"):
        try:
            prefs.compute_device_type = kind
            prefs.get_devices()
            found = [d for d in prefs.devices if d.type == kind]
            if found:
                for d in prefs.devices:
                    d.use = d.type == kind
                gpu = kind
                break
        except Exception:
            continue
    c.device = "GPU" if gpu else "CPU"
    print("render device:", gpu or "CPU", flush=True)
    c.samples = plan["samples"]
    c.use_adaptive_sampling = True
    c.adaptive_threshold = 0.03
    c.max_bounces, c.diffuse_bounces, c.glossy_bounces = 5, 3, 2
    c.transparent_max_bounces = 6
    c.sample_clamp_indirect = 4
    c.caustics_reflective = c.caustics_refractive = False
    try:      # OptiX のノイズ除去は Colab では使えない
        c.denoiser = "OPENIMAGEDENOISE"
        c.denoising_prefilter = "FAST"
        c.use_denoising = True
        c.denoising_use_gpu = bool(gpu)
    except (TypeError, AttributeError):
        c.use_denoising = False
    r.use_persistent_data = True
    r.resolution_x, r.resolution_y, r.resolution_percentage = plan["w"], plan["h"], 100
    r.image_settings.file_format = "JPEG"
    r.image_settings.quality = 95
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.exposure = -0.12
    scene.view_settings.gamma = 1.0


class Stage:
    def __init__(self, scene, spec, cast):
        for ob in list(bpy.data.objects):
            bpy.data.objects.remove(ob, do_unlink=True)
        for bank in (bpy.data.meshes, bpy.data.curves, bpy.data.lights, bpy.data.materials, bpy.data.worlds, bpy.data.cameras):
            for d in list(bank):
                bank.remove(d)
        L.reset()
        self.scene, self.things = scene, {}
        place = spec["set"]
        place = {"name": place} if isinstance(place, str) else place
        self.update_set = SETS[place["name"]](place)
        for name, item in spec["put"].items():
            item = item or {}
            x, y, *z = item.get("at", [0, 0])
            loc = (x, y, z[0] if z else 0)
            parent = None
            if item.get("in"):
                parent = self.things[item["in"]].g
                loc = SEATS.get(self.things[item["in"]].kind, SEATS["bed"])
            elif "atop" in item:
                parent = self.things[item["atop"]].g
            elif "hold" in item:        # hold: [だれ, l か r]。at は手から見た位置
                parent = self.things[item["hold"][0]].limbs[item["hold"][1]][1]
            root = L.empty(name, parent, loc, (0, 0, item.get("turn", 0)))
            k = item.get("size", 1)
            root.scale = (k, k, k)
            kind = item.get("prop", name)
            if name in cast:
                self.things[name] = Character(name, {**cast[name], **item}, root)
                self.things[name].act(item.get("do", "idle"), -1)
            else:
                self.things[name] = Prop(name, kind, root, item)
                self.things[name].act(item.get("do", "still"), -1)
        cam = bpy.data.cameras.new("cam")
        cam.lens, cam.sensor_width, cam.sensor_fit = 58, 36, "HORIZONTAL"
        self.cam = L.add("cam", cam)
        scene.camera = self.cam
        self.faces, self.clock, self.trips = {}, {}, {}

    def tick(self, dt, rate, awake):
        """時間を進める。rate は速さ (0 で止まる)。awake に書いた物はいつもの速さで動く。"""
        for name in [None, *self.things]:
            self.clock[name] = self.clock.get(name, 0.0) + dt * (1 if name in awake else rate)

    def go(self, name, g):
        """立っている場所を変える。to は行き先、by は今の場所からの差。"""
        o = self.things[name].root
        a = o.location.copy()
        b = Vector(g["to"]) if "to" in g else a + Vector(g.get("by", (0, 0, 0)))
        r = o.rotation_euler.z
        self.trips[name] = (a, b, r, math.radians(g["turn"]) if "turn" in g else r, self.clock[name] + g.get("wait", 0), g.get("sec", 0.3), g.get("ease", "out"))

    def walk(self):
        for name, (a, b, r0, r1, t0, sec, ease) in self.trips.items():
            k = 1.0 if sec <= 0 else min(1.0, max(0.0, (self.clock[name] - t0) / sec))
            e = {"out": 1 - (1 - k) ** 3, "in": k ** 2.4, "line": k, "both": k * k * (3 - 2 * k),
                 "back": 1 + 2.9 * (k - 1) ** 3 + 1.9 * (k - 1) ** 2}[ease]
            o = self.things[name].root
            o.location = a + (b - a) * e
            o.rotation_euler.z = r0 + (r1 - r0) * e

    def film(self, c, t, k):
        """カメラの場所を数字で決める。from / look が始め、from2 / look2 が終わり。"""
        e = {"out": 1 - (1 - k) ** 3, "in": k ** 3, "both": k * k * (3 - 2 * k)}.get(c.get("ease"), k)
        a, b = Vector(c["from"]), Vector(c.get("from2", c["from"]))
        u, v = Vector(c["look"]), Vector(c.get("look2", c["look"]))
        pos, to = a.lerp(b, e), u.lerp(v, e)
        q = c.get("shake", 0) * math.exp(-3 * k)
        pos += Vector((q * math.sin(t * 57), 0, q * math.sin(t * 71)))
        self.cam.data.lens = c.get("lens", 35)
        self.cam.data.dof.use_dof = False
        self.cam.location = pos
        self.cam.rotation_euler = ((to - pos).to_track_quat("-Z", "Y") @ Quaternion((0, 0, 1), math.radians(c.get("roll", 0)))).to_euler()

    def centre(self, name):
        th = self.things[name]
        ob = th.head if isinstance(th, Character) else th.root
        p = ob.matrix_world.translation.copy()
        return p + Vector((0, 0, 0.12)) if isinstance(th, Character) else p + Vector((0, 0, 0.25 * ob.matrix_world.to_scale().z))

    def aim(self, shot, t, k, tall):
        """shot は 'close ken push' のように、大きさ・写す相手・カメラの動きを並べたもの。"""
        words = shot.split()
        self.cam.data.lens = 58
        size = next((w for w in words if w in SHOTS), "medium")
        who = [w for w in words if w in self.things]
        width = SHOTS[size]
        if who:
            to = sum((self.centre(w) for w in who), Vector()) / len(who)
            if len(who) > 1:
                xs = [self.centre(w).x for w in who]
                width = max(width, max(xs) - min(xs) + 1.3)
        else:
            to = Vector((0, 0.1, 1.0))
        if size in ("wide", "far"):
            to.z = max(1.05, to.z - 0.15)
        elif size == "medium":
            to.z -= 0.18
        if "push" in words:
            width *= 1.16 - 0.24 * k
        if "rush" in words:
            width *= 1.35 - 0.60 * (1 - (1 - k) ** 3)
        if "pull" in words:
            width *= 0.80 + 0.42 * k
        d = width / (36 / self.cam.data.lens)
        yaw = (-16 + 32 * k) if "orbit" in words else (24 if "left" in words else -24 if "right" in words else 0)
        yaw += 0.8 * math.sin(t * 0.8)
        roll = 9 if "tilt" in words else 0
        pitch = 34 if "top" in words else -12 if "low" in words else 9
        a, b = math.radians(yaw), math.radians(pitch)
        pos = to + Vector((-d * math.sin(a) * math.cos(b), -d * math.cos(a) * math.cos(b), d * math.sin(b)))
        pos.z = max(pos.z, 0.12)
        if "shake" in words:
            q = 0.012 * d * math.exp(-3 * k)
            pos += Vector((q * math.sin(t * 57), 0, q * math.sin(t * 71)))
        self.cam.location = pos
        turn = (to - pos).to_track_quat("-Z", "Y")
        self.cam.rotation_euler = (turn @ Quaternion((0, 0, 1), math.radians(roll))).to_euler()
        cam = self.cam.data
        cam.dof.use_dof = size in ("face", "close", "medium")
        cam.dof.focus_distance = (to - pos).length - 0.3
        cam.dof.aperture_fstop = 3.2
        cam.shift_y = 0.0


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    plan, out = json.loads(Path(args[0]).read_text(encoding="utf-8")), Path(args[1])
    only = {int(a) for a in args[2:]}
    out.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.preferences.addon_enable(module="cycles")
    scene = bpy.context.scene
    engine(scene, plan)
    fps, total, done, began = plan["fps"], plan["frames"], 0, time.time()
    for spec in plan["scenes"]:
        frames = [f for f in range(spec["f0"], spec["f1"]) if (not only or f in only) and not (out / f"{f:05d}.jpg").exists()]
        if not frames:
            continue
        stage = Stage(scene, spec, plan["cast"])
        for f in range(spec["f0"], frames[-1] + 1):
            t = (f - spec["f0"]) / fps
            i = max(j for j, b in enumerate(spec["beats"]) if b["f0"] <= f)
            beat = spec["beats"][i]
            stage.tick(1 / fps if f > spec["f0"] else 0.0, 0 if beat.get("freeze") else beat.get("slow", 1), beat.get("awake", ()))
            if f == beat["f0"]:
                for name, move in beat["do"].items():
                    stage.things[name].act(move, stage.clock[name])
                for name, g in beat.get("go", {}).items():
                    stage.go(name, g)
                for name, flat in beat.get("flat", {}).items():
                    stage.things[name].press(flat, stage.clock[name])
                stage.faces.update(beat["face"])
            if f not in frames:
                continue
            stage.walk()
            for name, th in stage.things.items():
                if isinstance(th, Character):
                    m = beat["mouth"][f - beat["f0"]] if name in beat["who"] else 0.0
                    th.update(stage.clock[name], stage.faces.get(name, "normal"), m)
                else:
                    th.update(stage.clock[name])
            if stage.update_set:
                stage.update_set(stage.clock[None])
            bpy.context.view_layer.update()
            k = (f - beat["f0"]) / max(1, beat["f1"] - beat["f0"])
            if beat.get("cam"):
                stage.film(beat["cam"], t, k)
            else:
                stage.aim(beat["camera"], t, k, plan["h"] > plan["w"])
            scene.render.filepath = str(out / f"{f:05d}.jpg")
            bpy.ops.render.render(write_still=True)
            done += 1
            if done % 12 == 0:
                each = (time.time() - began) / done
                print(f"PROGRESS {f + 1}/{total}  {each:.2f}s per frame", flush=True)
    print("DONE", done, flush=True)


main()
