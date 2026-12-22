//! SDL_hidapi.h, SDL 3.4.22.
const std = @import("std");
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_hid_device = opaque {};

pub const SDL_hid_bus_type = CEnum;
pub const SDL_HID_API_BUS_UNKNOWN: SDL_hid_bus_type = 0x00;
pub const SDL_HID_API_BUS_USB: SDL_hid_bus_type = 0x01;
pub const SDL_HID_API_BUS_BLUETOOTH: SDL_hid_bus_type = 0x02;
pub const SDL_HID_API_BUS_I2C: SDL_hid_bus_type = 0x03;
pub const SDL_HID_API_BUS_SPI: SDL_hid_bus_type = 0x04;

pub const SDL_hid_device_info = extern struct {
    path: ?[*:0]u8,
    vendor_id: c_ushort,
    product_id: c_ushort,
    serial_number: ?[*:0]std.c.wchar_t,
    release_number: c_ushort,
    manufacturer_string: ?[*:0]std.c.wchar_t,
    product_string: ?[*:0]std.c.wchar_t,
    usage_page: c_ushort,
    usage: c_ushort,
    interface_number: c_int,
    interface_class: c_int,
    interface_subclass: c_int,
    interface_protocol: c_int,
    bus_type: SDL_hid_bus_type,
    next: ?*SDL_hid_device_info,
};

pub extern fn SDL_hid_init() c_int;
pub extern fn SDL_hid_exit() c_int;
pub extern fn SDL_hid_device_change_count() u32;
pub extern fn SDL_hid_enumerate(vendor_id: c_ushort, product_id: c_ushort) ?*SDL_hid_device_info;
pub extern fn SDL_hid_free_enumeration(devs: ?*SDL_hid_device_info) void;
pub extern fn SDL_hid_open(vendor_id: c_ushort, product_id: c_ushort, serial_number: ?[*:0]const std.c.wchar_t) ?*SDL_hid_device;
pub extern fn SDL_hid_open_path(path: ?[*:0]const u8) ?*SDL_hid_device;
pub extern fn SDL_hid_get_properties(dev: ?*SDL_hid_device) SDL_PropertiesID;

pub const SDL_PROP_HIDAPI_LIBUSB_DEVICE_HANDLE_POINTER = "SDL.hidapi.libusb.device.handle";

pub extern fn SDL_hid_write(dev: ?*SDL_hid_device, data: ?[*]const u8, length: usize) c_int;
pub extern fn SDL_hid_read_timeout(dev: ?*SDL_hid_device, data: ?[*]u8, length: usize, milliseconds: c_int) c_int;
pub extern fn SDL_hid_read(dev: ?*SDL_hid_device, data: ?[*]u8, length: usize) c_int;
pub extern fn SDL_hid_set_nonblocking(dev: ?*SDL_hid_device, nonblock: c_int) c_int;
pub extern fn SDL_hid_send_feature_report(dev: ?*SDL_hid_device, data: ?[*]const u8, length: usize) c_int;
pub extern fn SDL_hid_get_feature_report(dev: ?*SDL_hid_device, data: ?[*]u8, length: usize) c_int;
pub extern fn SDL_hid_get_input_report(dev: ?*SDL_hid_device, data: ?[*]u8, length: usize) c_int;
pub extern fn SDL_hid_close(dev: ?*SDL_hid_device) c_int;
pub extern fn SDL_hid_get_manufacturer_string(dev: ?*SDL_hid_device, string: ?[*]std.c.wchar_t, maxlen: usize) c_int;
pub extern fn SDL_hid_get_product_string(dev: ?*SDL_hid_device, string: ?[*]std.c.wchar_t, maxlen: usize) c_int;
pub extern fn SDL_hid_get_serial_number_string(dev: ?*SDL_hid_device, string: ?[*]std.c.wchar_t, maxlen: usize) c_int;
pub extern fn SDL_hid_get_indexed_string(dev: ?*SDL_hid_device, string_index: c_int, string: ?[*]std.c.wchar_t, maxlen: usize) c_int;
pub extern fn SDL_hid_get_device_info(dev: ?*SDL_hid_device) ?*SDL_hid_device_info;
pub extern fn SDL_hid_get_report_descriptor(dev: ?*SDL_hid_device, buf: ?[*]u8, buf_size: usize) c_int;
pub extern fn SDL_hid_ble_scan(active: bool) void;
