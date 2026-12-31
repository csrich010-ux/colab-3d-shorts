#!/usr/bin/env python3
"""台本 (YAML) から縦型の3Dアニメを作る。

  python make.py stories/asa.yaml --preview    場面ごとの静止画だけ (1分ほど)
  python make.py stories/asa.yaml --draft      小さい画質で最後まで
  python make.py stories/asa.yaml              本番
"""
import argparse
import hashlib
import json
import os
import random
import shutil
import subprocess
import sys
import time
from pathlib import Path

import numpy as np
import soundfile as sf
import yaml
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "studio"))
import captions
import moves
import sound
import voice


def check(ok, message):
    if not ok:
        raise SystemExit("台本エラー: " + message)


def listed(v):
    return [] if v is None else v if isinstance(v, list) else [v]


def spread(story):
    """as: で同じ人を別の名前で出し、many: で大勢に増やす。beats では、まとめた名前で全員を動かせる。"""
    cast = story.setdefault("cast", {})
    for sc in story["scenes"]:
        put, crowd = {}, {}
        for name, item in (sc.get("put") or {}).items():
            item = dict(item or {})
            who = item.pop("as", None)
            n = item.pop("many", 0)
            if who and not n:
                cast[name] = cast[who]
            if not n:
                put[name] = item
                continue
            rnd = random.Random(name)
            wide, (dx, dy), mess = item.pop("wide", 5), item.pop("step", [1.0, 1.0]), item.pop("mess", 0.25)
            x, y, *z = item.get("at", [0, 0])
            crowd[name] = [f"{name}{i}" for i in range(n)]
            for i, one in enumerate(crowd[name]):
                cast[one] = {**cast[who], "late": rnd.uniform(0, 3)}
                row, col = divmod(i, wide)
                at = [x + (col - (wide - 1) / 2 + 0.5 * (row % 2)) * dx + rnd.uniform(-mess, mess), y + row * dy + rnd.uniform(-mess, mess), *z]
                put[one] = {**item, "at": at}
        sc["put"] = put
        for b in sc["beats"]:
            for key in ("do", "face", "flat", "go"):
                if b.get(key):
                    b[key] = {one: v for name, v in b[key].items() for one in crowd.get(name, [name])}
            for key in ("who", "awake"):
                if b.get(key):
                    b[key] = [one for name in listed(b[key]) for one in crowd.get(name, [name])]


