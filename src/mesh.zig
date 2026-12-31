//! 基本の形。すべての物はここの部品でできている。
const std = @import("std");
const vec = @import("vec.zig");
const V = vec.V;
const v = vec.v;
const Allocator = std.mem.Allocator;

pub const Mesh = struct {
    pos: []V,
    nor: []V,
    tri: [][3]u32,

    pub fn deinit(m: Mesh, a: Allocator) void {
        a.free(m.pos);
        a.free(m.nor);
        a.free(m.tri);
    }
    pub fn bounds(m: Mesh) [2]V {
        var lo = vec.all(std.math.inf(f32));
        var hi = -lo;
        for (m.pos) |p| {
            lo = @min(lo, p);
            hi = @max(hi, p);
        }
        return .{ lo, hi };
    }
};

/// 面のうち、残すもの。
pub const Keep = union(enum) {
    all,
    above: f32, // z がこれより上
    below: f32, // z がこれより下
    wedge: [2]f32, // 上半分のうち、この角度から角度まで
    hair: Hair,
    bald: f32,
    pub const Hair = struct { b: f32, fringe: f32, side: f32, back: f32 };

    fn ok(k: Keep, p: V) bool {
        return switch (k) {
            .all => true,
            .above => |z| p[2] > z,
            .below => |z| p[2] < z,
            .wedge => |w| blk: {
                const a = @mod(std.math.atan2(p[1], p[0]), std.math.tau);
                break :blk p[2] > 0 and w[0] <= a and a < w[1];
            },
            .hair => |h| blk: {
                const f = std.math.clamp((-p[1] / h.b - 0.45) / 0.30, 0, 1); // おでこで1
                const q = std.math.clamp((p[1] / h.b + 0.05) / 0.5, 0, 1); // 後ろで1
                break :blk p[2] > h.side * (1 - f) * (1 - q) + h.back * q + (h.fringe + 0.035 * @sin(p[0] * 21 + 1.2)) * f;
            },
            .bald => p[1] > 0.02 - 0.25 * p[2] and -0.20 < p[2] and p[2] < 0.07,
        };
    }
};

pub const Blob = struct {
    a: f32,
    b: f32,
    c: f32,
    n: f32 = 2,
    taper: f32 = 0,
    cuts: u32 = 14,
    keep: Keep = .all,
    lift: f32 = 0, // 全体を上へずらす
    thick: f32 = 0, // 薄い皮に厚みをつける
    offset: f32 = -1, // -1 は内側だけ、1 は外側だけ
    soften: u32 = 0, // なめらかにする回数
    bumpy: bool = false, // 月の地面のでこぼこ
};

const none = std.math.maxInt(u32);
const Face = [4]u32; // 三角は最後が none

