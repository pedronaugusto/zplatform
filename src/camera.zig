//! Cameras (`SDL_camera.h`): the cameras connected, the formats each
//! offers, and the frames an open camera captures, as surfaces.
//!
//! Start cameras with `zplatform.init(.{ .camera = true })`. `getCameras` lists
//! them by `CameraId`; `CameraId.open` opens one, which asks the user's
//! permission on platforms that ask it (`Camera.getPermissionState`, and
//! the `SDL_EVENT_CAMERA_DEVICE_APPROVED` or `_DENIED` event). Once
//! approved, SDL's camera thread captures frames, and the app takes the
//! oldest with `Camera.acquireFrame`, once per frame of its own:
//!
//!     if (try camera.acquireFrame()) |frame| {
//!         defer frame.release();
//!         draw(frame.surface); // valid until release
//!     }
//!
//! **Threads.** Any thread may call any function here; SDL serialises a
//! camera's calls with its own lock. SDL runs one thread per open camera,
//! which captures and converts frames; nothing of the app's runs on it.
//!
//! **Each frame.** Acquiring and releasing a frame allocate nothing on
//! the calling thread. SDL's camera thread allocates on each frame it
//! captures (docs/frame.md).
//!
//! **A camera removed** (unplugged, or its driver failed) is a state an
//! engine recovers from, not a failure. SDL sends
//! `SDL_EVENT_CAMERA_DEVICE_REMOVED` (`error.Recoverable.camera_removed`)
//! for it, and the open `Camera` stays valid until closed: SDL hands out
//! black frames from it in place of captured ones, so its calls go on
//! succeeding. Its `CameraId` fails each call once SDL has dropped the
//! device.
//!
//! SDL has no virtual camera: its dummy driver lists none, so the tests
//! cover only the paths with no camera (docs/testing.md).

