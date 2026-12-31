//! 台本を読んで、何コマ目に何が起きるかを決める。まちがいはここで全部見つける。
const std = @import("std");
const yaml = @import("yaml.zig");
const moves = @import("moves.zig");
const props = @import("props.zig");
const sound = @import("sound.zig");
const Rnd = @import("rnd.zig").Rnd;
const Value = yaml.Value;
const Allocator = std.mem.Allocator;

pub const Layout = enum {
    safe, // アプリのボタンや説明文が重なる所を避ける
    full,
    pub fn top(l: Layout) u32 {
        return if (l == .safe) 400 else 0;
    }
    pub fn high(l: Layout) u32 {
        return if (l == .safe) 1200 else 1920;
    }
};
pub const Fx = enum { lines, dark, flash, punch, shake, red, split, gray, rewind, cold, holy };
pub const Ease = enum { out, in, line, both, back };
pub const Beat = struct {
    f0: u32,
    f1: u32,
    do: Value,
    face: Value,
    go: Value,
    flat: Value,
    who: []const Value,
    awake: []const Value,
    slow: f64,
    freeze: bool,
    camera: []const u8,
    cam: Value,
    mouth: []const f32,

    pub fn names(list: []const Value, name: []const u8) bool {
        for (list) |x| if (x == .str and std.mem.eql(u8, x.str, name)) return true;
        return false;
    }
};
pub const Place = struct { set: Value, put: Value, f0: u32, f1: u32, beats: []const Beat };
pub const Text = struct { a: f64, b: f64, text: []const u8, hot: bool = false };
pub const Combo = struct { a: f64, b: f64, n: i64 };
pub const Count = struct { a: f64, b: f64, spec: Value };
pub const Effect = struct { a: f64, b: f64, set: std.EnumSet(Fx) };
pub const Cue = struct { at: f64, name: []const u8 };
pub const Song = struct { a: f64, b: f64, mood: []const u8 };
pub const Voice = struct { at: f64, wav: []const f32 };

/// 声の出し方。声を使わないときは null を渡す。
pub const Talker = struct {
    ctx: *anyopaque,
    speak: *const fn (ctx: *anyopaque, a: Allocator, text: []const u8, voice: []const u8, speed: f64) anyerror![]const f32,
};
pub const Options = struct { fps: u32 = 24, talk: ?Talker = null, dir: []const u8 = "." };