const Build = struct {
    a: Allocator,
    pos: std.ArrayList(V) = .empty,
    face: std.ArrayList(Face) = .empty,

    fn free(b: *Build) void {
        b.pos.deinit(b.a);
        b.face.deinit(b.a);
    }
    fn vert(b: *Build, p: V) !u32 {
        try b.pos.append(b.a, p);
        return @intCast(b.pos.items.len - 1);
    }
    fn normals(b: *Build, a: Allocator) ![]V {
        const p = b.pos.items;
        const n = try a.alloc(V, p.len);
        @memset(n, vec.all(0));
        for (b.face.items) |f| {
            const k: usize = if (f[3] == none) 3 else 4;
            const d1 = p[f[2]] - p[f[0]];
            const d2 = if (k == 3) p[f[2]] - p[f[1]] else p[f[3]] - p[f[1]];
            const up = vec.norm(vec.cross(d1, d2));
            for (0..k) |i| { // 角の大きさで重みをつけて平均する
                const e = vec.norm(p[f[(i + 1) % k]] - p[f[i]]);
                const g = vec.norm(p[f[(i + k - 1) % k]] - p[f[i]]);
                n[f[i]] += vec.scale(up, std.math.acos(std.math.clamp(vec.dot(e, g), -1, 1)));
            }
        }
        for (n) |*x| x.* = vec.norm(x.*);
        return n;
    }
    /// 使っていない点を捨てて、三角にして返す。
    fn finish(b: *Build) !Mesh {
        defer b.free();
        const map = try b.a.alloc(u32, b.pos.items.len);
        defer b.a.free(map);
        @memset(map, none);
        var used: u32 = 0;
        var tris: usize = 0;
        for (b.face.items) |*f| {
            for (f) |*i| if (i.* != none) {
                if (map[i.*] == none) {
                    map[i.*] = used;
                    used += 1;
                }
            };
            tris += if (f[3] == none) 1 else 2;
        }
        const pos = try b.a.alloc(V, used);
        errdefer b.a.free(pos);
        for (map, b.pos.items) |i, p| if (i != none) {
            pos[i] = p;
        };
        for (b.face.items) |*f| for (f) |*i| if (i.* != none) {
            i.* = map[i.*];
        };
        b.pos.clearRetainingCapacity();
        try b.pos.appendSlice(b.a, pos);
        const nor = try b.normals(b.a);
        errdefer b.a.free(nor);
        const tri = try b.a.alloc([3]u32, tris);
        var k: usize = 0;
        for (b.face.items) |f| {
            tri[k] = .{ f[0], f[1], f[2] };
            k += 1;
            if (f[3] != none) {
                tri[k] = .{ f[0], f[2], f[3] };
                k += 1;
            }
        }
        return .{ .pos = pos, .nor = nor, .tri = tri };
    }
    fn center(b: *Build, f: Face) V {
        const p = b.pos.items;
        if (f[3] == none) return vec.scale(p[f[0]] + p[f[1]] + p[f[2]], 1.0 / 3.0);
        return vec.scale(p[f[0]] + p[f[1]] + p[f[2]] + p[f[3]], 0.25);
    }
    /// 立方体の表面を格子に分けて、面を張る。at(i, j, k) が格子の番号から場所を決める。
    fn cube(b: *Build, n: u32, ctx: anytype) !void {
        const m = n + 1;
        const ids = try b.a.alloc(u32, m * m * m);
        defer b.a.free(ids);
        @memset(ids, none);
        for (0..3) |ax| for (0..2) |side| {
            const u = (ax + 1) % 3;
            const w = (ax + 2) % 3;
            for (0..n) |i| for (0..n) |j| {
                var f: Face = undefined;
                const step = [4][2]usize{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 0, 1 } };
                for (step, 0..) |s, q| {
                    var c: [3]usize = undefined;
                    c[ax] = side * n;
                    c[u] = i + s[0];
                    c[w] = j + s[1];
                    const key = (c[0] * m + c[1]) * m + c[2];
                    if (ids[key] == none) ids[key] = try b.vert(ctx.at(c));
                    f[if (side == 1) q else 3 - q] = ids[key];
                }
                try b.face.append(b.a, f);
            };
        };
    }
};

/// 丸い箱、または卵形。n=2 で楕円、大きいほど四角くなる。taper は上を細くする。
pub fn blob(a: Allocator, s: Blob) !Mesh {
    var b: Build = .{ .a = a };
    errdefer b.free();
    const Ctx = struct {
        s: Blob,
        fn at(c: @This(), i: [3]usize) V {
            const n: f32 = @floatFromInt(c.s.cuts + 1);
            var d: [3]f32 = undefined;
            for (0..3) |k| d[k] = @tan((@as(f32, @floatFromInt(i[k])) / n * 2 - 1) * vec.pi / 4);
            const e = vec.norm(d);
            const q = c.s;
            const r = std.math.pow(f32, std.math.pow(f32, @abs(e[0] / q.a), q.n) + std.math.pow(f32, @abs(e[1] / q.b), q.n) +
                std.math.pow(f32, @abs(e[2] / q.c), q.n), -1 / q.n);
            const p = vec.scale(e, r);
            const k = 1 - q.taper * (p[2] / q.c);
            var o = v(p[0] * k, p[1] * k, p[2]);
            if (q.bumpy and o[2] > 0) o[2] += 0.10 * @sin(o[0] * 1.1) * @cos(o[1] * 0.9) + 0.05 * @sin(o[0] * 2.7 + o[1] * 1.9);
            return o;
        }
    };
    try b.cube(s.cuts + 1, Ctx{ .s = s });
    if (s.keep != .all) {
        var k: usize = 0;
        for (b.face.items) |f| if (s.keep.ok(b.center(f))) {
            b.face.items[k] = f;
            k += 1;
        };
        b.face.shrinkRetainingCapacity(k);
    }
    if (s.thick > 0) try thicken(&b, s.thick, s.offset);
    if (s.soften > 0) try soften(&b, s.soften);
    if (s.lift != 0) for (b.pos.items) |*p| {
        p.*[2] += s.lift;
    };
    return b.finish();
}

