//! 日本語フォント (Noto Sans CJK) を読んで、文字の形を取り出す。
//! 字幕の絵にも、立体の文字にも、同じ形を使う。
const std = @import("std");
const vec = @import("vec.zig");
const Mesh = @import("mesh.zig").Mesh;
const Allocator = std.mem.Allocator;

pub const P = [2]f32;
pub const Line = [2]P;
/// 1文字の輪郭。単位は文字の大きさを1としたもの。上が +y。
pub const Glyph = struct { lines: []const Line, advance: f32 };

pub const Error = error{ BadFont, OutOfMemory };

pub const Font = struct {
    a: Allocator,
    d: []const u8,
    cff: usize = 0,
    cmap: usize = 0,
    hmtx: usize = 0,
    n_metrics: usize = 0,
    em: f32 = 1000,
    ascent: f32 = 1.16,
    descent: f32 = -0.288,
    chars: Index = .{},
    gsubrs: Index = .{},
    fds: Index = .{},
    fdselect: usize = 0,
    cache: std.AutoHashMapUnmanaged(u64, Glyph) = .empty,

    const Index = struct { count: usize = 0, size: usize = 1, offs: usize = 0, data: usize = 0, end: usize = 0 };

    fn u(f: *const Font, comptime T: type, i: usize) Error!T {
        const n = @divExact(@typeInfo(T).int.bits, 8);
        if (i > f.d.len or f.d.len - i < n) return error.BadFont;
        return std.mem.readInt(T, f.d[i..][0..n], .big);
    }

    /// a はまとめて片づけるもの (arena) を渡す。
    pub fn init(a: Allocator, data: []const u8) Error!Font {
        var f: Font = .{ .a = a, .d = data };
        var at: usize = 0;
        if (try f.u(u32, 0) == 0x74746366) at = try f.u(u32, 12); // ttc の1番目 (日本語)
        const n = try f.u(u16, at + 4);
        var hhea: usize = 0;
        for (0..n) |i| {
            const r = at + 12 + i * 16;
            const off = try f.u(u32, r + 8);
            switch (try f.u(u32, r)) {
                0x43464620 => f.cff = off,
                0x636d6170 => f.cmap = off,
                0x686d7478 => f.hmtx = off,
                0x68686561 => hhea = off,
                0x68656164 => f.em = @floatFromInt(try f.u(u16, off + 18)),
                else => {},
            }
        }
        if (f.cff == 0 or f.cmap == 0 or f.hmtx == 0 or hhea == 0 or f.em == 0) return error.BadFont;
        f.ascent = @as(f32, @floatFromInt(try f.u(i16, hhea + 4))) / f.em;
        f.descent = @as(f32, @floatFromInt(try f.u(i16, hhea + 6))) / f.em;
        f.n_metrics = try f.u(u16, hhea + 34);
        if (f.n_metrics == 0) return error.BadFont;
        const m = f.cmap;
        f.cmap = 0;
        for (0..try f.u(u16, m + 2)) |i| {
            const off = m + try f.u(u32, m + 4 + i * 8 + 4);
            if (try f.u(u16, off) == 12) f.cmap = off;
        }
        if (f.cmap == 0) return error.BadFont;
        const names = try f.index(f.cff + try f.u(u8, f.cff + 2));
        const tops = try f.index(names.end);
        const strings = try f.index(tops.end);
        f.gsubrs = try f.index(strings.end);
        const top = try f.entry(tops, 0);
        var v: [2]f64 = undefined;
        if (!try f.dict(top, 17, &v)) return error.BadFont;
        f.chars = try f.index(f.cff + try whole(v[0]));
        if (!try f.dict(top, 1236, &v)) return error.BadFont;
        f.fds = try f.index(f.cff + try whole(v[0]));
        if (!try f.dict(top, 1237, &v)) return error.BadFont;
        f.fdselect = f.cff + try whole(v[0]);
        return f;
    }
    fn whole(x: f64) Error!usize {
        if (!(x >= 0 and x < 1e9)) return error.BadFont;
        return @intFromFloat(x);
    }
    fn index(f: *const Font, at: usize) Error!Index {
        const n: usize = try f.u(u16, at);
        if (n == 0) return .{ .end = at + 2 };
        var x: Index = .{ .count = n, .size = try f.u(u8, at + 2), .offs = at + 3 };
        if (x.size == 0 or x.size > 4) return error.BadFont;
        x.data = x.offs + (n + 1) * x.size - 1;
        x.end = x.data + try f.offset(x, n);
        return x;
    }
    fn offset(f: *const Font, x: Index, i: usize) Error!usize {
        var o: usize = 0;
        for (0..x.size) |k| o = o << 8 | try f.u(u8, x.offs + i * x.size + k);
        return o;
    }
    fn entry(f: *const Font, x: Index, i: usize) Error![]const u8 {
        if (i >= x.count) return error.BadFont;
        const b, const e = .{ x.data + try f.offset(x, i), x.data + try f.offset(x, i + 1) };
        if (b > e or e > f.d.len) return error.BadFont;
        return f.d[b..e];
    }
    /// 設定の表から、番号 op の値を取り出す。
    fn dict(_: *const Font, s: []const u8, op: u16, out: *[2]f64) Error!bool {
        var st: [48]f64 = undefined;
        var n: usize = 0;
        var i: usize = 0;
        while (i < s.len) {
            const b = s[i];
            i += 1;
            var x: f64 = 0;
            if (b <= 21) {
                var o: u16 = b;
                if (b == 12) {
                    if (i >= s.len) return error.BadFont;
                    o = 1200 + @as(u16, s[i]);
                    i += 1;
                }
                if (o == op) {
                    if (n == 0) return error.BadFont;
                    out.* = .{ st[0], if (n > 1) st[1] else 0 };
                    return true;
                }
                n = 0;
                continue;
            } else if (b == 28 or b == 29) {
                const k: usize = if (b == 28) 2 else 4;
                if (i + k > s.len) return error.BadFont;
                x = if (k == 2) @floatFromInt(std.mem.readInt(i16, s[i..][0..2], .big)) else @floatFromInt(std.mem.readInt(i32, s[i..][0..4], .big));
                i += k;
            } else if (b == 30) { // 小数。今は使わない値なので読み飛ばす
                while (i < s.len) {
                    i += 1;
                    if (s[i - 1] & 15 == 15) break;
                }
            } else if (b >= 32 and b <= 246) x = @as(f64, @floatFromInt(b)) - 139 else if (b >= 247 and b <= 254) {
                if (i >= s.len) return error.BadFont;
                const w: f64 = @floatFromInt(s[i]);
                i += 1;
                x = if (b < 251) (@as(f64, @floatFromInt(b)) - 247) * 256 + w + 108 else -(@as(f64, @floatFromInt(b)) - 251) * 256 - w - 108;
            } else return error.BadFont;
            if (n >= st.len) return error.BadFont;
            st[n] = x;
            n += 1;
        }
        return false;
    }

    fn number(f: *const Font, cp: u32) Error!u32 {
        var lo: usize = 0;
        var hi: usize = try f.u(u32, f.cmap + 12);
        while (lo < hi) {
            const m = (lo + hi) / 2;
            const r = f.cmap + 16 + m * 12;
            const s = try f.u(u32, r);
            if (cp < s) hi = m else if (cp > try f.u(u32, r + 4)) lo = m + 1 else return try f.u(u32, r + 8) + (cp - s);
        }
        return 0;
    }
    fn family(f: *const Font, g: u32) Error!usize {
        if (try f.u(u8, f.fdselect) == 0) return try f.u(u8, f.fdselect + 1 + g);
        const n = try f.u(u16, f.fdselect + 1);
        var lo: usize = 0;
        var hi: usize = n;
        while (hi - lo > 1) {
            const m = (lo + hi) / 2;
            if (try f.u(u16, f.fdselect + 3 + m * 3) <= g) lo = m else hi = m;
        }
        return try f.u(u8, f.fdselect + 3 + lo * 3 + 2);
    }

    /// fine は曲線の細かさ。
    pub fn glyph(f: *Font, cp: u21, fine: u8) Error!Glyph {
        const key = @as(u64, fine) << 32 | cp;
        if (f.cache.get(key)) |g| return g;
        const id = try f.number(cp);
        const adv = try f.u(u16, f.hmtx + @min(id, f.n_metrics - 1) * 4);
        var pen: Pen = .{ .f = f, .fine = fine };
        var v: [2]f64 = undefined;
        const fd = try f.entry(f.fds, try f.family(id));
        if (try f.dict(fd, 18, &v)) {
            const at = f.cff + try whole(v[1]);
            const size = try whole(v[0]);
            if (at > f.d.len or f.d.len - at < size) return error.BadFont;
            if (try f.dict(f.d[at..][0..size], 19, &v)) pen.subrs = try f.index(at + try whole(v[0]));
        }
        _ = try pen.run(try f.entry(f.chars, id), 0);
        try pen.close();
        for (pen.lines.items) |*l| for (l) |*p| {
            p.* = .{ p[0] / f.em, p[1] / f.em };
        };
        const g: Glyph = .{ .lines = pen.lines.items, .advance = @as(f32, @floatFromInt(adv)) / f.em };
        try f.cache.put(f.a, key, g);
        return g;
    }

    /// 1行の長さ。
    pub fn width(f: *Font, text: []const u8, size: f32) Error!f32 {
        var it = (std.unicode.Utf8View.init(text) catch return error.BadFont).iterator();
        var x: f32 = 0;
        while (it.nextCodepoint()) |c| x += (try f.glyph(c, 8)).advance * size;
        return x;
    }
};

