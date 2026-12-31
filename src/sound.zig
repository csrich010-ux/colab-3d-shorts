//! 音楽と効果音。計算で作る。sounds フォルダーに同じ名前のファイルを置けば、そちらを使う。
const std = @import("std");
const plan = @import("plan.zig");
const Allocator = std.mem.Allocator;
pub const rate = 44100;
const tau = std.math.tau;

pub const Sfx = enum { ring, pop, boing, thud, whoosh, rocket, boom, sparkle, gasp, rise, fail, buzz, ding, keys, keysfast, keysmad, impact, riser, zap, scratch };

/// 音を足していく紙。時間は秒。
pub const Buf = struct {
    x: []f32,
    hz: f64 = rate,

    pub fn init(a: Allocator, sec: f64) !Buf {
        const x = try a.alloc(f32, @intFromFloat(@max(0, sec) * rate));
        @memset(x, 0);
        return .{ .x = x };
    }
    pub fn put(b: Buf, y: []const f32, at: f64, vol: f64) void {
        const i: usize = @intFromFloat(@max(0, at) * b.hz);
        if (i >= b.x.len) return;
        const n = @min(y.len, b.x.len - i);
        for (b.x[i..][0..n], y[0..n]) |*o, v| o.* += v * @as(f32, @floatCast(vol));
    }
};

fn env(t: f64, a: f64, d: f64) f64 {
    return @min(1, t / a) * @exp(-t * d);
}
fn sin(x: f64) f64 {
    return @sin(@mod(x, tau));
}
fn sign(x: f64) f64 {
    return if (x > 0) 1 else if (x < 0) -1 else 0;
}

