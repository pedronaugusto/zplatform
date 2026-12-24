//! HID devices through SDL's copy of HIDAPI (`SDL_hidapi.h`): enumerating
//! the human interface devices attached, and reading and writing their
//! reports directly, below the joystick and gamepad layers.
//!
//!     try hid.init();
//!     defer hid.exit() catch {};
//!     const list = hid.enumerate(.any, .any);
//!     defer list.deinit();
//!     var it = list.iterator();
//!     while (it.next()) |info| use(info.vendorId(), info.productId());
//!
//! By default SDL enumerates only game controllers, to keep clear of
//! drivers that hang; `SDL_HINT_HIDAPI_ENUMERATE_ONLY_CONTROLLERS` set to
//! "0" lists every HID device.
//!
//! **References.** SDL counts `init`s, and HIDAPI stays up until as many
//! `exit`s have run. SDL's own HIDAPI joystick driver holds references of
//! its own in the same count, and the count has no lock. Two rules make the
//! count honest, each checked in every build: `exit` without an `init` of
//! the program's own before it stops the program, since it would release
//! the joystick driver's reference; and `enumerate`, `open`, `openPath`
//! and `deviceChangeCount` need an `init` first, since SDL would otherwise
//! take a reference on its own that nothing releases (`SDL_Quit` does not).
//!
//! **Threads.** SDL documents no thread rule for this header; these are
//! read from SDL's source (`ci/ledger.zon`, families `hidapi-global` and
//! `hidapi-device`):
//!
//! - `init`, `exit`, `enumerate`, `open`, `openPath` and
//!   `deviceChangeCount` change process-wide state with no lock, which
//!   SDL's joystick driver also changes from the thread that pumps events:
//!   they belong on the main thread, and check it in safe builds;
//! - a `Device` is one thread's at a time, with no lock: it records the
//!   thread that opened it, and every call on it checks that thread in safe
//!   builds (`thread_class.Owner`). `Device.takeOver` hands it to another
//!   thread, for a blocking read off the main thread;
//! - `DeviceList.deinit` and `bleScan` are safe on any thread.
//!
//! **Wide strings.** HIDAPI's strings (serial numbers, manufacturer and
//! product names) are C's `wchar_t`, `WideChar` here: UTF-32 code units on
//! Linux and macOS, UTF-16 on Windows. They reach Zig as SDL hands them
//! over, `[:0]const WideChar`, with no copy; `wideToUtf8` converts one into
//! a caller's buffer, allocating nothing.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const c = @import("c.zig");
const err = @import("error.zig");
const main_thread = @import("main_thread.zig");
const memory = @import("memory.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const properties = @import("properties.zig");
const span = @import("span.zig");
const target = @import("target.zig");
const thread_class = @import("thread/class.zig");
const usb = @import("usb.zig");

const Error = err.Error;
const Properties = properties.Properties;

/// C's `wchar_t` on the target, as the raw layer declares HIDAPI's
/// strings: `u32` (UTF-32) on Linux and macOS on ARM, `i32` (UTF-32) on
/// x86, and `u16` (UTF-16) on Windows.
pub const WideChar = @typeInfo(@typeInfo(@FieldType(c.hidapi.SDL_hid_device_info, "serial_number")).optional.child).pointer.child;

/// A USB vendor's ID (VID), as HIDAPI's `unsigned short`: `usb.VendorId`,
/// which `joystick` shares. 0 is `any`, which `enumerate` and `open` read
/// as every vendor.
pub const VendorId = usb.VendorId;

/// A product's ID (PID) within its vendor, as HIDAPI's `unsigned short`:
/// `usb.ProductId`, which `joystick` shares. 0 is `any`, which `enumerate`
/// reads as every product.
pub const ProductId = usb.ProductId;

/// The bus a device is attached through, as SDL's `SDL_hid_bus_type`. A
/// later HIDAPI may add buses, so the enum is open.
pub const BusType = enum(c.hidapi.SDL_hid_bus_type) {
    /// The bus is not known.
    unknown = c.hidapi.SDL_HID_API_BUS_UNKNOWN,
    /// USB.
    usb = c.hidapi.SDL_HID_API_BUS_USB,
    /// Bluetooth or Bluetooth LE.
    bluetooth = c.hidapi.SDL_HID_API_BUS_BLUETOOTH,
    /// I²C.
    i2c = c.hidapi.SDL_HID_API_BUS_I2C,
    /// SPI.
    spi = c.hidapi.SDL_HID_API_BUS_SPI,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.hidapi.SDL_hid_bus_type;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_HID_API_BUS_";
};

/// What SDL knows of one HID device, as SDL's `SDL_hid_device_info`, read
/// in place: an entry of `enumerate`'s list, or a device's own
/// (`Device.getDeviceInfo`). It lives as long as what it came from, which
/// its source says.
pub const DeviceInfo = opaque {
    /// SDL's type, which a `*DeviceInfo` is a pointer to.
    pub const Raw = c.hidapi.SDL_hid_device_info;

    /// The entry SDL's pointer stands for.
    pub fn fromRaw(raw: *c.hidapi.SDL_hid_device_info) *DeviceInfo {
        return mirror.cast(*DeviceInfo, raw);
    }

    /// The entry SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.hidapi.SDL_hid_device_info) ?*DeviceInfo {
        return if (raw) |info| fromRaw(info) else null;
    }

    /// SDL's pointer for the entry.
    pub fn toRaw(self: *DeviceInfo) *c.hidapi.SDL_hid_device_info {
        return mirror.cast(*c.hidapi.SDL_hid_device_info, self);
    }

    /// The platform's path to the device, which `openPath` takes, or null
    /// when SDL has none.
    pub fn path(self: *DeviceInfo) ?[:0]const u8 {
        return ownership.borrowed(self.toRaw().path);
    }

    /// The vendor's ID (VID).
    pub fn vendorId(self: *DeviceInfo) VendorId {
        return @fromBackingInt(self.toRaw().vendor_id);
    }

    /// The product's ID (PID).
    pub fn productId(self: *DeviceInfo) ProductId {
        return @fromBackingInt(self.toRaw().product_id);
    }

    /// The serial number, or null when the device reports none.
    pub fn serialNumber(self: *DeviceInfo) ?[:0]const WideChar {
        return wide(self.toRaw().serial_number);
    }

    /// The release number, in binary-coded decimal: 0x0123 is 1.23.
    pub fn releaseNumber(self: *DeviceInfo) u16 {
        return self.toRaw().release_number;
    }

    /// The manufacturer's name, or null when the device reports none.
    pub fn manufacturerString(self: *DeviceInfo) ?[:0]const WideChar {
        return wide(self.toRaw().manufacturer_string);
    }

    /// The product's name, or null when the device reports none.
    pub fn productString(self: *DeviceInfo) ?[:0]const WideChar {
        return wide(self.toRaw().product_string);
    }

    /// The usage page, on Windows, macOS and Linux's hidraw.
    pub fn usagePage(self: *DeviceInfo) u16 {
        return self.toRaw().usage_page;
    }

    /// The usage, on Windows, macOS and Linux's hidraw.
    pub fn usage(self: *DeviceInfo) u16 {
        return self.toRaw().usage;
    }

    /// The USB interface the device is, or -1 when it is no USB device.
    pub fn interfaceNumber(self: *DeviceInfo) c_int {
        return self.toRaw().interface_number;
    }

    /// The USB interface's class, or 0 when it is no USB device.
    pub fn interfaceClass(self: *DeviceInfo) c_int {
        return self.toRaw().interface_class;
    }

    /// The USB interface's subclass, or 0 when it is no USB device.
    pub fn interfaceSubclass(self: *DeviceInfo) c_int {
        return self.toRaw().interface_subclass;
    }

    /// The USB interface's protocol, or 0 when it is no USB device.
    pub fn interfaceProtocol(self: *DeviceInfo) c_int {
        return self.toRaw().interface_protocol;
    }

    /// The bus the device is attached through.
    pub fn busType(self: *DeviceInfo) BusType {
        return @fromBackingInt(self.toRaw().bus_type);
    }

    /// The next entry of `enumerate`'s list, or null after the last; null
    /// for a device's own.
    pub fn next(self: *DeviceInfo) ?*DeviceInfo {
        return .fromRawOptional(self.toRaw().next);
    }
};

