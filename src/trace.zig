//! 光をたどって絵にする所。CPU と GPU で同じコードを使う。
const std = @import("std");
const builtin = @import("builtin");
const vec = @import("vec.zig");
const V = vec.V;
const M = vec.M;

pub const on_gpu = builtin.cpu.arch == .nvptx64;
fn Ptr(comptime T: type) type {
    return if (on_gpu) [*]addrspace(.global) const T else [*]const T;
}

/// 2つの子の箱をまとめて持つ。kid は次の番号か、先頭のビットが立っていれば中身。
pub const Node = extern struct {
    lo: [2][3]f32,
    hi: [2][3]f32,
    kid: [2]u32,
    pad: [2]u32 = .{ 0, 0 },
};
pub const leaf_bit: u32 = 1 << 31;
pub fn leaf(first: u32, count: u32) u32 {
    return leaf_bit | count << 27 | first;
}
pub const Tri = extern struct { p: [3]f32, a: [3]f32, b: [3]f32, n: [3][3]f32 };
pub const Inst = extern struct { inv: M, root: u32, mat: u32, shadow: u32, pad: u32 = 0 };
pub const Mat = extern struct { base: [3]f32, rough: f32, glow: f32, coat: f32, metal: f32, glass: f32 };
pub const Light = extern struct {
    pub const disk = 0;
    pub const sun = 1;
    kind: u32,
    size: f32, // 円の半径。太陽は見かけの角度の半分の cos
    at: [3]f32,
    dir: [3]f32, // 光の進む向き
    glow: [3]f32, // 明るさ
};
pub const Camera = extern struct { at: [3]f32, x: [3]f32, y: [3]f32, z: [3]f32, half: f32, focus: f32, lens: f32 };
pub const Sky = extern struct { low: [3]f32, high: [3]f32, ramp: f32 };

pub const Scene = extern struct {
    nodes: u64,
    tris: u64,
    insts: u64,
    mats: u64,
    lights: u64,
    n_lights: u32,
    top: u32,
    w: u32,
    h: u32,
    cam: Camera,
    sky: Sky,
    seed: u32,
    pad: u32 = 0,

    inline fn node(s: *const Scene, i: u32) Node {
        return at(Node, s.nodes, i);
    }
    inline fn tri(s: *const Scene, i: u32) Tri {
        return at(Tri, s.tris, i);
    }
    inline fn inst(s: *const Scene, i: u32) Inst {
        return at(Inst, s.insts, i);
    }
    inline fn light(s: *const Scene, i: u32) Light {
        return at(Light, s.lights, i);
    }
};
/// 書きこみもする所の i 番目。
pub inline fn ptr(comptime T: type, base: u64, i: u64) *T {
    return @ptrFromInt(base + i * @sizeOf(T));
}
inline fn at(comptime T: type, base: u64, i: u32) T {
    return @as(Ptr(T), @ptrFromInt(base))[i];
}

// ---- 数学。GPU には sin などの命令があるので、それを使う

inline fn cosOf(x: f32) f32 {
    if (!on_gpu) return @cos(x);
    return asm ("cos.approx.f32 %[r], %[x];"
        : [r] "=f" (-> f32),
        : [x] "f" (x),
    );
}
inline fn sinOf(x: f32) f32 {
    if (!on_gpu) return @sin(x);
    return asm ("sin.approx.f32 %[r], %[x];"
        : [r] "=f" (-> f32),
        : [x] "f" (x),
    );
}
pub inline fn log2Of(x: f32) f32 {
    if (!on_gpu) return @log2(x);
    return asm ("lg2.approx.f32 %[r], %[x];"
        : [r] "=f" (-> f32),
        : [x] "f" (x),
    );
}
pub inline fn exp2Of(x: f32) f32 {
    if (!on_gpu) return @exp2(x);
    return asm ("ex2.approx.f32 %[r], %[x];"
        : [r] "=f" (-> f32),
        : [x] "f" (x),
    );
}
pub inline fn expOf(x: f32) f32 {
    return exp2Of(x * std.math.log2e);
}
inline fn root(x: f32) f32 {
    return @sqrt(@max(x, 0));
}
inline fn p5(x: f32) f32 {
    const y = x * x;
    return y * y * x;
}
pub inline fn lum(c: V) f32 {
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}

// ---- かたよりの少ない乱数 (並べ替えた Sobol 列)

