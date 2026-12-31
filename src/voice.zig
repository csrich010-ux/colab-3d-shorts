//! 日本語の声。Supertonic というモデルを、ONNX Runtime で動かす。CPU で動き、API キーは要らない。
const std = @import("std");
const sound = @import("sound.zig");
const fetch = @import("fetch.zig");
const plan = @import("plan.zig");
const Allocator = std.mem.Allocator;

const home = "work/models/";
const runtime = "1.22.0";
const model = "https://huggingface.co/Supertone/supertonic-3/resolve/724fb5abbf5502583fb520898d45929e62f02c0b/";
const steps = 10;
const chunk = 512 * 6; // 声のかたまり1つの長さ
const depth = 24 * 6;

const P = ?*anyopaque;
const Status = P;
/// ONNX Runtime の関数の表。番号は公式の onnxruntime_c_api.h の並び順で、変わらない約束になっている。
const Ort = struct {
    table: [*]const *const anyopaque,

    fn get(o: Ort, comptime n: usize, comptime F: type) *const F {
        return @ptrCast(@alignCast(o.table[n]));
    }
    fn ok(o: Ort, s: Status) !void {
        if (s == null) return;
        std.log.err("声: {s}", .{o.get(2, fn (Status) callconv(.c) [*:0]const u8)(s)});
        o.get(93, fn (Status) callconv(.c) void)(s);
        return error.VoiceFailed;
    }
    fn free(o: Ort, comptime n: usize, p: P) void {
        if (p != null) o.get(n, fn (P) callconv(.c) void)(p);
    }
};
const Tensor = struct { data: union(enum) { f: []f32, i: []i64 }, dims: []const i64 };
const Input = struct { [*:0]const u8, Tensor };
const Style = struct { ttl: Tensor, dp: Tensor };