fn edgeKey(x: u32, y: u32) u64 {
    return @as(u64, @min(x, y)) << 32 | @max(x, y);
}

/// 皮の内と外に面を作り、ふちを閉じる。
fn thicken(b: *Build, thick: f32, offset: f32) !void {
    const n = try b.normals(b.a);
    defer b.a.free(n);
    const inner = -(1 - offset) * 0.5 * thick;
    const outer = thick + inner;
    const count: u32 = @intCast(b.pos.items.len);
    const faces = b.face.items.len;
    var edges: std.AutoHashMapUnmanaged(u64, struct { n: u32, x: u32, y: u32 }) = .empty;
    defer edges.deinit(b.a);
    for (b.face.items) |f| for (0..4) |i| {
        const g = try edges.getOrPut(b.a, edgeKey(f[i], f[(i + 1) % 4]));
        if (g.found_existing) g.value_ptr.n += 1 else g.value_ptr.* = .{ .n = 1, .x = f[i], .y = f[(i + 1) % 4] };
    };
    try b.pos.ensureUnusedCapacity(b.a, count);
    for (0..count) |i| {
        const p = b.pos.items[i];
        b.pos.items[i] = p + vec.scale(n[i], outer);
        b.pos.appendAssumeCapacity(p + vec.scale(n[i], inner));
    }
    for (0..faces) |i| {
        const f = b.face.items[i];
        try b.face.append(b.a, .{ f[3] + count, f[2] + count, f[1] + count, f[0] + count });
    }
    var it = edges.valueIterator();
    while (it.next()) |e| if (e.n == 1) try b.face.append(b.a, .{ e.y, e.x, e.x + count, e.y + count });
}

fn soften(b: *Build, times: u32) !void {
    const p = b.pos.items;
    const sum = try b.a.alloc(V, p.len);
    defer b.a.free(sum);
    const num = try b.a.alloc(f32, p.len);
    defer b.a.free(num);
    var edges: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer edges.deinit(b.a);
    for (b.face.items) |f| for (0..4) |i| try edges.put(b.a, edgeKey(f[i], f[(i + 1) % 4]), {});
    for (0..times) |_| {
        @memset(sum, vec.all(0));
        @memset(num, 0);
        var it = edges.keyIterator();
        while (it.next()) |k| {
            const x: u32 = @intCast(k.* >> 32);
            const y: u32 = @truncate(k.*);
            const m = vec.scale(p[x] + p[y], 0.5);
            sum[x] += m;
            sum[y] += m;
            num[x] += 1;
            num[y] += 1;
        }
        for (p, sum, num) |*q, s, n| if (n > 0) {
            q.* = vec.mix(q.*, vec.scale(s, 1 / n), 0.6);
        };
    }
}

/// 角を丸めた箱。
pub fn box(a: Allocator, x: f32, y: f32, z: f32, round: f32) !Mesh {
    var b: Build = .{ .a = a };
    errdefer b.free();
    const r = @min(round, @min(x * 0.49, @min(y * 0.49, z * 0.49)));
    const Ctx = struct {
        h: [3]f32,
        r: f32,
        fn at(c: @This(), i: [3]usize) V {
            var o: [3]f32 = undefined;
            if (c.r <= 0) {
                for (0..3) |k| o[k] = if (i[k] == 0) -c.h[k] else c.h[k];
                return o;
            }
            var d: [3]f32 = undefined;
            for (0..3) |k| {
                d[k] = ([6]f32{ -1, -@tan(vec.pi / 8.0), 0, 0, @tan(vec.pi / 8.0), 1 })[i[k]];
                o[k] = (c.h[k] - c.r) * @as(f32, if (i[k] < 3) -1 else 1);
            }
            return @as(V, o) + vec.scale(vec.norm(d), c.r);
        }
    };
    try b.cube(if (r <= 0) 1 else 5, Ctx{ .h = .{ x / 2, y / 2, z / 2 }, .r = r });
    return b.finish();
}

