# 「上司の『ちょっといい？』から逃げた末路」の作り方

[完成した動画](../../docs/nige.mp4)

[「有給を1秒だけ取れた末路」](../yukyu)と同じく、音を先に完成させて、そこに絵を合わせています。

```
oto/koe.json   → ./tanpen koe      声を録る (Irodori-TTS、GPU)
oto/sozai.json → ./tanpen sozai    音楽と効果音を集める (CC0)
                 oto/oto.zig      秒の時間表どおりに重ねる → sound.m4a, voice.m4a
nige.yaml      → ./tanpen          絵を作って、音と合わせる
```

絵だけ作り直すなら、音はもう入っているのでこれだけで動きます。

```bash
./tanpen stories/nige/nige.yaml --preview
./tanpen stories/nige/nige.yaml --fps 30     # T4 GPU で35分くらい
```

音から作り直すとき:

```bash
./tanpen sozai stories/nige/oto     # 1回だけ
zig build nige-oto
```

声を録り直すとき (GPU が要ります。T4 GPU で1本40秒くらい):

```bash
git clone https://github.com/Aratako/Irodori-TTS && (cd Irodori-TTS && uv sync --extra cu128)
./tanpen koe stories/nige/oto
```

録ったものは `oto/koe` に入っています。もうあるセリフは飛ばすので、録り直したいファイルを先に消してください。`koe.json` の `seed` を変えると言い方が変わり、`ref` に書いた録音の声をまねます。Irodori-TTS だけは Python のプログラムで、`./tanpen koe` がそれを呼び出しています。

## 話の組み立て

| 秒 | 場面 | 音 |
|---|---|---|
| 0〜4 | つかみ。「ちょっといい？」の看板をかかげた部長の大群。時間が止まり、17:59 まで巻き戻る | 14人分の声と足音、悲鳴、急に無音 |
| 4〜9 | 起。定時まであと一分で声がかかる。のけぞってセリフをよける | 時計、軽い曲、スローの風切り音 |
| 9〜20 | 承。ロッカー、箱の中、街、大通り、空。どこへ逃げてもいる。よけるたびに数字が増える | 0.4秒の拍に場面の切りかえを合わせる。コンボの音は1回ごとに高くなる |
| 20〜31 | 転。月で一人になれたと思ったら、ヘルメットをノックされる。用件は「今日はもう帰っていいよ」 | 音楽をやめて風だけ、ノック、合唱 |
| 31〜37 | 結。逃げているうちに朝の九時。後輩に「ちょっといいですか？」と聞かれ、最初の場面につながる | 小鳥、チャイム、全員の声、最初の曲 |

同じ言葉をくり返す話なので、部長の「ちょっといい？」は毎回ちがう言い方で録っています (やさしく、元気に、ささやいて、走りながら、オペラのように)。

声の時間が基準です。`oto.zig` は前のセリフの終わりから次の音の位置を決めるので、1か所を縮めると後ろが全部ついてきます。`oto.zig` が最後に出す秒の一覧を見て、`nige.yaml` の `until` を合わせます。

## この話で使った書き方

- 部長の大群は `mure: {as: bucho, many: 28, wide: 5}` の1行です。動く速さは1人ずつずれます。
- 飛んでくるセリフは小物の `bubble` を `go` で横に動かしています。
- 空を飛ぶ場面は、本人を止めたまま雲を流しています (`{name: clouds, speed: 12}`)。

## 使った素材

どれも商用で使えて、表記の義務はありません。

| 種類 | 出どころ |
|---|---|
| 声 | [Irodori-TTS v5-Small](https://huggingface.co/Aratako/Irodori-TTS-v5-Small) (MIT)。声の特徴を文章で書いて作った、実在しない人の声 |
| 音楽 | [FreePD](https://archive.org/details/freepd) (CC0)。Uberpunch / City Run / Rush / Epic Boss Battle |
| 効果音 | [Sunset Editorial (SSE) Library](https://archive.org/search?query=title%3A%22SSE+Library%22) (CC0)、[Glitch](https://archive.org/details/glitch-mmo-sfx-tiny-speck) (CC0) |

ファイルごとの元の場所は [`oto/sozai.json`](oto/sozai.json) にあります。