def build(story, fps, talk=True, here=Path(".")):
    """台本を読んで、いつ何が起きるかを決める。"""
    spread(story)
    cast, scenes, voices = story.get("cast", {}), [], []
    plan = {"subs": [], "tags": [], "words": [], "counts": [], "combos": [], "combo_word": story.get("combo_word", "回避！"), "fx": [], "sfx": [], "music": [], "cast": cast, "fps": fps,
            "title": listed(story["title"]), "accent": story.get("accent", "#ffd84a"), "layout": story.get("layout", "safe")}
    check(plan["layout"] in captions.LAYOUTS, f"layout は {' / '.join(captions.LAYOUTS)} のどれかです")
    track = voice_track = None
    if story.get("track"):       # できあがった音に絵を合わせる。カットの長さは until (秒) で書く
        track = sound.read(here / story["track"])
        voice_track = sound.read(here / story.get("voice_track", story["track"]))
    f, mood = 0, story.get("music", "cozy")
    for n, sc in enumerate(story["scenes"], 1):
        put = sc.get("put") or {}
        out = {"set": sc["set"], "put": put, "f0": f, "beats": []}
        mood = sc.get("music", mood)
        shot = "wide"
        for m, b in enumerate(sc["beats"], 1):
            where = f"scenes の{n}番目、beats の{m}番目"
            t = f / fps
            do, face = dict(b.get("do") or {}), dict(b.get("face") or {})
            for name in [*do, *face, *(b.get("go") or {}), *(b.get("flat") or {})]:
                check(name in put, f"{where}: 「{name}」が put にありません")
            for name, move in do.items():
                check(name not in cast or move in moves.MOVES, f"{where}: 動き「{move}」はありません ({', '.join(moves.MOVES)})")
            for name, look in face.items():
                check(look in moves.FACES, f"{where}: 表情「{look}」はありません ({', '.join(moves.FACES)})")
            who, wav = (b.get("who") or [None])[0], None
            if track is not None:
                sec = b["until"] - t if "until" in b else b.get("sec", 1.0)
            elif b.get("wav"):
                wav = voice.load(b["wav"])
                sec = len(wav) / voice.RATE + b.get("pause", 0.12)
            elif b.get("say"):
                text = b["say"]
                if talk:
                    v = cast.get(who, {}).get("voice", story.get("voice", "F1"))
                    wav = voice.speak(b.get("read", text).replace("\n", ""), v, cast.get(who, {}).get("speed", 0.98))
                sec = (len(wav) / voice.RATE if wav is not None else 0.4 + 0.13 * len(text)) + b.get("pause", 0.18)
            else:
                sec = 1.0
            sec = max(sec, b.get("sec", 0))
            k = max(2, round(sec * fps))
            sec = k / fps
            if track is not None and who:
                i = int(t * voice.RATE)
                wav = voice_track[i:i + int(sec * voice.RATE)]
            if wav is not None and track is None:
                voices.append((t + 0.04, wav))
            if b.get("say") or b.get("text"):
                plan["subs"].append((t, t + sec, b.get("text", b.get("say")), bool(b.get("hot"))))
            if b.get("tag"):
                plan["tags"].append((t, t + sec, str(b["tag"])))
            if b.get("word"):
                plan["words"].append((t, t + sec, str(b["word"])))
            if b.get("combo"):
                plan["combos"].append((t, t + sec, b["combo"]))
            if b.get("count"):
                plan["counts"].append((t, t + sec, b["count"]))
            if b.get("fx"):
                for name in listed(b["fx"]):
                    check(name in captions.FX, f"{where}: 効果「{name}」はありません ({', '.join(captions.FX)})")
                plan["fx"].append((t, t + sec, listed(b["fx"])))
            for s in listed(b.get("sfx")):
                name, _, late = str(s).partition("@")
                check(sound.has(name), f"{where}: 効果音「{name}」はありません ({', '.join(sound.SFX)})")
                plan["sfx"].append((t + float(late or 0), name))
            shot = b.get("camera", shot)
            out["beats"].append({"f0": f, "f1": f + k, "do": do, "face": face, "who": b.get("who") or [], "go": b.get("go") or {}, "slow": b.get("slow", 1), "camera": shot, "cam": b.get("cam"), "flat": b.get("flat") or {},
                                 "freeze": bool(b.get("freeze")), "awake": listed(b.get("awake")),
                                 "mouth": voice.mouth(wav, k, fps) if wav is not None else [0.0] * k})
            f += k
        out["f1"] = f
        t0, t1 = out["f0"] / fps, f / fps
        if plan["music"] and plan["music"][-1][2] == mood:
            plan["music"][-1] = (plan["music"][-1][0], t1, mood)
        else:
            plan["music"].append((t0, t1, mood))
        scenes.append(out)
    plan.update(scenes=scenes, frames=f, seconds=f / fps)
    if track is not None:
        track = np.pad(track, (0, max(0, int(plan["seconds"] * sound.RATE) - len(track))))[:int(plan["seconds"] * sound.RATE)]
        plan["track"], voices = True, track
    return plan, voices


