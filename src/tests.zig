//! The test entry: every file with tests, named here so that each runs.

test {
    _ = @import("zplatform.zig");
    _ = @import("error_test.zig");
    _ = @import("ownership_test.zig");
    _ = @import("thread_class_test.zig");
    _ = @import("callback_test.zig");
    _ = @import("memory_test.zig");
    _ = @import("format_test.zig");
    _ = @import("init_test.zig");
    _ = @import("hints_test.zig");
    _ = @import("properties_test.zig");
    _ = @import("log_test.zig");
    _ = @import("version_test.zig");
    _ = @import("assert_test.zig");
    _ = @import("guid_test.zig");
    _ = @import("platform_test.zig");
    _ = @import("timer_test.zig");
    _ = @import("time_test.zig");
    _ = @import("video_test.zig");
    _ = @import("message_box_test.zig");
    _ = @import("mirror_test.zig");
    _ = @import("pixels_test.zig");
    _ = @import("rect_test.zig");
    _ = @import("blend_mode_test.zig");
    _ = @import("surface_test.zig");
    _ = @import("render_test.zig");
    _ = @import("clipboard_test.zig");
    _ = @import("events_test.zig");
    _ = @import("keyboard_test.zig");
    _ = @import("mouse_test.zig");
    _ = @import("touch_test.zig");
    _ = @import("pen_test.zig");
    _ = @import("joystick_test.zig");
    _ = @import("gamepad_test.zig");
    _ = @import("haptic_test.zig");
    _ = @import("sensor_test.zig");
    _ = @import("hid_test.zig");
    _ = @import("audio_test.zig");
    _ = @import("camera_test.zig");
    _ = @import("app_test.zig");
    _ = @import("testing/allocation_test.zig");
    _ = @import("testing/abi_lists.zig");
}
