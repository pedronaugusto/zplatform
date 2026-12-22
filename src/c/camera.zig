//! SDL_camera.h, SDL 3.4.22.
const SDL_Colorspace = @import("pixels.zig").SDL_Colorspace;
const SDL_PixelFormat = @import("pixels.zig").SDL_PixelFormat;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const SDL_Surface = @import("surface.zig").SDL_Surface;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_CameraID = u32;

pub const SDL_Camera = opaque {};

pub const SDL_CameraSpec = extern struct {
    format: SDL_PixelFormat,
    colorspace: SDL_Colorspace,
    width: c_int,
    height: c_int,
    framerate_numerator: c_int,
    framerate_denominator: c_int,
};

pub const SDL_CameraPosition = CEnum;
pub const SDL_CAMERA_POSITION_UNKNOWN: SDL_CameraPosition = 0;
pub const SDL_CAMERA_POSITION_FRONT_FACING: SDL_CameraPosition = 1;
pub const SDL_CAMERA_POSITION_BACK_FACING: SDL_CameraPosition = 2;

pub const SDL_CameraPermissionState = c_int;
pub const SDL_CAMERA_PERMISSION_STATE_DENIED: SDL_CameraPermissionState = -1;
pub const SDL_CAMERA_PERMISSION_STATE_PENDING: SDL_CameraPermissionState = 0;
pub const SDL_CAMERA_PERMISSION_STATE_APPROVED: SDL_CameraPermissionState = 1;

pub extern fn SDL_GetNumCameraDrivers() c_int;
pub extern fn SDL_GetCameraDriver(index: c_int) ?[*:0]const u8;
pub extern fn SDL_GetCurrentCameraDriver() ?[*:0]const u8;
pub extern fn SDL_GetCameras(count: ?*c_int) ?[*:0]SDL_CameraID;
pub extern fn SDL_GetCameraSupportedFormats(instance_id: SDL_CameraID, count: ?*c_int) ?[*:null]?*SDL_CameraSpec;
pub extern fn SDL_GetCameraName(instance_id: SDL_CameraID) ?[*:0]const u8;
pub extern fn SDL_GetCameraPosition(instance_id: SDL_CameraID) SDL_CameraPosition;
pub extern fn SDL_OpenCamera(instance_id: SDL_CameraID, spec: ?*const SDL_CameraSpec) ?*SDL_Camera;
pub extern fn SDL_GetCameraPermissionState(camera: ?*SDL_Camera) SDL_CameraPermissionState;
pub extern fn SDL_GetCameraID(camera: ?*SDL_Camera) SDL_CameraID;
pub extern fn SDL_GetCameraProperties(camera: ?*SDL_Camera) SDL_PropertiesID;
pub extern fn SDL_GetCameraFormat(camera: ?*SDL_Camera, spec: ?*SDL_CameraSpec) bool;
pub extern fn SDL_AcquireCameraFrame(camera: ?*SDL_Camera, timestampNS: ?*u64) ?*SDL_Surface;
pub extern fn SDL_ReleaseCameraFrame(camera: ?*SDL_Camera, frame: ?*SDL_Surface) void;
pub extern fn SDL_CloseCamera(camera: ?*SDL_Camera) void;
