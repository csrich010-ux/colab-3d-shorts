"""音楽と効果音。計算で作る。sounds フォルダーにファイルを置けば、そちらを使う。"""
import subprocess
from pathlib import Path

import numpy as np

RATE = 44100
rng = np.random.default_rng(3)


def _t(sec):
    return np.arange(int(sec * RATE)) / RATE


def _env(t, a=0.004, d=8.0):
    return np.minimum(1, t / a) * np.exp(-t * d)


def _sweep(f0, f1, sec, curve=1.0):
    t = _t(sec)
    f = f0 * (f1 / f0) ** ((t / sec) ** curve)
    return np.sin(2 * np.pi * np.cumsum(f) / RATE), t


def _noise(sec, low=0.0, high=1.0):
    x = np.fft.rfft(rng.normal(size=int(sec * RATE)))
    f = np.linspace(0, 1, len(x))
    x[(f < low) | (f > high)] = 0
    y = np.fft.irfft(x, int(sec * RATE))
    return y / (np.abs(y).max() + 1e-9)


def ring(sec=1.2):
    t = _t(sec)
    bell = sum(np.sin(2 * np.pi * f * t) * a for f, a in ((2093, 1), (2637, .7), (4186, .35), (5274, .2)))
    return 0.22 * bell * (0.35 + 0.65 * (np.sin(2 * np.pi * 15 * t) > 0)) * np.minimum(1, (sec - t) * 20)


def pop():
    y, t = _sweep(320, 1100, 0.09)
    return 0.6 * y * _env(t, 0.002, 26)


def boing():
    t = _t(0.55)
    f = 190 + 120 * np.sin(2 * np.pi * 11 * t) * np.exp(-t * 5) + 90 * t
    return 0.55 * np.sin(2 * np.pi * np.cumsum(f) / RATE) * _env(t, 0.003, 5)


def thud():
    y, t = _sweep(170, 48, 0.28, 0.5)
    return 0.9 * y * _env(t, 0.002, 13) + 0.25 * _noise(0.28, 0, 0.12) * _env(t, 0.001, 32)


def whoosh(sec=0.55):
    t = _t(sec)
    return 0.45 * _noise(sec, 0.02, 0.22) * np.sin(np.pi * t / sec) ** 2


def rocket(sec=2.6):
    t = _t(sec)
    y = 0.65 * _noise(sec, 0.0, 0.035) + 0.30 * _noise(sec, 0.02, 0.2)
    return y * np.minimum(1, t / 0.25) * np.minimum(1, (sec - t) / 0.7)


def boom():
    t = _t(1.3)
    y, _ = _sweep(95, 30, 1.3, 0.5)
    return 0.9 * y * _env(t, 0.003, 4) + 0.5 * _noise(1.3, 0, 0.08) * _env(t, 0.002, 6)


def sparkle():
    out = np.zeros(int(0.95 * RATE))
    for i, f in enumerate((1568, 2093, 2637, 3136, 4186)):
        t = _t(0.55)
        s = int(i * 0.065 * RATE)
        out[s:s + len(t)] += 0.17 * np.sin(2 * np.pi * f * t) * _env(t, 0.002, 8)
    return out


def gasp():
    y, t = _sweep(420, 1250, 0.24, 0.7)
    return 0.42 * (y + 0.35 * np.sign(y)) * _env(t, 0.01, 6)


def rise(sec=0.8):
    y, t = _sweep(260, 1500, sec, 1.3)
    return 0.3 * y * np.minimum(1, (sec - t) * 12) * np.minimum(1, t * 30)


def fail():
    out = np.zeros(int(1.75 * RATE))
    for i, f in enumerate((392, 370, 349, 330)):
        sec = 0.95 if i == 3 else 0.34
        t = _t(sec)
        w = f * (1 + 0.018 * np.sin(2 * np.pi * 6 * t) * (i == 3))
        y = sum(np.sin(2 * np.pi * np.cumsum(w * np.ones_like(t)) * k / RATE) / k for k in range(1, 7))
        s = int(i * 0.27 * RATE)
        n = min(len(t), len(out) - s)
        out[s:s + n] += (0.22 * y * np.minimum(1, t * 40) * np.exp(-t * (1.8 if i == 3 else 4)))[:n]
    return out


def buzz(sec=0.8):
    t = _t(sec)
    return 0.4 * np.sign(np.sin(2 * np.pi * 155 * t)) * (np.sin(2 * np.pi * 2.5 * t) > -0.2) * 0.4


def ding():
    t = _t(0.9)
    return 0.4 * (np.sin(2 * np.pi * 1319 * t) + 0.4 * np.sin(2 * np.pi * 2637 * t)) * _env(t, 0.002, 5)


