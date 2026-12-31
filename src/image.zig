//! 2次元の絵。文字、図形、拡大縮小、重ね合わせ。
const std = @import("std");
const font = @import("font.zig");
const Allocator = std.mem.Allocator;
pub const Rgb = [3]u8;
pub const P = [2]f32;

pub fn byte(x: f32) u8 {
    return @intFromFloat(std.math.clamp(x, 0, 255) + 0.5);
}
fn f(x: anytype) f32 {
    return @floatFromInt(x);
}

/// 透ける絵。色には、あらかじめ濃さをかけてある (0〜1)。
pub const Art = struct {
    w: u32,
    h: u32,
    px: [][4]f32,

    pub fn init(a: Allocator, w: u32, h: u32) !Art {
        const px = try a.alloc([4]f32, @as(usize, w) * h);
        @memset(px, .{ 0, 0, 0, 0 });
        return .{ .w = w, .h = h, .px = px };
    }
    pub fn at(m: Art, x: usize, y: usize) *[4]f32 {
        return &m.px[y * m.w + x];
    }
    fn cover(m: Art, x: usize, y: usize, c: Rgb, k: f32) void {
        if (k <= 0) return;
        const p = m.at(x, y);
        for (0..3) |i| p[i] = p[i] * (1 - k) + f(c[i]) / 255 * k;
        p[3] = p[3] * (1 - k) + k;
    }
    /// 別の絵を重ねる。
    pub fn paste(m: Art, o: Art, x0: i32, y0: i32) void {
        for (0..o.h) |y| for (0..o.w) |x| {
            const tx, const ty = .{ x0 + @as(i32, @intCast(x)), y0 + @as(i32, @intCast(y)) };
            if (tx < 0 or ty < 0 or tx >= m.w or ty >= m.h) continue;
            const q = o.at(x, y).*;
            const p = m.at(@intCast(tx), @intCast(ty));
            for (0..4) |i| p[i] = p[i] * (1 - q[3]) + q[i];
        };
    }
    /// 角の丸い四角。
    pub fn card(m: Art, x0: f32, y0: f32, x1: f32, y1: f32, r: f32, c: Rgb, k: f32) void {
        for (0..m.h) |y| for (0..m.w) |x| {
            const px, const py = .{ f(x) + 0.5, f(y) + 0.5 };
            const dx = @max(@max(x0 + r - px, px - (x1 - r)), 0);
            const dy = @max(@max(y0 + r - py, py - (y1 - r)), 0);
            const inside = @max(@max(x0 - px, px - x1), @max(y0 - py, py - y1));
            const d = if (dx > 0 and dy > 0) @sqrt(dx * dx + dy * dy) - r else inside;
            m.cover(x, y, c, std.math.clamp(0.5 - d, 0, 1) * k);
        };
    }
    /// 三角。
    pub fn triangle(m: Art, t: [3]P, c: Rgb, k: f32) void {
        const sub = 4;
        const top = @min(t[0][1], @min(t[1][1], t[2][1]));
        const low = @max(t[0][1], @max(t[1][1], t[2][1]));
        var y: usize = @intFromFloat(std.math.clamp(top, 0, f(m.h)));
        const end: usize = @intFromFloat(std.math.clamp(@ceil(low), 0, f(m.h)));
        while (y < end) : (y += 1) {
            var span: [sub][2]f32 = undefined;
            var x0: f32 = 1e9;
            var x1: f32 = -1e9;
            for (&span, 0..) |*s, i| {
                const at_y = f(y) + (f(i) + 0.5) / sub;
                s.* = .{ 1e9, -1e9 };
                for (0..3) |e| {
                    const a, const b = .{ t[e], t[(e + 1) % 3] };
                    if ((a[1] <= at_y) == (b[1] <= at_y)) continue;
                    const x = a[0] + (b[0] - a[0]) * (at_y - a[1]) / (b[1] - a[1]);
                    s[0] = @min(s[0], x);
                    s[1] = @max(s[1], x);
                }
                x0 = @min(x0, s[0]);
                x1 = @max(x1, s[1]);
            }
            if (x1 <= 0 or x0 >= f(m.w)) continue;
            for (@intFromFloat(@max(0, x0))..@intFromFloat(@min(f(m.w), @ceil(x1)))) |x| {
                var sum: f32 = 0;
                for (span) |s| sum += @max(0, @min(s[1], f(x) + 1) - @max(s[0], f(x)));
                m.cover(x, y, c, sum / sub * k);
            }
        }
    }
    pub const Anchor = enum { middle, left, right };
    /// 1行の文字。y は、middle なら文字の高さの真ん中、ほかは文字の足元。edge でふちをつける。
    pub fn text(m: Art, ft: *font.Font, s: []const u8, size: f32, x: f32, y: f32, anchor: Anchor, c: Rgb, edge: f32, ec: Rgb) !void {
        const wide = try ft.width(s, size);
        const left = x - switch (anchor) {
            .middle => wide / 2,
            .left => 0,
            .right => wide,
        };
        const foot = if (anchor == .middle) y + 0.436 * size else y;
        for ([_]bool{ true, false }) |rim| { // 先に全部のふち、その上に文字
            if (rim and edge <= 0) continue;
            var pen = left;
            var it = (std.unicode.Utf8View.init(s) catch return error.BadText).iterator();
            while (it.nextCodepoint()) |cp| {
                const g = try ft.glyph(cp, 10);
                try m.stamp(g.lines, size, pen, foot, if (rim) edge else 0, if (rim) ec else c);
                pen += g.advance * size;
            }
        }
    }
    /// 輪郭からの距離で、なめらかに塗る。grow だけ太らせる。
    fn stamp(m: Art, lines: []const font.Line, size: f32, x: f32, y: f32, grow: f32, c: Rgb) !void {
        if (lines.len == 0) return;
        var lo: P = .{ 1e9, 1e9 };
        var hi: P = .{ -1e9, -1e9 };
        for (lines) |l| for (l) |p| {
            const q = P{ x + p[0] * size, y - p[1] * size };
            for (0..2) |i| {
                lo[i] = @min(lo[i], q[i]);
                hi[i] = @max(hi[i], q[i]);
            }
        };
        const pad = grow + 1;
        const x0: usize = @intFromFloat(std.math.clamp(@floor(lo[0] - pad), 0, f(m.w)));
        const x1: usize = @intFromFloat(std.math.clamp(@ceil(hi[0] + pad), 0, f(m.w)));
        const y0: usize = @intFromFloat(std.math.clamp(@floor(lo[1] - pad), 0, f(m.h)));
        const y1: usize = @intFromFloat(std.math.clamp(@ceil(hi[1] + pad), 0, f(m.h)));
        for (y0..y1) |py| for (x0..x1) |px| {
            const qx, const qy = .{ f(px) + 0.5, f(py) + 0.5 };
            var near: f32 = 1e18;
            var wind: i32 = 0;
            for (lines) |l| {
                const ax, const ay = .{ x + l[0][0] * size, y - l[0][1] * size };
                const bx, const by = .{ x + l[1][0] * size, y - l[1][1] * size };
                const dx, const dy = .{ bx - ax, by - ay };
                const ll = dx * dx + dy * dy;
                const k = if (ll > 0) std.math.clamp(((qx - ax) * dx + (qy - ay) * dy) / ll, 0, 1) else 0;
                const ex, const ey = .{ qx - ax - dx * k, qy - ay - dy * k };
                near = @min(near, ex * ex + ey * ey);
                if ((ay <= qy) != (by <= qy) and ax + dx * (qy - ay) / dy > qx) wind += if (dy > 0) 1 else -1;
            }
            const d = @sqrt(near);
            m.cover(px, py, c, std.math.clamp(0.5 + grow + (if (wind != 0) d else -d), 0, 1));
        };
    }
    /// 反時計回りに回す。はみ出さないように紙を広げる。
    pub fn rotated(m: Art, a: Allocator, deg: f32) !Art {
        const r = deg * std.math.pi / 180;
        const c, const s = .{ @cos(r), @sin(r) };
        const w, const h = .{ f(m.w), f(m.h) };
        const o = try init(a, @intFromFloat(@ceil(@abs(w * c) + @abs(h * s))), @intFromFloat(@ceil(@abs(w * s) + @abs(h * c))));
        for (0..o.h) |y| for (0..o.w) |x| {
            const dx, const dy = .{ f(x) + 0.5 - f(o.w) / 2, f(y) + 0.5 - f(o.h) / 2 };
            const sx = dx * c - dy * s + w / 2 - 0.5;
            const sy = dx * s + dy * c + h / 2 - 0.5;
            if (sx < -1 or sy < -1 or sx > w or sy > h) continue;
            var sum: [4]f32 = .{ 0, 0, 0, 0 };
            const bx, const by = .{ @floor(sx), @floor(sy) };
            for (0..4) |j| for (0..4) |i| {
                const qx, const qy = .{ bx + f(i) - 1, by + f(j) - 1 };
                if (qx < 0 or qy < 0 or qx >= w or qy >= h) continue;
                const k = cubic(sx - qx) * cubic(sy - qy);
                for (&sum, m.at(@intFromFloat(qx), @intFromFloat(qy))) |*v, p| v.* += p * k;
            };
            for (o.at(x, y), sum) |*p, v| p.* = std.math.clamp(v, 0, 1);
        };
        return o;
    }
    pub fn resized(m: Art, a: Allocator, w: u32, h: u32) !Art {
        const o = try init(a, w, h);
        try resample([4]f32, a, m.px, m.w, m.h, o.px, w, h, .{ 0, 0, f(m.w), f(m.h) }, .cubic);
        for (o.px) |*p| for (p) |*v| {
            v.* = std.math.clamp(v.*, 0, 1);
        };
        return o;
    }
};

