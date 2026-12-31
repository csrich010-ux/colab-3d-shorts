//! 場所。背景と照明と空を作る。動く背景は update で動かす。
const std = @import("std");
const vec = @import("vec.zig");
const mesh = @import("mesh.zig");
const scene = @import("scene.zig");
const Rnd = @import("rnd.zig").Rnd;
const Value = @import("yaml.zig").Value;
const V = vec.V;
const Id = scene.Id;
const Paint = scene.Paint;
const Shape = scene.Shape;
const Scene = scene.Scene;
const world = scene.world;
const zero = scene.zero;
const tau = std.math.tau;

pub const Kind = enum { bossroom, beach, avenue, inbox, bedroom, office, kitchen, street, clouds, moon, studio };
const sides = [2]f32{ 1, -1 };

fn box(x: f32, y: f32, z: f32, r: f32) Shape {
    return .{ .box = .{ x, y, z, r } };
}
fn ball(a: f32, b: f32, c: f32, n: f32) Shape {
    return .{ .blob = .{ .a = a, .b = b, .c = c, .n = n } };
}
fn cyl(r: f32, h: f32, round: f32) Shape {
    return .{ .cyl = .{ .r = r, .h = h, .round = round } };
}
fn flt(i: usize) f32 {
    return @floatFromInt(i);
}
fn paint(color: []const u8, rough: f32) Paint {
    return .{ .color = color, .rough = rough };
}

/// 流れる背景。from を通って span ごとにくり返す。
const Mover = struct { id: Id, from: f32, span: f32 };

