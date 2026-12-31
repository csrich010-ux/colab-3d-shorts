"""Irodori-TTS で声を録る。GPU が要る。Colab の L4 で1本2秒くらい。

  git clone https://github.com/Aratako/Irodori-TTS && cd Irodori-TTS && uv sync --extra cu128
  uv run --no-sync python (このファイルの場所)/koe.py

seed を変えると別の声になる。気に入った1本を ref に書くと、その声のまま別のセリフを録れる。
"""

import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, ".")
from irodori_tts.inference_runtime import InferenceRuntime, RuntimeKey, SamplingRequest, download_hf_checkpoint, save_wav

HERE = Path(__file__).resolve().parent
tts = InferenceRuntime.from_key(
    RuntimeKey(checkpoint=download_hf_checkpoint("Aratako/Irodori-TTS-v5-Small"), model_device="cuda", model_precision="bf16", codec_device="cuda")
)
for job in json.loads((HERE / "koe.json").read_text(encoding="utf-8")):
    dst = HERE / "koe" / (job.pop("name") + ".flac")
    if dst.exists():
        continue
    if "ref" in job:  # [声の名前, 始まり, 長さ]。お手本に使う所
        name, ss, sec = job.pop("ref")
        subprocess.run(["ffmpeg", "-y", "-v", "error", "-ss", str(ss), "-t", str(sec), "-i", str(HERE / "koe" / f"{name}.flac"), "/tmp/ref.wav"], check=True)
        job["ref_wav"] = "/tmp/ref.wav"
    r = tts.synthesize(SamplingRequest(**job))
    save_wav("/tmp/koe.wav", r.audio, r.sample_rate)
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", "/tmp/koe.wav", "-ac", "1", str(dst)], check=True)
    print(dst.name)
