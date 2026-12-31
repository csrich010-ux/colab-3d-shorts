//! 台本 (YAML) を読む。台本で使う書き方だけに対応した小さな読み取り器。
//! 使えるもの: 入れ子、- の並び、{ } と [ ]、引用符、| と >、&名前 *名前 <<、# の注記。
const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Pair = struct { key: []const u8, val: Value };
pub const Map = []Pair;

pub const Value = union(enum) {
    none,
    bool: bool,
    int: i64,
    float: f64,
    str: []const u8,
    list: []Value,
    map: Map,

    pub fn get(x: Value, key: []const u8) ?Value {
        if (x != .map) return null;
        for (x.map) |p| if (std.mem.eql(u8, p.key, key)) return if (p.val == .none) null else p.val;
        return null;
    }
    pub fn has(x: Value, key: []const u8) bool {
        return x.get(key) != null;
    }
    pub fn num(x: Value) ?f64 {
        return switch (x) {
            .int => |i| @floatFromInt(i),
            .float => |f| f,
            .bool => |b| if (b) 1 else 0,
            else => null,
        };
    }
    pub fn number(x: Value, key: []const u8, default: f64) f64 {
        return if (x.get(key)) |q| q.num() orelse default else default;
    }
    pub fn text(x: Value, key: []const u8, default: []const u8) []const u8 {
        return if (x.get(key)) |q| (if (q == .str) q.str else default) else default;
    }
    /// はい、いいえ。数字の0と空の文字は「いいえ」。
    pub fn yes(x: Value, key: []const u8) bool {
        return switch (x.get(key) orelse return false) {
            .none => false,
            .bool => |b| b,
            .int => |i| i != 0,
            .float => |f| f != 0,
            .str => |s| s.len > 0,
            .list => |l| l.len > 0,
            .map => |m| m.len > 0,
        };
    }
    pub fn vec(x: Value) ?[3]f32 {
        if (x != .list or x.list.len < 2) return null;
        var o: [3]f32 = .{ 0, 0, 0 };
        for (x.list[0..@min(3, x.list.len)], 0..) |q, i| o[i] = @floatCast(q.num() orelse return null);
        return o;
    }
    /// 1つでも並びでも、並びとして返す。
    pub fn listed(x: ?Value, a: Allocator) ![]const Value {
        const q = x orelse return &.{};
        if (q == .none) return &.{};
        if (q == .list) return q.list;
        const one = try a.alloc(Value, 1);
        one[0] = q;
        return one;
    }
    /// 数字も文字にして返す。
    pub fn show(x: Value, a: Allocator) ![]const u8 {
        return switch (x) {
            .str => |s| s,
            .int => |i| try std.fmt.allocPrint(a, "{d}", .{i}),
            .float => |f| try std.fmt.allocPrint(a, "{d}", .{f}),
            .bool => |b| if (b) "True" else "False",
            else => "",
        };
    }
};

pub fn put(a: Allocator, m: *Map, key: []const u8, val: Value) !void {
    for (m.*) |*p| if (std.mem.eql(u8, p.key, key)) {
        p.val = val;
        return;
    };
    const n = try a.alloc(Pair, m.len + 1);
    @memcpy(n[0..m.len], m.*);
    n[m.len] = .{ .key = key, .val = val };
    m.* = n;
}

pub const Error = error{ BadYaml, OutOfMemory };

pub const Trouble = struct { line: usize = 0, why: []const u8 = "" };

const max_depth = 64;