def _clicks(sec, rate, vol):
    out = np.zeros(int(sec * RATE))
    for i in range(int(sec * rate)):
        t = _t(0.03)
        y = _noise(0.03, 0.10, 0.65) * _env(t, 0.0008, 150) + 0.6 * np.sin(2 * np.pi * (260 + 60 * (i % 3)) * t) * _env(t, 0.001, 130)
        s = int((i / rate + rng.uniform(0, 0.3 / rate)) * RATE)
        n = min(len(y), len(out) - s)
        out[s:s + n] += vol * y[:n]
    return out


def keys():
    return _clicks(1.0, 6, 0.55)


def keysfast():
    return _clicks(1.2, 22, 0.55)


def keysmad():
    return _clicks(1.3, 48, 0.50)


def impact():
    t = _t(1.1)
    y, _ = _sweep(150, 34, 1.1, 0.45)
    hit = sum(np.sign(np.sin(2 * np.pi * f * t)) for f in (110, 165, 220, 277)) / 4
    return 0.95 * y * _env(t, 0.002, 5) + 0.35 * hit * _env(t, 0.003, 7) + 0.5 * _noise(1.1, 0.0, 0.3) * _env(t, 0.001, 14)


def riser(sec=1.2):
    t = _t(sec)
    y, _ = _sweep(180, 1900, sec, 1.6)
    return (0.22 * y + 0.35 * _noise(sec, 0.03, 0.5)) * (t / sec) ** 2


def zap():
    t = _t(0.35)
    y, _ = _sweep(2400, 180, 0.35, 0.5)
    return 0.4 * (np.sign(y) * 0.6 + _noise(0.35, 0.1, 0.8) * 0.5) * _env(t, 0.002, 9)


def scratch():
    y, t = _sweep(900, 90, 0.34, 0.6)
    return 0.55 * (np.sign(y) * 0.4 + _noise(0.34, 0.02, 0.25) * 0.7) * np.sin(np.pi * t / 0.34)


SFX = {f.__name__: f for f in (ring, pop, boing, thud, whoosh, rocket, boom, sparkle, gasp, rise, fail, buzz, ding,
                                keys, keysfast, keysmad, impact, riser, zap, scratch)}


# --- 音楽 ---

def _hz(n):
    return 440 * 2 ** ((n - 69) / 12)


def _pluck(n, sec=0.7, bright=0.5):
    t, f = _t(sec), _hz(n)
    y = np.sin(2 * np.pi * f * t) + bright * np.sin(4 * np.pi * f * t) * np.exp(-t * 9) + 0.25 * np.sin(8 * np.pi * f * t) * np.exp(-t * 22)
    return y * _env(t, 0.003, 6.5)


def _saw(n, sec):
    t, f = _t(sec), _hz(n)
    y = sum(np.sin(2 * np.pi * f * k * t) / k * np.exp(-t * k * 1.6) for k in range(1, 12))
    return np.tanh(1.6 * y) * _env(t, 0.004, 3.5) * np.minimum(1, (sec - t) * 60)


def _pad(n, sec):
    t, f = _t(sec), _hz(n)
    y = sum(np.sin(2 * np.pi * f * d * t) for d in (0.997, 1.0, 1.004)) / 3
    return y * np.minimum(1, t / 0.5) * np.minimum(1, (sec - t) / 0.5)


def _kick():
    y, t = _sweep(130, 45, 0.2, 0.5)
    return y * _env(t, 0.002, 16)


def _hat():
    t = _t(0.05)
    return _noise(0.05, 0.4, 0.95) * _env(t, 0.001, 70)


def _clap():
    t = _t(0.13)
    return _noise(0.13, 0.06, 0.4) * _env(t, 0.001, 30)


#          テンポ、コード (根音, 短調か)、メロディ
MOODS = {
    "cozy": (96, ((60, 0), (57, 1), (65, 0), (55, 0)), (0, 7, 4, 7, 12, 7, 4, 7)),
    "upbeat": (132, ((60, 0), (67, 0), (57, 1), (65, 0)), (0, 4, 7, 12, 7, 12, 16, 12)),
    "sneaky": (112, ((57, 1), (57, 1), (62, 1), (64, 0)), (0, None, 3, None, 7, 6, 5, None)),
    "chase": (156, ((57, 1), (65, 0), (60, 0), (64, 0)), (0, 12, 7, 12, 3, 12, 7, 12)),
    "rush": (172, ((57, 1), (57, 1), (60, 0), (55, 0)), (12, 0, 12, 15, 12, 0, 10, 7)),
    "space": (76, ((57, 1), (65, 0), (60, 0), (67, 0)), (12, None, 19, None, 16, None, 24, None)),
}


