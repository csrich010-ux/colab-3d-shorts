//! 登場人物。大きな頭、小さな体、ぐにゃっと曲がる腕。
const std = @import("std");
const vec = @import("vec.zig");
const scene = @import("scene.zig");
const mesh = @import("mesh.zig");
const moves = @import("moves.zig");
const Value = @import("yaml.zig").Value;
const V = vec.V;
const Id = scene.Id;
const Scene = scene.Scene;
const Paint = scene.Paint;
const zero = scene.zero;

const hip = 0.30;
const neck = 0.80;
const skull = V{ 0.42, 0.37, 0.36 };
const skull_n = 2.7;
const sides = [2]f32{ 1, -1 }; // 左と右

/// 顔のこの場所が、どれだけ前に出ているか。
fn faceY(x: f32, z: f32) f32 {
    const k = 1 - std.math.pow(f32, @abs(x / skull[0]), skull_n) - std.math.pow(f32, @abs(z / skull[2]), skull_n);
    return -skull[1] * std.math.pow(f32, @max(k, 0), 1.0 / skull_n);
}
/// 胴のこの場所が、どれだけ前に出ているか。
fn front(x: f32, z: f32) f32 {
    const k = 1 - std.math.pow(f32, @abs(x / 0.255), 2.5) - std.math.pow(f32, @abs((z - 0.55) / 0.27), 2.5);
    return -0.20 * std.math.pow(f32, @max(0, k), 0.4);
}
fn f32v(p: [3]f64) V {
    return .{ @floatCast(p[0]), @floatCast(p[1]), @floatCast(p[2]) };
}
fn degv(p: [3]f64) V {
    return vec.scale(f32v(p), vec.pi / 180.0);
}

const Limb = struct { side: f32, hand: Id, arm: *scene.Bend, leg: *scene.Bend, foot: Id };
const Eye = struct { ball: Id, lid: Id, glints: [2]Id };