/// 角を丸めた円柱か円すい。底が z=0。
pub fn cyl(a: Allocator, r: f32, h: f32, top: f32, seg: u32, round: f32) !Mesh {
    var b: Build = .{ .a = a };
    errdefer b.free();
    const q = @min(round, @min(h * 0.4, @max(@min(r, if (top == 0) r else top) * 0.4, 0.002)));
    const slope = vec.norm(v(top - r, h, 0)); // 側面の傾き
    var rows: std.ArrayList([2]f32) = .empty; // 半径と高さ
    defer rows.deinit(a);
    if (top > 1e-4) {
        for (0..4) |i| {
            const t = @as(f32, @floatFromInt(i)) / 3 * vec.pi / 2;
            const k, const l = .{ 1 - @sin(t), 1 - @cos(t) };
            try rows.append(a, .{ r + q * (-k + l * slope[0]), q * l * slope[1] });
        }
        for (0..4) |i| {
            const t = @as(f32, @floatFromInt(3 - i)) / 3 * vec.pi / 2;
            const k, const l = .{ 1 - @sin(t), 1 - @cos(t) };
            try rows.append(a, .{ top + q * (-k - l * slope[0]), h - q * l * slope[1] });
        }
    } else {
        try rows.append(a, .{ r, 0 });
        try rows.append(a, .{ @max(top, 1e-5), h });
    }
    for (rows.items) |w| for (0..seg) |i| {
        const t = std.math.tau * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(seg));
        _ = try b.vert(v(w[0] * @cos(t), w[0] * @sin(t), w[1]));
    };
    const lo = try b.vert(v(0, 0, 0));
    const hi = try b.vert(v(0, 0, h));
    const last: u32 = @intCast((rows.items.len - 1) * seg);
    for (0..seg) |at| {
        const i: u32 = @intCast(at);
        const j = (i + 1) % seg;
        try b.face.append(a, .{ lo, j, i, none });
        try b.face.append(a, .{ hi, last + i, last + j, none });
        for (0..rows.items.len - 1) |k0| {
            const k: u32 = @as(u32, @intCast(k0)) * seg;
            try b.face.append(a, .{ k + i, k + j, k + seg + j, k + seg + i });
        }
    }
    return b.finish();
}

pub fn torus(a: Allocator, R: f32, r: f32) !Mesh {
    var b: Build = .{ .a = a };
    errdefer b.free();
    const n, const m = .{ 40, 14 };
    for (0..n) |i| for (0..m) |j| {
        const s = std.math.tau * @as(f32, @floatFromInt(i)) / n;
        const t = std.math.tau * @as(f32, @floatFromInt(j)) / m;
        const q = R + r * @cos(t);
        _ = try b.vert(v(q * @cos(s), q * @sin(s), r * @sin(t)));
    };
    for (0..n) |i| for (0..m) |j| {
        const ni, const nj = .{ (i + 1) % n, (j + 1) % m };
        try b.face.append(a, .{ @intCast(i * m + j), @intCast(ni * m + j), @intCast(ni * m + nj), @intCast(i * m + nj) });
    };
    return b.finish();
}

