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
from scipy.signal import butter, sosfilt

HERE = Path(__file__).resolve().parent
RATE = 48000
KOE, SOZAI = HERE / "koe", HERE / "sozai"
TANAKA, NAKU, TSUKI, OWARI = (KOE / f"tanaka{n}.flac" for n in ("", "_naku", "_tsuki", "_owari"))
BUCHO, YASASHII, OPERA, HAKO = (KOE / f"bucho{n}.flac" for n in ("", "_yasashii", "_opera", "_hako"))
KAETTE, OHAYO, ASA = (KOE / f"bucho_{n}.flac" for n in ("kaette", "ohayo", "asa"))
SHINJIN = KOE / "shinjin.flac"
MURE = sorted(KOE.glob("mure_*.flac"))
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


def horde(at, n, db, spread=0.5, tempo=1.15, seed=1):
    """大勢の「ちょっといい!?」。14人分の声を、高さと速さを少しずつ変えて重ねる。"""
    r = np.random.default_rng(seed)
    cuts = [(0.10, 1.12), (2.64, 3.72), (5.18, 6.28)]
    for i in range(n):
        a, b = cuts[int(r.integers(3))]
        y = fade(read(MURE[int(r.integers(14))], a, b - a, f"atempo={tempo * r.uniform(0.95, 1.1):.2f},highpass=f=120"))
        y = y / loud(y) * 0.17 * 10 ** ((db + r.uniform(-4, 1)) / 20)
        y = np.interp(np.arange(0, len(y) - 1, r.uniform(0.94, 1.08)), np.arange(len(y)), y)
        put(fx, y, at + i / max(1, n - 1) * spread)


def feet(a, b, db, gap=0.115, seed=3):
    """大勢で走る足音。"""
    r = np.random.default_rng(seed)
    t = a
    while t < b:
        thump(t, db + r.uniform(-4, 0), f0=r.uniform(110, 170), f1=55, t=0.12)
        t += gap * r.uniform(0.6, 1.3)


def combo(at, n, db=-9):
    """よけるたびに、ドレミの順に高くなる。"""
    y = read(SOZAI / "combo.mp3", 0, 1.0)
    y = np.interp(np.arange(0, len(y) - 1, 2 ** ([0, 2, 4, 5, 7, 9][n - 1] / 12)), np.arange(len(y)), y)
    put(fx, fade(y / np.abs(y).max() * 10 ** (db / 20), 0.002, 0.1), at)


def muffle(a, b, hz):
    """音楽をこもらせる。箱の中にいるように聞こえる。"""
    i, j = int(a * RATE), int(b * RATE)
    music[i:j] = sosfilt(butter(4, hz, fs=RATE, output="sos"), music[i:j]) * 0.85


# ---- つかみ: 部長の大群、悲鳴、時間が止まる
FZ = 1.36
scr = np.tanh(read(TANAKA, 0.14, 1.75) * 1.6)
scr = np.concatenate([scr[: int(1.02 * RATE)], warp(scr[int(1.02 * RATE) :], np.linspace(1, 0.1, int(0.34 * RATE)))])
put(voice, fade(scr * 0.60, 0.003, 0.03), 0)
marks.append((0, FZ, "うわああっ!"))
horde(0.05, 11, -2, 1.0)
feet(0, FZ, -13)
bgm(0, FZ, "oni.mp3", 3.0, -16, fo=0.01)
thump(FZ, -4, f0=70, f1=28, t=0.6)
sfx(FZ + 0.02, "shun.mp3", -13, ss=0.1)
t = say(FZ + 0.16, TANAKA, 5.12, 7.16, 0, 1.42, "aecho=0.8:0.55:70|130:0.2|0.12", "この一言に捕まったら")
t = say(t + 0.03, TANAKA, 7.86, 8.52, 1, 1.05, "aecho=0.8:0.6:90|180:0.3|0.2", "終わる")
thump(t - 0.55, -5, f0=60, f1=30, t=0.8)
w = t + 0.02
sfx(w, "timemachine.flac", -15, ss=0.55, t=0.28, b=0.05, af="areverse")
# ---- 起: 定時まであと一分
a = w + 0.26
for i in range(4):
    sfx(a + 0.1 + i * 0.5, "tokei.flac", -15, ss=0.02, t=0.06)