/// The devices `enumerate` found: SDL's linked list, which the caller owns.
/// Free it with `deinit`, which calls `SDL_hid_free_enumeration`: SDL
/// allocated each entry and each of its strings, so `SDL_free` on the
/// first entry would free one entry and leak the rest.
pub const DeviceList = struct {
    /// The first entry, or null for none.
    first: ?*DeviceInfo,

    /// The entries in order.
    pub fn iterator(self: DeviceList) Iterator {
        return .{ .entry = self.first };
    }

    /// Frees the list, every entry and its strings. Any thread may call it.
    pub fn deinit(self: DeviceList) void {
        c.hidapi.SDL_hid_free_enumeration(if (self.first) |info| info.toRaw() else null);
    }

    /// A walk over a `DeviceList`.
    pub const Iterator = struct {
        entry: ?*DeviceInfo,

        /// The next entry, or null after the last.
        pub fn next(self: *Iterator) ?*DeviceInfo {
            const entry = self.entry orelse return null;
            self.entry = entry.next();
            return entry;
        }
    };
};

/// The program's own references to HIDAPI: its `init`s less its `exit`s.
/// Every function that reads or writes it belongs on the main thread and
/// checks it, so it needs no lock.
var references: usize = 0;

/// What `init` fails with: SDL's failure, and `error.MainNotReady` before
/// SDL knows its main thread.
pub const InitError = Error || err.MainNotReady;

