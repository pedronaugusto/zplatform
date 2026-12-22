//! SDL_dialog.h, SDL 3.4.22.
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const SDL_Window = @import("video.zig").SDL_Window;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_DialogFileFilter = extern struct {
    name: ?[*:0]const u8,
    pattern: ?[*:0]const u8,
};

/// `filelist` is NULL-terminated, and is itself NULL on an error.
pub const SDL_DialogFileCallback = ?*const fn (userdata: ?*anyopaque, filelist: ?[*:null]const ?[*:0]const u8, filter: c_int) callconv(.c) void;

pub extern fn SDL_ShowOpenFileDialog(callback: SDL_DialogFileCallback, userdata: ?*anyopaque, window: ?*SDL_Window, filters: ?[*]const SDL_DialogFileFilter, nfilters: c_int, default_location: ?[*:0]const u8, allow_many: bool) void;
pub extern fn SDL_ShowSaveFileDialog(callback: SDL_DialogFileCallback, userdata: ?*anyopaque, window: ?*SDL_Window, filters: ?[*]const SDL_DialogFileFilter, nfilters: c_int, default_location: ?[*:0]const u8) void;
pub extern fn SDL_ShowOpenFolderDialog(callback: SDL_DialogFileCallback, userdata: ?*anyopaque, window: ?*SDL_Window, default_location: ?[*:0]const u8, allow_many: bool) void;

pub const SDL_FileDialogType = CEnum;
pub const SDL_FILEDIALOG_OPENFILE: SDL_FileDialogType = 0;
pub const SDL_FILEDIALOG_SAVEFILE: SDL_FileDialogType = 1;
pub const SDL_FILEDIALOG_OPENFOLDER: SDL_FileDialogType = 2;

pub extern fn SDL_ShowFileDialogWithProperties(@"type": SDL_FileDialogType, callback: SDL_DialogFileCallback, userdata: ?*anyopaque, props: SDL_PropertiesID) void;

pub const SDL_PROP_FILE_DIALOG_FILTERS_POINTER = "SDL.filedialog.filters";
pub const SDL_PROP_FILE_DIALOG_NFILTERS_NUMBER = "SDL.filedialog.nfilters";
pub const SDL_PROP_FILE_DIALOG_WINDOW_POINTER = "SDL.filedialog.window";
pub const SDL_PROP_FILE_DIALOG_LOCATION_STRING = "SDL.filedialog.location";
pub const SDL_PROP_FILE_DIALOG_MANY_BOOLEAN = "SDL.filedialog.many";
pub const SDL_PROP_FILE_DIALOG_TITLE_STRING = "SDL.filedialog.title";
pub const SDL_PROP_FILE_DIALOG_ACCEPT_STRING = "SDL.filedialog.accept";
pub const SDL_PROP_FILE_DIALOG_CANCEL_STRING = "SDL.filedialog.cancel";
