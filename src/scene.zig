//! 場面。物の親子関係、質感、照明を持ち、1コマごとに光をたどれる形へまとめる。
const std = @import("std");
const vec = @import("vec.zig");
const mesh = @import("mesh.zig");
const bvh = @import("bvh.zig");
const trace = @import("trace.zig");
const font = @import("font.zig");
const V = vec.V;
const M = vec.M;
const Allocator = std.mem.Allocator;

pub const Id = u32;
pub const world: Id = std.math.maxInt(u32);
pub const zero: V = .{ 0, 0, 0 };

pub const Blob = mesh.Blob;
pub const Shape = union(enum) {
    box: [4]f32, // 幅、奥行き、高さ、角の丸み
    cyl: Cyl,
    blob: Blob,
    torus: [2]f32,
    tube: struct { pts: []const V, r: f32 },
    text: struct { s: []const u8, depth: f32 },
    pub const Cyl = struct { r: f32, h: f32, top: ?f32 = null, seg: u32 = 40, round: f32 = 0.015 };
};
pub const Paint = struct { color: []const u8 = "white", rough: f32 = 0.45, glow: f32 = 0, coat: f32 = 0, metal: f32 = 0, glass: bool = false };

const names = std.StaticStringMap([]const u8).initComptime(.{
    .{ "white", "#f4f1ea" },  .{ "black", "#23232a" },  .{ "gray", "#8d9199" },  .{ "red", "#e2483d" },
    .{ "orange", "#f08a3c" }, .{ "yellow", "#f7c945" }, .{ "green", "#5fae5b" }, .{ "mint", "#8fd6bd" },
    .{ "sky", "#7cc4ee" },    .{ "blue", "#3f72d9" },   .{ "navy", "#2f3f6b" },  .{ "purple", "#8b6fd1" },
    .{ "pink", "#f39ab5" },   .{ "brown", "#7a4b30" },  .{ "beige", "#e3c9a2" }, .{ "wood", "#c08a55" },
    .{ "skin", "#f6c9a4" },   .{ "tan", "#d99a6c" },    .{ "dark", "#8a5a3c" },
});

/// 色の名前か "#rrggbb"。0〜255 の3つにする。
pub fn code(color: []const u8) error{BadColor}![3]u8 {
    var s = names.get(color) orelse color;
    if (std.mem.startsWith(u8, s, "#")) s = s[1..];
    if (s.len != 6 and s.len != 8) return error.BadColor;
    var o: [3]u8 = undefined;
    for (&o, 0..) |*x, i| x.* = std.fmt.parseInt(u8, s[i * 2 ..][0..2], 16) catch return error.BadColor;
    return o;
}
/// 光の計算で使う、まっすぐな明るさ。
pub fn rgb(color: []const u8) error{BadColor}!V {
    var o: [3]f32 = undefined;
    for (&o, try code(color)) |*x, b| {
        const c = @as(f32, @floatFromInt(b)) / 255;
        x.* = if (c <= 0.04045) c / 12.92 else std.math.pow(f32, (c + 0.055) / 1.055, 2.4);
    }
    return o;
}