/// 透けない絵。
pub const Photo = struct {
    w: u32,
    h: u32,
    px: []Rgb,

    pub fn init(a: Allocator, w: u32, h: u32) !Photo {
        return .{ .w = w, .h = h, .px = try a.alloc(Rgb, @as(usize, w) * h) };
    }
    pub fn at(m: Photo, x: usize, y: usize) *Rgb {
        return &m.px[y * m.w + x];
    }
    pub fn paste(m: Photo, o: Art, x0: i32, y0: i32) void {
        for (0..o.h) |y| {
            const ty = y0 + @as(i32, @intCast(y));
            if (ty < 0 or ty >= m.h) continue;
            for (0..o.w) |x| {
                const tx = x0 + @as(i32, @intCast(x));
                const q = o.at(x, y).*;
                if (tx < 0 or tx >= m.w or q[3] <= 0) continue;
                const p = m.at(@intCast(tx), @intCast(ty));
                for (0..3) |i| p[i] = byte(f(p[i]) * (1 - q[3]) + q[i] * 255);
            }
        }
    }
    /// box の中を、w×h に引きのばす。
    pub fn resized(m: Photo, a: Allocator, w: u32, h: u32, box: [4]f32, k: Kernel) !Photo {
        const o = try init(a, w, h);
        try resample(Rgb, a, m.px, m.w, m.h, o.px, w, h, box, k);
        return o;
    }
};

