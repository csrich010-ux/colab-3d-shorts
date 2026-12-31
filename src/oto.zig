//! 声と効果音と音楽を、秒の時間表どおりに重ねて1本の音にする道具。
//! 時間表そのものは stories/(話の名前)/oto/oto.zig に書く。
const std = @import("std");
const sound = @import("sound.zig");
const fetch = @import("fetch.zig");
const Allocator = std.mem.Allocator;
pub const rate = 48000;
pub const peak = sound.peak;

pub fn volume(db: f64) f64 {
    return std.math.pow(f64, 10, db / 20);
}
/// a から b まで、まっすぐ変わる n 個の数の i 番目。
fn between(a: f64, b: f64, i: usize, n: usize) f64 {
    return if (n < 2) a else a + (b - a) * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(n - 1));
}
fn count(sec: f64) usize {
    return @intFromFloat(@max(0, sec) * rate);
}
/// 両はしを、すっと消す。
pub fn fade(y: []f32, a: f64, b: f64) []f32 {
    const i = @min(y.len / 2, count(a));
    for (y[0..i], 0..) |*x, k| x.* *= @floatCast(between(0, 1, k, i));
    const j = @min(y.len / 2, count(b));
    for (y[y.len - j ..], 0..) |*x, k| x.* *= @floatCast(between(1, 0, k, j));
    return y;
}
/// 声の大きさ。静かな所は数えない。
pub fn loud(a: Allocator, y: []const f32) !f64 {
    const n = rate / 20;
    var e: std.ArrayList(f64) = .empty;
    defer e.deinit(a);
    var i: usize = 0;
    while (i == 0 or i + n < y.len) : (i += n) {
        const w = y[@min(i, y.len)..@min(i + n, y.len)];
        var sum: f64 = 0;
        for (w) |x| sum += @as(f64, x) * x;
        try e.append(a, sum / @as(f64, @floatFromInt(@max(1, w.len))));
    }
    std.mem.sort(f64, e.items, {}, std.sort.asc(f64));
    const top = e.items[e.items.len - @max(1, e.items.len * 6 / 10) ..];
    var sum: f64 = 0;
    for (top) |x| sum += x;
    return @max(1e-6, @sqrt(sum / @as(f64, @floatFromInt(top.len))));
}
fn pick(y: []const f32, p: f64) f32 {
    const i: usize = @intFromFloat(p);
    if (i + 1 >= y.len) return y[y.len - 1];
    const k = p - @floor(p);
    return @floatCast(@as(f64, y[i]) * (1 - k) + @as(f64, y[i + 1]) * k);
}
/// 速さを from から to へ少しずつ変えながら、sec 秒ぶん読む。テープが止まるような音になる。
pub fn warp(a: Allocator, y: []const f32, from: f64, to: f64, sec: f64) ![]f32 {
    const n = count(sec);
    var o: std.ArrayList(f32) = .empty;
    var p: f64 = 0;
    for (0..n) |i| {
        p += between(from, to, i, n);
        if (p >= @as(f64, @floatFromInt(y.len - 1))) break;
        try o.append(a, pick(y, p));
    }
    return o.items;
}
/// 高さを変える。k が大きいほど高く、短くなる。
pub fn pitch(a: Allocator, y: []const f32, k: f64) ![]f32 {
    const last: f64 = @floatFromInt(y.len - 1);
    const o = try a.alloc(f32, @intFromFloat(@ceil(last / k)));
    for (o, 0..) |*x, i| x.* = pick(y, @as(f64, @floatFromInt(i)) * k);
    return o;
}
pub fn tanh(y: []f32, k: f64) []f32 {
    for (y) |*x| x.* = @floatCast(std.math.tanh(x.* * k));
    return y;
}
pub fn gain(y: []f32, k: f64) []f32 {
    for (y) |*x| x.* = @floatCast(x.* * k);
    return y;
}

