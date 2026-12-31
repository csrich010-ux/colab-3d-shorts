//! 1コマを絵にする。NVIDIA の GPU があれば GPU で、なければ CPU の全部のコアで動く。
const std = @import("std");
const scene = @import("scene.zig");
const trace = @import("trace.zig");
const denoise = @import("denoise.zig");
const Cuda = @import("cuda.zig").Cuda;
const Allocator = std.mem.Allocator;

pub const Rgb = [3]u8;
pub const Look = struct { w: u32, h: u32, samples: u32, smooth: bool = true };

pub const Renderer = struct {
    a: Allocator,
    look: Look,
    gpu: ?Cuda = null,
    threads: usize = 1,
    px: []trace.Pixel = &.{},
    guide: []denoise.Guide = &.{},
    glow: [2][]denoise.Glow = .{ &.{}, &.{} },

    pub fn init(a: Allocator, look: Look, use_gpu: bool) !Renderer {
        var r: Renderer = .{ .a = a, .look = look };
        errdefer r.deinit();
        const n = @as(usize, look.w) * look.h;
        if (use_gpu) r.gpu = Cuda.init(a, look) catch |e| blk: {
            if (e != error.NoGpu) std.log.warn("GPU を使えないので CPU で動かします ({t})", .{e});
            break :blk null;
        };
        if (r.gpu == null) {
            r.threads = std.Thread.getCpuCount() catch 1;
            r.px = try a.alloc(trace.Pixel, n);
            r.guide = try a.alloc(denoise.Guide, n);
            r.glow[0] = try a.alloc(denoise.Glow, n);
            r.glow[1] = try a.alloc(denoise.Glow, n);
        }
        return r;
    }
    pub fn deinit(r: *Renderer) void {
        if (r.gpu) |*g| g.deinit();
        r.a.free(r.px);
        r.a.free(r.guide);
        r.a.free(r.glow[0]);
        r.a.free(r.glow[1]);
    }
    pub fn name(r: *const Renderer) []const u8 {
        return if (r.gpu) |*g| g.name() else "CPU";
    }

    pub fn draw(r: *Renderer, s: *scene.Scene, out: []Rgb) !void {
        var arena: std.heap.ArenaAllocator = .init(r.a);
        defer arena.deinit();
        const f = try scene.Frame.make(s, arena.allocator());
        defer f.drop(s);
        const sc = f.view(s, r.look.w, r.look.h, 0);
        if (r.gpu) |*g| return g.draw(sc, s.lib.nodes.items, s.lib.tris.items, f.insts, s.mats.items, s.lights.items, out);
        @memset(r.px, std.mem.zeroes(trace.Pixel));
        try r.rows(&sc, tracing);
        var j: denoise.Job = .{ .w = sc.w, .h = sc.h, .px = @intFromPtr(r.px.ptr), .guide = @intFromPtr(r.guide.ptr), .a = @intFromPtr(r.glow[0].ptr), .b = @intFromPtr(r.glow[1].ptr), .out = @intFromPtr(out.ptr), .stride = 1 };
        try r.rows(&j, each(denoise.prepare));
        if (r.look.smooth) for (denoise.strides) |k| {
            j.stride = k;
            try r.rows(&j, each(denoise.smooth));
            std.mem.swap(u64, &j.a, &j.b);
        };
        try r.rows(&j, each(denoise.finish));
    }
    fn tracing(r: *Renderer, sc: *const trace.Scene, y: u32) void {
        for (0..sc.w) |x| trace.add(&r.px[@as(usize, y) * sc.w + x], trace.pixel(sc, @intCast(x), y, 0, r.look.samples));
    }
    fn each(comptime f: anytype) fn (*Renderer, *const denoise.Job, u32) void {
        return struct {
            fn row(_: *Renderer, j: *const denoise.Job, y: u32) void {
                for (0..j.w) |x| f(j, @intCast(x), @intCast(y));
            }
        }.row;
    }
    /// 1行ずつ、全部のコアで分けあう。
    fn rows(r: *Renderer, job: anytype, comptime f: anytype) !void {
        var next: std.atomic.Value(u32) = .init(0);
        const Work = struct {
            fn run(q: *Renderer, j: @TypeOf(job), line: *std.atomic.Value(u32)) void {
                while (true) {
                    const y = line.fetchAdd(1, .monotonic);
                    if (y >= q.look.h) return;
                    f(q, j, y);
                }
            }
        };
        const crew = try r.a.alloc(std.Thread, r.threads - 1);
        defer r.a.free(crew);
        var n: usize = 0;
        for (crew) |*t| {
            t.* = std.Thread.spawn(.{}, Work.run, .{ r, job, &next }) catch break; // 増やせなくても、残りで続ける
            n += 1;
        }
        Work.run(r, job, &next);
        for (crew[0..n]) |t| t.join();
    }
};

test "何コマ描いても、メモリーを使い残さず、同じ絵になる" {
    const a = std.testing.allocator;
    var lib: scene.Library = .{ .a = a };
    defer lib.deinit();
    var arena: std.heap.ArenaAllocator = .init(a);
    defer arena.deinit();
    var s: scene.Scene = .{ .a = arena.allocator(), .lib = &lib };
    _ = try s.add(scene.world, .{ .box = .{ 9, 9, 0.1, 0 } }, .{ 0, 0, -0.05 }, scene.zero, .{ .color = "mint" });
    _ = try s.add(scene.world, .{ .blob = .{ .a = 0.5, .b = 0.5, .c = 0.5 } }, .{ 0, 0, 0.5 }, scene.zero, .{ .color = "red", .coat = 1 });
    _ = try s.add(scene.world, .{ .blob = .{ .a = 0.7, .b = 0.7, .c = 0.7 } }, .{ 0, 0, 0.5 }, scene.zero, .{ .glass = true });
    try s.area(.{ .at = .{ 2, -3, 4 }, .power = 200 });
    try s.setSky("sky", "blue", 0.5);
    s.cam = .{ .at = .{ 0, -4, 1 }, .x = .{ 1, 0, 0 }, .y = .{ 0, 0, 1 }, .z = .{ 0, -1, 0 }, .half = 0.4, .focus = 3.5, .lens = 0.01 };
    var r = try Renderer.init(a, .{ .w = 48, .h = 40, .samples = 4 }, false);
    defer r.deinit();
    var one: [48 * 40]Rgb = undefined;
    var two: [48 * 40]Rgb = undefined;
    try r.draw(&s, &one);
    const nodes, const tris = .{ lib.nodes.items.len, lib.tris.items.len };
    for (0..5) |_| try r.draw(&s, &two);
    try std.testing.expectEqualSlices(Rgb, &one, &two);
    try std.testing.expectEqual(nodes, lib.nodes.items.len);
    try std.testing.expectEqual(tris, lib.tris.items.len);
    var light: usize = 0;
    for (one) |p| light += p[0];
    try std.testing.expect(light > 48 * 40 * 20);
}