pub const Voice = struct {
    a: Allocator, // 最後まで持つもの
    io: std.Io,
    lib: std.DynLib,
    ort: Ort,
    env: P,
    mem: P,
    parts: [4]P,
    chars: []const i64,
    styles: std.StringHashMapUnmanaged(Style) = .empty,

    const files = [4][]const u8{ "duration_predictor", "text_encoder", "vector_estimator", "vocoder" };
    const outs = [4][*:0]const u8{ "duration", "text_emb", "denoised_latent", "wav_tts" };

    pub fn init(a: Allocator, io: std.Io) !Voice {
        const lib_path = home ++ "libonnxruntime.so";
        if (!fetch.exists(io, lib_path)) {
            const dir = "onnxruntime-linux-" ++ (if (@import("builtin").cpu.arch == .aarch64) "aarch64" else "x64") ++ "-" ++ runtime;
            const tgz = home ++ "onnxruntime.tgz";
            try fetch.get(a, io, "https://github.com/microsoft/onnxruntime/releases/download/v" ++ runtime ++ "/" ++ dir ++ ".tgz", tgz);
            try fetch.run(a, io, &.{ "tar", "-xzf", tgz, "-C", home, "--strip-components=2", dir ++ "/lib/libonnxruntime.so." ++ runtime });
            try std.Io.Dir.cwd().rename(home ++ "libonnxruntime.so." ++ runtime, std.Io.Dir.cwd(), lib_path, io);
            std.Io.Dir.cwd().deleteFile(io, tgz) catch {};
        }
        inline for (files) |n| try fetch.get(a, io, model ++ "onnx/" ++ n ++ ".onnx", home ++ n ++ ".onnx");
        try fetch.get(a, io, model ++ "onnx/unicode_indexer.json", home ++ "chars.json");

        var lib = std.DynLib.open(lib_path) catch return error.NoVoiceRuntime;
        errdefer lib.close();
        const base = lib.lookup(*const fn () callconv(.c) *const extern struct { api: *const fn (u32) callconv(.c) ?[*]const *const anyopaque, version: P }, "OrtGetApiBase") orelse return error.NoVoiceRuntime;
        const o: Ort = .{ .table = base().api(17) orelse return error.NoVoiceRuntime };
        var v: Voice = .{ .a = a, .io = io, .lib = lib, .ort = o, .env = null, .mem = null, .parts = @splat(null), .chars = &.{} };
        try o.ok(o.get(3, fn (c_int, [*:0]const u8, *P) callconv(.c) Status)(3, "voice", &v.env));
        try o.ok(o.get(69, fn (c_int, c_int, *P) callconv(.c) Status)(1, 0, &v.mem));
        var opt: P = null;
        try o.ok(o.get(10, fn (*P) callconv(.c) Status)(&opt));
        defer o.free(100, opt);
        try o.ok(o.get(23, fn (P, c_int) callconv(.c) Status)(opt, 99));
        inline for (files, 0..) |n, i| try o.ok(o.get(7, fn (P, [*:0]const u8, P, *P) callconv(.c) Status)(v.env, home ++ n ++ ".onnx", opt, &v.parts[i]));
        const text = try std.Io.Dir.cwd().readFileAlloc(io, home ++ "chars.json", a, .limited(1 << 22));
        v.chars = (try std.json.parseFromSliceLeaky([]i64, a, text, .{}));
        return v;
    }
    pub fn deinit(v: *Voice) void {
        for (v.parts) |p| v.ort.free(95, p);
        v.ort.free(94, v.mem);
        v.ort.free(92, v.env);
        v.lib.close();
    }

    fn style(v: *Voice, name: []const u8) !Style {
        if (v.styles.get(name)) |s| return s;
        if (name.len != 2 or (name[0] != 'F' and name[0] != 'M') or name[1] < '1' or name[1] > '5') {
            std.log.err("声「{s}」はありません (F1〜F5, M1〜M5)", .{name});
            return error.NoSuchVoice;
        }
        const path = try std.fmt.allocPrint(v.a, home ++ "{s}.json", .{name});
        try fetch.get(v.a, v.io, try std.fmt.allocPrint(v.a, model ++ "voice_styles/{s}.json", .{name}), path);
        const text = try std.Io.Dir.cwd().readFileAlloc(v.io, path, v.a, .limited(1 << 22));
        const J = struct { data: [][][]f32, dims: []i64 };
        const j = try std.json.parseFromSliceLeaky(struct { style_ttl: J, style_dp: J }, v.a, text, .{ .ignore_unknown_fields = true });
        var s: Style = undefined;
        inline for (.{ "ttl", "dp" }) |k| {
            const q = @field(j, "style_" ++ k);
            var flat: std.ArrayList(f32) = .empty;
            for (q.data) |x| for (x) |y| try flat.appendSlice(v.a, y);
            @field(s, k) = .{ .data = .{ .f = flat.items }, .dims = q.dims };
        }
        try v.styles.put(v.a, try v.a.dupe(u8, name), s);
        return s;
    }

    /// 部品 i を動かして、答えの数字をもらう。
    fn call(v: *Voice, a: Allocator, i: usize, in: []const Input) !Tensor {
        const o = v.ort;
        var names: [8][*:0]const u8 = undefined;
        var vals: [8]P = @splat(null);
        defer for (vals) |x| o.free(96, x);
        for (in, 0..) |x, k| {
            names[k] = x[0];
            const bytes = switch (x[1].data) {
                inline else => |d| std.mem.sliceAsBytes(d),
            };
            const kind: c_int = if (x[1].data == .f) 1 else 7;
            try o.ok(o.get(49, fn (P, *const anyopaque, usize, [*]const i64, usize, c_int, *P) callconv(.c) Status)(v.mem, bytes.ptr, bytes.len, x[1].dims.ptr, x[1].dims.len, kind, &vals[k]));
        }
        var out: P = null;
        defer o.free(96, out);
        const name = [_][*:0]const u8{outs[i]};
        try o.ok(o.get(9, fn (P, P, [*]const [*:0]const u8, [*]const P, usize, [*]const [*:0]const u8, usize, *P) callconv(.c) Status)(v.parts[i], null, &names, &vals, in.len, &name, 1, &out));
        var shape: P = null;
        try o.ok(o.get(65, fn (P, *P) callconv(.c) Status)(out, &shape));
        defer o.free(99, shape);
        var n: usize = 0;
        try o.ok(o.get(61, fn (P, *usize) callconv(.c) Status)(shape, &n));
        const dims = try a.alloc(i64, n);
        try o.ok(o.get(62, fn (P, [*]i64, usize) callconv(.c) Status)(shape, dims.ptr, n));
        var size: usize = 1;
        for (dims) |d| size *= @intCast(d);
        var data: [*]const f32 = undefined;
        try o.ok(o.get(51, fn (P, *[*]const f32) callconv(.c) Status)(out, &data));
        return .{ .data = .{ .f = try a.dupe(f32, data[0..size]) }, .dims = dims };
    }

    pub fn synth(v: *Voice, a: Allocator, text: []const u8, name: []const u8, speed: f64) ![]f32 {
        const st = try v.style(name);
        const said = try std.fmt.allocPrint(a, "<ja>{s}</ja>", .{try plain(a, text)});
        var ids: std.ArrayList(i64) = .empty;
        var it = (try std.unicode.Utf8View.init(said)).iterator();
        while (it.nextCodepoint()) |c| if (c < v.chars.len and v.chars[c] >= 0) try ids.append(a, v.chars[c]);
        const n: i64 = @intCast(ids.items.len);
        const ones = struct {
            fn ones(al: Allocator, k: usize) ![]f32 {
                const x = try al.alloc(f32, k);
                @memset(x, 1);
                return x;
            }
        }.ones;
        const t_ids: Tensor = .{ .data = .{ .i = ids.items }, .dims = &.{ 1, n } };
        const t_mask: Tensor = .{ .data = .{ .f = try ones(a, ids.items.len) }, .dims = &.{ 1, 1, n } };
        const dur = (try v.call(a, 0, &.{ .{ "text_ids", t_ids }, .{ "style_dp", st.dp }, .{ "text_mask", t_mask } })).data.f[0] / std.math.clamp(speed, 0.7, 2);
        if (!(dur > 0 and dur < 120)) return error.VoiceFailed;
        const emb = try v.call(a, 1, &.{ .{ "text_ids", t_ids }, .{ "style_ttl", st.ttl }, .{ "text_mask", t_mask } });
        const long: usize = @intFromFloat((dur * sound.rate + chunk - 1) / chunk);
        const x = try a.alloc(f32, depth * long);
        var prng: std.Random.DefaultPrng = .init(std.hash.Wyhash.hash(7, said)); // 同じセリフは、いつも同じ言い方になる
        for (x) |*q| q.* = prng.random().floatNorm(f32);
        const len: i64 = @intCast(long);
        const l_mask: Tensor = .{ .data = .{ .f = try ones(a, long) }, .dims = &.{ 1, 1, len } };
        var latent: Tensor = .{ .data = .{ .f = x }, .dims = &.{ 1, depth, len } };
        var total = [1]f32{steps};
        for (0..steps) |i| {
            var now = [1]f32{@floatFromInt(i)};
            latent = try v.call(a, 2, &.{
                .{ "noisy_latent", latent },
                .{ "text_emb", emb },
                .{ "style_ttl", st.ttl },
                .{ "text_mask", t_mask },
                .{ "latent_mask", l_mask },
                .{ "current_step", .{ .data = .{ .f = &now }, .dims = &.{1} } },
                .{ "total_step", .{ .data = .{ .f = &total }, .dims = &.{1} } },
            });
        }
        return (try v.call(a, 3, &.{.{ "latent", latent }})).data.f;
    }
};

