//! 台本 (YAML) から縦型の3Dアニメを作る。
const std = @import("std");
const scene = @import("scene.zig");
const font = @import("font.zig");
const sound = @import("sound.zig");
const image = @import("image.zig");
const qoi = @import("qoi.zig");
const fetch = @import("fetch.zig");
const plan = @import("plan.zig");
const oto = @import("oto.zig");
const captions = @import("captions.zig");
const Stage = @import("stage.zig").Stage;
const Renderer = @import("render.zig").Renderer;
const Speaker = @import("voice.zig").Speaker;
const Allocator = std.mem.Allocator;

pub const std_options: std.Options = .{ .logFn = say };
fn say(comptime level: std.log.Level, comptime _: @EnumLiteral(), comptime fmt: []const u8, args: anytype) void {
    std.debug.print((if (level == .err) "エラー: " else "") ++ fmt ++ "\n", args);
}

const help =
    \\台本 (YAML) から縦型の3Dアニメを作ります。
    \\
    \\  tanpen 台本.yaml --preview    場面ごとの静止画だけ
    \\  tanpen 台本.yaml --draft      小さい画質で最後まで
    \\  tanpen 台本.yaml              本番
    \\
    \\  --at 秒 [秒 ...]   この秒の静止画だけ
    \\  --fps 数           1秒のコマ数 (ふつうは 24、下書きは 12)
    \\  --samples 数       光をたどる回数。多いほどきれいで、遅い (ふつうは 64、下書きは 24)
    \\  --no-voice         声を作らない
    \\  --cpu              GPU を使わない
    \\  -o ファイル        書き出す場所
    \\
    \\  tanpen sozai フォルダー    sozai.json に書いた音の素材を集める
    \\  tanpen koe フォルダー      koe.json に書いたセリフを録る (GPU が要ります)
    \\
;

const Args = struct {
    story: []const u8 = "",
    preview: bool = false,
    draft: bool = false,
    fps: ?u32 = null,
    samples: ?u32 = null,
    voice: bool = true,
    cpu: bool = false,
    at: []const f64 = &.{},
    out: ?[]const u8 = null,

    fn read(a: Allocator, list: []const []const u8) !Args {
        var o: Args = .{};
        var at: std.ArrayList(f64) = .empty;
        var i: usize = 0;
        while (i < list.len) : (i += 1) {
            const s = list[i];
            const Flag = enum { @"--preview", @"--draft", @"--no-voice", @"--cpu", @"--fps", @"--samples", @"-o", @"--at" };
            switch (std.meta.stringToEnum(Flag, s) orelse {
                if (std.mem.startsWith(u8, s, "-")) return bad("「{s}」という書き方はありません", .{s});
                if (o.story.len > 0) return bad("台本は1つだけ書いてください (「{s}」)", .{s});
                o.story = s;
                continue;
            }) {
                .@"--preview" => o.preview = true,
                .@"--draft" => o.draft = true,
                .@"--no-voice" => o.voice = false,
                .@"--cpu" => o.cpu = true,
                .@"--fps" => {
                    i += 1;
                    o.fps = try number(s, list, i, 1, 120);
                },
                .@"--samples" => {
                    i += 1;
                    o.samples = try number(s, list, i, 1, 4096);
                },
                .@"-o" => {
                    i += 1;
                    if (i >= list.len) return bad("-o のあとに、ファイルの名前を書いてください", .{});
                    o.out = list[i];
                },
                .@"--at" => {
                    while (i + 1 < list.len) : (i += 1) try at.append(a, std.fmt.parseFloat(f64, list[i + 1]) catch break);
                    if (at.items.len == 0) return bad("--at のあとに、秒を書いてください", .{});
                },
            }
        }
        o.at = at.items;
        if (o.at.len > 0) o.preview = true;
        return o;
    }
    fn number(name: []const u8, list: []const []const u8, i: usize, lo: u32, hi: u32) !u32 {
        const x = if (i < list.len) std.fmt.parseInt(u32, list[i], 10) catch 0 else 0;
        return if (x >= lo and x <= hi) x else bad("{s} のあとに、{d}〜{d} の数字を書いてください", .{ name, lo, hi });
    }
};
fn bad(comptime fmt: []const u8, args: anytype) error{Told} {
    std.log.err(fmt, args);
    return error.Told;
}

pub fn main(init: std.process.Init) u8 {
    work(init) catch |e| {
        if (e != error.Told) std.log.err("途中で止まりました ({t})", .{e});
        return 1;
    };
    return 0;
}
fn work(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = (try init.minimal.args.toSlice(a))[1..];
    if (args.len == 0 or std.mem.eql(u8, args[0], "-h") or std.mem.eql(u8, args[0], "--help")) return std.debug.print("{s}", .{help});
    if (args.len == 2 and std.mem.eql(u8, args[0], "sozai")) return oto.gather(a, init.io, args[1]);
    if (args.len == 2 and std.mem.eql(u8, args[0], "koe")) return oto.record(a, init.io, args[1]);
    try make(init, a, try .read(a, args));
}

