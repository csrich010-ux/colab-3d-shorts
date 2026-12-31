# 「有給を1秒だけ取れた末路」の作り方

[完成した動画](../../docs/yukyu.mp4)

音を先に完成させて、そこに絵を合わせています。

```
oto/koe.json   → ./tanpen koe      声を録る (Irodori-TTS、GPU)
oto/sozai.json → ./tanpen sozai    音楽と効果音を集める (CC0)
                 oto/oto.zig      秒の時間表どおりに重ねる → sound.m4a, voice.m4a
yukyu.yaml     → ./tanpen          絵を作って、音と合わせる
```

絵だけ作り直すなら、音はもう入っているのでこれだけで動きます。

```bash
./tanpen stories/yukyu/yukyu.yaml --preview
./tanpen stories/yukyu/yukyu.yaml --fps 30
```

音から作り直すとき:

```bash
./tanpen sozai stories/yukyu/oto     # 1回だけ
zig build yukyu-oto
```

声を録り直すとき (GPU が要ります。T4 GPU で1本40秒くらい):

```bash
git clone https://github.com/Aratako/Irodori-TTS && (cd Irodori-TTS && uv sync --extra cu128)
./tanpen koe stories/yukyu/oto
```

録ったものは `oto/koe` に入っています。もうあるセリフは飛ばすので、録り直したいファイルを先に消してください。`koe.json` の `seed` を変えると言い方が変わり、`ref` に書いた録音の声をまねます。Irodori-TTS だけは Python のプログラムで、`./tanpen koe` がそれを呼び出しています。

## 話の組み立て

| 秒 | 場面 | 音 |
|---|---|---|
| 0〜3 | つかみ。ビルのようなハンコが落ちてきて、直前で時間が止まる | 落下音、悲鳴、急に無音 |
| 3〜6 | 起。三年ぶりの有給届。小さなハンコで却下 | とぼけた曲 |
| 6〜14 | 承。たのむほどハンコが大きくなる。最後はつかみの場面に戻って、部屋ごとつぶれる | 合唱の曲。断られるたびに切れて、次は大きく始まる |
| 14〜25 | 転。急にやさしく承認。ただし一秒。止まった時間の中で南の島へ | 無音、合唱、また無音、ウクレレ |
| 25〜34 | 結。借りたハンコは、部長の退職届に | しのび足の曲、追いかけっこの曲 |
| 34〜37 | 新人が有給届を出す。椅子にいるのは…。最初の場面につながる | 部屋の音だけ |

声の時間が基準です。`oto.zig` は前のセリフの終わりから次の音の位置を決めるので、1か所を縮めると後ろが全部ついてきます。`oto.zig` が最後に出す秒の一覧を見て、`yukyu.yaml` の `until` を合わせます。

## 使った素材

どれも商用で使えて、表記の義務はありません。

| 種類 | 出どころ |
|---|---|
| 声 | [Irodori-TTS v5-Small](https://huggingface.co/Aratako/Irodori-TTS-v5-Small) (MIT)。声の特徴を文章で書いて作った、実在しない人の声 |
| 音楽 | [FreePD](https://archive.org/details/freepd) (CC0)。Comic Game Loop - Mischief / The Drama / Funshine / Night in the Castle / Bar Brawl |
| 効果音 | [Sunset Editorial (SSE) Library](https://archive.org/search?query=title%3A%22SSE+Library%22) (CC0)、[Glitch](https://archive.org/details/glitch-mmo-sfx-tiny-speck) (CC0) |

ファイルごとの元の場所は [`oto/sozai.json`](oto/sozai.json) にあります。
