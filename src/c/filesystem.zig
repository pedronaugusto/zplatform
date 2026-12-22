//! SDL_filesystem.h, SDL 3.4.22.
const SDL_Time = @import("stdinc.zig").SDL_Time;
const CEnum = @import("enum.zig").CEnum;

pub extern fn SDL_GetBasePath() ?[*:0]const u8;
pub extern fn SDL_GetPrefPath(org: ?[*:0]const u8, app: ?[*:0]const u8) ?[*:0]u8;

pub const SDL_Folder = CEnum;
pub const SDL_FOLDER_HOME: SDL_Folder = 0;
pub const SDL_FOLDER_DESKTOP: SDL_Folder = 1;
pub const SDL_FOLDER_DOCUMENTS: SDL_Folder = 2;
pub const SDL_FOLDER_DOWNLOADS: SDL_Folder = 3;
pub const SDL_FOLDER_MUSIC: SDL_Folder = 4;
pub const SDL_FOLDER_PICTURES: SDL_Folder = 5;
pub const SDL_FOLDER_PUBLICSHARE: SDL_Folder = 6;
pub const SDL_FOLDER_SAVEDGAMES: SDL_Folder = 7;
pub const SDL_FOLDER_SCREENSHOTS: SDL_Folder = 8;
pub const SDL_FOLDER_TEMPLATES: SDL_Folder = 9;
pub const SDL_FOLDER_VIDEOS: SDL_Folder = 10;
pub const SDL_FOLDER_COUNT: SDL_Folder = 11;

pub extern fn SDL_GetUserFolder(folder: SDL_Folder) ?[*:0]const u8;

pub const SDL_PathType = CEnum;
pub const SDL_PATHTYPE_NONE: SDL_PathType = 0;
pub const SDL_PATHTYPE_FILE: SDL_PathType = 1;
pub const SDL_PATHTYPE_DIRECTORY: SDL_PathType = 2;
pub const SDL_PATHTYPE_OTHER: SDL_PathType = 3;

pub const SDL_PathInfo = extern struct {
    type: SDL_PathType,
    size: u64,
    create_time: SDL_Time,
    modify_time: SDL_Time,
    access_time: SDL_Time,
};

pub const SDL_GlobFlags = u32;
pub const SDL_GLOB_CASEINSENSITIVE: SDL_GlobFlags = 1 << 0;

pub extern fn SDL_CreateDirectory(path: ?[*:0]const u8) bool;

pub const SDL_EnumerationResult = CEnum;
pub const SDL_ENUM_CONTINUE: SDL_EnumerationResult = 0;
pub const SDL_ENUM_SUCCESS: SDL_EnumerationResult = 1;
pub const SDL_ENUM_FAILURE: SDL_EnumerationResult = 2;

pub const SDL_EnumerateDirectoryCallback = ?*const fn (userdata: ?*anyopaque, dirname: ?[*:0]const u8, fname: ?[*:0]const u8) callconv(.c) SDL_EnumerationResult;

pub extern fn SDL_EnumerateDirectory(path: ?[*:0]const u8, callback: SDL_EnumerateDirectoryCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_RemovePath(path: ?[*:0]const u8) bool;
pub extern fn SDL_RenamePath(oldpath: ?[*:0]const u8, newpath: ?[*:0]const u8) bool;
pub extern fn SDL_CopyFile(oldpath: ?[*:0]const u8, newpath: ?[*:0]const u8) bool;
pub extern fn SDL_GetPathInfo(path: ?[*:0]const u8, info: ?*SDL_PathInfo) bool;
pub extern fn SDL_GlobDirectory(path: ?[*:0]const u8, pattern: ?[*:0]const u8, flags: SDL_GlobFlags, count: ?*c_int) ?[*:null]?[*:0]u8;
pub extern fn SDL_GetCurrentDirectory() ?[*:0]u8;
