//! 小物。Kind の名前がそのまま台本で使える種類の名前になる。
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
const zero = scene.zero;
const tau = std.math.tau;

pub const Kind = enum {
    bubble,
    locker,
    shards,
    torch,
    hanko,
    bossdesk,
    chair,
    letter,
    confetti,
    blast,
    surfboard,
    wave,
    lounger,
    parasol,
    cocktail,
    floatring,
    twinkle,
    workdesk,
    papers,
    paperstorm,
    rings,
    alarm,
    propeller,
    bed,
    rocketbed,
    balloonbed,
    desk,
    table,
    laptop,
    phone,
    rocket,
    parcel,
    plant,
    lamp,
    mug,
    cup,
    sign,
    flag,
    star,
    car,
};
pub const Move = enum { still, ring, hop, float, drift, shake, fly, arrive, spin, pop, squash, gone, fall, rise, launch, away, storm, burst, rain, pulse, party, open };

const gray: Paint = .{ .color = "gray", .rough = 0.3, .metal = 0.8 };
const sides = [2]f32{ 1, -1 };

fn box(x: f32, y: f32, z: f32, r: f32) Shape {
    return .{ .box = .{ x, y, z, r } };
}
fn cyl(r: f32, h: f32) Shape {
    return .{ .cyl = .{ .r = r, .h = h } };
}
fn cone(r: f32, h: f32, top: f32) Shape {
    return .{ .cyl = .{ .r = r, .h = h, .top = top } };
}
fn ball(a: f32, b: f32, c: f32, n: f32) Shape {
    return .{ .blob = .{ .a = a, .b = b, .c = c, .n = n } };
}
fn flt(i: usize) f32 {
    return @floatFromInt(i);
}
fn sinf(x: f64) f32 {
    return @floatCast(@sin(x));
}
fn cosf(x: f64) f32 {
    return @floatCast(@cos(x));
}

/// ばらばらに動く部品と、その乱数。
const Bit = struct { id: Id, r: [3]f64 };

