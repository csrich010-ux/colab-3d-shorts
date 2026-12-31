"""体の動き。どれも「時間を受け取ってポーズを返す」関数。

手は体から見た位置、足は地面での位置。
+x が本人の左、-y が正面、単位はだいたいメートル。
"""
import math

S, C, PI = math.sin, math.cos, math.pi


def rest():
    return {
        "off": (0, 0, 0), "tilt": (0, 0, 0), "head": (0, 0, 0),
        "hl": (0.36, -0.03, 0.34), "hr": (-0.36, -0.03, 0.34),
        "fl": (0.12, 0, 0), "fr": (-0.12, 0, 0), "squash": 1.0,
    }


def pose(**kw):
    p = rest()
    p.update(kw)
    return p


def bump(t, period, sharp=1.0):
    return abs(S(PI * t / period)) ** sharp


def idle(t):
    b = S(t * 2.4)
    return pose(squash=1 + 0.012 * b, head=(0, 2 * S(t * 0.9), 3 * S(t * 0.7)))


def talk(t):
    a, b = S(t * 5.1), S(t * 3.7 + 1)
    return pose(head=(4 * a, 3 * b, 5 * S(t * 1.9)), hl=(0.38, -0.20 - 0.05 * a, 0.52 + 0.08 * b),
                hr=(-0.38, -0.16, 0.42 + 0.06 * a), squash=1 + 0.015 * a)


def wave(t):
    return pose(hr=(-0.52 - 0.12 * S(t * 11), -0.10, 1.12), head=(0, -6, 0), tilt=(0, 3, 0))


def point(t):
    return pose(hr=(-0.30, -0.62 - 0.03 * S(t * 9), 0.74), tilt=(7, 0, 8), head=(-3, 0, -4))


def shock(t):
    k = math.exp(-t * 5)
    return pose(off=(0, 0.05, 0.22 * k * bump(t, 0.35)), hl=(0.50, -0.12, 0.98), hr=(-0.50, -0.12, 0.98),
                squash=1 + 0.12 * k, tilt=(-7, 0, 0), head=(-6, 0, 1.5 * S(t * 40)))


def panic(t):
    w = S(t * 22)
    return pose(hl=(0.40, -0.12, 1.12 + 0.04 * w), hr=(-0.40, -0.12, 1.12 - 0.04 * w), off=(0.03 * w, 0, bump(t, 0.16) * 0.05),
                head=(0, 6 * S(t * 17), 14 * S(t * 7)), fl=(0.12, 0, 0.09 * max(0, w)), fr=(-0.12, 0, 0.09 * max(0, -w)))


def cheer(t):
    j = bump(t, 0.42)
    return pose(off=(0, 0, 0.26 * j), hl=(0.42, -0.04, 1.18 + 0.06 * j), hr=(-0.42, -0.04, 1.18 + 0.06 * j), squash=0.93 + 0.10 * j,
                fl=(0.13, 0, 0.24 * j), fr=(-0.13, 0, 0.24 * j), head=(-8 * j, 0, 0))


def jump(t):
    j = bump(t, 0.6)
    return pose(off=(0, 0, 0.45 * j), squash=0.88 + 0.16 * j, fl=(0.12, 0.08 * j, 0.43 * j), fr=(-0.12, -0.05, 0.43 * j),
                hl=(0.46, -0.05, 0.45 + 0.4 * j), hr=(-0.46, -0.05, 0.45 + 0.4 * j))


def _step(t, rate, reach, lift, lean, swing, bob):
    a = t * rate
    s = S(a)
    return pose(off=(0, 0, bob * abs(C(a))), tilt=(lean, 0, 5 * s), head=(-lean * 0.6, 0, -5 * s),
                fl=(0.11, -reach * s, lift * max(0, C(a))), fr=(-0.11, reach * s, lift * max(0, -C(a))),
                hl=(0.34, swing * s - 0.05, 0.42 + 0.10 * abs(s)), hr=(-0.34, -swing * s - 0.05, 0.42 + 0.10 * abs(s)))


def walk(t):
    return _step(t, 8.5, 0.20, 0.10, 4, 0.20, 0.04)


def run(t):
    return _step(t, 17, 0.34, 0.22, 15, 0.34, 0.10)