def music(mood, sec):
    out = np.zeros(int(sec * RATE) + RATE)
    if mood not in MOODS:
        return out[:int(sec * RATE)]
    bpm, chords, steps = MOODS[mood]
    beat = 60 / bpm

    def put(y, at, vol):
        i = int(at * RATE)
        if i < len(out):
            n = min(len(y), len(out) - i)
            out[i:i + n] += vol * y[:n]
    kick, hat, clap = _kick(), _hat(), _clap()
    for bar in range(int(sec / (4 * beat)) + 1):
        root, minor = chords[bar % 4]
        t0 = bar * 4 * beat
        triad = (0, 3 if minor else 4, 7)
        if mood == "space":
            for k in triad:
                put(_pad(root - 12 + k, 4 * beat + 0.5), t0, 0.10)
        else:
            for b in (1, 3) if mood != "chase" else (0.5, 1.5, 2.5, 3.5):
                for k in triad:
                    put(_pluck(root + k, 0.3, 0.3), t0 + b * beat, 0.07)
            for b in (0, 2) if mood != "chase" else (0, 1, 2, 3):
                put(_pluck(root - 24 + (7 if b == 2 else 0), 0.45, 0.8), t0 + b * beat, 0.24)
        for i, st in enumerate(steps):
            if st is not None:
                st = {4: 3, 16: 15}.get(st, st) if minor else st
                put(_pluck(root + 12 + st - (12 if mood == "sneaky" else 0), 0.5), t0 + i * beat / 2, 0.085)
        if mood == "rush":
            for i in range(8):      # 刻むベース
                put(_saw(root - 24, beat * 0.42), t0 + i * beat / 2, 0.30)
            for b in (0, 1.25, 2.5):
                put(kick, t0 + b * beat, 0.62)
            for b in (1, 3):
                put(clap, t0 + b * beat, 0.42)
            for i in range(16):
                put(hat, t0 + i * beat / 4, 0.13 if i % 2 == 0 else 0.07)
        if mood in ("upbeat", "chase"):
            for b in range(4):
                put(kick, t0 + b * beat, 0.40)
                put(hat, t0 + (b + 0.5) * beat, 0.09)
            for b in (1, 3):
                put(clap, t0 + b * beat, 0.16)
        elif mood in ("cozy", "sneaky"):
            for b in range(4):
                put(hat, t0 + (b + 0.5) * beat, 0.04)
    return out[:int(sec * RATE)]


def read(path):
    """音声ファイルを読む。mp3 も wav も、同じ速さのモノラルにそろえる。"""
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
                         stdout=subprocess.PIPE, check=True).stdout
    return np.frombuffer(raw, dtype="<f4").astype(np.float64)


def own(name):
    """sounds フォルダーに同じ名前のファイルがあれば、そちらを使う。"""
    for f in sorted(Path("sounds").glob(f"{name}.*")):
        if f.suffix.lower() in (".mp3", ".wav", ".ogg", ".m4a", ".flac"):
            return f
    return None


def has(name):
    return name in SFX or own(name) is not None


def effect(name):
    f = own(name)
    if f is None:
        return SFX[name]()
    y = read(f)
    return y / max(1e-6, np.abs(y).max()) * 0.9


def song(mood, sec):
    f = own("bgm_" + mood)
    if f is None:
        return music(mood, sec)
    y = read(f)
    y = y / max(1e-6, np.sqrt(np.mean(y ** 2))) * 0.16
    n = int(sec * RATE)
    return np.tile(y, -(-n // len(y)))[:n].copy()


def mix(plan, voices):
    """時間はすべて秒。だれかが話しているあいだは音楽を下げる。"""
    n = int(plan["seconds"] * RATE)
    voice, fx, bgm = np.zeros(n), np.zeros(n), np.zeros(n)

    def put(track, y, at, vol=1.0):
        i = int(at * RATE)
        m = min(len(y), n - i)
        if m > 0:
            track[i:i + m] += vol * y[:m]
    for at, wav in voices:
        put(voice, wav, at, 0.9)
    for at, name in plan["sfx"]:
        put(fx, effect(name), at, 0.55)
    for a, b, mood in plan["music"]:
        y = song(mood, b - a)
        k = min(len(y), int(0.06 * RATE))
        if k:
            y[-k:] *= np.linspace(1, 0, k)
        put(bgm, y, a, 0.55)
    w = int(0.12 * RATE)
    talk = np.convolve(np.abs(voice) > 0.02, np.ones(w) / w, "same") if voices else np.zeros(n)
    y = voice + fx + bgm * (1 - 0.55 * np.clip(talk * 1.6, 0, 1))
    y = np.tanh(y * 1.15)
    tail = int(0.25 * RATE)
    y[-tail:] *= np.linspace(1, 0, tail)
    return (y / max(1e-6, np.abs(y).max()) * 0.89).astype(np.float32)