const Synth = struct {
    a: Allocator,
    r: std.Random,

    fn make(s: Synth, sec: f64) ![]f32 {
        return (try Buf.init(s.a, sec)).x;
    }
    /// low〜high (0〜1) の高さだけを残した雑音。
    fn noise(s: Synth, sec: f64, low: f64, high: f64) ![]f32 {
        const n: usize = @intFromFloat(sec * rate);
        const m = std.math.ceilPowerOfTwoAssert(usize, @max(2, n));
        const re = try s.a.alloc(f64, m);
        const im = try s.a.alloc(f64, m);
        defer s.a.free(re);
        defer s.a.free(im);
        for (re, im) |*x, *y| {
            x.* = s.r.floatNorm(f64);
            y.* = 0;
        }
        fft(re, im, false);
        for (re, im, 0..) |*x, *y, i| {
            const f = @as(f64, @floatFromInt(@min(i, m - i))) / @as(f64, @floatFromInt(m / 2));
            if (f < low or f > high) {
                x.* = 0;
                y.* = 0;
            }
        }
        fft(re, im, true);
        const o = try s.a.alloc(f32, n);
        var top: f64 = 1e-9;
        for (re[0..n]) |x| top = @max(top, @abs(x));
        for (o, re[0..n]) |*x, y| x.* = @floatCast(y / top);
        return o;
    }
    /// f0 から f1 へ高さが変わる音。
    const Sweep = struct {
        p: f64 = 0,
        f0: f64,
        f1: f64,
        sec: f64,
        curve: f64 = 1,
        fn next(w: *Sweep, t: f64) f64 {
            w.p += w.f0 * std.math.pow(f64, w.f1 / w.f0, std.math.pow(f64, t / w.sec, w.curve)) / rate;
            return sin(tau * w.p);
        }
    };
    fn at(i: usize) f64 {
        return @as(f64, @floatFromInt(i)) / rate;
    }

    fn clicks(s: Synth, sec: f64, per: f64, vol: f64) ![]f32 {
        const out: Buf = try .init(s.a, sec);
        for (0..@intFromFloat(sec * per)) |i| {
            const y = try s.noise(0.03, 0.10, 0.65);
            const f = 260 + 60 * @as(f64, @floatFromInt(i % 3));
            for (y, 0..) |*x, j| {
                const t = at(j);
                x.* = @floatCast(x.* * env(t, 0.0008, 150) + 0.6 * sin(tau * f * t) * env(t, 0.001, 130));
            }
            out.put(y, @as(f64, @floatFromInt(i)) / per + s.r.float(f64) * 0.3 / per, vol);
        }
        return out.x;
    }

    fn effect(s: Synth, k: Sfx) ![]f32 {
        const sec: f64 = switch (k) {
            .ring, .riser => 1.2,
            .pop => 0.09,
            .boing, .whoosh => 0.55,
            .thud => 0.28,
            .rocket => 2.6,
            .boom => 1.3,
            .sparkle => 0.95,
            .gasp => 0.24,
            .rise, .buzz => 0.8,
            .fail => 1.75,
            .ding => 0.9,
            .impact => 1.1,
            .zap => 0.35,
            .scratch => 0.34,
            .keys => return s.clicks(1.0, 6, 0.55),
            .keysfast => return s.clicks(1.2, 22, 0.55),
            .keysmad => return s.clicks(1.3, 48, 0.50),
        };
        const band: ?[2]f64 = switch (k) {
            .thud => .{ 0, 0.12 },
            .whoosh => .{ 0.02, 0.22 },
            .rocket => .{ 0, 0.035 },
            .boom => .{ 0, 0.08 },
            .impact => .{ 0, 0.3 },
            .riser => .{ 0.03, 0.5 },
            .zap => .{ 0.1, 0.8 },
            .scratch => .{ 0.02, 0.25 },
            else => null,
        };
        const o = try s.make(sec);
        const n: []const f32 = if (band) |b| try s.noise(sec, b[0], b[1]) else o;
        const n2: []const f32 = if (k == .rocket) try s.noise(sec, 0.02, 0.2) else o;
        var w: Sweep = switch (k) {
            .pop => .{ .f0 = 320, .f1 = 1100, .sec = sec },
            .thud => .{ .f0 = 170, .f1 = 48, .sec = sec, .curve = 0.5 },
            .boom => .{ .f0 = 95, .f1 = 30, .sec = sec, .curve = 0.5 },
            .gasp => .{ .f0 = 420, .f1 = 1250, .sec = sec, .curve = 0.7 },
            .rise => .{ .f0 = 260, .f1 = 1500, .sec = sec, .curve = 1.3 },
            .impact => .{ .f0 = 150, .f1 = 34, .sec = sec, .curve = 0.45 },
            .riser => .{ .f0 = 180, .f1 = 1900, .sec = sec, .curve = 1.6 },
            .zap => .{ .f0 = 2400, .f1 = 180, .sec = sec, .curve = 0.5 },
            else => .{ .f0 = 900, .f1 = 90, .sec = sec, .curve = 0.6 },
        };
        var p: f64 = 0;
        if (k == .sparkle) {
            for ([_]f64{ 1568, 2093, 2637, 3136, 4186 }, 0..) |f, i| {
                const from: usize = @intFromFloat(@as(f64, @floatFromInt(i)) * 0.065 * rate);
                for (o[@min(from, o.len)..@min(o.len, from + rate * 55 / 100)], 0..) |*x, j| x.* += @floatCast(0.17 * sin(tau * f * at(j)) * env(at(j), 0.002, 8));
            }
            return o;
        }
        if (k == .fail) {
            for ([_]f64{ 392, 370, 349, 330 }, 0..) |f, i| {
                const last = i == 3;
                const long: usize = if (last) rate * 95 / 100 else rate * 34 / 100;
                const from: usize = @intFromFloat(@as(f64, @floatFromInt(i)) * 0.27 * rate);
                p = 0;
                for (o[from..@min(o.len, from + long)], 0..) |*x, j| {
                    const t = at(j);
                    p += f * (if (last) 1 + 0.018 * sin(tau * 6 * t) else 1) / rate;
                    var y: f64 = 0;
                    for (1..7) |q| y += sin(tau * p * @as(f64, @floatFromInt(q))) / @as(f64, @floatFromInt(q));
                    x.* += @floatCast(0.22 * y * @min(1, t * 40) * @exp(-t * @as(f64, if (last) 1.8 else 4)));
                }
            }
            return o;
        }
        for (o, n, n2, 0..) |*x, q, q2, i| {
            const t = at(i);
            const z: f64 = q;
            const y: f64 = if (band != null or k == .pop or k == .gasp or k == .rise) w.next(t) else 0;
            x.* = @floatCast(switch (k) {
                .ring => 0.22 * (sin(tau * 2093 * t) + 0.7 * sin(tau * 2637 * t) + 0.35 * sin(tau * 4186 * t) + 0.2 * sin(tau * 5274 * t)) * (0.35 + @as(f64, if (sin(tau * 15 * t) > 0) 0.65 else 0)) * @min(1, (sec - t) * 20),
                .pop => 0.6 * y * env(t, 0.002, 26),
                .boing => blk: {
                    p += (190 + 120 * sin(tau * 11 * t) * @exp(-t * 5) + 90 * t) / rate;
                    break :blk 0.55 * sin(tau * p) * env(t, 0.003, 5);
                },
                .thud => 0.9 * y * env(t, 0.002, 13) + 0.25 * z * env(t, 0.001, 32),
                .whoosh => 0.45 * z * std.math.pow(f64, @sin(std.math.pi * t / sec), 2),
                .rocket => (0.65 * z + 0.30 * @as(f64, q2)) * @min(1, t / 0.25) * @min(1, (sec - t) / 0.7),
                .boom => 0.9 * y * env(t, 0.003, 4) + 0.5 * z * env(t, 0.002, 6),
                .gasp => 0.42 * (y + 0.35 * sign(y)) * env(t, 0.01, 6),
                .rise => 0.3 * y * @min(1, (sec - t) * 12) * @min(1, t * 30),
                .buzz => 0.16 * sign(sin(tau * 155 * t)) * @as(f64, if (sin(tau * 2.5 * t) > -0.2) 1 else 0),
                .ding => 0.4 * (sin(tau * 1319 * t) + 0.4 * sin(tau * 2637 * t)) * env(t, 0.002, 5),
                .impact => 0.95 * y * env(t, 0.002, 5) + 0.35 * (sign(sin(tau * 110 * t)) + sign(sin(tau * 165 * t)) + sign(sin(tau * 220 * t)) + sign(sin(tau * 277 * t))) / 4 * env(t, 0.003, 7) + 0.5 * z * env(t, 0.001, 14),
                .riser => (0.22 * y + 0.35 * z) * (t / sec) * (t / sec),
                .zap => 0.4 * (sign(y) * 0.6 + z * 0.5) * env(t, 0.002, 9),
                .scratch => 0.55 * (sign(y) * 0.4 + z * 0.7) * @sin(std.math.pi * t / sec),
                else => 0,
            });
        }
        return o;
    }

    // --- 音楽 ---
    fn hz(n: i32) f64 {
        return 440 * std.math.pow(f64, 2, @as(f64, @floatFromInt(n - 69)) / 12);
    }
    fn pluck(s: Synth, n: i32, sec: f64, bright: f64) ![]f32 {
        const o, const f = .{ try s.make(sec), hz(n) };
        for (o, 0..) |*x, i| {
            const t = at(i);
            x.* = @floatCast((sin(tau * f * t) + bright * sin(2 * tau * f * t) * @exp(-t * 9) + 0.25 * sin(4 * tau * f * t) * @exp(-t * 22)) * env(t, 0.003, 6.5));
        }
        return o;
    }
    fn saw(s: Synth, n: i32, sec: f64) ![]f32 {
        const o, const f = .{ try s.make(sec), hz(n) };
        for (o, 0..) |*x, i| {
            const t = at(i);
            var y: f64 = 0;
            for (1..12) |k| {
                const q: f64 = @floatFromInt(k);
                y += sin(tau * f * q * t) / q * @exp(-t * q * 1.6);
            }
            x.* = @floatCast(std.math.tanh(1.6 * y) * env(t, 0.004, 3.5) * @min(1, (sec - t) * 60));
        }
        return o;
    }
    fn pad(s: Synth, n: i32, sec: f64) ![]f32 {
        const o, const f = .{ try s.make(sec), hz(n) };
        for (o, 0..) |*x, i| {
            const t = at(i);
            x.* = @floatCast((sin(tau * f * 0.997 * t) + sin(tau * f * t) + sin(tau * f * 1.004 * t)) / 3 * @min(1, t / 0.5) * @min(1, (sec - t) / 0.5));
        }
        return o;
    }
    fn shaped(s: Synth, sec: f64, low: f64, high: f64, d: f64) ![]f32 {
        const o = try s.noise(sec, low, high);
        for (o, 0..) |*x, i| x.* *= @floatCast(env(at(i), 0.001, d));
        return o;
    }

    const Chord = struct { i32, bool }; // 根音、短調か
    const Tune = struct { bpm: f64, chords: [4]Chord, steps: [8]?i32 };
    fn tune(mood: []const u8) ?Tune {
        const tunes = std.StaticStringMap(Tune).initComptime(.{
            .{ "cozy", Tune{ .bpm = 96, .chords = .{ .{ 60, false }, .{ 57, true }, .{ 65, false }, .{ 55, false } }, .steps = .{ 0, 7, 4, 7, 12, 7, 4, 7 } } },
            .{ "upbeat", Tune{ .bpm = 132, .chords = .{ .{ 60, false }, .{ 67, false }, .{ 57, true }, .{ 65, false } }, .steps = .{ 0, 4, 7, 12, 7, 12, 16, 12 } } },
            .{ "sneaky", Tune{ .bpm = 112, .chords = .{ .{ 57, true }, .{ 57, true }, .{ 62, true }, .{ 64, false } }, .steps = .{ 0, null, 3, null, 7, 6, 5, null } } },
            .{ "chase", Tune{ .bpm = 156, .chords = .{ .{ 57, true }, .{ 65, false }, .{ 60, false }, .{ 64, false } }, .steps = .{ 0, 12, 7, 12, 3, 12, 7, 12 } } },
            .{ "rush", Tune{ .bpm = 172, .chords = .{ .{ 57, true }, .{ 57, true }, .{ 60, false }, .{ 55, false } }, .steps = .{ 12, 0, 12, 15, 12, 0, 10, 7 } } },
            .{ "space", Tune{ .bpm = 76, .chords = .{ .{ 57, true }, .{ 65, false }, .{ 60, false }, .{ 67, false } }, .steps = .{ 12, null, 19, null, 16, null, 24, null } } },
        });
        return tunes.get(mood);
    }
    fn music(s: Synth, mood: []const u8, sec: f64) ![]f32 {
        const out: Buf = try .init(s.a, sec);
        const m = tune(mood) orelse return out.x;
        const is = struct {
            fn is(x: []const u8, y: []const u8) bool {
                return std.mem.eql(u8, x, y);
            }
        }.is;
        const beat = 60 / m.bpm;
        const kick = try s.make(0.2);
        var w: Sweep = .{ .f0 = 130, .f1 = 45, .sec = 0.2, .curve = 0.5 };
        for (kick, 0..) |*x, i| x.* = @floatCast(w.next(at(i)) * env(at(i), 0.002, 16));
        const hat = try s.shaped(0.05, 0.4, 0.95, 70);
        const clap = try s.shaped(0.13, 0.06, 0.4, 30);
        const chase = is(mood, "chase");
        for (0..@as(usize, @intFromFloat(sec / (4 * beat))) + 1) |bar| {
            const root, const minor = m.chords[bar % 4];
            const t0 = @as(f64, @floatFromInt(bar)) * 4 * beat;
            const triad = [3]i32{ 0, if (minor) 3 else 4, 7 };
            if (is(mood, "space")) {
                for (triad) |k| out.put(try s.pad(root - 12 + k, 4 * beat + 0.5), t0, 0.10);
            } else {
                for (if (chase) &[_]f64{ 0.5, 1.5, 2.5, 3.5 } else &[_]f64{ 1, 3 }) |b| for (triad) |k| out.put(try s.pluck(root + k, 0.3, 0.3), t0 + b * beat, 0.07);
                for (if (chase) &[_]f64{ 0, 1, 2, 3 } else &[_]f64{ 0, 2 }) |b| out.put(try s.pluck(root - 24 + @as(i32, if (b == 2) 7 else 0), 0.45, 0.8), t0 + b * beat, 0.24);
            }
            for (m.steps, 0..) |step, i| if (step) |q| {
                const st = if (minor and q == 4) 3 else if (minor and q == 16) 15 else q;
                out.put(try s.pluck(root + 12 + st - @as(i32, if (is(mood, "sneaky")) 12 else 0), 0.5, 0.5), t0 + @as(f64, @floatFromInt(i)) * beat / 2, 0.085);
            };
            if (is(mood, "rush")) {
                const bass = try s.saw(root - 24, beat * 0.42); // 刻むベース
                for (0..8) |i| out.put(bass, t0 + @as(f64, @floatFromInt(i)) * beat / 2, 0.30);
                for ([_]f64{ 0, 1.25, 2.5 }) |b| out.put(kick, t0 + b * beat, 0.62);
                for ([_]f64{ 1, 3 }) |b| out.put(clap, t0 + b * beat, 0.42);
                for (0..16) |i| out.put(hat, t0 + @as(f64, @floatFromInt(i)) * beat / 4, if (i % 2 == 0) 0.13 else 0.07);
            } else if (chase or is(mood, "upbeat")) {
                for ([_]f64{ 0, 1, 2, 3 }) |b| {
                    out.put(kick, t0 + b * beat, 0.40);
                    out.put(hat, t0 + (b + 0.5) * beat, 0.09);
                }
                for ([_]f64{ 1, 3 }) |b| out.put(clap, t0 + b * beat, 0.16);
            } else if (is(mood, "cozy") or is(mood, "sneaky")) {
                for ([_]f64{ 0, 1, 2, 3 }) |b| out.put(hat, t0 + (b + 0.5) * beat, 0.04);
            }
        }
        return out.x;
    }
};

