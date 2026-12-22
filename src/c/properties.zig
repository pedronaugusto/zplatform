//! SDL_properties.h, SDL 3.4.22.

const CEnum = @import("enum.zig").CEnum;

pub const SDL_PropertiesID = u32;

pub const SDL_PropertyType = CEnum;
pub const SDL_PROPERTY_TYPE_INVALID: SDL_PropertyType = 0;
pub const SDL_PROPERTY_TYPE_POINTER: SDL_PropertyType = 1;
pub const SDL_PROPERTY_TYPE_STRING: SDL_PropertyType = 2;
pub const SDL_PROPERTY_TYPE_NUMBER: SDL_PropertyType = 3;
pub const SDL_PROPERTY_TYPE_FLOAT: SDL_PropertyType = 4;
pub const SDL_PROPERTY_TYPE_BOOLEAN: SDL_PropertyType = 5;

pub const SDL_PROP_NAME_STRING = "SDL.name";

pub extern fn SDL_GetGlobalProperties() SDL_PropertiesID;
pub extern fn SDL_CreateProperties() SDL_PropertiesID;
pub extern fn SDL_CopyProperties(src: SDL_PropertiesID, dst: SDL_PropertiesID) bool;
pub extern fn SDL_LockProperties(props: SDL_PropertiesID) bool;
pub extern fn SDL_UnlockProperties(props: SDL_PropertiesID) void;

pub const SDL_CleanupPropertyCallback = ?*const fn (userdata: ?*anyopaque, value: ?*anyopaque) callconv(.c) void;

pub extern fn SDL_SetPointerPropertyWithCleanup(props: SDL_PropertiesID, name: ?[*:0]const u8, value: ?*anyopaque, cleanup: SDL_CleanupPropertyCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_SetPointerProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, value: ?*anyopaque) bool;
pub extern fn SDL_SetStringProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, value: ?[*:0]const u8) bool;
pub extern fn SDL_SetNumberProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, value: i64) bool;
pub extern fn SDL_SetFloatProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, value: f32) bool;
pub extern fn SDL_SetBooleanProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, value: bool) bool;
pub extern fn SDL_HasProperty(props: SDL_PropertiesID, name: ?[*:0]const u8) bool;
pub extern fn SDL_GetPropertyType(props: SDL_PropertiesID, name: ?[*:0]const u8) SDL_PropertyType;
pub extern fn SDL_GetPointerProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, default_value: ?*anyopaque) ?*anyopaque;
pub extern fn SDL_GetStringProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, default_value: ?[*:0]const u8) ?[*:0]const u8;
pub extern fn SDL_GetNumberProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, default_value: i64) i64;
pub extern fn SDL_GetFloatProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, default_value: f32) f32;
pub extern fn SDL_GetBooleanProperty(props: SDL_PropertiesID, name: ?[*:0]const u8, default_value: bool) bool;
pub extern fn SDL_ClearProperty(props: SDL_PropertiesID, name: ?[*:0]const u8) bool;

pub const SDL_EnumeratePropertiesCallback = ?*const fn (userdata: ?*anyopaque, props: SDL_PropertiesID, name: ?[*:0]const u8) callconv(.c) void;

pub extern fn SDL_EnumerateProperties(props: SDL_PropertiesID, callback: SDL_EnumeratePropertiesCallback, userdata: ?*anyopaque) bool;
pub extern fn SDL_DestroyProperties(props: SDL_PropertiesID) void;
