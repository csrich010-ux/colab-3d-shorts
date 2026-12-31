//! 声と効果音と音楽を、秒の時間表どおりに重ねる。
//!
//!   ./tanpen sozai stories/nige/oto    最初に1回。音の素材 (すべて CC0) を集める
//!   zig build nige-oto                 sound.m4a (完成した音) と voice.m4a (声だけ) を作る
//!
//! 前のセリフの終わりを t で受け取り、次の音の位置を決めている。
const std = @import("std");
const oto = @import("oto");

pub fn main(init: std.process.Init) !void {
    var m: oto.Mixer = try .init(init.arena.allocator(), init.io, "stories/nige/oto");
    // ---- つかみ: 部長の大群、悲鳴、時間が止まる
    const stop = 1.36;
    const cry = oto.tanh(try m.read("tanaka", 0.14, 1.75, ""), 1.6);
    const cut = oto.rate * 102 / 100;
    const slow = try oto.warp(m.a, cry[cut..], 1, 0.1, 0.34);
    m.voice.put(oto.fade(try std.mem.concat(m.a, f32, &.{ cry[0..cut], slow }), 0.003, 0.03), 0, 0.60);
    try m.mark(0, stop, "うわああっ!");
    try horde(&m, 0.05, 11, -2, .{ .spread = 1.0 });
    try feet(&m, 0, stop, -13, .{});
    try m.bgm(0, stop, "oni.mp3", 3.0, -16, .{ .out = 0.01 });
    try m.thump(stop, -4, .{ .hi = 70, .lo = 28, .sec = 0.6 });
    try m.sfx(stop + 0.02, "shun.mp3", -13, .{ .from = 0.1 });
    var t: f64 = try m.say(stop + 0.16, "tanaka", 5.12, 7.16, .{ .tempo = 1.42, .filter = "aecho=0.8:0.55:70|130:0.2|0.12", .tag = "この一言に捕まったら" });
    t = try m.say(t + 0.03, "tanaka", 7.86, 8.52, .{ .db = 1, .tempo = 1.05, .filter = "aecho=0.8:0.6:90|180:0.3|0.2", .tag = "終わる" });
    try m.thump(t - 0.55, -5, .{ .hi = 60, .lo = 30, .sec = 0.8 });
    const w = t + 0.02;
    try m.sfx(w, "timemachine.flac", -15, .{ .from = 0.55, .sec = 0.28, .out = 0.05, .filter = "areverse" });

    // ---- 起: 定時まであと一分
    const a = w + 0.26;
    for ([_]f64{ 0.1, 0.6, 1.1, 1.6 }) |late| try m.sfx(a + late, "tokei.flac", -15, .{ .from = 0.02, .sec = 0.06 });
    t = try m.say(a + 0.06, "tanaka", 10.34, 11.74, .{ .db = -1, .tempo = 1.32, .tag = "あと一分で" });
    t = try m.say(t + 0.02, "tanaka", 12.58, 13.4, .{ .tempo = 1.22, .tag = "定時" });
    try m.bgm(a, t + 0.04, "teiji.mp3", 16.1, -21, .{ .to = -18 });
    var q: f64 = t + 0.1;
    try m.thump(q, -10, .{ .hi = 60, .sec = 0.5 });
    t = try m.say(q, "bucho_yasashii", 0.12, 1.2, .{ .db = -1, .tempo = 1.15, .tag = "田中くん" });
    t = try m.say(t + 0.06, "bucho", 2.92, 4.18, .{ .db = -1, .tempo = 1.18, .tag = "ちょっといい? 1" });
    const d = t - 0.16;
    try m.sfx(d, "sukashi.mp3", -6, .{});
    try m.sfx(d + 0.05, "kaze_kiru.flac", -8, .{ .from = 3.5, .sec = 1.1, .out = 0.3, .filter = "asetrate=48000*0.7,aresample=48000" });
    try m.thump(d + 0.05, -6, .{ .hi = 80, .lo = 25, .sec = 1.0 });
    _ = try m.say(d + 0.1, "tanaka", 17.42, 19.0, .{ .db = 1, .tempo = 1.45, .tag = "ぬおおおっ" });
    try m.sfx(d + 1.1, "taoreru.flac", -8, .{ .sec = 0.4 });
    try combo(&m, d + 1.12, 1);

    // ---- 承: どこへ行ってもいる。曲の拍 (0.4秒) に場面の切りかえを合わせる
    const r0 = d + 1.14;
    const g = 0.4;
    try m.bgm(r0, r0 + 9.2, "nigeru.mp3", 26.01, -17, .{ .to = -14 });
    try m.sfx(r0 + g - 0.03, "rokka.flac", -6, .{ .from = 2.55, .sec = 0.35 });
    try m.sfx(r0 + g, "jaan.mp3", -9, .{ .sec = 0.7, .out = 0.2 });
    _ = try m.say(r0 + g + 0.04, "bucho", 5.92, 7.42, .{ .db = 2, .tempo = 1.38, .tag = "ちょっといい!? 2" });
    const x = r0 + 4 * g;
    try m.sfx(x - 0.1, "batan.mp3", -2, .{ .from = 0.2, .sec = 0.6 });
    try m.thump(x, -8, .{ .sec = 0.3 });
    try combo(&m, x, 2);
    _ = try m.say(x + 0.14, "tanaka", 21.06, 22.0, .{ .db = -1, .tempo = 1.2, .tag = "ここなら" });
    const k = x + 2.5 * g;
    try m.sfx(k - 0.02, "kachi.mp3", -5, .{ .sec = 0.15 });
    try m.thump(k, -8, .{ .hi = 60, .sec = 0.5 });
    t = try m.say(k + 0.1, "bucho_hako", 8.2, 8.96, .{ .db = -1, .tempo = 1.1, .tag = "ちょっと 3" });
    _ = try m.say(t + 0.03, "bucho_hako", 10.14, 10.68, .{ .db = -1, .tag = "いい? 3" });
    const y = r0 + 9.5 * g;
    _ = try m.say(y - 0.34, "tanaka", 23.3, 24.4, .{ .db = 1, .tempo = 1.25, .tag = "ひいいっ" });
    try m.sfx(y, "garasu.flac", -3, .{ .from = 0.3, .sec = 1.1, .out = 0.6 });
    try m.sfx(y, "chakuchi.mp3", -6, .{ .sec = 0.4 });
    try m.thump(y, -5, .{ .sec = 0.4 });
    try combo(&m, y, 3);
    m.muffle(x + 0.02, y - 0.02, 420);
    var s: f64 = y + 1.5 * g;
    try feet(&m, s, s + 3.4 * g + 1.0, -17, .{ .gap = 0.16 });
    t = try m.say(s + 0.06, "bucho", 14.0, 15.02, .{ .tempo = 1.35, .tag = "ちょっと 4" });
    _ = try m.say(t + 0.02, "bucho", 15.82, 16.54, .{ .tempo = 1.1, .tag = "いい? 4" });
    const h = r0 + 14.5 * g;
    try combo(&m, h - 0.02, 4);
    try horde(&m, h - 0.05, 10, -1, .{ .spread = 0.55, .tempo = 1.25, .seed = 5 });
    try feet(&m, h, h + 1.5 * g, -11, .{ .gap = 0.09 });
    const z = h + 1.5 * g;
    try combo(&m, z, 5);
    try m.sfx(z, "rocket.flac", -3, .{ .sec = 1.6, .out = 0.5 });
    try m.thump(z, -3, .{ .sec = 0.8 });
    try m.sfx(z, "bakuhatsu_kaze.flac", -8, .{ .sec = 1.2, .out = 0.8 });
    @memset(m.music.x[@intFromFloat((z + 0.02) * oto.rate)..], 0);
    try m.bgm(z, z + 4.05, "sora.mp3", 26.66, -16, .{ .to = -13, .out = 0.02 });
    t = try m.say(z + 0.32, "tanaka", 28.08, 30.1, .{ .db = 1, .tempo = 1.45, .tag = "ここまで来れば" });
    try m.sfx(t - 0.01, "gasshou.mp3", -11, .{ .from = 0.9, .sec = 2.2, .out = 0.3 });
    t = try m.say(t + 0.04, "bucho_opera", 17.9, 18.94, .{ .db = 1, .tempo = 1.25, .tag = "ちょっと 5" });
    _ = try m.say(t, "bucho_opera", 19.42, 21.3, .{ .db = 2, .tempo = 1.35, .tag = "いいい? 5" });
    q = z + 4.05;
    try combo(&m, q, 6);
    try m.sfx(q - 0.02, "bakuhatsu.flac", -3, .{ .sec = 1.3, .out = 1.1 });
    try m.thump(q, -1, .{ .hi = 110, .lo = 28, .sec = 1.2 });

    // ---- 転: 月。音楽をやめて風だけにする
    const moon = q + 0.62;
    try m.sfx(moon, "kaze.flac", -27, .{ .from = 2, .sec = 6.4, .out = 0.6 });
    t = try m.say(moon + 0.1, "tanaka_tsuki", 1.16, 2.06, .{ .db = -3, .tempo = 1.15, .tag = "はあ" });
    t = try m.say(t + 0.02, "tanaka_tsuki", 3.68, 4.54, .{ .db = -2, .tempo = 1.2, .tag = "もう" });
    t = try m.say(t + 0.02, "tanaka_tsuki", 5.14, 5.9, .{ .db = -2, .tempo = 1.15, .tag = "誰も" });
    t = try m.say(t + 0.05, "tanaka_tsuki", 6.44, 7.18, .{ .db = -2, .tempo = 1.05, .tag = "いない" });
    const n = t + 0.3;
    for ([_]f64{ 0, 0.22 }) |late| try m.sfx(n + late, "konkon.mp3", -4, .{ .filter = "highpass=f=500,asetrate=48000*1.5,aresample=48000" });
    t = try m.say(n + 0.46, "bucho_yasashii", 23.56, 24.38, .{ .db = -2, .tempo = 1.05, .tag = "ちょっと 6" });
    t = try m.say(t + 0.22, "bucho_yasashii", 25.12, 25.95, .{ .db = -2, .tag = "いい? 6" });
    t = try m.say(t + 0.15, "tanaka_naku", 9.32, 11.92, .{ .tempo = 1.42, .tag = "なんなんですかあ" });
    var c: f64 = t + 0.25;
    t = try m.say(c, "bucho_kaette", 0.12, 2.48, .{ .db = -1, .tempo = 1.12, .tag = "今日はもう、帰っていいよ" });
    try m.sfx(c + 0.95, "gasshou.mp3", -9, .{ .from = 0.3, .sec = 2.0, .out = 0.02 });
    try m.sfx(c + 1.05, "kirakira.mp3", -14, .{ .sec = 1.6, .out = 0.05 });
    t = try m.say(t + 0.2, "tanaka_owari", 14.26, 14.7, .{ .db = -2, .tag = "え……?" });
    s = @max(t + 0.08, c + 2.95);
    try m.sfx(s, "tori.flac", -8, .{ .from = 7.95, .sec = 1.3, .out = 0.2 });
    try m.sfx(s, "asa.mp3", -12, .{ .sec = 1.6, .out = 0.4 });
    t = try m.say(s + 0.3, "bucho_asa", 4.0, 4.3, .{ .db = -3, .tag = "あ" });
    t = try m.say(t + 0.1, "bucho_asa", 5.18, 5.82, .{ .db = -2, .tempo = 1.05, .tag = "朝だ" });
    const o = t + 0.24;
    t = try m.say(o, "bucho_ohayo", 7.24, 8.08, .{ .db = 2, .tag = "おはよう!" });
    try m.sfx(o + 0.1, "fanfare.mp3", -11, .{ .sec = 0.95, .out = 0.05 });
    try m.thump(o, -10, .{ .sec = 0.3 });

    // ---- 結: 九時。逃げ場はない
    const p = t + 0.1;
    try m.sfx(p, "chime.flac", -10, .{ .from = 0.2, .sec = 1.6, .out = 0.8 });
    try m.sfx(p, "office.flac", -24, .{ .from = 5, .sec = 3.0, .out = 0.02 });
    t = try m.say(p + 0.32, "shinjin", 0.18, 0.82, .{ .tempo = 1.15, .tag = "田中さん" });
    t = try m.say(t + 0.03, "shinjin", 1.36, 2.44, .{ .tempo = 1.2, .tag = "ちょっといいですか?" });
    const u = t + 0.22;
    try m.sfx(u, "gigigi.flac", -13, .{ .from = 1.0, .sec = 0.42, .out = 0.05, .filter = "asetrate=48000*0.6,aresample=48000" });
    try m.thump(u, -9, .{ .hi = 55, .sec = 0.6 });
    c = u + 0.56;
    for ([_]struct { usize, f64, f64 }{ .{ 0, 0.1, 1.22 }, .{ 3, 0.12, 1.14 }, .{ 5, 0.1, 1.26 }, .{ 8, 0.12, 1.08 }, .{ 12, 0.12, 1.12 } }, 0..) |j, i| {
        const f = try m.read(mure[j[0]], j[1], j[2] - j[1], "atempo=1.1");
        const k2 = 0.075 / try oto.loud(m.a, f);
        m.voice.put(oto.fade(oto.tanh(f, k2), 0.004, 0.03), c + 0.012 * @as(f64, @floatFromInt(i)), 1);
    }
    try m.mark(c, c + 1.0, "全員 ちょっといい?");
    try m.thump(c, -6, .{ .sec = 0.5 });

    // ---- くり返し: 最初の悲鳴につながる
    const e = c + 1.0;
    const f = oto.tanh(try m.read("tanaka_owari", 19.5, 0.95, ""), 1.5);
    const size = 0.2 / try oto.loud(m.a, f);
    m.voice.put(oto.fade(f, 0.003, 0.004), e, size);
    try m.mark(e, e + 0.9, "いやああっ");
    try horde(&m, e - 0.1, 8, -3, .{ .spread = 0.7, .tempo = 1.15, .seed = 9 });
    try feet(&m, e, e + 0.9, -13, .{});
    try m.bgm(e, e + 0.9, "oni.mp3", 2.1, -19, .{ .to = -16, .out = 0.003 });
    const end = e + 0.9;

    try m.finish(end);
}

