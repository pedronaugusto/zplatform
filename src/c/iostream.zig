//! SDL_iostream.h, SDL 3.4.22.
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_IOStatus = CEnum;
pub const SDL_IO_STATUS_READY: SDL_IOStatus = 0;
pub const SDL_IO_STATUS_ERROR: SDL_IOStatus = 1;
pub const SDL_IO_STATUS_EOF: SDL_IOStatus = 2;
pub const SDL_IO_STATUS_NOT_READY: SDL_IOStatus = 3;
pub const SDL_IO_STATUS_READONLY: SDL_IOStatus = 4;
pub const SDL_IO_STATUS_WRITEONLY: SDL_IOStatus = 5;

pub const SDL_IOWhence = CEnum;
pub const SDL_IO_SEEK_SET: SDL_IOWhence = 0;
pub const SDL_IO_SEEK_CUR: SDL_IOWhence = 1;
pub const SDL_IO_SEEK_END: SDL_IOWhence = 2;

pub const SDL_IOStreamInterface = extern struct {
    version: u32,
    size: ?*const fn (userdata: ?*anyopaque) callconv(.c) i64,
    seek: ?*const fn (userdata: ?*anyopaque, offset: i64, whence: SDL_IOWhence) callconv(.c) i64,
    read: ?*const fn (userdata: ?*anyopaque, ptr: ?*anyopaque, size: usize, status: ?*SDL_IOStatus) callconv(.c) usize,
    write: ?*const fn (userdata: ?*anyopaque, ptr: ?*const anyopaque, size: usize, status: ?*SDL_IOStatus) callconv(.c) usize,
    flush: ?*const fn (userdata: ?*anyopaque, status: ?*SDL_IOStatus) callconv(.c) bool,
    close: ?*const fn (userdata: ?*anyopaque) callconv(.c) bool,
};

pub const SDL_IOStream = opaque {};

pub extern fn SDL_IOFromFile(file: ?[*:0]const u8, mode: ?[*:0]const u8) ?*SDL_IOStream;

pub const SDL_PROP_IOSTREAM_WINDOWS_HANDLE_POINTER = "SDL.iostream.windows.handle";
pub const SDL_PROP_IOSTREAM_STDIO_FILE_POINTER = "SDL.iostream.stdio.file";
pub const SDL_PROP_IOSTREAM_FILE_DESCRIPTOR_NUMBER = "SDL.iostream.file_descriptor";
pub const SDL_PROP_IOSTREAM_ANDROID_AASSET_POINTER = "SDL.iostream.android.aasset";

pub extern fn SDL_IOFromMem(mem: ?*anyopaque, size: usize) ?*SDL_IOStream;

pub const SDL_PROP_IOSTREAM_MEMORY_POINTER = "SDL.iostream.memory.base";
pub const SDL_PROP_IOSTREAM_MEMORY_SIZE_NUMBER = "SDL.iostream.memory.size";
pub const SDL_PROP_IOSTREAM_MEMORY_FREE_FUNC_POINTER = "SDL.iostream.memory.free";

pub extern fn SDL_IOFromConstMem(mem: ?*const anyopaque, size: usize) ?*SDL_IOStream;
pub extern fn SDL_IOFromDynamicMem() ?*SDL_IOStream;

pub const SDL_PROP_IOSTREAM_DYNAMIC_MEMORY_POINTER = "SDL.iostream.dynamic.memory";
pub const SDL_PROP_IOSTREAM_DYNAMIC_CHUNKSIZE_NUMBER = "SDL.iostream.dynamic.chunksize";