inline fn hash(a: u32, b: u32) u32 {
    var x = a ^ (b *% 0x9e3779b9);
    x = (x ^ (x >> 16)) *% 0x7feb352d;
    x = (x ^ (x >> 15)) *% 0x846ca68b;
    return x ^ (x >> 16);
}
inline fn shuffle(bits: u32, seed: u32) u32 {
    var x = @bitReverse(bits);
    x +%= seed;
    x ^= x *% 0x6c50b47c;
    x ^= x *% 0xb82f1e52;
    x ^= x *% 0xc7afe638;
    x ^= x *% 0x8d22f6e6;
    return @bitReverse(x);
}
const Dice = struct {
    i: u32,
    seed: u32,
    d: u32 = 0,

    inline fn two(q: *Dice) [2]f32 {
        const s = hash(q.seed, q.d);
        q.d += 1;
        const k = shuffle(q.i, s);
        var y: u32 = 0;
        var bit: u32 = 1 << 31;
        var n = k;
        while (n != 0) : (n >>= 1) {
            if (n & 1 != 0) y ^= bit;
            bit ^= bit >> 1;
        }
        const e = 1.0 / 4294967808.0;
        return .{
            @as(f32, @floatFromInt(shuffle(@bitReverse(k), hash(s, 1)))) * e,
            @as(f32, @floatFromInt(shuffle(y, hash(s, 2)))) * e,
        };
    }
};

inline fn onDisk(u: [2]f32) [2]f32 {
    const x, const y = .{ 2 * u[0] - 1, 2 * u[1] - 1 };
    if (x == 0 and y == 0) return .{ 0, 0 };
    var r: f32 = x;
    var t: f32 = undefined;
    if (@abs(x) > @abs(y)) t = (vec.pi / 4.0) * (y / x) else {
        r = y;
        t = vec.pi / 2.0 - (vec.pi / 4.0) * (x / y);
    }
    return .{ r * cosOf(t), r * sinOf(t) };
}
const Frame = struct {
    x: V,
    y: V,
    z: V,
    inline fn init(n: V) Frame {
        const s: f32 = if (n[2] >= 0) 1 else -1;
        const a = -1 / (s + n[2]);
        const b = n[0] * n[1] * a;
        return .{ .x = .{ 1 + s * n[0] * n[0] * a, s * b, -s * n[0] }, .y = .{ b, s + n[1] * n[1] * a, -n[1] }, .z = n };
    }
    inline fn out(f: Frame, p: V) V {
        return vec.scale(f.x, p[0]) + vec.scale(f.y, p[1]) + vec.scale(f.z, p[2]);
    }
    inline fn in(f: Frame, p: V) V {
        return .{ vec.dot(f.x, p), vec.dot(f.y, p), vec.dot(f.z, p) };
    }
};

// ---- 当たる所をさがす

pub const Hit = struct { t: f32, u: f32 = 0, v: f32 = 0, tri: u32 = 0, inst: u32 = std.math.maxInt(u32) };
const back = std.math.maxInt(u32); // 物の中から外へ戻る印
pub const deep = 64;

pub fn find(s: *const Scene, from: V, dir: V, far: f32, comptime any: bool) Hit {
    var h: Hit = .{ .t = far };
    var stack: [deep]u32 = undefined;
    var n: u32 = 0;
    var o = from;
    var d = dir;
    var inv = vec.all(1) / d;
    var now = s.top;
    var inside: u32 = back;
    while (true) {
        if (now & leaf_bit == 0) {
            const q = s.node(now);
            var t: [2]f32 = undefined;
            var ok: [2]bool = undefined;
            inline for (0..2) |k| {
                const a = (@as(V, q.lo[k]) - o) * inv;
                const b = (@as(V, q.hi[k]) - o) * inv;
                const lo = @min(a, b);
                const hi = @max(a, b);
                t[k] = @max(@max(lo[0], lo[1]), @max(lo[2], 0));
                ok[k] = t[k] <= @min(@min(hi[0], hi[1]), @min(hi[2], h.t)) * 1.0000004;
            }
            if (ok[0] and ok[1]) {
                const near: u32 = if (t[0] <= t[1]) 0 else 1;
                if (n < deep) {
                    stack[n] = if (near == 0) q.kid[1] else q.kid[0];
                    n += 1;
                }
                now = if (near == 0) q.kid[0] else q.kid[1];
                continue;
            }
            if (ok[0] or ok[1]) {
                now = if (ok[0]) q.kid[0] else q.kid[1];
                continue;
            }
        } else if (now == back) {
            o = from;
            d = dir;
            inv = vec.all(1) / d;
            inside = back;
        } else if (inside == back) { // 物に入る
            if ((now >> 27) & 15 != 0) {
                const i = now & 0x7ffffff;
                const q = s.inst(i);
                if ((!any or q.shadow != 0) and n < deep) {
                    stack[n] = back;
                    n += 1;
                    o = q.inv.point(from);
                    d = q.inv.dir(dir);
                    inv = vec.all(1) / d;
                    inside = i;
                    now = q.root;
                    continue;
                }
            }
        } else {
            const first = now & 0x7ffffff;
            var i: u32 = first;
            while (i < first + ((now >> 27) & 15)) : (i += 1) {
                const q = s.tri(i);
                const a: V, const b: V = .{ q.a, q.b };
                const p = vec.cross(d, b);
                const det = vec.dot(a, p);
                if (det == 0) continue;
                const k = 1 / det;
                const w = o - @as(V, q.p);
                const u = vec.dot(w, p) * k;
                if (u < 0 or u > 1) continue;
                const c = vec.cross(w, a);
                const v = vec.dot(d, c) * k;
                if (v < 0 or u + v > 1) continue;
                const t = vec.dot(b, c) * k;
                if (t > 0 and t < h.t) {
                    h = .{ .t = t, .u = u, .v = v, .tri = i, .inst = inside };
                    if (any) return h;
                }
            }
        }
        if (n == 0) return h;
        n -= 1;
        now = stack[n];
    }
}