/// 文字の形を描く命令を読む。
const Pen = struct {
    f: *Font,
    fine: u8,
    subrs: Font.Index = .{},
    st: [64]f32 = undefined,
    n: usize = 0,
    hints: usize = 0,
    first: bool = true,
    p: P = .{ 0, 0 },
    start: P = .{ 0, 0 },
    steps: usize = 0,
    lines: std.ArrayList(Line) = .empty,

    fn close(q: *Pen) !void {
        if (q.p[0] != q.start[0] or q.p[1] != q.start[1]) try q.lines.append(q.f.a, .{ q.p, q.start });
    }
    fn move(q: *Pen, dx: f32, dy: f32) !void {
        try q.close();
        q.p = .{ q.p[0] + dx, q.p[1] + dy };
        q.start = q.p;
    }
    fn line(q: *Pen, dx: f32, dy: f32) !void {
        const to: P = .{ q.p[0] + dx, q.p[1] + dy };
        try q.lines.append(q.f.a, .{ q.p, to });
        q.p = to;
    }
    fn curve(q: *Pen, d: [6]f32) !void {
        const a = q.p;
        const b: P = .{ a[0] + d[0], a[1] + d[1] };
        const c: P = .{ b[0] + d[2], b[1] + d[3] };
        const e: P = .{ c[0] + d[4], c[1] + d[5] };
        for (1..@as(usize, q.fine) + 1) |i| {
            const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(q.fine));
            const s = 1 - t;
            var to: P = undefined;
            for (0..2) |k| to[k] = s * s * s * a[k] + 3 * s * s * t * b[k] + 3 * s * t * t * c[k] + t * t * t * e[k];
            if (i == q.fine) to = e;
            try q.lines.append(q.f.a, .{ q.p, to });
            q.p = to;
        }
    }
    /// 最初の命令には、文字幅が余分についていることがある。
    fn skipWidth(q: *Pen, want: usize) []f32 {
        const b: usize = if (q.first and q.n > want) 1 else 0;
        q.first = false;
        return q.st[b..q.n];
    }
    fn hint(q: *Pen) void {
        const b: usize = if (q.first and q.n % 2 == 1) 1 else 0;
        q.first = false;
        q.hints += (q.n - b) / 2;
        q.n = 0;
    }
    fn run(q: *Pen, s: []const u8, depth: usize) Error!bool {
        if (depth > 10) return error.BadFont;
        var i: usize = 0;
        while (i < s.len) {
            q.steps += 1;
            if (q.steps > 200000) return error.BadFont;
            const b = s[i];
            i += 1;
            if (b >= 32 or b == 28) {
                var x: f32 = 0;
                const need: usize = if (b == 28) 2 else if (b < 247) 0 else if (b < 255) 1 else 4;
                if (s.len - i < need) return error.BadFont;
                if (b == 28) x = @floatFromInt(std.mem.readInt(i16, s[i..][0..2], .big)) else if (b < 247) x = @as(f32, @floatFromInt(b)) - 139 else if (b < 251) x = (@as(f32, @floatFromInt(b)) - 247) * 256 + @as(f32, @floatFromInt(s[i])) + 108 else if (b < 255) x = -(@as(f32, @floatFromInt(b)) - 251) * 256 - @as(f32, @floatFromInt(s[i])) - 108 else x = @as(f32, @floatFromInt(std.mem.readInt(i32, s[i..][0..4], .big))) / 65536;
                i += need;
                if (q.n >= q.st.len) return error.BadFont;
                q.st[q.n] = x;
                q.n += 1;
                continue;
            }
            switch (b) {
                1, 3, 18, 23 => q.hint(),
                19, 20 => {
                    q.hint();
                    i += (q.hints + 7) / 8;
                },
                21 => {
                    const v = q.skipWidth(2);
                    if (v.len < 2) return error.BadFont;
                    try q.move(v[0], v[1]);
                    q.n = 0;
                },
                22, 4 => {
                    const v = q.skipWidth(1);
                    if (v.len < 1) return error.BadFont;
                    if (b == 22) try q.move(v[0], 0) else try q.move(0, v[0]);
                    q.n = 0;
                },
                5 => {
                    var k: usize = 0;
                    while (k + 2 <= q.n) : (k += 2) try q.line(q.st[k], q.st[k + 1]);
                    q.n = 0;
                },
                6, 7 => {
                    for (q.st[0..q.n], 0..) |d, k| if ((k % 2 == 0) == (b == 6)) try q.line(d, 0) else try q.line(0, d);
                    q.n = 0;
                },
                8, 24, 25 => {
                    var k: usize = 0;
                    if (b == 25) while (k + 8 <= q.n) : (k += 2) try q.line(q.st[k], q.st[k + 1]);
                    while (k + 6 <= q.n) : (k += 6) try q.curve(q.st[k..][0..6].*);
                    if (b == 24 and k + 2 <= q.n) try q.line(q.st[k], q.st[k + 1]);
                    q.n = 0;
                },
                26, 27 => {
                    var k: usize = q.n % 4;
                    if (k > 1) return error.BadFont;
                    var x: f32 = if (k == 1) q.st[0] else 0;
                    while (k + 4 <= q.n) : (k += 4) {
                        const v = q.st[k..][0..4];
                        try q.curve(if (b == 26) .{ x, v[0], v[1], v[2], 0, v[3] } else .{ v[0], x, v[1], v[2], v[3], 0 });
                        x = 0;
                    }
                    q.n = 0;
                },
                30, 31 => {
                    var k: usize = 0;
                    var flat = b == 31;
                    while (k + 4 <= q.n) : (k += 4) {
                        const v = q.st[k..][0..4];
                        const x: f32 = if (q.n - k == 5) q.st[k + 4] else 0;
                        try q.curve(if (flat) .{ v[0], 0, v[1], v[2], x, v[3] } else .{ 0, v[0], v[1], v[2], v[3], x });
                        flat = !flat;
                    }
                    q.n = 0;
                },
                10, 29 => {
                    if (q.n == 0) return error.BadFont;
                    const x = if (b == 10) q.subrs else q.f.gsubrs;
                    const bias: f32 = if (x.count < 1240) 107 else if (x.count < 33900) 1131 else 32768;
                    q.n -= 1;
                    const k = q.st[q.n] + bias;
                    if (!(k >= 0 and k < 70000)) return error.BadFont;
                    if (try q.run(try q.f.entry(x, @intFromFloat(k)), depth + 1)) return true;
                },
                11 => return false,
                14 => return true,
                12 => {
                    if (i >= s.len) return error.BadFont;
                    const o = s[i];
                    i += 1;
                    const v = q.st;
                    switch (o) {
                        34 => {
                            if (q.n < 7) return error.BadFont;
                            try q.curve(.{ v[0], 0, v[1], v[2], v[3], 0 });
                            try q.curve(.{ v[4], 0, v[5], -v[2], v[6], 0 });
                        },
                        35 => {
                            if (q.n < 12) return error.BadFont;
                            try q.curve(v[0..6].*);
                            try q.curve(v[6..12].*);
                        },
                        36 => {
                            if (q.n < 9) return error.BadFont;
                            try q.curve(.{ v[0], v[1], v[2], v[3], v[4], 0 });
                            try q.curve(.{ v[5], 0, v[6], v[7], v[8], -(v[1] + v[3] + v[7]) });
                        },
                        37 => {
                            if (q.n < 11) return error.BadFont;
                            const dx = v[0] + v[2] + v[4] + v[6] + v[8];
                            const dy = v[1] + v[3] + v[5] + v[7] + v[9];
                            try q.curve(v[0..6].*);
                            try q.curve(if (@abs(dx) > @abs(dy)) .{ v[6], v[7], v[8], v[9], v[10], -dy } else .{ v[6], v[7], v[8], v[9], -dx, v[10] });
                        },
                        else => return error.BadFont,
                    }
                    q.n = 0;
                },
                else => return error.BadFont,
            }
        }
        return false;
    }
};

