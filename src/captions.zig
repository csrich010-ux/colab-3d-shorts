//! タイトル、字幕、大きなラベル、画面の効果。できあがったコマの上に描く。
const std = @import("std");
const plan = @import("plan.zig");
const image = @import("image.zig");
const font = @import("font.zig");
const code = @import("scene.zig").code;
const Rnd = @import("rnd.zig").Rnd;
const Allocator = std.mem.Allocator;
const Art = image.Art;
const Photo = image.Photo;
const Rgb = image.Rgb;
const byte = image.byte;

pub const W = 1080;
pub const H = 1920;
const middle = 470; // 右のボタンを避けて、文字は少し左に置く
const no_start = "、。，．！？!?…ー〜ぁぃぅぇぉっゃゅょァィゥェォッャュョ」』）)・";
const ink: Rgb = .{ 0x16, 0x16, 0x1c };
const white: Rgb = .{ 255, 255, 255 };

fn f(x: anytype) f32 {
    return @floatFromInt(x);
}
fn int(x: f32) u32 {
    return @intFromFloat(@max(0, x));
}
fn letters(s: []const u8) usize {
    return std.unicode.utf8CountCodepoints(s) catch s.len;
}

/// n 文字までで折り返す。2行に分けるときは、なるべく同じ長さか句読点で切る。
pub fn wrap(a: Allocator, text: []const u8, n: usize) ![]const []const u8 {
    var o: std.ArrayList([]const u8) = .empty;
    var rows = std.mem.splitScalar(u8, text, '\n');
    while (rows.next()) |row| {
        var c: std.ArrayList(u21) = .empty;
        var it = (std.unicode.Utf8View.init(row) catch return error.BadText).iterator();
        while (it.nextCodepoint()) |x| try c.append(a, x);
        var part = c.items;
        while (part.len > n) {
            var cut = n;
            const half = (part.len + 1) / 2;
            if (half <= n) {
                cut = half;
                var best: usize = std.math.maxInt(usize);
                for (part, 1..) |ch, i| {
                    if (std.mem.indexOfScalar(u21, &.{ '、', '。', '！', '？', ' ' }, ch) == null or i > n or part.len - i > n) continue;
                    const d = @max(i, half) - @min(i, half);
                    if (d < best) {
                        best = d;
                        cut = i;
                    }
                }
            }
            while (cut < part.len and starts(part[cut])) cut += 1;
            try add(a, &o, part[0..cut]);
            part = part[cut..];
        }
        try add(a, &o, part);
    }
    return o.items;
}
fn starts(c: u21) bool {
    var it = std.unicode.Utf8View.initUnchecked(no_start).iterator();
    while (it.nextCodepoint()) |x| if (x == c) return true;
    return false;
}
fn add(a: Allocator, o: *std.ArrayList([]const u8), part: []const u21) !void {
    const s = std.mem.trim(u21, part, &.{ ' ', '\t', '\r', 0x3000 });
    if (s.len == 0) return;
    var b: std.ArrayList(u8) = .empty;
    for (s) |c| {
        var q: [4]u8 = undefined;
        try b.appendSlice(a, q[0..try std.unicode.utf8Encode(c, &q)]);
    }
    try o.append(a, b.items);
}

/// 1234567.8 を「1,234,567.8」にする。
fn comma(a: Allocator, x: f64, digits: usize) ![]const u8 {
    var buf: [400]u8 = undefined;
    const s = std.fmt.float.render(&buf, @abs(x), .{ .mode = .decimal, .precision = digits }) catch return "?";
    const dot = std.mem.indexOfScalar(u8, s, '.') orelse s.len;
    var o: std.ArrayList(u8) = .empty;
    if (x < 0) try o.append(a, '-');
    for (s[0..dot], 0..) |c, i| {
        if (i > 0 and (dot - i) % 3 == 0) try o.append(a, ',');
        try o.append(a, c);
    }
    try o.appendSlice(a, s[dot..]);
    return o.items;
}