const c = @import("c.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const pixels = @import("pixels.zig");
const properties = @import("properties.zig");
const surface = @import("surface.zig");
const timer = @import("timer.zig");

const Error = err.Error;
const Properties = properties.Properties;
const Surface = surface.Surface;

/// A camera's ID, as SDL's `SDL_CameraID`. It names one camera from when
/// SDL finds it until it is gone, and is not reused while the program
/// runs. 0 is no camera. `events.CameraDeviceEvent.which` is one.
pub const CameraId = enum(c.camera.SDL_CameraID) {
    _,

    /// SDL's type, which this one mirrors.
    pub const Raw = c.camera.SDL_CameraID;

    /// The camera's name, as the system reports it. Fails for an ID SDL
    /// does not know, and when cameras are not running.
    ///
    /// The string is SDL's copy for the calling thread, allocated on the
    /// thread's first read of it. It stays valid until the thread exits or
    /// SDL quits on it.
    pub fn getName(self: CameraId) Error![:0]const u8 {
        return ownership.borrowed(c.camera.SDL_GetCameraName(@backingInt(self))) orelse error.SdlFailed;
    }

    /// Where the camera faces on a phone or tablet; `unknown` elsewhere,
    /// and for an ID SDL does not know.
    pub fn getPosition(self: CameraId) Position {
        return @fromBackingInt(c.camera.SDL_GetCameraPosition(@backingInt(self)));
    }

    /// The formats the camera captures in, as its driver reports them,
    /// most preferred first. Empty when the driver does not say; `open`
    /// may still ask for any format, and SDL converts. Free the list with
    /// `deinit`: the specs are in the same allocation. Fails for an ID SDL
    /// does not know.
    pub fn getSupportedFormats(self: CameraId) Error!ownership.Owned([]const *const CameraSpec) {
        var count: c_int = 0;
        const array = try err.nonNull(c.camera.SDL_GetCameraSupportedFormats(@backingInt(self), &count));
        const specs = ownership.pointerSlice(array, count);
        return .adopt(mirror.cast([]const *const CameraSpec, specs));
    }

    /// Opens the camera. `spec` asks for a format, which SDL gives by
    /// converting and scaling the nearest one the camera has; null takes
    /// the camera's preferred one. On platforms that ask the user, the
    /// camera is not usable until they approve (`Camera.getPermissionState`).
    /// Close it with `Camera.close`. Fails for an ID SDL does not know, a
    /// camera open already, and a camera the driver cannot open.
    pub fn open(self: CameraId, spec: ?CameraSpec) Error!*Camera {
        const raw: ?*const c.camera.SDL_CameraSpec = if (spec) |*set| mirror.cast(*const c.camera.SDL_CameraSpec, set) else null;
        return .fromRaw(try err.nonNull(c.camera.SDL_OpenCamera(@backingInt(self), raw)));
    }
};

/// A camera format, as SDL's `SDL_CameraSpec`: the frames' pixel format,
/// colorspace and size, and the frame rate as a fraction.
pub const CameraSpec = extern struct {
    /// The frames' pixel format.
    format: pixels.PixelFormat,
    /// The frames' colorspace.
    colorspace: pixels.Colorspace,
    /// The frames' width, in pixels.
    width: c_int,
    /// The frames' height, in pixels.
    height: c_int,
    /// The frame rate's numerator: frames per second is this over the
    /// denominator.
    framerate_numerator: c_int,
    /// The frame rate's denominator.
    framerate_denominator: c_int,

    /// SDL's type, which this one mirrors field for field.
    pub const Raw = c.camera.SDL_CameraSpec;
};

/// Where a camera faces, as SDL's `SDL_CameraPosition`.
pub const Position = enum(c.camera.SDL_CameraPosition) {
    /// Not known, or not a device's front or back camera.
    unknown = c.camera.SDL_CAMERA_POSITION_UNKNOWN,
    /// The screen's side: toward the user.
    front_facing = c.camera.SDL_CAMERA_POSITION_FRONT_FACING,
    /// The back: away from the user.
    back_facing = c.camera.SDL_CAMERA_POSITION_BACK_FACING,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.camera.SDL_CameraPosition;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_CAMERA_POSITION_";
};

/// Whether the user let the app use a camera, as SDL's
/// `SDL_CameraPermissionState`. SDL sends
/// `SDL_EVENT_CAMERA_DEVICE_APPROVED` or `_DENIED` when they decide.
pub const PermissionState = enum(c.camera.SDL_CameraPermissionState) {
    /// The user refused.
    denied = c.camera.SDL_CAMERA_PERMISSION_STATE_DENIED,
    /// The user has not decided yet.
    pending = c.camera.SDL_CAMERA_PERMISSION_STATE_PENDING,
    /// The user approved; platforms that do not ask approve at once.
    approved = c.camera.SDL_CAMERA_PERMISSION_STATE_APPROVED,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.camera.SDL_CameraPermissionState;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_CAMERA_PERMISSION_STATE_";
};

/// An open camera, as SDL's `SDL_Camera`. Close it with `close`.
///
/// SDL checks a camera pointer only for NULL, so a camera used after
/// `close` is undefined behaviour in SDL, which no build catches.
pub const Camera = opaque {
    /// SDL's type, which a `*Camera` is a pointer to.
    pub const Raw = c.camera.SDL_Camera;

    /// The camera SDL's pointer stands for.
    pub fn fromRaw(raw: *c.camera.SDL_Camera) *Camera {
        return mirror.cast(*Camera, raw);
    }

    /// The camera SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.camera.SDL_Camera) ?*Camera {
        return if (raw) |camera| fromRaw(camera) else null;
    }

    /// SDL's pointer for the camera.
    pub fn toRaw(self: *Camera) *c.camera.SDL_Camera {
        return mirror.cast(*c.camera.SDL_Camera, self);
    }

    /// Whether the user let the app use the camera. Until it is
    /// `approved`, `getFormat` and `acquireFrame` fail.
    pub fn getPermissionState(self: *Camera) PermissionState {
        return @fromBackingInt(c.camera.SDL_GetCameraPermissionState(self.toRaw()));
    }

    /// The ID of the camera that was opened.
    pub fn getId(self: *Camera) CameraId {
        return @fromBackingInt(c.camera.SDL_GetCameraID(self.toRaw()));
    }

    /// The camera's properties; SDL 3.4 sets none. The group is made on
    /// the first call and destroyed with the camera. Fails when SDL cannot
    /// make it.
    pub fn getProperties(self: *Camera) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.camera.SDL_GetCameraProperties(self.toRaw())));
    }

    /// The format of the frames `acquireFrame` gives: the spec `open` asked
    /// for, or the one SDL chose. Fails until the user approved the
    /// camera.
    pub fn getFormat(self: *Camera) Error!CameraSpec {
        var raw: c.camera.SDL_CameraSpec = undefined;
        try err.ok(c.camera.SDL_GetCameraFormat(self.toRaw(), &raw));
        return mirror.cast(*const CameraSpec, &raw).*;
    }

    /// The oldest frame the camera captured that the app has not taken,
    /// or null when there is none yet. Release it with `Frame.release`
    /// soon: SDL captures into a few buffers, and stops when the app holds
    /// them all. Fails until the user approved the camera.
    pub fn acquireFrame(self: *Camera) Error!?Frame {
        var timestamp: u64 = 0;
        // SDL returns NULL both for no frame and for a failure, and sets a
        // message only for the failure.
        err.clearError();
        const raw = c.camera.SDL_AcquireCameraFrame(self.toRaw(), &timestamp) orelse {
            if (err.lastError().len != 0) return error.SdlFailed;
            return null;
        };
        return .{ .camera = self, .surface = .fromRaw(raw), .timestamp = .fromRaw(timestamp) };
    }

    /// Closes the camera, releasing what it holds; frames not released are
    /// released with it. SDL stops its thread for the camera first.
    pub fn close(self: *Camera) void {
        c.camera.SDL_CloseCamera(self.toRaw());
    }
};