pub const Plan = struct {
    a: Allocator,
    io: std.Io,
    trouble: []const u8 = "",
    title: []const []const u8 = &.{},
    accent: []const u8 = "#ffd84a",
    layout: Layout = .safe,
    combo_word: []const u8 = "回避！",
    fps: u32 = 24,
    frames: u32 = 0,
    seconds: f64 = 0,
    cast: Value = .{ .map = &.{} },
    scenes: []const Place = &.{},
    subs: std.ArrayList(Text) = .empty,
    tags: std.ArrayList(Text) = .empty,
    words: std.ArrayList(Text) = .empty,
    combos: std.ArrayList(Combo) = .empty,
    counts: std.ArrayList(Count) = .empty,
    fx: std.ArrayList(Effect) = .empty,
    sfx: std.ArrayList(Cue) = .empty,
    music: std.ArrayList(Song) = .empty,
    voices: std.ArrayList(Voice) = .empty,
    track: ?[]f32 = null, // できあがった音

    pub fn fail(p: *Plan, comptime fmt: []const u8, args: anytype) error{ BadStory, OutOfMemory } {
        p.trouble = std.fmt.allocPrint(p.a, fmt, args) catch return error.OutOfMemory;
        return error.BadStory;
    }

    pub fn load(p: *Plan, path: []const u8, o: Options) !void {
        const text = std.Io.Dir.cwd().readFileAlloc(p.io, path, p.a, .limited(4 << 20)) catch |e| return switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            error.StreamTooLong => p.fail("{s} が大きすぎます", .{path}),
            else => p.fail("{s} を開けません", .{path}),
        };
        try p.read(text, o);
    }
    pub fn read(p: *Plan, text: []const u8, o: Options) !void {
        var why: yaml.Trouble = .{};
        const story = yaml.parse(p.a, text, &why) catch |e| return if (e == error.BadYaml) p.fail("{d}行目: {s}", .{ why.line, why.why }) else e;
        if (story != .map) return p.fail("台本は「title: …」のような形で書いてください", .{});
        try p.build(story, o);
    }

    fn mapped(p: *Plan, x: ?Value, where: []const u8, what: []const u8) !yaml.Map {
        const q = x orelse return &.{};
        return switch (q) {
            .none => &.{},
            .map => |m| m,
            else => p.fail("{s}: {s} は「名前: 中身」の形で書いてください", .{ where, what }),
        };
    }

    /// as: で同じ人を別の名前で出し、many: で大勢に増やす。
    fn spread(p: *Plan, sc: Value, where: []const u8, crowd: *Crowds) !Value {
        var put: yaml.Map = &.{};
        for (try p.mapped(sc.get("put"), where, "put")) |e| {
            const item: Value = switch (e.val) {
                .none => .{ .map = &.{} },
                .map => e.val,
                else => return p.fail("{s}: put の「{s}」は {{ }} の形で書いてください", .{ where, e.key }),
            };
            const n = item.number("many", 0);
            const who = item.get("as");
            if (who) |w| if (w != .str or !p.cast.has(w.str)) return p.fail("{s}: as の「{s}」が cast にいません", .{ where, try w.show(p.a) });
            if (n <= 0) {
                if (who) |w| try yaml.put(p.a, &p.cast.map, e.key, p.cast.get(w.str).?);
                try yaml.put(p.a, &put, e.key, item);
                continue;
            }
            if (n > 200) return p.fail("{s}: many は 200 までです", .{where});
            if (who == null) return p.fail("{s}: many を使うときは as: で、だれを増やすか書いてください", .{where});
            var r = Rnd.named(e.key);
            const wide: usize = @intFromFloat(std.math.clamp(item.number("wide", 5), 1, 200));
            const step: [3]f32 = if (item.get("step")) |s| s.vec() orelse .{ 1, 1, 0 } else .{ 1, 1, 0 };
            const mess = item.number("mess", 0.25);
            const at: [3]f32 = if (item.get("at")) |x| x.vec() orelse .{ 0, 0, 0 } else .{ 0, 0, 0 };
            var list: std.ArrayList([]const u8) = .empty;
            for (0..@intFromFloat(n)) |i| {
                const one = try std.fmt.allocPrint(p.a, "{s}{d}", .{ e.key, i });
                try list.append(p.a, one);
                var person = try p.a.dupe(yaml.Pair, p.cast.get(who.?.str).?.map); // もとの人は書きかえない
                try yaml.put(p.a, &person, "late", .{ .float = r.uniform(0, 3) });
                try yaml.put(p.a, &p.cast.map, one, .{ .map = person });
                const row: f64 = @floatFromInt(i / wide);
                const col: f64 = @floatFromInt(i % wide);
                const w: f64 = @floatFromInt(wide);
                const x = at[0] + (col - (w - 1) / 2 + 0.5 * @mod(row, 2)) * step[0] + r.uniform(-mess, mess);
                const y = at[1] + row * step[1] + r.uniform(-mess, mess);
                const spot = try p.a.dupe(Value, &.{ .{ .float = x }, .{ .float = y }, .{ .float = at[2] } });
                var here = try p.a.dupe(yaml.Pair, item.map);
                try yaml.put(p.a, &here, "at", .{ .list = spot });
                try yaml.put(p.a, &put, one, .{ .map = here });
            }
            try crowd.put(p.a, e.key, list.items);
        }
        return .{ .map = put };
    }
    const Crowds = std.StringHashMapUnmanaged([]const []const u8);

    /// まとめた名前を、ひとりずつに分ける。
    fn each(p: *Plan, x: ?Value, crowd: *const Crowds, where: []const u8, what: []const u8, put: Value) !Value {
        var o: yaml.Map = &.{};
        for (try p.mapped(x, where, what)) |e| {
            const list = crowd.get(e.key) orelse &[_][]const u8{e.key};
            for (list) |one| {
                if (put.map.len == 0 or !known(put, one)) return p.fail("{s}: 「{s}」が put にありません", .{ where, one });
                try yaml.put(p.a, &o, try p.a.dupe(u8, one), e.val);
            }
        }
        return .{ .map = o };
    }
    fn people(p: *Plan, x: ?Value, crowd: *const Crowds, where: []const u8, what: []const u8, put: Value) ![]const Value {
        var o: std.ArrayList(Value) = .empty;
        for (try Value.listed(x, p.a)) |q| {
            if (q != .str) return p.fail("{s}: {s} には名前を書いてください", .{ where, what });
            const list = crowd.get(q.str) orelse &[_][]const u8{q.str};
            for (list) |one| {
                if (!known(put, one) and !std.mem.eql(u8, what, "who")) return p.fail("{s}: {s} の「{s}」が put にありません", .{ where, what, one });
                try o.append(p.a, .{ .str = try p.a.dupe(u8, one) });
            }
        }
        return o.items;
    }
    fn known(put: Value, name: []const u8) bool {
        for (put.map) |e| if (std.mem.eql(u8, e.key, name)) return true;
        return false;
    }
    fn inCast(p: *const Plan, name: []const u8) bool {
        return known(p.cast, name);
    }

    fn checkPut(p: *Plan, put: Value, where: []const u8) !void {
        for (put.map, 0..) |e, i| {
            for ([_][]const u8{ "in", "atop", "hold" }) |key| if (e.val.get(key)) |x| {
                const name = if (x == .str) x.str else if (x == .list and x.list.len > 0 and x.list[0] == .str) x.list[0].str else "";
                if (!known(.{ .map = put.map[0..i] }, name)) return p.fail("{s}: 「{s}」の {s} に書いた「{s}」は、先に put に書いてください", .{ where, e.key, key, name });
                if (std.mem.eql(u8, key, "hold") != p.inCast(name)) return p.fail("{s}: 「{s}」の {s} は、{s}だけに使えます", .{ where, e.key, key, if (std.mem.eql(u8, key, "hold")) "人" else "小物" });
                if (std.mem.eql(u8, key, "hold") and (x != .list or x.list.len != 2 or x.list[1] != .str or x.list[1].str.len != 1 or std.mem.indexOfScalar(u8, "lr", x.list[1].str[0]) == null))
                    return p.fail("{s}: 「{s}」の hold は [だれ, l か r] と書いてください", .{ where, e.key });
            };
            if (e.val.get("at")) |x| if (x.vec() == null) return p.fail("{s}: 「{s}」の at は [横, 奥行き] か [横, 奥行き, 高さ] と書いてください", .{ where, e.key });
            if (p.inCast(e.key)) {
                if (e.val.get("do")) |d| if (d != .str or !moves.moves.has(d.str)) return p.fail("{s}: 動き「{s}」はありません ({s})", .{ where, try d.show(p.a), moves.list(moves.moves) });
            } else {
                const kind = e.val.text("prop", e.key);
                if (std.meta.stringToEnum(props.Kind, kind) == null) return p.fail("{s}: 「{s}」は cast にも小物にもありません (小物: {s})", .{ where, kind, comptime tags(props.Kind) });
                if (e.val.get("do")) |d| try p.checkMove(d, where);
            }
        }
    }
    fn checkMove(p: *Plan, d: Value, where: []const u8) !void {
        if (d != .str or std.meta.stringToEnum(props.Move, d.str) == null) return p.fail("{s}: 小物の動き「{s}」はありません ({s})", .{ where, try d.show(p.a), comptime tags(props.Move) });
    }
    fn checkNumbers(p: *Plan, m: Value, where: []const u8, what: []const u8) !void {
        for (m.map) |e| if (e.val.num() == null) return p.fail("{s}: {s} の「{s}」は数字で書いてください", .{ where, what, e.key });
    }

    fn build(p: *Plan, story: Value, o: Options) !void {
        const a = p.a;
        p.fps = o.fps;
        p.cast = .{ .map = try p.mapped(story.get("cast"), "cast", "cast") };
        for (p.cast.map) |*e| switch (e.val) {
            .map => {},
            .none => e.val = .{ .map = &.{} },
            else => return p.fail("cast の「{s}」は {{ }} の形で書いてください", .{e.key}),
        };
        const titles = try Value.listed(story.get("title"), a);
        if (titles.len == 0) return p.fail("title がありません", .{});
        const lines = try a.alloc([]const u8, titles.len);
        for (lines, titles) |*x, t| x.* = try t.show(a);
        p.title = lines;
        p.accent = story.text("accent", p.accent);
        _ = @import("scene.zig").code(p.accent) catch return p.fail("accent の色「{s}」はありません", .{p.accent});
        p.combo_word = story.text("combo_word", p.combo_word);
        p.layout = std.meta.stringToEnum(Layout, story.text("layout", "safe")) orelse return p.fail("layout は {s} のどれかです", .{comptime tags(Layout)});
        const scs = story.get("scenes") orelse return p.fail("scenes がありません", .{});
        if (scs != .list or scs.list.len == 0) return p.fail("scenes は「- set: …」の並びで書いてください", .{});

        var track: ?[]f32 = null; // できあがった音に絵を合わせる。カットの長さは until (秒)
        var spoken: []const f32 = &.{};
        if (story.get("track")) |x| {
            track = try p.audio(o.dir, try x.show(a));
            spoken = if (story.get("voice_track")) |v| try p.audio(o.dir, try v.show(a)) else track.?;
        }
        const fps: f64 = @floatFromInt(o.fps);
        var f: u32 = 0;
        var mood = story.text("music", "cozy");
        const places = try a.alloc(Place, scs.list.len);
        for (scs.list, places, 1..) |sc, *place, n| {
            const here = try std.fmt.allocPrint(a, "scenes の{d}番目", .{n});
            if (sc != .map) return p.fail("{s}: set、put、beats を書いてください", .{here});
            var crowd: Crowds = .empty;
            const put = try p.spread(sc, here, &crowd);
            try p.checkPut(put, here);
            const set = sc.get("set") orelse return p.fail("{s}: set (場所) がありません", .{here});
            mood = sc.text("music", mood);
            var shot: []const u8 = "wide";
            const bs = sc.get("beats") orelse return p.fail("{s}: beats がありません", .{here});
            if (bs != .list or bs.list.len == 0) return p.fail("{s}: beats は「- {{ … }}」の並びで書いてください", .{here});
            const beats = try a.alloc(Beat, bs.list.len);
            const f0 = f;
            for (bs.list, beats, 1..) |b, *beat, m| {
                const where = try std.fmt.allocPrint(a, "scenes の{d}番目、beats の{d}番目", .{ n, m });
                if (b != .map) return p.fail("{s}: 「say: …」のような形で書いてください", .{where});
                const t = @as(f64, @floatFromInt(f)) / fps;
                beat.* = .{
                    .f0 = f,
                    .f1 = f,
                    .do = try p.each(b.get("do"), &crowd, where, "do", put),
                    .face = try p.each(b.get("face"), &crowd, where, "face", put),
                    .go = try p.each(b.get("go"), &crowd, where, "go", put),
                    .flat = try p.each(b.get("flat"), &crowd, where, "flat", put),
                    .who = try p.people(b.get("who"), &crowd, where, "who", put),
                    .awake = try p.people(b.get("awake"), &crowd, where, "awake", put),
                    .slow = b.number("slow", 1),
                    .freeze = b.yes("freeze"),
                    .camera = undefined,
                    .cam = b.get("cam") orelse .none,
                    .mouth = &.{},
                };
                for (beat.do.map) |e| if (p.inCast(e.key)) {
                    if (e.val != .str or !moves.moves.has(e.val.str)) return p.fail("{s}: 動き「{s}」はありません ({s})", .{ where, try e.val.show(a), moves.list(moves.moves) });
                } else try p.checkMove(e.val, where);
                for (beat.face.map) |e| if (e.val != .str or !moves.faces.has(e.val.str)) return p.fail("{s}: 表情「{s}」はありません ({s})", .{ where, try e.val.show(a), moves.list(moves.faces) });
                for ([_]struct { Value, []const u8 }{ .{ beat.face, "face" }, .{ beat.flat, "flat" } }) |x| for (x[0].map) |e| if (!p.inCast(e.key)) return p.fail("{s}: {s} は人だけに使えます (「{s}」は小物)", .{ where, x[1], e.key });
                try p.checkNumbers(beat.flat, where, "flat");
                for (beat.go.map) |e| {
                    const g = e.val;
                    if (g != .map) return p.fail("{s}: go の「{s}」は {{to: [横, 奥行き, 高さ], sec: 秒}} の形で書いてください", .{ where, e.key });
                    for ([_][]const u8{ "to", "by" }) |k| if (g.get(k)) |q| if (q.vec() == null) return p.fail("{s}: go の {s} は [横, 奥行き, 高さ] と書いてください", .{ where, k });
                    if (std.meta.stringToEnum(Ease, g.text("ease", "out")) == null) return p.fail("{s}: go の ease は {s} のどれかです", .{ where, comptime tags(Ease) });
                }
                if (beat.cam != .none) for ([_][]const u8{ "from", "look", "from2", "look2" }, 0..) |k, i| {
                    const q = beat.cam.get(k) orelse if (i < 2) return p.fail("{s}: cam には from と look が要ります", .{where}) else continue;
                    if (q.vec() == null) return p.fail("{s}: cam の {s} は [横, 奥行き, 高さ] と書いてください", .{ where, k });
                };
                if (b.get("camera")) |c| {
                    if (c != .str) return p.fail("{s}: camera は「close ken push」のように書いてください", .{where});
                    shot = c.str;
                    var it = std.mem.tokenizeScalar(u8, shot, ' ');
                    while (it.next()) |w| if (!known(put, w) and !camera_words.has(w)) return p.fail("{s}: camera の「{s}」がわかりません ({s} か、put の名前)", .{ where, w, moves.list(camera_words) });
                }
                beat.camera = shot;

                const speaker: ?[]const u8 = if (beat.who.len > 0) beat.who[0].str else null;
                const person: Value = if (speaker) |s| p.cast.get(s) orelse .none else .none;
                var wav: ?[]const f32 = null;
                var sec: f64 = 1;
                const say = if (b.get("say")) |x| try x.show(a) else "";
                if (track != null) {
                    sec = if (b.get("until")) |u| (u.num() orelse return p.fail("{s}: until は秒で書いてください", .{where})) - t else b.number("sec", 1);
                    if (sec <= 0) return p.fail("{s}: until が前のカットより早くなっています", .{where});
                } else if (b.get("wav")) |x| {
                    wav = sound.trim(a, try p.audio(o.dir, try x.show(a))) catch |e| return e;
                    sec = seconds(wav.?) + b.number("pause", 0.12);
                } else if (say.len > 0) {
                    if (o.talk) |talk| {
                        const text = try std.mem.replaceOwned(u8, a, b.text("read", say), "\n", "");
                        wav = try talk.speak(talk.ctx, a, text, person.text("voice", story.text("voice", "F1")), person.number("speed", 0.98));
                    }
                    const letters: f64 = @floatFromInt(std.unicode.utf8CountCodepoints(say) catch say.len);
                    sec = (if (wav) |w| seconds(w) else 0.4 + 0.13 * letters) + b.number("pause", 0.18);
                }
                sec = @max(sec, b.number("sec", 0));
                if (!(sec < 600)) return p.fail("{s}: カットが長すぎます", .{where});
                const k: u32 = @intFromFloat(@max(2, even(sec * fps)));
                sec = @as(f64, @floatFromInt(k)) / fps;
                if (track != null and speaker != null) {
                    const i: usize = @intFromFloat(t * sound.rate);
                    const end = i + @as(usize, @intFromFloat(sec * sound.rate));
                    wav = spoken[@min(i, spoken.len)..@min(end, spoken.len)];
                }
                if (wav) |w| {
                    if (track == null) try p.voices.append(a, .{ .at = t + 0.04, .wav = w });
                    beat.mouth = try mouth(a, w, k, o.fps);
                }
                const e = t + sec;
                const shown = if (b.get("text")) |x| try x.show(a) else say;
                if (shown.len > 0) try p.subs.append(a, .{ .a = t, .b = e, .text = shown, .hot = b.yes("hot") });
                if (b.yes("tag")) try p.tags.append(a, .{ .a = t, .b = e, .text = try b.get("tag").?.show(a) });
                if (b.yes("word")) try p.words.append(a, .{ .a = t, .b = e, .text = try b.get("word").?.show(a) });
                if (b.yes("combo")) {
                    const c = b.get("combo").?;
                    if (c != .int or c.int < 1 or c.int > 999999) return p.fail("{s}: combo は 1 以上の数字で書いてください", .{where});
                    try p.combos.append(a, .{ .a = t, .b = e, .n = c.int });
                }
                if (b.get("count")) |c| {
                    if (c.get("from") == null or c.get("to") == null or c.get("from").?.num() == null or c.get("to").?.num() == null) return p.fail("{s}: count には from と to の数字が要ります", .{where});
                    _ = @import("scene.zig").code(c.text("color", "#ff4b3e")) catch return p.fail("{s}: count の色「{s}」はありません", .{ where, c.text("color", "") });
                    try p.counts.append(a, .{ .a = t, .b = e, .spec = c });
                }
                const fx = try Value.listed(b.get("fx"), a);
                if (fx.len > 0) {
                    var chosen: std.EnumSet(Fx) = .empty;
                    for (fx) |x| chosen.insert(if (x == .str) std.meta.stringToEnum(Fx, x.str) orelse return p.fail("{s}: 効果「{s}」はありません ({s})", .{ where, x.str, comptime tags(Fx) }) else return p.fail("{s}: fx には効果の名前を書いてください", .{where}));
                    try p.fx.append(a, .{ .a = t, .b = e, .set = chosen });
                }
                for (try Value.listed(b.get("sfx"), a)) |x| {
                    const s = try x.show(a);
                    const cut = std.mem.indexOfScalar(u8, s, '@') orelse s.len;
                    if (!sound.has(a, p.io, s[0..cut])) return p.fail("{s}: 効果音「{s}」はありません ({s})", .{ where, s[0..cut], comptime tags(sound.Sfx) });
                    const late = if (cut < s.len) std.fmt.parseFloat(f64, s[cut + 1 ..]) catch return p.fail("{s}: sfx の「{s}」は「名前@秒」と書いてください", .{ where, s }) else 0;
                    try p.sfx.append(a, .{ .at = t + late, .name = s[0..cut] });
                }
                f += k;
                beat.f1 = f;
            }
            place.* = .{ .set = set, .put = put, .f0 = f0, .f1 = f, .beats = beats };
            const t0, const t1 = .{ @as(f64, @floatFromInt(f0)) / fps, @as(f64, @floatFromInt(f)) / fps };
            if (p.music.items.len > 0 and std.mem.eql(u8, p.music.getLast().mood, mood)) p.music.items[p.music.items.len - 1].b = t1 else try p.music.append(a, .{ .a = t0, .b = t1, .mood = mood });
        }
        p.scenes = places;
        p.frames = f;
        p.seconds = @as(f64, @floatFromInt(f)) / fps;
        if (track) |x| {
            const y = try a.alloc(f32, @intFromFloat(p.seconds * sound.rate));
            @memset(y, 0);
            const n = @min(x.len, y.len);
            @memcpy(y[0..n], x[0..n]);
            p.track = y;
        }
    }
    fn audio(p: *Plan, dir: []const u8, name: []const u8) ![]f32 {
        const path = if (std.fs.path.isAbsolute(name)) name else try std.fs.path.join(p.a, &.{ dir, name });
        return sound.read(p.a, p.io, path) catch |e| if (e == error.OutOfMemory) error.OutOfMemory else p.fail("音のファイル {s} を読めません", .{path});
    }
};

