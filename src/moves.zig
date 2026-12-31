//! 体の動き。どれも「時間を受け取ってポーズを返す」関数。
//!
//! 手は体から見た位置、足は地面での位置。
//! +x が本人の左、-y が正面、単位はだいたいメートル。
const std = @import("std");
const pi = std.math.pi;

const D3 = [3]f64;
pub const Pose = struct {
    off: D3 = .{ 0, 0, 0 },
    tilt: D3 = .{ 0, 0, 0 },
    head: D3 = .{ 0, 0, 0 },
    hl: D3 = .{ 0.36, -0.03, 0.34 },
    hr: D3 = .{ -0.36, -0.03, 0.34 },
    fl: D3 = .{ 0.12, 0, 0 },
    fr: D3 = .{ -0.12, 0, 0 },
    squash: f64 = 1,
};

fn S(x: f64) f64 {
    return @sin(x);
}
fn C(x: f64) f64 {
    return @cos(x);
}
fn E(x: f64) f64 {
    return @exp(x);
}
fn bump(t: f64, period: f64) f64 {
    return @abs(S(pi * t / period));
}

fn idle(t: f64) Pose {
    const b = S(t * 2.4);
    return .{ .squash = 1 + 0.012 * b, .head = .{ 0, 2 * S(t * 0.9), 3 * S(t * 0.7) } };
}

fn talk(t: f64) Pose {
    const a = S(t * 5.1);
    const b = S(t * 3.7 + 1);
    return .{
        .head = .{ 4 * a, 3 * b, 5 * S(t * 1.9) },
        .hl = .{ 0.38, -0.20 - 0.05 * a, 0.52 + 0.08 * b },
        .hr = .{ -0.38, -0.16, 0.42 + 0.06 * a },
        .squash = 1 + 0.015 * a,
    };
}

fn wave(t: f64) Pose {
    return .{ .hr = .{ -0.52 - 0.12 * S(t * 11), -0.10, 1.12 }, .head = .{ 0, -6, 0 }, .tilt = .{ 0, 3, 0 } };
}

fn point(t: f64) Pose {
    return .{ .hr = .{ -0.30, -0.62 - 0.03 * S(t * 9), 0.74 }, .tilt = .{ 7, 0, 8 }, .head = .{ -3, 0, -4 } };
}

fn shock(t: f64) Pose {
    const k = E(-t * 5);
    return .{
        .off = .{ 0, 0.05, 0.22 * k * bump(t, 0.35) },
        .hl = .{ 0.50, -0.12, 0.98 },
        .hr = .{ -0.50, -0.12, 0.98 },
        .squash = 1 + 0.12 * k,
        .tilt = .{ -7, 0, 0 },
        .head = .{ -6, 0, 1.5 * S(t * 40) },
    };
}

fn panic(t: f64) Pose {
    const w = S(t * 22);
    return .{
        .hl = .{ 0.40, -0.12, 1.12 + 0.04 * w },
        .hr = .{ -0.40, -0.12, 1.12 - 0.04 * w },
        .off = .{ 0.03 * w, 0, bump(t, 0.16) * 0.05 },
        .head = .{ 0, 6 * S(t * 17), 14 * S(t * 7) },
        .fl = .{ 0.12, 0, 0.09 * @max(0, w) },
        .fr = .{ -0.12, 0, 0.09 * @max(0, -w) },
    };
}

fn cheer(t: f64) Pose {
    const j = bump(t, 0.42);
    return .{
        .off = .{ 0, 0, 0.26 * j },
        .hl = .{ 0.42, -0.04, 1.18 + 0.06 * j },
        .hr = .{ -0.42, -0.04, 1.18 + 0.06 * j },
        .squash = 0.93 + 0.10 * j,
        .fl = .{ 0.13, 0, 0.24 * j },
        .fr = .{ -0.13, 0, 0.24 * j },
        .head = .{ -8 * j, 0, 0 },
    };
}