/// Starts HIDAPI, or counts one more reference when it runs. Each `init`
/// needs its `exit`. Starting it may register hint callbacks and, on Linux,
/// load udev and libusb. Fails when no backend starts: on Linux, where SDL can
/// load neither, as in every program linked statically (musl's). Call it on the
/// main thread.
///
/// It may be called before `zplatform.init`, but until `zplatform.init` or
/// `app.setMainReady` has run it fails with `error.MainNotReady`, on every
/// platform: on Linux SDL starts a thread for libusb here, and would take
/// the caller for its main thread.
pub fn init() InitError!void {
    thread_class.main();
    if (!try main_thread.isRecorded()) return error.MainNotReady;
    if (c.hidapi.SDL_hid_init() < 0) return error.SdlFailed;
    references += 1;
}

/// Releases a reference `init` took; the last one stops HIDAPI and frees
/// its state. SDL releases the reference even when stopping a backend
/// fails, which it then reports. `exit` with no `init` of the program's own
/// still held stops the program, in every build: it would release a
/// reference SDL's joystick driver holds. Call it on the main thread.
pub fn exit() Error!void {
    thread_class.main();
    aegis.assert.invariant(references > 0, "zplatform.hid.exit: no hid.init of the program's own is held; SDL would release its joystick driver's reference");
    references -= 1;
    if (c.hidapi.SDL_hid_exit() != 0) return error.SdlFailed;
}

/// A counter that changes when devices may have been added or removed, so
/// that a program enumerates again only then; 0 where the platform cannot
/// tell. The first call may start a thread or a notification to watch for
/// changes. Needs `init` first. Call it on the main thread.
pub fn deviceChangeCount() u32 {
    thread_class.main();
    requireInit();
    return c.hidapi.SDL_hid_device_change_count();
}

/// The devices attached with vendor `vendor_id` and product `product_id`,
/// either `any` for every one. SDL reports a failure as it reports no
/// devices, so either is an empty list. The caller owns the list: free it
/// with `DeviceList.deinit`. Needs `init` first. Call it on the main
/// thread.
pub fn enumerate(vendor_id: VendorId, product_id: ProductId) DeviceList {
    thread_class.main();
    requireInit();
    return .{ .first = .fromRawOptional(c.hidapi.SDL_hid_enumerate(@backingInt(vendor_id), @backingInt(product_id))) };
}

/// Opens the first device with vendor `vendor_id` and product
/// `product_id`, and the serial number `serial_number` unless it is null.
/// The device is the calling thread's (`Device`); close it with
/// `Device.close`. Needs `init` first. Call it on the main thread.
pub fn open(vendor_id: VendorId, product_id: ProductId, serial_number: ?[:0]const WideChar) Error!Device {
    thread_class.main();
    requireInit();
    const serial = if (serial_number) |s| s.ptr else null;
    return .fromRaw(try err.nonNull(c.hidapi.SDL_hid_open(@backingInt(vendor_id), @backingInt(product_id), serial)));
}

/// Opens the device at `path`, the platform's path from
/// `DeviceInfo.path`. The device is the calling thread's (`Device`); close
/// it with `Device.close`. Needs `init` first. Call it on the main thread.
pub fn openPath(path: [:0]const u8) Error!Device {
    thread_class.main();
    requireInit();
    return .fromRaw(try err.nonNull(c.hidapi.SDL_hid_open_path(path.ptr)));
}

