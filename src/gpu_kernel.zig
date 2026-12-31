//! GPU の上で動く入口。中身は trace.zig と denoise.zig で、CPU と同じ。
const trace = @import("trace.zig");
const denoise = @import("denoise.zig");

inline fn spot() [2]u32 {
    return .{
        asm volatile ("mov.u32 %[r], %%tid.x;"
            : [r] "=r" (-> u32),
        ) + 8 * asm volatile ("mov.u32 %[r], %%ctaid.x;"
            : [r] "=r" (-> u32),
        ),
        asm volatile ("mov.u32 %[r], %%tid.y;"
            : [r] "=r" (-> u32),
        ) + 8 * asm volatile ("mov.u32 %[r], %%ctaid.y;"
            : [r] "=r" (-> u32),
        ),
    };
}

pub export fn render(s: *addrspace(.global) const trace.Scene, out: u64, first: u32, count: u32) callconv(.nvptx_kernel) void {
    const x, const y = spot();
    const sc = s.*;
    if (x >= sc.w or y >= sc.h) return;
    trace.add(trace.ptr(trace.Pixel, out, y * sc.w + x), trace.pixel(&sc, x, y, first, count));
}
inline fn each(j: *addrspace(.global) const denoise.Job, comptime f: anytype) void {
    const x, const y = spot();
    const job = j.*;
    if (x < job.w and y < job.h) f(&job, @intCast(x), @intCast(y));
}
pub export fn prepare(j: *addrspace(.global) const denoise.Job) callconv(.nvptx_kernel) void {
    each(j, denoise.prepare);
}
pub export fn smooth(j: *addrspace(.global) const denoise.Job) callconv(.nvptx_kernel) void {
    each(j, denoise.smooth);
}
pub export fn finish(j: *addrspace(.global) const denoise.Job) callconv(.nvptx_kernel) void {
    each(j, denoise.finish);
}