fn jump(t: f64) Pose {
    const j = bump(t, 0.6);
    return .{
        .off = .{ 0, 0, 0.45 * j },
        .squash = 0.88 + 0.16 * j,
        .fl = .{ 0.12, 0.08 * j, 0.43 * j },
        .fr = .{ -0.12, -0.05, 0.43 * j },
        .hl = .{ 0.46, -0.05, 0.45 + 0.4 * j },
        .hr = .{ -0.46, -0.05, 0.45 + 0.4 * j },
    };
}

fn step(t: f64, rate: f64, reach: f64, high: f64, lean: f64, swing: f64, bob: f64) Pose {
    const a = t * rate;
    const s = S(a);
    return .{
        .off = .{ 0, 0, bob * @abs(C(a)) },
        .tilt = .{ lean, 0, 5 * s },
        .head = .{ -lean * 0.6, 0, -5 * s },
        .fl = .{ 0.11, -reach * s, high * @max(0, C(a)) },
        .fr = .{ -0.11, reach * s, high * @max(0, -C(a)) },
        .hl = .{ 0.34, swing * s - 0.05, 0.42 + 0.10 * @abs(s) },
        .hr = .{ -0.34, -swing * s - 0.05, 0.42 + 0.10 * @abs(s) },
    };
}

fn walk(t: f64) Pose {
    return step(t, 8.5, 0.20, 0.10, 4, 0.20, 0.04);
}

fn run(t: f64) Pose {
    return step(t, 17, 0.34, 0.22, 15, 0.34, 0.10);
}

fn dance(t: f64) Pose {
    const a = t * pi * 2;
    const s = S(a);
    const d = S(2 * a);
    return .{
        .off = .{ 0.10 * s, 0, 0.07 * @abs(d) },
        .tilt = .{ 0, 9 * s, 12 * s },
        .head = .{ 6 * d, -10 * s, 0 },
        .hl = .{ 0.44, -0.16, 0.72 + 0.34 * s },
        .hr = .{ -0.44, -0.16, 0.72 - 0.34 * s },
        .fl = .{ 0.15, 0, 0.12 * @max(0, -s) },
        .fr = .{ -0.15, 0, 0.12 * @max(0, s) },
        .squash = 1 + 0.05 * d,
    };
}

fn think(t: f64) Pose {
    return .{ .hr = .{ -0.10, -0.36, 0.76 }, .hl = .{ 0.12, -0.32, 0.46 }, .head = .{ 5, 8, 12 + 3 * S(t * 1.6) }, .tilt = .{ 0, -2, 0 } };
}

fn sad(t: f64) Pose {
    return .{
        .head = .{ 24 + 2 * S(t * 1.6), 0, 0 },
        .tilt = .{ 10, 0, 0 },
        .hl = .{ 0.30, -0.10, 0.26 },
        .hr = .{ -0.30, -0.10, 0.26 },
        .squash = 0.95 + 0.012 * S(t * 1.6),
    };
}

fn stretch(t: f64) Pose {
    const k = @min(1, t / 0.5);
    return .{
        .hl = .{ 0.34, 0, 0.5 + 0.78 * k },
        .hr = .{ -0.34, 0, 0.5 + 0.78 * k },
        .tilt = .{ -8 * k, 4 * S(t * 2.2), 0 },
        .head = .{ -12 * k, 0, 0 },
        .squash = 1 + 0.06 * k,
    };
}

fn shiver(t: f64) Pose {
    const w = S(t * 45);
    return .{ .hl = .{ 0.10, -0.32, 0.56 }, .hr = .{ -0.10, -0.32, 0.50 }, .off = .{ 0.012 * w, 0, 0 }, .head = .{ 8, 2 * w, 0 }, .squash = 0.95 };
}

fn sleep(t: f64) Pose {
    const b = S(t * 1.9);
    return .{ .head = .{ 8 + 3 * b, 17, 6 }, .squash = 1 + 0.025 * b, .hl = .{ 0.34, -0.26, 0.34 }, .hr = .{ -0.34, -0.26, 0.34 } };
}