pub const Captions = struct {
    a: Allocator, // 作り置きの絵を、最後まで持っておく所
    p: *const plan.Plan,
    ft: *font.Font,
    title: Art,
    combos: []const plan.Combo,
    accent: Rgb,
    made: std.StringHashMapUnmanaged(Art) = .empty,
    rays: ?Photo = null,

    pub fn init(a: Allocator, p: *const plan.Plan, ft: *font.Font) !Captions {
        var combos: std.ArrayList(plan.Combo) = .empty;
        for (p.combos.items) |c| {
            if (combos.items.len > 0) { // 同じ数字が続くときは出し直さない
                const last = &combos.items[combos.items.len - 1];
                if (last.n == c.n and c.a - last.b < 0.01) {
                    last.b = c.b;
                    continue;
                }
            }
            try combos.append(a, c);
        }
        var most: usize = 1;
        for (p.title) |s| most = @max(most, letters(s));
        const accent = code(p.accent) catch white;
        const fills = try a.alloc(Rgb, p.title.len);
        for (fills, 0..) |*x, i| x.* = if (i == 0) white else accent;
        return .{
            .a = a,
            .p = p,
            .ft = ft,
            .combos = combos.items,
            .accent = accent,
            .title = try lines(a, ft, p.title, f(@min(92, 940 / most)), fills, ink, if (p.layout == .full) 11 else 0, 1.30),
        };
    }

    fn lines(a: Allocator, ft: *font.Font, rows: []const []const u8, size: f32, fill: []const Rgb, rim: Rgb, edge: u32, gap: f32) !Art {
        var wide: f32 = 0;
        for (rows) |s| wide = @max(wide, try ft.width(s, size));
        const m = try Art.init(a, int(wide) + edge * 2 + 8, int(size * gap * f(rows.len)) + edge * 2 + int(size / 4));
        for (rows, 0..) |s, i| try m.text(ft, s, size, f(m.w) / 2, f(edge) + size * gap * (f(i) + 0.5), .middle, fill[@min(i, fill.len - 1)], f(edge), rim);
        return m;
    }
    /// 白いふちの外に、もう1つ黒いふちをつける。
    fn twice(a: Allocator, ft: *font.Font, rows: []const []const u8, size: f32, fill: Rgb, in: Rgb, e1: u32, out: Rgb, e2: u32) !Art {
        const m = try lines(a, ft, rows, size, &.{fill}, in, e1, 1.16);
        const o = try lines(a, ft, rows, size, &.{out}, out, e2, 1.16);
        o.paste(m, @intCast((o.w - m.w) / 2), @intCast((o.h - m.h) / 2));
        return o;
    }

    /// 1回作った絵は取っておく。
    fn keep(c: *Captions, kind: []const u8, text: []const u8, comptime make: anytype) !Art {
        const key = try std.fmt.allocPrint(c.a, "{s}:{s}", .{ kind, text });
        if (c.made.get(key)) |m| return m;
        const m: Art = try make(c, text);
        try c.made.put(c.a, key, m);
        return m;
    }
    fn sub(c: *Captions, text: []const u8) !Art {
        const rows = try wrap(c.a, text, 11);
        return lines(c.a, c.ft, rows, sizeOf(rows), &.{white}, ink, 13, 1.16);
    }
    fn hot(c: *Captions, text: []const u8) !Art { // 目立たせるセリフ。赤で大きく、白いふち
        const rows = try wrap(c.a, text, 11);
        return twice(c.a, c.ft, rows, sizeOf(rows) + 18, .{ 0xff, 0x2f, 0x22 }, white, 13, ink, 21);
    }
    fn sizeOf(rows: []const []const u8) f32 {
        for (rows) |s| if (letters(s) > 9) return 76;
        return 84;
    }
    fn tag(c: *Captions, text: []const u8) !Art {
        const size = @floor(@min(130, 760 / @max(3, f(letters(text)) * 0.8)));
        const w, const h = .{ @floor(try c.ft.width(text, size)) + 90, @floor(size * 1.35) };
        const m = try Art.init(c.a, int(w) + 20, int(h) + 20);
        m.card(10, 14, w + 11, h + 15, 34, ink, 1);
        m.card(6, 4, w + 7, h + 5, 34, c.accent, 1);
        try m.text(c.ft, text, size, w / 2 + 6, h / 2 + 2, .middle, ink, 0, ink);
        return m.rotated(c.a, 3);
    }
    fn word(c: *Captions, text: []const u8) !Art { // 画面いっぱいの擬音や倍率
        const size = @floor(@min(230, 900 / @max(2.2, f(letters(text)))));
        const m = try twice(c.a, c.ft, &.{text}, size, .{ 0xff, 0xe2, 0x3d }, ink, @max(10, int(size / 11)), white, @max(16, int(size / 7)));
        return m.rotated(c.a, 6);
    }
    fn combo(c: *Captions, n: []const u8) !Art { // ゲームのようなコンボの数字
        const i = std.fmt.parseInt(usize, n, 10) catch 1;
        const hues = [_]Rgb{ .{ 0x7d, 0xe3, 0xff }, .{ 0x7d, 0xff, 0xa0 }, .{ 0xff, 0xe2, 0x3d }, .{ 0xff, 0x9a, 0x2e }, .{ 0xff, 0x4b, 0x3e }, .{ 0xff, 0x4b, 0xd8 } };
        const x = 30 + try c.ft.width(n, 210);
        const m = try Art.init(c.a, int(x + 34 + try c.ft.width(c.p.combo_word, 80)), 310);
        try m.text(c.ft, n, 210, 26, 232, .left, hues[@min(5, i - 1)], 12, ink);
        try m.text(c.ft, c.p.combo_word, 80, x + 16, 230, .left, white, 9, ink);
        return m.rotated(c.a, -5);
    }
    fn burst(c: *Captions, n: []const u8) !Art { // 集中線。名前は「番号 白か黒か」
        const dark = n[1] == 'd';
        const m = try Art.init(c.a, W, c.p.layout.high());
        const hue: Rgb = if (dark) .{ 18, 18, 26 } else white;
        var r = Rnd.init(n[0] - '0');
        for (0..74) |_| {
            const a = r.uni(0, std.math.tau);
            const wide = r.uni(0.006, 0.026);
            const near = r.uni(430, 640);
            const cx, const cy = .{ f(m.w) / 2, f(m.h) / 2 };
            m.triangle(.{
                .{ cx + 1100 * @cos(a - wide), cy + 1100 * @sin(a - wide) },
                .{ cx + 1100 * @cos(a + wide), cy + 1100 * @sin(a + wide) },
                .{ cx + near * @cos(a), cy + near * @sin(a) * 1.05 },
            }, hue, f(r.range(150, 236)) / 255);
        }
        return m;
    }
    fn heaven(c: *Captions) !Photo { // 天からの光
        if (c.rays) |x| return x;
        const w, const h = .{ W / 4, c.p.layout.high() / 4 };
        const m = try Art.init(c.a, w, h);
        for (0..11) |i| {
            const a = std.math.pi / 180.0 * (90 + (f(i) - 5) * 13);
            m.triangle(.{ .{ f(w) / 2, -40 }, .{ f(w) / 2 + 520 * @cos(a - 0.055), -40 + 520 * @sin(a - 0.055) }, .{ f(w) / 2 + 520 * @cos(a + 0.055), -40 + 520 * @sin(a + 0.055) } }, .{ 0x8a, 0x74, 0x34 }, 1);
        }
        var g: [37]f32 = undefined; // ぼかす
        var sum: f32 = 0;
        for (&g, 0..) |*x, i| {
            x.* = @exp(-(f(i) - 18) * (f(i) - 18) / 72);
            sum += x.*;
        }
        for ([_][2]usize{ .{ 1, 0 }, .{ 0, 1 } }) |d| {
            const was = try c.a.dupe([4]f32, m.px);
            for (0..h) |y| for (0..w) |x| {
                var o: [4]f32 = .{ 0, 0, 0, 0 };
                for (g, 0..) |k, i| {
                    const qx = std.math.clamp(@as(i64, @intCast(x + i * d[0])) - @as(i64, @intCast(18 * d[0])), 0, w - 1);
                    const qy = std.math.clamp(@as(i64, @intCast(y + i * d[1])) - @as(i64, @intCast(18 * d[1])), 0, h - 1);
                    for (&o, was[@as(usize, @intCast(qy)) * w + @as(usize, @intCast(qx))]) |*v, q| v.* += q * k / sum;
                }
                m.at(x, y).* = o;
            };
        }
        const small = try Photo.init(c.a, w, h);
        for (small.px, m.px) |*p, q| p.* = .{ byte(q[0] * 255 + 0x1a), byte(q[1] * 255 + 0x14), byte(q[2] * 255 + 0x08) };
        c.rays = try small.resized(c.a, W, c.p.layout.high(), .{ 0, 0, f(w), f(h) }, .cubic);
        return c.rays.?;
    }

    fn effects(c: *Captions, a: Allocator, from: Photo, t: f64) !Photo {
        var m = from;
        for (c.p.fx.items) |e| {
            if (t < e.a or t >= e.b) continue;
            const age: f32 = @floatCast(t - e.a);
            const ts: f32 = @floatCast(t);
            const w, const h = .{ f(m.w), f(m.h) };
            var zoom: f32 = 1;
            var dx: f32 = 0;
            var dy: f32 = 0;
            if (e.set.contains(.punch)) zoom += 0.24 * @exp(-age * 11);
            if (e.set.contains(.shake)) {
                const q = 26 * (0.45 + 0.55 * @exp(-age * 4));
                zoom += 0.05;
                dx, dy = .{ q * @sin(ts * 91), q * @sin(ts * 113 + 1) };
            }
            if (zoom != 1) {
                const cw, const ch = .{ w / zoom, h / zoom };
                const x = std.math.clamp((w - cw) / 2 + dx, 0, w - cw);
                const y = std.math.clamp((h - ch) / 2 + dy, 0, h - ch);
                m = try m.resized(a, m.w, m.h, .{ x, y, x + cw, y + ch }, .cubic);
            } else m = .{ .w = m.w, .h = m.h, .px = try a.dupe(Rgb, m.px) };
            if (e.set.contains(.split)) {
                const s = int(5 + 16 * @exp(-age * 5));
                const was = try a.dupe(Rgb, m.px);
                for (0..m.h) |y| for (0..m.w) |x| {
                    m.at(x, y)[0] = was[y * m.w + (x + m.w - s) % m.w][0];
                    m.at(x, y)[2] = was[y * m.w + (x + s) % m.w][2];
                };
            }
            if (e.set.contains(.gray)) for (m.px) |*p| {
                p.* = faded(p.*, 0.12, 1);
            };
            if (e.set.contains(.cold)) for (m.px) |*p| {
                const q = faded(p.*, 0.45, 1.5);
                for (p, q, Rgb{ 0xb4, 0xcc, 0xff }) |*x, y, k| x.* = byte(f(x.*) * 0.25 + f(y) * f(k) / 255 * 0.75);
            };
            if (e.set.contains(.holy)) {
                const r = try c.heaven();
                const k = @min(1, age / 0.35) * (0.85 + 0.15 * @sin(ts * 5));
                for (m.px, r.px) |*p, q| for (p, q) |*x, y| {
                    x.* = byte(f(x.*) + (255 - (255 - f(x.*)) * (255 - f(y)) / 255 - f(x.*)) * k);
                };
            }
            if (e.set.contains(.rewind)) { // 巻き戻し
                for (m.px) |*p| p.* = faded(p.*, 0.35, 1);
                var r = Rnd.init(@intFromFloat(t * 24));
                for (0..9) |_| {
                    const y: usize = @intCast(r.range(0, @as(i32, @intCast(m.h)) - 60));
                    const bar: usize = @intCast(r.range(8, 60));
                    const go: usize = @intCast(@mod(r.range(-120, 120), @as(i32, @intCast(m.w))));
                    for (y..y + bar) |q| std.mem.rotate(Rgb, m.px[q * m.w ..][0..m.w], (m.w - go) % m.w);
                    @memset(m.px[y * m.w ..][0 .. m.w * 4], white);
                }
            }
            if (e.set.contains(.red)) for (m.px) |*p| {
                for (p, Rgb{ 0xff, 0x5a, 0x3c }) |*x, k| x.* = byte(f(x.*) * (0.58 + 0.42 * f(k) / 255));
            };
            const n: u8 = @intFromFloat(@mod(@floor(t * 14), 6));
            if (e.set.contains(.lines)) m.paste(try c.keep("burst", &.{ '0' + n, 'w' }, burst), 0, 0);
            if (e.set.contains(.dark)) m.paste(try c.keep("burst", &.{ '0' + n, 'd' }, burst), 0, 0);
            if (e.set.contains(.flash) and age < 0.22) {
                const k = 0.92 * (1 - age / 0.22);
                for (m.px) |*p| for (p) |*x| {
                    x.* = byte(f(x.*) * (1 - k) + 255 * k);
                };
            }
        }
        return m;
    }
    /// 色あせさせて、明るさを変える。
    fn faded(p: Rgb, color: f32, bright: f32) Rgb {
        const l = 0.299 * f(p[0]) + 0.587 * f(p[1]) + 0.114 * f(p[2]);
        var o: Rgb = undefined;
        for (&o, p) |*x, q| x.* = byte((l + (f(q) - l) * color) * bright);
        return o;
    }

    /// 数字が動くカウンター。
    fn count(c: *Captions, a: Allocator, page: Photo, t: f64) !void {
        for (c.p.counts.items) |e| {
            if (t < e.a or t >= e.b) continue;
            const from, const to = .{ e.spec.number("from", 0), e.spec.number("to", 0) };
            const digits: usize = @intFromFloat(std.math.clamp(e.spec.number("digits", 0), 0, 6));
            const k = @min(1, (t - e.a) / @max(0.01, (e.b - e.a) * 0.86));
            const num = try comma(a, from + (to - from) * k, digits);
            const label, const unit = .{ if (e.spec.get("label")) |x| try x.show(a) else "", if (e.spec.get("unit")) |x| try x.show(a) else "" };
            const w1 = try c.ft.width(label, 46);
            const wide = @max(try c.ft.width(try comma(a, @max(@abs(from), @abs(to)), digits), 92), try c.ft.width(num, 92));
            const hue = code(e.spec.text("color", "#ff4b3e")) catch white;
            const w = @floor(w1 + wide + try c.ft.width(unit, 46) + 100);
            const m = try Art.init(a, int(w), 128);
            m.card(0, 0, w, 128, 30, hue, 1);
            const hole = try Art.init(a, m.w, m.h);
            hole.card(6, 6, w - 6, 122, 24, white, 1);
            for (m.px, hole.px) |*p, q| for (p, 0..) |*x, i| {
                const in: f32 = if (i < 3) f(ink[i]) / 255 * 0.91 else 0.91;
                x.* += (in - x.*) * q[3];
            };
            try m.text(c.ft, label, 46, 30, 84, .left, white, 0, ink);
            try m.text(c.ft, num, 92, 40 + w1 + wide, 98, .right, hue, 0, ink);
            try m.text(c.ft, unit, 46, 54 + w1 + wide, 84, .left, white, 0, ink);
            page.paste(m, @intFromFloat(middle - w / 2), @intCast(c.p.layout.top() + 28));
        }
    }
    /// 出た瞬間だけ、ぽんと大きくする。
    fn pop(a: Allocator, page: Photo, m: Art, cx: f32, cy: f32, age: f64) !void {
        const q: f32 = @floatCast(age);
        const k = if (q >= 0.16) 1 else 0.72 + 0.28 * (q / 0.16) + 0.16 * (1 - @abs(q / 0.08 - 1));
        const o = if (k == 1) m else try m.resized(a, @max(1, int(f(m.w) * k)), @max(1, int(f(m.h) * k)));
        page.paste(o, @intFromFloat(cx - f(o.w) / 2), @intFromFloat(cy - f(o.h) / 2));
    }

    /// 1コマぶん。a は、描き終わったら片づける所。
    pub fn draw(c: *Captions, a: Allocator, frame: Photo, at: f64) !Photo {
        const t = at + 1e-4; // つなぎ目のコマで前後の字幕が重ならないように
        const safe = c.p.layout == .safe;
        const top, const high = .{ c.p.layout.top(), c.p.layout.high() };
        const page = try Photo.init(a, W, H);
        @memset(page.px, .{ 0, 0, 0 });
        var m = frame;
        if (m.w != W or m.h != high) m = try m.resized(a, W, high, .{ 0, 0, f(m.w), f(m.h) }, .lanczos);
        m = try c.effects(a, m, t);
        @memcpy(page.px[top * W ..][0 .. high * W], m.px);
        page.paste(c.title, @divFloor(W - @as(i32, @intCast(c.title.w)), 2), @as(i32, if (safe) 268 else 250) - @as(i32, @intCast(c.title.h / 2)));
        for (c.p.words.items) |e| if (e.a <= t and t < e.b) {
            const o = try c.keep("word", e.text, word);
            const k: f32 = @floatCast((1 + 0.9 * @exp(-(t - e.a) * 16)) * (1 + 0.02 * @sin(t * 60)));
            const big = try o.resized(a, int(f(o.w) * k), int(f(o.h) * k));
            page.paste(big, @intFromFloat(W / 2 - f(big.w) / 2), @intFromFloat(@as(f32, if (safe) 1395 else 1330) - f(big.h) / 2));
        };
        try c.count(a, page, t);
        for (c.combos) |e| if (e.a <= t and t < e.b) {
            const o = try c.keep("combo", try std.fmt.allocPrint(a, "{d}", .{e.n}), combo);
            const k: f32 = @floatCast(1 + 0.6 * @exp(-(t - e.a) * 15));
            page.paste(try o.resized(a, int(f(o.w) * k), int(f(o.h) * k)), 24, @intCast(top + 6));
        };
        for (c.p.subs.items) |e| if (e.a <= t and t < e.b) {
            const o = if (e.hot) try c.keep("hot", e.text, hot) else try c.keep("sub", e.text, sub);
            try pop(a, page, o, middle, if (safe) 1450 else 1360, t - e.a);
        };
        for (c.p.tags.items) |e| if (e.a <= t and t < e.b) try pop(a, page, try c.keep("tag", e.text, tag), if (safe) middle else W / 2, 520, t - e.a);
        return page;
    }
};

test "折り返し" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const o = try wrap(a, "この一言に捕まったら、終わる", 11);
    try std.testing.expectEqual(2, o.len);
    try std.testing.expectEqualStrings("この一言に捕まったら、", o[0]);
    const q = try wrap(a, "ああああああああああああっ\nい", 11);
    try std.testing.expectEqual(3, q.len);
    try std.testing.expectEqualStrings("1,234,567.9", try comma(a, 1234567.89, 1));
    try std.testing.expectEqualStrings("-999", try comma(a, -999, 0));
    try std.testing.expectEqual(0, (try wrap(a, " \n　", 11)).len);
}