const Film = struct {
    a: Allocator, // 最後まで持つもの
    gpa: Allocator,
    io: std.Io,
    p: plan.Plan,
    ft: font.Font,
    lib: scene.Library,
    folder: []const u8,

    fn stage(f: *Film, a: Allocator, s: *scene.Scene, place: *const plan.Place) !Stage {
        s.* = .{ .a = a, .lib = &f.lib };
        return Stage.init(s, &f.p, place) catch |e| if (e == error.BadStory) bad("台本: {s}", .{s.trouble}) else e;
    }
    fn path(f: *Film, a: Allocator, n: u32) ![]const u8 {
        return std.fmt.allocPrint(a, "{s}/{d:0>5}.qoi", .{ f.folder, n });
    }
    fn load(f: *Film, a: Allocator, n: u32, w: u32, h: u32) !image.Photo {
        const m = try image.Photo.init(a, w, h);
        const d = std.Io.Dir.cwd().readFileAlloc(f.io, try f.path(a, n), a, .limited(1 << 28)) catch return error.BadImage;
        try qoi.unpack(d, m.px, w, h);
        return m;
    }
    /// まだ描いていないコマを描く。only が空なら全部。
    fn shoot(f: *Film, r: *Renderer, only: []const u32) !void {
        const w, const h = .{ r.look.w, r.look.h };
        const out = try f.a.alloc(image.Rgb, @as(usize, w) * h);
        const began = std.Io.Clock.awake.now(f.io);
        const total: usize = if (only.len > 0) only.len else f.p.frames;
        var made: usize = 0;
        var seen: usize = 0;
        for (f.p.scenes) |*place| {
            var arena: std.heap.ArenaAllocator = .init(f.gpa);
            defer arena.deinit();
            var last: ?u32 = null;
            for (place.f0..place.f1) |i| {
                const n: u32 = @intCast(i);
                if (only.len > 0 and std.mem.indexOfScalar(u32, only, n) == null) continue;
                seen += 1;
                if (f.load(arena.allocator(), n, w, h)) |_| {} else |_| last = n;
                _ = arena.reset(.retain_capacity);
            }
            const end = last orelse continue; // この場面はもう全部ある
            var s: scene.Scene = undefined;
            var st = try f.stage(arena.allocator(), &s, place);
            for (place.f0..end + 1) |i| {
                const n: u32 = @intCast(i);
                st.step(n);
                if (only.len > 0 and std.mem.indexOfScalar(u32, only, n) == null) continue;
                var frame: std.heap.ArenaAllocator = .init(f.gpa);
                defer frame.deinit();
                const name = try f.path(frame.allocator(), n);
                if (fetch.exists(f.io, name)) if (f.load(frame.allocator(), n, w, h)) |_| continue else |_| {};
                try st.pose(frame.allocator(), n);
                try r.draw(&s, out);
                try fetch.keep(f.io, name, try qoi.pack(frame.allocator(), out, w, h));
                made += 1;
                if (made % 24 == 0) {
                    const each = @as(f64, @floatFromInt(began.untilNow(f.io, .awake).toMilliseconds())) / 1000 / @as(f64, @floatFromInt(made));
                    std.debug.print("  {d}/{d}コマ  1コマ {d:.2}秒\n", .{ if (only.len > 0) made else n + 1, total, each });
                }
            }
        }
    }
};

