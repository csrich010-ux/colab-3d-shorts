//! 舞台。人と小物を並べ、時間を進め、カメラを動かす。
const std = @import("std");
const vec = @import("vec.zig");
const scene = @import("scene.zig");
const plan = @import("plan.zig");
const yaml = @import("yaml.zig");
const moves = @import("moves.zig");
const Character = @import("cast.zig").Character;
const props = @import("props.zig");
const Set = @import("sets.zig").Set;
const Value = yaml.Value;
const V = vec.V;
const zero = scene.zero;

const shots = std.StaticStringMap(f32).initComptime(.{ .{ "face", 1.05 }, .{ "close", 1.45 }, .{ "medium", 2.1 }, .{ "wide", 3.3 }, .{ "far", 4.5 } });

const Trip = struct { a: V, b: V, r0: f32, r1: f32, t0: f64, sec: f64, ease: plan.Ease };
const Thing = struct {
    name: []const u8,
    body: union(enum) { man: Character, prop: props.Prop },
    root: scene.Id,
    clock: f64 = 0,
    face: []const u8 = "normal",
    trip: ?Trip = null,
};

/// 計算の途中で消えないように、台本の3つの数を読む。
fn three(x: ?Value, default: V) V {
    return if (x) |q| q.vec() orelse default else default;
}
fn f32of(x: f64) f32 {
    return @floatCast(x);
}