const Reader = struct {
    a: Allocator,
    s: []const u8,
    i: usize = 0,
    depth: usize = 0,
    names: std.StringHashMapUnmanaged(Value) = .empty,
    trouble: *Trouble,

    fn fail(r: *Reader, why: []const u8) Error {
        r.trouble.* = .{ .line = 1 + std.mem.count(u8, r.s[0..@min(r.i, r.s.len)], "\n"), .why = why };
        return error.BadYaml;
    }
    fn peek(r: *Reader) u8 {
        return if (r.i < r.s.len) r.s[r.i] else 0;
    }
    fn at(r: *Reader, i: usize) u8 {
        return if (i < r.s.len) r.s[i] else 0;
    }
    fn column(r: *Reader) usize {
        const b = std.mem.lastIndexOfScalar(u8, r.s[0..r.i], '\n');
        return if (b) |x| r.i - x - 1 else r.i;
    }
    fn blank(c: u8) bool {
        return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0;
    }
    /// 空白、改行、注記を飛ばす。
    fn skip(r: *Reader) void {
        while (r.i < r.s.len) switch (r.s[r.i]) {
            ' ', '\t', '\n', '\r' => r.i += 1,
            '#' => {
                while (r.i < r.s.len and r.s[r.i] != '\n') r.i += 1;
            },
            else => return,
        };
    }
    /// 同じ行の空白だけ飛ばす。
    fn space(r: *Reader) void {
        while (r.peek() == ' ' or r.peek() == '\t') r.i += 1;
    }
    fn lineEnd(r: *Reader) bool {
        r.space();
        return r.i >= r.s.len or r.peek() == '\n' or r.peek() == '\r' or r.peek() == '#';
    }

    fn name(r: *Reader) ![]const u8 {
        const b = r.i;
        while (!blank(r.peek()) and std.mem.indexOfScalar(u8, ",[]{}", r.peek()) == null) r.i += 1;
        if (r.i == b) return r.fail("名前がありません");
        return r.s[b..r.i];
    }

    fn quoted(r: *Reader) ![]const u8 {
        const q = r.peek();
        r.i += 1;
        var o: std.ArrayList(u8) = .empty;
        while (true) {
            if (r.i >= r.s.len) return r.fail("引用符が閉じていません");
            const c = r.s[r.i];
            r.i += 1;
            if (c == q) {
                if (q == '\'' and r.peek() == '\'') {
                    r.i += 1;
                    try o.append(r.a, '\'');
                    continue;
                }
                return o.items;
            }
            if (c == '\\' and q == '"') {
                const e = r.peek();
                r.i += 1;
                switch (e) {
                    'n' => try o.append(r.a, '\n'),
                    't' => try o.append(r.a, '\t'),
                    'r' => try o.append(r.a, '\r'),
                    '0' => try o.append(r.a, 0),
                    '"', '\\', '/', ' ' => try o.append(r.a, e),
                    'x', 'u', 'U' => {
                        const n: usize = if (e == 'x') 2 else if (e == 'u') 4 else 8;
                        if (r.i + n > r.s.len) return r.fail("文字の番号が短すぎます");
                        const cp = std.fmt.parseInt(u21, r.s[r.i..][0..n], 16) catch return r.fail("文字の番号が正しくありません");
                        r.i += n;
                        var b: [4]u8 = undefined;
                        const k = std.unicode.utf8Encode(cp, &b) catch return r.fail("文字の番号が正しくありません");
                        try o.appendSlice(r.a, b[0..k]);
                    },
                    else => return r.fail("\\ のあとの文字が正しくありません"),
                }
            } else if (c == '\n') { // 引用符の中の改行は、空白1つになる
                while (o.items.len > 0 and o.items[o.items.len - 1] == ' ') _ = o.pop();
                r.space();
                try o.append(r.a, ' ');
            } else try o.append(r.a, c);
        }
    }

    fn plain(r: *Reader, flow: bool) ![]const u8 {
        const b = r.i;
        var e = r.i;
        while (r.i < r.s.len) {
            const c = r.s[r.i];
            if (c == '\n' or c == '\r') break;
            if (c == '#' and r.i > b and (r.s[r.i - 1] == ' ' or r.s[r.i - 1] == '\t')) break;
            if (c == ':' and (blank(r.at(r.i + 1)) or (flow and std.mem.indexOfScalar(u8, ",[]{}", r.at(r.i + 1)) != null))) break;
            if (flow and std.mem.indexOfScalar(u8, ",[]{}", c) != null) break;
            r.i += 1;
            if (c != ' ' and c != '\t') e = r.i;
        }
        return r.s[b..e];
    }

    fn block(r: *Reader, parent: isize) ![]const u8 {
        const fold = r.peek() == '>';
        r.i += 1;
        const strip = r.peek() == '-';
        if (strip or r.peek() == '+') r.i += 1;
        if (!r.lineEnd()) return r.fail("| や > のあとは改行してください");
        while (r.i < r.s.len and r.s[r.i] != '\n') r.i += 1;
        r.i += 1;
        var o: std.ArrayList(u8) = .empty;
        var indent: ?usize = null;
        while (r.i < r.s.len) {
            var n: usize = 0;
            while (r.at(r.i + n) == ' ') n += 1;
            const e = std.mem.indexOfScalarPos(u8, r.s, r.i, '\n') orelse r.s.len;
            const empty = std.mem.trim(u8, r.s[r.i..e], " \r\t").len == 0;
            if (!empty) {
                if (indent == null) indent = n;
                if (@as(isize, @intCast(n)) <= parent or n < indent.?) break;
            }
            const line = if (empty) "" else std.mem.trimEnd(u8, r.s[r.i + indent.? .. e], "\r");
            try o.appendSlice(r.a, line);
            try o.append(r.a, if (fold and !empty) ' ' else '\n');
            r.i = @min(r.s.len, e + 1);
        }
        while (o.items.len > 0 and (o.items[o.items.len - 1] == '\n' or o.items[o.items.len - 1] == ' ')) _ = o.pop();
        if (!strip and o.items.len > 0) try o.append(r.a, '\n');
        // 次の行の頭から読めるように、改行の上に戻す
        if (r.i > 0 and r.i <= r.s.len and r.s[r.i - 1] == '\n') r.i -= 1;
        return o.items;
    }

    fn scalar(s: []const u8) Value {
        if (s.len == 0 or std.mem.eql(u8, s, "~") or std.mem.eql(u8, s, "null")) return .none;
        for ([_][]const u8{ "true", "True", "yes", "Yes", "on", "On" }) |w| if (std.mem.eql(u8, s, w)) return .{ .bool = true };
        for ([_][]const u8{ "false", "False", "no", "No", "off", "Off" }) |w| if (std.mem.eql(u8, s, w)) return .{ .bool = false };
        const c = s[0];
        if (std.ascii.isDigit(c) or ((c == '-' or c == '+' or c == '.') and s.len > 1 and (std.ascii.isDigit(s[1]) or s[1] == '.'))) {
            for (s) |ch| if (!std.ascii.isDigit(ch) and std.mem.indexOfScalar(u8, "+-.eE_", ch) == null) return .{ .str = s };
            if (std.fmt.parseInt(i64, s, 10)) |i| return .{ .int = i } else |_| {}
            if (std.fmt.parseFloat(f64, s)) |f| return .{ .float = f } else |_| {}
        }
        return .{ .str = s };
    }

    /// [ ] や { } の中。
    fn flowValue(r: *Reader) Error!Value {
        r.depth += 1;
        defer r.depth -= 1;
        if (r.depth > max_depth) return r.fail("入れ子が深すぎます");
        r.skip();
        switch (r.peek()) {
            '[' => {
                r.i += 1;
                var o: std.ArrayList(Value) = .empty;
                while (true) {
                    r.skip();
                    if (r.peek() == ']') break;
                    if (r.i >= r.s.len) return r.fail("[ が閉じていません");
                    try o.append(r.a, try r.flowValue());
                    r.skip();
                    if (r.peek() == ',') r.i += 1 else if (r.peek() != ']') return r.fail("[ ] の中は , で区切ってください");
                }
                r.i += 1;
                return .{ .list = o.items };
            },
            '{' => {
                r.i += 1;
                var m: Map = &.{};
                var base: std.ArrayList(Value) = .empty;
                while (true) {
                    r.skip();
                    if (r.peek() == '}') break;
                    if (r.i >= r.s.len) return r.fail("{ が閉じていません");
                    const key = if (r.peek() == '"' or r.peek() == '\'') try r.quoted() else try r.plain(true);
                    if (key.len == 0) return r.fail("{ } の中に名前がありません");
                    r.skip();
                    var val: Value = .none;
                    if (r.peek() == ':') {
                        r.i += 1;
                        r.skip();
                        if (r.peek() != ',' and r.peek() != '}') val = try r.flowValue();
                    }
                    if (std.mem.eql(u8, key, "<<")) try base.append(r.a, val) else try put(r.a, &m, key, val);
                    r.skip();
                    if (r.peek() == ',') r.i += 1 else if (r.peek() != '}') return r.fail("{ } の中は , で区切ってください");
                }
                r.i += 1;
                return .{ .map = try r.merged(m, base.items) };
            },
            '&' => {
                r.i += 1;
                const n = try r.name();
                const x = try r.flowValue();
                try r.names.put(r.a, n, x);
                return x;
            },
            '*' => {
                r.i += 1;
                const n = try r.name();
                return r.names.get(n) orelse r.fail("* の名前が、前に & で付けられていません");
            },
            '"', '\'' => return .{ .str = try r.quoted() },
            else => {
                const s = try r.plain(true);
                if (s.len == 0) return r.fail("値がありません");
                return scalar(s);
            },
        }
    }

    /// <<: で取りこんだものを、足りない所だけ補う。
    fn merged(r: *Reader, m: Map, base: []const Value) !Map {
        if (base.len == 0) return m;
        var o: Map = &.{};
        for (base) |b| {
            const many: []const Value = if (b == .list) b.list else &.{b};
            for (many) |x| {
                if (x != .map) return r.fail("<< には { } を書いてください");
                for (x.map) |p| {
                    const seen = for (o) |q| {
                        if (std.mem.eql(u8, q.key, p.key)) break true;
                    } else false;
                    if (!seen) try put(r.a, &o, p.key, p.val);
                }
            }
        }
        for (m) |p| try put(r.a, &o, p.key, p.val);
        return o;
    }

    /// この行が「名前: 値」の形か。
    fn isKey(r: *Reader) bool {
        var i = r.i;
        const c = r.at(i);
        if (c == '"' or c == '\'') {
            i += 1;
            while (i < r.s.len and r.s[i] != c and r.s[i] != '\n') i += 1;
            i += 1;
            while (r.at(i) == ' ') i += 1;
            return r.at(i) == ':' and blank(r.at(i + 1));
        }
        if (std.mem.indexOfScalar(u8, "[{&*|>#", c) != null) return false;
        while (i < r.s.len and r.s[i] != '\n') : (i += 1) {
            if (r.s[i] == ':' and blank(r.at(i + 1))) return true;
            if (r.s[i] == '#' and r.s[i - 1] == ' ') return false;
        }
        return false;
    }

    /// 字下げで書いた値。parent は、ひとつ上の字下げ。
    fn value(r: *Reader, parent: isize) Error!Value {
        r.depth += 1;
        defer r.depth -= 1;
        if (r.depth > max_depth) return r.fail("入れ子が深すぎます");
        const line = r.i;
        const inline_ = !r.lineEnd();
        if (inline_) switch (r.peek()) {
            '&' => {
                r.i += 1;
                const n = try r.name();
                const x = try r.value(parent);
                try r.names.put(r.a, n, x);
                return x;
            },
            '[', '{', '*', '"', '\'' => if (!r.isKey()) {
                const x = try r.flowValue();
                if (!r.lineEnd()) return r.fail("値のあとに余分な文字があります");
                return x;
            },
            '|', '>' => return .{ .str = try r.block(parent) },
            else => {},
        };
        if (!inline_) {
            r.skip();
            if (r.i >= r.s.len) return .none;
        }
        const col: isize = @intCast(r.column());
        const dash = r.peek() == '-' and blank(r.at(r.i + 1));
        if (col < parent or (col == parent and !(dash and !inline_))) {
            r.i = line;
            return .none;
        }
        if (dash) return r.items(col);
        if (r.isKey()) return r.pairs(col);
        const s = try r.plain(false);
        if (r.peek() == ':') return r.fail("「名前: 値」の書き方が正しくありません");
        return scalar(s);
    }

    fn items(r: *Reader, col: isize) Error!Value {
        var o: std.ArrayList(Value) = .empty;
        while (true) {
            r.i += 1;
            try o.append(r.a, try r.value(col));
            r.skip();
            if (r.i >= r.s.len or @as(isize, @intCast(r.column())) != col or r.peek() != '-' or !blank(r.at(r.i + 1))) break;
        }
        if (r.i < r.s.len and @as(isize, @intCast(r.column())) > col) return r.fail("字下げがそろっていません");
        return .{ .list = o.items };
    }

    fn pairs(r: *Reader, col: isize) Error!Value {
        var m: Map = &.{};
        var base: std.ArrayList(Value) = .empty;
        while (true) {
            if (std.mem.indexOfScalar(u8, r.s[r.i - r.column() .. r.i], '\t') != null) return r.fail("字下げにタブは使えません");
            const key = if (r.peek() == '"' or r.peek() == '\'') try r.quoted() else try r.plain(false);
            r.space();
            if (r.peek() != ':') return r.fail("「名前: 値」の : がありません");
            r.i += 1;
            const val = try r.value(col);
            if (std.mem.eql(u8, key, "<<")) try base.append(r.a, val) else {
                for (m) |p| if (std.mem.eql(u8, p.key, key)) return r.fail("同じ名前が2回あります");
                try put(r.a, &m, key, val);
            }
            r.skip();
            if (r.i >= r.s.len) break;
            const c: isize = @intCast(r.column());
            if (c < col) break;
            if (c > col) return r.fail("字下げがそろっていません");
            if (!r.isKey()) {
                if (r.peek() == '-') break;
                return r.fail("「名前: 値」の形ではありません");
            }
        }
        return .{ .map = try r.merged(m, base.items) };
    }
};