/// 長さが2のべき乗のフーリエ変換。
pub fn fft(re: []f64, im: []f64, back: bool) void {
    const n = re.len;
    var j: usize = 0;
    for (1..n) |i| {
        var bit = n >> 1;
        while (j & bit != 0) : (bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) {
            std.mem.swap(f64, &re[i], &re[j]);
            std.mem.swap(f64, &im[i], &im[j]);
        }
    }
    var len: usize = 2;
    while (len <= n) : (len *= 2) {
        const h = len / 2;
        const step = @as(f64, if (back) tau else -tau) / @as(f64, @floatFromInt(len));
        for (0..h) |k| {
            const c, const s = .{ @cos(step * @as(f64, @floatFromInt(k))), @sin(step * @as(f64, @floatFromInt(k))) };
            var i = k;
            while (i < n) : (i += len) {
                const x = re[i + h] * c - im[i + h] * s;
                const y = re[i + h] * s + im[i + h] * c;
                re[i + h] = re[i] - x;
                im[i + h] = im[i] - y;
                re[i] += x;
                im[i] += y;
            }
        }
    }
    if (back) for (re, im) |*x, *y| {
        x.* /= @floatFromInt(n);
        y.* /= @floatFromInt(n);
    };
}

pub const Read = struct { from: f64 = 0, sec: ?f64 = null, filter: []const u8 = "", hz: u32 = rate };
/// 音のファイルを読む。mp3 も wav も、同じ速さのモノラルにそろえる。
pub fn readWith(a: Allocator, io: std.Io, path: []const u8, o: Read) ![]f32 {
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "ffmpeg", "-v", "error", "-ss", try std.fmt.allocPrint(a, "{d}", .{o.from}) });
    if (o.sec) |s| try args.appendSlice(a, &.{ "-t", try std.fmt.allocPrint(a, "{d}", .{s}) });
    try args.appendSlice(a, &.{ "-i", path });
    if (o.filter.len > 0) try args.appendSlice(a, &.{ "-af", o.filter });
    try args.appendSlice(a, &.{ "-ac", "1", "-ar", try std.fmt.allocPrint(a, "{d}", .{o.hz}), "-f", "f32le", "-" });
    const r = try std.process.run(a, io, .{ .argv = args.items, .stdout_limit = .limited(1 << 30), .stderr_limit = .limited(1 << 20) });
    if (r.term != .exited or r.term.exited != 0 or r.stdout.len < 4) {
        std.log.err("{s}: {s}", .{ path, r.stderr });
        return error.BadSound;
    }
    const y = try a.alloc(f32, r.stdout.len / 4);
    @memcpy(std.mem.sliceAsBytes(y), r.stdout[0 .. y.len * 4]);
    return y;
}
pub fn read(a: Allocator, io: std.Io, path: []const u8) ![]f32 {
    return readWith(a, io, path, .{});
}