/// 同じ種からは、いつも同じ並びが出る乱数 (PCG64)。
pub const Luck = struct {
    state: u128,
    inc: u128,
    rest: ?u32 = null,

    pub fn init(seed: u32) Luck {
        var pool = [4]u32{ seed, 0, 0, 0 };
        var h: u32 = 0x43b0d7e5;
        const mix = struct {
            fn mix(x: u32, c: *u32, k: u32) u32 {
                var v = x ^ c.*;
                c.* *%= k;
                v *%= c.*;
                return v ^ v >> 16;
            }
        }.mix;
        for (&pool) |*p| p.* = mix(p.*, &h, 0x931e8875);
        for (0..4) |i| for (0..4) |j| if (i != j) {
            const r = 0xca01f9dd *% pool[j] -% 0x4973f715 *% mix(pool[i], &h, 0x931e8875);
            pool[j] = r ^ r >> 16;
        };
        h = 0x8b51f9dd;
        var v: [4]u64 = @splat(0);
        for (0..8) |i| v[i / 2] |= @as(u64, mix(pool[i % 4], &h, 0x58f38ded)) << @intCast(i % 2 * 32);
        var l: Luck = .{ .state = 0, .inc = (@as(u128, v[2]) << 64 | v[3]) << 1 | 1 };
        l.step();
        l.state +%= @as(u128, v[0]) << 64 | v[1];
        l.step();
        return l;
    }
    fn step(l: *Luck) void {
        l.state = l.state *% 0x2360ed051fc65da44385df649fccf645 +% l.inc;
    }
    fn next(l: *Luck) u64 {
        l.step();
        return std.math.rotr(u64, @as(u64, @truncate(l.state >> 64)) ^ @as(u64, @truncate(l.state)), @as(u64, @truncate(l.state >> 122)));
    }
    pub fn uniform(l: *Luck, a: f64, b: f64) f64 {
        return a + (b - a) * @as(f64, @floatFromInt(l.next() >> 11)) / 9007199254740992.0;
    }
    /// 0 から n-1 まで。
    pub fn below(l: *Luck, n: u32) u32 {
        while (true) {
            const x: u32 = if (l.rest) |r| blk: {
                l.rest = null;
                break :blk r;
            } else blk: {
                const q = l.next();
                l.rest = @truncate(q >> 32);
                break :blk @truncate(q);
            };
            const m = @as(u64, x) * n;
            if (@as(u32, @truncate(m)) >= (0 -% n) % n) return @intCast(m >> 32);
        }
    }
};

pub const Say = struct { db: f64 = 0, tempo: f64 = 1, filter: []const u8 = "", tag: []const u8 = "" };
pub const Fx = struct { from: f64 = 0, sec: ?f64 = null, out: f64 = 0.05, filter: []const u8 = "" };
pub const Thump = struct { hi: f64 = 95, lo: f64 = 34, sec: f64 = 0.7 };
pub const Bgm = struct { to: ?f64 = null, out: f64 = 0.03 };
const Mark = struct { a: f64, b: f64, tag: []const u8 };

