//! SDL_storage.h, SDL 3.4.22.
const filesystem = @import("filesystem.zig");
const SDL_EnumerateDirectoryCallback = filesystem.SDL_EnumerateDirectoryCallback;
const SDL_GlobFlags = filesystem.SDL_GlobFlags;
const SDL_PathInfo = filesystem.SDL_PathInfo;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;

pub const SDL_StorageInterface = extern struct {
    version: u32,
    close: ?*const fn (userdata: ?*anyopaque) callconv(.c) bool,
    ready: ?*const fn (userdata: ?*anyopaque) callconv(.c) bool,
    enumerate: ?*const fn (userdata: ?*anyopaque, path: ?[*:0]const u8, callback: SDL_EnumerateDirectoryCallback, callback_userdata: ?*anyopaque) callconv(.c) bool,
    info: ?*const fn (userdata: ?*anyopaque, path: ?[*:0]const u8, info: ?*SDL_PathInfo) callconv(.c) bool,
    read_file: ?*const fn (userdata: ?*anyopaque, path: ?[*:0]const u8, destination: ?*anyopaque, length: u64) callconv(.c) bool,
    write_file: ?*const fn (userdata: ?*anyopaque, path: ?[*:0]const u8, source: ?*const anyopaque, length: u64) callconv(.c) bool,
    mkdir: ?*const fn (userdata: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) bool,
    remove: ?*const fn (userdata: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) bool,
    rename: ?*const fn (userdata: ?*anyopaque, oldpath: ?[*:0]const u8, newpath: ?[*:0]const u8) callconv(.c) bool,
    copy: ?*const fn (userdata: ?*anyopaque, oldpath: ?[*:0]const u8, newpath: ?[*:0]const u8) callconv(.c) bool,
    space_remaining: ?*const fn (userdata: ?*anyopaque) callconv(.c) u64,
};

pub const SDL_Storage = opaque {};

pub extern fn SDL_OpenTitleStorage(override: ?[*:0]const u8, props: SDL_PropertiesID) ?*SDL_Storage;
pub extern fn SDL_OpenUserStorage(org: ?[*:0]const u8, app: ?[*:0]const u8, props: SDL_PropertiesID) ?*SDL_Storage;
pub extern fn SDL_OpenFileStorage(path: ?[*:0]const u8) ?*SDL_Storage;
pub extern fn SDL_OpenStorage(iface: ?*const SDL_StorageInterface, userdata: ?*anyopaque) ?*SDL_Storage;
pub extern fn SDL_CloseStorage(storage: ?*SDL_Storage) bool;
pub extern fn SDL_StorageReady(storage: ?*SDL_Storage) bool;
pub extern fn SDL_GetStorageFileSize(storage: ?*SDL_Storage, path: ?[*:0]const u8, length: ?*u64) bool;
pub extern fn SDL_ReadStorageFile(storage: ?*SDL_Storage, path: ?[*:0]const u8, destination: ?*anyopaque, length: u64) bool;
pub extern fn SDL_WriteStorageFile(storage: ?*SDL_Storage, path: ?[*:0]const u8, source: ?*const anyopaque, length: u64) bool;
pub extern fn SDL_CreateStorageDirectory(storage: ?*SDL_Storage, path: ?[*:0]const u8) bool;
pub extern fn SDL_EnumerateStorageDirectory(storage: ?*SDL_Storage, path: ?[*:0]const u8, callback: SDL_EnumerateDirectoryCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_RemoveStoragePath(storage: ?*SDL_Storage, path: ?[*:0]const u8) bool;
pub extern fn SDL_RenameStoragePath(storage: ?*SDL_Storage, oldpath: ?[*:0]const u8, newpath: ?[*:0]const u8) bool;
pub extern fn SDL_CopyStorageFile(storage: ?*SDL_Storage, oldpath: ?[*:0]const u8, newpath: ?[*:0]const u8) bool;
pub extern fn SDL_GetStoragePathInfo(storage: ?*SDL_Storage, path: ?[*:0]const u8, info: ?*SDL_PathInfo) bool;
pub extern fn SDL_GetStorageSpaceRemaining(storage: ?*SDL_Storage) u64;
pub extern fn SDL_GlobStorageDirectory(storage: ?*SDL_Storage, path: ?[*:0]const u8, pattern: ?[*:0]const u8, flags: SDL_GlobFlags, count: ?*c_int) ?[*:null]?[*:0]u8;