/// Starts or stops scanning for Bluetooth LE controllers, on iOS and tvOS,
/// where they are only found while a scan runs. Elsewhere it does nothing.
/// Any thread may call it.
pub fn bleScan(active: bool) void {
    c.hidapi.SDL_hid_ble_scan(active);
}

/// Stops the program unless the program holds a reference of its own (the
/// file's doc comment).
fn requireInit() void {
    aegis.assert.invariant(references > 0, "zplatform.hid: call hid.init first; SDL would take a reference of its own that nothing releases");
}

/// An open HID device: SDL's `SDL_hid_device` and, in safe builds, the
/// thread that uses it. SDL lets one thread at a time use a device, so
/// every call checks that thread (`thread_class.Owner`).
///
/// A report's first byte is its report ID, or 0 for a device with a single
/// report, which some platforms then leave out of what they send.
pub const Device = struct {
    /// SDL's device.
    handle: *c.hidapi.SDL_hid_device,
    /// The thread that uses it. Zero-sized in ReleaseFast and ReleaseSmall.
    owner: thread_class.Owner,

    /// The device SDL's pointer stands for, as the calling thread's.
    pub fn fromRaw(raw: *c.hidapi.SDL_hid_device) Device {
        return .{ .handle = raw, .owner = .current() };
    }

    /// Makes the device the calling thread's. The thread that had it must
    /// make no call on it after: SDL lets one thread at a time use a device,
    /// and the record moves without checking that the old thread is done.
    pub fn takeOver(self: *Device) void {
        self.owner = .current();
    }

    /// The device's properties: on the libusb backend, its libusb handle
    /// (`SDL_PROP_HIDAPI_LIBUSB_DEVICE_HANDLE_POINTER`), and once
    /// `getDeviceInfo` was called "zplatform.hid.device_info", which is that
    /// call's to set. The group is made on the first call (which allocates)
    /// and destroyed when the device closes. Fails for a device that is not
    /// open.
    pub fn getProperties(self: Device) Error!Properties {
        self.owner.check();
        return @fromBackingInt(try err.nonZero(c.hidapi.SDL_hid_get_properties(self.handle)));
    }

    /// Sends the output report `data`, its report ID first, on the
    /// interrupt endpoint where there is one, else as a control transfer.
    /// Returns the bytes sent.
    pub fn write(self: Device, data: []const u8) Error!usize {
        self.owner.check();
        return count(c.hidapi.SDL_hid_write(self.handle, data.ptr, data.len));
    }

    /// Reads an input report into `buffer`, which a device with numbered
    /// reports fills report ID first, and returns the part read. Waits up
    /// to `timeout`, or with `.none` until a report comes; the part is empty
    /// when none came in time. On iOS, tvOS and visionOS SDL does not wait,
    /// whatever `timeout` is, and the part is empty when no report is there.
    ///
    /// `io` is read for a deadline only. The wait is not a cancellation
    /// point: cancelling the task does not end it. A wait longer than 24.8
    /// days, the most SDL's `int` of milliseconds holds, returns early, as a
    /// timeout; on Android one with `.none` does too.
    pub fn readTimeout(self: Device, io: std.Io, buffer: []u8, timeout: std.Io.Timeout) Error![]u8 {
        self.owner.check();
        return buffer[0..try count(c.hidapi.SDL_hid_read_timeout(self.handle, buffer.ptr, buffer.len, readMs(io, timeout)))];
    }

    /// Reads an input report into `buffer` and returns the part read, as
    /// `readTimeout`: waiting for one, unless `setNonblocking` turned
    /// waiting off, when the part is empty if none is there.
    pub fn read(self: Device, buffer: []u8) Error![]u8 {
        self.owner.check();
        return buffer[0..try count(c.hidapi.SDL_hid_read(self.handle, buffer.ptr, buffer.len))];
    }

    /// Turns waiting in `read` off (`true`) or back on.
    pub fn setNonblocking(self: Device, nonblocking: bool) Error!void {
        self.owner.check();
        if (c.hidapi.SDL_hid_set_nonblocking(self.handle, @intFromBool(nonblocking)) < 0) return error.SdlFailed;
    }

    /// Sends the feature report `data`, its report ID first. Returns the
    /// bytes sent. An empty `data` stops the program, in every build, since
    /// the backends read the ID without looking.
    pub fn sendFeatureReport(self: Device, data: []const u8) Error!usize {
        self.owner.check();
        requireReportId(data);
        return count(c.hidapi.SDL_hid_send_feature_report(self.handle, data.ptr, data.len));
    }

    /// Reads the feature report whose ID the caller put in `buffer[0]` (0
    /// for a device with a single report) into `buffer`, report ID first,
    /// and returns the part read, report ID included. An empty `buffer` stops
    /// the program, in every build, since the backends read the ID and count
    /// the room after it without looking.
    pub fn getFeatureReport(self: Device, buffer: []u8) Error![]u8 {
        self.owner.check();
        requireReportId(buffer);
        if (builtin.target.os.tag != .linux or target.android)
            return buffer[0..try count(c.hidapi.SDL_hid_get_feature_report(self.handle, buffer.ptr, buffer.len))];
        // On Linux SDL moves a report by one byte, past the room it was told of
        // (UPSTREAM.md), so it is given one byte more than that.
        const room = memory.allocator.alloc(u8, buffer.len + 1) catch {
            err.outOfMemory();
            return error.SdlFailed;
        };
        defer memory.allocator.free(room);
        @memcpy(room[0..buffer.len], buffer);
        room[buffer.len] = 0;
        const read_len = @min(try count(c.hidapi.SDL_hid_get_feature_report(self.handle, room.ptr, buffer.len)), buffer.len);
        @memcpy(buffer[0..read_len], room[0..read_len]);
        return buffer[0..read_len];
    }

    /// Reads the input report whose ID the caller put in `buffer[0]`, as
    /// `getFeatureReport` does, over the control endpoint.
    pub fn getInputReport(self: Device, buffer: []u8) Error![]u8 {
        self.owner.check();
        requireReportId(buffer);
        return buffer[0..try count(c.hidapi.SDL_hid_get_input_report(self.handle, buffer.ptr, buffer.len))];
    }

    /// Closes the device and destroys its properties. Fails for a device
    /// that is not open.
    pub fn close(self: Device) Error!void {
        self.owner.check();
        if (c.hidapi.SDL_hid_close(self.handle) < 0) return error.SdlFailed;
    }

    /// The manufacturer's name, written into `buffer` and cut to fit it,
    /// terminator included. An empty `buffer` stops the program, in every
    /// build, since the backends write a terminator.
    pub fn getManufacturerString(self: Device, buffer: []WideChar) Error![:0]const WideChar {
        self.owner.check();
        requireRoom(buffer);
        return terminatedIn(buffer, c.hidapi.SDL_hid_get_manufacturer_string(self.handle, buffer.ptr, buffer.len));
    }

    /// The product's name, written into `buffer` as
    /// `getManufacturerString` writes its string.
    pub fn getProductString(self: Device, buffer: []WideChar) Error![:0]const WideChar {
        self.owner.check();
        requireRoom(buffer);
        return terminatedIn(buffer, c.hidapi.SDL_hid_get_product_string(self.handle, buffer.ptr, buffer.len));
    }

    /// The serial number, written into `buffer` as `getManufacturerString`
    /// writes its string.
    pub fn getSerialNumberString(self: Device, buffer: []WideChar) Error![:0]const WideChar {
        self.owner.check();
        requireRoom(buffer);
        return terminatedIn(buffer, c.hidapi.SDL_hid_get_serial_number_string(self.handle, buffer.ptr, buffer.len));
    }

    /// The device's string `index` (a USB string descriptor), written into
    /// `buffer` as `getManufacturerString` writes its string.
    pub fn getIndexedString(self: Device, index: c_int, buffer: []WideChar) Error![:0]const WideChar {
        self.owner.check();
        requireRoom(buffer);
        return terminatedIn(buffer, c.hidapi.SDL_hid_get_indexed_string(self.handle, index, buffer.ptr, buffer.len));
    }

    /// What SDL knows of the device. It is SDL's copy in the device, made on
    /// the first call (which allocates), the same on each call after it, and
    /// valid until the device closes. `DeviceInfo.next` is null.
    pub fn getDeviceInfo(self: Device) Error!*DeviceInfo {
        self.owner.check();
        // SDL copies the strings again on each call over those it has, which
        // it then never frees, so it is asked once.
        const kept = "zplatform.hid.device_info";
        const group = try self.getProperties();
        if (group.getPointer(kept, null)) |info| return .fromRaw(ownership.structPointer(DeviceInfo.Raw, info));
        const info = try err.nonNull(c.hidapi.SDL_hid_get_device_info(self.handle));
        try group.setPointer(kept, info);
        return .fromRaw(info);
    }

    /// The device's report descriptor, written into `buffer` and cut to fit
    /// it, and the part written. 4,096 bytes hold any descriptor.
    pub fn getReportDescriptor(self: Device, buffer: []u8) Error![]u8 {
        self.owner.check();
        return buffer[0..try count(c.hidapi.SDL_hid_get_report_descriptor(self.handle, buffer.ptr, buffer.len))];
    }
};