/// 本人の左に手を伸ばしてたたく。
fn slap(t: f64) Pose {
    const k = 0.5 - 0.5 * C(@min(1, t / 0.18) * pi);
    const hit = bump(@max(0, t - 0.18), 0.22) * E(-@max(0, t - 0.18) * 2.2);
    return .{ .hl = .{ 0.34 + 0.36 * k, -0.26 - 0.06 * k, 0.40 + 0.20 * k + 0.30 * hit }, .tilt = .{ 0, 9 * k, 0 }, .head = .{ 6, 12, -12 * k } };
}

fn hug(t: f64) Pose {
    return .{ .hl = .{ 0.14, -0.38, 0.52 }, .hr = .{ -0.14, -0.38, 0.46 }, .head = .{ 8, 6 * S(t * 2), 0 } };
}

fn fly(t: f64) Pose {
    return .{
        .off = .{ 0, 0, 0.10 + 0.05 * S(t * 3) },
        .hl = .{ 0.66, 0, 0.78 + 0.06 * S(t * 6) },
        .hr = .{ -0.66, 0, 0.78 - 0.06 * S(t * 6) },
        .fl = .{ 0.16, 0.1, 0.12 },
        .fr = .{ -0.16, 0.05, 0.16 },
        .head = .{ -6, 0, 0 },
        .tilt = .{ 0, 4 * S(t * 2), 0 },
    };
}

fn keys(t: f64, rate: f64, high: f64, lean: f64, jitter: f64) Pose {
    const a = t * rate;
    const w = S(t * 63) * jitter;
    return .{
        .hl = .{ 0.17 + 0.05 * S(a * 0.7), -0.46, 0.70 + high * @abs(S(a)) },
        .hr = .{ -0.17 + 0.05 * S(a * 0.9), -0.46, 0.70 + high * @abs(C(a)) },
        .tilt = .{ lean, 0, 2 * S(a * 0.5) },
        .head = .{ 6 + 5 * jitter * S(a), 3 * S(a * 0.5), 0 },
        .off = .{ 0.02 * w, 0, 0.012 * @abs(w) },
    };
}

fn @"type"(t: f64) Pose {
    return keys(t, 9, 0.05, 4, 0);
}

fn typefast(t: f64) Pose {
    return keys(t, 34, 0.10, 8, 0.5);
}

fn typemad(t: f64) Pose {
    return keys(t, 57, 0.15, 12, 1.4);
}

fn shout(t: f64) Pose {
    const w = S(t * 55);
    return .{
        .tilt = .{ -10 + 3 * w, 0, 0 },
        .head = .{ -10 + 2 * w, 0, 0 },
        .hl = .{ 0.34, -0.10, 0.36 },
        .hr = .{ -0.34, -0.10, 0.36 },
        .squash = 1.05 + 0.02 * w,
        .off = .{ 0.012 * w, 0, 0 },
    };
}

fn bow(t: f64) Pose {
    const k = 0.5 - 0.5 * C(@min(1, t / 0.35) * pi);
    return .{ .tilt = .{ 38 * k, 0, 0 }, .head = .{ 12 * k, 0, 0 }, .hl = .{ 0.20, -0.16, 0.34 }, .hr = .{ -0.20, -0.16, 0.34 } };
}

fn blown(t: f64) Pose {
    const w = S(t * 40);
    return .{
        .tilt = .{ -18 + 2 * w, 0, 3 * w },
        .head = .{ -12, 0, 4 * w },
        .hl = .{ 0.50, 0.10, 0.80 + 0.03 * w },
        .hr = .{ -0.50, 0.10, 0.80 - 0.03 * w },
        .off = .{ 0, 0.06, 0.02 * @abs(w) },
    };
}

fn crossarms(t: f64) Pose {
    return .{
        .hl = .{ -0.10, -0.33, 0.60 },
        .hr = .{ 0.10, -0.36, 0.55 },
        .tilt = .{ -4, 0, 0 },
        .head = .{ -4, 2 * S(t * 1.3), 0 },
        .squash = 1 + 0.012 * S(t * 2),
    };
}