/// 声を使う人に渡す窓口。作った声は work/voice に取っておき、同じセリフは作り直さない。
pub const Speaker = struct {
    a: Allocator,
    io: std.Io,
    v: ?Voice = null,

    pub fn talker(s: *Speaker) plan.Talker {
        return .{ .ctx = s, .speak = speak };
    }
    pub fn deinit(s: *Speaker) void {
        if (s.v) |*v| v.deinit();
    }
    fn speak(ctx: *anyopaque, a: Allocator, text: []const u8, name: []const u8, speed: f64) anyerror![]const f32 {
        const s: *Speaker = @ptrCast(@alignCast(ctx));
        const key = std.hash.Wyhash.hash(1, try std.fmt.allocPrint(a, "{s}|{s}|{d}|{d}", .{ text, name, speed, steps }));
        const path = try std.fmt.allocPrint(a, "work/voice/{x:0>16}.f32", .{key});
        const dir = std.Io.Dir.cwd();
        if (dir.readFileAlloc(s.io, path, a, .limited(1 << 28))) |old| {
            if (old.len >= 4 and old.len % 4 == 0) {
                const y = try a.alloc(f32, old.len / 4);
                @memcpy(std.mem.sliceAsBytes(y), old);
                return y;
            }
        } else |_| {}
        if (s.v == null) s.v = try Voice.init(s.a, s.io);
        const y = try sound.trim(a, try s.v.?.synth(a, text, name, speed));
        try fetch.folder(s.io, "work/voice");
        try fetch.keep(s.io, path, std.mem.sliceAsBytes(y));
        return y;
    }
};