/// 形の倉庫。同じ形は1回だけ作り、全部の場面で使い回す。
pub const Library = struct {
    a: Allocator,
    font: ?*font.Font = null,
    nodes: std.ArrayList(trace.Node) = .empty,
    tris: std.ArrayList(trace.Tri) = .empty,
    shapes: std.ArrayList(Entry) = .empty,
    known: std.StringHashMapUnmanaged(u32) = .empty,

    pub const Entry = struct { root: u32, lo: V, hi: V };

    pub fn deinit(l: *Library) void {
        l.nodes.deinit(l.a);
        l.tris.deinit(l.a);
        l.shapes.deinit(l.a);
        var it = l.known.keyIterator();
        while (it.next()) |k| l.a.free(k.*);
        l.known.deinit(l.a);
    }
    pub fn get(l: *Library, s: Shape) !u32 {
        var w: std.Io.Writer.Allocating = .init(l.a);
        defer w.deinit();
        try pour(&w.writer, s);
        if (l.known.get(w.written())) |i| return i;
        const m = switch (s) {
            .box => |b| try mesh.box(l.a, b[0], b[1], b[2], b[3]),
            .cyl => |c| try mesh.cyl(l.a, c.r, c.h, c.top orelse c.r, c.seg, c.round),
            .blob => |b| try mesh.blob(l.a, b),
            .torus => |t| try mesh.torus(l.a, t[0], t[1]),
            .tube => |t| try mesh.tube(l.a, t.pts, t.r, 12),
            .text => |t| (try font.solid(l.a, l.font orelse return error.NoFont, t.s, t.depth)).mesh,
        };
        defer m.deinit(l.a);
        const b: [2]V = if (m.pos.len > 0) m.bounds() else .{ zero, zero };
        const root = try bvh.shape(l.a, &l.nodes, &l.tris, m);
        const key = try w.toOwnedSlice();
        errdefer l.a.free(key);
        try l.shapes.append(l.a, .{ .root = root, .lo = b[0], .hi = b[1] });
        const id: u32 = @intCast(l.shapes.items.len - 1);
        try l.known.put(l.a, key, id);
        return id;
    }
};

/// 値を中身まで全部書き出す。同じ形かどうかを見分けるのに使う。
fn pour(w: *std.Io.Writer, x: anytype) !void {
    const T = @TypeOf(x);
    switch (@typeInfo(T)) {
        .@"struct" => |s| inline for (s.field_names) |n| try pour(w, @field(x, n)),
        .@"union" => {
            try w.writeByte(@backingInt(x));
            switch (x) {
                inline else => |v| try pour(w, v),
            }
        },
        .optional => {
            try w.writeByte(@intFromBool(x != null));
            if (x) |v| try pour(w, v);
        },
        .array => for (x) |v| try pour(w, v),
        .vector => |v| try pour(w, @as([v.len]v.child, x)),
        .pointer => {
            try w.writeInt(u64, x.len, .little);
            for (x) |v| try pour(w, v);
        },
        .float => try w.writeInt(@Int(.unsigned, @bitSizeOf(T)), @bitCast(x), .little),
        .int => try w.writeInt(T, x, .little),
        .bool => try w.writeByte(@intFromBool(x)),
        .void => {},
        else => @compileError("書き出せない型: " ++ @typeName(T)),
    }
}

/// ぐにゃっと曲がる腕と足。1コマごとに形を作り直す。
pub const Bend = struct { pts: [12]V = @splat(zero), r: f32 };

pub const Node = struct {
    up: Id,
    at: V,
    turn: V, // ラジアン
    size: V = .{ 1, 1, 1 },
    hidden: bool = false,
    shadow: bool = true,
    kind: union(enum) { empty, shape: u32, bend: *Bend } = .empty,
    mat: u32 = 0,
};