pub const Stage = struct {
    s: *scene.Scene,
    set: Set,
    things: []Thing,
    clock: f64 = 0,
    place: *const plan.Place,
    fps: f64,
    beat: usize = 0,

    pub fn init(s: *scene.Scene, p: *const plan.Plan, place: *const plan.Place) !Stage {
        const set = try Set.init(s, place.set);
        var things: std.ArrayList(Thing) = .empty;
        try things.ensureTotalCapacity(s.a, place.put.map.len);
        for (place.put.map) |e| {
            const item = e.val;
            var up = scene.world;
            var at = three(item.get("at"), zero);
            if (item.get("in")) |x| {
                const pr = &find(things.items, x.str).?.body.prop;
                up = pr.g;
                at = switch (pr.kind) { // 座る場所、寝る場所
                    .workdesk => .{ 0, 0.52, 0.06 },
                    .chair => .{ 0, -0.02, 0.17 },
                    .lounger => .{ 0, -0.10, 0.22 },
                    .surfboard => .{ 0, 0, 0.09 },
                    else => .{ 0, 0.46, 0.33 },
                };
            } else if (item.get("atop")) |x| {
                up = find(things.items, x.str).?.body.prop.g;
            } else if (item.get("hold")) |x| {
                up = find(things.items, x.list[0].str).?.body.man.limbs[if (x.list[1].str[0] == 'l') 0 else 1].hand;
            }
            const root = try s.empty(up, at, .{ 0, 0, f32of(item.number("turn", 0)) });
            s.node(root).size = vec.all(f32of(item.number("size", 1)));
            var th: Thing = .{ .name = e.key, .root = root, .body = undefined };
            const act = item.text("do", "idle");
            if (p.cast.get(e.key)) |who| {
                var spec = try s.a.dupe(yaml.Pair, who.map);
                for (item.map) |q| try yaml.put(s.a, &spec, q.key, q.val);
                th.body = .{ .man = try Character.init(s, e.key, .{ .map = spec }, root) };
                th.body.man.act(moves.moves.get(act).?, -1);
            } else {
                th.body = .{ .prop = try props.Prop.init(s, std.meta.stringToEnum(props.Kind, item.text("prop", e.key)).?, root, item) };
                th.body.prop.act(std.meta.stringToEnum(props.Move, item.text("do", "still")).?, -1);
            }
            things.appendAssumeCapacity(th);
        }
        return .{ .s = s, .set = set, .things = things.items, .place = place, .fps = @floatFromInt(p.fps) };
    }
    fn find(list: []Thing, name: []const u8) ?*Thing {
        for (list) |*t| if (std.mem.eql(u8, t.name, name)) return t;
        return null;
    }
    fn get(st: *Stage, name: []const u8) *Thing {
        return find(st.things, name).?;
    }

    /// 1コマ進める。場面の最初のコマから順に呼ぶ。
    pub fn step(st: *Stage, f: u32) void {
        while (st.beat + 1 < st.place.beats.len and st.place.beats[st.beat + 1].f0 <= f) st.beat += 1;
        const b = &st.place.beats[st.beat];
        const dt = if (f > st.place.f0) 1 / st.fps else 0;
        const rate = if (b.freeze) 0 else b.slow;
        st.clock += dt * rate;
        for (st.things) |*t| t.clock += dt * (if (plan.Beat.names(b.awake, t.name)) 1 else rate);
        if (f == b.f0) {
            for (b.do.map) |e| {
                const t = st.get(e.key);
                switch (t.body) {
                    .man => |*m| m.act(moves.moves.get(e.val.str).?, t.clock),
                    .prop => |*q| q.act(std.meta.stringToEnum(props.Move, e.val.str).?, t.clock),
                }
            }
            for (b.go.map) |e| st.go(st.get(e.key), e.val);
            for (b.flat.map) |e| {
                const t = st.get(e.key);
                t.body.man.press(e.val.num().?, t.clock);
            }
            for (b.face.map) |e| st.get(e.key).face = e.val.str;
        }
        for (st.things) |*t| if (t.trip) |q| {
            const k = if (q.sec <= 0) 1 else std.math.clamp((t.clock - q.t0) / q.sec, 0, 1);
            const e = f32of(switch (q.ease) {
                .out => 1 - std.math.pow(f64, 1 - k, 3),
                .in => std.math.pow(f64, k, 2.4),
                .line => k,
                .both => k * k * (3 - 2 * k),
                .back => 1 + 2.9 * std.math.pow(f64, k - 1, 3) + 1.9 * (k - 1) * (k - 1),
            });
            const n = st.s.node(t.root);
            n.at = q.a + vec.scale(q.b - q.a, e);
            n.turn[2] = q.r0 + (q.r1 - q.r0) * e;
        };
    }
    /// 立っている場所を変える。to は行き先、by は今の場所からの差。
    fn go(st: *Stage, t: *Thing, g: Value) void {
        const n = st.s.node(t.root);
        const to = if (g.get("to")) |x| x.vec().? else n.at + three(g.get("by"), zero);
        t.trip = .{
            .a = n.at,
            .b = to,
            .r0 = n.turn[2],
            .r1 = if (g.get("turn")) |x| vec.rad(f32of(x.num() orelse 0)) else n.turn[2],
            .t0 = t.clock + g.number("wait", 0),
            .sec = g.number("sec", 0.3),
            .ease = std.meta.stringToEnum(plan.Ease, g.text("ease", "out")).?,
        };
    }

    /// 今のコマの姿にする。
    pub fn pose(st: *Stage, a: std.mem.Allocator, f: u32) !void {
        const b = &st.place.beats[st.beat];
        for (st.things) |*t| switch (t.body) {
            .man => |*m| m.update(t.clock, t.face, if (f - b.f0 < b.mouth.len and plan.Beat.names(b.who, t.name)) b.mouth[f - b.f0] else 0),
            .prop => |*q| q.update(t.clock),
        };
        st.set.update(st.clock);
        const t = @as(f64, @floatFromInt(f - st.place.f0)) / st.fps;
        const k = @as(f64, @floatFromInt(f - b.f0)) / @as(f64, @floatFromInt(@max(1, b.f1 - b.f0)));
        if (b.cam != .none) st.film(b.cam, t, f32of(k)) else {
            const m = try st.s.matrices(a);
            st.aim(m, b.camera, t, f32of(k));
        }
    }
    fn look(st: *Stage, pos: V, to: V, roll: f32, lens: f32, blur: bool) void {
        const m = vec.M.aim(to - pos, pos);
        const x = V{ m.r[0][0], m.r[1][0], m.r[2][0] };
        const y = V{ m.r[0][1], m.r[1][1], m.r[2][1] };
        const c, const s = .{ @cos(vec.rad(roll)), @sin(vec.rad(roll)) };
        st.s.cam = .{
            .at = pos,
            .x = vec.scale(x, c) + vec.scale(y, s),
            .y = vec.scale(y, c) - vec.scale(x, s),
            .z = .{ m.r[0][2], m.r[1][2], m.r[2][2] },
            .half = 18 / @max(1, lens),
            .focus = @max(0.05, vec.len(to - pos) - 0.3),
            .lens = if (blur) lens / 1000 / (2 * 3.2) else 0,
        };
    }
    fn wobble(q: f32, t: f64) V {
        return .{ q * f32of(@sin(t * 57)), 0, q * f32of(@sin(t * 71)) };
    }
    /// カメラの場所を数字で決める。from / look が始め、from2 / look2 が終わり。
    fn film(st: *Stage, c: Value, t: f64, k: f32) void {
        const e = switch (std.meta.stringToEnum(plan.Ease, c.text("ease", "line")) orelse .line) {
            .out => 1 - (1 - k) * (1 - k) * (1 - k),
            .in => k * k * k,
            .both => k * k * (3 - 2 * k),
            else => k,
        };
        const from, const at = .{ three(c.get("from"), zero), three(c.get("look"), zero) };
        const pos = vec.mix(from, three(c.get("from2"), from), e);
        const to = vec.mix(at, three(c.get("look2"), at), e);
        st.look(pos + wobble(f32of(c.number("shake", 0)) * @exp(-3 * k), t), to, f32of(c.number("roll", 0)), f32of(c.number("lens", 35)), false);
    }
    fn centre(st: *Stage, m: []const vec.M, t: *const Thing) V {
        _ = st;
        return switch (t.body) {
            .man => |c| m[c.head].origin() + V{ 0, 0, 0.12 },
            .prop => m[t.root].origin() + V{ 0, 0, 0.25 * m[t.root].scaleZ() },
        };
    }
    /// shot は 'close ken push' のように、大きさ・写す相手・カメラの動きを並べたもの。
    fn aim(st: *Stage, m: []const vec.M, shot: []const u8, t: f64, k: f32) void {
        const has = struct {
            fn has(s: []const u8, w: []const u8) bool {
                var it = std.mem.tokenizeScalar(u8, s, ' ');
                while (it.next()) |x| if (std.mem.eql(u8, x, w)) return true;
                return false;
            }
        }.has;
        var size: []const u8 = "";
        var sum = zero;
        var n: f32 = 0;
        var lo = std.math.inf(f32);
        var hi = -std.math.inf(f32);
        var it = std.mem.tokenizeScalar(u8, shot, ' ');
        while (it.next()) |w| {
            if (size.len == 0 and shots.has(w)) size = w;
            if (find(st.things, w)) |th| {
                const c = st.centre(m, th);
                sum += c;
                n += 1;
                lo = @min(lo, c[0]);
                hi = @max(hi, c[0]);
            }
        }
        if (size.len == 0) size = "medium";
        var width = shots.get(size).?;
        var to: V = .{ 0, 0.1, 1.0 };
        if (n > 0) to = vec.scale(sum, 1 / n);
        if (n > 1) width = @max(width, hi - lo + 1.3);
        const wide = std.mem.eql(u8, size, "wide") or std.mem.eql(u8, size, "far");
        if (wide) to[2] = @max(1.05, to[2] - 0.15) else if (std.mem.eql(u8, size, "medium")) to[2] -= 0.18;
        if (has(shot, "push")) width *= 1.16 - 0.24 * k;
        if (has(shot, "rush")) width *= 1.35 - 0.60 * (1 - (1 - k) * (1 - k) * (1 - k));
        if (has(shot, "pull")) width *= 0.80 + 0.42 * k;
        const d = width / (36.0 / 58.0);
        var yaw: f32 = if (has(shot, "orbit")) -16 + 32 * k else if (has(shot, "left")) 24 else if (has(shot, "right")) -24 else 0;
        yaw += 0.8 * f32of(@sin(t * 0.8));
        const pitch: f32 = if (has(shot, "top")) 34 else if (has(shot, "low")) -12 else 9;
        const a, const b = .{ vec.rad(yaw), vec.rad(pitch) };
        var pos = to + V{ -d * @sin(a) * @cos(b), -d * @cos(a) * @cos(b), d * @sin(b) };
        pos[2] = @max(pos[2], 0.12);
        if (has(shot, "shake")) pos += wobble(0.012 * d * @exp(-3 * k), t);
        st.look(pos, to, if (has(shot, "tilt")) 9 else 0, 58, !wide);
    }
};