pub extern fn SDL_OpenIO(iface: ?*const SDL_IOStreamInterface, userdata: ?*anyopaque) ?*SDL_IOStream;
pub extern fn SDL_CloseIO(context: ?*SDL_IOStream) bool;
pub extern fn SDL_GetIOProperties(context: ?*SDL_IOStream) SDL_PropertiesID;
pub extern fn SDL_GetIOStatus(context: ?*SDL_IOStream) SDL_IOStatus;
pub extern fn SDL_GetIOSize(context: ?*SDL_IOStream) i64;
pub extern fn SDL_SeekIO(context: ?*SDL_IOStream, offset: i64, whence: SDL_IOWhence) i64;
pub extern fn SDL_TellIO(context: ?*SDL_IOStream) i64;
pub extern fn SDL_ReadIO(context: ?*SDL_IOStream, ptr: ?*anyopaque, size: usize) usize;
pub extern fn SDL_WriteIO(context: ?*SDL_IOStream, ptr: ?*const anyopaque, size: usize) usize;
pub extern fn SDL_IOprintf(context: ?*SDL_IOStream, fmt: ?[*:0]const u8, ...) usize;
pub extern fn SDL_IOvprintf(context: ?*SDL_IOStream, fmt: ?[*:0]const u8, ap: ?*anyopaque) usize; // C's va_list, as passed
pub extern fn SDL_FlushIO(context: ?*SDL_IOStream) bool;
pub extern fn SDL_LoadFile_IO(src: ?*SDL_IOStream, datasize: ?*usize, closeio: bool) ?*anyopaque;
pub extern fn SDL_LoadFile(file: ?[*:0]const u8, datasize: ?*usize) ?*anyopaque;
pub extern fn SDL_SaveFile_IO(src: ?*SDL_IOStream, data: ?*const anyopaque, datasize: usize, closeio: bool) bool;
pub extern fn SDL_SaveFile(file: ?[*:0]const u8, data: ?*const anyopaque, datasize: usize) bool;

pub extern fn SDL_ReadU8(src: ?*SDL_IOStream, value: ?*u8) bool;
pub extern fn SDL_ReadS8(src: ?*SDL_IOStream, value: ?*i8) bool;
pub extern fn SDL_ReadU16LE(src: ?*SDL_IOStream, value: ?*u16) bool;
pub extern fn SDL_ReadS16LE(src: ?*SDL_IOStream, value: ?*i16) bool;
pub extern fn SDL_ReadU16BE(src: ?*SDL_IOStream, value: ?*u16) bool;
pub extern fn SDL_ReadS16BE(src: ?*SDL_IOStream, value: ?*i16) bool;
pub extern fn SDL_ReadU32LE(src: ?*SDL_IOStream, value: ?*u32) bool;
pub extern fn SDL_ReadS32LE(src: ?*SDL_IOStream, value: ?*i32) bool;
pub extern fn SDL_ReadU32BE(src: ?*SDL_IOStream, value: ?*u32) bool;
pub extern fn SDL_ReadS32BE(src: ?*SDL_IOStream, value: ?*i32) bool;
pub extern fn SDL_ReadU64LE(src: ?*SDL_IOStream, value: ?*u64) bool;
pub extern fn SDL_ReadS64LE(src: ?*SDL_IOStream, value: ?*i64) bool;
pub extern fn SDL_ReadU64BE(src: ?*SDL_IOStream, value: ?*u64) bool;
pub extern fn SDL_ReadS64BE(src: ?*SDL_IOStream, value: ?*i64) bool;

pub extern fn SDL_WriteU8(dst: ?*SDL_IOStream, value: u8) bool;
pub extern fn SDL_WriteS8(dst: ?*SDL_IOStream, value: i8) bool;
pub extern fn SDL_WriteU16LE(dst: ?*SDL_IOStream, value: u16) bool;
pub extern fn SDL_WriteS16LE(dst: ?*SDL_IOStream, value: i16) bool;
pub extern fn SDL_WriteU16BE(dst: ?*SDL_IOStream, value: u16) bool;
pub extern fn SDL_WriteS16BE(dst: ?*SDL_IOStream, value: i16) bool;
pub extern fn SDL_WriteU32LE(dst: ?*SDL_IOStream, value: u32) bool;
pub extern fn SDL_WriteS32LE(dst: ?*SDL_IOStream, value: i32) bool;
pub extern fn SDL_WriteU32BE(dst: ?*SDL_IOStream, value: u32) bool;
pub extern fn SDL_WriteS32BE(dst: ?*SDL_IOStream, value: i32) bool;
pub extern fn SDL_WriteU64LE(dst: ?*SDL_IOStream, value: u64) bool;
pub extern fn SDL_WriteS64LE(dst: ?*SDL_IOStream, value: i64) bool;
pub extern fn SDL_WriteU64BE(dst: ?*SDL_IOStream, value: u64) bool;
pub extern fn SDL_WriteS64BE(dst: ?*SDL_IOStream, value: i64) bool;