pub const Scene = struct {
    a: Allocator, // この場面が終わったら全部片づける (arena)
    lib: *Library,
    nodes: std.ArrayList(Node) = .empty,
    mats: std.ArrayList(trace.Mat) = .empty,
    lights: std.ArrayList(trace.Light) = .empty,
    sky: trace.Sky = .{ .low = .{ 0, 0, 0 }, .high = .{ 0, 0, 0 }, .ramp = 0 },
    cam: trace.Camera = std.mem.zeroes(trace.Camera),
    trouble: []const u8 = "", // 台本のまちがいを知らせる言葉

    pub fn color(s: *Scene, c: []const u8) !V {
        return rgb(c) catch {
            s.trouble = try std.fmt.allocPrint(s.a, "色「{s}」はありません", .{c});
            return error.BadStory;
        };
    }
    pub fn mat(s: *Scene, p: Paint) !u32 {
        const c = try s.color(p.color);
        const m: trace.Mat = .{ .base = c, .rough = p.rough, .glow = p.glow, .coat = p.coat, .metal = p.metal, .glass = if (p.glass) 1 else 0 };
        for (s.mats.items, 0..) |x, i| if (std.meta.eql(x, m)) return @intCast(i);
        try s.mats.append(s.a, m);
        return @intCast(s.mats.items.len - 1);
    }
    fn new(s: *Scene, n: Node) !Id {
        try s.nodes.append(s.a, n);
        return @intCast(s.nodes.items.len - 1);
    }
    /// 形のない、まとめ役。
    pub fn empty(s: *Scene, up: Id, at: V, deg: V) !Id {
        return s.new(.{ .up = up, .at = at, .turn = vec.scale(deg, vec.pi / 180.0) });
    }
    pub fn add(s: *Scene, up: Id, shape: Shape, at: V, deg: V, p: Paint) !Id {
        return s.new(.{ .up = up, .at = at, .turn = vec.scale(deg, vec.pi / 180.0), .kind = .{ .shape = try s.lib.get(shape) }, .mat = try s.mat(p) });
    }
    pub fn tube(s: *Scene, up: Id, pts: []const V, r: f32, p: Paint) !Id {
        return s.add(up, .{ .tube = .{ .pts = pts, .r = r } }, zero, zero, p);
    }
    pub fn bend(s: *Scene, up: Id, r: f32, p: Paint) !*Bend {
        const b = try s.a.create(Bend);
        b.* = .{ .r = r };
        _ = try s.new(.{ .up = up, .at = zero, .turn = zero, .kind = .{ .bend = b }, .mat = try s.mat(p) });
        return b;
    }
    /// 幅と高さにちょうど収まる大きさで文字を置く。
    pub fn fit(s: *Scene, up: Id, text: []const u8, wide: f32, high: f32, at: V, deg: V, depth: f32, p: Paint) !void {
        if (text.len == 0) return;
        const id = try s.lib.get(.{ .text = .{ .s = text, .depth = 1 } });
        const e = s.lib.shapes.items[id];
        const d = e.hi - e.lo;
        if (d[0] <= 0 or d[1] <= 0) return;
        const k = @min(wide / d[0], high / d[1]);
        _ = try s.new(.{ .up = up, .at = at, .turn = vec.scale(deg, vec.pi / 180.0), .size = .{ k, k, depth }, .kind = .{ .shape = id }, .mat = try s.mat(p) });
    }
    pub fn node(s: *Scene, i: Id) *Node {
        return &s.nodes.items[i];
    }

    pub const Lamp = struct { at: V, to: V = zero, power: f32, color: []const u8 = "white", size: f32 = 1 };
    /// 丸い面の照明。power はワット。
    pub fn area(s: *Scene, l: Lamp) !void {
        const r = l.size / 2;
        try s.lights.append(s.a, .{ .kind = trace.Light.disk, .size = r, .at = l.at, .dir = vec.norm(l.to - l.at), .glow = vec.scale(try s.color(l.color), l.power / (vec.pi * vec.pi * r * r)) });
    }
    /// 太陽。angle は見かけの大きさ (度)。
    pub fn sun(s: *Scene, at: V, power: f32, c: []const u8, angle: f32) !void {
        const cz = @cos(vec.rad(angle) / 2);
        try s.lights.append(s.a, .{ .kind = trace.Light.sun, .size = cz, .at = at, .dir = vec.norm(-at), .glow = vec.scale(try s.color(c), power / (vec.pi * (1 - cz * cz))) });
    }
    /// 1色、または上下2色の空。
    pub fn setSky(s: *Scene, low: []const u8, high: ?[]const u8, strength: f32) !void {
        s.sky = .{ .low = vec.scale(try s.color(low), strength), .high = vec.scale(try s.color(high orelse low), strength), .ramp = if (high != null) 0.55 else 0 };
    }

    pub fn matrices(s: *const Scene, a: Allocator) ![]M {
        const o = try a.alloc(M, s.nodes.items.len);
        for (s.nodes.items, o) |n, *m| { // 親はかならず先に作られている
            m.* = M.place(n.at, n.turn, n.size);
            if (n.up != world) m.* = o[n.up].mul(m.*);
        }
        return o;
    }
};

