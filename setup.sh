#!/usr/bin/env bash
# Colab に必要なものを入れる。2回目からは何もしない。
set -euo pipefail
VER=4.2.3

if [ ! -x /opt/blender/blender ]; then
  echo "Blender $VER を入れています"
  mkdir -p /opt/blender
  curl -fsSL "https://download.blender.org/release/Blender${VER%.*}/blender-$VER-linux-x64.tar.xz" | tar -xJ --strip-components=1 -C /opt/blender
fi

if ! fc-list 2>/dev/null | grep -q NotoSansCJK-Black; then
  echo "日本語フォントと部品を入れています"
  apt-get -qq update 2>/dev/null
  apt-get -qq install -y fonts-noto-cjk fonts-noto-cjk-extra ffmpeg libxi6 libxkbcommon0 libsm6 libxrender1 libxfixes3 libxxf86vm1 libgl1 libegl1 >/dev/null
fi

echo "音声合成などを入れています"
pip install -q -r "$(dirname "$0")/requirements.txt"

/opt/blender/blender --version | head -n 1
nvidia-smi --query-gpu=name --format=csv,noheader || echo "GPU がありません。ランタイムのタイプを T4 GPU に変えてください。"
