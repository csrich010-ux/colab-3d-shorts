//! NVIDIA の GPU で動かす。ドライバーに入っている libcuda を、実行中に読みこんで使う。
const std = @import("std");
const trace = @import("trace.zig");
const denoise = @import("denoise.zig");
const Look = @import("render.zig").Look;
const Allocator = std.mem.Allocator;

const Ptr = u64;
const Handle = ?*anyopaque;
const Api = struct {
    cuInit: *const fn (c_uint) callconv(.c) c_int,
    cuDeviceGet: *const fn (*c_int, c_int) callconv(.c) c_int,
    cuDeviceGetName: *const fn ([*]u8, c_int, c_int) callconv(.c) c_int,
    cuCtxCreate_v2: *const fn (*Handle, c_uint, c_int) callconv(.c) c_int,
    cuCtxDestroy_v2: *const fn (Handle) callconv(.c) c_int,
    cuModuleLoadDataEx: *const fn (*Handle, [*:0]const u8, c_uint, [*]const c_int, [*]const ?*anyopaque) callconv(.c) c_int,
    cuModuleGetFunction: *const fn (*Handle, Handle, [*:0]const u8) callconv(.c) c_int,
    cuMemAlloc_v2: *const fn (*Ptr, usize) callconv(.c) c_int,
    cuMemFree_v2: *const fn (Ptr) callconv(.c) c_int,
    cuMemcpyHtoD_v2: *const fn (Ptr, *const anyopaque, usize) callconv(.c) c_int,
    cuMemcpyDtoH_v2: *const fn (*anyopaque, Ptr, usize) callconv(.c) c_int,
    cuMemsetD8_v2: *const fn (Ptr, u8, usize) callconv(.c) c_int,
    cuLaunchKernel: *const fn (Handle, c_uint, c_uint, c_uint, c_uint, c_uint, c_uint, c_uint, c_uint, ?[*]const ?*const anyopaque, ?*anyopaque) callconv(.c) c_int,
    cuGetErrorName: *const fn (c_int, *?[*:0]const u8) callconv(.c) c_int,
};
const program: [:0]const u8 = @embedFile("kernel.ptx");

/// GPU の中の置き場所。足りなくなったら大きく取り直す。
const Room = struct { at: Ptr = 0, size: usize = 0 };