/// a はまとめて片づけるもの (arena) を渡す。
pub fn parse(a: Allocator, text: []const u8, trouble: *Trouble) Error!Value {
    const s = if (std.mem.startsWith(u8, text, "\xEF\xBB\xBF")) text[3..] else text;
    if (!std.unicode.utf8ValidateSlice(s)) {
        trouble.* = .{ .line = 1, .why = "文字コードを UTF-8 にしてください" };
        return error.BadYaml;
    }
    if (std.mem.indexOfScalar(u8, s, 0) != null) {
        trouble.* = .{ .line = 1, .why = "文字ではないデータが入っています" };
        return error.BadYaml;
    }
    var r: Reader = .{ .a = a, .s = s, .trouble = trouble };
    r.skip();
    if (std.mem.startsWith(u8, r.s[r.i..], "---")) {
        r.i += 3;
        r.skip();
    }
    if (r.i >= r.s.len) return .none;
    r.i -= r.column(); // 行の頭から、字下げごと読む
    const x = try r.value(-1);
    r.skip();
    if (r.i < r.s.len) return r.fail("ここから先が読めません");
    return x;
}

test "台本の書き方" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var t: Trouble = .{};
    const x = try parse(a,
        \\# 注記
        \\title: [カップ麺の3分を, 待てない人]
        \\accent: "#ff3b30"   # 色
        \\put: &oni
        \\  a: {at: [0, -1.2], do: flee}
        \\  s1: &s {prop: bubble, text: ちょっといい？, size: 0.85}
        \\  s2: {<<: *s, size: 2}
        \\list:
        \\- one
        \\- {who: [a, b], say: うわあ！, freeze: true}
        \\- k: 1
        \\  j: "18:00"
        \\put2:
        \\  <<: *oni
        \\  a: ~
        \\note: |
        \\  一行目
        \\  二行目
        \\end: 翌朝 8:59
    , &t);
    try std.testing.expectEqualStrings("待てない人", x.get("title").?.list[1].str);
    try std.testing.expectEqualStrings("#ff3b30", x.text("accent", ""));
    const s2 = x.get("put").?.get("s2").?;
    try std.testing.expectEqual(@as(f64, 2), s2.number("size", 0));
    try std.testing.expectEqualStrings("ちょっといい？", s2.text("text", ""));
    try std.testing.expect(x.get("list").?.list[1].yes("freeze"));
    try std.testing.expectEqualStrings("18:00", x.get("list").?.list[2].text("j", ""));
    try std.testing.expect(x.get("put2").?.get("a") == null);
    try std.testing.expect(x.get("put2").?.get("s1") != null);
    try std.testing.expectEqualStrings("一行目\n二行目\n", x.text("note", ""));
    try std.testing.expectEqualStrings("翌朝 8:59", x.text("end", ""));
}