pub const Character = struct {
    s: *Scene,
    root: Id,
    body: Id = 0,
    head: Id = 0,
    skull: Id = 0,
    eyes: [2]Eye = undefined,
    brows: [2]Id = undefined,
    mouths: std.EnumArray(moves.Mouth, Id) = .initFill(0),
    lips: std.EnumArray(moves.Mouth, [3]?Id) = .initFill(.{ null, null, null }),
    limbs: [2]Limb = undefined,
    blink: f64, // まばたきのずれ
    late: f64, // 大勢がばらばらに動くように、時間をずらす
    move: moves.Move,
    since: f64 = 0,
    last: ?moves.Pose = null,
    flat: f64 = 1,
    flat_from: f64 = 1,
    flat_t: f64 = -9,
    size: f32,

    pub fn init(s: *Scene, name: []const u8, spec: Value, root: Id) !Character {
        var sum: u32 = 0;
        var it = (try std.unicode.Utf8View.init(name)).iterator();
        while (it.nextCodepoint()) |c| sum +%= c;
        var c: Character = .{ .s = s, .root = root, .late = spec.number("late", 0), .blink = @as(f64, @floatFromInt(sum % 17)) / 10, .move = moves.moves.get("idle").?, .size = s.node(root).size[0] };
        const skin: Paint = .{ .color = spec.text("skin", "skin"), .rough = 0.5, .coat = 0.15 };
        const main: Paint = .{ .color = spec.text("color", "sky"), .rough = 0.75 };
        const pants: Paint = .{ .color = spec.text("pants", spec.text("color", "navy")), .rough = 0.75 };
        const shoe: Paint = .{ .color = spec.text("shoes", "white"), .rough = 0.5 };
        const ink: Paint = .{ .color = "black", .rough = 0.12, .coat = 1 };
        const iris: Paint = if (spec.yes("eyes")) .{ .color = spec.text("eyes", "black"), .rough = 0.3, .glow = 1.3 } else ink;
        const white: Paint = .{ .rough = 0.3, .glow = 1.2 };

        c.body = try s.empty(root, .{ 0, 0, hip }, zero);
        const z: f32 = -hip;
        _ = try s.add(c.body, .{ .blob = .{ .a = 0.255, .b = 0.20, .c = 0.27, .n = 2.5, .taper = 0.16 } }, .{ 0, 0, z + 0.55 }, zero, main);
        _ = try s.add(c.body, .{ .blob = .{ .a = 0.235, .b = 0.19, .c = 0.13, .n = 2.4 } }, .{ 0, 0, z + 0.36 }, zero, pants);
        try c.outfit(spec, z);

        c.head = try s.empty(c.body, .{ 0, 0, z + neck }, zero);
        const h = try s.empty(c.head, .{ 0, 0, 0.32 }, zero);
        c.skull = h;
        _ = try s.add(h, .{ .blob = .{ .a = skull[0], .b = skull[1], .c = skull[2], .n = skull_n, .taper = 0.03, .cuts = 18 } }, zero, zero, skin);
        for (sides) |d| {
            _ = try s.add(h, .{ .blob = .{ .a = 0.045, .b = 0.075, .c = 0.09 } }, .{ d * 0.425, 0.02, -0.03 }, zero, skin);
            _ = try s.add(h, .{ .blob = .{ .a = 0.062, .b = 0.012, .c = 0.036 } }, .{ d * 0.245, faceY(0.245, -0.105) - 0.001, -0.105 }, .{ 0, 0, d * 24 }, .{ .color = "#f28f85", .rough = 0.7 });
        }
        _ = try s.add(h, .{ .blob = .{ .a = 0.026, .b = 0.022, .c = 0.020 } }, .{ 0, faceY(0, -0.045) - 0.008, -0.045 }, zero, skin);
        const hair_paint: Paint = .{ .color = spec.text("hair_color", "brown"), .rough = 0.6 };
        for (sides, 0..) |d, i| {
            const e = try s.empty(h, .{ d * 0.145, faceY(0.145, 0.02) + 0.004, 0.02 }, .{ 0, 0, d * 9 });
            const ball = try s.add(e, .{ .blob = .{ .a = 0.046, .b = 0.022, .c = 0.066 } }, zero, zero, iris);
            c.eyes[i] = .{ .ball = ball, .lid = 0, .glints = .{
                try s.add(ball, .{ .blob = .{ .a = 0.0145, .b = 0.006, .c = 0.0145 } }, .{ 0.014, -0.0205, 0.024 }, zero, white),
                try s.add(ball, .{ .blob = .{ .a = 0.0075, .b = 0.006, .c = 0.0075 } }, .{ -0.014, -0.0205, -0.022 }, zero, white),
            } };
            c.eyes[i].lid = try s.tube(e, &mesh.arc(12, .{ -0.055, 0, 0.004 }, .{ 0.055, 0, 0.004 }, .{ 0, -0.004, -0.024 }), 0.0085, ink);
            c.brows[i] = try s.empty(h, .{ d * 0.15, faceY(0.15, 0.135) - 0.006, 0.135 }, .{ 0, 0, d * 9 });
            _ = try s.tube(c.brows[i], &mesh.arc(12, .{ -0.055, 0, 0 }, .{ 0.055, 0, 0 }, .{ 0, 0.002, 0.014 }), 0.0125, hair_paint);
        }
        try c.mouthShapes(ink);
        try c.hair(spec);
        try c.extras(spec);

        for (sides, 0..) |d, i| {
            const hand = try s.empty(c.body, zero, zero);
            _ = try s.add(hand, .{ .blob = .{ .a = 0.078, .b = 0.066, .c = 0.078 } }, zero, zero, skin);
            _ = try s.add(hand, .{ .blob = .{ .a = 0.028, .b = 0.045, .c = 0.028 } }, .{ -d * 0.045, -0.055, 0.035 }, zero, skin);
            const arm = try s.bend(c.body, 0.066, main);
            const leg = try s.bend(root, 0.080, pants);
            const foot = try s.empty(root, zero, zero);
            _ = try s.add(foot, .{ .blob = .{ .a = 0.095, .b = 0.145, .c = 0.070, .n = 2.5 } }, .{ 0, -0.045, 0.068 }, zero, shoe);
            c.limbs[i] = .{ .side = d, .hand = hand, .arm = arm, .leg = leg, .foot = foot };
        }
        c.apply(c.move(0), moves.faces.get("normal").?, false, false, 0, 0);
        return c;
    }

    fn outfit(c: *Character, spec: Value, z: f32) !void {
        const s = c.s;
        const kind = spec.text("outfit", "tshirt");
        const trim: Paint = .{ .color = spec.text("trim", "white"), .rough = 0.7 };
        const is = struct {
            fn is(a: []const u8, b: []const u8) bool {
                return std.mem.eql(u8, a, b);
            }
        }.is;
        if (is(kind, "pajamas") or is(kind, "shirt")) {
            for ([_]f32{ 0.48, 0.57, 0.66 }) |q| _ = try s.add(c.body, .{ .blob = .{ .a = 0.017, .b = 0.010, .c = 0.017 } }, .{ 0, front(0, q) - 0.002, z + q }, zero, trim);
            for (sides) |d| _ = try s.add(c.body, .{ .blob = .{ .a = 0.085, .b = 0.035, .c = 0.040, .n = 2.4 } }, .{ d * 0.075, -0.125, z + 0.785 }, .{ -18, d * 26, d * 24 }, trim);
        } else if (is(kind, "suit")) {
            _ = try s.add(c.body, .{ .blob = .{ .a = 0.085, .b = 0.03, .c = 0.15, .n = 2.2 } }, .{ 0, -0.165, z + 0.67 }, zero, .{ .rough = 0.7 });
            _ = try s.add(c.body, .{ .blob = .{ .a = 0.030, .b = 0.014, .c = 0.12, .taper = -0.35 } }, .{ 0, -0.205, z + 0.62 }, .{ 4, 0, 0 }, trim);
        } else if (is(kind, "hoodie")) {
            _ = try s.add(c.body, .{ .blob = .{ .a = 0.13, .b = 0.025, .c = 0.065, .n = 3 } }, .{ 0, front(0, 0.45) - 0.004, z + 0.45 }, zero, trim);
            _ = try s.add(c.body, .{ .torus = .{ 0.17, 0.055 } }, .{ 0, 0.05, z + 0.79 }, .{ 12, 0, 0 }, .{ .color = spec.text("color", "sky"), .rough = 0.75 });
        } else if (is(kind, "apron")) {
            _ = try s.add(c.body, .{ .blob = .{ .a = 0.19, .b = 0.03, .c = 0.22, .n = 3 } }, .{ 0, -0.183, z + 0.50 }, zero, trim);
        } else if (is(kind, "tshirt")) {
            _ = try s.add(c.body, .{ .blob = .{ .a = 0.07, .b = 0.012, .c = 0.07 } }, .{ 0, front(0, 0.60) - 0.001, z + 0.60 }, zero, trim);
        }
    }

    fn mouthShapes(c: *Character, ink: Paint) !void {
        const s = c.s;
        const red: Paint = .{ .color = "#7d2430", .rough = 0.5 };
        const tongue: Paint = .{ .color = "#ee7f7a", .rough = 0.5 };
        for (std.enums.values(moves.Mouth)) |k| {
            const g = try s.empty(c.skull, .{ 0, faceY(0, -0.16) - 0.004, -0.155 }, .{ -9, 0, 0 });
            c.mouths.set(k, g);
            var o: [3]?Id = .{ null, null, null };
            switch (k) {
                .flat => o[0] = try s.tube(g, &mesh.arc(12, .{ -0.045, 0.004, 0 }, .{ 0.045, 0.004, 0 }, .{ 0, -0.004, -0.006 }), 0.0085, ink),
                .smile => o[0] = try s.tube(g, &mesh.arc(12, .{ -0.075, 0.012, 0.016 }, .{ 0.075, 0.012, 0.016 }, .{ 0, -0.012, -0.042 }), 0.0090, ink),
                .frown => o[0] = try s.tube(g, &mesh.arc(12, .{ -0.060, 0.008, -0.022 }, .{ 0.060, 0.008, -0.022 }, .{ 0, -0.008, 0.034 }), 0.0090, ink),
                .small => o[0] = try s.tube(g, &mesh.arc(12, .{ -0.022, 0, 0 }, .{ 0.022, 0, 0 }, .{ 0, -0.002, -0.010 }), 0.0085, ink),
                .o => o[0] = try s.add(g, .{ .blob = .{ .a = 0.040, .b = 0.016, .c = 0.055 } }, zero, zero, red),
                .open, .grin, .wide => {
                    const w: f32, const d: f32 = switch (k) {
                        .open => .{ 0.062, 0.050 },
                        .grin => .{ 0.092, 0.066 },
                        else => .{ 0.105, 0.125 },
                    };
                    o[0] = try s.add(g, .{ .blob = .{ .a = w, .b = 0.018, .c = d, .n = 2.2, .keep = .{ .below = 0.012 } } }, .{ 0, 0, 0.016 }, zero, red);
                    o[1] = try s.add(g, .{ .blob = .{ .a = w * 0.97, .b = 0.016, .c = 0.006 } }, .{ 0, -0.001, 0.027 }, zero, .{ .rough = 0.4 });
                    o[2] = try s.add(g, .{ .blob = .{ .a = w * 0.55, .b = 0.008, .c = d * 0.32 } }, .{ 0, -0.014, 0.016 - d * 0.62 }, zero, tongue);
                },
            }
            c.lips.set(k, o);
        }
    }

    fn hair(c: *Character, spec: Value) !void {
        const s = c.s;
        const h = c.skull;
        const Style = enum { none, bowl, short, spiky, bob, bun, long, bald };
        const style = std.meta.stringToEnum(Style, spec.text("hair", "short")) orelse {
            s.trouble = try std.fmt.allocPrint(s.a, "髪型「{s}」はありません (bowl, short, spiky, bob, bun, long, bald, none)", .{spec.text("hair", "")});
            return error.BadStory;
        };
        if (style == .none) return;
        const m: Paint = .{ .color = spec.text("hair_color", "brown"), .rough = 0.42, .coat = 0.25, .glow = @floatCast(spec.number("hair_glow", 0)) };
        const q = skull + vec.all(0.030);
        const line: [3]f32 = switch (style) { // おでこ、横、後ろの長さ
            .bowl => .{ 0.15, 0.03, -0.10 },
            .short => .{ 0.20, 0.06, -0.14 },
            .spiky => .{ 0.20, 0.07, -0.14 },
            .bob => .{ 0.16, -0.22, -0.26 },
            .bun => .{ 0.19, 0.05, -0.12 },
            .long => .{ 0.17, -0.24, -0.34 },
            else => .{ 0.18, 0.05, -0.14 },
        };
        _ = try s.add(h, .{ .blob = .{
            .a = q[0],
            .b = q[1],
            .c = q[2],
            .n = skull_n,
            .taper = 0.02,
            .cuts = 34,
            .thick = 0.045,
            .offset = -0.4,
            .soften = 5,
            .keep = if (style == .bald) .{ .bald = 0 } else .{ .hair = .{ .b = q[1], .fringe = line[0], .side = line[1], .back = line[2] } },
        } }, .{ 0, 0.004, 0.006 }, zero, m);
        const Tuft = struct {
            fn add(x: *Scene, up: Id, p: Paint, at: V, rot: V, r: f32, d: f32) !void {
                _ = try x.add(up, .{ .blob = .{ .a = r, .b = r * 0.7, .c = d, .n = 1.8, .taper = 0.75 } }, at, rot, p);
            }
        };
        switch (style) {
            .bald => for (0..5) |i| {
                const y = -0.10 + @as(f32, @floatFromInt(i)) * 0.045;
                _ = try s.tube(h, &mesh.arc(12, .{ -0.30, y, 0.27 }, .{ 0.30, y, 0.27 }, .{ 0, 0, 0.105 }), 0.007, m);
            },
            .short => {
                for ([_]f32{ -0.20, -0.05, 0.11, 0.24 }, 0..) |x, i| try Tuft.add(s, h, m, .{ x, -0.30, 0.31 }, .{ 62, 0, -14 + 9 * @as(f32, @floatFromInt(i)) }, 0.085, 0.13);
                try Tuft.add(s, h, m, .{ 0.03, 0.06, 0.41 }, .{ -24, 18, 0 }, 0.05, 0.10);
            },
            .spiky => {
                for (0..9) |i| {
                    const a = vec.rad(@as(f32, @floatFromInt(i)) * 40);
                    try Tuft.add(s, h, m, .{ 0.24 * @sin(a), 0.20 * -@cos(a), 0.36 }, .{ 34 * @cos(a), 34 * @sin(a), 0 }, 0.095, 0.17);
                }
                try Tuft.add(s, h, m, .{ 0, 0.02, 0.42 }, zero, 0.10, 0.18);
            },
            .bowl => try Tuft.add(s, h, m, .{ 0.02, 0.04, 0.40 }, .{ -10, 14, 0 }, 0.035, 0.085),
            .bun => {
                _ = try s.add(h, .{ .blob = .{ .a = 0.15, .b = 0.14, .c = 0.13 } }, .{ 0, 0.07, 0.47 }, zero, m);
                _ = try s.add(h, .{ .torus = .{ 0.085, 0.022 } }, .{ 0, 0.055, 0.385 }, zero, .{ .color = spec.text("color", "red"), .rough = 0.6 });
            },
            .long => _ = try s.add(h, .{ .blob = .{ .a = 0.36, .b = 0.13, .c = 0.36, .n = 2.6 } }, .{ 0, 0.27, -0.22 }, zero, m),
            else => {},
        }
    }

    fn extras(c: *Character, spec: Value) !void {
        const s = c.s;
        const h = c.skull;
        const Wear = enum { glasses, sunglasses, lei, earplugs, mustache, nightcap, headphones, helmet, cap };
        for (try Value.listed(spec.get("wear"), s.a)) |w| {
            const kind = if (w == .str) std.meta.stringToEnum(Wear, w.str) else null;
            switch (kind orelse {
                s.trouble = try std.fmt.allocPrint(s.a, "wear の「{s}」はありません (glasses, sunglasses, headphones, cap, nightcap, helmet, mustache, earplugs, lei)", .{try w.show(s.a)});
                return error.BadStory;
            }) {
                .glasses => {
                    const m: Paint = .{ .color = "black", .rough = 0.3 };
                    for (sides) |d| {
                        _ = try s.add(h, .{ .torus = .{ 0.092, 0.010 } }, .{ d * 0.145, faceY(0.145, 0.02) - 0.045, 0.015 }, .{ 90, 0, d * 9 }, m);
                        _ = try s.tube(h, &.{ .{ d * 0.235, -0.36, 0.02 }, .{ d * 0.40, -0.18, 0.02 }, .{ d * 0.43, 0, 0.02 } }, 0.009, m);
                    }
                    _ = try s.tube(h, &mesh.arc(12, .{ -0.055, -0.425, 0.02 }, .{ 0.055, -0.425, 0.02 }, .{ 0, -0.01, 0.012 }), 0.009, m);
                },
                .sunglasses => {
                    const m: Paint = .{ .color = "#15151b", .rough = 0.12, .coat = 1 };
                    for (sides) |d| {
                        _ = try s.add(h, .{ .blob = .{ .a = 0.118, .b = 0.022, .c = 0.082, .n = 3 } }, .{ d * 0.145, faceY(0.145, 0.02) - 0.040, 0.015 }, .{ 0, 0, d * 9 }, m);
                        _ = try s.tube(h, &.{ .{ d * 0.245, -0.355, 0.03 }, .{ d * 0.40, -0.18, 0.03 }, .{ d * 0.43, 0, 0.03 } }, 0.011, m);
                    }
                    _ = try s.tube(h, &mesh.arc(12, .{ -0.055, -0.425, 0.035 }, .{ 0.055, -0.425, 0.035 }, .{ 0, -0.01, 0.012 }), 0.012, m);
                },
                .lei => for (0..15) |i| {
                    const a = @as(f32, @floatFromInt(i)) / 15 * std.math.tau;
                    _ = try s.add(c.body, .{ .blob = .{ .a = 0.052, .b = 0.052, .c = 0.040 } }, .{ 0.245 * @sin(a), 0.02 - 0.225 * @cos(a), 0.80 - hip - 0.085 * (1 + @cos(a)) }, zero, .{ .color = ([4][]const u8{ "pink", "yellow", "#ffffff", "orange" })[i % 4], .rough = 0.7 });
                },
                .earplugs => for (sides) |d| {
                    _ = try s.add(h, .{ .blob = .{ .a = 0.055, .b = 0.04, .c = 0.04 } }, .{ d * 0.475, -0.02, -0.02 }, zero, .{ .color = "yellow", .rough = 0.6 });
                },
                .mustache => for (sides) |d| {
                    _ = try s.add(h, .{ .blob = .{ .a = 0.075, .b = 0.026, .c = 0.030 } }, .{ d * 0.058, faceY(0.06, -0.10) - 0.012, -0.098 }, .{ 0, d * 16, d * 6 }, .{ .color = spec.text("hair_color", "brown"), .rough = 0.6 });
                },
                .nightcap => {
                    const m: Paint = .{ .color = spec.text("color", "sky"), .rough = 0.8 };
                    _ = try s.add(h, .{ .torus = .{ 0.345, 0.058 } }, .{ 0, 0.02, 0.235 }, .{ -6, 0, 0 }, .{ .rough = 0.9 });
                    const pts = mesh.arc(12, .{ 0, 0.02, 0.24 }, .{ 0.50, 0.10, 0.16 }, .{ 0.02, 0, 0.42 });
                    for (pts[0..11], 0..) |p, i| {
                        const r = 0.335 * std.math.pow(f32, 1 - @as(f32, @floatFromInt(i)) / 11, 0.75) + 0.03;
                        _ = try s.add(h, .{ .blob = .{ .a = r, .b = r, .c = r * 0.8 + 0.03 } }, p, zero, m);
                    }
                    _ = try s.add(h, .{ .blob = .{ .a = 0.07, .b = 0.07, .c = 0.07 } }, pts[11], zero, .{ .rough = 0.9 });
                },
                .headphones => {
                    const m: Paint = .{ .color = "red", .rough = 0.35, .coat = 0.6 };
                    _ = try s.tube(h, &mesh.arc(20, .{ -0.46, 0.02, 0 }, .{ 0.46, 0.02, 0 }, .{ 0, 0, 0.60 }), 0.026, m);
                    for (sides) |d| _ = try s.add(h, .{ .blob = .{ .a = 0.06, .b = 0.12, .c = 0.13, .n = 2.6 } }, .{ d * 0.465, 0.02, -0.02 }, zero, m);
                },
                .helmet => {
                    const g = try s.add(h, .{ .blob = .{ .a = 0.60, .b = 0.56, .c = 0.55, .n = 2.2, .cuts = 24 } }, .{ 0, 0, 0.02 }, zero, .{ .color = "#bfe4ff", .glass = true });
                    s.node(g).shadow = false;
                    _ = try s.add(h, .{ .torus = .{ 0.30, 0.05 } }, .{ 0, 0, -0.36 }, zero, .{ .color = "gray", .rough = 0.3, .metal = 0.8 });
                },
                .cap => {
                    const m: Paint = .{ .color = spec.text("trim", "red"), .rough = 0.7 };
                    _ = try s.add(h, .{ .blob = .{ .a = 0.46, .b = 0.41, .c = 0.40, .n = skull_n, .keep = .{ .above = 0.13 } } }, .{ 0, 0, 0.02 }, zero, m);
                    _ = try s.add(h, .{ .blob = .{ .a = 0.30, .b = 0.24, .c = 0.022, .n = 2.2 } }, .{ 0, -0.42, 0.155 }, .{ 6, 0, 0 }, m);
                },
            }
        }
    }

    fn poseAt(c: *const Character, t: f64) moves.Pose {
        const p = c.move(@max(0, t - c.since) + c.late);
        if (c.last) |l| if (t - c.since < 0.16) {
            const k = 1 - @max(0, (t - c.since) / 0.16);
            return moves.mix(l, p, 1 - k * k);
        };
        return p;
    }
    pub fn act(c: *Character, move: moves.Move, t: f64) void {
        if (move == c.move) return;
        c.last = c.poseAt(t);
        c.move = move;
        c.since = t;
    }
    /// 縦につぶす。1でもとに戻る。
    pub fn press(c: *Character, flat: f64, t: f64) void {
        c.flat_from = c.flatNow(t);
        c.flat = flat;
        c.flat_t = t;
    }
    fn flatNow(c: *const Character, t: f64) f64 {
        const a = @max(0, t - c.flat_t);
        return @max(0.06, c.flat + (c.flat_from - c.flat) * @exp(-a * 16) * @cos(a * 26));
    }
    pub fn update(c: *Character, t: f64, name: []const u8, mouth: f32) void {
        const q: f32 = @floatCast(c.flatNow(t));
        const w = c.size * std.math.pow(f32, q, -0.34);
        c.s.node(c.root).size = .{ w, w, c.size * q };
        const eq = std.mem.eql;
        c.apply(c.poseAt(t), moves.faces.get(name) orelse moves.faces.get("normal").?, eq(u8, name, "joy"), eq(u8, name, "shock") or eq(u8, name, "angry"), mouth, t);
    }

    fn apply(c: *Character, p: moves.Pose, face: moves.Face, joy: bool, stare: bool, mouth: f32, t: f64) void {
        const q: f32 = @floatCast(p.squash);
        const b = c.s.node(c.body);
        b.at = f32v(p.off) + V{ 0, 0, hip };
        b.turn = degv(p.tilt);
        b.size = .{ 1 / @sqrt(q), 1 / @sqrt(q), q };
        c.s.node(c.head).turn = degv(p.head);
        const m = vec.M.place(b.at, b.turn, b.size);
        for (&c.limbs, 0..) |*l, i| {
            const d = l.side;
            const sh = V{ d * 0.215, 0, 0.70 - hip };
            const to = f32v(if (i == 0) p.hl else p.hr) - V{ 0, 0, hip };
            c.s.node(l.hand).at = to;
            const r = vec.len(to - sh);
            const slack = @sqrt(@max(0, 0.50 * 0.50 - r * r));
            l.arm.pts = mesh.arc(12, sh, to, .{ d * 0.42 * slack, 0.16 * slack, -0.10 * slack });
            const ft = f32v(if (i == 0) p.fl else p.fr);
            c.s.node(l.foot).at = ft;
            l.leg.pts = mesh.arc(12, m.point(.{ d * 0.115, 0, 0.35 - hip }), ft + V{ 0, 0, 0.09 }, .{ 0, -0.05, 0 });
        }
        var eye = face.eye;
        if (eye > 0.3 and !stare and @mod(t + c.blink, 3.1) < 0.11) eye = 0;
        for (c.eyes) |e| {
            c.s.node(e.ball).hidden = eye < 0.2;
            for (e.glints) |g| c.s.node(g).hidden = eye < 0.35;
            c.s.node(e.ball).size = .{ 1, 1, @max(eye, 0.05) };
            c.s.node(e.lid).hidden = eye >= 0.2;
            c.s.node(e.lid).size = .{ 1, 1, if (joy) -1 else 1 };
        }
        for (c.brows, sides) |n, d| {
            c.s.node(n).at[2] = 0.135 + face.up;
            c.s.node(n).turn[1] = vec.rad(d * face.angle);
        }
        const talking = mouth > 0.06;
        const show = if (talking and face.mouth != .grin and face.mouth != .wide) .open else face.mouth;
        for (std.enums.values(moves.Mouth)) |k| {
            for (c.lips.get(k)) |x| if (x) |n| {
                c.s.node(n).hidden = k != show;
            };
            const w = 0.35 + 0.85 * @min(1, mouth);
            c.s.node(c.mouths.get(k)).size = if (talking) .{ 1.12 - 0.22 * w, 1, w } else .{ 1, 1, 1 };
        }
    }
};