pub const Kernel = enum { cubic, lanczos };
fn cubic(x: f32) f32 {
    const t = @abs(x);
    if (t < 1) return ((1.5 * t - 2.5) * t) * t + 1;
    if (t < 2) return (((t - 5) * t + 8) * t - 4) * -0.5;
    return 0;
}
fn sinc(x: f32) f32 {
    return if (x == 0) 1 else @sin(x * std.math.pi) / (x * std.math.pi);
}
fn kern(k: Kernel, x: f32) f32 {
    return switch (k) {
        .cubic => cubic(x),
        .lanczos => if (@abs(x) < 3) sinc(x) * sinc(x / 3) else 0,
    };
}
/// 縦横に分けて引きのばす。小さくするときは、まわりをまとめてならす。
fn resample(comptime T: type, a: Allocator, from: []const T, fw: u32, fh: u32, to: []T, w: u32, h: u32, box: [4]f32, k: Kernel) !void {
    const n = @typeInfo(T).array.len;
    const Vf = @Vector(n, f32);
    const Taps = struct { first: usize, w: []f32 };
    const plan = struct {
        fn plan(al: Allocator, size: u32, out: u32, lo: f32, hi: f32, q: Kernel) ![]Taps {
            const step = (hi - lo) / f(out);
            const wide = @max(1, step);
            const reach = wide * @as(f32, if (q == .cubic) 2 else 3);
            const o = try al.alloc(Taps, out);
            for (o, 0..) |*t, i| {
                const c = lo + (f(i) + 0.5) * step;
                const x0: usize = @intFromFloat(@max(0, @floor(c - reach + 0.5)));
                const x1: usize = @min(size, @as(usize, @intFromFloat(@max(0, @floor(c + reach + 0.5)))));
                const ws = try al.alloc(f32, @max(1, x1 -| x0));
                var sum: f32 = 0;
                for (ws, 0..) |*v, j| {
                    v.* = kern(q, (f(x0 + j) + 0.5 - c) / wide);
                    sum += v.*;
                }
                for (ws) |*v| v.* /= if (sum == 0) 1 else sum;
                t.* = .{ .first = @min(x0, size - 1), .w = ws };
            }
            return o;
        }
    }.plan;
    var arena: std.heap.ArenaAllocator = .init(a);
    defer arena.deinit();
    const al = arena.allocator();
    const xs = try plan(al, fw, w, box[0], box[2], k);
    const ys = try plan(al, fh, h, box[1], box[3], k);
    const get = struct {
        fn get(p: T) Vf {
            if (@typeInfo(T).array.child == f32) return p;
            var o: [n]f32 = undefined;
            for (&o, p) |*x, y| x.* = @floatFromInt(y);
            return o;
        }
    }.get;
    const top = ys[0].first;
    const low = ys[h - 1].first + ys[h - 1].w.len;
    const mid = try al.alloc(Vf, (low - top) * w);
    for (top..low) |y| {
        const row = from[y * fw ..][0..fw];
        for (xs, 0..) |t, x| {
            var sum: Vf = @splat(0);
            for (row[t.first..][0..t.w.len], t.w) |p, q| sum += get(p) * @as(Vf, @splat(q));
            mid[(y - top) * w + x] = sum;
        }
    }
    const line = try al.alloc(Vf, w);
    for (ys, 0..) |t, y| {
        @memset(line, @splat(0));
        for (t.w, 0..) |q, j| for (line, mid[(t.first + j - top) * w ..][0..w]) |*o, p| {
            o.* += p * @as(Vf, @splat(q));
        };
        for (to[y * w ..][0..w], line) |*o, v| {
            const u: [n]f32 = v;
            for (o, u) |*x, q| x.* = if (@typeInfo(T).array.child == f32) q else byte(q);
        }
    }
}

test "同じ大きさに引きのばしても変わらない" {
    const a = std.testing.allocator;
    const m = try Photo.init(a, 7, 5);
    defer a.free(m.px);
    for (m.px, 0..) |*p, i| p.* = .{ @intCast(i * 7), @intCast(255 - i), 9 };
    for ([_]Kernel{ .cubic, .lanczos }) |k| {
        const o = try m.resized(a, 7, 5, .{ 0, 0, 7, 5 }, k);
        defer a.free(o.px);
        try std.testing.expectEqualSlices(Rgb, m.px, o.px);
        const big = try m.resized(a, 31, 2, .{ 0.5, 0, 6.5, 5 }, k);
        a.free(big.px);
    }
}