def dance(t):
    a = t * PI * 2          # 1秒に2拍
    s, d = S(a), S(2 * a)
    return pose(off=(0.10 * s, 0, 0.07 * abs(d)), tilt=(0, 9 * s, 12 * s), head=(6 * d, -10 * s, 0),
                hl=(0.44, -0.16, 0.72 + 0.34 * s), hr=(-0.44, -0.16, 0.72 - 0.34 * s),
                fl=(0.15, 0, 0.12 * max(0, -s)), fr=(-0.15, 0, 0.12 * max(0, s)), squash=1 + 0.05 * d)


def think(t):
    return pose(hr=(-0.10, -0.36, 0.76), hl=(0.12, -0.32, 0.46), head=(5, 8, 12 + 3 * S(t * 1.6)), tilt=(0, -2, 0))


def sad(t):
    return pose(head=(24 + 2 * S(t * 1.6), 0, 0), tilt=(10, 0, 0), hl=(0.30, -0.10, 0.26), hr=(-0.30, -0.10, 0.26), squash=0.95 + 0.012 * S(t * 1.6))


def stretch(t):
    k = min(1, t / 0.5)
    return pose(hl=(0.34, 0, 0.5 + 0.78 * k), hr=(-0.34, 0, 0.5 + 0.78 * k), tilt=(-8 * k, 4 * S(t * 2.2), 0), head=(-12 * k, 0, 0), squash=1 + 0.06 * k)


def shiver(t):
    w = S(t * 45)
    return pose(hl=(0.10, -0.32, 0.56), hr=(-0.10, -0.32, 0.50), off=(0.012 * w, 0, 0), head=(8, 2 * w, 0), squash=0.95)


def sleep(t):
    b = S(t * 1.9)
    return pose(head=(8 + 3 * b, 17, 6), squash=1 + 0.025 * b, hl=(0.34, -0.26, 0.34), hr=(-0.34, -0.26, 0.34))


def slap(t):
    """本人の左に手を伸ばしてたたく。"""
    k = 0.5 - 0.5 * C(min(1, t / 0.18) * PI)
    hit = bump(max(0, t - 0.18), 0.22) * math.exp(-max(0, t - 0.18) * 2.2)
    return pose(hl=(0.34 + 0.36 * k, -0.26 - 0.06 * k, 0.40 + 0.20 * k + 0.30 * hit), tilt=(0, 9 * k, 0), head=(6, 12, -12 * k))


def hug(t):
    return pose(hl=(0.14, -0.38, 0.52), hr=(-0.14, -0.38, 0.46), head=(8, 6 * S(t * 2), 0))


def fly(t):
    return pose(off=(0, 0, 0.10 + 0.05 * S(t * 3)), hl=(0.66, 0, 0.78 + 0.06 * S(t * 6)), hr=(-0.66, 0, 0.78 - 0.06 * S(t * 6)),
                fl=(0.16, 0.1, 0.12), fr=(-0.16, 0.05, 0.16), head=(-6, 0, 0), tilt=(0, 4 * S(t * 2), 0))


def _keys(t, rate, lift, lean, jitter):
    a = t * rate
    w = S(t * 63) * jitter
    return pose(hl=(0.17 + 0.05 * S(a * 0.7), -0.46, 0.70 + lift * abs(S(a))), hr=(-0.17 + 0.05 * S(a * 0.9), -0.46, 0.70 + lift * abs(C(a))),
                tilt=(lean, 0, 2 * S(a * 0.5)), head=(6 + 5 * jitter * S(a), 3 * S(a * 0.5), 0), off=(0.02 * w, 0, 0.012 * abs(w)))


def type(t):
    return _keys(t, 9, 0.05, 4, 0)


def typefast(t):
    return _keys(t, 34, 0.10, 8, 0.5)


def typemad(t):
    return _keys(t, 57, 0.15, 12, 1.4)


def shout(t):
    w = S(t * 55)
    return pose(tilt=(-10 + 3 * w, 0, 0), head=(-10 + 2 * w, 0, 0), hl=(0.34, -0.10, 0.36), hr=(-0.34, -0.10, 0.36), squash=1.05 + 0.02 * w, off=(0.012 * w, 0, 0))


def bow(t):
    k = 0.5 - 0.5 * C(min(1, t / 0.35) * PI)
    return pose(tilt=(38 * k, 0, 0), head=(12 * k, 0, 0), hl=(0.20, -0.16, 0.34), hr=(-0.20, -0.16, 0.34))