pub const Cuda = struct {
    lib: std.DynLib,
    api: Api,
    look: Look,
    label: [128]u8,
    ctx: Handle = null,
    render: Handle = null,
    prepare: Handle = null,
    smooth: Handle = null,
    finish: Handle = null,
    rooms: std.EnumArray(Kind, Room) = .initFill(.{}),

    const Kind = enum { scene, nodes, tris, insts, mats, lights, px, guide, glow0, glow1, out, job };

    pub fn init(a: Allocator, look: Look) !Cuda {
        var lib = std.DynLib.open("libcuda.so.1") catch return error.NoGpu;
        errdefer lib.close();
        var c: Cuda = .{ .lib = lib, .api = undefined, .look = look, .label = @splat(0) };
        inline for (comptime std.meta.fieldNames(Api)) |n| @field(c.api, n) = lib.lookup(@FieldType(Api, n), n) orelse return error.OldDriver;
        var dev: c_int = 0;
        if (c.api.cuInit(0) != 0 or c.api.cuDeviceGet(&dev, 0) != 0) return error.NoGpu;
        try c.ok(c.api.cuDeviceGetName(&c.label, 127, dev));
        try c.ok(c.api.cuCtxCreate_v2(&c.ctx, 4, dev)); // 4: 待つあいだ CPU を休ませる
        errdefer _ = c.api.cuCtxDestroy_v2(c.ctx);
        const log = try a.alloc(u8, 1 << 16);
        defer a.free(log);
        @memset(log, 0);
        const keys = [_]c_int{ 5, 6 }; // エラーの文章の置き場所と長さ
        const vals = [_]?*anyopaque{ log.ptr, @ptrFromInt(log.len) };
        var module: Handle = null;
        c.ok(c.api.cuModuleLoadDataEx(&module, program.ptr, keys.len, &keys, &vals)) catch |e| {
            std.log.err("{s}", .{std.mem.sliceTo(log, 0)});
            return e;
        };
        inline for (.{ "render", "prepare", "smooth", "finish" }) |n| try c.ok(c.api.cuModuleGetFunction(&@field(c, n), module, n));
        return c;
    }
    pub fn deinit(c: *Cuda) void {
        _ = c.api.cuCtxDestroy_v2(c.ctx); // 中の置き場所も全部いっしょに消える
        c.lib.close();
    }
    pub fn name(c: *const Cuda) []const u8 {
        return std.mem.sliceTo(&c.label, 0);
    }
    fn ok(c: *const Cuda, code: c_int) !void {
        if (code == 0) return;
        var why: ?[*:0]const u8 = null;
        _ = c.api.cuGetErrorName(code, &why);
        std.log.err("GPU: {s} ({d})", .{ why orelse "?", code });
        return if (code == 2) error.GpuOutOfMemory else error.GpuFailed;
    }
    fn room(c: *Cuda, k: Kind, size: usize) !Ptr {
        const r = c.rooms.getPtr(k);
        if (r.size < size or r.size == 0) {
            if (r.at != 0) _ = c.api.cuMemFree_v2(r.at);
            r.* = .{};
            const want = @max(256, size + size / 2);
            try c.ok(c.api.cuMemAlloc_v2(&r.at, want));
            r.size = want;
        }
        return r.at;
    }
    fn send(c: *Cuda, k: Kind, data: []const u8) !Ptr {
        const p = try c.room(k, data.len);
        if (data.len > 0) try c.ok(c.api.cuMemcpyHtoD_v2(p, data.ptr, data.len));
        return p;
    }
    /// args は u32 か u64 だけ。GPU 側の引数と同じ大きさでないと、こわれた値を読んでしまう。
    fn launch(c: *Cuda, f: Handle, args: anytype) !void {
        var values = args;
        var list: [args.len]?*const anyopaque = undefined;
        inline for (&list, 0..) |*p, i| {
            const T = @TypeOf(args[i]);
            if (T != u32 and T != u64) @compileError("GPU に渡せない型: " ++ @typeName(T));
            p.* = @ptrCast(&values[i]);
        }
        try c.ok(c.api.cuLaunchKernel(f, (c.look.w + 7) / 8, (c.look.h + 7) / 8, 1, 8, 8, 1, 0, 0, &list, null));
    }

    pub fn draw(c: *Cuda, view: trace.Scene, nodes: []const trace.Node, tris: []const trace.Tri, insts: []const trace.Inst, mats: []const trace.Mat, lights: []const trace.Light, out: [][3]u8) !void {
        const bytes = std.mem.sliceAsBytes;
        var s = view;
        s.nodes = try c.send(.nodes, bytes(nodes));
        s.tris = try c.send(.tris, bytes(tris));
        s.insts = try c.send(.insts, bytes(insts));
        s.mats = try c.send(.mats, bytes(mats));
        s.lights = try c.send(.lights, bytes(lights));
        const sp = try c.send(.scene, std.mem.asBytes(&s));
        const n = @as(usize, c.look.w) * c.look.h;
        const px = try c.room(.px, n * @sizeOf(trace.Pixel));
        try c.ok(c.api.cuMemsetD8_v2(px, 0, n * @sizeOf(trace.Pixel)));
        var first: u32 = 0;
        while (first < c.look.samples) { // 1回を短くして、画面や他の仕事を止めない
            const count: u32 = @min(8, c.look.samples - first); // 型を書かないと小さい型になり、GPU がごみまで読んでしまう
            try c.launch(c.render, .{ sp, px, @as(u32, first), count });
            first += count;
        }
        var j: denoise.Job = .{
            .w = s.w,
            .h = s.h,
            .px = px,
            .guide = try c.room(.guide, n * @sizeOf(denoise.Guide)),
            .a = try c.room(.glow0, n * @sizeOf(denoise.Glow)),
            .b = try c.room(.glow1, n * @sizeOf(denoise.Glow)),
            .out = try c.room(.out, n * 3),
            .stride = 1,
        };
        try c.step(c.prepare, &j);
        if (c.look.smooth) for (denoise.strides) |k| {
            j.stride = k;
            try c.step(c.smooth, &j);
            std.mem.swap(u64, &j.a, &j.b);
        };
        try c.step(c.finish, &j);
        try c.ok(c.api.cuMemcpyDtoH_v2(out.ptr, j.out, n * 3));
    }
    fn step(c: *Cuda, f: Handle, j: *const denoise.Job) !void {
        const p = try c.send(.job, std.mem.asBytes(j));
        try c.launch(f, .{p});
    }
};