/// 両手で紙を差し出す。
fn offer(t: f64) Pose {
    const w = S(t * 38);
    return .{
        .tilt = .{ 16, 0, 0 },
        .head = .{ 6, 1.5 * w, 0 },
        .hl = .{ 0.13, -0.52 + 0.006 * w, 0.72 },
        .hr = .{ -0.13, -0.52 - 0.006 * w, 0.72 },
        .off = .{ 0.004 * w, 0, 0 },
    };
}

fn dogeza(t: f64) Pose {
    const k = 0.5 - 0.5 * C(@min(1, t / 0.16) * pi);
    const b = bump(t, 0.24) * 5;
    return .{
        .off = .{ 0, 0.10 * k, -0.10 * k },
        .tilt = .{ (60 + b) * k, 0, 0 },
        .head = .{ -34 * k, 0, 0 },
        .hl = .{ 0.22, -0.55 * k, 0.40 + 0.42 * k },
        .hr = .{ -0.22, -0.55 * k, 0.40 + 0.42 * k },
        .fl = .{ 0.13, 0.34 * k, 0 },
        .fr = .{ -0.13, 0.34 * k, 0 },
    };
}

fn crawl(t: f64) Pose {
    const a = S(t * 9);
    return .{
        .tilt = .{ 12, 0, 6 * a },
        .head = .{ -8, 0, 9 * a },
        .hl = .{ 0.52, -0.30 - 0.20 * a, 0.62 },
        .hr = .{ -0.52, -0.30 + 0.20 * a, 0.62 },
        .off = .{ 0, 0.04 * a, 0 },
    };
}

/// 片手を振り上げる。
fn lift(t: f64) Pose {
    const k = @min(1, t / 0.18);
    const w = S(t * 50);
    return .{ .hr = .{ -0.40, -0.16, 0.40 + 0.86 * k }, .hl = .{ 0.30, -0.42, 0.52 }, .tilt = .{ -9 * k, -5 * k, 0 }, .head = .{ -4 + w, 0, 0 } };
}

fn slam(t: f64) Pose {
    const k = @min(1, t / 0.07);
    const q = E(-t * 9) * S(t * 40);
    return .{
        .hr = .{ -0.22, -0.16 - 0.44 * k, 1.26 - 0.62 * k },
        .hl = .{ 0.30, -0.42, 0.52 },
        .tilt = .{ 18 * k + 4 * q, 0, 0 },
        .head = .{ 8 * k, 0, 0 },
    };
}

fn surf(t: f64) Pose {
    const a = S(t * 5);
    return .{
        .tilt = .{ 12, 7 * a, 52 },
        .head = .{ -6, 0, -46 },
        .hl = .{ 0.62, -0.10, 0.86 + 0.10 * a },
        .hr = .{ -0.62, 0.02, 0.80 - 0.10 * a },
        .off = .{ 0, 0, -0.07 + 0.02 * a },
        .fl = .{ 0.26, -0.06, 0 },
        .fr = .{ -0.26, 0.10, 0 },
        .squash = 0.95,
    };
}

fn lounge(t: f64) Pose {
    const b = S(t * 2.4);
    return .{
        .tilt = .{ -48, 0, 0 },
        .head = .{ 30 + 2 * b, 0, 0 },
        .hl = .{ 0.40, 0.10, 1.02 },
        .hr = .{ -0.44, -0.34, 0.66 + 0.04 * b },
        .fl = .{ 0.12, -0.66, 0.04 },
        .fr = .{ -0.12, -0.62, 0.10 + 0.03 * b },
        .squash = 1 + 0.012 * b,
    };
}

/// 大の字で飛び上がる。
fn star(t: f64) Pose {
    const j = std.math.pow(f64, bump(t + 0.12, 0.72), 0.7);
    return .{
        .off = .{ 0, 0, 0.75 * j },
        .hl = .{ 0.62, -0.05, 1.12 },
        .hr = .{ -0.62, -0.05, 1.12 },
        .fl = .{ 0.36, 0, 0.75 * j + 0.05 },
        .fr = .{ -0.36, 0, 0.75 * j + 0.05 },
        .head = .{ -10, 0, 6 * S(t * 9) },
    };
}

