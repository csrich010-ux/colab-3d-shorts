//! コマの保存。質を落とさずに小さくする QOI という形式。
const std = @import("std");
const Rgb = [3]u8;

fn slot(p: Rgb) usize {
    return (@as(usize, p[0]) * 3 + @as(usize, p[1]) * 5 + @as(usize, p[2]) * 7 + 255 * 11) % 64;
}
pub fn pack(a: std.mem.Allocator, px: []const Rgb, w: u32, h: u32) ![]u8 {
    var o: std.ArrayList(u8) = try .initCapacity(a, px.len * 4 + 22);
    errdefer o.deinit(a);
    o.appendSliceAssumeCapacity("qoif");
    var n: [4]u8 = undefined;
    for ([_]u32{ w, h }) |x| {
        std.mem.writeInt(u32, &n, x, .big);
        o.appendSliceAssumeCapacity(&n);
    }
    o.appendSliceAssumeCapacity(&.{ 3, 0 });
    var seen: [64]?Rgb = @splat(null);
    var was: Rgb = .{ 0, 0, 0 };
    var run: u8 = 0;
    for (px) |p| {
        if (std.mem.eql(u8, &p, &was)) {
            run += 1;
            if (run == 62) {
                o.appendAssumeCapacity(0xc0 | (run - 1));
                run = 0;
            }
            continue;
        }
        if (run > 0) o.appendAssumeCapacity(0xc0 | (run - 1));
        run = 0;
        const i = slot(p);
        if (seen[i] != null and std.mem.eql(u8, &seen[i].?, &p)) o.appendAssumeCapacity(@intCast(i)) else {
            seen[i] = p;
            const d = [3]i8{ @bitCast(p[0] -% was[0]), @bitCast(p[1] -% was[1]), @bitCast(p[2] -% was[2]) };
            const r, const b = .{ @as(i16, d[0]) - d[1], @as(i16, d[2]) - d[1] };
            if (d[0] >= -2 and d[0] < 2 and d[1] >= -2 and d[1] < 2 and d[2] >= -2 and d[2] < 2) {
                o.appendAssumeCapacity(0x40 | @as(u8, @intCast(d[0] + 2)) << 4 | @as(u8, @intCast(d[1] + 2)) << 2 | @as(u8, @intCast(d[2] + 2)));
            } else if (d[1] >= -32 and d[1] < 32 and r >= -8 and r < 8 and b >= -8 and b < 8) {
                o.appendSliceAssumeCapacity(&.{ 0x80 | @as(u8, @intCast(d[1] + 32)), @as(u8, @intCast(r + 8)) << 4 | @as(u8, @intCast(b + 8)) });
            } else o.appendSliceAssumeCapacity(&.{ 0xfe, p[0], p[1], p[2] });
        }
        was = p;
    }
    if (run > 0) o.appendAssumeCapacity(0xc0 | (run - 1));
    o.appendSliceAssumeCapacity(&.{ 0, 0, 0, 0, 0, 0, 0, 1 });
    return o.toOwnedSlice(a);
}
pub fn unpack(d: []const u8, px: []Rgb, w: u32, h: u32) error{BadImage}!void {
    if (d.len < 22 or !std.mem.eql(u8, d[0..4], "qoif") or std.mem.readInt(u32, d[4..8], .big) != w or std.mem.readInt(u32, d[8..12], .big) != h) return error.BadImage;
    if (!std.mem.eql(u8, d[d.len - 8 ..], &.{ 0, 0, 0, 0, 0, 0, 0, 1 })) return error.BadImage;
    const end = d.len - 8;
    var seen: [64]Rgb = @splat(.{ 0, 0, 0 });
    var p: Rgb = .{ 0, 0, 0 };
    var i: usize = 14;
    var n: usize = 0;
    while (n < px.len) {
        if (i >= end) return error.BadImage;
        const c = d[i];
        i += 1;
        var many: usize = 1;
        if (c == 0xfe) {
            if (i + 3 > end) return error.BadImage;
            p = d[i..][0..3].*;
            i += 3;
        } else switch (c >> 6) {
            0 => p = seen[c & 63],
            1 => p = .{ p[0] +% (c >> 4 & 3) -% 2, p[1] +% (c >> 2 & 3) -% 2, p[2] +% (c & 3) -% 2 },
            2 => {
                if (i >= end) return error.BadImage;
                const g = (c & 63) -% 32;
                p = .{ p[0] +% g +% (d[i] >> 4) -% 8, p[1] +% g, p[2] +% g +% (d[i] & 15) -% 8 };
                i += 1;
            },
            else => many = (c & 63) + 1,
        }
        if (many > px.len - n) return error.BadImage;
        @memset(px[n..][0..many], p);
        n += many;
        seen[slot(p)] = p;
    }
}

test "保存して読むと元に戻る" {
    const a = std.testing.allocator;
    var r: std.Random.DefaultPrng = .init(1);
    var px: [64 * 32]Rgb = undefined;
    for (0..40) |k| {
        var p: Rgb = .{ 0, 0, 0 };
        for (&px) |*x| {
            const q = r.random().int(u32);
            if (q % 3 == 0) for (&p) |*v| {
                v.* = if (k % 2 == 0) r.random().int(u8) else v.* +% r.random().int(u8) % 9 -% 4;
            };
            x.* = p;
        }
        const d = try pack(a, &px, 64, 32);
        defer a.free(d);
        var o: [px.len]Rgb = undefined;
        try unpack(d, &o, 64, 32);
        try std.testing.expectEqualSlices(Rgb, &px, &o);
        for (0..50) |_| { // こわれたファイルを読んでも止まらない
            d[r.random().uintLessThan(usize, d.len)] = r.random().int(u8);
            unpack(d[0..r.random().uintAtMost(usize, d.len)], &o, 64, 32) catch {};
        }
    }
}
