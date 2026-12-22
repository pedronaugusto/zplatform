//! The GPU tests' fragment shader for Vulkan, compiled by Zig's own SPIR-V
//! backend (`build.zig`, `spirv_shaders`): the texel at the middle of
//! sampler 0's texture, times the four-float tint in fragment uniform slot
//! 0. SDL puts a fragment shader's samplers in descriptor set 2 and its
//! uniform buffers in set 3 (`SDL_gpu.h`, `SDL_CreateGPUShader`).

const spirv = @import("std").spirv;

const Tint = extern struct { color: @Vector(4, f32) };
const Texture = @SpirvType(.{ .sampled_image = @SpirvType(.{ .image = .{
    .usage = .{ .sampled = f32 },
    .format = .unknown,
    .dim = .@"2d",
    .depth = .not_depth,
    .access = .unknown,
    .arrayed = false,
    .multisampled = false,
} }) });

const texture = @extern(*addrspace(.constant) const Texture, .{
    .name = "texture",
    .decoration = .{ .descriptor = .{ .set = 2, .binding = 0 } },
});
const tint = @extern(*addrspace(.uniform) const Tint, .{
    .name = "tint",
    .decoration = .{ .descriptor = .{ .set = 3, .binding = 0 } },
});
const result = @extern(*addrspace(.output) @Vector(4, f32), .{
    .name = "result",
    .decoration = .{ .location = 0 },
});

export fn fs_main() callconv(.{ .spirv_fragment = .{} }) void {
    result.* = spirv.imageSampleImplicitLod(texture, .{ 0.5, 0.5 }) * tint.color;
}