const half = "。「」、・ヲァィゥェォャュョッーアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワン\u{3099}\u{309a}";
/// 読みやすい形にそろえる。濁点は文字から分け、全角の英数字は半角にする。
pub fn plain(a: Allocator, text: []const u8) ![]const u8 {
    var c: std.ArrayList(u21) = .empty;
    var it = (std.unicode.Utf8View.init(text) catch return error.BadText).iterator();
    while (it.nextCodepoint()) |x| switch (x) {
        0xff01...0xff5e => try c.append(a, x - 0xfee0),
        0xff61...0xff9f => {
            var q = std.unicode.Utf8View.initComptime(half).iterator();
            for (0..x - 0xff61) |_| _ = q.nextCodepoint();
            try c.append(a, q.nextCodepoint().?);
        },
        0x2026 => try c.appendSlice(a, &.{ '.', '.', '.' }),
        0x3000, 0xa0 => try c.append(a, ' '),
        0x3094, 0x30f4 => try c.appendSlice(a, &.{ x - 0x4e, 0x3099 }), // ゔ
        0x30f7...0x30fa => try c.appendSlice(a, &.{ x - 8, 0x3099 }),
        else => {
            const k = if (x >= 0x30a1 and x <= 0x30fe) x - 0x60 else x; // カタカナもひらがなと同じ並び
            const voiced = switch (k) {
                0x304c...0x3062 => k % 2 == 0,
                0x3065, 0x3067, 0x3069, 0x309e => true,
                0x3070...0x307d => (k - 0x3070) % 3 == 0,
                else => false,
            };
            if (voiced) try c.appendSlice(a, &.{ x - 1, 0x3099 }) else if (k >= 0x3071 and k <= 0x307d and (k - 0x3071) % 3 == 0) try c.appendSlice(a, &.{ x - 2, 0x309a }) else try c.append(a, x);
        },
    };
    var o: std.ArrayList(u21) = .empty;
    for (c.items) |x| {
        const y: u21 = switch (x) {
            0x1f300...0x1faff, 0x1f1e6...0x1f1ff, 0x2600...0x27bf, '©', '\\' => continue, // 絵文字と飾り
            0x2010...0x2015 => '-',
            0x201c, 0x201d => '"',
            0x2018, 0x2019, 0xb4, '`' => '\'',
            '_', '[', ']', '|', '/', '#', '→', '←', '<', '>', '\t', '\n', '\r' => ' ',
            else => x,
        };
        if (y == '@') {
            try o.appendSlice(a, &.{ ' ', 'a', 't', ' ' });
            continue;
        }
        const last = if (o.items.len > 0) o.items[o.items.len - 1] else ' ';
        if (y == ' ' and last == ' ') continue;
        if (y < 128 and std.mem.indexOfScalar(u8, ",.!?;:'", @intCast(y)) != null and last == ' ' and o.items.len > 0) _ = o.pop();
        if ((y == '"' or y == '\'') and o.items.len > 0 and o.items[o.items.len - 1] == y) continue;
        try o.append(a, y);
    }
    while (o.items.len > 0 and o.items[o.items.len - 1] == ' ') _ = o.pop();
    var b: std.ArrayList(u8) = .empty;
    for (o.items) |x| {
        var q: [4]u8 = undefined;
        try b.appendSlice(a, q[0 .. std.unicode.utf8Encode(x, &q) catch continue]);
    }
    const ends = [_][]const u8{ ".", "!", "?", ";", ":", ",", "'", "\"", ")", "]", "}", "。", "」", "』", "】", "〉", "》" };
    for (ends) |e| if (std.mem.endsWith(u8, b.items, e)) return b.items;
    try b.append(a, '.');
    return b.items;
}

test "読み上げる前の下ごしらえ" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("か\u{3099}は\u{309a}ウ\u{3099}A1!", try plain(a, "がぱヴＡ１！"));
    try std.testing.expectEqualStrings("えっ...?", try plain(a, " えっ…？ "));
    try std.testing.expectEqualStrings("た\u{3099}め.", try plain(a, "だめ"));
}