def blown(t):
    w = S(t * 40)
    return pose(tilt=(-18 + 2 * w, 0, 3 * w), head=(-12, 0, 4 * w), hl=(0.50, 0.10, 0.80 + 0.03 * w), hr=(-0.50, 0.10, 0.80 - 0.03 * w), off=(0, 0.06, 0.02 * abs(w)))


def crossarms(t):
    return pose(hl=(-0.10, -0.33, 0.60), hr=(0.10, -0.36, 0.55), tilt=(-4, 0, 0), head=(-4, 2 * S(t * 1.3), 0), squash=1 + 0.012 * S(t * 2))


def offer(t):
    """両手で紙を差し出す。"""
    w = S(t * 38)
    return pose(tilt=(16, 0, 0), head=(6, 1.5 * w, 0), hl=(0.13, -0.52 + 0.006 * w, 0.72), hr=(-0.13, -0.52 - 0.006 * w, 0.72), off=(0.004 * w, 0, 0))


def dogeza(t):
    k = 0.5 - 0.5 * C(min(1, t / 0.16) * PI)
    b = bump(t, 0.24) * 5
    return pose(off=(0, 0.10 * k, -0.10 * k), tilt=((60 + b) * k, 0, 0), head=(-34 * k, 0, 0), hl=(0.22, -0.55 * k, 0.40 + 0.42 * k),
                hr=(-0.22, -0.55 * k, 0.40 + 0.42 * k), fl=(0.13, 0.34 * k, 0), fr=(-0.13, 0.34 * k, 0))


def crawl(t):
    a = S(t * 9)
    return pose(tilt=(12, 0, 6 * a), head=(-8, 0, 9 * a), hl=(0.52, -0.30 - 0.20 * a, 0.62), hr=(-0.52, -0.30 + 0.20 * a, 0.62), off=(0, 0.04 * a, 0))


def lift(t):
    """片手を振り上げる。"""
    k, w = min(1, t / 0.18), S(t * 50)
    return pose(hr=(-0.40, -0.16, 0.40 + 0.86 * k), hl=(0.30, -0.42, 0.52), tilt=(-9 * k, -5 * k, 0), head=(-4 + w, 0, 0))


def slam(t):
    k = min(1, t / 0.07)
    q = math.exp(-t * 9) * S(t * 40)
    return pose(hr=(-0.22, -0.16 - 0.44 * k, 1.26 - 0.62 * k), hl=(0.30, -0.42, 0.52), tilt=(18 * k + 4 * q, 0, 0), head=(8 * k, 0, 0))


def surf(t):
    a = S(t * 5)
    return pose(tilt=(12, 7 * a, 52), head=(-6, 0, -46), hl=(0.62, -0.10, 0.86 + 0.10 * a), hr=(-0.62, 0.02, 0.80 - 0.10 * a), off=(0, 0, -0.07 + 0.02 * a),
                fl=(0.26, -0.06, 0), fr=(-0.26, 0.10, 0), squash=0.95)


def lounge(t):
    b = S(t * 2.4)
    return pose(tilt=(-48, 0, 0), head=(30 + 2 * b, 0, 0), hl=(0.40, 0.10, 1.02), hr=(-0.44, -0.34, 0.66 + 0.04 * b),
                fl=(0.12, -0.66, 0.04), fr=(-0.12, -0.62, 0.10 + 0.03 * b), squash=1 + 0.012 * b)


def star(t):
    """大の字で飛び上がる。"""
    j = bump(t + 0.12, 0.72, 0.7)
    return pose(off=(0, 0, 0.75 * j), hl=(0.62, -0.05, 1.12), hr=(-0.62, -0.05, 1.12), fl=(0.36, 0, 0.75 * j + 0.05), fr=(-0.36, 0, 0.75 * j + 0.05), head=(-10, 0, 6 * S(t * 9)))


def sit(t):
    return pose(hl=(0.40, -0.26, 0.50), hr=(-0.40, -0.26, 0.50), tilt=(-6, 0, 0), head=(4, 3 * S(t * 1.1), 0), fl=(0.12, -0.34, 0.04), fr=(-0.12, -0.34, 0.04))