fn make(init: std.process.Init, a: Allocator, args: Args) !void {
    const io = init.io;
    const began = std.Io.Clock.awake.now(io);
    if (args.story.len == 0) return bad("台本のファイルを書いてください", .{});
    const small = args.preview or args.draft;

    const name = std.fs.path.stem(args.story);
    const dst = args.out orelse try std.fmt.allocPrint(a, "out/{s}{s}", .{ name, if (args.preview) "_preview.jpg" else if (args.draft) "_draft.mp4" else ".mp4" });
    // 長い計算のあとで困らないように、書き出せるかを先にたしかめる
    if (std.fs.path.dirname(dst)) |d| fetch.folder(io, d) catch return bad("{s} に書きこめません", .{d});
    const part = try std.fmt.allocPrint(a, "{s}.part", .{dst});
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = part, .data = "" }) catch return bad("{s} に書きこめません", .{dst});
    std.Io.Dir.cwd().deleteFile(io, part) catch {};
    fetch.run(a, io, &.{ "ffmpeg", "-version" }) catch return bad("ffmpeg がありません。setup.sh を先に実行してください", .{});

    std.debug.print("1/4 台本と声\n", .{});
    var speaker: Speaker = .{ .a = a, .io = io };
    var f: Film = .{ .a = a, .gpa = init.gpa, .io = io, .p = .{ .a = a, .io = io }, .ft = undefined, .lib = .{ .a = init.gpa }, .folder = "" };
    defer f.lib.deinit();
    f.p.load(args.story, .{ .fps = args.fps orelse if (small) 12 else 24, .talk = if (args.voice) speaker.talker() else null, .dir = std.fs.path.dirname(args.story) orelse "." }) catch |e| return if (e == error.BadStory) bad("台本: {s}", .{f.p.trouble}) else e;
    speaker.deinit();
    f.ft = font.load(a, io, "Black") catch return bad("日本語フォントがありません。setup.sh を先に実行してください", .{});
    f.lib.font = &f.ft;
    for (f.p.scenes) |*place| { // 全部の場面を1回ずつ組み立てて、まちがいを先に見つける
        var arena: std.heap.ArenaAllocator = .init(init.gpa);
        defer arena.deinit();
        var s: scene.Scene = undefined;
        _ = try f.stage(arena.allocator(), &s, place);
    }
    std.debug.print("  {d:.1}秒 / {d}コマ\n", .{ f.p.seconds, f.p.frames });

    const w: u32 = if (small) captions.W / 2 else captions.W;
    var r = try Renderer.init(init.gpa, .{ .w = w, .h = f.p.layout.high() * w / captions.W, .samples = args.samples orelse if (small) 24 else 64 }, !args.cpu);
    defer r.deinit();
    // 内容ごとに保存先を分ける。同じ内容なら、止まった所から続けられる
    var id: std.hash.Wyhash = .init(0);
    id.update(try std.Io.Dir.cwd().readFileAlloc(io, args.story, a, .limited(4 << 20)));
    id.update(std.Io.Dir.cwd().readFileAlloc(io, "/proc/self/exe", a, .limited(1 << 28)) catch "");
    id.update(std.mem.asBytes(&[_]u32{ r.look.w, r.look.h, r.look.samples, f.p.fps, f.p.frames }));
    f.folder = try std.fmt.allocPrint(a, "work/{s}-{x:0>12}", .{ name, id.final() >> 16 });
    try fetch.folder(io, f.folder);

    if (args.preview) {
        std.debug.print("2/4 静止画 ({s})\n", .{r.name()});
        var picks: std.ArrayList(u32) = .empty;
        if (args.at.len > 0) {
            for (args.at) |s| try picks.append(a, @intFromFloat(std.math.clamp(@round(s * @as(f64, @floatFromInt(f.p.fps))), 0, @as(f64, @floatFromInt(f.p.frames - 1)))));
        } else for (f.p.scenes) |s| for (s.beats) |b| try picks.append(a, b.f0 + (b.f1 - b.f0) * 6 / 10);
        try f.shoot(&r, picks.items);
        const cols: usize = 6;
        const across: usize = @min(cols, picks.items.len);
        const sheet = try image.Photo.init(a, @intCast(across * 270), @intCast((picks.items.len + cols - 1) / cols * 480));
        @memset(sheet.px, .{ 0, 0, 0 });
        var art = try captions.Captions.init(a, &f.p, &f.ft);
        for (picks.items, 0..) |n, i| {
            var arena: std.heap.ArenaAllocator = .init(init.gpa);
            defer arena.deinit();
            const page = try art.draw(arena.allocator(), try f.load(arena.allocator(), n, w, r.look.h), @as(f64, @floatFromInt(n)) / @as(f64, @floatFromInt(f.p.fps)));
            const m = try page.resized(arena.allocator(), 270, 480, .{ 0, 0, captions.W, captions.H }, .lanczos);
            for (0..480) |y| @memcpy(sheet.px[(i / cols * 480 + y) * sheet.w + i % cols * 270 ..][0..270], m.px[y * 270 ..][0..270]);
        }
        var ff = try Ffmpeg.start(a, io, sheet.w, sheet.h, 1, &.{ "-q:v", "3", "-update", "1", dst });
        try ff.write(sheet.px);
        try ff.finish();
        return done(io, dst, began);
    }

    std.debug.print("2/4 レンダリング ({s})\n", .{r.name()});
    try f.shoot(&r, &.{});
    std.debug.print("3/4 音\n", .{});
    const wav = try std.fmt.allocPrint(a, "{s}/sound.wav", .{f.folder});
    try sound.save(io, wav, f.p.track orelse try sound.mix(a, io, &f.p), sound.rate);
    std.debug.print("4/4 字幕と書き出し\n", .{});
    const fps = try std.fmt.allocPrint(a, "{d}", .{@max(f.p.fps, 24)});
    var ff = try Ffmpeg.start(a, io, captions.W, captions.H, f.p.fps, &.{ "-i", wav, "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p", "-r", fps, "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-shortest", "-f", "mp4", part });
    try finish(&f, &r, &ff);
    try ff.finish();
    try std.Io.Dir.cwd().rename(part, std.Io.Dir.cwd(), dst, io);
    done(io, dst, began);
}
fn done(io: std.Io, dst: []const u8, began: std.Io.Timestamp) void {
    const s = @divTrunc(began.untilNow(io, .awake).toMilliseconds(), 1000);
    std.debug.print("できました: {s}  ({d}分{d}秒)\n", .{ dst, @divTrunc(s, 60), @mod(s, 60) });
}