/// `timeout` as `SDL_hid_read_timeout` takes it. SDL's Android backend waits
/// only for a number above 0 and takes -1 for no wait
/// (src/hidapi/android/hid.cpp:1235), so there `.none` is the longest wait.
fn readMs(io: std.Io, timeout: std.Io.Timeout) c_int {
    const ms = span.waitMs(io, timeout);
    return if (target.android and ms < 0) std.math.maxInt(c_int) else ms;
}

/// The byte count SDL returned, or a failure for its -1.
fn count(result: c_int) Error!usize {
    return aegis.int.cast(usize, result) catch error.SdlFailed;
}

/// Stops the program for a string buffer with no room for the terminator
/// the backends write.
fn requireRoom(buffer: []WideChar) void {
    aegis.assert.invariant(buffer.len > 0, "zplatform.hid: a string buffer must hold at least its terminator");
}

fn requireReportId(report: []const u8) void {
    aegis.assert.invariant(report.len > 0, "zplatform.hid: a feature or input report must hold at least its report ID");
}

/// The string a backend wrote into `buffer`, up to its terminator, or a
/// failure for SDL's negative result.
fn terminatedIn(buffer: []WideChar, result: c_int) Error![:0]const WideChar {
    if (result < 0) return error.SdlFailed;
    const len = std.mem.findScalar(WideChar, buffer, 0) orelse
        aegis.assert.never("zplatform.hid: SDL wrote a string with no terminator");
    return buffer[0..len :0];
}

