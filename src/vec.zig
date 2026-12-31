//! 3Dの計算。GPU用の部品 (trace.zig) からも使うので、標準の数学関数は呼ばない。
const std = @import("std");

pub const V = @Vector(3, f32);
pub const pi: f32 = std.math.pi;

pub inline fn v(x: f32, y: f32, z: f32) V {
    return .{ x, y, z };
}
pub inline fn all(x: f32) V {
    return @splat(x);
}
pub inline fn dot(a: V, b: V) f32 {
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}
pub inline fn cross(a: V, b: V) V {
    return .{ a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0] };
}
pub inline fn len(a: V) f32 {
    return @sqrt(dot(a, a));
}
pub inline fn norm(a: V) V {
    const n = len(a);
    return if (n > 1e-20) a * all(1 / n) else .{ 0, 0, 1 };
}
pub inline fn scale(a: V, k: f32) V {
    return a * all(k);
}
pub inline fn mix(a: V, b: V, k: f32) V {
    return a + (b - a) * all(k);
}
pub inline fn rad(deg: f32) f32 {
    return deg * (pi / 180.0);
}

/// 3行4列の行列。物の置き場所、向き、大きさ。
pub const M = extern struct {
    r: [3][4]f32,

    pub const one: M = .{ .r = .{ .{ 1, 0, 0, 0 }, .{ 0, 1, 0, 0 }, .{ 0, 0, 1, 0 } } };

    pub inline fn point(m: M, p: V) V {
        return .{
            m.r[0][0] * p[0] + m.r[0][1] * p[1] + m.r[0][2] * p[2] + m.r[0][3],
            m.r[1][0] * p[0] + m.r[1][1] * p[1] + m.r[1][2] * p[2] + m.r[1][3],
            m.r[2][0] * p[0] + m.r[2][1] * p[1] + m.r[2][2] * p[2] + m.r[2][3],
        };
    }
    pub inline fn dir(m: M, p: V) V {
        return .{
            m.r[0][0] * p[0] + m.r[0][1] * p[1] + m.r[0][2] * p[2],
            m.r[1][0] * p[0] + m.r[1][1] * p[1] + m.r[1][2] * p[2],
            m.r[2][0] * p[0] + m.r[2][1] * p[1] + m.r[2][2] * p[2],
        };
    }
    /// 転置をかける。逆行列に使うと、面の向き (法線) を変換できる。
    pub inline fn turned(m: M, p: V) V {
        return .{
            m.r[0][0] * p[0] + m.r[1][0] * p[1] + m.r[2][0] * p[2],
            m.r[0][1] * p[0] + m.r[1][1] * p[1] + m.r[2][1] * p[2],
            m.r[0][2] * p[0] + m.r[1][2] * p[1] + m.r[2][2] * p[2],
        };
    }
    pub fn mul(a: M, b: M) M {
        var o: M = undefined;
        for (0..3) |i| for (0..4) |j| {
            o.r[i][j] = a.r[i][0] * b.r[0][j] + a.r[i][1] * b.r[1][j] + a.r[i][2] * b.r[2][j] + if (j == 3) a.r[i][3] else 0;
        };
        return o;
    }
    pub fn origin(m: M) V {
        return .{ m.r[0][3], m.r[1][3], m.r[2][3] };
    }
    pub fn scaleZ(m: M) f32 {
        return len(.{ m.r[0][2], m.r[1][2], m.r[2][2] });
    }
    pub fn det(m: M) f32 {
        return dot(.{ m.r[0][0], m.r[0][1], m.r[0][2] }, cross(.{ m.r[1][0], m.r[1][1], m.r[1][2] }, .{ m.r[2][0], m.r[2][1], m.r[2][2] }));
    }
    /// つぶれて逆行列が作れないときは null。
    pub fn inverse(m: M) ?M {
        const a: V = .{ m.r[0][0], m.r[0][1], m.r[0][2] };
        const b: V = .{ m.r[1][0], m.r[1][1], m.r[1][2] };
        const c: V = .{ m.r[2][0], m.r[2][1], m.r[2][2] };
        const d = dot(a, cross(b, c));
        if (!(@abs(d) > 1e-30)) return null;
        const k = 1 / d;
        const x = scale(cross(b, c), k);
        const y = scale(cross(c, a), k);
        const z = scale(cross(a, b), k);
        const o = m.origin();
        var q: M = .{ .r = .{ .{ x[0], y[0], z[0], 0 }, .{ x[1], y[1], z[1], 0 }, .{ x[2], y[2], z[2], 0 } } };
        const t = q.dir(o);
        for (0..3) |i| q.r[i][3] = -@as([3]f32, t)[i];
        return q;
    }
    /// 向きは x, y, z の順に回す角度 (ラジアン)。
    pub fn euler(e: V) M {
        const cx, const sx = .{ @cos(e[0]), @sin(e[0]) };
        const cy, const sy = .{ @cos(e[1]), @sin(e[1]) };
        const cz, const sz = .{ @cos(e[2]), @sin(e[2]) };
        return .{ .r = .{
            .{ cy * cz, sx * sy * cz - cx * sz, cx * sy * cz + sx * sz, 0 },
            .{ cy * sz, sx * sy * sz + cx * cz, cx * sy * sz - sx * cz, 0 },
            .{ -sy, sx * cy, cx * cy, 0 },
        } };
    }
    pub fn place(at: V, e: V, s: V) M {
        var m = euler(e);
        const k: [3]f32 = s;
        const p: [3]f32 = at;
        for (0..3) |i| {
            for (0..3) |j| m.r[i][j] *= k[j];
            m.r[i][3] = p[i];
        }
        return m;
    }
    /// x, y, z 軸の向きと場所から作る。
    pub fn axes(x: V, y: V, z: V, at: V) M {
        return .{ .r = .{ .{ x[0], y[0], z[0], at[0] }, .{ x[1], y[1], z[1], at[1] }, .{ x[2], y[2], z[2], at[2] } } };
    }
    /// カメラや照明のように、-z を d へ向ける。上は +z。
    pub fn aim(d: V, at: V) M {
        const z = -norm(d);
        var x = cross(.{ 0, 0, 1 }, z);
        x = if (len(x) < 1e-6) .{ 1, 0, 0 } else norm(x);
        return axes(x, cross(z, x), z, at);
    }
    /// 小物を面の向きへ立てる。+z を n へ、+y をなるべく上へ。
    pub fn stand(n: V) M {
        const z = norm(n);
        var x = cross(.{ 0, 0, 1 }, z);
        x = if (len(x) < 1e-6) .{ 1, 0, 0 } else norm(x);
        return axes(x, cross(z, x), z, .{ 0, 0, 0 });
    }
};

test "逆行列は元に戻す" {
    const m = M.place(.{ 1, -2, 3 }, .{ 0.3, -0.8, 1.7 }, .{ 0.5, 2, 1.3 });
    const p = v(0.2, 5, -1);
    const q = m.inverse().?.point(m.point(p));
    try std.testing.expect(len(q - p) < 1e-4);
    try std.testing.expect(M.place(.{ 0, 0, 0 }, .{ 0, 0, 0 }, .{ 1, 1, 0 }).inverse() == null);
}