/// A frame acquired with `Camera.acquireFrame`, held until `release`.
pub const Frame = struct {
    /// The camera it came from.
    camera: *Camera,
    /// The frame's pixels, in the camera's format (`Camera.getFormat`). It
    /// is SDL's, borrowed until `release`: do not free it, and do not keep
    /// it, its pixels or its properties past `release`, after which SDL
    /// reuses or frees them. Its `SDL_PROP_SURFACE_ROTATION_FLOAT` property
    /// says how far to turn it, in degrees clockwise, to show it upright.
    surface: *Surface,
    /// When the camera captured the frame, on SDL's clock where the
    /// driver reports it, and when SDL received it otherwise.
    timestamp: timer.Ticks,

    /// Gives the frame back to SDL, which ends `surface`.
    pub fn release(self: Frame) void {
        c.camera.SDL_ReleaseCameraFrame(self.camera.toRaw(), self.surface.toRaw());
    }
};

/// The number of camera drivers this build of SDL has.
pub fn getNumDrivers() c_int {
    return c.camera.SDL_GetNumCameraDrivers();
}

/// The name of camera driver `index`, from 0 to `getNumDrivers() - 1`, in
/// the order SDL tries them, or null past the end. A name is a short ASCII
/// word ("coremedia", "v4l2", "dummy") that `SDL_HINT_CAMERA_DRIVER`
/// takes. The string is SDL's, and lives as long as the program.
pub fn getDriver(index: c_int) ?[:0]const u8 {
    return ownership.borrowed(c.camera.SDL_GetCameraDriver(index));
}

/// The name of the camera driver in use, or null when cameras are not
/// started. The string is SDL's, and lives as long as the program.
pub fn getCurrentDriver() ?[:0]const u8 {
    return ownership.borrowed(c.camera.SDL_GetCurrentCameraDriver());
}

/// The cameras connected now. Free the list with `deinit`. Fails when
/// cameras are not running.
pub fn getCameras() Error!ownership.Owned([]const CameraId) {
    var count: c_int = 0;
    const array = try err.nonNull(c.camera.SDL_GetCameras(&count));
    return .adopt(ownership.idSlice(CameraId, array, count));
}
