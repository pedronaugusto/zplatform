//! The GPU tests' vertex shader for Vulkan, compiled by Zig's own SPIR-V
//! backend (`build.zig`, `spirv_shaders`): a two-float position from vertex
//! buffer 0, moved by the four-float offset in vertex uniform slot 0. SDL
//! puts a vertex shader's uniform buffers in descriptor set 1
//! (`SDL_gpu.h`, `SDL_CreateGPUShader`).

const spirv = @import("std").spirv;

const Shift = extern struct { offset: @Vector(4, f32) };

const position = @extern(*addrspace(.input) const @Vector(2, f32), .{
    .name = "vertex_position",
    .decoration = .{ .location = 0 },
});
const shift = @extern(*addrspace(.uniform) const Shift, .{
    .name = "shift",
    .decoration = .{ .descriptor = .{ .set = 1, .binding = 0 } },
});

export fn vs_main() callconv(.spirv_vertex) void {
    const at = position.*;
    const offset = shift.offset;
    spirv.position_out.* = .{ at[0] + offset[0], at[1] + offset[1], 0, 1 };
}
