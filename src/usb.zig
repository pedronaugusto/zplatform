//! USB vendor and product IDs, as SDL reports them for joysticks and
//! gamepads and as HIDAPI takes and reports them for HID devices. One pair
//! of types serves both: `joystick` and `hid` re-export them.
//!
//! SDL spells the same 16-bit number two ways: `Uint16` in the joystick and
//! gamepad calls, and HIDAPI's `unsigned short` in `SDL_hidapi.h`. Each type
//! declares the first as its `Raw` and the second in `raw_also`, and the ABI
//! check proves on every target it compiles for that the two are one
//! integer: 16 bits, unsigned, of one alignment (BINDING.md, "API mirrors").

const c = @import("c.zig");

/// A USB vendor's ID (VID). 0 is no vendor: a joystick or gamepad query
/// reports a vendor it does not know as null, and HIDAPI's `enumerate` and
/// `open` read `any` as every vendor.
pub const VendorId = enum(u16) {
    _,

    /// SDL's type, which this one mirrors: the joystick and gamepad calls'
    /// `Uint16`.
    pub const Raw = u16;
    /// HIDAPI's `unsigned short`, the same integer as `Raw` on every
    /// target (the ABI check proves it).
    pub const raw_also = .{@FieldType(c.hidapi.SDL_hid_device_info, "vendor_id")};

    /// Every vendor, where a HIDAPI filter takes one.
    pub const any: VendorId = @fromBackingInt(0);
};

/// A product's USB ID (PID) within its vendor. 0 is no product: a joystick
/// or gamepad query reports a product it does not know as null, and
/// HIDAPI's `enumerate` reads `any` as every product.
pub const ProductId = enum(u16) {
    _,

    /// SDL's type, which this one mirrors: the joystick and gamepad calls'
    /// `Uint16`.
    pub const Raw = u16;
    /// HIDAPI's `unsigned short`, the same integer as `Raw` on every
    /// target (the ABI check proves it).
    pub const raw_also = .{@FieldType(c.hidapi.SDL_hid_device_info, "product_id")};

    /// Every product, where a HIDAPI filter takes one.
    pub const any: ProductId = @fromBackingInt(0);
};