fn sit(t: f64) Pose {
    return .{
        .hl = .{ 0.40, -0.26, 0.50 },
        .hr = .{ -0.40, -0.26, 0.50 },
        .tilt = .{ -6, 0, 0 },
        .head = .{ 4, 3 * S(t * 1.1), 0 },
        .fl = .{ 0.12, -0.34, 0.04 },
        .fr = .{ -0.12, -0.34, 0.04 },
    };
}

/// のけぞってよける。
fn dodge(t: f64) Pose {
    const k = 1 - cube(1 - @min(1, t / 0.22));
    const a = t * 9;
    return .{
        .tilt = .{ -74 * k, 0, 0 },
        .off = .{ 0, 0.16 * k, 0.04 * k },
        .head = .{ 30 * k, 0, 0 },
        .hl = .{ 0.62, 0.05 + 0.26 * C(a), 0.80 + 0.26 * S(a) },
        .hr = .{ -0.62, 0.05 - 0.26 * C(a), 0.80 - 0.26 * S(a) },
        .fl = .{ 0.19, -0.05, 0 },
        .fr = .{ -0.19, -0.05, 0 },
    };
}

/// 腕を組んだまま、足だけ全力で走る。
fn glide(t: f64) Pose {
    var p = step(t, 24, 0.36, 0.20, 5, 0, 0.03);
    p.hl = .{ -0.10, -0.33, 0.60 };
    p.hr = .{ 0.10, -0.36, 0.55 };
    p.head = .{ -3, 0, 0 };
    p.tilt = .{ 5, 0, 0 };
    return p;
}

/// 両手を前にのばして追いかける。
fn chase(t: f64) Pose {
    var p = step(t, 18, 0.36, 0.24, 16, 0, 0.11);
    p.hl = .{ 0.24, -0.62, 0.88 + 0.07 * S(t * 18) };
    p.hr = .{ -0.24, -0.62, 0.88 - 0.07 * S(t * 18) };
    p.head = .{ -12, 0, 7 * S(t * 9) };
    return p;
}

/// 両手を上げて逃げる。
fn flee(t: f64) Pose {
    var p = step(t, 21, 0.40, 0.26, 10, 0, 0.12);
    p.hl = .{ 0.40, -0.10, 1.12 + 0.06 * S(t * 21) };
    p.hr = .{ -0.40, -0.10, 1.12 - 0.06 * S(t * 21) };
    p.head = .{ -8, 0, 9 * S(t * 10) };
    return p;
}

/// ひざに手をついて、肩で息をする。
fn tired(t: f64) Pose {
    const b = S(t * 7);
    return .{
        .tilt = .{ 36 + 3 * b, 0, 0 },
        .head = .{ -20 + 5 * b, 0, 0 },
        .hl = .{ 0.17, -0.21, 0.40 },
        .hr = .{ -0.17, -0.21, 0.40 },
        .squash = 0.97 + 0.03 * b,
    };
}

fn sing(t: f64) Pose {
    const a = S(t * 2.6);
    return .{
        .tilt = .{ -9, 6 * a, 0 },
        .head = .{ -10, 0, 8 * a },
        .hl = .{ 0.30, -0.34, 0.66 },
        .hr = .{ -0.60, -0.30, 1.00 + 0.06 * a },
        .squash = 1.04 + 0.03 * S(t * 30),
    };
}

/// そろりそろりと歩く。
fn sneak(t: f64) Pose {
    var p = step(t, 5.5, 0.17, 0.16, 12, 0, 0.05);
    p.hl = .{ 0.24, -0.34, 0.62 };
    p.hr = .{ -0.24, -0.34, 0.62 };
    p.head = .{ -4, 0, 16 * S(t * 2.7) };
    return p;
}

/// 見上げて、手でかばう。
fn cower(t: f64) Pose {
    const w = S(t * 46);
    return .{
        .tilt = .{ -8, 0, 0 },
        .head = .{ -22, 2 * w, 0 },
        .hl = .{ 0.44, -0.20, 1.10 + 0.02 * w },
        .hr = .{ -0.44, -0.20, 1.10 - 0.02 * w },
        .off = .{ 0.008 * w, 0, 0 },
        .squash = 0.96,
    };
}