pub const Prop = struct {
    s: *scene.Scene,
    kind: Kind,
    root: Id,
    g: Id,
    spec: Value,
    color: ?[]const u8,
    text: []const u8,
    move: Move = .still,
    since: f64 = 0,
    lit: bool = false,
    flames: std.ArrayList(Id) = .empty,
    sheets: std.ArrayList(Bit) = .empty,
    chunks: std.ArrayList(Bit) = .empty,
    puffs: std.ArrayList(Bit) = .empty,
    waves: std.ArrayList(Id) = .empty,
    foam: std.ArrayList(struct { id: Id, at: V }) = .empty,
    rotor: ?Id = null,
    door: ?Id = null,

    pub fn init(s: *scene.Scene, kind: Kind, root: Id, spec: Value) !Prop {
        var p: Prop = .{
            .s = s,
            .kind = kind,
            .root = root,
            .spec = spec,
            .g = try s.empty(root, zero, zero),
            .color = if (spec.get("color")) |c| (if (c == .str) c.str else null) else null,
            .text = if (spec.get("text")) |t| try t.show(s.a) else "",
        };
        try p.build(kind);
        return p;
    }

    /// 台本で色を決められるところ。
    fn own(p: *const Prop, base: Paint) Paint {
        var o = base;
        if (p.color) |c| o.color = c;
        return o;
    }
    fn add(p: *Prop, shape: Shape, at: V, m: Paint) !void {
        _ = try p.s.add(p.g, shape, at, zero, m);
    }
    fn turn(p: *Prop, shape: Shape, at: V, rot: V, m: Paint) !void {
        _ = try p.s.add(p.g, shape, at, rot, m);
    }
    fn level(p: *const Prop, name: []const u8, default: f64) usize {
        return @intFromFloat(std.math.clamp(p.spec.number(name, default), 0, 3000));
    }
    fn bit(p: *Prop, to: *std.ArrayList(Bit), shape: Shape, m: Paint, r: *Rnd) !void {
        const id = try p.s.add(p.g, shape, zero, zero, m);
        try to.append(p.s.a, .{ .id = id, .r = .{ r.random(), r.random(), r.random() } });
    }
    fn flame(p: *Prop, r: f32, flat: f32, h: f32, lift: f32, at: V, color: []const u8, glow: f32) !void {
        const id = try p.s.add(p.g, .{ .blob = .{ .a = r, .b = r * flat, .c = h, .n = 1.6, .lift = lift } }, at, zero, .{ .color = color, .rough = 0.6, .glow = glow });
        try p.flames.append(p.s.a, id);
    }
    fn jet(p: *Prop, r: [2]f32, h: [2]f32, drop: f32, at: V) !void {
        try p.flame(r[0], 1, h[0], -h[0] * drop, at, "orange", 7);
        try p.flame(r[1], 1, h[1], -h[1] * drop, at, "#fff0a8", 14);
    }

    fn build(p: *Prop, kind: Kind) anyerror!void {
        const s = p.s;
        const g = p.g;
        switch (kind) {
            .alarm => { // 顔のついた目覚まし時計
                const brass: Paint = .{ .color = "yellow", .rough = 0.25, .metal = 0.7 };
                try p.turn(cyl(0.16, 0.12), .{ 0, 0.06, 0.20 }, .{ 90, 0, 0 }, p.own(.{ .color = "red", .rough = 0.3, .coat = 0.6 }));
                try p.turn(cyl(0.135, 0.02), .{ 0, -0.055, 0.20 }, .{ 90, 0, 0 }, .{ .rough = 0.5 });
                for (sides) |d| {
                    try p.turn(.{ .blob = .{ .a = 0.07, .b = 0.07, .c = 0.055, .keep = .{ .above = -0.012 } } }, .{ d * 0.095, 0, 0.365 }, .{ 0, d * 28, 0 }, brass);
                    try p.turn(cone(0.018, 0.10, 0.012), .{ d * 0.10, 0, 0 }, .{ 0, d * -16, 0 }, brass);
                    try p.add(ball(0.016, 0.008, 0.023, 2), .{ d * 0.048, -0.078, 0.225 }, .{ .color = "black", .rough = 0.1, .coat = 1 });
                }
                try p.add(ball(0.02, 0.02, 0.028, 2), .{ 0, 0, 0.385 }, brass);
                try p.add(ball(0.024, 0.008, 0.017, 2), .{ 0, -0.078, 0.175 }, .{ .color = "#7d2430", .rough = 0.5 });
                for ([_][2]f32{ .{ -32, 0.075 }, .{ 64, 0.10 } }) |h| {
                    const q = vec.rad(h[0]);
                    _ = try s.tube(g, &.{ .{ 0, -0.079, 0.20 }, .{ h[1] * @sin(q), -0.079, 0.20 + h[1] * @cos(q) } }, 0.006, .{ .color = "black", .rough = 0.4 });
                }
            },
            .propeller => {
                try p.build(.alarm);
                _ = try s.tube(g, &.{ .{ 0, 0, 0.38 }, .{ 0, 0, 0.50 } }, 0.012, gray);
                const r = try s.empty(g, .{ 0, 0, 0.50 }, zero);
                for (sides) |d| _ = try s.add(r, ball(0.17, 0.035, 0.010, 2), .{ d * 0.17, 0, 0 }, .{ 12 * d, 0, 0 }, .{ .color = "sky", .rough = 0.4 });
                p.rotor = r;
            },
            .bed => {
                const wood: Paint = .{ .color = "wood", .rough = 0.5, .coat = 0.2 };
                const sheet: Paint = .{ .rough = 0.85 };
                const quilt = p.own(.{ .color = "blue", .rough = 0.9 });
                try p.add(box(1.30, 1.95, 0.20, 0.05), .{ 0, 0, 0.26 }, wood);
                try p.add(box(1.22, 1.88, 0.24, 0.09), .{ 0, 0, 0.44 }, sheet);
                try p.add(box(1.36, 0.11, 1.00, 0.05), .{ 0, 0.98, 0.56 }, wood);
                try p.add(box(1.36, 0.10, 0.50, 0.04), .{ 0, -0.98, 0.32 }, wood);
                try p.turn(ball(0.48, 0.14, 0.27, 2.8), .{ 0, 0.80, 0.80 }, .{ -14, 0, 0 }, sheet);
                try p.add(ball(0.69, 0.80, 0.14, 4.0), .{ 0, -0.22, 0.60 }, quilt);
                try p.add(ball(0.38, 0.60, 0.20, 2.6), .{ 0, -0.10, 0.66 }, quilt);
                try p.add(ball(0.66, 0.10, 0.075, 3.0), .{ 0, 0.42, 0.69 }, .{ .rough = 0.9 });
                for ([_][2]f32{ .{ 0.58, 0.9 }, .{ -0.58, 0.9 }, .{ 0.58, -0.92 }, .{ -0.58, -0.92 } }) |q| try p.add(cyl(0.045, 0.18), .{ q[0], q[1], 0 }, wood);
            },
            .rocketbed => {
                try p.build(.bed);
                const red: Paint = .{ .color = "red", .rough = 0.3, .coat = 0.5 };
                for (sides) |d| {
                    try p.add(.{ .cyl = .{ .r = 0.17, .h = 0.85, .seg = 32, .round = 0.03 } }, .{ d * 0.86, 0.15, 0.02 }, .{ .rough = 0.3, .coat = 0.5 });
                    try p.add(cyl(0.172, 0.12), .{ d * 0.86, 0.15, 0.62 }, red);
                    try p.add(.{ .blob = .{ .a = 0.17, .b = 0.17, .c = 0.32, .keep = .{ .above = 0 } } }, .{ d * 0.86, 0.15, 0.86 }, red);
                    try p.add(cone(0.13, 0.12, 0.08), .{ d * 0.86, 0.15, -0.08 }, gray);
                    try p.jet(.{ 0.13, 0.075 }, .{ 0.75, 0.45 }, 0.75, .{ d * 0.86, 0.15, -0.08 });
                    try p.add(box(0.14, 0.10, 0.10, 0.03), .{ d * 0.70, 0.15, 0.30 }, .{ .color = "gray", .rough = 0.4, .metal = 0.6 });
                }
            },
            .balloonbed => {
                try p.build(.bed);
                const cols = [_][]const u8{ "red", "yellow", "mint", "pink", "sky", "orange", "purple" };
                for (0..13) |i| {
                    const a = flt(i) * 2.399;
                    const r = 0.23 * @sqrt(flt(i));
                    const at = V{ r * @cos(a), 0.95 + r * @sin(a) * 0.6, 2.75 - 0.07 * flt(i) + 0.10 * @sin(flt(i) * 2.1) };
                    try p.add(.{ .blob = .{ .a = 0.25, .b = 0.25, .c = 0.31, .n = 2.1, .taper = -0.06 } }, at, .{ .color = cols[i % 7], .rough = 0.18, .coat = 1 });
                    _ = try s.tube(g, &.{ at - V{ 0, 0, 0.31 }, .{ 0.1 * @sin(flt(i)), 0.98, 1.06 } }, 0.005, .{ .rough = 0.8 });
                }
            },
            .desk => {
                const m = p.own(.{ .color = "wood", .rough = 0.5, .coat = 0.2 });
                try p.add(box(1.5, 0.7, 0.07, 0.03), .{ 0, 0, 0.62 }, m);
                for ([_]f32{ -0.66, 0.66 }) |x| try p.add(box(0.08, 0.6, 0.60, 0.03), .{ x, 0, 0.30 }, m);
            },
            .workdesk => { // 事務机。heat: 0〜3 でキーボードが熱くなる。rocket: true で飛べる
                const heat = @min(3, p.level("heat", 0));
                const side: Paint = .{ .color = "#aab6bf", .rough = 0.5 };
                try p.add(box(1.55, 0.72, 0.06, 0.02), .{ 0, 0, 0.62 }, .{ .color = "#e9edf0", .rough = 0.4, .coat = 0.2 });
                try p.add(box(1.45, 0.05, 0.46, 0.015), .{ 0, -0.26, 0.36 }, side);
                for ([_]f32{ -0.70, 0.70 }) |x| try p.add(box(0.07, 0.62, 0.60, 0.02), .{ x, 0, 0.30 }, side);
                const hot = ([4]struct { []const u8, f32 }{ .{ "white", 0 }, .{ "orange", 1.0 }, .{ "#ff3b1f", 2.2 }, .{ "#4fd8ff", 2.0 } })[heat];
                try p.add(box(0.62, 0.22, 0.035, 0.012), .{ 0, 0.06, 0.668 }, .{ .color = "#3a3f4b", .rough = 0.5 });
                for (0..3) |r| for (0..9) |c| try p.add(box(0.052, 0.052, 0.022, 0.006), .{ -0.256 + flt(c) * 0.064, -0.004 + flt(r) * 0.064, 0.692 }, .{ .color = hot[0], .rough = 0.5, .glow = hot[1] });
                try p.turn(box(0.40, 0.03, 0.27, 0.02), .{ -0.50, 0.16, 0.86 }, .{ 0, 0, 28 }, .{ .color = "black", .rough = 0.3 });
                try p.turn(box(0.36, 0.006, 0.23, 0.01), .{ -0.492, 0.144, 0.86 }, .{ 0, 0, 28 }, .{ .color = if (heat > 0) hot[0] else "sky", .rough = 0.4, .glow = @max(1.2, hot[1]) });
                try p.add(cyl(0.03, 0.10), .{ -0.50, 0.17, 0.64 }, .{ .color = "gray", .rough = 0.4 });
                if (heat >= 2) {
                    for (0..7) |i| {
                        const at = V{ -0.30 + flt(i) * 0.10, 0.20, 0.68 };
                        try p.flame(0.055, 0.7, 0.20, 0.16, at, if (heat == 2) "#ff7a1f" else "#39c8ff", 2.6);
                        try p.flame(0.030, 0.7, 0.12, 0.096, at, if (heat == 2) "#fff0a8" else "#c8f6ff", 4);
                    }
                    p.lit = true;
                }
                if (p.spec.yes("rocket")) {
                    for (sides) |d| {
                        try p.add(.{ .cyl = .{ .r = 0.15, .h = 0.62, .seg = 32, .round = 0.03 } }, .{ d * 0.95, 0, 0.12 }, .{ .rough = 0.3, .coat = 0.5 });
                        try p.add(.{ .blob = .{ .a = 0.15, .b = 0.15, .c = 0.26, .keep = .{ .above = 0 } } }, .{ d * 0.95, 0, 0.73 }, .{ .color = "red", .rough = 0.3, .coat = 0.5 });
                        try p.jet(.{ 0.13, 0.075 }, .{ 0.75, 0.45 }, 0.75, .{ d * 0.95, 0, 0.06 });
                    }
                    p.lit = true;
                }
            },
            .papers => { // 書類の山。level で高さが変わる
                var r = Rnd.init(5);
                var z: f32 = 0;
                for (0..p.level("level", 14)) |i| {
                    const h = r.uni(0.035, 0.06);
                    const at = V{ r.uni(-0.02, 0.02), r.uni(-0.02, 0.02), z + h / 2 };
                    const rot = r.uni(-11, 11);
                    try p.turn(box(0.34, 0.25, h, 0.006), at, .{ 0, 0, rot }, .{ .color = r.choice([]const u8, &.{ "#ffffff", "#f3eee0", "#ffffff", "#dfe9f5" }), .rough = 0.8 });
                    if (i % 4 == 1) {
                        const x = r.uni(-0.1, 0.1);
                        try p.add(box(0.05, 0.02, 0.012, 0.002), .{ x, -0.135, z + h / 2 }, .{ .color = r.choice([]const u8, &.{ "red", "yellow", "sky" }), .rough = 0.6 });
                    }
                    z += h;
                }
            },
            .rings => for (0..4) |_| { // 声の波。do に pulse を書くと広がる
                try p.waves.append(s.a, try s.add(g, .{ .torus = .{ 0.5, 0.022 } }, zero, .{ 90, 0, 0 }, .{ .color = p.color orelse "yellow", .rough = 0.5, .glow = 1.2 }));
            },
            .paperstorm => { // 飛び散る書類。do に storm / burst / rain を書く
                var r = Rnd.init(8);
                for (0..p.level("level", 70)) |i| try p.bit(&p.sheets, box(0.21, 0.15, 0.004, 0), .{ .color = if (i % 5 != 0) "white" else "#ffe08a", .rough = 0.8 }, &r);
            },
            .confetti => { // 紙ふぶき。do に party / rain を書く
                var r = Rnd.init(12);
                const cols = [_][]const u8{ "red", "yellow", "sky", "pink", "mint", "orange", "white" };
                for (0..p.level("level", 110)) |i| try p.bit(&p.sheets, box(0.085, 0.055, 0.004, 0), .{ .color = cols[i % 7], .rough = 0.6, .glow = 0.25 }, &r);
            },
            .blast => { // がれきと土けむり。do に burst を書く
                var r = Rnd.init(21);
                for (0..p.level("level", 46)) |_| {
                    const q = r.uniform(0.08, 0.34);
                    const y: f32 = @floatCast(q * r.uniform(0.5, 1.1));
                    const z: f32 = @floatCast(q * r.uniform(0.4, 0.9));
                    const c = r.choice([]const u8, &.{ "#b9b2a6", "#8f8a86", "#d8cfbf", "#7b4526" });
                    try p.bit(&p.chunks, box(@floatCast(q), y, z, 0.02), .{ .color = c, .rough = 0.9 }, &r);
                }
                for (0..p.level("smoke", 34)) |_| try p.bit(&p.puffs, .{ .blob = .{ .a = 0.62, .b = 0.62, .c = 0.52, .cuts = 8 } }, .{ .color = "#efe6d6", .rough = 1 }, &r);
            },
            .shards => { // 割れたガラス。do に burst を書く
                var r = Rnd.init(31);
                for (0..p.level("level", 70)) |_| {
                    const q = r.uniform(0.05, 0.24);
                    const z: f32 = @floatCast(q * r.uniform(0.5, 1.6));
                    const c = r.choice([]const u8, &.{ "#dff4ff", "#a9dcf5", "#ffffff" });
                    try p.bit(&p.chunks, box(@floatCast(q), 0.012, z, 0), .{ .color = c, .rough = 0.05, .coat = 1, .glow = 0.35 }, &r);
                }
            },
            .hanko => { // ハンコ。text が印の文字。style は wood / steel / gold / giant
                const Style = enum { wood, steel, gold, giant };
                const text = if (p.text.len > 0) p.text else "却下";
                const style = std.meta.stringToEnum(Style, p.spec.text("style", "wood")) orelse return p.bad("style", "wood, steel, gold, giant");
                const body: Paint, const trim: Paint = switch (style) {
                    .wood => .{ .{ .color = "#b9743a", .rough = 0.35, .coat = 0.6 }, .{ .color = "#8a4f24", .rough = 0.4, .coat = 0.5 } },
                    .steel => .{ .{ .color = "#aeb6c0", .rough = 0.28, .metal = 0.9 }, .{ .color = "#4b525d", .rough = 0.35, .metal = 0.8 } },
                    .gold => .{ .{ .color = "#f3bf3a", .rough = 0.22, .metal = 0.8, .coat = 0.4 }, .{ .color = "#c98a1c", .rough = 0.3, .metal = 0.8 } },
                    .giant => .{ .{ .color = "#2b2730", .rough = 0.35, .coat = 0.7 }, .{ .color = "#d9a62e", .rough = 0.28, .metal = 0.8 } },
                };
                try p.add(box(1.0, 1.0, 0.10, 0.02), .{ 0, 0, 0.05 }, p.own(.{ .color = if (std.mem.eql(u8, text, "承認")) "#e8431f" else "#e0261c", .rough = 0.5, .glow = if (style == .giant) 1.6 else 0.5 }));
                try p.add(box(1.06, 1.06, 0.62, 0.05), .{ 0, 0, 0.42 }, body);
                try p.add(box(1.12, 1.12, 0.09, 0.03), .{ 0, 0, 0.17 }, trim);
                try p.add(box(1.12, 1.12, 0.09, 0.03), .{ 0, 0, 0.71 }, trim);
                try p.add(cone(0.24, 0.62, 0.17), .{ 0, 0, 0.73 }, body);
                try p.add(ball(0.30, 0.30, 0.26, 2), .{ 0, 0, 1.44 }, trim);
                try s.fit(g, text, 0.84, 0.80, .{ 0, 0, -0.004 }, .{ 180, 0, 0 }, 0.004, .{ .color = "#fff3e4", .rough = 0.5, .glow = 1.4 });
                for ([_]f32{ 0, 90, -90 }) |a| {
                    const q = vec.rad(a);
                    try s.fit(g, text, 0.86, 0.44, .{ 0.536 * @sin(q), -0.536 * @cos(q), 0.43 }, .{ 90, 0, a }, 0.004, .{ .color = "#ffffff", .rough = 0.5, .glow = 0.7 });
                }
            },
            .bossdesk => { // えらい人の机。text は名札
                const m = p.own(.{ .color = "#7b4526", .rough = 0.3, .coat = 0.7 });
                try p.add(box(1.50, 0.70, 0.08, 0.025), .{ 0, 0, 0.66 }, m);
                try p.add(box(1.38, 0.06, 0.60, 0.02), .{ 0, -0.26, 0.32 }, .{ .color = "#54301b", .rough = 0.35, .coat = 0.5 });
                for ([_]f32{ -0.64, 0.64 }) |x| try p.add(box(0.14, 0.60, 0.62, 0.02), .{ x, 0, 0.31 }, m);
                try p.add(box(1.10, 0.02, 0.42, 0.01), .{ 0, -0.295, 0.34 }, m);
                if (p.text.len > 0) {
                    try p.add(box(0.40, 0.10, 0.13, 0.015), .{ 0.42, -0.24, 0.765 }, .{ .color = "#1f1d24", .rough = 0.3, .coat = 0.8 });
                    try s.fit(g, p.text, 0.32, 0.095, .{ 0.42, -0.293, 0.768 }, .{ 90, 0, 0 }, 0.002, .{ .color = "#ffd878", .rough = 0.4, .glow = 0.6 });
                }
            },
            .chair => { // 革の椅子。rocket: true で炎が出る
                const skin = p.own(.{ .color = "#3a2a2c", .rough = 0.35, .coat = 0.6 });
                try p.add(ball(0.36, 0.34, 0.09, 3.4), .{ 0, 0, 0.34 }, skin);
                try p.turn(ball(0.40, 0.09, 0.56, 3.6), .{ 0, 0.33, 0.84 }, .{ -6, 0, 0 }, skin);
                for (sides) |d| {
                    try p.add(ball(0.06, 0.24, 0.05, 3), .{ d * 0.40, 0, 0.55 }, skin);
                    try p.add(cyl(0.025, 0.2), .{ d * 0.40, 0.05, 0.34 }, gray);
                }
                try p.add(cyl(0.05, 0.26), .{ 0, 0, 0.06 }, gray);
                try p.add(cyl(0.30, 0.05), .{ 0, 0, 0.01 }, gray);
                if (p.spec.yes("rocket")) try p.jet(.{ 0.24, 0.13 }, .{ 1.05, 0.65 }, 0.8, .{ 0, 0, 0.02 });
            },
            .letter => { // 紙1枚。text が題名、seal を書くと赤い印が押される。flat: true で寝かせる
                const q = try s.empty(g, zero, .{ if (p.spec.yes("flat")) -90 else 0, 0, 0 });
                _ = try s.add(q, box(0.36, 0.008, 0.48, 0), zero, zero, .{ .color = "#fffdf6", .rough = 0.8 });
                try s.fit(q, p.text, 0.29, 0.10, .{ 0, -0.006, 0.160 }, .{ 90, 0, 0 }, 0.001, .{ .color = "#1d1d24", .rough = 0.6 });
                for (0..4) |i| {
                    const last: f32 = if (i == 3) 1 else 0;
                    _ = try s.add(q, box(0.26 - 0.05 * last, 0.003, 0.010, 0), .{ -0.025 * last, -0.005, 0.06 - flt(i) * 0.048 }, zero, .{ .color = "#aab0b8", .rough = 0.8 });
                }
                if (p.spec.yes("seal")) {
                    const red: Paint = .{ .color = "#dc2a1c", .rough = 0.5, .glow = 0.5 };
                    const r = try s.empty(q, .{ 0.05, -0.009, -0.12 }, .{ 0, 12, 0 });
                    for ([_][4]f32{ .{ 0, 0.075, 0.25, 0.014 }, .{ 0, -0.075, 0.25, 0.014 }, .{ 0.125, 0, 0.014, 0.164 }, .{ -0.125, 0, 0.014, 0.164 } }) |e| _ = try s.add(r, box(e[2], 0.003, e[3], 0), .{ e[0], 0, e[1] }, zero, red);
                    try s.fit(r, p.spec.text("seal", "承認"), 0.215, 0.115, .{ 0, -0.001, 0 }, .{ 90, 0, 0 }, 0.001, red);
                }
            },
            .surfboard => {
                try p.turn(ball(0.30, 1.05, 0.045, 2.2), .{ 0, 0, 0.05 }, .{ 0, 0, 78 }, p.own(.{ .color = "#ff5a4a", .rough = 0.2, .coat = 1 }));
                try p.turn(ball(0.07, 1.04, 0.047, 2.2), .{ 0, 0, 0.053 }, .{ 0, 0, 78 }, .{ .rough = 0.2, .coat = 1 });
            },
            .wave => { // 大きな波
                try p.turn(.{ .blob = .{ .a = 3.4, .b = 1.0, .c = 1.75, .n = 2.2, .taper = 0.1 } }, .{ 0.2, 1.0, 0.1 }, .{ 24, -9, 0 }, .{ .color = "#18a7c9", .rough = 0.12, .coat = 1 });
                try p.turn(.{ .blob = .{ .a = 3.1, .b = 0.7, .c = 1.25, .n = 2.2, .taper = 0.1 } }, .{ 0.4, 0.5, 0 }, .{ 18, -9, 0 }, .{ .color = "#4ed0dc", .rough = 0.12, .coat = 1 });
                for (0..38) |k| {
                    var at: V = undefined;
                    var r: f32 = undefined;
                    var h: f32 = 0.8;
                    if (k < 24) {
                        const i = flt(k);
                        const x = -2.9 + i * 0.25;
                        r = 0.20 + 0.10 * @sin(i * 2.3);
                        at = .{ x, 0.62 + 0.12 * @sin(i * 1.7), 1.60 - 0.10 * @abs(x) + 0.16 * x * 0.9 };
                    } else {
                        const i = flt(k - 24);
                        r = 0.10 + 0.06 * @sin(i * 3.1);
                        h = 0.7;
                        at = .{ -1.7 + i * 0.12, -0.10 - 0.10 * @sin(i * 2.1), 0.10 + 0.24 * @abs(@sin(i * 1.3)) };
                    }
                    const id = try s.add(g, .{ .blob = .{ .a = r, .b = r, .c = r * h, .cuts = 6 } }, at, zero, .{ .color = "#ffffff", .rough = 0.9 });
                    try p.foam.append(s.a, .{ .id = id, .at = at });
                }
            },
            .lounger => {
                const st = p.own(.{ .color = "#ffb42e", .rough = 0.8 });
                try p.add(box(0.74, 1.10, 0.09, 0.03), .{ 0, -0.42, 0.30 }, st);
                try p.turn(box(0.74, 0.92, 0.09, 0.03), .{ 0, 0.42, 0.56 }, .{ 40, 0, 0 }, st);
                for ([_]f32{ -0.32, 0.32 }) |x| for ([_]f32{ -0.85, 0.1 }) |y| try p.add(cyl(0.03, 0.28), .{ x, y, 0 }, .{ .rough = 0.4 });
                try p.turn(ball(0.24, 0.10, 0.15, 2.6), .{ 0, 0.62, 0.86 }, .{ -46, 0, 0 }, .{ .rough = 0.9 });
            },
            .parasol => {
                try p.add(cyl(0.03, 2.3), zero, .{ .rough = 0.4 });
                for (0..8) |i| try p.add(.{ .blob = .{ .a = 1.15, .b = 1.15, .c = 0.52, .cuts = 31, .thick = 0.02, .keep = .{ .wedge = .{ flt(i) * tau / 8, flt(i + 1) * tau / 8 } } } }, .{ 0, 0, 1.85 }, .{ .color = if (i % 2 != 0) "red" else "white", .rough = 0.7 });
            },
            .cocktail => {
                try p.add(cone(0.075, 0.20, 0.10), zero, p.own(.{ .color = "#ff7a3d", .rough = 0.1, .coat = 1, .glow = 0.5 }));
                try p.add(cone(0.10, 0.05, 0.105), .{ 0, 0, 0.19 }, .{ .color = "#ffd23d", .rough = 0.1, .coat = 1, .glow = 0.5 });
                _ = try s.tube(g, &.{ .{ 0.02, 0, 0.1 }, .{ 0.07, -0.02, 0.38 } }, 0.010, .{ .color = "pink", .rough = 0.4 });
                try p.turn(cyl(0.065, 0.018), .{ -0.09, -0.02, 0.24 }, .{ 90, 20, 0 }, .{ .color = "yellow", .rough = 0.4 });
            },
            .floatring => {
                try p.add(.{ .torus = .{ 0.36, 0.11 } }, zero, .{ .rough = 0.3, .coat = 0.8 });
                for (0..4) |i| {
                    const d = 45 + 90 * flt(i);
                    const a = vec.rad(d);
                    try p.turn(ball(0.14, 0.135, 0.13, 2.6), .{ 0.36 * @cos(a), 0.36 * @sin(a), 0 }, .{ 0, 0, d }, .{ .color = "red", .rough = 0.3, .coat = 0.8 });
                }
            },
            .twinkle => for ([_][2]f32{ .{ 0.5, 0.055 }, .{ 0.055, 0.5 }, .{ 0.13, 0.13 } }) |q| { // きらっと光る星。do に pop を書く
                try p.add(ball(q[0], 0.05, q[1], 1.3), zero, .{ .color = "#fff7c8", .rough = 0.4, .glow = 9 });
            },
            .bubble => { // 飛んでくるセリフ。text が中の文字
                const n: f32 = @floatFromInt(@max(3, std.unicode.utf8CountCodepoints(p.text) catch 3));
                const w = 0.30 * n + 0.34;
                const face = p.own(.{ .rough = 0.35, .coat = 0.6 });
                try p.add(box(w, 0.16, 0.62, 0.14), zero, face);
                try p.add(box(w + 0.09, 0.10, 0.71, 0.17), .{ 0, 0.05, 0 }, .{ .color = "#1b1b22", .rough = 0.4 });
                try p.turn(cone(0.13, 0.34, 0.005), .{ w * 0.26, 0, -0.26 }, .{ 180, -24, 0 }, face);
                try s.fit(g, p.text, w - 0.26, 0.34, .{ 0, -0.084, 0 }, .{ 90, 0, 0 }, 0.006, .{ .color = "#d8231a", .rough = 0.4, .glow = 0.5 });
            },
            .locker => { // そうじ用具入れ。do に open を書くと開く
                const m = p.own(.{ .color = "#7f97a5", .rough = 0.35, .coat = 0.3 });
                const dark: Paint = .{ .color = "#2d3840", .rough = 0.7 };
                for ([_]f32{ -0.55, 0.55 }) |x| try p.add(box(0.05, 0.86, 2.1, 0.01), .{ x, 0, 1.05 }, m);
                try p.add(box(1.15, 0.05, 2.1, 0.01), .{ 0, 0.42, 1.05 }, dark);
                try p.add(box(1.15, 0.90, 0.06, 0.015), .{ 0, 0, 2.12 }, m);
                try p.add(box(1.10, 0.86, 0.05, 0.01), .{ 0, 0, 0.03 }, dark);
                const h = try s.empty(g, .{ 0.55, -0.44, 0 }, zero);
                _ = try s.add(h, box(1.10, 0.045, 2.04, 0.015), .{ -0.55, 0, 1.06 }, zero, m);
                for (0..4) |i| _ = try s.add(h, box(0.50, 0.02, 0.035, 0.005), .{ -0.55, -0.025, 1.72 + flt(i) * 0.07 }, zero, dark);
                _ = try s.add(h, box(0.06, 0.06, 0.22, 0.02), .{ -0.98, -0.04, 1.02 }, zero, gray);
                p.door = h;
            },
            .torch => { // 懐中電灯。顔の下から照らす
                try p.add(cyl(0.045, 0.20), zero, .{ .color = "#22222a", .rough = 0.4 });
                try p.add(cone(0.05, 0.07, 0.085), .{ 0, 0, 0.19 }, .{ .color = "#fff3b0", .rough = 0.4, .glow = 9 });
            },
            .table => {
                const m = p.own(.{ .color = "wood", .rough = 0.5, .coat = 0.2 });
                try p.add(cyl(0.30, 0.05), .{ 0, 0, 0.50 }, m);
                try p.add(cyl(0.045, 0.50), zero, m);
                try p.add(cyl(0.18, 0.04), zero, m);
            },
            .laptop => {
                const m: Paint = .{ .color = "gray", .rough = 0.35, .metal = 0.5 };
                try p.add(box(0.46, 0.32, 0.025, 0.01), .{ 0, 0, 0.0125 }, m);
                try p.turn(box(0.46, 0.02, 0.30, 0.01), .{ 0, 0.18, 0.165 }, .{ -12, 0, 0 }, m);
                try p.turn(box(0.42, 0.006, 0.26, 0.004), .{ 0, 0.166, 0.165 }, .{ -12, 0, 0 }, .{ .color = "sky", .rough = 0.4, .glow = 1.5 });
            },
            .phone => {
                try p.add(box(0.20, 0.03, 0.38, 0.03), .{ 0, 0, 0.20 }, .{ .color = "black", .rough = 0.2, .coat = 1 });
                try p.add(box(0.175, 0.006, 0.33, 0.015), .{ 0, -0.016, 0.20 }, p.own(.{ .color = "sky", .glow = 1.2 }));
                try s.fit(g, p.text, 0.15, 0.055, .{ 0, -0.021, 0.20 }, .{ 90, 0, 0 }, 0.002, .{ .color = "black" });
            },
            .rocket => {
                const red = p.own(.{ .color = "red", .rough = 0.3, .coat = 0.5 });
                try p.add(ball(0.28, 0.28, 0.85, 2.2), .{ 0, 0, 0.95 }, .{ .rough = 0.3, .coat = 0.5 });
                try p.add(.{ .blob = .{ .a = 0.29, .b = 0.29, .c = 0.87, .n = 2.2, .keep = .{ .above = 0.42 } } }, .{ 0, 0, 0.95 }, red);
                try p.turn(.{ .torus = .{ 0.115, 0.03 } }, .{ 0, -0.265, 1.12 }, .{ 90, 0, 0 }, gray);
                try p.add(ball(0.105, 0.02, 0.105, 2), .{ 0, -0.262, 1.12 }, .{ .color = "sky", .rough = 0.1, .coat = 1 });
                for (0..3) |i| {
                    const d = 90 + 120 * flt(i);
                    const a = vec.rad(d);
                    try p.turn(ball(0.20, 0.035, 0.26, 2.4), .{ 0.27 * @cos(a), 0.27 * @sin(a), 0.32 }, .{ 0, 0, d }, red);
                }
                try p.flame(0.16, 1, 0.7, -0.5, .{ 0, 0, 0.12 }, "orange", 7);
            },
            .parcel => {
                try p.add(box(0.62, 0.52, 0.46, 0.02), .{ 0, 0, 0.23 }, p.own(.{ .color = "#c99b66", .rough = 0.8 }));
                try p.add(box(0.10, 0.53, 0.47, 0.008), .{ 0, 0, 0.23 }, .{ .color = "beige", .rough = 0.4 });
            },
            .plant => {
                try p.add(cone(0.13, 0.24, 0.17), zero, p.own(.{ .color = "orange", .rough = 0.7 }));
                for (0..11) |i| {
                    const a = flt(i) * 2.4;
                    const z = 0.62 + 0.13 * @sin(flt(i) * 3.1);
                    _ = try s.tube(g, &mesh.arc(12, .{ 0, 0, 0.22 }, .{ 0.26 * @cos(a), 0.26 * @sin(a), z }, .{ 0, 0, 0.12 }), 0.012, .{ .color = "green", .rough = 0.6 });
                    try p.turn(ball(0.075, 0.12, 0.018, 2), .{ 0.28 * @cos(a), 0.28 * @sin(a), z }, .{ -20, 0, a * 180 / vec.pi - 90 }, .{ .color = "green", .rough = 0.5 });
                }
            },
            .lamp => {
                try p.add(cyl(0.12, 0.03), zero, .{ .color = "wood", .rough = 0.5 });
                try p.add(cyl(0.016, 0.30), zero, .{ .color = "wood", .rough = 0.5 });
                try p.add(.{ .cyl = .{ .r = 0.17, .h = 0.20, .top = 0.11, .round = 0.006 } }, .{ 0, 0, 0.26 }, .{ .color = "#ffe2a0", .rough = 0.8, .glow = 1.6 });
            },
            .mug => {
                const m = p.own(.{ .rough = 0.2, .coat = 0.8 });
                try p.add(cyl(0.07, 0.15), zero, m);
                try p.turn(.{ .torus = .{ 0.042, 0.012 } }, .{ 0.082, 0, 0.075 }, .{ 90, 0, 0 }, m);
                try p.add(cyl(0.060, 0.004), .{ 0, 0, 0.148 }, .{ .color = "brown", .rough = 0.2 });
            },
            .cup => { // カップ麺
                try p.add(cone(0.13, 0.30, 0.18), zero, .{ .rough = 0.5 });
                try p.add(cone(0.150, 0.13, 0.170), .{ 0, 0, 0.085 }, p.own(.{ .color = "red", .rough = 0.5 }));
                try p.add(cyl(0.19, 0.018), .{ 0, 0, 0.295 }, .{ .color = "beige", .rough = 0.4 });
            },
            .sign => {
                try p.add(cyl(0.03, 1.2), zero, .{ .color = "gray", .rough = 0.4, .metal = 0.5 });
                try p.add(box(1.1, 0.05, 0.5, 0.03), .{ 0, -0.03, 1.2 }, p.own(.{ .color = "blue", .rough = 0.5 }));
                try s.fit(g, p.text, 0.95, 0.30, .{ 0, -0.062, 1.2 }, .{ 90, 0, 0 }, 0.01, .{ .rough = 0.5 });
            },
            .flag => {
                try p.add(cyl(0.018, 1.25), zero, .{ .color = "gray", .rough = 0.3, .metal = 0.7 });
                try p.turn(box(0.58, 0.02, 0.36, 0.008), .{ 0.30, 0, 1.05 }, .{ 0, 3, 0 }, p.own(.{ .color = "red", .rough = 0.7 }));
            },
            .star => try p.add(ball(0.2, 0.2, 0.2, 2), zero, p.own(.{ .color = "yellow", .glow = 2.5 })),
            .car => {
                const m = p.own(.{ .color = "yellow", .rough = 0.25, .coat = 1 });
                try p.add(ball(0.55, 1.05, 0.30, 3.6), .{ 0, 0, 0.45 }, m);
                try p.add(.{ .blob = .{ .a = 0.46, .b = 0.58, .c = 0.32, .n = 3.2, .taper = 0.2 } }, .{ 0, 0.1, 0.82 }, m);
                try p.add(.{ .blob = .{ .a = 0.40, .b = 0.605, .c = 0.20, .n = 3.2, .taper = 0.2 } }, .{ 0, 0.1, 0.86 }, .{ .color = "#22303f", .rough = 0.08, .coat = 1 });
                for ([_]f32{ -0.5, 0.5 }) |x| {
                    for ([_]f32{ -0.62, 0.62 }) |y| try p.turn(cyl(0.21, 0.16), .{ x - 0.08, y, 0.21 }, .{ 0, 90, 0 }, .{ .color = "black", .rough = 0.7 });
                    try p.add(ball(0.09, 0.03, 0.08, 2), .{ x * 0.68, -1.03, 0.48 }, .{ .color = "#fff3c8", .rough = 0.3, .glow = 3 });
                }
            },
        }
    }
    fn bad(p: *Prop, what: []const u8, list: []const u8) error{ BadStory, OutOfMemory } {
        p.s.trouble = std.fmt.allocPrint(p.s.a, "{s} の「{s}」はありません ({s})", .{ what, p.spec.text(what, ""), list }) catch return error.OutOfMemory;
        return error.BadStory;
    }

    pub fn act(p: *Prop, move: Move, t: f64) void {
        if (move == p.move) return;
        p.move = move;
        p.since = t;
    }

    pub fn update(p: *Prop, t: f64) void {
        const s = p.s;
        const ad = t - p.since;
        const a: f32 = @floatCast(ad);
        const mv = p.move;
        var at = zero;
        var rot = zero;
        var k = vec.all(1);
        const deep = s.node(p.root).size[2];
        switch (mv) {
            .ring => {
                const w = sinf(t * 70);
                at = .{ 0.012 * w, 0, 0.05 * @abs(sinf(t * 16)) };
                rot = .{ 0, 9 * w, 0 };
            },
            .hop => {
                const j = @abs(sinf(t * 7));
                at = .{ 0, 0, 0.22 * j };
                k = .{ 1.08 - 0.12 * j, 1.08 - 0.12 * j, 0.88 + 0.16 * j };
            },
            .float => {
                at = .{ 0, 0, 0.09 * sinf(t * 1.7) };
                rot = .{ 2.5 * sinf(t * 1.1), 3 * sinf(t * 1.4), 0 };
            },
            .drift => {
                at = .{ 0.10 * sinf(t * 0.7), 0, 0.12 * sinf(t * 0.9) };
                rot = .{ 6 * sinf(t * 0.8), 10 * sinf(t * 0.6), 8 * sinf(t * 0.5) };
            },
            .shake => {
                at = .{ 0.02 * sinf(t * 47), 0.012 * sinf(t * 61), 0.02 * @abs(sinf(t * 53)) };
                rot = .{ 0.8 * sinf(t * 43), 1.2 * sinf(t * 51), 0 };
            },
            .fly => {
                at = .{ 0.03 * sinf(t * 40), 0, a * a * 1.9 };
                rot = .{ 0, 2 * sinf(t * 33), 0 };
            },
            .arrive => at = .{ 0, 0, 2.6 * @exp(-a * 4.2) * @max(0, @cos(a * 5)) },
            .spin => rot = .{ 0, 0, @floatCast(@mod(t * 200, 360)) },
            .pop => k = vec.all(@max(0.001, 1 - @exp(-a * 9) * @cos(a * 17))),
            .squash => {
                const q = @exp(-a * 6) * @cos(a * 22);
                k = .{ 1 + 0.35 * q, 1 + 0.35 * q, @max(0.2, 1 - 0.55 * q) };
            },
            .fall => { // from の高さから to まで落ちて、press まで押しこむ
                const n = struct {
                    fn n(x: Value, key: []const u8, d: f64) f32 {
                        return @floatCast(x.number(key, d));
                    }
                }.n;
                const end = n(p.spec, "to", 0) / deep;
                const low = n(p.spec, "press", p.spec.number("to", 0)) / deep;
                const top = n(p.spec, "from", 4) / deep;
                const sec = @max(0.01, n(p.spec, "time", 0.5));
                if (a < sec) {
                    at = .{ 0, 0, top + (end - top) * std.math.pow(f32, @max(0, a / sec), 1.7) };
                    rot = .{ 1.2 * sinf(t * 31), sinf(t * 27), 0 };
                } else {
                    const q = a - sec;
                    at = .{ 0, 0, low + (end - low) * @exp(-q * 34) + 0.05 * @exp(-q * 9) * @abs(@sin(q * 32)) };
                }
            },
            .rise => at = .{ 0, 0, (@as(f32, @floatCast(p.spec.number("press", p.spec.number("to", 0)))) + 30 * a * a) / deep },
            .launch => {
                rot = .{ 0, 5 * sinf(t * 33), 260 * a };
                at = .{ 0.02 * sinf(t * 40), 0, 0.3 * a + 7.5 * a * a };
            },
            .away => { // 空のかなたへ小さくなる
                k = vec.all(std.math.pow(f32, @max(0.02, 1 - a / 0.95), 1.5));
                at = .{ 1.1 * a, 0, 1.5 * a };
                rot = .{ 120 * a, 0, 420 * a };
            },
            .gone => k = vec.all(0.0001),
            else => {},
        }
        const g = s.node(p.g);
        g.at = at;
        g.size = k;
        g.turn = vec.scale(rot, vec.pi / 180.0);

        const on = p.lit or mv == .fly or mv == .shake or mv == .launch or mv == .away;
        for (p.flames.items) |f| {
            const n = s.node(f);
            const q: f32 = if (on) 0.85 + 0.25 * sinf(t * 60 + n.at[0] * 9) else 0.0001;
            n.size = .{ @sqrt(q), @sqrt(q), q };
        }
        for (p.sheets.items, 0..) |b, i| {
            const r1, const r2, const r3 = b.r;
            const n = s.node(b.id);
            const f: f64 = @floatFromInt(i);
            n.at = switch (mv) {
                .party => blk: { // クラッカー。上がって、ひらひら落ちる
                    const q = 1 - @exp(-ad * 3.4);
                    break :blk .{ @floatCast((0.5 + 2.3 * r1) * q * @cos(r2 * tau)), @floatCast((0.3 + 1.2 * r1) * q * @sin(r2 * tau) - 0.3), @floatCast(0.5 + (0.9 + 2.0 * r3) * q - 0.55 * std.math.pow(f64, @max(0, ad - 0.3), 1.3)) };
                },
                .burst => blk: {
                    const q = ad * (3.2 + 5 * r1);
                    break :blk .{ @floatCast(q * @cos(r2 * tau)), @floatCast(q * @sin(r2 * tau) * 0.6), @floatCast(0.8 + q * (r3 - 0.25) * 1.5 - 1.2 * ad * ad) };
                },
                .storm => blk: {
                    const an, const r = .{ r2 * tau + t * (5 + 4 * r1), 0.95 + 1.0 * r3 };
                    break :blk .{ @floatCast(r * @cos(an)), @floatCast(r * @sin(an) * 0.8 + 0.3), @floatCast(@mod(r1 * 3 + t * (1.6 + r3), 3.0)) };
                },
                else => .{ @floatCast((r1 - 0.5) * 5), @floatCast((r2 - 0.5) * 3 + 0.4), @floatCast(3.6 - @mod(r3 * 3.6 + ad * 1.3, 3.7)) },
            };
            n.turn = .{ @floatCast(t * (4 + 9 * r1) + f), @floatCast(t * (3 + 8 * r2)), @floatCast(f) };
        }
        for (p.waves.items, 0..) |id, i| {
            const q = @mod(a * 2.2 + flt(i) / 4, 1);
            s.node(id).at = .{ 0, -0.5 - 1.9 * q, 0 };
            s.node(id).size = vec.all(@max(0.001, if (mv == .pulse) 0.12 + 1.5 * q else 0));
        }
        for (p.chunks.items) |b| {
            const r1, const r2, const r3 = b.r;
            const n = s.node(b.id);
            if (mv != .burst) {
                n.at = .{ 0, 0, -50 };
                continue;
            }
            const q = (2.2 + 6.5 * r1) * ad;
            const z = (1.5 + 7.5 * r3) * ad - 7.5 * ad * ad;
            n.at = .{ @floatCast(q * @cos(r2 * tau)), @floatCast(q * @sin(r2 * tau) * 0.7), @floatCast(@max(0.05, z)) };
            if (z > 0.05) n.turn = .{ @floatCast(ad * 9 * r1), @floatCast(ad * 8 * r2), @floatCast(ad * 7 * r3) };
        }
        for (p.puffs.items) |b| {
            const r1, const r2, const r3 = b.r;
            const n = s.node(b.id);
            const q = 1 - @exp(-ad * (2.2 + r1));
            const size = if (mv == .burst) (0.18 + 0.75 * r3) * (0.3 + q) * @max(0, 1 - @max(0, ad - 0.12) / ((0.5 + 0.8 * r1) * @max(0.01, p.spec.number("life", 1)))) else 0;
            n.at = .{ @floatCast((0.9 + 2.6 * r1) * q * @cos(r2 * tau)), @floatCast((0.7 + 1.8 * r1) * q * @sin(r2 * tau)), @floatCast(0.25 + 1.3 * r3 * q + 0.35 * ad) };
            n.size = vec.all(@floatCast(@max(0.001, size)));
        }
        if (p.door) |d| s.node(d).turn[2] = if (mv == .open) vec.rad(118) * (1 - @exp(-a * 15) * @cos(a * 19)) else 0;
        for (p.foam.items, 0..) |f, i| {
            const n: f64 = @floatFromInt(i);
            s.node(f.id).at = f.at + V{ 0.05 * sinf(t * 9 + n), 0, 0.07 * sinf(t * 12 + n * 1.9) };
        }
        if (p.rotor) |r| s.node(r).turn[2] = @floatCast(@mod(t * 38, tau));
    }
};
