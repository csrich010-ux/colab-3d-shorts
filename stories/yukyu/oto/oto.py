"""声と効果音と音楽を、秒の時間表どおりに重ねて1本の音にする。

  python sozai.py     最初に1回。音の素材 (すべて CC0) を集める
  python oto.py       ../sound.m4a (完成した音) と ../voice.m4a (声だけ) を作る

時間表は下のほう。前のセリフの終わりを t で受け取り、次の音の位置を決めている。
"""

import json
import subprocess
import tempfile
from pathlib import Path

import numpy as np
import soundfile as sf

HERE = Path(__file__).resolve().parent
RATE = 48000
KOE, SOZAI = HERE / "koe", HERE / "sozai"
TANAKA, BUCHO, SHINJIN = KOE / "tanaka.flac", KOE / "bucho.flac", KOE / "shinjin.flac"
UMI, ISU, TAISHOKU, TOBU = KOE / "tanaka_umi.flac", KOE / "tanaka_isu.flac", KOE / "bucho_taishoku.flac", KOE / "bucho_tobu.flac"
voice, fx, music = (np.zeros(60 * RATE) for _ in range(3))
marks = []


def read(f, ss=0, sec=None, af=None):
    cmd = ["ffmpeg", "-v", "error", "-ss", str(ss)] + (["-t", str(sec)] if sec else []) + ["-i", str(f)] + (["-af", af] if af else [])
    raw = subprocess.run(cmd + ["-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"], stdout=subprocess.PIPE, check=True).stdout
    return np.frombuffer(raw, "<f4").astype(float).copy()


