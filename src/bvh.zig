//! 三角形や物を箱でまとめて、光が当たる所を速くさがせるようにする。
const std = @import("std");
const vec = @import("vec.zig");
const trace = @import("trace.zig");
const Mesh = @import("mesh.zig").Mesh;
const V = vec.V;
const Allocator = std.mem.Allocator;

pub const Box = struct {
    lo: V = vec.all(std.math.inf(f32)),
    hi: V = vec.all(-std.math.inf(f32)),
    pub fn add(b: *Box, p: V) void {
        b.lo = @min(b.lo, p);
        b.hi = @max(b.hi, p);
    }
    pub fn join(b: *Box, o: Box) void {
        b.lo = @min(b.lo, o.lo);
        b.hi = @max(b.hi, o.hi);
    }
    fn area(b: Box) f32 {
        const d = b.hi - b.lo;
        return if (d[0] < 0) 0 else d[0] * d[1] + d[1] * d[2] + d[2] * d[0];
    }
};

const Tree = struct {
    a: Allocator,
    nodes: *std.ArrayList(trace.Node),
    boxes: []const Box,
    ids: []u32,
    most: u32,
    first: u32, // 中身の番号に足す数

    fn whole(t: Tree, b: usize, e: usize) Box {
        var o: Box = .{};
        for (t.ids[b..e]) |i| o.join(t.boxes[i]);
        return o;
    }
    fn build(t: Tree, b: usize, e: usize, depth: u32) Allocator.Error!u32 {
        if (e - b <= t.most) return trace.leaf(t.first + @as(u32, @intCast(b)), @intCast(e - b));
        var mid = (b + e) / 2;
        var c: Box = .{};
        for (t.ids[b..e]) |i| c.add(vec.scale(t.boxes[i].lo + t.boxes[i].hi, 0.5));
        const size: [3]f32 = c.hi - c.lo;
        const lo: [3]f32 = c.lo;
        var best: f32 = std.math.inf(f32);
        var axis: usize = 3;
        var cut: f32 = 0;
        const bins = 16;
        if (depth < 40) for (0..3) |ax| {
            if (!(size[ax] > 1e-12)) continue;
            var box: [bins]Box = @splat(.{});
            var num: [bins]f32 = @splat(0);
            for (t.ids[b..e]) |i| {
                const k = t.bin(i, ax, lo[ax], size[ax], bins);
                box[k].join(t.boxes[i]);
                num[k] += 1;
            }
            var right: [bins]f32 = undefined;
            var o: Box = .{};
            var n: f32 = 0;
            var k: usize = bins - 1;
            while (k > 0) : (k -= 1) {
                o.join(box[k]);
                n += num[k];
                right[k] = o.area() * n;
            }
            o = .{};
            n = 0;
            for (0..bins - 1) |q| {
                o.join(box[q]);
                n += num[q];
                const cost = o.area() * n + right[q + 1];
                if (cost < best) {
                    best = cost;
                    axis = ax;
                    cut = @floatFromInt(q + 1);
                }
            }
        };
        if (axis < 3) {
            var k = b;
            for (b..e) |i| if (t.bin(t.ids[i], axis, lo[axis], size[axis], bins) < @as(usize, @intFromFloat(cut))) {
                std.mem.swap(u32, &t.ids[i], &t.ids[k]);
                k += 1;
            };
            if (k > b and k < e) mid = k;
        }
        const at: u32 = @intCast(t.nodes.items.len);
        try t.nodes.append(t.a, undefined);
        const x, const y = .{ t.whole(b, mid), t.whole(mid, e) };
        const kid = [2]u32{ try t.build(b, mid, depth + 1), try t.build(mid, e, depth + 1) };
        t.nodes.items[at] = .{ .lo = .{ x.lo, y.lo }, .hi = .{ x.hi, y.hi }, .kid = kid };
        return at;
    }
    fn bin(t: Tree, i: u32, ax: usize, lo: f32, size: f32, bins: f32) usize {
        const b = t.boxes[i];
        const c: [3]f32 = vec.scale(b.lo + b.hi, 0.5);
        return @intFromFloat(@min(bins - 1, @max(0, (c[ax] - lo) / size * bins)));
    }
};

/// 箱の並びをまとめる。ids は中身の順番に並べ替わる。戻り値はいちばん上の番号。
pub fn build(a: Allocator, nodes: *std.ArrayList(trace.Node), boxes: []const Box, ids: []u32, most: u32, first: u32) !u32 {
    for (ids, 0..) |*x, i| x.* = @intCast(i);
    if (boxes.len == 0) return trace.leaf(0, 0);
    const t: Tree = .{ .a = a, .nodes = nodes, .boxes = boxes, .ids = ids, .most = most, .first = first };
    return t.build(0, ids.len, 0);
}