pub fn peak(y: []const f32) f32 {
    var top: f32 = 1e-6;
    for (y) |x| top = @max(top, @abs(x));
    return top;
}
pub fn gain(y: []f32, k: f32) void {
    for (y) |*x| x.* *= k;
}
/// 前と後ろの静かな所を切って、大きさをそろえる。
pub fn trim(a: Allocator, y: []const f32) ![]f32 {
    var first: usize = 0;
    var last: usize = y.len;
    while (first < y.len and @abs(y[first]) <= 0.012) first += 1;
    if (first < y.len) {
        while (@abs(y[last - 1]) <= 0.012) last -= 1;
        first -|= 900;
        last = @min(y.len, last - 1 + 2600);
    } else first = 0;
    const o = try a.dupe(f32, y[first..last]);
    gain(o, 0.9 / peak(o));
    return o;
}

/// sounds フォルダーにある、同じ名前のファイル。
fn own(a: Allocator, io: std.Io, name: []const u8) ?[]const u8 {
    if (name.len == 0 or std.mem.indexOfAny(u8, name, "/\\") != null) return null;
    for ([_][]const u8{ "flac", "m4a", "mp3", "ogg", "wav" }) |ext| {
        const path = std.fmt.allocPrint(a, "sounds/{s}.{s}", .{ name, ext }) catch return null;
        std.Io.Dir.cwd().access(io, path, .{}) catch continue;
        return path;
    }
    return null;
}
pub fn has(a: Allocator, io: std.Io, name: []const u8) bool {
    return std.meta.stringToEnum(Sfx, name) != null or own(a, io, name) != null;
}
pub fn effect(a: Allocator, io: std.Io, name: []const u8) ![]f32 {
    if (own(a, io, name)) |path| {
        const y = try read(a, io, path);
        gain(y, 0.9 / peak(y));
        return y;
    }
    var prng: std.Random.DefaultPrng = .init(3);
    return (Synth{ .a = a, .r = prng.random() }).effect(std.meta.stringToEnum(Sfx, name) orelse return error.BadSound);
}
pub fn song(a: Allocator, io: std.Io, mood: []const u8, sec: f64) ![]f32 {
    if (own(a, io, try std.fmt.allocPrint(a, "bgm_{s}", .{mood}))) |path| {
        const y = try read(a, io, path);
        var sum: f64 = 0;
        for (y) |x| sum += @as(f64, x) * x;
        const k: f32 = @floatCast(0.16 / @max(1e-6, @sqrt(sum / @as(f64, @floatFromInt(y.len)))));
        const o = (try Buf.init(a, sec)).x;
        for (o, 0..) |*x, i| x.* = y[i % y.len] * k;
        return o;
    }
    var prng: std.Random.DefaultPrng = .init(5);
    return (Synth{ .a = a, .r = prng.random() }).music(mood, sec);
}