fn cube(x: f64) f64 {
    return x * x * x;
}

pub const Move = *const fn (f64) Pose;
pub const moves = std.StaticStringMap(Move).initComptime(.{
    .{ "idle", idle },
    .{ "talk", talk },
    .{ "wave", wave },
    .{ "point", point },
    .{ "shock", shock },
    .{ "panic", panic },
    .{ "cheer", cheer },
    .{ "jump", jump },
    .{ "walk", walk },
    .{ "run", run },
    .{ "dance", dance },
    .{ "think", think },
    .{ "sad", sad },
    .{ "stretch", stretch },
    .{ "shiver", shiver },
    .{ "sleep", sleep },
    .{ "slap", slap },
    .{ "hug", hug },
    .{ "fly", fly },
    .{ "type", @"type" },
    .{ "typefast", typefast },
    .{ "typemad", typemad },
    .{ "shout", shout },
    .{ "bow", bow },
    .{ "blown", blown },
    .{ "crossarms", crossarms },
    .{ "offer", offer },
    .{ "dogeza", dogeza },
    .{ "crawl", crawl },
    .{ "lift", lift },
    .{ "slam", slam },
    .{ "surf", surf },
    .{ "lounge", lounge },
    .{ "star", star },
    .{ "sit", sit },
    .{ "dodge", dodge },
    .{ "glide", glide },
    .{ "chase", chase },
    .{ "flee", flee },
    .{ "tired", tired },
    .{ "sing", sing },
    .{ "sneak", sneak },
    .{ "cower", cower },
});

pub fn mix(a: Pose, b: Pose, k: f64) Pose {
    var o = b;
    inline for (comptime std.meta.fieldNames(Pose)) |n| {
        const x, const y = .{ @field(a, n), @field(b, n) };
        if (@TypeOf(x) == f64) @field(o, n) = x + (y - x) * k else for (&@field(o, n), x, y) |*q, i, j| {
            q.* = i + (j - i) * k;
        }
    }
    return o;
}

pub const Mouth = enum { flat, smile, frown, small, o, open, grin, wide };
/// 目の開き、眉の高さ、眉の角度 (+ 困り、- 怒り)、口の形
pub const Face = struct { eye: f32, up: f32, angle: f32, mouth: Mouth };
pub const faces = std.StaticStringMap(Face).initComptime(.{
    .{ "normal", Face{ .eye = 1.0, .up = 0.0, .angle = 4, .mouth = .flat } },
    .{ "happy", Face{ .eye = 1.0, .up = 0.02, .angle = 6, .mouth = .smile } },
    .{ "joy", Face{ .eye = 0.0, .up = 0.03, .angle = 8, .mouth = .grin } },
    .{ "sleepy", Face{ .eye = 0.42, .up = -0.01, .angle = 8, .mouth = .flat } },
    .{ "sleep", Face{ .eye = 0.0, .up = 0.0, .angle = 6, .mouth = .small } },
    .{ "shock", Face{ .eye = 1.25, .up = 0.06, .angle = 6, .mouth = .o } },
    .{ "angry", Face{ .eye = 0.85, .up = -0.035, .angle = -20, .mouth = .frown } },
    .{ "sad", Face{ .eye = 0.85, .up = 0.01, .angle = 24, .mouth = .frown } },
    .{ "smug", Face{ .eye = 0.55, .up = 0.02, .angle = -8, .mouth = .smile } },
    .{ "worried", Face{ .eye = 1.1, .up = 0.03, .angle = 20, .mouth = .small } },
    .{ "cold", Face{ .eye = 0.5, .up = -0.03, .angle = -14, .mouth = .frown } },
    .{ "scream", Face{ .eye = 1.35, .up = 0.07, .angle = 22, .mouth = .wide } },
});

pub fn list(comptime map: anytype) []const u8 {
    comptime var s: []const u8 = "";
    comptime {
        @setEvalBranchQuota(20000);
        for (map.keys(), 0..) |k, i| s = s ++ (if (i > 0) ", " else "") ++ k;
    }
    return s;
}