// ---- 質感

const Look = struct {
    f0: V,
    diffuse: V, // 重みつき
    alpha: f32,
    boost: V, // 荒い金属で失われる明るさを戻す
    coat: f32,
    pc: f32, // それぞれを選ぶ確率
    ps: f32,
};
const coat_alpha: f32 = 0.03 * 0.03;

/// 面全体でどれだけ反射するか (近似式)。
inline fn reflectance(rough: f32, nv: f32) [2]f32 {
    const x = 1 - rough;
    const y = 0.0425 - 0.0275 * rough;
    const z = 1.04 - 0.572 * rough;
    const w = -0.04 + 0.022 * rough;
    const a = @min(x * x, exp2Of(-9.28 * nv)) * x + y;
    return .{ -1.04 * a + z, 1.04 * a + w };
}

inline fn look(m: Mat, nv: f32, plain: bool) Look {
    const base: V = m.base;
    if (plain) return .{ .f0 = vec.all(0), .diffuse = vec.scale(base, 1 - m.metal), .alpha = 1, .boost = vec.all(1), .coat = 0, .pc = 0, .ps = 0 };
    const f0 = vec.mix(vec.all(0.04), base, m.metal);
    const e = reflectance(m.rough, nv);
    const whole = @max(e[0] + e[1], 0.05);
    const boost = vec.all(1) + vec.scale(f0, 1 / whole - 1);
    const spec = (vec.scale(f0, e[0]) + vec.all(e[1])) * boost;
    const c = m.coat * (0.04 + 0.96 * p5(1 - nv));
    const dif = vec.scale(base, (1 - m.metal) * (1 - (0.04 * e[0] + e[1])));
    const a = lum(spec) * (1 - c);
    const b = lum(dif) * (1 - c);
    const sum = @max(a + b + c, 1e-6);
    return .{ .f0 = f0, .diffuse = dif, .alpha = @max(m.rough * m.rough, 1e-3), .boost = boost, .coat = m.coat, .pc = c / sum, .ps = a / sum };
}
inline fn ggx(a: f32, nh: f32) f32 {
    const d = nh * nh * (a * a - 1) + 1;
    return a * a / (vec.pi * d * d);
}
inline fn lam(a: f32, c: f32) f32 {
    return 0.5 * (root(1 + a * a * (1 - c * c) / @max(c * c, 1e-8)) - 1);
}
const Value = struct { f: V, pdf: f32 };