/// 声があるところの印。w 個ぶんの平均でなめらかにする。
pub fn talking(a: Allocator, voice: []const f32, w: usize) ![]f32 {
    const o = try a.alloc(f32, voice.len);
    const n = voice.len;
    var sum: usize = 0;
    // 「前後 w 個の平均」を、足し引きだけで求める
    const right = (w - 1) - (w - 1) / 2;
    const left = (w - 1) / 2;
    for (voice[0..@min(n, right)]) |x| sum += @intFromBool(@abs(x) > 0.02);
    for (o, 0..) |*x, i| {
        if (i + right < n) sum += @intFromBool(@abs(voice[i + right]) > 0.02);
        if (i > left) sum -= @intFromBool(@abs(voice[i - left - 1]) > 0.02);
        x.* = @as(f32, @floatFromInt(sum)) / @as(f32, @floatFromInt(w));
    }
    return o;
}

/// 全部を1本にする。だれかが話しているあいだは音楽を下げる。
pub fn mix(a: Allocator, io: std.Io, p: *const plan.Plan) ![]f32 {
    const voice: Buf = try .init(a, p.seconds);
    const fx: Buf = try .init(a, p.seconds);
    const bgm: Buf = try .init(a, p.seconds);
    for (p.voices.items) |v| voice.put(v.wav, v.at, 0.9);
    for (p.sfx.items) |s| fx.put(try effect(a, io, s.name), s.at, 0.55);
    for (p.music.items) |m| {
        const y = try song(a, io, m.mood, m.b - m.a);
        const k = @min(y.len, @as(usize, 0.06 * rate));
        for (y[y.len - k ..], 0..) |*x, i| x.* *= 1 - @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(2, k) - 1));
        bgm.put(y, m.a, 0.55);
    }
    const talk = try talking(a, voice.x, @intFromFloat(0.12 * rate));
    const y = voice.x;
    for (y, fx.x, bgm.x, talk) |*x, f, b, t| x.* = std.math.tanh((x.* + f + b * (1 - 0.55 * std.math.clamp(t * 1.6, 0, 1))) * 1.15);
    const tail = @min(y.len, rate / 4);
    for (y[y.len - tail ..], 0..) |*x, i| x.* *= 1 - @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(2, tail) - 1));
    gain(y, 0.89 / peak(y));
    return y;
}

