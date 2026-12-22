const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const err = @import("error.zig");
const hid = @import("hid.zig");
const loadso = @import("loadso.zig");
const headless = @import("testing/headless.zig");
const input_libraries = @import("testing/input_libraries.zig");

const WideChar = hid.WideChar;

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

/// A device no SDL call opened; SDL refuses it without reading through it.
fn invalidDevice() hid.Device {
    // safe: a pointer SDL looks up in its table of live objects and never reads through; no device lives there.
    return .fromRaw(@ptrFromInt(@alignOf(usize)));
}

/// A vendor and product pair that no device attached here has.
const reserved_vendor: hid.VendorId = @fromBackingInt(0x0001);
const reserved_product: hid.ProductId = @fromBackingInt(0x0001);

/// Passes when SDL's message for the last failure contains `needle`.
fn expectMessage(needle: []const u8) !void {
    try expect(std.mem.find(u8, err.lastError(), needle) != null);
}

/// `text`, ASCII, as a wide string.
fn wideOf(comptime text: []const u8) [text.len:0]WideChar {
    var out: [text.len:0]WideChar = undefined;
    for (text, 0..) |byte, i| out[i] = byte;
    return out;
}

test "the bus types are SDL's values" {
    try headless.setUp();
    try expectEqual(c.hidapi.SDL_HID_API_BUS_USB, @backingInt(hid.BusType.usb));
    try expectEqual(c.hidapi.SDL_HID_API_BUS_SPI, @backingInt(hid.BusType.spi));
    try expectEqual(@as(usize, if (builtin.target.os.tag == .windows) 2 else 4), @sizeOf(WideChar));
}

/// Starts HIDAPI. False on a Linux machine that has no library SDL starts it
/// with, once `init` has said so: there is nothing more to test there.
fn start() !bool {
    if (input_libraries.hidBackend(loadso)) {
        try hid.init();
        return true;
    }
    try expectError(error.SdlFailed, hid.init());
    return false;
}

test "HIDAPI starts, enumerates and stops, and each entry reads back" {
    try headless.setUp();
    if (!try start()) return;
    defer hid.exit() catch {};
    _ = hid.deviceChangeCount();

    // By default SDL lists game controllers only, so this may be empty.
    const list = hid.enumerate(.any, .any);
    defer list.deinit();
    var it = list.iterator();
    var seen: usize = 0;
    while (it.next()) |info| : (seen += 1) {
        _ = info.path();
        _ = info.vendorId();
        _ = info.productId();
        _ = info.releaseNumber();
        _ = info.usagePage();
        _ = info.usage();
        _ = info.interfaceNumber();
        _ = info.interfaceClass();
        _ = info.interfaceSubclass();
        _ = info.interfaceProtocol();
        _ = info.busType();
        var text: [256]u8 = undefined;
        if (info.productString()) |name| _ = hid.wideToUtf8(name, &text);
        if (info.manufacturerString()) |name| _ = hid.wideToUtf8(name, &text);
        if (info.serialNumber()) |serial| _ = hid.wideToUtf8(serial, &text);
    }

    // No device here has vendor 1 with product 1, so this list is empty:
    // SDL's NULL, which the list frees as nothing.
    const none = hid.enumerate(reserved_vendor, reserved_product);
    defer none.deinit();
    try expectEqual(@as(?*hid.DeviceInfo, null), none.first);
    var empty = none.iterator();
    try expectEqual(@as(?*hid.DeviceInfo, null), empty.next());
}

test "references nest: each init needs its exit" {
    try headless.setUp();
    if (!try start()) return;
    try hid.init();
    try hid.exit();
    // One reference is still held, so the calls that need one run.
    const list = hid.enumerate(reserved_vendor, reserved_product);
    list.deinit();
    try hid.exit();
}

