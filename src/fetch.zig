//! ファイルの取り寄せと、ほかのプログラムの呼び出し。
const std = @import("std");
const Allocator = std.mem.Allocator;

pub fn exists(io: std.Io, path: []const u8) bool {
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}
/// フォルダーを、上から順に作る。作れない所なら、くり返さずにすぐあきらめる。
pub fn folder(io: std.Io, path: []const u8) !void {
    const dir = std.Io.Dir.cwd();
    var i: usize = 0;
    while (i < path.len) {
        i = std.mem.indexOfScalarPos(u8, path, i + 1, '/') orelse path.len;
        dir.createDir(io, path[0..i], .default_dir) catch |e| if (e != error.PathAlreadyExists) {
            var d = dir.openDir(io, path[0..i], .{}) catch return e;
            d.close(io);
        };
    }
    var d = try dir.openDir(io, if (path.len == 0) "." else path, .{});
    d.close(io);
}
/// 書き終わってから名前をつける。途中で止まっても、こわれたファイルは残らない。
pub fn keep(io: std.Io, path: []const u8, data: []const u8) !void {
    const dir = std.Io.Dir.cwd();
    var buf: [1024]u8 = undefined;
    const part = try std.fmt.bufPrint(&buf, "{s}.part", .{path});
    try dir.writeFile(io, .{ .sub_path = part, .data = data });
    try dir.rename(part, dir, path, io);
}
pub fn run(a: Allocator, io: std.Io, argv: []const []const u8) !void {
    const r = std.process.run(a, io, .{ .argv = argv, .stdout_limit = .limited(1 << 24), .stderr_limit = .limited(1 << 20) }) catch |e| {
        std.log.err("{s} を動かせません ({t})", .{ argv[0], e });
        return e;
    };
    if (r.term == .exited and r.term.exited == 0) return;
    std.log.err("{s} が失敗しました\n{s}", .{ argv[0], r.stderr[r.stderr.len -| 2000..] });
    return error.CommandFailed;
}
/// まだなければ、url から取ってくる。
pub fn get(a: Allocator, io: std.Io, url: []const u8, path: []const u8) !void {
    if (exists(io, path)) return;
    if (std.fs.path.dirname(path)) |d| try folder(io, d);
    std.debug.print("  取り寄せ中: {s}\n", .{std.fs.path.basename(path)});
    const part = try std.fmt.allocPrint(a, "{s}.part", .{path});
    try run(a, io, &.{ "curl", "-fsSL", "--retry", "5", "--retry-delay", "3", "--retry-all-errors", "--connect-timeout", "30", "-o", part, url });
    try std.Io.Dir.cwd().rename(part, std.Io.Dir.cwd(), path, io);
}

test "フォルダー作り" {
    const io = std.testing.io;
    try folder(io, ".zig-cache/tmp/a/b//c");
    try folder(io, ".zig-cache/tmp/a/b//c");
    try std.testing.expect(exists(io, ".zig-cache/tmp/a/b/c"));
    try std.Io.Dir.cwd().deleteTree(io, ".zig-cache/tmp/a");
    if (folder(io, "/proc/nai/x")) |_| return error.Unexpected else |_| {}
}