def blender(plan, folder, only=()):
    exe = os.environ.get("BLENDER") or shutil.which("blender") or "/opt/blender/blender"
    cmd = [exe, "-b", "--python-exit-code", "1", "--python", str(HERE / "studio/render.py"), "--",
           str(folder / "plan.json"), str(folder / "frames"), *map(str, only)]
    log = open(folder / "blender.log", "w")
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for line in p.stdout:
        log.write(line)
        if line.startswith(("PROGRESS", "render device", "DONE")):
            print("  " + line.rstrip(), flush=True)
    if p.wait():
        log.close()
        print("".join(open(folder / "blender.log").readlines()[-25:]))
        raise SystemExit("Blender が止まりました。上のログを見てください。")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("story")
    ap.add_argument("--preview", action="store_true", help="静止画だけ")
    ap.add_argument("--draft", action="store_true", help="小さい画質")
    ap.add_argument("--fps", type=int)
    ap.add_argument("--samples", type=int)
    ap.add_argument("--no-voice", action="store_true")
    ap.add_argument("--at", type=float, nargs="+", help="この秒の静止画だけ (--preview と一緒に使う)")
    ap.add_argument("-o", "--out")
    a = ap.parse_args()
    began = time.time()

    story = yaml.safe_load(Path(a.story).read_text(encoding="utf-8"))
    small = a.preview or a.draft
    fps = a.fps or (12 if small else 24)
    print("1/4 台本と声")
    plan, voices = build(story, fps, not a.no_voice and story.get("talk", True), Path(a.story).parent)
    w = 540 if small else 1080
    plan.update(w=w, h=w * captions.LAYOUTS[plan["layout"]][1] // captions.W, samples=a.samples or (16 if small else 40))
    print(f"  {plan['seconds']:.1f}秒 / {plan['frames']}コマ")

    # 内容ごとに保存先を分ける。同じ内容なら、止まった所から続けられる
    look = {k: plan[k] for k in ("scenes", "cast", "fps", "w", "h", "samples")}
    code = b"".join(p.read_bytes() for p in sorted((HERE / "studio").glob("*.py")) if p.stem in ("render", "cast", "props", "sets", "moves", "looks"))
    key = hashlib.md5(json.dumps(look, sort_keys=True).encode() + code).hexdigest()[:10]
    name = Path(a.story).stem
    folder = Path("work") / f"{name}-{key}"
    (folder / "frames").mkdir(parents=True, exist_ok=True)
    (folder / "plan.json").write_text(json.dumps(plan, ensure_ascii=False), encoding="utf-8")
    Path("out").mkdir(exist_ok=True)
    art = captions.Captions(plan)

    if a.preview:
        print("2/4 静止画")
        beats = [b for s in plan["scenes"] for b in s["beats"]]
        picks = [b["f0"] + (b["f1"] - b["f0"]) * 6 // 10 for b in beats]
        if a.at:
            picks = [min(plan["frames"] - 1, round(s * fps)) for s in a.at]
        blender(plan, folder, picks)
        cols = 6
        sheet = Image.new("RGB", (cols * 270, -(-len(picks) // cols) * 480))
        for i, f in enumerate(picks):
            im = art.draw(Image.open(folder / "frames" / f"{f:05d}.jpg"), f / fps).resize((270, 480), Image.LANCZOS)
            sheet.paste(im, (i % cols * 270, i // cols * 480))
        dst = Path(a.out or f"out/{name}_preview.jpg")
        sheet.save(dst, quality=90)
        print(f"できました: {dst}  ({time.time() - began:.0f}秒)")
        return

    print("2/4 レンダリング")
    blender(plan, folder)
    print("3/4 音")
    sf.write(folder / "sound.wav", voices if plan.get("track") else sound.mix(plan, voices), sound.RATE)
    print("4/4 字幕と書き出し")
    dst = Path(a.out or f"out/{name}{'_draft' if a.draft else ''}.mp4")
    p = subprocess.Popen(["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{captions.W}x{captions.H}",
                          "-r", str(fps), "-i", "-", "-i", str(folder / "sound.wav"), "-c:v", "libx264", "-preset", "medium", "-crf", "18",
                          "-pix_fmt", "yuv420p", "-r", str(max(fps, 24)), "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart",
                          "-shortest", str(dst)], stdin=subprocess.PIPE)
    for f in range(plan["frames"]):
        with Image.open(folder / "frames" / f"{f:05d}.jpg") as im:
            p.stdin.write(art.draw(im.convert("RGB"), f / fps).tobytes())
    p.stdin.close()
    if p.wait():
        raise SystemExit("ffmpeg が止まりました。")
    print(f"できました: {dst}  ({(time.time() - began) / 60:.1f}分)")


if __name__ == "__main__":
    main()
