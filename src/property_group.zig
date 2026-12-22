//! The group of properties behind an options struct. Internal: a function
//! that takes options makes one, writes the options into it, hands it to
//! SDL's `...WithProperties` function and ends it.
//!
//!     const group: PropertyGroup = try .init(options.props);
//!     defer group.deinit();
//!     if (options.width) |width| try group.props.set(.SDL_PROP_..., width);
//!
//! The caller's own properties are copied in first, so an option written
//! after wins over the caller's property of the same name, and one that is
//! left alone does not hide it. The caller's group is only read: SDL writes
//! into the group it is given (the vsync hint, SDL's
//! src/render/SDL_render.c:1092), and a second use of the caller's would
//! inherit that.

const err = @import("error.zig");
const Properties = @import("properties.zig").Properties;

const Error = err.Error;

/// A group that lives for one call.
pub const PropertyGroup = struct {
    /// The group, for `set` and for SDL.
    props: Properties,

    /// A new group with the properties of `given` in it. SDL does not copy
    /// a pointer that has a cleanup (`Properties.setPointerWithCleanup`), so one in
    /// `given` is left out.
    pub fn init(given: ?Properties) Error!PropertyGroup {
        const props = try Properties.create();
        errdefer props.destroy();
        if (given) |from| try from.copy(props);
        return .{ .props = props };
    }

    /// Ends the group. SDL's message stays the one the call before it left:
    /// ending a group that exists sets none.
    pub fn deinit(self: PropertyGroup) void {
        self.props.destroy();
    }
};
