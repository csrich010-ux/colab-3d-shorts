//! ざらつきを消す。形・色・奥行きの切れ目を見て、同じ面の中だけをならす。
//! CPU と GPU で同じ関数を使う。1画素ずつ呼ぶ。
const std = @import("std");
const vec = @import("vec.zig");
const trace = @import("trace.zig");
const V = vec.V;

pub const Guide = extern struct { albedo: [3]f32, depth: f32, normal: [3]f32, slope: f32 };
pub const Glow = extern struct { e: [3]f32, noise: f32 }; // 色を割った光の量と、そのばらつき
pub const Job = extern struct {
    w: u32,
    h: u32,
    px: u64, // trace.Pixel
    guide: u64,
    a: u64, // Glow。a から b へならす
    b: u64,
    out: u64, // 仕上がりの RGB (0〜255)
    stride: u32,
    pad: u32 = 0,

    inline fn item(j: *const Job, comptime T: type, from: u64, x: i32, y: i32) *T {
        const i = @as(u64, @intCast(y)) * j.w + @as(u64, @intCast(x));
        return trace.ptr(T, from, i);
    }
    inline fn inside(j: *const Job, x: i32, y: i32) bool {
        return x >= 0 and y >= 0 and x < @as(i32, @intCast(j.w)) and y < @as(i32, @intCast(j.h));
    }
};
pub const strides = [_]u32{ 1, 2, 4, 8, 16 };

inline fn mean(p: *const trace.Pixel) V {
    return vec.scale(.{ p.color[0], p.color[1], p.color[2] }, 1 / p.albedo[3]);
}
inline fn under(a: [3]f32) V {
    return @as(V, a) + vec.all(0.02);
}

/// 1回目: 平均を出し、面の色で割る。ひとつだけ飛びぬけて明るい点はおさえる。
pub fn prepare(j: *const Job, x: i32, y: i32) void {
    const p = j.item(trace.Pixel, j.px, x, y);
    const k = 1 / p.albedo[3];
    const g = j.item(Guide, j.guide, x, y);
    g.* = .{ .albedo = .{ p.albedo[0] * k, p.albedo[1] * k, p.albedo[2] * k }, .depth = p.normal[3] * k, .normal = .{ p.normal[0] * k, p.normal[1] * k, p.normal[2] * k }, .slope = 0 };
    var c = mean(p);
    const l = trace.lum(c);
    var top: f32 = 0;
    var near: f32 = 1e30;
    var far: f32 = 0;
    var dy: i32 = -1;
    while (dy <= 1) : (dy += 1) {
        var dx: i32 = -1;
        while (dx <= 1) : (dx += 1) {
            if ((dx == 0 and dy == 0) or !j.inside(x + dx, y + dy)) continue;
            const q = j.item(trace.Pixel, j.px, x + dx, y + dy);
            top = @max(top, trace.lum(mean(q)));
            const z = q.normal[3] / q.albedo[3];
            near = @min(near, @abs(z - g.depth));
            far = @max(far, @abs(z - g.depth));
        }
    }
    g.slope = @min(far, near * 3 + 0.002 * g.depth); // 面のかたむき
    if (l > top * 1.3 + 0.02) c = vec.scale(c, (top * 1.3 + 0.02) / l);
    const u = under(g.albedo);
    const b = trace.lum(u);
    const e = c / u;
    const spread = @max(p.color[3] * k - l * l, 0) * k / (b * b);
    j.item(Glow, j.a, x, y).* = .{ .e = e, .noise = spread };
}

/// 2回目から: 間をあけながら広い範囲をならす。
pub fn smooth(j: *const Job, x: i32, y: i32) void {
    const g = j.item(Guide, j.guide, x, y).*;
    const c = j.item(Glow, j.a, x, y).*;
    // まわりのばらつきの平均
    var noise: f32 = 0;
    var total: f32 = 0;
    var dy: i32 = -1;
    while (dy <= 1) : (dy += 1) {
        var dx: i32 = -1;
        while (dx <= 1) : (dx += 1) {
            if (!j.inside(x + dx, y + dy)) continue;
            const w = 1 / @as(f32, @floatFromInt(@as(i32, 1) << @intCast(@abs(dx) + @abs(dy))));
            noise += w * j.item(Glow, j.a, x + dx, y + dy).noise;
            total += w;
        }
    }
    const lc = trace.lum(c.e);
    const tol = 1 / (3.0 * @sqrt(noise / total) + 0.004 * lc + 1e-4);
    const s: i32 = @intCast(j.stride);
    const kernel = [3]f32{ 0.375, 0.25, 0.0625 };
    var sum = vec.scale(@as(V, c.e), kernel[0] * kernel[0]);
    var var_sum = c.noise * kernel[0] * kernel[0] * kernel[0] * kernel[0];
    var w_sum = kernel[0] * kernel[0];
    dy = -2;
    while (dy <= 2) : (dy += 1) {
        var dx: i32 = -2;
        while (dx <= 2) : (dx += 1) {
            const qx, const qy = .{ x + dx * s, y + dy * s };
            if ((dx == 0 and dy == 0) or !j.inside(qx, qy)) continue;
            const h = j.item(Guide, j.guide, qx, qy);
            const q = j.item(Glow, j.a, qx, qy);
            const dn = @as(V, h.normal) - @as(V, g.normal);
            const da = @as(V, h.albedo) - @as(V, g.albedo);
            const reach: f32 = @floatFromInt((@abs(dx) + @abs(dy)) * j.stride);
            const cost = vec.dot(dn, dn) * 22 + vec.dot(da, da) * 160 +
                @abs(h.depth - g.depth) / (g.slope * reach + 0.004 * g.depth) +
                @abs(trace.lum(q.e) - lc) * tol;
            const w = kernel[@abs(dx)] * kernel[@abs(dy)] * trace.expOf(-cost);
            sum += vec.scale(q.e, w);
            var_sum += w * w * q.noise;
            w_sum += w;
        }
    }
    j.item(Glow, j.b, x, y).* = .{ .e = vec.scale(sum, 1 / w_sum), .noise = var_sum / (w_sum * w_sum) };
}

/// 最後: 面の色をかけて、画面の色にする。
pub fn finish(j: *const Job, x: i32, y: i32) void {
    const g = j.item(Guide, j.guide, x, y);
    const c = @as(V, j.item(Glow, j.a, x, y).e) * under(g.albedo);
    const o = trace.ptr([3]u8, j.out, @as(u64, @intCast(y)) * j.w + @as(u64, @intCast(x)));
    inline for (0..3) |i| {
        const v = @max(c[i], 0) * 0.92018765; // 少し暗くする (2 の -0.12 乗)
        const s = if (v <= 0.0031308) v * 12.92 else 1.055 * trace.exp2Of(trace.log2Of(v) / 2.4) - 0.055;
        o[i] = @intFromFloat(@min(s, 1) * 255 + 0.5);
    }
}
