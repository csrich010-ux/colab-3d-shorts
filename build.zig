const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.option(std.lang.Optimize, "optimize", "速さと安全のどちらを優先するか (ふつうは safe)") orelse .safe;

    // GPU の上で動く部分は、先に PTX という形に翻訳しておく
    const gpu = b.addObject(.{ .name = "kernel", .root_module = b.createModule(.{
        .root_source_file = b.path("src/gpu_kernel.zig"),
        .target = b.resolveTargetQuery(.{
            .cpu_arch = .nvptx64,
            .os_tag = .cuda,
            .cpu_model = .{ .explicit = &std.Target.nvptx.cpu.sm_70 },
            .cpu_features_add = std.Target.nvptx.featureSet(&.{.ptx70}),
        }),
        .optimize = .fast,
        .strip = true,
    }) });

    const main = b.createModule(.{ .root_source_file = b.path("src/main.zig"), .target = target, .optimize = optimize, .link_libc = true });
    main.addAnonymousImport("kernel.ptx", .{ .root_source_file = gpu.getEmittedAsm() });
    const exe = b.addExecutable(.{ .name = "tanpen", .root_module = main });
    b.getInstallStep().dependOn(&b.addInstallArtifact(exe, .{ .dest_dir = .{ .override = .{ .custom = ".." } } }).step); // 今のフォルダーに ./tanpen を置く

    const tests = b.step("test", "部品のテスト");
    tests.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = main })).step);

    // 話ごとの音の時間表
    const oto = b.createModule(.{ .root_source_file = b.path("src/oto.zig"), .target = target, .optimize = optimize, .link_libc = true });
    for ([_][]const u8{ "yukyu", "nige" }) |name| {
        const m = b.createModule(.{ .root_source_file = b.path(b.fmt("stories/{s}/oto/oto.zig", .{name})), .target = target, .optimize = optimize, .link_libc = true });
        m.addImport("oto", oto);
        const run = b.addRunArtifact(b.addExecutable(.{ .name = b.fmt("{s}-oto", .{name}), .root_module = m }));
        run.setCwd(b.path("."));
        run.has_side_effects = true;
        b.step(b.fmt("{s}-oto", .{name}), "sound.m4a と voice.m4a を作る").dependOn(&run.step);
    }
}