def fade(y, a=0.004, b=0.03):
    k = min(len(y) // 2, int(a * RATE))
    y[:k] *= np.linspace(0, 1, k)
    k = min(len(y) // 2, int(b * RATE))
    y[-k:] *= np.linspace(1, 0, k)
    return y


def loud(y):
    """声の大きさ。静かな所は数えない。"""
    n = int(0.05 * RATE)
    e = np.array([np.sqrt(np.mean(y[i : i + n] ** 2)) for i in range(0, max(1, len(y) - n), n)])
    return np.sqrt(np.mean(np.sort(e)[-max(1, len(e) * 6 // 10) :] ** 2))


def warp(y, speed):
    """速さを少しずつ変える。テープが止まるような音になる。"""
    p = np.cumsum(speed)
    p = p[p < len(y) - 1]
    return np.interp(p, np.arange(len(y)), y)


def put(track, y, at):
    i = int(at * RATE)
    track[i : i + len(y)] += y


def say(at, f, a, b, db=0, tempo=1.0, af="", tag=""):
    """録音 f の a 秒から b 秒までを、at 秒に置く。終わる時刻を返す。"""
    eq = "highpass=f=80,equalizer=f=250:t=q:w=1:g=-1.5,equalizer=f=3200:t=q:w=1:g=2.5,acompressor=threshold=0.1:ratio=2.5:attack=5:release=90"
    y = fade(read(f, a, b - a, (f"atempo={tempo}," if tempo != 1 else "") + eq + ("," + af if af else "")))
    y = np.tanh(y * (0.17 * 10 ** (db / 20) / loud(y)) * 1.05) / 1.05
    put(voice, y, at)
    marks.append((round(at, 2), round(at + len(y) / RATE, 2), tag))
    return at + (b - a) / tempo


def sfx(at, f, db, ss=0, t=None, b=0.05, af=None, a=0.002):
    y = fade(read(SOZAI / f, ss, t, af), a, b)
    put(fx, y / np.abs(y).max() * 10 ** (db / 20), at)


def thump(at, db, f0=95, f1=34, t=0.7):
    """腹にひびく低い音。効果音の下に重ねる。"""
    x = np.arange(int(t * RATE)) / RATE
    y = np.sin(2 * np.pi * np.cumsum(f1 + (f0 - f1) * np.exp(-x * 14)) / RATE) * np.exp(-x * 5.2)
    put(fx, y * 10 ** (db / 20), at)


def bgm(a, b, f, ss, db0, db1=None, fo=0.03):
    """a 秒から b 秒まで音楽を流す。db0 から db1 へ音量が変わる。"""
    y = read(SOZAI / f, ss, b - a)
    y = y / np.sqrt(np.mean(y**2)) * 10 ** (np.linspace(db0, db0 if db1 is None else db1, len(y)) / 20)
    put(music, fade(y, 0.01, fo), a)


# ---- つかみ: 落ちてくるハンコ、悲鳴、直前で停止
WH = "highpass=f=300,asetrate=48000*1.25,aresample=48000"
sfx(0, "rakka.flac", -8, ss=2.6, t=1.40, b=0.004, af=WH)
FZ = 1.12
scr = np.tanh(read(TANAKA, 0.14, 1.4) * 1.6)
scr = np.concatenate([scr[: int(0.78 * RATE)], warp(scr[int(0.78 * RATE) :], np.linspace(1, 0.12, int(0.34 * RATE)))])
put(voice, fade(scr * 0.62, 0.003, 0.03), 0.0)
marks.append((0, FZ, "うわああっ!"))
thump(FZ, -6, f0=70, f1=28, t=0.5)
sfx(FZ + 0.02, "shun.mp3", -13, ss=0.1)
t = say(FZ + 0.22, TANAKA, 5.44, 7.44, 0, 1.28, "aecho=0.8:0.55:70|130:0.2|0.12", "有給を出しただけなのに")
sfx(t - 0.10, "timemachine.flac", -15, ss=0.55, t=0.42, b=0.06, af="areverse")
# ---- 起: 三年ぶりの有給
A = t + 0.34
sfx(A - 0.05, "office.flac", -24, t=3.1, b=0.02)
t = say(A, TANAKA, 10.66, 11.22, -1, 1.12, tag="部長")
t = say(t + 0.05, TANAKA, 12.74, 13.92, 0, 1.25, tag="三年ぶりの")
t = say(t + 0.02, TANAKA, 14.50, 15.38, 0, 1.18, tag="有給です")
t = say(t + 0.08, BUCHO, 0.10, 0.74, 0, 1.05, tag="却下1")
h1 = t
bgm(A - 0.02, h1, "comic.mp3", 0, -21)
sfx(h1, "kizuchi.flac", -6, ss=0, t=0.35)
thump(h1, -15, t=0.25)
sfx(h1 + 0.12, "gunya.mp3", -12)
# ---- 承: 断られるたびに音が大きくなる
s2 = h1 + 0.42
t = say(s2, TANAKA, 17.44, 18.38, 0, 1.12, tag="お願いしますっ")
t = say(t - 0.02, BUCHO, 2.58, 3.34, 1, 1.05, tag="却下2")
h2 = t
bgm(s2 - 0.04, h2, "drama.mp3", 17.97, -22, -18)
sfx(h2, "tetsu.flac", -4, ss=0.08, t=1.0)
sfx(h2, "tobira.flac", -4, ss=0.68, t=0.8)
thump(h2, -6, t=0.5)
sfx(h2 + 0.12, "gucha.mp3", -11)
s4 = h2 + 0.45
t = say(s4, TANAKA, 21.72, 23.40, 0, 1.35, tag="なんとか")
t = say(t - 0.02, TANAKA, 26.64, 27.52, 1, 1.08, tag="まだですっ")
r = t
t = say(r, BUCHO, 7.64, 10.62, 3, 1.32, tag="却っ下ァァ")
h4 = t - 0.12
bgm(s4 - 0.04, h4, "drama.mp3", 33.97, -20, -13)
sfx(h4 - 1.35, "rakka.flac", -12, ss=2.6, t=1.68, b=0.004, af=WH)
sfx(h4, "bakuhatsu.flac", -1, ss=0.02, t=1.9, b=1.2)
sfx(h4 + 0.05, "houkai.flac", -6, ss=0.08, t=1.5, b=0.8)
thump(h4, 0, f0=110, f1=30, t=1.3)
# ---- 転: 静けさ、承認、一秒の休み
q = h4 + 1.75
t = say(q, BUCHO, 13.92, 14.56, -3, 1.0, tag="いいよ")
t = say(t + 0.18, BUCHO, 16.34, 17.18, -3, 1.08, tag="承認")
sfx(t, "kizuchi.flac", -13, ss=0, t=0.2)
sfx(t + 0.06, "kira.mp3", -10)
t = say(t + 0.42, TANAKA, 29.86, 30.12, -2, tag="え?")
y0 = t + 0.10
say(y0, TANAKA, 32.68, 34.32, 2, 1.1, tag="やったーーっ")
sfx(y0 + 0.05, "gasshou.mp3", -7, ss=0.15, t=1.42, b=0.01)
sfx(y0 + 0.36, "pon.flac", -7, ss=0.08)
sfx(y0 + 0.25, "kansei.flac", -11, ss=0.6, t=1.22, b=0.01)
sfx(y0 + 0.4, "hanabi.mp3", -12, t=1.07, b=0.01)
c = y0 + 1.49
thump(c, -13, t=0.2)
t = say(c + 0.16, BUCHO, 21.82, 22.78, -1, 1.05, tag="一秒な")
t = say(t + 0.22, TANAKA, 37.28, 37.72, -3, 1.1, tag="は?")
z = t + 0.08
sfx(z, "mahou.flac", -9, ss=8.6, t=0.9, b=0.4)
thump(z, -4, f0=60, f1=26, t=0.9)
for i in range(5):
    sfx(z + 0.4 + i * 0.5, "tokei.flac", -18, ss=0.02, t=0.06)
t = say(z + 0.40, TANAKA, 40.22, 41.50, -1, 1.25, "aecho=0.8:0.6:90|170:0.25|0.14", "一秒あれば")
t = say(t + 0.02, TANAKA, 42.00, 42.96, 0, 1.15, "aecho=0.8:0.6:90|170:0.25|0.14", "十分だ")
b0 = t + 0.10
b1 = b0 + 2.72
sfx(b0 - 0.24, "shun.mp3", -9)
bgm(b0, b1, "umi.mp3", 7.83, -15, fo=0.004)
sfx(b0, "nami.flac", -13, ss=8.6, t=2.72, b=0.004)
t = say(b0 + 0.04, UMI, 0.10, 1.68, 0, 1.18, tag="ひゃっほーう!")
say(t + 0.02, UMI, 1.92, 3.68, 0, 1.38, tag="さいっこうだーっ!")
# ---- 結: 退職届、発射
sfx(b1, "shun.mp3", -10, af="areverse")
thump(b1 + 0.02, -12, t=0.25)
ba = b1 + 0.30
t = say(b1 + 0.36, BUCHO, 24.76, 25.94, -1, 1.1, tag="楽しかったか?")
t = say(t + 0.10, TANAKA, 44.86, 45.24, -1, 1.05, tag="はい")
t = say(t + 0.06, TANAKA, 46.50, 47.18, 0, 1.15, tag="ハンコ")
t = say(t + 0.03, TANAKA, 47.60, 48.92, 0, 1.22, tag="お借りしました")
bgm(ba, t + 0.18, "shinobi.mp3", 0.0, -24)
t = say(t + 0.22, TAISHOKU, 0.10, 0.48, -4, 1.05, tag="ん?")
p = t + 0.08
sfx(p, "hakken.mp3", -9, t=0.8, b=0.3)
thump(p, -8, f0=60, t=0.5)
t = say(p + 0.40, TAISHOKU, 2.28, 2.98, 1, 1.15, tag="俺の")
t = say(t + 0.04, TAISHOKU, 3.36, 5.02, 2, 1.2, tag="退職届ぇぇ!?")
g = t
sfx(g, "bane.flac", -3, ss=2.78, t=0.8, b=0.2)
sfx(g + 0.06, "rocket.flac", -5, t=1.3, b=0.6)
thump(g + 0.06, -4, t=0.6)
bgm(g + 0.05, g + 1.62, "nigero.mp3", 24.17, -17, -24, fo=0.2)
f = read(TOBU, 0.1, 1.9)
f = warp(f, np.linspace(1.15, 0.8, int(1.75 * RATE)))
f = f * np.linspace(1, 0.02, len(f)) ** 1.5 * (0.2 / loud(f))
put(voice, fade(np.tanh(f)), g + 0.08)
marks.append((round(g + 0.08, 2), round(g + 0.08 + len(f) / RATE, 2), "うわああぁぁ……"))
sfx(g + 1.6, "kirari.mp3", -10, ss=1.4, t=0.9, b=0.4)
# ---- くり返し
w = g + 1.98
sfx(w - 0.1, "office.flac", -24, ss=5, t=2.9, b=0.02)
t = say(w, SHINJIN, 0.18, 0.82, -2, 1.25, tag="あのぉ")
t = say(t + 0.05, SHINJIN, 1.70, 3.64, -1, 1.25, tag="有給、いただけますか?")
t = say(t + 0.20, ISU, 0.10, 1.10, 0, 1.2, tag="……却下。")
END = t + 0.01


# ---- 仕上げ: 声のあいだは音楽を下げ、全体を -14 LUFS にそろえる
n = int(END * RATE)
voice, fx, music = voice[:n], fx[:n], music[:n]
k = int(0.10 * RATE)
talk = np.clip(np.convolve(np.abs(voice) > 0.02, np.ones(k) / k, "same") * 1.5, 0, 1)
y = voice + fx * (1 - 0.25 * talk) + music * (1 - 0.5 * talk)
y[-int(0.01 * RATE) :] *= np.linspace(1, 0, int(0.01 * RATE))
with tempfile.TemporaryDirectory() as tmp:
    raw, only = f"{tmp}/mix.wav", f"{tmp}/voice.wav"
    sf.write(raw, np.tanh(y * 0.95), RATE)
    sf.write(only, voice, RATE)
    log = subprocess.run(["ffmpeg", "-hide_banner", "-i", raw, "-af", "loudnorm=print_format=json", "-f", "null", "-"], stderr=subprocess.PIPE, text=True).stderr
    gain = -14 - float(json.loads(log[log.rindex("{") :])["input_i"])
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-v",
            "error",
            "-i",
            raw,
            "-af",
            f"volume={gain:.2f}dB,alimiter=limit=0.87:attack=2:release=70:level=0",
            "-ar",
            str(RATE),
            "-ac",
            "2",
            "-b:a",
            "256k",
            str(HERE.parent / "sound.m4a"),
        ],
        check=True,
    )
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", only, "-ac", "1", "-b:a", "96k", str(HERE.parent / "voice.m4a")], check=True)
print(f"{END:.2f}秒")
for m in marks:
    print(*m)