pub const Set = struct {
    s: *Scene,
    kind: Kind,
    speed: f64 = 0,
    movers: std.ArrayList(Mover) = .empty,
    earth: ?Id = null,

    pub fn init(s: *Scene, spec: Value) !Set {
        const o: Value = if (spec == .str) .none else spec;
        const name = if (spec == .str) spec.str else spec.text("name", "");
        const kind = std.meta.stringToEnum(Kind, name) orelse {
            s.trouble = try std.fmt.allocPrint(s.a, "場所「{s}」はありません (bedroom, kitchen, office, street, clouds, moon, studio, bossroom, beach, avenue, inbox)", .{name});
            return error.BadStory;
        };
        var set: Set = .{ .s = s, .kind = kind };
        switch (kind) {
            .bedroom => try set.bedroom(o),
            .office => try set.office(o),
            .bossroom => try set.bossroom(o),
            .avenue => try set.avenue(o),
            .inbox => try set.inbox(o),
            .beach => try set.beach(o),
            .kitchen => try set.kitchen(o),
            .street => try set.street(o),
            .clouds => try set.clouds(o),
            .moon => try set.moon(o),
            .studio => try set.studio(o),
        }
        return set;
    }
    fn put(x: *Set, shape: Shape, at: V, p: Paint) !void {
        _ = try x.s.add(world, shape, at, zero, p);
    }
    fn on(x: *Set, up: Id, shape: Shape, at: V, p: Paint) !void {
        _ = try x.s.add(up, shape, at, zero, p);
    }
    fn when(o: Value, default: []const u8) []const u8 {
        return o.text("time", default);
    }

    fn room(x: *Set, wall: []const u8, floor: []const u8, trim: []const u8) !void {
        try x.put(box(9, 7, 0.1, 0), .{ 0, 0, -0.05 }, paint(floor, 0.55));
        try x.put(box(9, 0.1, 5, 0), .{ 0, 1.75, 2.5 }, paint(wall, 0.9));
        try x.put(box(0.1, 7, 5, 0), .{ -3.1, 0, 2.5 }, paint(wall, 0.9));
        try x.put(box(9, 0.05, 0.16, 0.015), .{ 0, 1.69, 0.08 }, paint(trim, 0.6));
    }
    fn window(x: *Set, at: f32, z: f32, w: f32, h: f32, day: bool) !void {
        try x.put(box(w + 0.16, 0.10, h + 0.16, 0.03), .{ at, 1.69, z }, paint("white", 0.5));
        try x.put(box(w, 0.02, h, 0), .{ at, 1.635, z }, if (day) .{ .color = "#bfe6ff", .glow = 2.2 } else .{ .color = "#1b2a52", .glow = 0.6 });
        try x.put(box(0.05, 0.04, h, 0.01), .{ at, 1.62, z }, .{});
        try x.put(box(w, 0.04, 0.05, 0.01), .{ at, 1.62, z }, .{});
        for (sides) |d| for (0..4) |i| try x.put(ball(0.075, 0.06, h * 0.62, 3), .{ at + d * (w / 2 + 0.02 + flt(i) * 0.10), 1.58, z }, paint("#f7b6a0", 0.9));
    }

    fn bedroom(x: *Set, o: Value) !void {
        const s = x.s;
        const day = std.mem.eql(u8, when(o, "day"), "day");
        try x.room(if (day) "#f2d6a6" else "#5a6a9c", "#c98f5e", "white");
        try x.window(-1.25, 2.15, 1.05, 1.15, day);
        try x.put(cyl(1.5, 0.03, 0.01), .{ 0, -0.6, 0 }, paint("#e98f7a", 0.95));
        try x.put(cyl(1.2, 0.034, 0.01), .{ 0, -0.6, 0 }, paint("#f6d9b8", 0.95));
        try x.put(box(0.62, 0.05, 0.78, 0.02), .{ 1.05, 1.68, 2.15 }, .{ .color = "wood" });
        try x.put(box(0.52, 0.02, 0.68, 0), .{ 1.05, 1.65, 2.15 }, paint("#8fd6bd", 0.8));
        try x.put(ball(0.15, 0.01, 0.15, 2), .{ 1.08, 1.635, 2.24 }, .{ .color = "#f7c945" });
        try x.put(ball(0.32, 0.01, 0.17, 2), .{ 1.0, 1.637, 1.93 }, .{ .color = "#3f8f6a" });
        try x.put(box(1.5, 0.30, 0.05, 0.015), .{ 1.35, 1.56, 1.50 }, .{ .color = "wood" });
        const books = [_]struct { f32, []const u8 }{ .{ 0.32, "red" }, .{ 0.27, "blue" }, .{ 0.34, "mint" }, .{ 0.29, "yellow" }, .{ 0.31, "purple" } };
        for (books, 0..) |b, i| try x.put(box(0.075, 0.20, b[0], 0.01), .{ 1.0 + flt(i) * 0.085, 1.56, 1.525 + b[0] / 2 }, paint(b[1], 0.7));
        try s.setSky(if (day) "#cfe6ff" else "#34406e", null, if (day) 0.6 else 0.35);
        try s.area(.{ .at = .{ -2.4, -2.6, 3.8 }, .to = .{ 0, 0.3, 0.9 }, .power = if (day) 165 else 60, .color = if (day) "#fff0d2" else "#9fb4ff", .size = 1.6 });
        try s.area(.{ .at = .{ 2.6, -2.2, 2.6 }, .to = .{ 0, 0.3, 0.9 }, .power = if (day) 60 else 25, .color = "#cfe0ff", .size = 2.2 });
        try s.area(.{ .at = .{ 0.4, 1.2, 3.8 }, .to = .{ 0, 0.4, 0.9 }, .power = 40, .color = "#ffe3c0", .size = 1.0 });
    }

    fn office(x: *Set, o: Value) !void {
        const s = x.s;
        const day = std.mem.eql(u8, when(o, "day"), "day");
        try x.room(if (day) "#a9c4c6" else "#4a5878", "#6f7f92", "#e8edf0");
        try x.window(-1.3, 2.2, 1.5, 1.2, day);
        for ([_]f32{ 0.55, 1.45, 2.35 }) |at| {
            try x.put(box(0.80, 0.42, 1.9, 0.02), .{ at, 1.48, 0.95 }, paint("#8fa3ad", 0.5));
            for ([_]f32{ 0.45, 0.95, 1.45 }) |z| {
                try x.put(box(0.70, 0.02, 0.40, 0.01), .{ at, 1.265, z }, paint("#a7b8c0", 0.5));
                try x.put(box(0.16, 0.03, 0.03, 0.01), .{ at, 1.25, z }, .{ .color = "gray", .metal = 0.6, .rough = 0.3 });
            }
        }
        try x.put(box(0.95, 0.04, 0.34, 0.01), .{ 1.05, 1.66, 2.55 }, paint("#f4efe2", 0.8));
        try s.fit(world, o.text("motto", "整理整頓"), 0.84, 0.24, .{ 1.05, 1.63, 2.55 }, .{ 90, 0, 0 }, 0.004, paint("#c22a20", 0.6));
        try s.setSky(if (day) "#dbe9f5" else "#3a4670", null, if (day) 0.45 else 0.3);
        try s.area(.{ .at = .{ -1.8, -2.6, 3.8 }, .to = .{ 0, 0.2, 0.9 }, .power = if (day) 135 else 95, .color = "#fff6e8", .size = 1.6 });
        try s.area(.{ .at = .{ 2.6, -2.0, 2.8 }, .to = .{ 0, 0.2, 0.9 }, .power = if (day) 45 else 30, .color = if (day) "#ffe2c0" else "#ff9a6a", .size = 2.0 });
    }

    /// 部長室。broken: true で、壁も天井もふき飛んだあと。
    fn bossroom(x: *Set, o: Value) !void {
        const s = x.s;
        var r = Rnd.init(6);
        const broken = o.yes("broken");
        if (o.yes("fill")) try s.area(.{ .at = .{ 0.7, -4.6, 1.3 }, .to = .{ 0, 0, 1.2 }, .power = @floatCast(o.number("fill", 0)), .color = "#fff2e2", .size = 2.4 }); // 手前の低い所からの光
        try x.put(box(9, 8, 0.1, 0), .{ 0, 0, -0.05 }, paint(if (broken) "#8d8078" else "#8a6a52", 0.45));
        try x.put(box(3.6, 2.9, 0.02, 0.01), .{ 0, -0.1, 0.01 }, paint(if (broken) "#84413b" else "#9c2f2c", 0.95));
        try x.put(box(3.3, 2.6, 0.024, 0.01), .{ 0, -0.1, 0.01 }, paint(if (broken) "#96504a" else "#b8443c", 0.95));
        if (broken) {
            for (0..17) |i| { // ぎざぎざに残った壁
                const h = 0.35 + 0.95 * @abs(@sin(flt(i) * 1.9)) * r.uni(0.5, 1);
                _ = try s.add(world, box(0.56, 0.16, h, 0.02), .{ -4.2 + flt(i) * 0.52, 2.55, h / 2 }, .{ 0, r.uni(-4, 4), 0 }, paint("#d8c39c", 0.9));
            }
            for (0..12) |i| {
                const h = 0.3 + 0.8 * @abs(@sin(flt(i) * 2.3)) * r.uni(0.4, 1);
                _ = try s.add(world, box(0.16, 0.56, h, 0.02), .{ -3.1, -2.4 + flt(i) * 0.45, h / 2 }, .{ r.uni(-4, 4), 0, 0 }, paint("#d8c39c", 0.9));
            }
            for (0..46) |_| {
                const q = r.uni(0.07, 0.30);
                const a = r.uni(0, tau);
                const d = r.uni(1.75, 3.6);
                const rot = V{ r.uni(0, 90), r.uni(0, 90), r.uni(0, 90) };
                _ = try s.add(world, box(q, q * 0.8, q * 0.7, 0.02), .{ d * @cos(a), d * @sin(a) * 0.72 + 0.35, q * 0.28 }, rot, paint(r.choice([]const u8, &.{ "#b9b2a6", "#8f8a86", "#d8cfbf", "#7b4526" }), 0.9));
            }
            for (0..16) |i| { // 遠くの町
                const h = r.uni(1.4, 4.6);
                const y = 13 + r.uni(-1, 2);
                try x.put(box(1.5, 1.2, h, 0.03), .{ -11 + flt(i) * 1.5, y, h / 2 - 1.2 }, paint(r.choice([]const u8, &.{ "#a9bdf0", "#c9d6e6", "#b7c9d9", "#dbe3ee" }), 0.8));
            }
            try x.put(box(90, 90, 0.1, 0), .{ 0, 25, -0.16 }, paint("#b9c2ae", 0.95));
            for ([_][4]f32{ .{ -4.5, 16, 6.8, 1.0 }, .{ -3.3, 16, 7.0, 1.3 }, .{ -2.0, 16, 6.7, 0.9 }, .{ 3.6, 17, 8.4, 1.1 }, .{ 4.9, 17, 8.6, 1.4 }, .{ 6.2, 17, 8.3, 0.9 } }) |c| try x.put(ball(c[3] * 1.2, c[3], c[3] * 0.7, 2), .{ c[0], c[1], c[2] }, .{ .color = "#ffffff", .rough = 1, .glow = 0.3 });
            try s.setSky("#d3efff", "#4aa5f0", 0.85);
            try s.sun(.{ -4, -6, 6 }, 2.6, "#fff0d2", 6);
            try s.area(.{ .at = .{ 1.5, -4.2, 2.8 }, .to = .{ 0, 0.2, 0.9 }, .power = 70, .color = "#dfeaff", .size = 2.5 });
            return;
        }
        try x.put(box(9, 0.1, 7, 0), .{ 0, 2.6, 3.5 }, paint("#e4c795", 0.9));
        try x.put(box(0.1, 8, 7, 0), .{ -3.1, 0, 3.5 }, paint("#dcbd88", 0.9));
        try x.put(box(0.1, 8, 7, 0), .{ 3.4, 0, 3.5 }, paint("#dcbd88", 0.9));
        try x.put(box(9, 0.07, 0.85, 0.01), .{ 0, 2.53, 0.42 }, .{ .color = "#7b4526", .rough = 0.4, .coat = 0.5 });
        try x.put(box(1.75, 0.08, 0.62, 0.02), .{ 0.15, 2.52, 2.55 }, paint("#5e3820", 0.4));
        try x.put(box(1.62, 0.02, 0.49, 0), .{ 0.15, 2.47, 2.55 }, paint("#fbf5e4", 0.8));
        try s.fit(world, o.text("motto", "年中無休"), 1.40, 0.36, .{ 0.15, 2.455, 2.55 }, .{ 90, 0, 0 }, 0.004, paint("#22201f", 0.6));
        try x.put(box(1.3, 0.10, 1.4, 0.03), .{ -1.85, 2.54, 2.0 }, paint("white", 0.5));
        try x.put(box(1.16, 0.02, 1.26, 0), .{ -1.85, 2.48, 2.0 }, .{ .color = "#bfe6ff", .glow = 1.8 });
        try x.put(box(0.05, 0.04, 1.26, 0.01), .{ -1.85, 2.465, 2.0 }, .{});
        try x.put(box(1.2, 0.42, 1.45, 0.02), .{ 2.1, 2.3, 0.72 }, .{ .color = "#6b3d22", .rough = 0.35, .coat = 0.6 });
        for (0..3) |i| {
            const at = 1.72 + flt(i) * 0.38;
            try x.put(cyl(0.06, 0.05, 0.015), .{ at, 2.24, 1.45 }, .{ .color = "#5e3820" });
            try x.put(.{ .blob = .{ .a = 0.085, .b = 0.085, .c = 0.13, .taper = 0.2 } }, .{ at, 2.24, 1.62 }, .{ .color = "#f3bf3a", .metal = 0.8, .rough = 0.25 });
        }
        try s.setSky("#f3e4cc", null, 0.45);
        try s.area(.{ .at = .{ -2.2, -3.0, 4.6 }, .to = .{ 0, 0.2, 0.9 }, .power = 210, .color = "#fff0d6", .size = 1.7 });
        try s.area(.{ .at = .{ 2.8, -2.6, 3.0 }, .to = .{ 0, 0.2, 0.9 }, .power = 70, .color = "#dfe6ff", .size = 2.0 });
        try s.area(.{ .at = .{ 0.3, 1.9, 4.6 }, .to = .{ 0, 0.6, 0.9 }, .power = 45, .color = "#ffdca8", .size = 1.2 });
    }

    /// 奥へまっすぐのびる大通り。speed で手前から奥へ流れる。time: sunset / day / night。
    fn avenue(x: *Set, o: Value) !void {
        const s = x.s;
        var r = Rnd.init(11);
        x.speed = o.number("speed", 0);
        const Time = enum { sunset, day, night };
        const time = std.meta.stringToEnum(Time, when(o, "sunset")) orelse .day;
        try x.put(box(9, 120, 0.1, 0), .{ 0, 40, -0.05 }, paint("#5a5f6e", 0.85));
        for ([_]f32{ -1, 1 }) |d| {
            try x.put(box(3, 120, 0.2, 0.02), .{ d * 5.4, 40, 0.03 }, paint("#b9ae9e", 0.9));
            for (0..15) |i| {
                const h = r.uni(4, 10);
                const c = r.choice([]const u8, &.{ "#d9806b", "#e6b566", "#7fb0a4", "#8496cf", "#b886ab", "#d9c9ae" });
                const y = flt(i) * 4 - 6;
                const g = try s.empty(world, .{ d * 7.2, y, 0 }, zero);
                try x.on(g, box(3, 3.6, h, 0.04), .{ 0, 0, h / 2 }, paint(c, 0.8));
                for (0..@intFromFloat(@floor(h / 1.3))) |z| for ([_]f32{ -1, 0, 1 }) |w| {
                    const lit = r.random() < 0.55;
                    try x.on(g, box(0.06, 0.62, 0.72, 0.02), .{ -d * 1.50, w, 1.0 + flt(z) * 1.25 }, .{ .color = if (lit) "#ffd98a" else "#4e6079", .glow = if (lit and time != .day) 1.3 else 0, .rough = 0.2 });
                };
                try x.movers.append(s.a, .{ .id = g, .from = y, .span = 60 });
            }
        }
        for (0..30) |i| {
            const y = flt(i) * 2 - 6;
            const g = try s.empty(world, .{ 0, y, 0 }, zero);
            try x.on(g, box(0.16, 1.0, 0.012, 0.002), zero, paint("white", 0.8));
            try x.movers.append(s.a, .{ .id = g, .from = y, .span = 60 });
        }
        switch (time) {
            .sunset => {
                try x.put(.{ .blob = .{ .a = 5.5, .b = 1, .c = 5.5, .cuts = 20 } }, .{ 0, 110, 7 }, .{ .color = "#ffe08a", .glow = 3 });
                try s.setSky("#ff9a5c", "#5b3f8f", 0.9);
                try s.area(.{ .at = .{ 0.6, -6.5, 3.6 }, .to = .{ 0, 2, 0.8 }, .power = 520, .color = "#ffd9b8", .size = 3 });
                try s.sun(.{ 1, 6, 3 }, 2.4, "#ff9a55", 6);
            },
            .night => {
                try s.setSky("#1a2350", "#070a1c", 0.8);
                try s.area(.{ .at = .{ 0.6, -6.5, 3.6 }, .to = .{ 0, 2, 0.8 }, .power = 420, .color = "#dfe4ff", .size = 3 });
                try s.sun(.{ -3, 5, 4 }, 1.2, "#8fa8ff", 6);
            },
            .day => {
                try s.setSky("#a9defc", "#3f97ee", 0.9);
                try s.sun(.{ -3, -6, 5 }, 3.4, "#fff0d0", 6);
            },
        }
    }

    /// 段ボール箱の中。under で下から照らす。
    fn inbox(x: *Set, o: Value) !void {
        const c = paint("#a87545", 0.95);
        try x.put(box(2.5, 1.5, 0.05, 0), .{ 0, 0, -0.02 }, c);
        try x.put(box(2.5, 0.05, 2.0, 0), .{ 0, 0.72, 0.9 }, c);
        for (sides) |d| try x.put(box(0.05, 1.6, 2.0, 0), .{ d * 1.18, 0, 0.9 }, c);
        try x.put(box(0.70, 0.03, 0.20, 0.09), .{ 0, 0.69, 1.45 }, .{ .color = "#fff0c0", .glow = 5 });
        try x.put(box(0.10, 0.02, 1.9, 0), .{ 0, 0.69, 0.55 }, paint("#d9b98a", 0.5));
        try x.s.setSky("#241810", null, 0.35);
        try x.s.area(.{ .at = .{ 0, -2.6, 2.2 }, .to = .{ 0, 0, 0.8 }, .power = 34, .color = "#ffdcae", .size = 1.2 });
        try x.s.area(.{ .at = .{ 0.5, -0.9, 0.25 }, .to = .{ 0.45, 0, 1.1 }, .power = @floatCast(o.number("under", 0) + 0.01), .color = "#fff2c0", .size = 0.25 });
    }

    /// 南の島。sea: true で海の上。
    fn beach(x: *Set, o: Value) !void {
        const s = x.s;
        const sea = o.yes("sea");
        if (!sea) {
            try x.put(box(60, 9, 0.2, 0), .{ 0, -0.6, -0.1 }, paint("#f6dfae", 0.95));
            for (0..26) |i| try x.put(.{ .blob = .{ .a = 0.34, .b = 0.16, .c = 0.10, .cuts = 6 } }, .{ -7.5 + flt(i) * 0.6, 3.75 + 0.18 * @sin(flt(i) * 1.7), 0 }, paint("#ffffff", 0.9));
        }
        try x.put(box(90, if (sea) 90 else 60, 0.1, 0), .{ 0, if (sea) 20 else 34, -0.07 }, .{ .color = "#23b5cf", .rough = 0.12, .coat = 1 });
        try x.put(.{ .blob = .{ .a = 7, .b = 2, .c = 1.8, .n = 2.2, .cuts = 10 } }, .{ 9, 34, -0.1 }, paint("#4d9d6a", 0.9));
        try x.put(.{ .blob = .{ .a = 4, .b = 2, .c = 3.0, .taper = 0.4, .cuts = 10 } }, .{ 12, 35, -0.1 }, paint("#5aa878", 0.9));
        if (!sea) for ([_][4]f32{ .{ -1.75, 2.5, 3.3, 0.5 }, .{ 2.3, 2.9, 3.9, -0.7 }, .{ 3.2, 2.0, 2.9, 0.4 } }) |q| {
            const at = V{ q[0] + q[3], q[1], q[2] };
            _ = try s.tube(world, &mesh.arc(12, .{ q[0], q[1], 0 }, at, .{ -q[3] * 0.35, 0, 0 }), 0.095, paint("#a9764a", 0.9));
            for (0..9) |i| {
                const a = flt(i) * tau / 9;
                const pts = mesh.arc(7, at, at + V{ 1.15 * @cos(a), @sin(a), -0.30 + 0.10 * @sin(flt(i) * 2) }, .{ 0, 0, 0.42 });
                for (pts[1..], 0..) |p, j| _ = try s.add(world, .{ .blob = .{ .a = 0.19, .b = 0.20 * (1 - flt(j) / 6.5) + 0.03, .c = 0.025, .cuts = 5 } }, p, .{ 0, 0, a * 180 / vec.pi }, paint("#3fae5a", 0.6));
            }
            for (0..3) |i| try x.put(.{ .blob = .{ .a = 0.10, .b = 0.10, .c = 0.11, .cuts = 7 } }, at + V{ 0.13 * @cos(flt(i) * 2.1), -0.12 + 0.1 * @sin(flt(i) * 2.1), -0.14 }, paint("#7a4b30", 0.7));
        };
        for ([_][3]f32{ .{ -6, 9.5, 1.5 }, .{ -4.2, 9.9, 2.0 }, .{ -2.2, 9.4, 1.4 }, .{ 5, 12.5, 1.6 }, .{ 7, 12.9, 2.1 } }) |c| try x.put(.{ .blob = .{ .a = c[2] * 1.25, .b = c[2], .c = c[2] * 0.7, .cuts = 9 } }, .{ c[0], 36, c[1] }, .{ .color = "#ffffff", .rough = 1, .glow = 0.35 });
        try s.setSky("#c8f1ff", "#1f8ff0", 0.95);
        try s.sun(.{ -4, -6, 6 }, 3.3, "#fff0c8", 6);
        try s.area(.{ .at = .{ 1.6, -4.5, 2.2 }, .to = .{ 0, 0.2, 0.9 }, .power = 95, .color = "#fff0dc", .size = 2.5 });
    }

    fn kitchen(x: *Set, o: Value) !void {
        const s = x.s;
        try x.room("#cfe7dc", "#d9b98c", "white");
        try x.window(-1.35, 2.25, 0.9, 0.9, std.mem.eql(u8, when(o, "day"), "day"));
        try x.put(box(4.6, 0.62, 0.90, 0.02), .{ 0.6, 1.40, 0.45 }, paint("#f3efe6", 0.5));
        try x.put(box(4.7, 0.70, 0.07, 0.02), .{ 0.6, 1.38, 0.935 }, paint("wood", 0.4));
        for (0..4) |i| try x.put(box(0.04, 0.03, 0.22, 0.01), .{ -1.0 + flt(i) * 0.95, 1.08, 0.62 }, .{ .color = "gray", .metal = 0.6, .rough = 0.3 });
        try x.put(box(1.9, 0.36, 0.62, 0.02), .{ 0.9, 1.52, 2.35 }, paint("#f08a6c", 0.5));
        try x.put(.{ .cyl = .{ .r = 0.17, .h = 0.20, .top = 0.19 } }, .{ 0.75, 1.32, 0.97 }, .{ .color = "red", .rough = 0.25, .coat = 0.8 });
        try x.put(ball(0.03, 0.03, 0.03, 2), .{ 0.75, 1.32, 1.2 }, .{ .color = "black" });
        try s.setSky("#e6f2ff", null, 0.6);
        try s.area(.{ .at = .{ -2.2, -2.6, 3.7 }, .to = .{ 0, 0.2, 0.9 }, .power = 150, .color = "#fff1d6", .size = 1.7 });
        try s.area(.{ .at = .{ 2.6, -2.0, 2.6 }, .to = .{ 0, 0.2, 0.9 }, .power = 65, .color = "#d6e6ff", .size = 2.0 });
    }

    fn street(x: *Set, o: Value) !void {
        const s = x.s;
        var r = Rnd.init(4);
        x.speed = o.number("speed", 0);
        try x.put(box(60, 5, 0.1, 0), .{ 0, -0.4, -0.05 }, paint("#6d7480", 0.9));
        try x.put(box(60, 4, 0.22, 0.02), .{ 0, 3.7, 0.02 }, paint("#d9d2c4", 0.9));
        for (0..12) |i| {
            const at = flt(i) * 2.5 - 15;
            const h = r.uni(2.6, 5.2);
            const c = r.choice([]const u8, &.{ "#f2a38c", "#f6d58a", "#9fd3c0", "#a9bdf0", "#e8b7d2", "#f4ead7" });
            const g = try s.empty(world, .{ at, 4.6, 0.1 }, zero);
            try x.on(g, box(2.2, 1.6, h, 0.03), .{ 0, 0, h / 2 }, paint(c, 0.8));
            try x.on(g, box(2.35, 1.75, 0.16, 0.03), .{ 0, 0, h }, paint("#7a5a4a", 0.8));
            for (0..@intFromFloat(@floor(h / 1.05))) |k| for ([_]f32{ -0.52, 0.52 }) |d| try x.on(g, box(0.52, 0.06, 0.56, 0.02), .{ d, -0.80, 1.0 + flt(k) }, .{ .color = "#cfeaf7", .rough = 0.15, .coat = 1 });
            try x.movers.append(s.a, .{ .id = g, .from = at, .span = 30 });
        }
        for (0..15) |i| {
            const at = flt(i) * 2 - 15;
            const g = try s.empty(world, .{ at, -1.2, 0 }, zero);
            try x.on(g, box(0.9, 0.12, 0.012, 0.002), zero, paint("white", 0.8));
            try x.movers.append(s.a, .{ .id = g, .from = at, .span = 30 });
        }
        for (0..6) |i| {
            const at = flt(i) * 5 - 14;
            const g = try s.empty(world, .{ at, 2.5, 0.1 }, zero);
            try x.on(g, cyl(0.08, 0.9, 0.015), zero, paint("brown", 0.9));
            for ([_][4]f32{ .{ 0, 0, 1.3, 0.52 }, .{ 0.28, 0, 1.05, 0.36 }, .{ -0.28, 0.1, 1.1, 0.38 } }) |q| try x.on(g, ball(q[3], q[3], q[3], 2), .{ q[0], q[1], q[2] }, paint("#5fae5b", 0.9));
            try x.movers.append(s.a, .{ .id = g, .from = at, .span = 30 });
        }
        try s.setSky("#a9defc", "#3f97ee", 0.9);
        try s.sun(.{ -3, -6, 5 }, 3.4, "#fff0d0", 6);
    }

    fn clouds(x: *Set, o: Value) !void {
        const s = x.s;
        var r = Rnd.init(9);
        x.speed = o.number("speed", 1);
        for (0..20) |i| {
            const far = i % 3 != 0;
            const at = if (far) r.uni(-7, 7) else blk: {
                const d = r.choice(f32, &.{ -1, 1 });
                break :blk d * r.uni(2.2, 4.4);
            };
            const g = try s.empty(world, .{ at, if (far) r.uni(3.5, 9) else r.uni(-0.5, 2.2), 0 }, zero);
            for (0..6) |k| {
                const q = r.uni(0.32, 0.66);
                const y = r.uni(-0.2, 0.2);
                try x.on(g, ball(q * 1.15, q, q * 0.85, 2), .{ (flt(k) - 2.5) * 0.42, y, r.uni(-0.05, 0.28) }, paint("#ffffff", 1));
            }
            try x.movers.append(s.a, .{ .id = g, .from = r.uni(0, 16), .span = 16 });
        }
        try s.setSky("#8fd3ff", "#2f86ea", 1);
        try s.sun(.{ -3, -6, 4 }, 3.0, "#fff0d0", 6);
        try s.area(.{ .at = .{ 0.5, -7, 1.6 }, .to = .{ 0, 0, 1.2 }, .power = 290, .color = "#fff4e2", .size = 3 });
    }

    fn moon(x: *Set, o: Value) !void {
        const s = x.s;
        var r = Rnd.init(2);
        try x.put(.{ .blob = .{ .a = 26, .b = 26, .c = 8, .cuts = 60, .bumpy = true } }, .{ 0, 9, -8 }, paint("#cfcbd6", 0.95));
        for (0..16) |_| {
            const px, const py = .{ r.uni(-6, 6), r.uni(1.8, 9) };
            const q = r.uni(0.25, 0.8);
            try x.put(.{ .torus = .{ q, q * 0.20 } }, .{ px, py, 0.02 - 0.02 * py }, paint("#bdb8c8", 0.95));
        }
        for (0..9) |_| {
            const q = r.uni(0.06, 0.2);
            const d = r.choice(f32, &.{ -1, 1 });
            const px = d * r.uni(1.1, 3.2);
            try x.put(ball(q, q, q * 0.7, 2.4), .{ px, r.uni(-1.2, 1.6), 0.05 }, paint("#a9a4b6", 0.95));
        }
        const e = try s.empty(world, .{ 2.7, 13, 4.3 }, .{ 20, 0, 0 });
        x.earth = e;
        try x.on(e, .{ .blob = .{ .a = 1.9, .b = 1.9, .c = 1.9, .cuts = 30 } }, zero, .{ .color = "#3f86e0", .rough = 0.5, .glow = 0.25 });
        for (0..12) |i| {
            const a, const b = .{ r.uni(0, 6.28), r.uni(-1.1, 1.1) };
            const q = r.uni(0.35, 0.8);
            const n = V{ @cos(b) * @cos(a), @cos(b) * @sin(a), @sin(b) };
            const id = try s.add(e, ball(q, q * r.uni(0.6, 1), 0.09, 2), vec.scale(n, 1.87), zero, .{ .color = if (i % 3 != 0) "green" else "white", .rough = 0.8, .glow = 0.12 });
            const m = vec.M.stand(n); // 地面の向きに合わせて寝かせる
            s.node(id).turn = .{ std.math.atan2(m.r[2][1], m.r[2][2]), std.math.asin(std.math.clamp(-m.r[2][0], -1, 1)), std.math.atan2(m.r[1][0], m.r[0][0]) };
        }
        for (0..170) |_| {
            const a, const b = .{ r.uni(0.25, 2.9), r.uni(0.02, 1.3) };
            const q = r.choice(f32, &.{ 0.03, 0.04, 0.07 });
            try x.put(.{ .blob = .{ .a = q, .b = q, .c = q, .cuts = 2 } }, .{ 30 * @cos(b) * @cos(a), 30 * @cos(b) * @sin(a), 30 * @sin(b) - 1 }, .{ .color = "#ffffff", .glow = 6 });
        }
        if (std.mem.eql(u8, when(o, ""), "dawn")) { // 地平線から朝日
            try x.put(.{ .blob = .{ .a = 2.9, .b = 0.4, .c = 2.9, .cuts = 20 } }, .{ 0.2, 27, 2.2 }, .{ .color = "#ffdf80", .glow = 3.2 });
            try s.setSky("#ffb27a", "#1c2a5c", 0.8);
            try s.sun(.{ -3, 7, 3 }, 2.6, "#ffb060", 3);
            try s.area(.{ .at = .{ -1.5, -4.5, 3.0 }, .to = .{ 0, 0.2, 0.9 }, .power = 210, .color = "#ffe3bd", .size = 2.5 });
        } else try s.setSky("#070a1c", null, 1);
        try s.sun(.{ -5, -5, 5 }, 3.6, "#fff6e6", 2);
        try s.area(.{ .at = .{ 1.6, -4.5, 2.6 }, .to = .{ 0, 0.2, 0.9 }, .power = 150, .color = "#c9d6ff", .size = 2.5 });
        try s.area(.{ .at = .{ -1.0, 3.0, 3.5 }, .to = .{ 0, 0.2, 1.0 }, .power = 60, .color = "#a9c4ff", .size = 1.5 });
    }

    /// 1色の背景。
    fn studio(x: *Set, o: Value) !void {
        const c = o.text("color", "#ffd36b");
        try x.put(box(40, 40, 0.1, 0), .{ 0, 0, -0.05 }, paint(c, 0.9));
        try x.put(box(40, 0.1, 20, 0), .{ 0, 5, 8 }, paint(c, 0.9));
        try x.s.setSky(c, null, 0.8);
        try x.s.area(.{ .at = .{ -2.4, -3.0, 4.0 }, .to = .{ 0, 0, 0.9 }, .power = 260, .color = "#fff4e0", .size = 1.6 });
        try x.s.area(.{ .at = .{ 2.8, -2.0, 2.6 }, .to = .{ 0, 0, 0.9 }, .power = 70, .color = "#dfe8ff", .size = 2.0 });
    }

    pub fn update(x: *Set, t: f64) void {
        for (x.movers.items) |m| {
            const n = x.s.node(m.id);
            const from: f64 = m.from;
            const go = x.speed * t;
            switch (x.kind) {
                .avenue => n.at[1] = @floatCast(@mod(from + 6 + go, m.span) - 6),
                .street => n.at[0] = @floatCast(@mod(from - go + m.span / 2, m.span) - m.span / 2),
                .clouds => n.at[2] = @floatCast(@mod(from - go, m.span) - 7),
                else => {},
            }
        }
        if (x.earth) |e| x.s.node(e).turn[2] = @floatCast(@mod(t * 0.08, tau));
    }
};