pub const Mixer = struct {
    a: Allocator,
    io: std.Io,
    dir: []const u8, // koe と sozai のあるフォルダー
    voice: sound.Buf,
    fx: sound.Buf,
    music: sound.Buf,
    marks: std.ArrayList(Mark) = .empty,

    pub fn init(a: Allocator, io: std.Io, dir: []const u8) !Mixer {
        var b: [3]sound.Buf = undefined;
        for (&b) |*x| {
            x.* = .{ .x = try a.alloc(f32, 60 * rate), .hz = rate };
            @memset(x.x, 0);
        }
        return .{ .a = a, .io = io, .dir = dir, .voice = b[0], .fx = b[1], .music = b[2] };
    }
    /// 録音は名前だけ、素材はファイル名で書く。
    pub fn read(m: *Mixer, name: []const u8, from: f64, sec: ?f64, filter: []const u8) ![]f32 {
        const path = if (std.mem.indexOfScalar(u8, name, '.') == null) try std.fmt.allocPrint(m.a, "{s}/koe/{s}.flac", .{ m.dir, name }) else try std.fmt.allocPrint(m.a, "{s}/sozai/{s}", .{ m.dir, name });
        return sound.readWith(m.a, m.io, path, .{ .from = from, .sec = sec, .filter = filter, .hz = rate });
    }
    pub fn mark(m: *Mixer, a: f64, b: f64, tag: []const u8) !void {
        try m.marks.append(m.a, .{ .a = a, .b = b, .tag = tag });
    }
    /// 録音 name の a 秒から b 秒までを、at 秒に置く。終わる時刻を返す。
    pub fn say(m: *Mixer, at: f64, name: []const u8, a: f64, b: f64, o: Say) !f64 {
        const eq = "highpass=f=80,equalizer=f=250:t=q:w=1:g=-1.5,equalizer=f=3200:t=q:w=1:g=2.5,acompressor=threshold=0.1:ratio=2.5:attack=5:release=90";
        const speed = if (o.tempo != 1) try std.fmt.allocPrint(m.a, "atempo={d},", .{o.tempo}) else "";
        const more = if (o.filter.len > 0) try std.fmt.allocPrint(m.a, ",{s}", .{o.filter}) else "";
        const y = fade(try m.read(name, a, b - a, try std.mem.concat(m.a, u8, &.{ speed, eq, more })), 0.004, 0.03);
        _ = gain(tanh(y, 0.17 * volume(o.db) / try loud(m.a, y) * 1.05), 1.0 / 1.05);
        m.voice.put(y, at, 1);
        try m.mark(at, at + @as(f64, @floatFromInt(y.len)) / rate, o.tag);
        return at + (b - a) / o.tempo;
    }
    pub fn sfx(m: *Mixer, at: f64, name: []const u8, db: f64, o: Fx) !void {
        const y = fade(try m.read(name, o.from, o.sec, o.filter), 0.002, o.out);
        m.fx.put(y, at, volume(db) / sound.peak(y));
    }
    /// 腹にひびく低い音。効果音の下に重ねる。
    pub fn thump(m: *Mixer, at: f64, db: f64, o: Thump) !void {
        const y = try m.a.alloc(f32, count(o.sec));
        var p: f64 = 0;
        for (y, 0..) |*v, i| {
            const x = @as(f64, @floatFromInt(i)) / rate;
            p += (o.lo + (o.hi - o.lo) * @exp(-x * 14)) / rate;
            v.* = @floatCast(@sin(std.math.tau * p) * @exp(-x * 5.2));
        }
        m.fx.put(y, at, volume(db));
    }
    /// a 秒から b 秒まで音楽を流す。to を書くと、そこまで音量が変わる。
    pub fn bgm(m: *Mixer, a: f64, b: f64, name: []const u8, from: f64, db: f64, o: Bgm) !void {
        const y = try m.read(name, from, b - a, "");
        var sum: f64 = 0;
        for (y) |x| sum += @as(f64, x) * x;
        const k = 1 / @max(1e-6, @sqrt(sum / @as(f64, @floatFromInt(y.len))));
        for (y, 0..) |*x, i| x.* = @floatCast(x.* * k * volume(between(db, o.to orelse db, i, y.len)));
        m.music.put(fade(y, 0.01, o.out), a, 1);
    }
    /// 音楽をこもらせる。箱の中にいるように聞こえる。
    pub fn muffle(m: *Mixer, a: f64, b: f64, hz: f64) void {
        const x = m.music.x[@min(m.music.x.len, count(a))..@min(m.music.x.len, count(b))];
        const w = @tan(std.math.pi * hz / rate);
        for ([_]f64{ 0.7653668647301796, 1.8477590650225735 }) |q| { // 4次のバターワース
            const n = 1 / (1 + q * w + w * w);
            const b0, const a1, const a2 = .{ w * w * n, 2 * (w * w - 1) * n, (1 - q * w + w * w) * n };
            var z1: f64 = 0;
            var z2: f64 = 0;
            for (x) |*v| {
                const in: f64 = v.*;
                const y = b0 * in + z1;
                z1 = 2 * b0 * in - a1 * y + z2;
                z2 = b0 * in - a2 * y;
                v.* = @floatCast(y);
            }
        }
        _ = gain(x, 0.85);
    }

    /// 声のあいだは音楽を下げ、全体を -14 LUFS にそろえて書き出す。
    pub fn finish(m: *Mixer, end: f64) !void {
        const n = @min(m.voice.x.len, count(end));
        const voice = m.voice.x[0..n];
        const talk = try sound.talking(m.a, voice, rate / 10);
        const y = try m.a.alloc(f32, n);
        for (y, voice, m.fx.x[0..n], m.music.x[0..n], talk) |*o, v, f, b, t| {
            const k = std.math.clamp(t * 1.5, 0, 1);
            o.* = v + f * (1 - 0.25 * k) + b * (1 - 0.5 * k);
        }
        _ = tanh(fade(y, 0, 0.01), 0.95);
        const base = std.fs.path.dirname(m.dir) orelse ".";
        const raw = try std.fmt.allocPrint(m.a, "{s}/.mix.wav", .{m.dir});
        const only = try std.fmt.allocPrint(m.a, "{s}/.voice.wav", .{m.dir});
        defer for ([_][]const u8{ raw, only }) |x| std.Io.Dir.cwd().deleteFile(m.io, x) catch {};
        try sound.save(m.io, raw, y, rate);
        try sound.save(m.io, only, voice, rate);
        const r = try std.process.run(m.a, m.io, .{ .argv = &.{ "ffmpeg", "-hide_banner", "-i", raw, "-af", "loudnorm=print_format=json", "-f", "null", "-" } });
        const key = "\"input_i\" : \"";
        const i = (std.mem.lastIndexOf(u8, r.stderr, key) orelse return error.CommandFailed) + key.len;
        const now = try std.fmt.parseFloat(f64, r.stderr[i..][0 .. std.mem.indexOfScalar(u8, r.stderr[i..], '"') orelse return error.CommandFailed]);
        const filter = try std.fmt.allocPrint(m.a, "volume={d:.2}dB,alimiter=limit=0.87:attack=2:release=70:level=0", .{-14 - now});
        try fetch.run(m.a, m.io, &.{ "ffmpeg", "-y", "-v", "error", "-i", raw, "-af", filter, "-ar", "48000", "-ac", "2", "-b:a", "256k", try std.fmt.allocPrint(m.a, "{s}/sound.m4a", .{base}) });
        try fetch.run(m.a, m.io, &.{ "ffmpeg", "-y", "-v", "error", "-i", only, "-ac", "1", "-b:a", "96k", try std.fmt.allocPrint(m.a, "{s}/voice.m4a", .{base}) });
        std.debug.print("{d:.2}秒\n", .{end});
        for (m.marks.items) |x| std.debug.print("{d:.2} {d:.2} {s}\n", .{ x.a, x.b, x.tag });
    }
};