t = say(a + 0.06, TANAKA, 10.34, 11.74, -1, 1.32, tag="あと一分で")
t = say(t + 0.02, TANAKA, 12.58, 13.40, 0, 1.22, tag="定時")
bgm(a, t + 0.04, "teiji.mp3", 16.10, -21, -18)
q = t + 0.10
thump(q, -10, f0=60, t=0.5)
t = say(q, YASASHII, 0.12, 1.20, -1, 1.15, tag="田中くん")
t = say(t + 0.06, BUCHO, 2.92, 4.18, -1, 1.18, tag="ちょっといい? 1")
d = t - 0.16
sfx(d, "sukashi.mp3", -6)
sfx(d + 0.05, "kaze_kiru.flac", -8, ss=3.5, t=1.1, b=0.3, af="asetrate=48000*0.7,aresample=48000")
thump(d + 0.05, -6, f0=80, f1=25, t=1.0)
say(d + 0.10, TANAKA, 17.42, 19.0, 1, 1.45, tag="ぬおおおっ")
sfx(d + 1.10, "taoreru.flac", -8, t=0.4)
combo(d + 1.12, 1)
# ---- 承: どこへ行ってもいる。曲の拍 (0.4秒) に場面の切りかえを合わせる
r0, g = d + 1.14, 0.4
bgm(r0, r0 + 9.2, "nigeru.mp3", 26.01, -17, -14)
sfx(r0 + g - 0.03, "rokka.flac", -6, ss=2.55, t=0.35)
sfx(r0 + g, "jaan.mp3", -9, t=0.7, b=0.2)
say(r0 + g + 0.04, BUCHO, 5.92, 7.42, 2, 1.38, tag="ちょっといい!? 2")
x = r0 + 4 * g
sfx(x - 0.10, "batan.mp3", -2, ss=0.2, t=0.6)
thump(x, -8, t=0.3)
combo(x, 2)
say(x + 0.14, TANAKA, 21.06, 22.0, -1, 1.2, tag="ここなら")
k = x + 2.5 * g
sfx(k - 0.02, "kachi.mp3", -5, t=0.15)
thump(k, -8, f0=60, t=0.5)
t = say(k + 0.10, HAKO, 8.20, 8.96, -1, 1.1, tag="ちょっと 3")
say(t + 0.03, HAKO, 10.14, 10.68, -1, 1.0, tag="いい? 3")
y = r0 + 9.5 * g
say(y - 0.34, TANAKA, 23.30, 24.4, 1, 1.25, tag="ひいいっ")
sfx(y, "garasu.flac", -3, ss=0.3, t=1.1, b=0.6)
sfx(y, "chakuchi.mp3", -6, t=0.4)
thump(y, -5, t=0.4)
combo(y, 3)
muffle(x + 0.02, y - 0.02, 420)
s = y + 1.5 * g
feet(s, s + 3.4 * g + 1.0, -17, 0.16)
t = say(s + 0.06, BUCHO, 14.0, 15.02, 0, 1.35, tag="ちょっと 4")
say(t + 0.02, BUCHO, 15.82, 16.54, 0, 1.1, tag="いい? 4")
h = r0 + 14.5 * g
combo(h - 0.02, 4)
horde(h - 0.05, 10, -1, 0.55, 1.25, 5)
feet(h, h + 1.5 * g, -11, 0.09)
z = h + 1.5 * g
combo(z, 5)
sfx(z, "rocket.flac", -3, t=1.6, b=0.5)
thump(z, -3, t=0.8)
sfx(z, "bakuhatsu_kaze.flac", -8, t=1.2, b=0.8)
music[int((z + 0.02) * RATE) :] = 0
bgm(z, z + 4.05, "sora.mp3", 26.66, -16, -13, fo=0.02)
t = say(z + 0.32, TANAKA, 28.08, 30.10, 1, 1.45, tag="ここまで来れば")
sfx(t - 0.01, "gasshou.mp3", -11, ss=0.9, t=2.2, b=0.3)
t = say(t + 0.04, OPERA, 17.90, 18.94, 1, 1.25, tag="ちょっと 5")
say(t, OPERA, 19.42, 21.3, 2, 1.35, tag="いいい? 5")
q = z + 4.05
combo(q, 6)
sfx(q - 0.02, "bakuhatsu.flac", -3, t=1.3, b=1.1)
thump(q, -1, f0=110, f1=28, t=1.2)
# ---- 転: 月。音楽をやめて風だけにする
m = q + 0.62
sfx(m, "kaze.flac", -27, ss=2, t=6.4, b=0.6)
t = say(m + 0.10, TSUKI, 1.16, 2.06, -3, 1.15, tag="はあ")
t = say(t + 0.02, TSUKI, 3.68, 4.54, -2, 1.2, tag="もう")
t = say(t + 0.02, TSUKI, 5.14, 5.90, -2, 1.15, tag="誰も")
t = say(t + 0.05, TSUKI, 6.44, 7.18, -2, 1.05, tag="いない")
n = t + 0.30
for d in (0, 0.22):
    sfx(n + d, "konkon.mp3", -4, af="highpass=f=500,asetrate=48000*1.5,aresample=48000")