/// A wide string SDL keeps, as a slice, or null for SDL's NULL.
fn wide(string: ?[*:0]WideChar) ?[:0]const WideChar {
    return if (string) |s| std.mem.span(s) else null;
}

/// `string` as UTF-8, written into `out` and cut after the last whole UTF-8
/// sequence that fits; the part written. A code unit that is no Unicode
/// scalar value (a lone UTF-16 surrogate, a UTF-32 unit past U+10FFFF)
/// becomes U+FFFD. Allocates nothing.
pub fn wideToUtf8(string: []const WideChar, out: []u8) []u8 {
    var written: usize = 0;
    var index: usize = 0;
    while (index < string.len) {
        const point, const units = decode(string[index..]);
        var sequence: [4]u8 = undefined;
        const len = std.unicode.utf8Encode(point, &sequence) catch
            aegis.assert.never("zplatform.hid: a decoded code point is a scalar value");
        if (written + len > out.len) break;
        @memcpy(out[written..][0..len], sequence[0..len]);
        written += len;
        index += units;
    }
    return out[0..written];
}

/// The code point at the start of `units`, which is not empty, and how many
/// units it takes: U+FFFD for a unit that is no scalar value.
fn decode(units: []const WideChar) struct { u21, usize } {
    return if (WideChar == u16) decodeUtf16(units) else .{ scalarOf(units[0]), 1 };
}

fn decodeUtf16(units: []const u16) struct { u21, usize } {
    const replacement = std.unicode.replacement_character;
    const first = units[0];
    if (std.unicode.utf16IsLowSurrogate(first)) return .{ replacement, 1 };
    if (!std.unicode.utf16IsHighSurrogate(first)) return .{ first, 1 };
    if (units.len < 2 or !std.unicode.utf16IsLowSurrogate(units[1])) return .{ replacement, 1 };
    const point = std.unicode.utf16DecodeSurrogatePair(units[0..2]) catch return .{ replacement, 1 };
    return .{ point, 2 };
}

/// The code point a UTF-32 unit holds, or U+FFFD for one that is no scalar
/// value.
fn scalarOf(unit: WideChar) u21 {
    // safe: wchar_t is a 32-bit UTF-32 unit here, signed on x86; its bits are the code point.
    const bits: u32 = @bitCast(unit);
    const point = std.math.cast(u21, bits) orelse return std.unicode.replacement_character;
    if (point > 0x10FFFF or (point >= 0xD800 and point <= 0xDFFF)) return std.unicode.replacement_character;
    return point;
}
