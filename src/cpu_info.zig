//! What the machine's processor and memory are (`SDL_cpuinfo.h`), asked as
//! the program runs.
//!
//! `builtin.cpu` in Zig is another thing: what the program was compiled for.
//! Code may use an instruction set only if it was compiled for it, and may
//! enter that code only if the machine has it, which `hasAvx2` and its
//! siblings say.
//!
//! SDL finds the features at the first question, with no lock. While it
//! does, another thread's question can be answered "no" for a feature the
//! machine has, and `getSimdAlignment` can answer too little. When two
//! threads both ask first, the wrong answer can stay until `zplatform.quit`. So,
//! though SDL's header says any thread may ask, call `hasSse2` or any other
//! once, on one thread, before others start. `zplatform.quit` makes SDL forget the
//! features, and the next question finds them again.
//!
//! `SDL_HINT_CPU_FEATURE_MASK` can turn a feature off, as "-avx2" does, but
//! not on. SDL reads it when it finds the features, and it does not change
//! `getSimdAlignment`.
//!
//! SDL sets no message here: a value it does not know is null.

const c = @import("c.zig");
const ownership = @import("ownership.zig");

/// The bytes to keep apart what different threads write, so that they do
/// not share a cache line: SDL's constant, 128, which is enough on common
/// processors. `getCacheLineSize` asks the machine.
pub const cache_line_size: usize = c.cpuinfo.SDL_CACHELINE_SIZE;

/// The logical processor cores that are online, at least 1. SDL counts them
/// once. They are the system's: a container's quota is not taken off, and
/// with glibc neither is the process's affinity, which
/// `std.Thread.getCpuCount` does take off on Linux. Windows counts those of
/// the program's processor group, at most 64. Any thread may call it.
pub fn getNumLogicalCores() usize {
    return ownership.fromCount(c.cpuinfo.SDL_GetNumLogicalCPUCores());
}

/// The bytes in a line of the first-level cache, or null when the processor
/// reports none, as a virtual one may. Where SDL has no way to ask (macOS
/// and Windows on ARM) it is `cache_line_size`.
///
/// SDL asks again on each call, and on Linux may open a file for it: keep
/// the answer. Any thread may call it, but not two at once the first time:
/// SDL then looks up the processor's maker with no lock, keeps what it found
/// for as long as the program runs, and by a wrong one can answer
/// `cache_line_size` for ever.
pub fn getCacheLineSize() ?usize {
    return known(c.cpuinfo.SDL_GetCPUCacheLineSize());
}

/// The machine's memory in MiB, rounded down, or null when it is not known.
/// SDL asks once. `std.process.totalSystemMemory` gives it in bytes. Any
/// thread may call it.
pub fn getSystemRam() ?usize {
    return known(c.cpuinfo.SDL_GetSystemRAM());
}

/// The bytes in a page of the system's memory, or null when it is not known.
/// SDL asks once. Any thread may call it.
pub fn getSystemPageSize() ?usize {
    return known(c.cpuinfo.SDL_GetSystemPageSize());
}

/// `value`, or null for the 0 SDL answers when it does not know.
fn known(value: c_int) ?usize {
    return if (value > 0) ownership.fromCount(value) else null;
}

/// The alignment in bytes that the widest vector instructions of this
/// machine may need, a power of two: 16 on ARM, up to 64 on x86. SDL aligns
/// a surface's pixels to it. It speaks of the machine, so it can be more
/// than the program's own vector types need. Any thread may call it, as the
/// module's doc comment says.
pub fn getSimdAlignment() usize {
    return c.cpuinfo.SDL_GetSIMDAlignment();
}

/// Whether the processor has AltiVec (PowerPC). Any thread may call it, as
/// the module's doc comment says, and so for each function below.
pub fn hasAltiVec() bool {
    return c.cpuinfo.SDL_HasAltiVec();
}

/// Whether the processor has MMX (x86).
pub fn hasMmx() bool {
    return c.cpuinfo.SDL_HasMMX();
}

/// Whether the processor has SSE (x86).
pub fn hasSse() bool {
    return c.cpuinfo.SDL_HasSSE();
}

/// Whether the processor has SSE2 (x86).
pub fn hasSse2() bool {
    return c.cpuinfo.SDL_HasSSE2();
}

/// Whether the processor has SSE3 (x86).
pub fn hasSse3() bool {
    return c.cpuinfo.SDL_HasSSE3();
}

/// Whether the processor has SSE4.1 (x86).
pub fn hasSse41() bool {
    return c.cpuinfo.SDL_HasSSE41();
}

/// Whether the processor has SSE4.2 (x86).
pub fn hasSse42() bool {
    return c.cpuinfo.SDL_HasSSE42();
}

/// Whether the processor has AVX (x86), and the system saves its registers.
pub fn hasAvx() bool {
    return c.cpuinfo.SDL_HasAVX();
}

/// Whether the processor has AVX2 (x86), and the system saves its registers.
pub fn hasAvx2() bool {
    return c.cpuinfo.SDL_HasAVX2();
}

/// Whether the processor has AVX-512F (x86), and the system saves its
/// registers. It says nothing of AVX-512's other parts.
pub fn hasAvx512F() bool {
    return c.cpuinfo.SDL_HasAVX512F();
}

/// Whether the processor has the SIMD instructions of ARMv6, which are not
/// NEON. Always true on 64-bit ARM.
pub fn hasArmSimd() bool {
    return c.cpuinfo.SDL_HasARMSIMD();
}

/// Whether the processor has NEON (ARM). Always true on 64-bit ARM.
pub fn hasNeon() bool {
    return c.cpuinfo.SDL_HasNEON();
}

/// Whether the processor has LSX (LoongArch).
pub fn hasLsx() bool {
    return c.cpuinfo.SDL_HasLSX();
}

/// Whether the processor has LASX (LoongArch).
pub fn hasLasx() bool {
    return c.cpuinfo.SDL_HasLASX();
}