test "opening a device that is not attached fails" {
    try headless.setUp();
    if (!try start()) return;
    defer hid.exit() catch {};
    try expectError(error.SdlFailed, hid.openPath("zplatform: no such HID device"));
    try expectError(error.SdlFailed, hid.open(reserved_vendor, reserved_product, null));
    const serial = wideOf("0000");
    try expectError(error.SdlFailed, hid.open(reserved_vendor, reserved_product, &serial));
    hid.bleScan(true);
    hid.bleScan(false);
}

test "a device that is not open fails each call" {
    try headless.setUp();
    var device = invalidDevice();
    try expect(device.owner.isCurrent());
    var bytes: [64]u8 = @splat(0);
    var text: [64]WideChar = undefined;
    try expectError(error.SdlFailed, device.getProperties());
    try expectError(error.SdlFailed, device.write(&bytes));
    try expectMessage("Invalid device");
    try expectError(error.SdlFailed, device.read(&bytes));
    try expectError(error.SdlFailed, device.readTimeout(&bytes, .fromRaw(1)));
    try expectError(error.SdlFailed, device.readTimeout(&bytes, null));
    try expectError(error.TooLong, device.readTimeout(&bytes, .fromRaw(std.math.maxInt(u32))));
    try expectError(error.SdlFailed, device.setNonblocking(true));
    try expectError(error.SdlFailed, device.sendFeatureReport(&bytes));
    try expectError(error.SdlFailed, device.getFeatureReport(&bytes));
    try expectError(error.SdlFailed, device.getInputReport(&bytes));
    try expectError(error.SdlFailed, device.getManufacturerString(&text));
    try expectError(error.SdlFailed, device.getProductString(&text));
    try expectError(error.SdlFailed, device.getSerialNumberString(&text));
    try expectError(error.SdlFailed, device.getIndexedString(1, &text));
    try expectError(error.SdlFailed, device.getDeviceInfo());
    try expectError(error.SdlFailed, device.getReportDescriptor(&bytes));
    try expectError(error.SdlFailed, device.close());
    device.takeOver();
    try expect(device.owner.isCurrent());
}

test "a device taken over by another thread is that thread's" {
    try headless.setUp();
    var device = invalidDevice();
    const Worker = struct {
        fn run(moved: *hid.Device, current: *bool) void {
            moved.takeOver();
            current.* = moved.owner.isCurrent();
        }
    };
    var current = false;
    const thread = try std.Thread.spawn(.{}, Worker.run, .{ &device, &current });
    thread.join();
    try expect(current);
    // Off the thread that has it, in a safe build the check would stop a call.
    if (@import("thread/class.zig").enabled) try expect(!device.owner.isCurrent());
}

test "wide strings convert to UTF-8, invalid units as U+FFFD, cut at a whole sequence" {
    try headless.setUp();
    var out: [32]u8 = undefined;
    const ascii = wideOf("Pad 1");
    try expectEqualStrings("Pad 1", hid.wideToUtf8(&ascii, &out));

    // "é", "€" and "😀" (U+1F600), as the target's wchar_t writes them.
    const mixed: []const WideChar = if (WideChar == u16)
        &.{ 0x00E9, 0x20AC, 0xD83D, 0xDE00 }
    else
        &.{ 0x00E9, 0x20AC, 0x1F600 };
    try expectEqualStrings("é€😀", hid.wideToUtf8(mixed, &out));
    // Cut after "é€": the emoji's four bytes do not fit in two.
    try expectEqualStrings("é€", hid.wideToUtf8(mixed, out[0..6]));
    try expectEqualStrings("é", hid.wideToUtf8(mixed, out[0..4]));

    const lone: []const WideChar = &.{ 'a', 0xDC00, 'b' };
    try expectEqualStrings("a\u{FFFD}b", hid.wideToUtf8(lone, &out));
    if (WideChar != u16) {
        const past: []const WideChar = &.{0x110000};
        try expectEqualStrings("\u{FFFD}", hid.wideToUtf8(past, &out));
    }
    try expectEqualStrings("", hid.wideToUtf8(&.{}, &out));
}