/// 音の素材を Internet Archive から集める。
pub fn gather(a: Allocator, io: std.Io, dir: []const u8) !void {
    const list = try json(a, io, dir, "sozai.json");
    if (list != .object) return error.BadList;
    var it = list.object.iterator();
    while (it.next()) |e| {
        const v = e.value_ptr.*;
        if (v != .array or v.array.items.len != 2 or v.array.items[0] != .string or v.array.items[1] != .string) return error.BadList;
        const path = try std.fmt.allocPrint(a, "{s}/sozai/{s}", .{ dir, e.key_ptr.* });
        if (fetch.exists(io, path)) continue;
        const file: std.Uri.Component = .{ .raw = v.array.items[1].string };
        var w: std.Io.Writer.Allocating = .init(a);
        try file.formatPath(&w.writer);
        try fetch.get(a, io, try std.fmt.allocPrint(a, "https://archive.org/download/{s}/{s}", .{ v.array.items[0].string, w.written() }), path);
        io.sleep(.fromMilliseconds(500), .awake) catch {};
    }
}
fn json(a: Allocator, io: std.Io, dir: []const u8, name: []const u8) !std.json.Value {
    const path = try std.fs.path.join(a, &.{ dir, name });
    const text = std.Io.Dir.cwd().readFileAlloc(io, path, a, .limited(1 << 22)) catch |e| {
        std.log.err("{s} を開けません", .{path});
        return e;
    };
    return std.json.parseFromSliceLeaky(std.json.Value, a, text, .{});
}

