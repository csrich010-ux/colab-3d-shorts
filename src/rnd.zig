//! 乱数。Python の random と同じ並びを出すので、同じ番号なら町も雲も同じ形になる。
const std = @import("std");

pub const Rnd = struct {
    s: [624]u32 = undefined,
    i: usize = 624,

    pub fn init(seed: u64) Rnd {
        const key = [2]u32{ @truncate(seed), @truncate(seed >> 32) };
        return keyed(key[0..if (key[1] != 0) 2 else 1]);
    }

    /// 文字列を種にする。
    pub fn named(name: []const u8) Rnd {
        var h: [64]u8 = undefined;
        std.crypto.hash.sha2.Sha512.hash(name, &h, .{});
        var buf: [512]u8 = undefined;
        const n = @min(name.len, buf.len - 64);
        @memcpy(buf[0..n], name[0..n]);
        @memcpy(buf[n..][0..64], &h);
        const bytes = buf[0 .. n + 64]; // 大きい桁が先
        var key: [128]u32 = @splat(0);
        for (0..bytes.len) |k| key[k / 4] |= @as(u32, bytes[bytes.len - 1 - k]) << @intCast(8 * (k % 4));
        var m = (bytes.len + 3) / 4;
        while (m > 1 and key[m - 1] == 0) m -= 1;
        return keyed(key[0..m]);
    }

    fn keyed(key: []const u32) Rnd {
        var r: Rnd = .{};
        r.s[0] = 19650218;
        for (1..624) |j| r.s[j] = 1812433253 *% (r.s[j - 1] ^ (r.s[j - 1] >> 30)) +% @as(u32, @intCast(j));
        var i: usize = 1;
        var j: usize = 0;
        for (0..@max(624, key.len)) |_| {
            r.s[i] = (r.s[i] ^ ((r.s[i - 1] ^ (r.s[i - 1] >> 30)) *% 1664525)) +% key[j] +% @as(u32, @intCast(j));
            i += 1;
            j += 1;
            if (i >= 624) {
                r.s[0] = r.s[623];
                i = 1;
            }
            if (j >= key.len) j = 0;
        }
        for (0..623) |_| {
            r.s[i] = (r.s[i] ^ ((r.s[i - 1] ^ (r.s[i - 1] >> 30)) *% 1566083941)) -% @as(u32, @intCast(i));
            i += 1;
            if (i >= 624) {
                r.s[0] = r.s[623];
                i = 1;
            }
        }
        r.s[0] = 0x80000000;
        return r;
    }

    pub fn next(r: *Rnd) u32 {
        if (r.i >= 624) {
            for (0..624) |k| {
                const y = (r.s[k] & 0x80000000) | (r.s[(k + 1) % 624] & 0x7fffffff);
                r.s[k] = r.s[(k + 397) % 624] ^ (y >> 1) ^ (if (y & 1 != 0) @as(u32, 0x9908b0df) else 0);
            }
            r.i = 0;
        }
        var y = r.s[r.i];
        r.i += 1;
        y ^= y >> 11;
        y ^= (y << 7) & 0x9d2c5680;
        y ^= (y << 15) & 0xefc60000;
        return y ^ (y >> 18);
    }
    /// 0以上1未満。
    pub fn random(r: *Rnd) f64 {
        const a: f64 = @floatFromInt(r.next() >> 5);
        const b: f64 = @floatFromInt(r.next() >> 6);
        return (a * 67108864.0 + b) / 9007199254740992.0;
    }
    pub fn uniform(r: *Rnd, a: f64, b: f64) f64 {
        return a + (b - a) * r.random();
    }
    pub fn uni(r: *Rnd, a: f64, b: f64) f32 {
        return @floatCast(r.uniform(a, b));
    }
    pub fn below(r: *Rnd, n: u32) u32 {
        const bits: u5 = @intCast(32 - @clz(n));
        while (true) {
            const x = r.next() >> @intCast(@as(u6, 32) - bits);
            if (x < n) return x;
        }
    }
    /// a以上b未満の整数。
    pub fn range(r: *Rnd, a: i32, b: i32) i32 {
        return a + @as(i32, @intCast(r.below(@intCast(b - a))));
    }
    pub fn choice(r: *Rnd, comptime T: type, list: []const T) T {
        return list[r.below(@intCast(list.len))];
    }
};

test "Python の random と同じ値" {
    var r = Rnd.init(11);
    try std.testing.expectApproxEqAbs(@as(f64, 0.4523795535098186), r.random(), 1e-15);
    try std.testing.expectApproxEqAbs(@as(f64, 7.358634316482975), r.uniform(4, 10), 1e-13);
    var q = Rnd.named("mure");
    try std.testing.expectApproxEqAbs(@as(f64, 0.99687894525796), q.random(), 1e-15);
    var c = Rnd.init(4);
    for ([_]u32{ 1, 2, 0, 5, 3, 3, 1, 0 }) |want| try std.testing.expectEqual(want, c.below(6));
}