/// 形を1つ登録する。
pub fn shape(a: Allocator, nodes: *std.ArrayList(trace.Node), tris: *std.ArrayList(trace.Tri), m: Mesh) !u32 {
    const boxes = try a.alloc(Box, m.tri.len);
    defer a.free(boxes);
    const ids = try a.alloc(u32, m.tri.len);
    defer a.free(ids);
    for (boxes, m.tri) |*b, t| {
        b.* = .{};
        for (t) |i| b.add(m.pos[i]);
    }
    const first: u32 = @intCast(tris.items.len);
    const root = try build(a, nodes, boxes, ids, 4, first);
    try tris.ensureUnusedCapacity(a, ids.len);
    for (ids) |i| {
        const t = m.tri[i];
        const p = m.pos[t[0]];
        tris.appendAssumeCapacity(.{ .p = p, .a = m.pos[t[1]] - p, .b = m.pos[t[2]] - p, .n = .{ m.nor[t[0]], m.nor[t[1]], m.nor[t[2]] } });
    }
    return root;
}

test "総当たりと同じ所に当たる" {
    const a = std.testing.allocator;
    const mesh = @import("mesh.zig");
    var nodes: std.ArrayList(trace.Node) = .empty;
    defer nodes.deinit(a);
    var tris: std.ArrayList(trace.Tri) = .empty;
    defer tris.deinit(a);
    var insts: [12]trace.Inst = undefined;
    var boxes: [12]Box = undefined;
    const ms = [_]Mesh{ try mesh.blob(a, .{ .a = 0.4, .b = 0.3, .c = 0.5, .n = 2.7 }), try mesh.box(a, 0.6, 0.2, 0.9, 0.05), try mesh.torus(a, 0.4, 0.1) };
    defer for (ms) |m| m.deinit(a);
    var roots: [3]u32 = undefined;
    for (ms, &roots) |m, *r| r.* = try shape(a, &nodes, &tris, m);
    var prng = std.Random.DefaultPrng.init(3);
    const r = prng.random();
    const f = struct {
        fn f(q: std.Random) f32 {
            return q.float(f32) * 2 - 1;
        }
    }.f;
    var mats: [12]vec.M = undefined;
    for (&insts, &boxes, &mats, 0..) |*i, *b, *w, k| {
        w.* = vec.M.place(.{ 2 * f(r), 2 * f(r), 2 * f(r) }, .{ 3 * f(r), 3 * f(r), 3 * f(r) }, .{ 1.2 + f(r), 1.2 + f(r), if (k == 5) -1 else 1.2 + f(r) });
        i.* = .{ .inv = w.inverse().?, .root = roots[k % 3], .mat = 0, .shadow = 1 };
        b.* = .{};
        for (ms[k % 3].pos) |p| b.add(w.point(p));
    }
    var ids: [12]u32 = undefined;
    const top = try build(a, &nodes, &boxes, &ids, 1, 0);
    var sorted: [12]trace.Inst = undefined;
    for (&sorted, ids) |*s, i| s.* = insts[i];
    var s: trace.Scene = undefined;
    s.nodes = @intFromPtr(nodes.items.ptr);
    s.tris = @intFromPtr(tris.items.ptr);
    s.insts = @intFromPtr(&sorted);
    s.top = top;
    var hits: usize = 0;
    for (0..3000) |_| {
        const o = vec.v(4 * f(r), 4 * f(r), 4 * f(r));
        const d = vec.norm(vec.v(2 * f(r), 2 * f(r), 2 * f(r)) - o);
        var best: f32 = 1e30;
        for (mats, 0..) |w, k| for (ms[k % 3].tri) |t| {
            const p, const x, const y = .{ w.point(ms[k % 3].pos[t[0]]), w.point(ms[k % 3].pos[t[1]]), w.point(ms[k % 3].pos[t[2]]) };
            const g = vec.cross(x - p, y - p);
            const q = vec.dot(g, d);
            if (q == 0) continue;
            const z = vec.dot(g, p - o) / q;
            if (z <= 0 or z >= best) continue;
            const c = o + vec.scale(d, z);
            if (vec.dot(vec.cross(x - p, c - p), g) >= 0 and vec.dot(vec.cross(y - x, c - x), g) >= 0 and vec.dot(vec.cross(p - y, c - y), g) >= 0) best = z;
        };
        const h = trace.find(&s, o, d, 1e30, false);
        if (best < 1e29) hits += 1;
        try std.testing.expect(@abs(h.t - best) <= 1e-3 * @max(1, best) or (h.t > 1e29 and best > 1e29));
        try std.testing.expectEqual(best < 1e29, trace.find(&s, o, d, 1e30, true).inst != std.math.maxInt(u32));
    }
    try std.testing.expect(hits > 500);
}