pub const camera_words = std.StaticStringMap(void).initComptime(.{
    .{"face"}, .{"close"}, .{"medium"}, .{"wide"}, .{"far"}, .{"push"}, .{"rush"},  .{"pull"},
    .{"left"}, .{"right"}, .{"orbit"},  .{"tilt"}, .{"top"}, .{"low"},  .{"shake"},
});

pub fn tags(comptime E: type) []const u8 {
    comptime var s: []const u8 = "";
    comptime for (std.meta.fieldNames(E), 0..) |n, i| {
        s = s ++ (if (i > 0) ", " else "") ++ n;
    };
    return s;
}
fn seconds(w: []const f32) f64 {
    return @as(f64, @floatFromInt(w.len)) / sound.rate;
}
/// 0.5 は偶数のほうへ丸める。
fn even(x: f64) f64 {
    return if (@abs(x - @trunc(x)) == 0.5) 2 * @round(x / 2) else @round(x);
}

/// コマごとの口の開き。0から1。
pub fn mouth(a: Allocator, wav: []const f32, frames: u32, fps: u32) ![]f32 {
    const n: usize = @as(usize, sound.rate) / fps;
    const o = try a.alloc(f32, frames);
    var loud: std.ArrayList(f32) = .empty;
    defer loud.deinit(a);
    for (o, 0..) |*x, i| {
        const w = wav[@min(i * n, wav.len)..@min((i + 1) * n, wav.len)];
        var sum: f64 = 0;
        for (w) |q| sum += @as(f64, q) * q;
        x.* = if (w.len > 0) @floatCast(@sqrt(sum / @as(f64, @floatFromInt(w.len)))) else 0;
        if (x.* > 0) try loud.append(a, x.*);
    }
    std.mem.sort(f32, loud.items, {}, std.sort.asc(f32));
    const top = if (loud.items.len > 0) blk: {
        const at = 0.9 * @as(f32, @floatFromInt(loud.items.len - 1));
        const i: usize = @intFromFloat(@floor(at));
        const j = @min(i + 1, loud.items.len - 1);
        break :blk loud.items[i] + (loud.items[j] - loud.items[i]) * (at - @floor(at));
    } else 1;
    for (o) |*x| x.* = @round(std.math.clamp(x.* / top, 0, 1) * 1000) / 1000;
    return o;
}