test "まちがいは行番号つきで知らせる" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    for ([_]struct { []const u8, usize }{
        .{ "a: 1\nb: [1, 2\n", 3 }, .{ "a: 1\n  b: 2\n", 2 }, .{ "a: \"abc\n", 2 },
        .{ "a: {b: 1 c: 2}\n", 1 }, .{ "a: *nai\n", 1 },      .{ "a: 1\na: 2\n", 2 },
        .{ "- 1\n  - 2\nx\n", 2 },
    }) |c| {
        var t: Trouble = .{};
        try std.testing.expectError(error.BadYaml, parse(arena.allocator(), c[0], &t));
        try std.testing.expectEqual(c[1], t.line);
    }
}

test "でたらめな文字でも止まらない" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var prng = std.Random.DefaultPrng.init(7);
    const r = prng.random();
    const bits = [_][]const u8{ "a", ": ", "\n", "  ", "- ", "{", "}", "[", "]", ",", "\"", "'", "&x", "*x", "<<: ", "|", "#", "\\", "あ", "\t", "1.5", ">" };
    for (0..20000) |_| {
        var buf: [256]u8 = undefined;
        var n: usize = 0;
        for (0..r.uintLessThan(usize, 40)) |_| {
            const s = bits[r.uintLessThan(usize, bits.len)];
            @memcpy(buf[n..][0..s.len], s);
            n += s.len;
        }
        var t: Trouble = .{};
        _ = parse(arena.allocator(), buf[0..n], &t) catch {};
        _ = arena.reset(.retain_capacity);
    }
}