/// w から来た光が v へどれだけ返るか。どちらも面から見た向き。
inline fn shine(q: Look, v: V, w: V) Value {
    if (w[2] <= 0 or v[2] <= 0) return .{ .f = vec.all(0), .pdf = 0 };
    var o: Value = .{ .f = vec.scale(q.diffuse, w[2] / vec.pi), .pdf = (1 - q.pc - q.ps) * w[2] / vec.pi };
    if (q.pc + q.ps == 0) return o;
    const h = vec.norm(v + w);
    const vh = @max(vec.dot(v, h), 1e-6);
    const fr = p5(1 - vh);
    var under: f32 = 1;
    if (q.coat > 0) {
        const c = q.coat * (0.04 + 0.96 * fr);
        under = (1 - q.coat * (0.04 + 0.96 * p5(1 - v[2]))) * (1 - q.coat * (0.04 + 0.96 * p5(1 - w[2])));
        const d = ggx(coat_alpha, h[2]);
        const lv, const lw = .{ lam(coat_alpha, v[2]), lam(coat_alpha, w[2]) };
        o.f = vec.scale(o.f, under) + vec.all(c * d / (4 * v[2] * (1 + lv + lw)));
        o.pdf += q.pc * d / (4 * v[2] * (1 + lv));
    }
    const d = ggx(q.alpha, h[2]);
    const lv, const lw = .{ lam(q.alpha, v[2]), lam(q.alpha, w[2]) };
    const f = (q.f0 + vec.scale(vec.all(1) - q.f0, fr)) * q.boost;
    o.f += vec.scale(f, under * d / (4 * v[2] * (1 + lv + lw)));
    o.pdf += q.ps * d / (4 * v[2] * (1 + lv));
    return o;
}
/// 見える向きにそろえて、鏡の小さな面を1つ選ぶ。
inline fn facet(a: f32, v: V, u: [2]f32) V {
    const s = vec.norm(.{ v[0] * a, v[1] * a, v[2] });
    const t = 2 * vec.pi * u[0];
    const z = (1 - u[1]) * (1 + s[2]) - s[2];
    const r = root(1 - z * z);
    const h = vec.v(r * cosOf(t), r * sinOf(t), z) + s;
    return vec.norm(.{ h[0] * a, h[1] * a, @max(h[2], 1e-6) });
}

// ---- 照明

/// どの照明を選ぶかの重み。近くて明るいものほど選ばれやすい。
inline fn weight(l: Light, p: V, n: V) f32 {
    if (l.kind == Light.sun) return lum(l.glow) * 2 * vec.pi * (1 - l.size) * (0.1 + @max(0, -vec.dot(n, l.dir)));
    const d = @as(V, l.at) - p;
    const q = @max(vec.dot(d, d), 1e-6);
    const cl = -vec.dot(d, l.dir);
    if (cl <= 0) return 0; // 照明の裏側
    const k = 1 / @sqrt(q);
    return lum(l.glow) * l.size * l.size * vec.pi / (q + l.size * l.size) * (cl * k + 0.02) * (0.1 + @max(0, vec.dot(n, d) * k));
}
inline fn lightSum(s: *const Scene, p: V, n: V) f32 {
    var sum: f32 = 0;
    var i: u32 = 0;
    while (i < s.n_lights) : (i += 1) sum += weight(s.light(i), p, n);
    return sum;
}
inline fn skyAt(k: Sky, d: V) V {
    if (k.ramp <= 0) return k.low;
    return vec.mix(k.low, k.high, @min(@max(d[2] / k.ramp, 0), 1));
}
inline fn power(a: f32, b: f32) f32 {
    return a * a / @max(a * a + b * b, 1e-30);
}
inline fn clampLight(c: V, on: bool) V {
    const x = c[0] + c[1] + c[2];
    if (!(x < 1e8)) return vec.all(0); // 計算できなかった点は捨てる
    return if (on and x > 12) vec.scale(c, 12 / x) else c;
}

pub const Sample = struct { color: V, albedo: V, normal: V, depth: f32 };