test "まちがった台本は、場所のわかる言葉で止まる" {
    const cases = [_][2][]const u8{
        .{ "title: a", "scenes がありません" },
        .{ "title: a\nscenes:\n  - {set: studio, beats: [{do: {ken: idle}}]}", "「ken」が put にありません" },
        .{ "title: a\ncast: {ken: {}}\nscenes:\n  - {set: studio, put: {ken: }, beats: [{do: {ken: flyy}}]}", "動き「flyy」はありません" },
        .{ "title: a\ncast: {ken: {}}\nscenes:\n  - {set: studio, put: {ken: }, beats: [{camera: close kne}]}", "「kne」がわかりません" },
        .{ "title: a\nscenes:\n  - {set: studio, put: {ghost: }, beats: [{}]}", "cast にも小物にもありません" },
        .{ "title: a\nscenes:\n  - {set: studio, put: {mug: {atop: desk}, desk: }, beats: [{}]}", "先に put に書いてください" },
        .{ "title: a\nscenes:\n  - {set: studio, beats: [{sfx: booom}]}", "効果音「booom」はありません" },
        .{ "title: a\nscenes:\n  - {set: studio, beats: [{fx: explode}]}", "効果「explode」はありません" },
        .{ "title: a\nlayout: wide\nscenes: []", "layout は" },
    };
    for (cases) |c| {
        var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
        defer arena.deinit();
        var p: Plan = .{ .a = arena.allocator(), .io = std.testing.io };
        try std.testing.expectError(error.BadStory, p.read(c[0], .{}));
        errdefer std.debug.print("{s}\n", .{p.trouble});
        try std.testing.expect(std.mem.indexOf(u8, p.trouble, c[1]) != null);
    }
}
