//! 声と効果音と音楽を、秒の時間表どおりに重ねる。
//!
//!   ./tanpen sozai stories/yukyu/oto    最初に1回。音の素材 (すべて CC0) を集める
//!   zig build yukyu-oto                 sound.m4a (完成した音) と voice.m4a (声だけ) を作る
//!
//! 前のセリフの終わりを t で受け取り、次の音の位置を決めている。
const std = @import("std");
const oto = @import("oto");

pub fn main(init: std.process.Init) !void {
    var m: oto.Mixer = try .init(init.arena.allocator(), init.io, "stories/yukyu/oto");
    // ---- つかみ: 落ちてくるハンコ、悲鳴、直前で停止
    const WH = "highpass=f=300,asetrate=48000*1.25,aresample=48000";
    try m.sfx(0, "rakka.flac", -8, .{ .from = 2.6, .sec = 1.4, .out = 0.004, .filter = WH });
    const stop = 1.12;
    const cry = oto.tanh(try m.read("tanaka", 0.14, 1.4, ""), 1.6);
    const cut = oto.rate * 78 / 100;
    const slow = try oto.warp(m.a, cry[cut..], 1, 0.12, 0.34);
    m.voice.put(oto.fade(try std.mem.concat(m.a, f32, &.{ cry[0..cut], slow }), 0.003, 0.03), 0, 0.62);
    try m.mark(0, stop, "うわああっ!");
    try m.thump(stop, -6, .{ .hi = 70, .lo = 28, .sec = 0.5 });
    try m.sfx(stop + 0.02, "shun.mp3", -13, .{ .from = 0.1 });
    var t: f64 = try m.say(stop + 0.22, "tanaka", 5.44, 7.44, .{ .tempo = 1.28, .filter = "aecho=0.8:0.55:70|130:0.2|0.12", .tag = "有給を出しただけなのに" });
    try m.sfx(t - 0.1, "timemachine.flac", -15, .{ .from = 0.55, .sec = 0.42, .out = 0.06, .filter = "areverse" });

    // ---- 起: 三年ぶりの有給
    const start = t + 0.34;
    try m.sfx(start - 0.05, "office.flac", -24, .{ .sec = 3.1, .out = 0.02 });
    t = try m.say(start, "tanaka", 10.66, 11.22, .{ .db = -1, .tempo = 1.12, .tag = "部長" });
    t = try m.say(t + 0.05, "tanaka", 12.74, 13.92, .{ .tempo = 1.25, .tag = "三年ぶりの" });
    t = try m.say(t + 0.02, "tanaka", 14.5, 15.38, .{ .tempo = 1.18, .tag = "有給です" });
    t = try m.say(t + 0.08, "bucho", 0.1, 0.74, .{ .tempo = 1.05, .tag = "却下1" });
    const h1 = t;
    try m.bgm(start - 0.02, h1, "comic.mp3", 0, -21, .{});
    try m.sfx(h1, "kizuchi.flac", -6, .{ .sec = 0.35 });
    try m.thump(h1, -15, .{ .sec = 0.25 });
    try m.sfx(h1 + 0.12, "gunya.mp3", -12, .{});

    // ---- 承: 断られるたびに音が大きくなる
    const s2 = h1 + 0.42;
    t = try m.say(s2, "tanaka", 17.44, 18.38, .{ .tempo = 1.12, .tag = "お願いしますっ" });
    t = try m.say(t - 0.02, "bucho", 2.58, 3.34, .{ .db = 1, .tempo = 1.05, .tag = "却下2" });
    const h2 = t;
    try m.bgm(s2 - 0.04, h2, "drama.mp3", 17.97, -22, .{ .to = -18 });
    try m.sfx(h2, "tetsu.flac", -4, .{ .from = 0.08, .sec = 1.0 });
    try m.sfx(h2, "tobira.flac", -4, .{ .from = 0.68, .sec = 0.8 });
    try m.thump(h2, -6, .{ .sec = 0.5 });
    try m.sfx(h2 + 0.12, "gucha.mp3", -11, .{});
    const s4 = h2 + 0.45;
    t = try m.say(s4, "tanaka", 21.72, 23.4, .{ .tempo = 1.35, .tag = "なんとか" });
    t = try m.say(t - 0.02, "tanaka", 26.64, 27.52, .{ .db = 1, .tempo = 1.08, .tag = "まだですっ" });
    const r = t;
    t = try m.say(r, "bucho", 7.64, 10.62, .{ .db = 3, .tempo = 1.32, .tag = "却っ下ァァ" });
    const h4 = t - 0.12;
    try m.bgm(s4 - 0.04, h4, "drama.mp3", 33.97, -20, .{ .to = -13 });
    try m.sfx(h4 - 1.35, "rakka.flac", -12, .{ .from = 2.6, .sec = 1.68, .out = 0.004, .filter = WH });
    try m.sfx(h4, "bakuhatsu.flac", -1, .{ .from = 0.02, .sec = 1.9, .out = 1.2 });
    try m.sfx(h4 + 0.05, "houkai.flac", -6, .{ .from = 0.08, .sec = 1.5, .out = 0.8 });
    try m.thump(h4, 0, .{ .hi = 110, .lo = 30, .sec = 1.3 });

    // ---- 転: 静けさ、承認、一秒の休み
    const q = h4 + 1.75;
    t = try m.say(q, "bucho", 13.92, 14.56, .{ .db = -3, .tag = "いいよ" });
    t = try m.say(t + 0.18, "bucho", 16.34, 17.18, .{ .db = -3, .tempo = 1.08, .tag = "承認" });
    try m.sfx(t, "kizuchi.flac", -13, .{ .sec = 0.2 });
    try m.sfx(t + 0.06, "kira.mp3", -10, .{});
    t = try m.say(t + 0.42, "tanaka", 29.86, 30.12, .{ .db = -2, .tag = "え?" });
    const y0 = t + 0.1;
    _ = try m.say(y0, "tanaka", 32.68, 34.32, .{ .db = 2, .tempo = 1.1, .tag = "やったーーっ" });
    try m.sfx(y0 + 0.05, "gasshou.mp3", -7, .{ .from = 0.15, .sec = 1.42, .out = 0.01 });
    try m.sfx(y0 + 0.36, "pon.flac", -7, .{ .from = 0.08 });
    try m.sfx(y0 + 0.25, "kansei.flac", -11, .{ .from = 0.6, .sec = 1.22, .out = 0.01 });
    try m.sfx(y0 + 0.4, "hanabi.mp3", -12, .{ .sec = 1.07, .out = 0.01 });
    const c = y0 + 1.49;
    try m.thump(c, -13, .{ .sec = 0.2 });
    t = try m.say(c + 0.16, "bucho", 21.82, 22.78, .{ .db = -1, .tempo = 1.05, .tag = "一秒な" });
    t = try m.say(t + 0.22, "tanaka", 37.28, 37.72, .{ .db = -3, .tempo = 1.1, .tag = "は?" });
    const z = t + 0.08;
    try m.sfx(z, "mahou.flac", -9, .{ .from = 8.6, .sec = 0.9, .out = 0.4 });
    try m.thump(z, -4, .{ .hi = 60, .lo = 26, .sec = 0.9 });
    for ([_]f64{ 0.4, 0.9, 1.4, 1.9, 2.4 }) |late| try m.sfx(z + late, "tokei.flac", -18, .{ .from = 0.02, .sec = 0.06 });
    t = try m.say(z + 0.4, "tanaka", 40.22, 41.5, .{ .db = -1, .tempo = 1.25, .filter = "aecho=0.8:0.6:90|170:0.25|0.14", .tag = "一秒あれば" });
    t = try m.say(t + 0.02, "tanaka", 42.0, 42.96, .{ .tempo = 1.15, .filter = "aecho=0.8:0.6:90|170:0.25|0.14", .tag = "十分だ" });
    const b0 = t + 0.1;
    const b1 = b0 + 2.72;
    try m.sfx(b0 - 0.24, "shun.mp3", -9, .{});
    try m.bgm(b0, b1, "umi.mp3", 7.83, -15, .{ .out = 0.004 });
    try m.sfx(b0, "nami.flac", -13, .{ .from = 8.6, .sec = 2.72, .out = 0.004 });
    t = try m.say(b0 + 0.04, "tanaka_umi", 0.1, 1.68, .{ .tempo = 1.18, .tag = "ひゃっほーう!" });
    _ = try m.say(t + 0.02, "tanaka_umi", 1.92, 3.68, .{ .tempo = 1.38, .tag = "さいっこうだーっ!" });

    // ---- 結: 退職届、発射
    try m.sfx(b1, "shun.mp3", -10, .{ .filter = "areverse" });
    try m.thump(b1 + 0.02, -12, .{ .sec = 0.25 });
    const ba = b1 + 0.3;
    t = try m.say(b1 + 0.36, "bucho", 24.76, 25.94, .{ .db = -1, .tempo = 1.1, .tag = "楽しかったか?" });
    t = try m.say(t + 0.1, "tanaka", 44.86, 45.24, .{ .db = -1, .tempo = 1.05, .tag = "はい" });
    t = try m.say(t + 0.06, "tanaka", 46.5, 47.18, .{ .tempo = 1.15, .tag = "ハンコ" });
    t = try m.say(t + 0.03, "tanaka", 47.6, 48.92, .{ .tempo = 1.22, .tag = "お借りしました" });
    try m.bgm(ba, t + 0.18, "shinobi.mp3", 0.0, -24, .{});
    t = try m.say(t + 0.22, "bucho_taishoku", 0.1, 0.48, .{ .db = -4, .tempo = 1.05, .tag = "ん?" });
    const p = t + 0.08;
    try m.sfx(p, "hakken.mp3", -9, .{ .sec = 0.8, .out = 0.3 });
    try m.thump(p, -8, .{ .hi = 60, .sec = 0.5 });
    t = try m.say(p + 0.4, "bucho_taishoku", 2.28, 2.98, .{ .db = 1, .tempo = 1.15, .tag = "俺の" });
    t = try m.say(t + 0.04, "bucho_taishoku", 3.36, 5.02, .{ .db = 2, .tempo = 1.2, .tag = "退職届ぇぇ!?" });
    const g = t;
    try m.sfx(g, "bane.flac", -3, .{ .from = 2.78, .sec = 0.8, .out = 0.2 });
    try m.sfx(g + 0.06, "rocket.flac", -5, .{ .sec = 1.3, .out = 0.6 });
    try m.thump(g + 0.06, -4, .{ .sec = 0.6 });
    try m.bgm(g + 0.05, g + 1.62, "nigero.mp3", 24.17, -17, .{ .to = -24, .out = 0.2 });
    const far = try oto.warp(m.a, try m.read("bucho_tobu", 0.1, 1.9, ""), 1.15, 0.8, 1.75);
    const size = 0.2 / try oto.loud(m.a, far);
    for (far, 0..) |*x, i| { // 遠くへ飛んで、小さくなっていく
        const k = 1 - 0.98 * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(far.len - 1));
        x.* = @floatCast(std.math.tanh(x.* * std.math.pow(f64, k, 1.5) * size));
    }
    m.voice.put(oto.fade(far, 0.004, 0.03), g + 0.08, 1);
    try m.mark(g + 0.08, g + 0.08 + @as(f64, @floatFromInt(far.len)) / oto.rate, "うわああぁぁ……");
    try m.sfx(g + 1.6, "kirari.mp3", -10, .{ .from = 1.4, .sec = 0.9, .out = 0.4 });

    // ---- くり返し
    const w = g + 1.98;
    try m.sfx(w - 0.1, "office.flac", -24, .{ .from = 5, .sec = 2.9, .out = 0.02 });
    t = try m.say(w, "shinjin", 0.18, 0.82, .{ .db = -2, .tempo = 1.25, .tag = "あのぉ" });
    t = try m.say(t + 0.05, "shinjin", 1.7, 3.64, .{ .db = -1, .tempo = 1.25, .tag = "有給、いただけますか?" });
    t = try m.say(t + 0.2, "tanaka_isu", 0.1, 1.1, .{ .tempo = 1.2, .tag = "……却下。" });
    const end = t + 0.01;

    try m.finish(end);
}