/// 32bit 浮動小数の wav。
pub fn save(io: std.Io, path: []const u8, y: []const f32, hz: u32) !void {
    var f = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer f.close(io);
    var buf: [1 << 16]u8 = undefined;
    var fw: std.Io.File.Writer = .init(f, io, &buf);
    const w = &fw.interface;
    const size: u32 = @intCast(y.len * 4);
    try w.writeAll("RIFF");
    try w.writeInt(u32, 36 + size, .little);
    try w.writeAll("WAVEfmt ");
    try w.writeInt(u32, 16, .little);
    try w.writeInt(u16, 3, .little); // 浮動小数
    try w.writeInt(u16, 1, .little);
    try w.writeInt(u32, hz, .little);
    try w.writeInt(u32, hz * 4, .little);
    try w.writeInt(u16, 4, .little);
    try w.writeInt(u16, 32, .little);
    try w.writeAll("data");
    try w.writeInt(u32, size, .little);
    try w.writeAll(std.mem.sliceAsBytes(y));
    try w.flush();
}

test "フーリエ変換は行って戻れる" {
    var re: [64]f64 = undefined;
    var im: [64]f64 = @splat(0);
    for (&re, 0..) |*x, i| x.* = @sin(@as(f64, @floatFromInt(i)) * 0.7) + 0.2;
    const was = re;
    fft(&re, &im, false);
    fft(&re, &im, true);
    for (re, was) |x, y| try std.testing.expectApproxEqAbs(y, x, 1e-12);
}
test "効果音と音楽は、どれも割れず、こわれた数もない" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for (std.enums.values(Sfx)) |k| {
        const y = try effect(arena.allocator(), std.testing.io, @tagName(k));
        for (y) |x| try std.testing.expect(std.math.isFinite(x) and @abs(x) < 2);
        try std.testing.expect(peak(y) > 0.05);
    }
    for ([_][]const u8{ "cozy", "upbeat", "sneaky", "chase", "rush", "space" }) |m| {
        const y = try song(arena.allocator(), std.testing.io, m, 7);
        for (y) |x| try std.testing.expect(std.math.isFinite(x));
        try std.testing.expect(y.len == 7 * rate and peak(y) > 0.05 and peak(y) < 2);
    }
}