/// 字幕を描いて、順番に ffmpeg へ渡す。コアの数だけ同時に描く。
fn finish(f: *Film, r: *const Renderer, ff: *Ffmpeg) !void {
    const Hand = struct {
        arena: std.heap.ArenaAllocator,
        ft: font.Font,
        art: captions.Captions,
        page: anyerror!image.Photo = error.Empty,

        fn run(h: *@This(), film: *Film, look: *const Renderer, n: u32) void {
            _ = h.arena.reset(.retain_capacity);
            h.page = h.draw(film, look, n);
        }
        fn draw(h: *@This(), film: *Film, look: *const Renderer, n: u32) !image.Photo {
            const a = h.arena.allocator();
            return h.art.draw(a, try film.load(a, n, look.look.w, look.look.h), @as(f64, @floatFromInt(n)) / @as(f64, @floatFromInt(film.p.fps)));
        }
    };
    const hands = try f.a.alloc(Hand, std.math.clamp(std.Thread.getCpuCount() catch 1, 1, 16));
    var ready: usize = 0;
    defer for (hands[0..ready]) |*h| h.arena.deinit();
    for (hands) |*h| { // 作り置きの絵は、手ごとに持つ
        const own = try f.a.create(std.heap.ArenaAllocator);
        own.* = .init(std.heap.page_allocator);
        h.* = .{ .arena = .init(std.heap.page_allocator), .ft = try font.load(own.allocator(), f.io, "Black"), .art = undefined };
        ready += 1;
        h.art = try .init(own.allocator(), &f.p, &h.ft);
    }
    const crew = try f.a.alloc(?std.Thread, hands.len);
    var n: u32 = 0;
    while (n < f.p.frames) {
        const many = @min(hands.len, f.p.frames - n);
        for (hands[0..many], crew[0..many], 0..) |*h, *t, i| t.* = std.Thread.spawn(.{ .stack_size = 8 << 20 }, Hand.run, .{ h, f, r, n + @as(u32, @intCast(i)) }) catch blk: {
            h.run(f, r, n + @as(u32, @intCast(i)));
            break :blk null;
        };
        for (crew[0..many]) |t| if (t) |x| x.join();
        for (hands[0..many]) |*h| try ff.write((try h.page).px);
        n += @intCast(many);
    }
}

/// 絵を渡して、動画や jpg にしてもらう。
const Ffmpeg = struct {
    io: std.Io,
    child: std.process.Child,

    fn start(a: Allocator, io: std.Io, w: u32, h: u32, fps: u32, rest: []const []const u8) !Ffmpeg {
        const size = try std.fmt.allocPrint(a, "{d}x{d}", .{ w, h });
        const rate = try std.fmt.allocPrint(a, "{d}", .{fps});
        const argv = try std.mem.concat(a, []const u8, &.{ &.{ "ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", size, "-r", rate, "-i", "-" }, rest });
        return .{ .io = io, .child = std.process.spawn(io, .{ .argv = argv, .stdin = .pipe, .stdout = .inherit, .stderr = .inherit }) catch return bad("ffmpeg を動かせません。setup.sh を先に実行してください", .{}) };
    }
    fn write(f: *Ffmpeg, px: []const image.Rgb) !void {
        f.child.stdin.?.writeStreamingAll(f.io, std.mem.sliceAsBytes(px)) catch return bad("ffmpeg が途中で止まりました", .{});
    }
    fn finish(f: *Ffmpeg) !void {
        f.child.stdin.?.close(f.io);
        f.child.stdin = null;
        const t = try f.child.wait(f.io);
        if (t != .exited or t.exited != 0) return bad("ffmpeg が途中で止まりました", .{});
    }
};

test "全部の部品" {
    _ = .{ @import("vec.zig"), @import("rnd.zig"), @import("yaml.zig"), @import("mesh.zig"), @import("bvh.zig"), font, @import("moves.zig"), scene, plan, sound, image, captions, qoi, @import("voice.zig"), oto, fetch, @import("render.zig") };
}