/// 立体の文字。大きさは1、まん中が原点になる。戻り値の size は幅と高さ。
pub fn solid(a: Allocator, f: *Font, text: []const u8, depth: f32) !struct { mesh: Mesh, size: P } {
    var lines: std.ArrayList(Line) = .empty;
    defer lines.deinit(a);
    var pos: std.ArrayList(vec.V) = .empty;
    errdefer pos.deinit(a);
    var tri: std.ArrayList([3]u32) = .empty;
    errdefer tri.deinit(a);
    var nor: std.ArrayList(vec.V) = .empty;
    errdefer nor.deinit(a);
    const Quad = struct {
        fn add(m: Allocator, p: *std.ArrayList(vec.V), n: *std.ArrayList(vec.V), t: *std.ArrayList([3]u32), c: [4]vec.V) !void {
            const g = vec.cross(c[2] - c[0], c[3] - c[1]);
            if (vec.len(g) < 1e-12) return;
            const b: u32 = @intCast(p.items.len);
            try p.appendSlice(m, &c);
            try n.appendNTimes(m, vec.norm(g), 4);
            try t.append(m, .{ b, b + 1, b + 2 });
            try t.append(m, .{ b, b + 2, b + 3 });
        }
    };
    var x: f32 = 0;
    var it = (std.unicode.Utf8View.init(text) catch return error.BadFont).iterator();
    while (it.nextCodepoint()) |c| {
        const g = try f.glyph(c, 5);
        lines.clearRetainingCapacity();
        for (g.lines) |l| try lines.append(a, .{ .{ l[0][0] + x, l[0][1] }, .{ l[1][0] + x, l[1][1] } });
        x += g.advance;
        // 横に細く切って、中身のある所に板を張る
        var ys: std.ArrayList(f32) = .empty;
        defer ys.deinit(a);
        for (lines.items) |l| try ys.append(a, l[0][1]);
        std.mem.sort(f32, ys.items, {}, std.sort.asc(f32));
        var k: usize = 0;
        while (k + 1 < ys.items.len) : (k += 1) {
            const y0, const y1 = .{ ys.items[k], ys.items[k + 1] };
            if (y1 - y0 < 1e-5) continue;
            const Cut = struct { x0: f32, x1: f32, up: i32 };
            var cuts: [96]Cut = undefined;
            var n: usize = 0;
            for (lines.items) |l| {
                const up = l[1][1] > l[0][1];
                const lo, const hi = if (up) .{ l[0], l[1] } else .{ l[1], l[0] };
                if (lo[1] > y0 + 1e-6 or hi[1] < y1 - 1e-6 or hi[1] - lo[1] < 1e-6 or n >= cuts.len) continue;
                const s = (hi[0] - lo[0]) / (hi[1] - lo[1]);
                cuts[n] = .{ .x0 = lo[0] + s * (y0 - lo[1]), .x1 = lo[0] + s * (y1 - lo[1]), .up = if (up) 1 else -1 };
                n += 1;
            }
            std.mem.sort(Cut, cuts[0..n], {}, struct {
                fn less(_: void, p: Cut, q: Cut) bool {
                    return p.x0 + p.x1 < q.x0 + q.x1;
                }
            }.less);
            var w: i32 = 0;
            for (0..n) |i| {
                w += cuts[i].up;
                if (w == 0 or i + 1 >= n) continue;
                const l, const r = .{ cuts[i], cuts[i + 1] };
                try Quad.add(a, &pos, &nor, &tri, .{ .{ l.x0, y0, depth }, .{ r.x0, y0, depth }, .{ r.x1, y1, depth }, .{ l.x1, y1, depth } });
                try Quad.add(a, &pos, &nor, &tri, .{ .{ l.x1, y1, -depth }, .{ r.x1, y1, -depth }, .{ r.x0, y0, -depth }, .{ l.x0, y0, -depth } });
            }
        }
        for (lines.items) |l| try Quad.add(a, &pos, &nor, &tri, .{ .{ l[0][0], l[0][1], depth }, .{ l[1][0], l[1][1], depth }, .{ l[1][0], l[1][1], -depth }, .{ l[0][0], l[0][1], -depth } });
    }
    var m: Mesh = .{ .pos = try pos.toOwnedSlice(a), .nor = undefined, .tri = undefined };
    m.nor = try nor.toOwnedSlice(a);
    m.tri = try tri.toOwnedSlice(a);
    if (m.pos.len == 0) return .{ .mesh = m, .size = .{ 0, 0 } };
    const b = m.bounds();
    const mid = vec.scale(b[0] + b[1], 0.5);
    for (m.pos) |*p| p.* -= vec.v(mid[0], mid[1], 0);
    return .{ .mesh = m, .size = .{ b[1][0] - b[0][0], b[1][1] - b[0][1] } };
}