/// 1コマぶんのデータ。倉庫の中身に、このコマだけの腕や足と、物の並びを足す。
pub const Frame = struct {
    insts: []trace.Inst,
    top: u32,
    keep_nodes: usize, // ここから後ろは、このコマだけのもの
    keep_tris: usize,

    pub fn make(s: *Scene, a: Allocator) !Frame {
        const lib = s.lib;
        const kn, const kt = .{ lib.nodes.items.len, lib.tris.items.len };
        errdefer {
            lib.nodes.shrinkRetainingCapacity(kn);
            lib.tris.shrinkRetainingCapacity(kt);
        }
        const ms = try s.matrices(a);
        var insts: std.ArrayList(trace.Inst) = .empty;
        var boxes: std.ArrayList(bvh.Box) = .empty;
        for (s.nodes.items, ms) |n, m| {
            if (n.hidden or n.kind == .empty) continue;
            const inv = m.inverse() orelse continue; // つぶれて見えないもの
            var e: Library.Entry = undefined;
            switch (n.kind) {
                .shape => |i| e = lib.shapes.items[i],
                .bend => |b| {
                    const g = try mesh.tube(a, &b.pts, b.r, 14);
                    const box = g.bounds();
                    e = .{ .root = try bvh.shape(lib.a, &lib.nodes, &lib.tris, g), .lo = box[0], .hi = box[1] };
                },
                .empty => unreachable,
            }
            var box: bvh.Box = .{};
            for (0..8) |k| box.add(m.point(.{ if (k & 1 == 0) e.lo[0] else e.hi[0], if (k & 2 == 0) e.lo[1] else e.hi[1], if (k & 4 == 0) e.lo[2] else e.hi[2] }));
            if (!std.math.isFinite(@reduce(.Add, box.lo + box.hi))) continue;
            try insts.append(a, .{ .inv = inv, .root = e.root, .mat = n.mat, .shadow = if (n.shadow) 1 else 0 });
            try boxes.append(a, box);
        }
        const ids = try a.alloc(u32, insts.items.len);
        const top = try bvh.build(lib.a, &lib.nodes, boxes.items, ids, 1, 0);
        const o = try a.alloc(trace.Inst, ids.len);
        for (o, ids) |*x, i| x.* = insts.items[i];
        return .{ .insts = o, .top = top, .keep_nodes = kn, .keep_tris = kt };
    }
    /// このコマだけのものを捨てる。
    pub fn drop(f: Frame, s: *Scene) void {
        s.lib.nodes.shrinkRetainingCapacity(f.keep_nodes);
        s.lib.tris.shrinkRetainingCapacity(f.keep_tris);
    }
    /// CPU でそのまま使える形。
    pub fn view(f: *const Frame, s: *Scene, w: u32, h: u32, seed: u32) trace.Scene {
        return .{
            .nodes = @intFromPtr(s.lib.nodes.items.ptr),
            .tris = @intFromPtr(s.lib.tris.items.ptr),
            .insts = @intFromPtr(f.insts.ptr),
            .mats = @intFromPtr(s.mats.items.ptr),
            .lights = @intFromPtr(s.lights.items.ptr),
            .n_lights = @intCast(s.lights.items.len),
            .top = f.top,
            .w = w,
            .h = h,
            .cam = s.cam,
            .sky = s.sky,
            .seed = seed,
        };
    }
};

test "値が少しでもちがえば、別の形として作る" {
    var l: Library = .{ .a = std.testing.allocator };
    defer l.deinit();
    const wedge = struct {
        fn wedge(a: f32) Shape {
            return .{ .blob = .{ .a = 1, .b = 1, .c = 1, .cuts = 8, .thick = 0.02, .keep = .{ .wedge = .{ a, a + 1 } } } };
        }
    }.wedge;
    try std.testing.expect(try l.get(wedge(0)) != try l.get(wedge(1)));
    try std.testing.expect(try l.get(wedge(1)) == try l.get(wedge(1)));
}
