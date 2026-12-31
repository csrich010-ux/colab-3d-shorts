"""日本語の声。Supertonic を使う。CPUで動き、APIキーは要らない。"""
import hashlib
import os
from pathlib import Path

import numpy as np

import sound

RATE = 44100
_tts = None


def _load():
    global _tts
    if _tts is None:
        os.environ.setdefault("HF_HUB_DISABLE_PROGRESS_BARS", "1")
        from supertonic import TTS
        _tts = TTS(auto_download=True)
    return _tts


def speak(text, voice="M1", speed=0.98, cache=Path("work/voice")):
    cache.mkdir(parents=True, exist_ok=True)
    f = cache / (hashlib.md5(f"{text}|{voice}|{speed}".encode()).hexdigest() + ".npy")
    if f.exists():
        return np.load(f)
    tts = _load()
    wav, _ = tts.synthesize(text, voice_style=tts.get_voice_style(voice_name=voice), lang="ja", speed=speed, total_steps=10)
    wav = np.asarray(wav, dtype=np.float32).reshape(-1)
    loud = np.where(np.abs(wav) > 0.012)[0]
    if len(loud):
        wav = wav[max(0, loud[0] - 900):loud[-1] + 2600]
    wav = wav / max(1e-6, np.abs(wav).max()) * 0.9
    np.save(f, wav)
    return wav


def load(path):
    """自分で録った声や、ほかのソフトで作った声のファイルを使う。"""
    wav = sound.read(path)
    loud = np.where(np.abs(wav) > 0.012)[0]
    if len(loud):
        wav = wav[max(0, loud[0] - 900):loud[-1] + 2600]
    return wav / max(1e-6, np.abs(wav).max()) * 0.9


def mouth(wav, frames, fps):
    """コマごとの口の開き。0から1。"""
    n = int(RATE / fps)
    rms = np.array([np.sqrt(np.mean(wav[i * n:(i + 1) * n] ** 2)) if i * n < len(wav) else 0.0 for i in range(frames)])
    top = np.percentile(rms[rms > 0], 90) if (rms > 0).any() else 1.0
    return [round(float(v), 3) for v in np.clip(rms / top, 0, 1)]
