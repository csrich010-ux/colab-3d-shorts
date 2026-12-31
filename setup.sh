#!/usr/bin/env bash
# 必要なものを入れて、./tanpen を作る。2回目からは、変わった所だけ作り直す。
set -euo pipefail
cd "$(dirname "$0")"
VER=0.17.1

if ! command -v zig >/dev/null || [ "$(zig version)" != "$VER" ]; then
  echo "Zig $VER を入れています"
  CPU=$(uname -m)
  mkdir -p "/opt/zig-$VER"
  curl -fsSL --retry 5 --retry-all-errors "https://ziglang.org/download/$VER/zig-$CPU-linux-$VER.tar.xz" | tar -xJ --strip-components=1 -C "/opt/zig-$VER"
  ln -sf "/opt/zig-$VER/zig" /usr/local/bin/zig
fi

if ! command -v ffmpeg >/dev/null || ! find /usr/share/fonts -name 'NotoSansCJK-Black.ttc' 2>/dev/null | grep -q .; then
  echo "日本語フォントと FFmpeg を入れています"
  apt-get -qq update 2>/dev/null
  apt-get -qq install -y fonts-noto-cjk fonts-noto-cjk-extra ffmpeg curl >/dev/null
fi

echo "プログラムを組み立てています"
zig build
nvidia-smi --query-gpu=name --format=csv,noheader || echo "GPU がありません。Colab なら、ランタイムのタイプを T4 GPU に変えてください。"
echo "準備ができました"