/// 画素 (x, y) の光を1本たどる。
pub fn path(s: *const Scene, x: u32, y: u32, i: u32) Sample {
    var q: Dice = .{ .i = i, .seed = hash(hash(x, y), s.seed) };
    const j = q.two();
    const e = q.two();
    // 画素の中と少し外をぼかして拾う
    const px = @as(f32, @floatFromInt(x)) + 0.5 + tent(j[0]);
    const py = @as(f32, @floatFromInt(y)) + 0.5 + tent(j[1]);
    const w: f32 = @floatFromInt(s.w);
    const c = s.cam;
    const sx = (px / w * 2 - 1) * c.half;
    const sy = (@as(f32, @floatFromInt(s.h)) - py * 2) / w * c.half;
    var o: V = c.at;
    var d = vec.scale(c.x, sx) + vec.scale(c.y, sy) - @as(V, c.z);
    if (c.lens > 0) { // ピントの合わない所をぼかす
        const r = onDisk(e);
        const off = vec.scale(c.x, r[0] * c.lens) + vec.scale(c.y, r[1] * c.lens);
        d = vec.scale(d, c.focus) - off;
        o += off;
    }
    d = vec.norm(d);

    var sum = vec.all(0);
    var thr = vec.all(1);
    var out: Sample = .{ .color = sum, .albedo = vec.all(0), .normal = vec.all(0), .depth = 1e4 };
    var seen = false;
    var bounce: u32 = 0;
    var soft: u32 = 0;
    var hard: u32 = 0;
    var clear: u32 = 0;
    var pdf: f32 = 0; // 直前の向きを選んだ確率
    var n0 = vec.all(0);
    var total: f32 = 0;
    while (true) {
        const h = find(s, o, d, 1e30, false);
        const later = bounce > 0;
        if (later) { // 跳ね返った先に照明があるか
            var k: u32 = 0;
            while (k < s.n_lights) : (k += 1) {
                const l = s.light(k);
                const cl = vec.dot(d, l.dir);
                if (l.kind == Light.sun) {
                    if (h.inst != back or -cl < l.size) continue;
                    const pl = weight(l, o, n0) / @max(total, 1e-20) / (2 * vec.pi * (1 - l.size));
                    sum += clampLight(thr * vec.scale(l.glow, power(pdf, pl)), true);
                } else {
                    if (cl >= 0) continue;
                    const t = vec.dot(@as(V, l.at) - o, l.dir) / cl;
                    if (t <= 0 or t >= h.t) continue;
                    const r = o + vec.scale(d, t) - @as(V, l.at);
                    if (vec.dot(r, r) > l.size * l.size) continue;
                    const pl = weight(l, o, n0) / @max(total, 1e-20) * t * t / (-cl * vec.pi * l.size * l.size);
                    sum += clampLight(thr * vec.scale(l.glow, power(pdf, pl)), true);
                }
            }
        }
        if (h.inst == back) {
            const k = skyAt(s.sky, d);
            sum += clampLight(thr * k, later);
            if (!seen) out.albedo = @min(k, vec.all(1));
            break;
        }
        const it = s.inst(h.inst);
        const m = at(Mat, s.mats, it.mat);
        const tr = s.tri(h.tri);
        const gn = vec.norm(it.inv.turned(vec.cross(tr.a, tr.b)));
        const face: f32 = if (vec.dot(gn, d) > 0) -1 else 1;
        const g = vec.scale(gn, face);
        const smooth = vec.scale(tr.n[0], 1 - h.u - h.v) + vec.scale(tr.n[1], h.u) + vec.scale(tr.n[2], h.v);
        var n = vec.norm(it.inv.turned(smooth));
        if (vec.dot(n, gn) < 0) n = -n;
        n = vec.scale(n, face);
        const nd = vec.dot(n, d);
        if (nd > -0.02) n = vec.norm(n - vec.scale(d, nd + 0.02)); // 裏を向いてしまう所を直す
        const p = o + vec.scale(d, h.t);
        const eps = 1e-5 * (1 + @max(@abs(p[0]), @max(@abs(p[1]), @abs(p[2]))) + h.t * 0.05);

        if (m.glass > 0) { // 透明な玉。ふちだけ白く光って映りこむ
            const u = q.two();
            const nv = -vec.dot(n, d);
            if (u[0] >= 0.42 * (1 - exp2Of(0.7 * log2Of(@max(nv, 1e-4))))) {
                clear += 1;
                if (clear > 6) break;
                o = p - vec.scale(g, eps);
                continue;
            }
            sum += clampLight(thr * vec.scale(m.base, 0.55), later);
            hard += 1;
            bounce += 1;
            if (hard > 2) break;
            d = d + vec.scale(n, 2 * nv);
            if (vec.dot(d, g) <= 0) break;
            o = p + vec.scale(g, eps);
            pdf = 1e10;
            n0 = n;
            total = lightSum(s, o, n);
            continue;
        }

        const f = Frame.init(n);
        const v = f.in(-d);
        const k = look(m, v[2], soft > 0);
        const base: V = m.base;
        if (!seen) {
            seen = true;
            const bright = if (m.glow > 0) @min(vec.scale(base, m.glow), vec.all(1)) else k.diffuse + vec.scale(k.f0, 0.5);
            out = .{ .color = sum, .albedo = bright, .normal = n, .depth = h.t };
        }
        if (m.glow > 0) sum += clampLight(thr * vec.scale(base, m.glow), later);
        const from = p + vec.scale(g, eps);
        total = lightSum(s, from, n);
        if (total > 0) { // 照明へ向けて直接たしかめる
            const u = q.two();
            const w2 = q.two();
            var pick = w2[0] * total;
            var l: Light = undefined;
            var pw: f32 = 0;
            var a: u32 = 0;
            while (a < s.n_lights) : (a += 1) {
                const one = s.light(a);
                const wt = weight(one, from, n);
                if (wt > 0) {
                    l = one;
                    pw = wt;
                    if (pick < wt) break;
                }
                pick -= wt;
            }
            var to: V = undefined;
            var far: f32 = 1e30;
            var pl: f32 = 0;
            if (l.kind == Light.sun) {
                const cz = 1 - u[0] * (1 - l.size);
                const r = root(1 - cz * cz);
                to = Frame.init(-@as(V, l.dir)).out(.{ r * cosOf(2 * vec.pi * u[1]), r * sinOf(2 * vec.pi * u[1]), cz });
                pl = pw / total / (2 * vec.pi * (1 - l.size));
            } else {
                const r = onDisk(u);
                const fl = Frame.init(l.dir);
                const spot = @as(V, l.at) + vec.scale(fl.x, r[0] * l.size) + vec.scale(fl.y, r[1] * l.size);
                far = vec.len(spot - from);
                to = vec.scale(spot - from, 1 / @max(far, 1e-9));
                const cl = -vec.dot(to, l.dir);
                if (cl > 1e-5) pl = pw / total * far * far / (cl * vec.pi * l.size * l.size);
                far *= 0.9999;
            }
            if (pl > 0 and vec.dot(to, g) > 0) {
                const r = shine(k, v, f.in(to));
                if (r.pdf > 0 and find(s, from, to, far, true).inst == back)
                    sum += clampLight(thr * r.f * vec.scale(l.glow, power(pl, r.pdf) / pl), later);
            }
        }
        // 次の向き
        const u = q.two();
        const pick = q.two();
        var to: V = undefined;
        if (pick[0] < k.pc + k.ps) {
            hard += 1;
            const half = facet(if (pick[0] < k.pc) coat_alpha else k.alpha, v, u);
            to = vec.scale(half, 2 * vec.dot(v, half)) - v;
        } else {
            soft += 1;
            const r = onDisk(u);
            to = .{ r[0], r[1], root(1 - r[0] * r[0] - r[1] * r[1]) };
        }
        bounce += 1;
        if (bounce > 5 or soft > 3 or hard > 2) break;
        const r = shine(k, v, to);
        d = f.out(to);
        if (r.pdf <= 0 or vec.dot(d, g) <= 0) break;
        thr *= vec.scale(r.f, 1 / r.pdf);
        pdf = r.pdf;
        n0 = n;
        o = from;
        if (bounce > 1) { // 暗くなった光は、確率で打ち切る
            const keep = @min(0.95, @max(thr[0], @max(thr[1], thr[2])));
            if (pick[1] >= keep) break;
            thr = vec.scale(thr, 1 / keep);
        }
    }
    out.color = sum;
    return out;
}
inline fn tent(u: f32) f32 {
    return if (u < 0.5) 0.85 * (@sqrt(2 * u) - 1) else 0.85 * (1 - @sqrt(2 - 2 * u));
}

/// 画素ごとの合計。color[3] は明るさの2乗、normal[3] は奥行き。
pub const Pixel = extern struct { color: [4]f32, albedo: [4]f32, normal: [4]f32 };

pub fn pixel(s: *const Scene, x: u32, y: u32, first: u32, count: u32) Pixel {
    var c = vec.all(0);
    var a = vec.all(0);
    var n = vec.all(0);
    var z: f32 = 0;
    var sq: f32 = 0;
    var i = first;
    while (i < first + count) : (i += 1) {
        const r = path(s, x, y, i);
        c += r.color;
        a += r.albedo;
        n += r.normal;
        z += r.depth;
        const l = lum(r.color);
        sq += l * l;
    }
    return .{ .color = .{ c[0], c[1], c[2], sq }, .albedo = .{ a[0], a[1], a[2], @floatFromInt(count) }, .normal = .{ n[0], n[1], n[2], z } };
}
/// 前に集めた分へ足す。
pub inline fn add(p: *Pixel, r: Pixel) void {
    inline for (.{ "color", "albedo", "normal" }) |f| inline for (0..4) |i| {
        @field(p, f)[i] += @field(r, f)[i];
    };
}