def dodge(t):
    """のけぞってよける。"""
    k = 1 - (1 - min(1, t / 0.22)) ** 3
    a = t * 9
    return pose(tilt=(-74 * k, 0, 0), off=(0, 0.16 * k, 0.04 * k), head=(30 * k, 0, 0), hl=(0.62, 0.05 + 0.26 * C(a), 0.80 + 0.26 * S(a)), hr=(-0.62, 0.05 - 0.26 * C(a), 0.80 - 0.26 * S(a)),
                fl=(0.19, -0.05, 0), fr=(-0.19, -0.05, 0))


def glide(t):
    """腕を組んだまま、足だけ全力で走る。"""
    p = _step(t, 24, 0.36, 0.20, 5, 0, 0.03)
    p.update(hl=(-0.10, -0.33, 0.60), hr=(0.10, -0.36, 0.55), head=(-3, 0, 0), tilt=(5, 0, 0))
    return p


def chase(t):
    """両手を前にのばして追いかける。"""
    p = _step(t, 18, 0.36, 0.24, 16, 0, 0.11)
    p.update(hl=(0.24, -0.62, 0.88 + 0.07 * S(t * 18)), hr=(-0.24, -0.62, 0.88 - 0.07 * S(t * 18)), head=(-12, 0, 7 * S(t * 9)))
    return p


def flee(t):
    """両手を上げて逃げる。"""
    p = _step(t, 21, 0.40, 0.26, 10, 0, 0.12)
    p.update(hl=(0.40, -0.10, 1.12 + 0.06 * S(t * 21)), hr=(-0.40, -0.10, 1.12 - 0.06 * S(t * 21)), head=(-8, 0, 9 * S(t * 10)))
    return p


def tired(t):
    """ひざに手をついて、肩で息をする。"""
    b = S(t * 7)
    return pose(tilt=(36 + 3 * b, 0, 0), head=(-20 + 5 * b, 0, 0), hl=(0.17, -0.21, 0.40), hr=(-0.17, -0.21, 0.40), squash=0.97 + 0.03 * b)


def sing(t):
    a = S(t * 2.6)
    return pose(tilt=(-9, 6 * a, 0), head=(-10, 0, 8 * a), hl=(0.30, -0.34, 0.66), hr=(-0.60, -0.30, 1.00 + 0.06 * a), squash=1.04 + 0.03 * S(t * 30))


def sneak(t):
    """そろりそろりと歩く。"""
    p = _step(t, 5.5, 0.17, 0.16, 12, 0, 0.05)
    p.update(hl=(0.24, -0.34, 0.62), hr=(-0.24, -0.34, 0.62), head=(-4, 0, 16 * S(t * 2.7)))
    return p


def cower(t):
    """見上げて、手でかばう。"""
    w = S(t * 46)
    return pose(tilt=(-8, 0, 0), head=(-22, 2 * w, 0), hl=(0.44, -0.20, 1.10 + 0.02 * w), hr=(-0.44, -0.20, 1.10 - 0.02 * w), off=(0.008 * w, 0, 0), squash=0.96)


MOVES = {f.__name__: f for f in (idle, talk, wave, point, shock, panic, cheer, jump, walk, run, dance, think, sad,
                                 stretch, shiver, sleep, slap, hug, fly, type, typefast, typemad, crossarms, shout, bow, blown,
                                 offer, dogeza, crawl, lift, slam, surf, lounge, star, sit, cower,
                                 dodge, glide, chase, flee, tired, sing, sneak)}


def mix(a, b, k):
    out = {}
    for key in a:
        if key == "squash":
            out[key] = a[key] + (b[key] - a[key]) * k
        else:
            out[key] = tuple(x + (y - x) * k for x, y in zip(a[key], b[key]))
    return out


# 表情: 目の開き、眉の高さ、眉の角度 (+ 困り、- 怒り)、口の形
FACES = {
    "normal": (1.0, 0.0, 4, "flat"), "happy": (1.0, 0.02, 6, "smile"), "joy": (0.0, 0.03, 8, "grin"),
    "sleepy": (0.42, -0.01, 8, "flat"), "sleep": (0.0, 0.0, 6, "small"), "shock": (1.25, 0.06, 6, "o"),
    "angry": (0.85, -0.035, -20, "frown"), "sad": (0.85, 0.01, 24, "frown"), "smug": (0.55, 0.02, -8, "smile"),
    "worried": (1.1, 0.03, 20, "small"), "cold": (0.50, -0.03, -14, "frown"), "scream": (1.35, 0.07, 22, "wide"),
}