t = say(n + 0.46, YASASHII, 23.56, 24.38, -2, 1.05, tag="ちょっと 6")
t = say(t + 0.22, YASASHII, 25.12, 25.95, -2, 1.0, tag="いい? 6")
t = say(t + 0.15, NAKU, 9.32, 11.92, 0, 1.42, tag="なんなんですかあ")
c = t + 0.25
t = say(c, KAETTE, 0.12, 2.48, -1, 1.12, tag="今日はもう、帰っていいよ")
sfx(c + 0.95, "gasshou.mp3", -9, ss=0.3, t=2.0, b=0.02)
sfx(c + 1.05, "kirakira.mp3", -14, t=1.6, b=0.05)
t = say(t + 0.20, OWARI, 14.26, 14.70, -2, tag="え……?")
s = max(t + 0.08, c + 2.95)
sfx(s, "tori.flac", -8, ss=7.95, t=1.3, b=0.2)
sfx(s, "asa.mp3", -12, t=1.6, b=0.4)
t = say(s + 0.30, ASA, 4.0, 4.30, -3, tag="あ")
t = say(t + 0.10, ASA, 5.18, 5.82, -2, 1.05, tag="朝だ")
o = t + 0.24
t = say(o, OHAYO, 7.24, 8.08, 2, 1.0, tag="おはよう!")
sfx(o + 0.1, "fanfare.mp3", -11, t=0.95, b=0.05)
thump(o, -10, t=0.3)
# ---- 結: 九時。逃げ場はない
p = t + 0.10
sfx(p, "chime.flac", -10, ss=0.2, t=1.6, b=0.8)
sfx(p, "office.flac", -24, ss=5, t=3.0, b=0.02)
t = say(p + 0.32, SHINJIN, 0.18, 0.82, 0, 1.15, tag="田中さん")
t = say(t + 0.03, SHINJIN, 1.36, 2.44, 0, 1.2, tag="ちょっといいですか?")
u = t + 0.22
sfx(u, "gigigi.flac", -13, ss=1.0, t=0.42, b=0.05, af="asetrate=48000*0.6,aresample=48000")
thump(u, -9, f0=55, t=0.6)
c = u + 0.56
for i, (who, a, b) in enumerate(((0, 0.1, 1.22), (3, 0.12, 1.14), (5, 0.1, 1.26), (8, 0.12, 1.08), (12, 0.12, 1.12))):
    f = read(MURE[who], a, b - a, "atempo=1.1")
    put(voice, fade(np.tanh(f / loud(f) * 0.075)), c + 0.012 * i)
marks.append((round(c, 2), round(c + 1.0, 2), "全員 ちょっといい?"))
thump(c, -6, t=0.5)
# ---- くり返し: 最初の悲鳴につながる
e = c + 1.0
f = np.tanh(read(OWARI, 19.5, 0.95) * 1.5)
put(voice, fade(f / loud(f) * 0.2, 0.003, 0.004), e)
marks.append((round(e, 2), round(e + 0.9, 2), "いやああっ"))
horde(e - 0.1, 8, -3, 0.7, 1.15, 9)
feet(e, e + 0.9, -13)
bgm(e, e + 0.90, "oni.mp3", 2.10, -19, -16, fo=0.003)
END = e + 0.90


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