const mure = [_][]const u8{ "mure_01", "mure_02", "mure_03", "mure_04", "mure_05", "mure_06", "mure_07", "mure_08", "mure_09", "mure_10", "mure_11", "mure_12", "mure_13", "mure_14" };

const Horde = struct { spread: f64 = 0.5, tempo: f64 = 1.15, seed: u32 = 1 };
/// 大勢の「ちょっといい!?」。14人分の声を、高さと速さを少しずつ変えて重ねる。
fn horde(m: *oto.Mixer, at: f64, n: usize, db: f64, o: Horde) !void {
    var r: oto.Luck = .init(o.seed);
    for (0..n) |i| {
        const cut = ([_][2]f64{ .{ 0.10, 1.12 }, .{ 2.64, 3.72 }, .{ 5.18, 6.28 } })[r.below(3)];
        const who = mure[r.below(mure.len)];
        const y = oto.fade(try m.read(who, cut[0], cut[1] - cut[0], try std.fmt.allocPrint(m.a, "atempo={d:.2},highpass=f=120", .{o.tempo * r.uniform(0.95, 1.1)})), 0.004, 0.03);
        const size = 0.17 / try oto.loud(m.a, y) * oto.volume(db + r.uniform(-4, 1));
        const late = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(@max(1, n - 1))) * o.spread;
        m.fx.put(try oto.pitch(m.a, y, r.uniform(0.94, 1.08)), at + late, size);
    }
}
const Feet = struct { gap: f64 = 0.115, seed: u32 = 3 };
/// 大勢で走る足音。
fn feet(m: *oto.Mixer, a: f64, b: f64, db: f64, o: Feet) !void {
    var r: oto.Luck = .init(o.seed);
    var t = a;
    while (t < b) {
        const size = db + r.uniform(-4, 0);
        try m.thump(t, size, .{ .hi = r.uniform(110, 170), .lo = 55, .sec = 0.12 });
        t += o.gap * r.uniform(0.6, 1.3);
    }
}
/// よけるたびに、ドレミの順に高くなる。
fn combo(m: *oto.Mixer, at: f64, n: usize) !void {
    const step = ([_]f64{ 0, 2, 4, 5, 7, 9 })[n - 1];
    const y = try oto.pitch(m.a, try m.read("combo.mp3", 0, 1.0, ""), std.math.pow(f64, 2, step / 12));
    m.fx.put(oto.fade(y, 0.002, 0.1), at, oto.volume(-9) / oto.peak(y));
}
