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
    _ = @import("testing/allocation_test.zig");
}
