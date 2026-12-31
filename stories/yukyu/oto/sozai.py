"""音の素材を Internet Archive から集める。どれも CC0 (権利放棄) で、商用でも表記なしで使える。"""

import json
import time
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
(HERE / "sozai").mkdir(exist_ok=True)
for name, (item, path) in json.loads((HERE / "sozai.json").read_text(encoding="utf-8")).items():
    dst = HERE / "sozai" / name
    if dst.exists():
        continue
    url = f"https://archive.org/download/{item}/{urllib.parse.quote(path)}"
    for wait in (3, 6, 12, 0):
        try:
            dst.write_bytes(urllib.request.urlopen(url, timeout=90).read())
            print(name)
            break
        except OSError as e:
            if not wait:
                raise SystemExit(f"{name} を取れませんでした: {e}")
            time.sleep(wait)
    time.sleep(0.5)