/// 点をつないだ丸い管。両はしは閉じる。
pub fn tube(a: Allocator, pts: []const V, r: f32, sides: u32) !Mesh {
    var b: Build = .{ .a = a };
    errdefer b.free();
    var side = vec.all(0);
    for (pts, 0..) |p, i| {
        const before = pts[if (i == 0) 0 else i - 1];
        const after = pts[if (i + 1 == pts.len) i else i + 1];
        const d = vec.norm(vec.norm(after - p) * vec.all(if (i + 1 == pts.len or vec.len(after - p) < 1e-9) 0 else 1) +
            vec.norm(p - before) * vec.all(if (i == 0 or vec.len(p - before) < 1e-9) 0 else 1));
        if (i == 0) side = if (@abs(d[2]) < 0.9) vec.cross(d, v(0, 0, 1)) else vec.cross(d, v(1, 0, 0));
        side = vec.norm(side - vec.scale(d, vec.dot(side, d))); // ねじれないように向きを引きつぐ
        const up = vec.cross(d, side);
        for (0..sides) |k| {
            const t = std.math.tau * @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(sides));
            _ = try b.vert(p + vec.scale(side, r * @cos(t)) + vec.scale(up, r * @sin(t)));
        }
    }
    const lo = try b.vert(pts[0]);
    const hi = try b.vert(pts[pts.len - 1]);
    const last: u32 = @intCast((pts.len - 1) * sides);
    for (0..sides) |at| {
        const i: u32 = @intCast(at);
        const j = (i + 1) % sides;
        try b.face.append(a, .{ lo, j, i, none });
        try b.face.append(a, .{ hi, last + i, last + j, none });
        for (0..pts.len - 1) |k0| {
            const k: u32 = @as(u32, @intCast(k0)) * sides;
            try b.face.append(a, .{ k + i, k + j, k + sides + j, k + sides + i });
        }
    }
    return b.finish();
}

/// p から q まで、bulge の方向にふくらむ曲線の点。
pub fn arc(comptime n: usize, p: V, q: V, bulge: V) [n]V {
    const half = vec.scale(p + q, 0.5);
    const c = vec.scale(half + bulge, 2) - half;
    var o: [n]V = undefined;
    for (&o, 0..) |*x, i| {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, n - 1);
        x.* = vec.scale(p, (1 - t) * (1 - t)) + vec.scale(c, 2 * (1 - t) * t) + vec.scale(q, t * t);
    }
    return o;
}

fn check(m: Mesh, closed: bool) !void {
    const a = std.testing.allocator;
    defer m.deinit(a);
    var edges: std.AutoHashMapUnmanaged([2]u32, i32) = .empty;
    defer edges.deinit(a);
    var volume: f32 = 0;
    for (m.tri) |t| {
        for (t) |i| try std.testing.expect(i < m.pos.len);
        volume += vec.dot(m.pos[t[0]], vec.cross(m.pos[t[1]], m.pos[t[2]])) / 6;
        for (0..3) |i| {
            const x, const y = .{ t[i], t[(i + 1) % 3] };
            (try edges.getOrPutValue(a, .{ @min(x, y), @max(x, y) }, 0)).value_ptr.* += if (x < y) 1 else -1;
        }
    }
    for (m.nor) |n| try std.testing.expectApproxEqAbs(@as(f32, 1), vec.len(n), 1e-4);
    if (!closed) return;
    try std.testing.expect(volume > 0); // 面が外を向いている
    var it = edges.valueIterator();
    while (it.next()) |e| try std.testing.expectEqual(@as(i32, 0), e.*); // 穴がない
}

test "形はどれも閉じていて外を向く" {
    const a = std.testing.allocator;
    try check(try blob(a, .{ .a = 0.4, .b = 0.3, .c = 0.5, .n = 2.7, .taper = 0.1 }), true);
    try check(try blob(a, .{ .a = 0.4, .b = 0.3, .c = 0.5, .keep = .{ .above = 0.1 } }), false);
    try check(try blob(a, .{ .a = 0.45, .b = 0.4, .c = 0.39, .n = 2.7, .cuts = 34, .thick = 0.045, .offset = -0.4, .soften = 5, .keep = .{ .hair = .{ .b = 0.4, .fringe = 0.15, .side = 0.03, .back = -0.1 } } }), true);
    try check(try box(a, 1, 2, 0.5, 0.05), true);
    try check(try box(a, 1, 2, 0.5, 0), true);
    try check(try cyl(a, 0.2, 0.5, 0.1, 40, 0.015), true);
    try check(try cyl(a, 0.13, 0.34, 0.005, 40, 0.015), true);
    try check(try torus(a, 0.5, 0.1), true);
    try check(try tube(a, &arc(12, v(0, 0, 0), v(0.3, 0, 0.5), v(0, 0.1, 0)), 0.06, 16), true);
    try check(try tube(a, &.{ v(0, 0, 0), v(0, 0, 0), v(0, 0, 0) }, 0.06, 8), false); // 点が重なっていても止まらない
}