/// Irodori-TTS でセリフを録る。GPU が要る。Irodori-TTS のフォルダーは、今いる所に置いておく。
pub fn record(a: Allocator, io: std.Io, dir: []const u8) !void {
    const list = try json(a, io, dir, "koe.json");
    if (list != .array) return error.BadList;
    const cwd = std.Io.Dir.cwd();
    const full = try cwd.realPathFileAlloc(io, dir, a);
    try fetch.folder(io, try std.fs.path.join(a, &.{ dir, "koe" }));
    for (list.array.items) |job| {
        if (job != .object) return error.BadList;
        const name = (job.object.get("name") orelse return error.BadList).string;
        const dst = try std.fmt.allocPrint(a, "{s}/koe/{s}.flac", .{ full, name });
        if (fetch.exists(io, dst)) continue;
        const wav = try std.fmt.allocPrint(a, "{s}/koe/.{s}.wav", .{ full, name });
        const ref = try std.fmt.allocPrint(a, "{s}/koe/.{s}.ref.wav", .{ full, name });
        defer for ([_][]const u8{ wav, ref }) |x| cwd.deleteFile(io, x) catch {};
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(a, &.{ "uv", "run", "--no-sync", "--directory", "Irodori-TTS", "python", "infer.py", "--hf-checkpoint", "Aratako/Irodori-TTS-v5-Small", "--model-device", "cuda", "--model-precision", "bf16", "--codec-device", "cuda", "--output-wav", wav });
        var it = job.object.iterator();
        while (it.next()) |e| {
            const k, const v = .{ e.key_ptr.*, e.value_ptr.* };
            if (std.mem.eql(u8, k, "name") or v == .null) continue;
            if (std.mem.eql(u8, k, "ref")) { // [声の名前, 始まり, 長さ]。お手本に使う所
                const r = v.array.items;
                const own = try std.fmt.allocPrint(a, "{s}/koe/{s}.flac", .{ full, r[0].string });
                // 自分のフォルダーになければ、となりの話の録音をさがす
                const from = if (fetch.exists(io, own)) own else try neighbour(a, io, full, r[0].string);
                try fetch.run(a, io, &.{ "ffmpeg", "-y", "-v", "error", "-ss", try worded(a, r[1]), "-t", try worded(a, r[2]), "-i", from, ref });
                try argv.appendSlice(a, &.{ "--ref-wav", ref });
                continue;
            }
            const flag = try std.mem.replaceOwned(u8, a, k, "_", "-");
            if (v == .bool) {
                try argv.append(a, try std.fmt.allocPrint(a, "--{s}{s}", .{ if (v.bool) "" else "no-", flag }));
            } else try argv.append(a, try std.fmt.allocPrint(a, "--{s}={s}", .{ flag, try worded(a, v) }));
        }
        try fetch.run(a, io, argv.items);
        try fetch.run(a, io, &.{ "ffmpeg", "-y", "-v", "error", "-i", wav, "-ac", "1", dst });
        std.debug.print("{s}\n", .{name});
    }
}
fn neighbour(a: Allocator, io: std.Io, dir: []const u8, name: []const u8) ![]const u8 {
    const stories = try std.fs.path.resolve(a, &.{ dir, "../.." });
    var d = try std.Io.Dir.cwd().openDir(io, stories, .{ .iterate = true });
    defer d.close(io);
    var it = d.iterate();
    while (try it.next(io)) |e| {
        const path = try std.fmt.allocPrint(a, "{s}/{s}/oto/koe/{s}.flac", .{ stories, e.name, name });
        if (e.kind == .directory and fetch.exists(io, path)) return path;
    }
    std.log.err("お手本の録音 {s} がありません", .{name});
    return error.FileNotFound;
}
fn worded(a: Allocator, v: std.json.Value) ![]const u8 {
    return switch (v) {
        .string, .number_string => |s| s,
        .integer => |i| std.fmt.allocPrint(a, "{d}", .{i}),
        .float => |f| std.fmt.allocPrint(a, "{d}", .{f}),
        else => error.BadList,
    };
}

test "乱数の並びはいつも同じ" {
    var l = Luck.init(5);
    var sum: u32 = 0;
    for (0..1000) |_| sum += l.below(3);
    try std.testing.expect(sum > 900 and sum < 1100);
    var q = Luck.init(1);
    try std.testing.expectApproxEqAbs(0.5118216247002567, q.uniform(0, 1), 1e-15);
    try std.testing.expectApproxEqAbs(0.9504636963259353, q.uniform(0, 1), 1e-15);
}
