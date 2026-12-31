# Colabで3Dアニメのショート動画を作る

[![Open In Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/csrich010-ux/colab-3d-shorts/blob/main/colab_3d_shorts.ipynb)

台本を書くと、キャラクターが動いてしゃべる縦型の動画 (1080x1920) ができます。モデリングもキーフレームも要りません。ブラウザと Google Colab だけで動くので、自分のパソコンの性能は関係ありません。

![見本](docs/asa.gif)

![場面](docs/asa.jpg)

この見本の台本は [`stories/asa.yaml`](stories/asa.yaml) です。

## 使い方

1. 上の「Open in Colab」を押す
2. 「ランタイム」→「ランタイムのタイプを変更」で T4 GPU を選ぶ
3. セルを上から順に実行する

先に「場面を静止画で確認」で構図とセリフを見て、直してから本番に進むのが早いです。

コマンドで使う場合:

```bash
git clone https://github.com/csrich010-ux/colab-3d-shorts.git && cd colab-3d-shorts
bash setup.sh
python make.py stories/asa.yaml --preview   # 場面ごとの静止画
python make.py stories/asa.yaml --draft     # 小さい画質で最後まで
python make.py stories/asa.yaml             # 本番
```

できたものは `out/` に入ります。途中で止まっても、ランタイムが残っていれば同じコマンドで続きから始まります。ランタイムが終了するとファイルも消えるので、できあがったらすぐにダウンロードしてください。

25秒の動画を T4 GPU で作ると、静止画の確認が1分、`--draft` が6分、本番が35分くらいです。

## 使っているもの

`setup.sh` がまとめて入れます。APIキーも有料サービスも使いません。

| もの | 役割 |
|---|---|
| [Blender 4.2 LTS](https://www.blender.org/) | 3Dの組み立てとレンダリング (Cycles、GPU) |
| [Supertonic](https://github.com/supertone-inc/supertonic) | 日本語の音声合成。Colabの中で動く |
| [Noto Sans CJK](https://github.com/notofonts/noto-cjk) | 字幕の文字 |
| [FFmpeg](https://ffmpeg.org/) | 映像と音をまとめる |

キャラクターと小物と背景は、丸い箱や円柱を組み合わせてコードで作っています。音楽と効果音も `studio/sound.py` が波形から作るので、素材を探す必要はありません。

音声のモデルには [OpenRAIL-M](https://huggingface.co/Supertone/supertonic-3) の利用条件があります。人になりすます用途などは禁止されています。

## 作り方の流れ

```
台本 (YAML)
  → 声を作り、長さから各カットの時間を決める     make.py, studio/voice.py
  → キャラ・小物・背景を組み立てて1コマずつ描く   studio/render.py, cast.py, props.py, sets.py, moves.py
  → 音楽と効果音を作り、声に合わせて音量を下げる   studio/sound.py
  → タイトルと字幕をのせて mp4 にする             studio/captions.py
```

口の動きは声の大きさに合わせています。

## 台本の書き方

いちばん短い見本は [`stories/hajimete.yaml`](stories/hajimete.yaml) です。

```yaml
title: [カップ麺の3分を, 待てない人]     # 上に出る2行
music: sneaky

cast:                                    # 登場人物
  ken: {hair: bowl, hair_color: brown, outfit: tshirt, color: orange, wear: glasses, voice: M2}

scenes:
  - set: kitchen                         # 場所
    put:                                 # 置くもの。at は [左右, 奥行き, 高さ]
      ken: {at: [0, 0]}
      cup: {at: [0.8, -0.3]}
    beats:                               # カット
      - {who: ken, say: 3分待ってね。, camera: close ken push, do: {ken: point}, face: {ken: happy}}
```

全体

| 項目 | 値 |
|---|---|
| `layout` | `safe` (ふつう。タイトルは上の黒帯、映像は中央。ショートのボタンや説明文に隠れない)、`full` (縦いっぱい) |
| `accent` | タイトル2行目の色。例 `"#ffd84a"` |
| `music` | `cozy` `upbeat` `sneaky` `chase` `rush` `space` `none`。場面ごとにも書ける |

登場人物 (`cast`)

| 項目 | 値 |
|---|---|
| `hair` | `short` `bowl` `spiky` `bob` `bun` `long` `bald` `none` |
| `outfit` | `tshirt` `shirt` `pajamas` `hoodie` `suit` `apron` |
| `wear` | `glasses` `headphones` `cap` `nightcap` `helmet` `mustache` `earplugs` |
| `color` `pants` `trim` `shoes` `hair_color` `skin` | 色の名前か `"#rrggbb"`。名前は `studio/looks.py` |
| `eyes` `hair_glow` | 光る目の色と、髪の光る強さ (0〜1くらい)。場面の `put` にも書けるので、変身に使える |
| `voice` `speed` | `M1`〜`M5`、`F1`〜`F5`。`speed` は速さ (ふつうは0.98) |

場所 (`set`): `bedroom` `kitchen` `office` `street` `clouds` `moon` `studio`

`street` と `clouds` は `{name: clouds, speed: 5}` と書くと背景が流れます。部屋は `time: night` で夜になります。`office` の額の文字は `motto` で変えられます。

小物 (`put`): `alarm` `propeller` `bed` `rocketbed` `balloonbed` `desk` `workdesk` `papers` `paperstorm` `rings` `table` `laptop` `phone` `rocket` `parcel` `plant` `lamp` `mug` `cup` `sign` `flag` `star` `car`

| 項目 | 意味 |
|---|---|
| `prop` | 名前と種類が違うとき。例 `box1: {prop: parcel}` |
| `atop` / `in` | ほかの物の上に置く / ベッドに入る、`workdesk` に座る |
| `heat` `rocket` | `workdesk` のキーボードの熱さ (0〜3) と、ロケットの有無 |
| `level` | `papers` の高さ、`paperstorm` の枚数 |
| `turn` `size` | 向き (度) と大きさ |
| `do` | 最初の動き |

カット (`beats`)

| 項目 | 意味 |
|---|---|
| `who` `say` | だれが何を言うか |
| `read` | 読み間違えるときの、ひらがなの読み |
| `wav` | 自分で用意した声のファイル。長さと口の動きもこれに合う |
| `text` | 声なしの字幕 |
| `tag` | 大きなラベル。時刻は `"18:00"` のように引用符で囲む |
| `word` | 画面いっぱいの文字。倍率や擬音に |
| `count` | 数字が動くカウンター。`{label: 残り, from: 1000, to: 0, unit: 件}` |
| `fx` | 画面の効果 `lines` (白い集中線) `dark` (黒い集中線) `flash` `punch` (ズーム) `shake` `red` `split` (色ずれ) `gray`。いくつでも重ねられる |
| `sec` | 最低の長さ (秒) |
| `camera` | 大きさ `face` `close` `medium` `wide` `far` + 写す相手 + `push` `pull` `orbit` `rush` (急接近) `tilt` (傾き) `shake` `left` `right` `top` `low` |
| `do` | 人: `idle` `talk` `wave` `point` `shock` `panic` `cheer` `jump` `walk` `run` `dance` `think` `sad` `stretch` `shiver` `sleep` `slap` `hug` `fly` `type` `typefast` `typemad` `crossarms` `shout` `bow` `blown`<br>物: `still` `ring` `hop` `float` `drift` `shake` `fly` `arrive` `spin` `pop` `squash` `gone`<br>`paperstorm`: `storm` `burst` `rain`<br>`rings`: `pulse` |
| `face` | `normal` `happy` `joy` `sleepy` `sleep` `shock` `angry` `sad` `smug` `worried` |
| `sfx` | `ring` `pop` `boing` `thud` `whoosh` `rocket` `boom` `sparkle` `gasp` `rise` `fail` `buzz` `ding` `keys` `keysfast` `keysmad` `impact` `riser` `zap` `scratch`。`thud@0.2` で0.2秒後 |

## 自分の声や音を使う

`sounds` フォルダーを作って、同じ名前のファイルを置くと差しかわります。`sounds/impact.mp3` は効果音 `impact` に、`sounds/bgm_rush.mp3` は音楽 `rush` になります。新しい名前も使えます。`mp3` `wav` `ogg` `m4a` `flac` が読めます。

声は `{who: ken, say: おはよう, wav: voices/ohayo.wav}` と書きます。自分の声か、使ってよいと確認できた声だけにしてください。

## 増やすには

新しい小物は `studio/props.py` に関数を1つ足すだけです。関数の名前がそのまま台本で使えます。場所は `sets.py`、動きは `moves.py` も同じ形です。
