//! The GPU tests' compute shader for Vulkan, compiled by Zig's own SPIR-V
//! backend (`build.zig`, `spirv_shaders`): `data[i] = i * 3 + k`, `data`
//! the read-write storage buffer and `k` compute uniform slot 0. SDL puts a
//! compute shader's read-write storage buffers in descriptor set 1 and its
//! uniform buffers in set 2 (`SDL_gpu.h`, `SDL_CreateGPUComputePipeline`).
//!
//! Zig declares a storage buffer in SPIR-V's `StorageBuffer` class, which is
//! core from SPIR-V 1.3, so this module is 1.3 and needs a Vulkan 1.1 device.
//! That is this test shader's need: SDL and the binding take SPIR-V 1.0.

const spirv = @import("std").spirv;

const Params = extern struct { k: u32 };
const Data = extern struct { values: [64]u32 };

const data = @extern(*addrspace(.storage_buffer) Data, .{
    .name = "data",
    .decoration = .{ .descriptor = .{ .set = 1, .binding = 0 } },
});
const params = @extern(*addrspace(.uniform) const Params, .{
    .name = "params",
    .decoration = .{ .descriptor = .{ .set = 2, .binding = 0 } },
});

export fn cs_main() callconv(.{ .spirv_kernel = .{ .x = 64, .y = 1, .z = 1 } }) void {
    const id = spirv.global_invocation_id[0];
    data.values[id] = id * 3 + params.k;
}