/// 日本語フォントのファイルをさがして読む。weight は Black、Bold など。
pub fn load(a: Allocator, io: std.Io, weight: []const u8) !Font {
    var dir = std.Io.Dir.openDirAbsolute(io, "/usr/share/fonts", .{ .iterate = true }) catch return error.NoFont;
    defer dir.close(io);
    const order = [_][]const u8{ weight, "Black", "Bold", "Regular" };
    var found: [order.len]?[]const u8 = @splat(null);
    var walk = try dir.walk(a);
    defer walk.deinit();
    while (try walk.next(io)) |e| {
        const s = e.basename;
        if (!std.mem.startsWith(u8, s, "NotoSansCJK-") or !std.mem.endsWith(u8, s, ".ttc")) continue;
        for (order, &found) |w, *f| if (f.* == null and std.mem.eql(u8, s["NotoSansCJK-".len .. s.len - 4], w)) {
            f.* = try a.dupe(u8, e.path);
        };
    }
    for (found) |f| if (f) |p| return Font.init(a, try dir.readFileAlloc(io, p, a, .limited(1 << 28)));
    return error.NoFont;
}

test "文字の形を読む" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var f = load(arena.allocator(), std.testing.io, "Black") catch |e| if (e == error.NoFont) return error.SkipZigTest else return e;
    var area: f32 = 0;
    for ((try f.glyph('田', 8)).lines) |l| area += (l[0][0] * l[1][1] - l[1][0] * l[0][1]) / 2;
    try std.testing.expect(@abs(area) > 0.2 and @abs(area) < 0.9);
    try std.testing.expectApproxEqAbs(@as(f32, 300), try f.width("田中く", 100), 0.01);
    var it = (try std.unicode.Utf8View.init("ちょっといい？却下回避！年中無休ABC123…〜ー「」。、")).iterator();
    while (it.nextCodepoint()) |c| { // どの輪郭も閉じている
        var sx: f32 = 0;
        var sy: f32 = 0;
        const g = try f.glyph(c, 4);
        try std.testing.expect(g.lines.len > 2);
        for (g.lines) |l| {
            sx += l[1][0] - l[0][0];
            sy += l[1][1] - l[0][1];
        }
        try std.testing.expect(@abs(sx) + @abs(sy) < 1e-3);
    }
    const s = try solid(arena.allocator(), &f, "却下", 0.01);
    try std.testing.expect(s.size[0] > 1.7 and s.size[0] < 2.0 and s.mesh.tri.len > 100);
}

test "こわれたフォントでも止まらない" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const good = load(a, std.testing.io, "Black") catch |e| if (e == error.NoFont) return error.SkipZigTest else return e;
    const d = try a.dupe(u8, good.d);
    var prng = std.Random.DefaultPrng.init(5);
    const r = prng.random();
    for (0..300) |_| {
        var small = std.heap.ArenaAllocator.init(std.testing.allocator);
        defer small.deinit();
        var at: [6]usize = undefined;
        var old: [6]u8 = undefined;
        for (&at, &old, 0..) |*i, *o, k| {
            i.* = if (k < 3) r.uintLessThan(usize, 4096) else good.cff + r.uintLessThan(usize, 200000);
            o.* = d[i.*];
            d[i.*] = r.int(u8);
        }
        if (Font.init(small.allocator(), d)) |f0| {
            var f = f0;
            for ("あい却下ABC".*) |c| _ = f.glyph(c, 3) catch {};
        } else |_| {}
        var k: usize = 6;
        while (k > 0) {
            k -= 1;
            d[at[k]] = old[k];
        }
    }
}
