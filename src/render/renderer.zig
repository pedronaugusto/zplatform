//! The renderer and its textures (`SDL_render.h`): the two handles, in one
//! file because each names the other (a texture's renderer, a renderer's
//! textures and target), and the values their methods take.
//!
//! A `*Renderer` and a `*Texture` are the pointers SDL hands out. Creation
//! is in `render` (`createRenderer` and the rest) and on the renderer
//! (`createTexture` and the rest); `destroy` ends each. A renderer's
//! textures end with it, and with the window it draws to; the renderer
//! itself ends only in `destroy`, before the window's end or after it.
//!
//! Every method belongs on the main thread and checks that in safe builds,
//! as SDL tags them, except the queries SDL allows anywhere (each says so)
//! and the GPU render state's, which `gpu_state.zig` describes.

const std = @import("std");
const aegis = @import("aegis");
const c = @import("../c.zig");
const err = @import("../error.zig");
const format = @import("../format.zig");
const gpu = @import("../gpu.zig");
const mirror = @import("../mirror.zig");
const ownership = @import("../ownership.zig");
const pixels = @import("../pixels.zig");
const properties = @import("../properties.zig");
const PropertyGroup = @import("../property_group.zig").PropertyGroup;
const rect = @import("../rect.zig");
const surface = @import("../surface.zig");
const thread_class = @import("../thread/class.zig");
const video = @import("../video.zig");
const blend_mode = @import("../blend_mode.zig");
const bounds = @import("bounds.zig");
const creation = @import("options.zig");
const gpu_state = @import("gpu_state.zig");

const Error = err.Error;
const Properties = properties.Properties;
const PixelFormat = pixels.Format;
const Palette = pixels.Palette;
const Color = pixels.Color;
const FColor = pixels.FColor;
const Rgb = pixels.Rgb;
const Rect = rect.Rect;
const FRect = rect.FRect;
const FPoint = rect.FPoint;
const Surface = surface.Surface;
const ScaleMode = surface.ScaleMode;
const FlipMode = surface.FlipMode;
const BlendMode = blend_mode.BlendMode;
const Window = video.Window;
const Size = video.Size;
const GpuRenderState = gpu_state.GpuRenderState;
const TextureOptions = creation.TextureOptions;
const VSync = creation.VSync;

/// A vertex of `Renderer.renderGeometry`: SDL's `SDL_Vertex`, its position
/// in render coordinates, its color, and its texture coordinate from 0 to
/// 1 across the texture.
pub const Vertex = c.render.SDL_Vertex;

/// How `renderGeometry` reads a texture coordinate outside 0 to 1, as
/// `SDL_TextureAddressMode`.
pub const TextureAddressMode = enum(c.render.SDL_TextureAddressMode) {
    /// `wrap` when a coordinate of the draw lies outside 0 to 1, else
    /// `clamp`.
    auto = c.render.SDL_TEXTURE_ADDRESS_AUTO,
    /// The edge pixel.
    clamp = c.render.SDL_TEXTURE_ADDRESS_CLAMP,
    /// The texture repeated.
    wrap = c.render.SDL_TEXTURE_ADDRESS_WRAP,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.render.SDL_TextureAddressMode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_TEXTURE_ADDRESS_";
    /// SDL's constants with the prefix and no field here. `INVALID` is the
    /// value SDL's getter leaves when it fails, which the wrapper reports
    /// as an error.
    pub const raw_omitted = .{"SDL_TEXTURE_ADDRESS_INVALID"};
};

/// How a renderer fits its logical size to its output, as
/// `SDL_RendererLogicalPresentation`.
pub const LogicalPresentation = enum(c.render.SDL_RendererLogicalPresentation) {
    /// No logical size: render coordinates are output pixels.
    disabled = c.render.SDL_LOGICAL_PRESENTATION_DISABLED,
    /// Stretched to the output, the aspect ratio lost.
    stretch = c.render.SDL_LOGICAL_PRESENTATION_STRETCH,
    /// Scaled to fit, the aspect ratio kept, with bars on two sides.
    letterbox = c.render.SDL_LOGICAL_PRESENTATION_LETTERBOX,
    /// Scaled to fill, the aspect ratio kept, cut on two sides.
    overscan = c.render.SDL_LOGICAL_PRESENTATION_OVERSCAN,
    /// Scaled by the largest whole factor that fits, centered.
    integer_scale = c.render.SDL_LOGICAL_PRESENTATION_INTEGER_SCALE,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.render.SDL_RendererLogicalPresentation;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_LOGICAL_PRESENTATION_";
};

/// A size in floats: a texture's, in pixels.
pub const FSize = struct {
    /// The width.
    w: f32,
    /// The height.
    h: f32,
};

/// A color with no alpha, a float per channel, as a texture's color
/// modulation reads.
pub const FRgb = struct {
    /// Red.
    r: f32,
    /// Green.
    g: f32,
    /// Blue.
    b: f32,
};

/// A scale on each axis.
pub const Scale = struct {
    /// Horizontally.
    x: f32,
    /// Vertically.
    y: f32,
};

/// A renderer's logical size and how it is fitted to the output.
pub const Logical = struct {
    /// The logical width, 0 when `mode` is `disabled`.
    w: c_int,
    /// The logical height, 0 when `mode` is `disabled`.
    h: c_int,
    /// How it is fitted.
    mode: LogicalPresentation,
};

/// How `Renderer.renderTexture9Grid` cuts a texture: four corners, the edges
/// between them and the middle.
pub const NineGrid = struct {
    /// The width of the left corners, in texture pixels.
    left: f32,
    /// The width of the right corners, in texture pixels.
    right: f32,
    /// The height of the top corners, in texture pixels.
    top: f32,
    /// The height of the bottom corners, in texture pixels.
    bottom: f32,
    /// The scale the corners are drawn at. 0 draws them unscaled, as 1 does.
    scale: f32 = 0,
    /// Null stretches the edges and the middle. A value repeats them
    /// instead, each tile drawn at that scale, 1 for unscaled.
    tile_scale: ?f32 = null,
};

/// How `renderGeometry` reads texture coordinates outside 0 to 1, on each
/// axis.
pub const AddressModes = struct {
    /// Across.
    u: TextureAddressMode,
    /// Down.
    v: TextureAddressMode,
};

/// The values of one attribute of `Renderer.renderGeometryRaw`'s vertices,
/// as SDL reads them: vertex `i`'s value is `i * stride` bytes past
/// `first`. `Item` is the value's type: `FPoint` for positions and texture
/// coordinates, `FColor` for colors. Make one with a constructor, which
/// works out the stride and the count from the caller's own types:
///
/// - `fields(Record, records, "name")`: field `name` of each record, for
///   vertices the caller interleaves in a struct of its own (the stride is
///   the record's size);
/// - `items(values)`: an array of the values alone (the stride is the
///   value's size);
/// - `repeated(&value)`: one value for every vertex (the stride is 0).
pub fn Attribute(comptime Item: type) type {
    if (Item != FPoint and Item != FColor) @compileError("a geometry attribute holds FPoint or FColor values, not " ++ @typeName(Item));
    const Scalar = if (Item == FColor) FColor else f32;
    return struct {
        const Self = @This();

        /// The first vertex's value, as SDL's pointer takes it.
        first: [*]const Scalar,
        /// The bytes from one vertex's value to the next, 0 or more.
        stride: c_int,
        /// The vertices the attribute holds values for.
        len: usize,

        /// Field `field` of each of `records`, which must be an `Item`.
        pub fn fields(comptime Record: type, records: []const Record, comptime field: []const u8) Self {
            if (@FieldType(Record, field) != Item) @compileError("field " ++ field ++ " of " ++ @typeName(Record) ++ " is not " ++ @typeName(Item));
            const stride: c_int = comptime aegis.int.cast(c_int, @sizeOf(Record)) catch @compileError(@typeName(Record) ++ " is larger than SDL's stride counts");
            if (records.len == 0) return .{ .first = nothing, .stride = stride, .len = 0 };
            return .{ .first = scalars(&@field(records[0], field)), .stride = stride, .len = records.len };
        }

        /// Each of `values`, one after another.
        pub fn items(values: []const Item) Self {
            if (values.len == 0) return .{ .first = nothing, .stride = @sizeOf(Item), .len = 0 };
            return .{ .first = scalars(&values[0]), .stride = @sizeOf(Item), .len = values.len };
        }

        /// `value` for every vertex.
        pub fn repeated(value: *const Item) Self {
            return .{ .first = scalars(value), .stride = 0, .len = std.math.maxInt(usize) };
        }

        /// A value's first scalar, as many: SDL reads the rest of it, and
        /// the next vertex's, at the stride.
        fn scalars(value: *const Item) [*]const Scalar {
            return if (Item == FColor) value[0..1] else (&value.x)[0..1];
        }

        /// A pointer for no values: SDL wants one even then, and reads
        /// nothing through it.
        const nothing: [*]const Scalar = &none;
        const none: [1]Scalar = if (Item == FColor) .{.{ .r = 0, .g = 0, .b = 0, .a = 0 }} else .{0};
    };
}

/// Positions or texture coordinates of `Renderer.renderGeometryRaw`.
pub const Points = Attribute(FPoint);
/// Colors of `Renderer.renderGeometryRaw`.
pub const Colors = Attribute(FColor);

/// The indices of `Renderer.renderGeometryRaw`, each of 1, 2 or 4 bytes,
/// or none to take the vertices in order.
pub const Indices = union(enum) {
    /// The vertices in order, three to a triangle.
    none,
    /// One byte each.
    u8: []const u8,
    /// Two bytes each.
    u16: []const u16,
    /// Four bytes each. SDL reads them as `int`, so one past `maxInt(c_int)`
    /// is out of range.
    u32: []const u32,
};

/// The largest text `renderDebugTextFormat` draws whole, in bytes.
pub const max_debug_text_len = 1023;

/// A renderer, as SDL's `SDL_Renderer`. It is the pointer SDL hands out,
/// so it costs nothing to pass either way (`toRaw`, `fromRaw`).
pub const Renderer = opaque {
    /// SDL's type, which a `*Renderer` is a pointer to.
    pub const Raw = c.render.SDL_Renderer;

    /// The renderer SDL's pointer stands for.
    pub fn fromRaw(raw: *c.render.SDL_Renderer) *Renderer {
        return mirror.cast(*Renderer, raw);
    }

    /// The renderer SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.render.SDL_Renderer) ?*Renderer {
        return if (raw) |renderer| fromRaw(renderer) else null;
    }

    /// SDL's pointer for the renderer.
    pub fn toRaw(self: *Renderer) *c.render.SDL_Renderer {
        return mirror.cast(*c.render.SDL_Renderer, self);
    }

    /// Destroys the renderer and every texture it made. The pointers are
    /// invalid afterwards. Its GPU render states are not destroyed with it:
    /// each ends before it, by `GpuRenderState.destroy`.
    ///
    /// The end of its window destroys the textures and all the renderer
    /// drew with, but does not free the renderer: every other call on it
    /// fails from then on, and this one still has to come, before SDL's
    /// video quits, which frees the renderers left.
    pub fn destroy(self: *Renderer) void {
        thread_class.main();
        c.render.SDL_DestroyRenderer(self.toRaw());
    }

    /// Whether the renderer has textures of `texture_format` itself, rather
    /// than converting them.
    fn hasTextureFormat(self: *Renderer, texture_format: PixelFormat) Error!bool {
        const props = try self.getProperties();
        const list = props.get(.SDL_PROP_RENDERER_TEXTURE_FORMATS_POINTER, null) orelse return false;
        return std.mem.findScalar(c.pixels.SDL_PixelFormat, ownership.zeroEnded(c.pixels.SDL_PixelFormat, list), @backingInt(texture_format)) != null;
    }

    /// The window the renderer draws to, or null for a renderer of a
    /// surface or of no window. Safe on any thread.
    pub fn getWindow(self: *Renderer) ?*Window {
        return Window.fromRawOptional(c.render.SDL_GetRenderWindow(self.toRaw()));
    }

    /// The renderer's driver name ("software", "metal", "gpu", ...). Safe
    /// on any thread.
    ///
    /// The string is SDL's, and lives as long as the program.
    pub fn getName(self: *Renderer) Error![:0]const u8 {
        return ownership.borrowed(c.render.SDL_GetRendererName(self.toRaw())) orelse error.SdlFailed;
    }

    /// The renderer's properties, which the group's constants name
    /// (`SDL_PROP_RENDERER_*`): its window or surface, its VSync, the
    /// largest texture side, the texture formats, HDR, and each backend's
    /// own objects (the D3D device, the Vulkan instance, the GPU device).
    /// The group is destroyed with the renderer. Safe on any thread.
    pub fn getProperties(self: *Renderer) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.render.SDL_GetRendererProperties(self.toRaw())));
    }

    /// The GPU device of a renderer made over the GPU API, or null for any
    /// other renderer. The device is the renderer's. Safe on any thread.
    pub fn getGpuDevice(self: *Renderer) ?*gpu.Device {
        return mirror.cast(?*gpu.Device, c.render.SDL_GetGPURendererDevice(self.toRaw()));
    }

    /// The size of the renderer's output in pixels: its window's size in
    /// pixels, or its surface's, whatever the render target. The software
    /// renderer is the exception: while a render target is set it gives the
    /// target's size (`SW_GetOutputSize`, `SDL_render_sw.c:86`, reads the
    /// surface it draws to).
    pub fn getOutputSize(self: *Renderer) Error!Size {
        thread_class.main();
        var size: Size = .{ .w = 0, .h = 0 };
        try err.ok(c.render.SDL_GetRenderOutputSize(self.toRaw(), &size.w, &size.h));
        return size;
    }

    /// The size of what the renderer draws to now in pixels: the render
    /// target's, or the output's when there is none.
    pub fn getCurrentOutputSize(self: *Renderer) Error!Size {
        thread_class.main();
        var size: Size = .{ .w = 0, .h = 0 };
        try err.ok(c.render.SDL_GetCurrentRenderOutputSize(self.toRaw(), &size.w, &size.h));
        return size;
    }

    //=========================================================================
    // Textures
    //=========================================================================

    /// A texture, its pixels undefined until written:
    ///
    ///     const texture = try renderer.createTexture(.{ .format = .argb8888, .access = .streaming, .width = 64, .height = 64 });
    ///
    /// Destroy it with `Texture.destroy`, or let the renderer's end destroy
    /// it. SDL reads `options` during the call only. Fails for a size below
    /// 1 or past the renderer's largest
    /// (`SDL_PROP_RENDERER_MAX_TEXTURE_SIZE_NUMBER`), and for a format the
    /// renderer cannot convert from.
    pub fn createTexture(self: *Renderer, options: TextureOptions) Error!*Texture {
        thread_class.main();
        const group: PropertyGroup = try .init(options.props);
        defer group.deinit();
        try creation.writeTexture(group.props, options);
        return Texture.fromRaw(try err.nonNull(c.render.SDL_CreateTextureWithProperties(self.toRaw(), @backingInt(group.props))));
    }

    /// A static texture with a copy of `source`'s pixels, in the renderer's
    /// format closest to the surface's, alpha kept, and the surface's color
    /// and alpha modulation, blend mode and palette. `source` stays the
    /// caller's. Destroy the texture as `createTexture` says.
    pub fn createTextureFromSurface(self: *Renderer, source: *Surface) Error!*Texture {
        thread_class.main();
        return Texture.fromRaw(try err.nonNull(c.render.SDL_CreateTextureFromSurface(self.toRaw(), source.toRaw())));
    }

    /// Draws into `target`, a texture created with `.target` access, or into
    /// the output again for null. The viewport, clip rectangle, scale and
    /// logical presentation belong to each target, and come back with it.
    pub fn setTarget(self: *Renderer, target: ?*Texture) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderTarget(self.toRaw(), if (target) |t| t.toRaw() else null));
    }

    /// The texture the renderer draws into, or null for its output.
    pub fn getTarget(self: *Renderer) ?*Texture {
        thread_class.main();
        return Texture.fromRawOptional(c.render.SDL_GetRenderTarget(self.toRaw()));
    }

    //=========================================================================
    // Coordinates: logical presentation, viewport, clip, scale
    //=========================================================================

    /// Draws at a logical size of `w` by `h`, fitted to the output as
    /// `mode` says, whatever the output's size; `disabled` (and a size of
    /// 0) turns it off. It applies to the current target, and SDL scales
    /// the drawing as each frame is presented.
    pub fn setLogicalPresentation(self: *Renderer, w: c_int, h: c_int, mode: LogicalPresentation) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderLogicalPresentation(self.toRaw(), w, h, @backingInt(mode)));
    }

    /// The logical size and how it is fitted, as `setLogicalPresentation`
    /// set them.
    pub fn getLogicalPresentation(self: *Renderer) Error!Logical {
        thread_class.main();
        var logical: Logical = .{ .w = 0, .h = 0, .mode = .disabled };
        var mode: c.render.SDL_RendererLogicalPresentation = c.render.SDL_LOGICAL_PRESENTATION_DISABLED;
        try err.ok(c.render.SDL_GetRenderLogicalPresentation(self.toRaw(), &logical.w, &logical.h, &mode));
        logical.mode = std.enums.fromInt(LogicalPresentation, mode) orelse return error.SdlFailed;
        return logical;
    }

    /// Where the logical size lands in the output, in output pixels: the
    /// whole output when there is no logical size.
    pub fn getLogicalPresentationRect(self: *Renderer) Error!FRect {
        thread_class.main();
        var area: FRect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        try err.ok(c.render.SDL_GetRenderLogicalPresentationRect(self.toRaw(), &area));
        return area;
    }

    /// `point` in window coordinates as render coordinates: through the
    /// window's pixel density, the logical presentation, the viewport and
    /// the scale. For pointer positions, which events report in window
    /// coordinates.
    pub fn coordinatesFromWindow(self: *Renderer, point: FPoint) Error!FPoint {
        thread_class.main();
        var out: FPoint = .{ .x = 0, .y = 0 };
        try err.ok(c.render.SDL_RenderCoordinatesFromWindow(self.toRaw(), point.x, point.y, &out.x, &out.y));
        return out;
    }

    /// `point` in render coordinates as window coordinates, the way back
    /// of `coordinatesFromWindow`.
    pub fn coordinatesToWindow(self: *Renderer, point: FPoint) Error!FPoint {
        thread_class.main();
        var out: FPoint = .{ .x = 0, .y = 0 };
        try err.ok(c.render.SDL_RenderCoordinatesToWindow(self.toRaw(), point.x, point.y, &out.x, &out.y));
        return out;
    }

    /// Rewrites the positions and motions of a pointer event (mouse, touch,
    /// pen, drop) in place from window to render coordinates, as
    /// `coordinatesFromWindow` does; other events are left as they are.
    /// A touch event's normalized position becomes render coordinates too.
    ///
    /// `event` is a pointer to SDL's event, `*c.events.SDL_Event`, or to an
    /// API type that declares it as `Raw` (the events API's event), which
    /// `mirror.cast` checks at compile time.
    pub fn convertEventToCoordinates(self: *Renderer, event: anytype) Error!void {
        thread_class.main();
        const raw: *c.events.SDL_Event = if (@TypeOf(event) == *c.events.SDL_Event) event else mirror.cast(*c.events.SDL_Event, event);
        return err.ok(c.render.SDL_ConvertEventToRenderCoordinates(self.toRaw(), raw));
    }

    /// Draws into `area` of the current target, in render coordinates, or
    /// the whole target for null: coordinates then start at its corner.
    pub fn setViewport(self: *Renderer, area: ?Rect) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderViewport(self.toRaw(), if (area) |*a| a else null));
    }

    /// The viewport: the whole target unless `setViewport` set a part.
    pub fn getViewport(self: *Renderer) Error!Rect {
        thread_class.main();
        var area: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        try err.ok(c.render.SDL_GetRenderViewport(self.toRaw(), &area));
        return area;
    }

    /// Whether `setViewport` set a part of the target as the viewport.
    pub fn viewportSet(self: *Renderer) bool {
        thread_class.main();
        return c.render.SDL_RenderViewportSet(self.toRaw());
    }

    /// The part of the output, in render coordinates, that no notch,
    /// rounded corner or system bar covers: the whole output where nothing
    /// does.
    pub fn getSafeArea(self: *Renderer) Error!Rect {
        thread_class.main();
        var area: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        try err.ok(c.render.SDL_GetRenderSafeArea(self.toRaw(), &area));
        return area;
    }

    /// Limits drawing to `area` of the viewport, in render coordinates, or
    /// lifts the limit for null.
    pub fn setClipRect(self: *Renderer, area: ?Rect) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderClipRect(self.toRaw(), if (area) |*a| a else null));
    }

    /// The clip rectangle, or an empty one when none is set.
    pub fn getClipRect(self: *Renderer) Error!Rect {
        thread_class.main();
        var area: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        try err.ok(c.render.SDL_GetRenderClipRect(self.toRaw(), &area));
        return area;
    }

    /// Whether a clip rectangle is set.
    pub fn clipEnabled(self: *Renderer) bool {
        thread_class.main();
        return c.render.SDL_RenderClipEnabled(self.toRaw());
    }

    /// Scales every drawing by `x` and `y`, on top of the logical
    /// presentation. Coordinates stay unscaled: a point at 10, 10 with a
    /// scale of 2 lands at pixel 20, 20.
    pub fn setScale(self: *Renderer, x: f32, y: f32) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderScale(self.toRaw(), x, y));
    }

    /// The scale `setScale` set, 1 on each axis unless changed.
    pub fn getScale(self: *Renderer) Error!Scale {
        thread_class.main();
        var scale: Scale = .{ .x = 0, .y = 0 };
        try err.ok(c.render.SDL_GetRenderScale(self.toRaw(), &scale.x, &scale.y));
        return scale;
    }

    //=========================================================================
    // Drawing state
    //=========================================================================

    /// Sets the color `clear` and the shapes draw with.
    pub fn setDrawColor(self: *Renderer, color: Color) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderDrawColor(self.toRaw(), color.r, color.g, color.b, color.a));
    }

    /// Sets the draw color in floats, which keep values past 1 for an HDR
    /// output, before the color scale.
    pub fn setDrawColorFloat(self: *Renderer, color: FColor) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderDrawColorFloat(self.toRaw(), color.r, color.g, color.b, color.a));
    }

    /// The draw color, each channel as 8 bits.
    pub fn getDrawColor(self: *Renderer) Error!Color {
        thread_class.main();
        var color: Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
        try err.ok(c.render.SDL_GetRenderDrawColor(self.toRaw(), &color.r, &color.g, &color.b, &color.a));
        return color;
    }

    /// The draw color in floats.
    pub fn getDrawColorFloat(self: *Renderer) Error!FColor {
        thread_class.main();
        var color: FColor = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
        try err.ok(c.render.SDL_GetRenderDrawColorFloat(self.toRaw(), &color.r, &color.g, &color.b, &color.a));
        return color;
    }

    /// Multiplies every color drawn, textures' included, by `scale`: for
    /// HDR, where 1 is the SDR white point.
    pub fn setColorScale(self: *Renderer, scale: f32) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderColorScale(self.toRaw(), scale));
    }

    /// The color scale, 1 unless `setColorScale` changed it.
    pub fn getColorScale(self: *Renderer) Error!f32 {
        thread_class.main();
        var scale: f32 = 0;
        try err.ok(c.render.SDL_GetRenderColorScale(self.toRaw(), &scale));
        return scale;
    }

    /// Sets how the points, lines and rectangles combine with the target.
    /// `clear` never blends.
    pub fn setDrawBlendMode(self: *Renderer, mode: BlendMode) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderDrawBlendMode(self.toRaw(), @backingInt(mode)));
    }

    /// How the shapes combine with the target, `none` unless changed.
    pub fn getDrawBlendMode(self: *Renderer) Error!BlendMode {
        thread_class.main();
        var mode: c.blendmode.SDL_BlendMode = c.blendmode.SDL_BLENDMODE_INVALID;
        try err.ok(c.render.SDL_GetRenderDrawBlendMode(self.toRaw(), &mode));
        return @fromBackingInt(mode);
    }

    /// Sets how `renderGeometry` reads texture coordinates outside 0 to 1,
    /// on each axis. The other texture draws always clamp.
    pub fn setTextureAddressMode(self: *Renderer, modes: AddressModes) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderTextureAddressMode(self.toRaw(), @backingInt(modes.u), @backingInt(modes.v)));
    }

    /// How `renderGeometry` reads texture coordinates outside 0 to 1,
    /// `auto` on each axis unless changed.
    pub fn getTextureAddressMode(self: *Renderer) Error!AddressModes {
        thread_class.main();
        var u: c.render.SDL_TextureAddressMode = c.render.SDL_TEXTURE_ADDRESS_INVALID;
        var v: c.render.SDL_TextureAddressMode = c.render.SDL_TEXTURE_ADDRESS_INVALID;
        try err.ok(c.render.SDL_GetRenderTextureAddressMode(self.toRaw(), &u, &v));
        return .{
            .u = std.enums.fromInt(TextureAddressMode, u) orelse return error.SdlFailed,
            .v = std.enums.fromInt(TextureAddressMode, v) orelse return error.SdlFailed,
        };
    }

    /// Sets the scale mode of the textures the renderer creates from now
    /// on. Textures created before keep theirs.
    pub fn setDefaultTextureScaleMode(self: *Renderer, mode: ScaleMode) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetDefaultTextureScaleMode(self.toRaw(), @backingInt(mode)));
    }

    /// The scale mode of new textures, `linear` unless changed.
    pub fn getDefaultTextureScaleMode(self: *Renderer) Error!ScaleMode {
        thread_class.main();
        var mode: c.surface.SDL_ScaleMode = c.surface.SDL_SCALEMODE_INVALID;
        try err.ok(c.render.SDL_GetDefaultTextureScaleMode(self.toRaw(), &mode));
        return std.enums.fromInt(ScaleMode, mode) orelse error.SdlFailed;
    }

    /// Sets how `present` waits for the display. Fails for a mode the
    /// renderer cannot do; a renderer of a surface does only `disabled`.
    pub fn setVSync(self: *Renderer, vsync: VSync) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetRenderVSync(self.toRaw(), @backingInt(vsync)));
    }

    /// How `present` waits for the display.
    pub fn getVSync(self: *Renderer) Error!VSync {
        thread_class.main();
        var vsync: c_int = 0;
        try err.ok(c.render.SDL_GetRenderVSync(self.toRaw(), &vsync));
        return @fromBackingInt(vsync);
    }

    //=========================================================================
    // Drawing
    //=========================================================================

    /// Fills the whole target with the draw color, ignoring the viewport
    /// and clip rectangle and with no blending.
    pub fn clear(self: *Renderer) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderClear(self.toRaw()));
    }

    /// Draws a point at `x`, `y` in the draw color.
    pub fn renderPoint(self: *Renderer, x: f32, y: f32) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderPoint(self.toRaw(), x, y));
    }

    /// Draws `points` in the draw color. Fails with `error.TooLong` for
    /// more points than SDL's `int` counts.
    pub fn renderPoints(self: *Renderer, points: []const FPoint) (Error || err.TooLong)!void {
        thread_class.main();
        const count = aegis.int.cast(c_int, points.len) catch return error.TooLong;
        return err.ok(c.render.SDL_RenderPoints(self.toRaw(), points.ptr, count));
    }

    /// Draws a line from `x1`, `y1` to `x2`, `y2`, both ends included, in
    /// the draw color.
    pub fn renderLine(self: *Renderer, x1: f32, y1: f32, x2: f32, y2: f32) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderLine(self.toRaw(), x1, y1, x2, y2));
    }

    /// Draws connected lines through `points`, in the draw color. Fails
    /// with `error.TooLong` for more points than SDL's `int` counts.
    pub fn renderLines(self: *Renderer, points: []const FPoint) (Error || err.TooLong)!void {
        thread_class.main();
        const count = aegis.int.cast(c_int, points.len) catch return error.TooLong;
        return err.ok(c.render.SDL_RenderLines(self.toRaw(), points.ptr, count));
    }

    /// Draws the outline of `area`, or of the whole target for null, in the
    /// draw color.
    pub fn renderRect(self: *Renderer, area: ?FRect) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderRect(self.toRaw(), if (area) |*a| a else null));
    }

    /// Draws the outlines of `areas` in the draw color. Fails with
    /// `error.TooLong` for more rectangles than SDL's `int` counts.
    pub fn renderRects(self: *Renderer, areas: []const FRect) (Error || err.TooLong)!void {
        thread_class.main();
        const count = aegis.int.cast(c_int, areas.len) catch return error.TooLong;
        return err.ok(c.render.SDL_RenderRects(self.toRaw(), areas.ptr, count));
    }

    /// Fills `area`, or the whole target for null, with the draw color,
    /// blending by the draw blend mode.
    pub fn renderFillRect(self: *Renderer, area: ?FRect) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderFillRect(self.toRaw(), if (area) |*a| a else null));
    }

    /// Fills each of `areas` with the draw color, as `renderFillRect` does.
    ///
    /// SDL scales the rectangles into a buffer of its own first, on the
    /// stack for up to 7 of them and from its allocator for 8 or more
    /// (`SDL_small_alloc`, `SDL_render.c:3997` with `SDL_internal.h:54`):
    /// a batch of 8 or more allocates and frees once per call, every frame.
    /// The renderers that draw fills as triangles (Metal, Vulkan, Direct3D,
    /// OpenGL, GPU) allocate again from 4 rectangles a call, for the
    /// triangles' vertices and indices (`SDL_render.c:654`). Many
    /// rectangles a frame are cheaper as one `renderGeometry` call. Fails
    /// with `error.TooLong` for more rectangles than SDL's `int` counts.
    pub fn renderFillRects(self: *Renderer, areas: []const FRect) (Error || err.TooLong)!void {
        thread_class.main();
        const count = aegis.int.cast(c_int, areas.len) catch return error.TooLong;
        return err.ok(c.render.SDL_RenderFillRects(self.toRaw(), areas.ptr, count));
    }

    /// Copies `src` of `texture` (all of it for null) to fill `dst` of the
    /// target (all of it for null), by the texture's scale mode, color and
    /// alpha modulation and blend mode. `texture` must be this renderer's.
    pub fn renderTexture(self: *Renderer, texture: *Texture, src: ?FRect, dst: ?FRect) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderTexture(self.toRaw(), texture.toRaw(), if (src) |*s| s else null, if (dst) |*d| d else null));
    }

    /// Copies as `renderTexture` does, turned `angle` degrees clockwise
    /// about `center` of `dst` (its middle for null) and mirrored by
    /// `flip`.
    pub fn renderTextureRotated(self: *Renderer, texture: *Texture, src: ?FRect, dst: ?FRect, angle: f64, center: ?FPoint, flip: FlipMode) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderTextureRotated(
            self.toRaw(),
            texture.toRaw(),
            if (src) |*s| s else null,
            if (dst) |*d| d else null,
            angle,
            if (center) |*p| p else null,
            @backingInt(flip),
        ));
    }

    /// Copies `src` of `texture` (all of it for null) to the parallelogram
    /// whose top left corner lands at `origin`, top right at `right` and
    /// bottom left at `down`, each the target's own corner for null: any
    /// affine transform.
    pub fn renderTextureAffine(self: *Renderer, texture: *Texture, src: ?FRect, origin: ?FPoint, right: ?FPoint, down: ?FPoint) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderTextureAffine(
            self.toRaw(),
            texture.toRaw(),
            if (src) |*s| s else null,
            if (origin) |*p| p else null,
            if (right) |*p| p else null,
            if (down) |*p| p else null,
        ));
    }

    /// Repeats `src` of `texture` (all of it for null), each tile scaled by
    /// `scale`, across `dst` of the target (all of it for null), cutting
    /// the last row and column.
    pub fn renderTextureTiled(self: *Renderer, texture: *Texture, src: ?FRect, scale: f32, dst: ?FRect) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderTextureTiled(self.toRaw(), texture.toRaw(), if (src) |*s| s else null, scale, if (dst) |*d| d else null));
    }

    /// Draws `src` of `texture` (all of it for null) into `dst` (the whole
    /// target for null) as the nine-grid `grid` cuts it: the corners keep
    /// their shape, the edges fill their length and the middle both ways.
    /// Fails for a `tile_scale` of 0 or less.
    pub fn renderTexture9Grid(self: *Renderer, texture: *Texture, src: ?FRect, dst: ?FRect, grid: NineGrid) Error!void {
        thread_class.main();
        const from: ?*const FRect = if (src) |*s| s else null;
        const to: ?*const FRect = if (dst) |*d| d else null;
        const tile_scale = grid.tile_scale orelse
            return err.ok(c.render.SDL_RenderTexture9Grid(self.toRaw(), texture.toRaw(), from, grid.left, grid.right, grid.top, grid.bottom, grid.scale, to));
        return err.ok(c.render.SDL_RenderTexture9GridTiled(self.toRaw(), texture.toRaw(), from, grid.left, grid.right, grid.top, grid.bottom, grid.scale, to, tile_scale));
    }

    /// Draws triangles: `vertices` three at a time, or the three vertices
    /// each three of `indices` name. Each vertex's color multiplies the
    /// texture's (white with no texture), interpolated across the
    /// triangle; texture coordinates read as `setTextureAddressMode` says.
    /// Fails for a vertex or index count that is not a multiple of 3 and
    /// for an index past the vertices, which SDL checks before reading
    /// them, and with `error.TooLong` for more than SDL's `int` counts.
    pub fn renderGeometry(self: *Renderer, texture: ?*Texture, vertices: []const Vertex, indices: ?[]const c_int) (Error || err.TooLong)!void {
        thread_class.main();
        const vertex_count = aegis.int.cast(c_int, vertices.len) catch return error.TooLong;
        const list = indices orelse &.{};
        const index_count = aegis.int.cast(c_int, list.len) catch return error.TooLong;
        return err.ok(c.render.SDL_RenderGeometry(
            self.toRaw(),
            if (texture) |t| t.toRaw() else null,
            vertices.ptr,
            vertex_count,
            if (indices != null) list.ptr else null,
            index_count,
        ));
    }

    /// Draws triangles as `renderGeometry` does, from attributes in the
    /// caller's own layout: positions, colors and, with a texture, texture
    /// coordinates, each read at its own stride in bytes (`Attribute` says
    /// how), for `vertex_count` vertices. SDL reads each vertex's values
    /// once and copies them into its own buffer.
    ///
    /// Each attribute must hold `vertex_count` values, which its
    /// constructor records, and `uv` is required with a texture, or the
    /// program stops, in every build (SDL would read past them). Fails as
    /// `renderGeometry` does.
    pub fn renderGeometryRaw(self: *Renderer, texture: ?*Texture, xy: Points, color: Colors, uv: ?Points, vertex_count: usize, indices: Indices) (Error || err.TooLong)!void {
        thread_class.main();
        const count = aegis.int.cast(c_int, vertex_count) catch return error.TooLong;
        expectAttribute(xy.stride, xy.len, vertex_count);
        expectAttribute(color.stride, color.len, vertex_count);
        if (uv) |a| expectAttribute(a.stride, a.len, vertex_count);
        aegis.assert.invariant(texture == null or uv != null, "zplatform.render: renderGeometryRaw with a texture takes texture coordinates (uv)");
        const index_ptr: ?*const anyopaque, const index_len: usize, const index_size: c_int = switch (indices) {
            .none => .{ null, 0, 0 },
            .u8 => |list| .{ list.ptr, list.len, 1 },
            .u16 => |list| .{ list.ptr, list.len, 2 },
            .u32 => |list| .{ list.ptr, list.len, 4 },
        };
        const index_count = aegis.int.cast(c_int, index_len) catch return error.TooLong;
        return err.ok(c.render.SDL_RenderGeometryRaw(
            self.toRaw(),
            if (texture) |t| t.toRaw() else null,
            xy.first,
            xy.stride,
            color.first,
            color.stride,
            if (uv) |a| a.first else null,
            if (uv) |a| a.stride else 0,
            count,
            index_ptr,
            index_count,
            index_size,
        ));
    }

    /// Draws `text` at `x`, `y` in SDL's 8 by 8 pixel debug font
    /// (`render.debug_text_font_character_size`), in the draw color, one
    /// glyph per UTF-8 code point: ASCII and Latin-1 have glyphs, the rest
    /// show as a box. It is meant for debugging, not for an app's text.
    /// The first call creates the font's texture, which allocates once.
    pub fn renderDebugText(self: *Renderer, x: f32, y: f32, text: [:0]const u8) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderDebugText(self.toRaw(), x, y, text));
    }

    /// Draws `args` formatted by `fmt`, as `std.fmt` does, as
    /// `renderDebugText` draws text. Zig formats it into a buffer of
    /// `max_debug_text_len + 1` bytes on the stack, and a longer text is
    /// cut short as `log`'s messages are; SDL takes it as one `%s`, which it
    /// draws without copying or allocating.
    pub fn renderDebugTextFormat(self: *Renderer, x: f32, y: f32, comptime fmt: []const u8, args: anytype) Error!void {
        thread_class.main();
        var buffer: [max_debug_text_len + 1]u8 = undefined;
        return err.ok(c.render.SDL_RenderDebugTextFormat(self.toRaw(), x, y, "%s", format.bounded(&buffer, fmt, args).ptr));
    }

    /// The pixels of `area` of the current target (all of the viewport for
    /// null), cut to the viewport, as a new surface in the target's format.
    /// The caller owns it: free it with `Surface.destroy`. It is slow: it
    /// flushes the queued drawing and waits for the GPU. On the output, read
    /// before `present`, whose back buffer is undefined after.
    pub fn readPixels(self: *Renderer, area: ?Rect) Error!*Surface {
        thread_class.main();
        return Surface.fromRaw(try err.nonNull(c.render.SDL_RenderReadPixels(self.toRaw(), if (area) |*a| a else null)));
    }

    /// Shows what was drawn since the last present, and starts a frame
    /// whose back buffer is undefined: draw all of it, after a `clear`.
    /// On a renderer of a surface it flushes into the surface.
    pub fn present(self: *Renderer) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_RenderPresent(self.toRaw()));
    }

    /// Runs the drawing SDL has queued, so that the backend's own API can
    /// be used on the renderer's objects in between. Only for mixing SDL's
    /// drawing with direct calls to the backend; SDL flushes on its own
    /// everywhere else.
    pub fn flush(self: *Renderer) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_FlushRenderer(self.toRaw()));
    }

    //=========================================================================
    // The backends' own objects
    //=========================================================================

    /// The Metal renderer's `CAMetalLayer *`, as SDL's `void *`, or null for
    /// any other renderer. It is the renderer's; cast it to the layer type
    /// of the Objective-C binding in use.
    pub fn getMetalLayer(self: *Renderer) ?*anyopaque {
        thread_class.main();
        return c.render.SDL_GetRenderMetalLayer(self.toRaw());
    }

    /// The Metal renderer's `id<MTLRenderCommandEncoder>` for the current
    /// frame, as SDL's `void *`, or null for any other renderer, and when
    /// Metal gives no drawable (a hidden, minimized or offscreen window,
    /// for the output). SDL flushes its queued drawing first, so commands
    /// encoded with it come after. It is valid until the next `present`.
    pub fn getMetalCommandEncoder(self: *Renderer) ?*anyopaque {
        thread_class.main();
        return c.render.SDL_GetRenderMetalCommandEncoder(self.toRaw());
    }

    /// Has the Vulkan renderer wait for `wait_semaphore` (a `VkSemaphore`,
    /// or 0 for none) at `wait_stage_mask` (`VkPipelineStageFlags`) before
    /// this frame's commands, and signal `signal_semaphore` (or 0) once
    /// they are done. Call it each frame that needs it; a renderer may have
    /// several frames in flight
    /// (`SDL_PROP_RENDERER_VULKAN_SWAPCHAIN_IMAGE_COUNT_NUMBER`). Fails on
    /// any other renderer. SDL does not lock it: no two threads may call it
    /// at once. It needs no main thread, and checks none.
    pub fn addVulkanSemaphores(self: *Renderer, wait_stage_mask: u32, wait_semaphore: i64, signal_semaphore: i64) Error!void {
        return err.ok(c.render.SDL_AddVulkanRenderSemaphores(self.toRaw(), wait_stage_mask, wait_semaphore, signal_semaphore));
    }

    /// A GPU render state of `info`: a fragment shader of the caller's,
    /// with its resources, for the draws after `setGpuRenderState`. Fails
    /// for a renderer not made over the GPU API, and with `error.TooLong`
    /// for a list longer than a shader has slots
    /// (`gpu.texture_samplers_per_stage` and the others). Destroy it before
    /// the renderer. Call it on the thread that created the renderer: the
    /// state records it (`gpu_state.zig`).
    pub fn createGpuRenderState(self: *Renderer, info: gpu_state.CreateInfo) (Error || err.TooLong)!GpuRenderState {
        const raw_info = try info.toRaw();
        const handle = try err.nonNull(c.render.SDL_CreateGPURenderState(self.toRaw(), &raw_info));
        return .{ .handle = handle, .renderer = self.toRaw(), .owner = .current() };
    }

    /// Draws with `state`'s shader from now on, or with SDL's own again for
    /// null. SDL keeps the state's pointer: destroy the state only after it
    /// is replaced here. Stops the program in safe builds when called off
    /// the thread that created `state`.
    pub fn setGpuRenderState(self: *Renderer, state: ?GpuRenderState) Error!void {
        if (state) |s| s.owner.check();
        return err.ok(c.render.SDL_SetGPURenderState(self.toRaw(), if (state) |s| s.handle else null));
    }
};

/// The pairs `createWindowAndRenderer` makes.
pub const WindowAndRenderer = struct {
    /// The window.
    window: *Window,
    /// Its renderer.
    renderer: *Renderer,
};

/// A texture, as SDL's `SDL_Texture`. It is the pointer SDL hands out, so it
/// costs nothing to pass either way (`toRaw`, `fromRaw`). Its format and
/// size are read in place from SDL's struct.
pub const Texture = opaque {
    /// SDL's type, which a `*Texture` is a pointer to.
    pub const Raw = c.render.SDL_Texture;

    /// The texture SDL's pointer stands for.
    pub fn fromRaw(raw: *c.render.SDL_Texture) *Texture {
        return mirror.cast(*Texture, raw);
    }

    /// The texture SDL's pointer stands for, or null for SDL's NULL.
    pub fn fromRawOptional(raw: ?*c.render.SDL_Texture) ?*Texture {
        return if (raw) |texture| fromRaw(texture) else null;
    }

    /// SDL's pointer for the texture.
    pub fn toRaw(self: *Texture) *c.render.SDL_Texture {
        return mirror.cast(*c.render.SDL_Texture, self);
    }

    /// Destroys the texture. The pointer is invalid afterwards. Drawing
    /// queued with it is flushed first.
    pub fn destroy(self: *Texture) void {
        thread_class.main();
        c.render.SDL_DestroyTexture(self.toRaw());
    }

    /// The texture's pixel format.
    pub fn getFormat(self: *Texture) PixelFormat {
        return @fromBackingInt(self.toRaw().format);
    }

    /// The texture's width in pixels.
    pub fn getWidth(self: *Texture) c_int {
        return self.toRaw().w;
    }

    /// The texture's height in pixels.
    pub fn getHeight(self: *Texture) c_int {
        return self.toRaw().h;
    }

    /// The texture's size in pixels, in floats, as the drawing calls take
    /// it.
    pub fn getSize(self: *Texture) Error!FSize {
        thread_class.main();
        var size: FSize = .{ .w = 0, .h = 0 };
        try err.ok(c.render.SDL_GetTextureSize(self.toRaw(), &size.w, &size.h));
        return size;
    }

    /// The texture's properties (`SDL_PROP_TEXTURE_*`): its colorspace,
    /// format, access and size, HDR levels, and each backend's own texture
    /// objects. The group is destroyed with the texture. Safe on any
    /// thread.
    pub fn getProperties(self: *Texture) Error!Properties {
        return @fromBackingInt(try err.nonZero(c.render.SDL_GetTextureProperties(self.toRaw())));
    }

    /// The renderer that made the texture. Safe on any thread.
    pub fn getRenderer(self: *Texture) Error!*Renderer {
        return Renderer.fromRaw(try err.nonNull(c.render.SDL_GetRendererFromTexture(self.toRaw())));
    }

    /// Sets the palette of a texture of an indexed format, which takes a
    /// reference of its own: the caller still destroys its palette. Null
    /// removes it. Fails for a texture that is not indexed, and for a
    /// palette of more colors than the format's bits address.
    pub fn setPalette(self: *Texture, palette: ?*Palette) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetTexturePalette(self.toRaw(), if (palette) |p| p.toRaw() else null));
    }

    /// The texture's palette, borrowed: valid until the texture is
    /// destroyed or given another. Null when it has none.
    pub fn getPalette(self: *Texture) ?*Palette {
        thread_class.main();
        return Palette.fromRawOptional(c.render.SDL_GetTexturePalette(self.toRaw()));
    }

    /// Sets the color each draw of the texture multiplies its pixels'
    /// color by: `src = src * (mod / 255)`.
    pub fn setColorMod(self: *Texture, r: u8, g: u8, b: u8) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetTextureColorMod(self.toRaw(), r, g, b));
    }

    /// Sets the color modulation in floats, `src = src * mod`, which may
    /// pass 1 for HDR.
    pub fn setColorModFloat(self: *Texture, r: f32, g: f32, b: f32) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetTextureColorModFloat(self.toRaw(), r, g, b));
    }

    /// The color modulation, white unless changed.
    pub fn getColorMod(self: *Texture) Error!Rgb {
        thread_class.main();
        var rgb: Rgb = .{ .r = 0, .g = 0, .b = 0 };
        try err.ok(c.render.SDL_GetTextureColorMod(self.toRaw(), &rgb.r, &rgb.g, &rgb.b));
        return rgb;
    }

    /// The color modulation in floats.
    pub fn getColorModFloat(self: *Texture) Error!FRgb {
        thread_class.main();
        var rgb: FRgb = .{ .r = 0, .g = 0, .b = 0 };
        try err.ok(c.render.SDL_GetTextureColorModFloat(self.toRaw(), &rgb.r, &rgb.g, &rgb.b));
        return rgb;
    }

    /// Sets the alpha each draw of the texture multiplies its pixels' alpha
    /// by: `srcA = srcA * (alpha / 255)`.
    pub fn setAlphaMod(self: *Texture, alpha: u8) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetTextureAlphaMod(self.toRaw(), alpha));
    }

    /// Sets the alpha modulation in floats, `srcA = srcA * alpha`.
    pub fn setAlphaModFloat(self: *Texture, alpha: f32) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetTextureAlphaModFloat(self.toRaw(), alpha));
    }

    /// The alpha modulation, 255 unless changed.
    pub fn getAlphaMod(self: *Texture) Error!u8 {
        thread_class.main();
        var alpha: u8 = 0;
        try err.ok(c.render.SDL_GetTextureAlphaMod(self.toRaw(), &alpha));
        return alpha;
    }

    /// The alpha modulation in floats.
    pub fn getAlphaModFloat(self: *Texture) Error!f32 {
        thread_class.main();
        var alpha: f32 = 0;
        try err.ok(c.render.SDL_GetTextureAlphaModFloat(self.toRaw(), &alpha));
        return alpha;
    }

    /// Sets how draws of the texture combine with the target. Fails for a
    /// custom mode the renderer cannot do.
    pub fn setBlendMode(self: *Texture, mode: BlendMode) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetTextureBlendMode(self.toRaw(), @backingInt(mode)));
    }

    /// How draws of the texture combine with the target: `blend` for a
    /// format with alpha, `none` for one without, unless changed.
    pub fn getBlendMode(self: *Texture) Error!BlendMode {
        thread_class.main();
        var mode: c.blendmode.SDL_BlendMode = c.blendmode.SDL_BLENDMODE_INVALID;
        try err.ok(c.render.SDL_GetTextureBlendMode(self.toRaw(), &mode));
        return @fromBackingInt(mode);
    }

    /// Sets how draws of the texture sample it when scaled.
    pub fn setScaleMode(self: *Texture, mode: ScaleMode) Error!void {
        thread_class.main();
        return err.ok(c.render.SDL_SetTextureScaleMode(self.toRaw(), @backingInt(mode)));
    }

    /// How draws of the texture sample it, the renderer's default scale
    /// mode at creation unless changed.
    pub fn getScaleMode(self: *Texture) Error!ScaleMode {
        thread_class.main();
        var mode: c.surface.SDL_ScaleMode = c.surface.SDL_SCALEMODE_INVALID;
        try err.ok(c.render.SDL_GetTextureScaleMode(self.toRaw(), &mode));
        return std.enums.fromInt(ScaleMode, mode) orelse error.SdlFailed;
    }

    /// Copies `bytes`, pixels in the texture's format `pitch` bytes per row,
    /// into `area` of the texture (all of it for null), cut to the texture.
    /// Slow: for textures that change rarely; `lock` suits a streaming one.
    /// SDL flushes queued drawing that uses the texture first.
    ///
    /// `bytes` must hold the rows SDL reads, `render.updateLen(format, w,
    /// h, pitch)` for the cut area's `w` and `h`, with a pitch of 0 or
    /// more, or the program stops, in every build (SDL would read past
    /// them). A sub-image of a larger one is the slice from its first
    /// pixel, with the larger one's pitch. Fails for a pitch of 0.
    ///
    /// A YUV format that stores its chroma in pairs updates from where a
    /// pair starts, or fails: an even `x` and `y` of the cut area for
    /// `nv12`, `nv21` and `p010`, an even `x` for `yuy2`, `uyvy` and `yvyu`.
    ///
    /// An `mjpg` texture takes one JPEG image, of the area's size, its length
    /// in bytes as `pitch`. SDL decodes it, and leaves the texture as it was,
    /// without failing, when it cannot. Most GPU renderers keep the pixels as
    /// NV12, and there it fails for a texture of `.static` access, for a part
    /// of one, and where the renderer does not lock a whole `nv12` texture of
    /// its size (`lock`): on Vulkan always, on Direct3D 11 and 12 for an odd
    /// width or height.
    pub fn update(self: *Texture, area: ?Rect, bytes: []const u8, pitch: c_int) Error!void {
        thread_class.main();
        const raw = self.toRaw();
        if (clipped(raw, area)) |region| {
            try self.expectPairStart(region);
            try self.expectDecodable(region);
            aegis.assert.invariant(pitch >= 0, "zplatform.render: Texture.update takes a pitch of 0 or more");
            expectHolds(bytes.len, bounds.updateLen(self.getFormat(), dim(region.w), dim(region.h), dim(pitch)));
            if (pitch > 0 and @rem(region.y, 2) != 0) switch (self.getFormat()) {
                .yv12, .iyuv => return self.updateByPlanes(region, bytes, pitch),
                else => {},
            };
        }
        return err.ok(c.render.SDL_UpdateTexture(raw, if (area) |*a| a else null, bytes.ptr, pitch));
    }

    /// Updates `region` of a `yv12` or `iyuv` texture from the one block
    /// `bytes`, which holds it, plane by plane. Given a block from an odd
    /// row, Direct3D 9 puts the second chroma plane a row too low, its last
    /// row past the texture (`SDL_render_d3d.c:629`); given planes it does
    /// not.
    fn updateByPlanes(self: *Texture, region: Rect, bytes: []const u8, pitch: c_int) Error!void {
        thread_class.main();
        const planes = bounds.chromaPlanes(dim(region.h), dim(pitch));
        const first = bytes[blockOffset(planes.first)..].ptr;
        const second = bytes[blockOffset(planes.second)..].ptr;
        const chroma_pitch = aegis.int.cast(c_int, planes.pitch) catch aegis.assert.never("half a pitch is a pitch");
        // YV12 keeps V before U.
        const v_first = self.getFormat() == .yv12;
        const u = if (v_first) second else first;
        const v = if (v_first) first else second;
        return err.ok(c.render.SDL_UpdateYUVTexture(self.toRaw(), &region, bytes.ptr, pitch, u, chroma_pitch, v, chroma_pitch));
    }

    /// One plane of a YUV image for `updateYuv` and `updateNv`: its bytes
    /// and the bytes from one row to the next.
    pub const Plane = struct {
        /// The plane's pixels, from the area's first.
        bytes: []const u8,
        /// The bytes from one row to the next, 0 or more.
        pitch: c_int,
    };

    /// Copies the Y, U and V planes of a planar YUV image into `area` of a
    /// `yv12` or `iyuv` texture (all of it for null), cut to the texture;
    /// an area that misses the texture updates nothing. For planes that do
    /// not lie one after another; `update` takes them in one block.
    ///
    /// Each plane must hold its rows at its pitch, for the cut area's `w`
    /// and `h`: `w` bytes by `h` rows for Y, `(w + 1) / 2` by
    /// `(h + 1) / 2` for U and V, or the program stops, in every build.
    /// Fails for another format and a pitch of 0.
    pub fn updateYuv(self: *Texture, area: ?Rect, y: Plane, u: Plane, v: Plane) Error!void {
        thread_class.main();
        const raw = self.toRaw();
        const region = clipped(raw, area) orelse return;
        const w = dim(region.w);
        const h = dim(region.h);
        expectPlane(y, h, w);
        expectPlane(u, (h + 1) / 2, (w + 1) / 2);
        expectPlane(v, (h + 1) / 2, (w + 1) / 2);
        return err.ok(c.render.SDL_UpdateYUVTexture(raw, if (area) |*a| a else null, y.bytes.ptr, y.pitch, u.bytes.ptr, u.pitch, v.bytes.ptr, v.pitch));
    }

    /// Copies the Y plane and the interleaved U and V plane of an image
    /// into `area` of an `nv12`, `nv21` or `p010` texture (all of it for
    /// null), cut to the texture; an area that misses the texture updates
    /// nothing.
    ///
    /// Each plane must hold its rows at its pitch, for the cut area's `w`
    /// and `h`: `w` samples by `h` rows for Y, `(w + 1) / 2` pairs by
    /// `(h + 1) / 2` rows for UV, a sample a byte (two for `p010`), or the
    /// program stops, in every build. The UV rows count at their pitch
    /// rounded up to a whole pair, as some renderers read them.
    ///
    /// Fails for another format, a pitch of 0, and a cut area whose `x` or
    /// `y` is odd: a UV pair covers 2 by 2 pixels, and SDL writes whole
    /// ones. The Direct3D 12 renderer reads the Y plane of an odd `w` or `h`
    /// up to the next even one, and there this fails for a plane that ends
    /// before; `update`, with both planes in one block, does not.
    pub fn updateNv(self: *Texture, area: ?Rect, y: Plane, uv: Plane) Error!void {
        thread_class.main();
        const raw = self.toRaw();
        const region = clipped(raw, area) orelse return;
        try self.expectPairStart(region);
        const w = dim(region.w);
        const h = dim(region.h);
        // P010 stores 16 bits a sample; the others 8.
        const sample: u64 = if (self.getFormat() == .p010) 2 else 1;
        expectPlane(y, h, sample * w);
        aegis.assert.invariant(uv.pitch >= 0, plane_pitch_contract);
        expectHolds(uv.bytes.len, bounds.uvPlaneLen(self.getFormat(), w, h, dim(uv.pitch)));
        if (y.bytes.len < bounds.evenYPlaneLen(self.getFormat(), w, h, dim(y.pitch))) {
            const renderer = try self.getRenderer();
            if (std.mem.eql(u8, try renderer.getName(), "direct3d12")) {
                err.setError("the direct3d12 renderer reads the Y plane of a {d}x{d} area up to an even width and height, past its end: add the row or the padding, or update from one block", .{ region.w, region.h });
                return error.SdlFailed;
            }
        }
        return err.ok(c.render.SDL_UpdateNVTexture(raw, if (area) |*a| a else null, y.bytes.ptr, y.pitch, uv.bytes.ptr, uv.pitch));
    }

    /// Fails for a `region` of the texture that starts between two pixels of
    /// one chroma pair, from where SDL writes past the end of a row.
    fn expectPairStart(self: *Texture, region: Rect) Error!void {
        const texture_format = self.getFormat();
        if (bounds.startsPair(texture_format, dim(region.x), dim(region.y))) return;
        err.setError("an update of a {t} texture cannot start between the pixels of a chroma pair, at {d}, {d}", .{ texture_format, region.x, region.y });
        return error.SdlFailed;
    }

    /// Fails for an update of `region` of an `mjpg` texture whose pixels SDL
    /// would decode as NV12 into memory without room for the chroma plane
    /// (UPSTREAM.md).
    fn expectDecodable(self: *Texture, region: Rect) Error!void {
        if (self.getFormat() != .mjpg) return;
        const props = try self.getProperties();
        const access = props.get(.SDL_PROP_TEXTURE_ACCESS_NUMBER, c.render.SDL_TEXTUREACCESS_STATIC);
        // A render target is kept in the renderer's first format, never NV12.
        if (access == c.render.SDL_TEXTUREACCESS_TARGET) return;
        const renderer = try self.getRenderer();
        if (!try renderer.hasTextureFormat(.nv12)) return;
        const raw = self.toRaw();
        if (access != c.render.SDL_TEXTUREACCESS_STREAMING) {
            err.setError("an mjpg texture of this renderer is updated only with streaming access", .{});
            return error.SdlFailed;
        }
        if (region.w != raw.w or region.h != raw.h) {
            err.setError("an mjpg texture of this renderer is updated only whole", .{});
            return error.SdlFailed;
        }
        const name = try renderer.getName();
        if (!bounds.holdsPlanarLock(name, .nv12, dim(raw.w), dim(raw.h))) {
            err.setError("the {s} renderer has no room to decode a {d}x{d} mjpg image", .{ name, raw.w, raw.h });
            return error.SdlFailed;
        }
    }

    /// The pixels of a locked texture, from `Texture.lock`, until
    /// `unlock`. Write only: they need not hold the texture's old pixels.
    pub const Lock = struct {
        /// The texture locked.
        texture: *Texture,
        /// The locked area's pixels in the texture's format: its rows at
        /// `pitch`, the last row's own bytes ending the slice. For a planar
        /// YUV texture, the whole image with its chroma planes after the Y
        /// plane, as `surface.imageLen` lays them out.
        pixels: []u8,
        /// The bytes from one row to the next.
        pitch: c_int,

        /// Unlocks the texture, and SDL uploads what was written. The
        /// pixels are invalid afterwards.
        pub fn unlock(self: Lock) void {
            thread_class.main();
            c.render.SDL_UnlockTexture(self.texture.toRaw());
        }
    };

    /// Locks `area` of a streaming texture (all of it for null) for
    /// writing its pixels in place, until `Lock.unlock`, which uploads
    /// them.
    ///
    /// `area` must lie inside the texture, or the program stops, in every
    /// build: SDL does not cut it, and would hand out pixels past its
    /// buffer. Fails for an area with no pixels, and for a texture without
    /// `.streaming` access.
    ///
    /// A planar YUV texture locks only whole, and fails to lock where the
    /// renderer's buffer does not hold all its planes: on Vulkan always, on
    /// Direct3D 11 and 12 for `p010` and for an odd width or height, on
    /// Direct3D 9 for a `yv12` or `iyuv` of one, and anywhere for a `p010`
    /// of an odd width. `update`, `updateYuv` and `updateNv` take such an
    /// image on every renderer. An `mjpg` texture has no pixels to lock, and
    /// fails: `update` writes it.
    pub fn lock(self: *Texture, area: ?Rect) Error!Lock {
        thread_class.main();
        const raw = self.toRaw();
        const region = area orelse Rect{ .x = 0, .y = 0, .w = raw.w, .h = raw.h };
        const inside = region.x >= 0 and region.y >= 0 and region.w >= 0 and region.h >= 0 and
            region.w <= raw.w - region.x and region.h <= raw.h - region.y;
        aegis.assert.invariant(inside, "zplatform.render: Texture.lock was given an area outside the texture");
        try self.expectLockable(region);
        var start: ?*anyopaque = null;
        var pitch: c_int = 0;
        try err.ok(c.render.SDL_LockTexture(raw, if (area) |*a| a else null, &start, &pitch));
        const data = start orelse aegis.assert.never("SDL_LockTexture succeeds with the pixels' address");
        aegis.assert.invariant(pitch >= 0, "SDL_LockTexture hands out a pitch of 0 or more");
        const len = bounds.lockLen(self.getFormat(), dim(region.w), dim(region.h), dim(pitch));
        const size = aegis.int.cast(usize, len) catch aegis.assert.never("a locked area's bytes fit memory");
        return .{ .texture = self, .pixels = ownership.writableBytes(data, size), .pitch = pitch };
    }

    /// A locked texture as a surface, from `Texture.lockToSurface`, until
    /// `unlock`.
    pub const SurfaceLock = struct {
        /// The texture locked.
        texture: *Texture,
        /// The locked area as a surface over the texture's pixels, its
        /// size. It is SDL's: not to be destroyed, and invalid after
        /// `unlock`. Write only, as `Lock` is.
        surface: *Surface,

        /// Unlocks the texture, which uploads what was written, and frees
        /// the surface.
        pub fn unlock(self: SurfaceLock) void {
            thread_class.main();
            c.render.SDL_UnlockTexture(self.texture.toRaw());
        }
    };

    /// Locks `area` of a streaming texture (all of it for null), cut to the
    /// texture, as `lock` does, and hands it out as a surface to draw into
    /// with the surface API (blits, fills). Fails as `lock` does, and for an
    /// area that misses the texture. Fails too for an area of a packed YUV
    /// texture that ends within its last pair of pixels, which a surface holds
    /// whole.
    pub fn lockToSurface(self: *Texture, area: ?Rect) Error!SurfaceLock {
        thread_class.main();
        const raw = self.toRaw();
        const region = clipped(raw, area) orelse return refuseEmptyLock();
        try self.expectLockable(region);
        const texture_format = self.getFormat();
        if (!bounds.holdsSurfaceRow(texture_format, dim(raw.w), dim(region.x), dim(region.w))) {
            err.setError("the pixels {d} to {d} of a {t} texture's row cannot be a surface's", .{ region.x, region.x + region.w - 1, texture_format });
            return error.SdlFailed;
        }
        var locked: ?*c.surface.SDL_Surface = null;
        try err.ok(c.render.SDL_LockTextureToSurface(raw, &region, &locked));
        return .{ .texture = self, .surface = Surface.fromRaw(locked orelse aegis.assert.never("SDL_LockTextureToSurface succeeds with a surface")) };
    }

    /// Fails for a `region` of the texture, inside it, that SDL would lock
    /// without a buffer that holds it.
    fn expectLockable(self: *Texture, region: Rect) Error!void {
        if (region.w == 0 or region.h == 0) return refuseEmptyLock();
        const texture_format = self.getFormat();
        if (texture_format == .mjpg) {
            err.setError("an mjpg texture has no pixels to lock: Texture.update writes it", .{});
            return error.SdlFailed;
        }
        if (!bounds.isPlanarYuv(texture_format)) return;
        const raw = self.toRaw();
        if (region.w != raw.w or region.h != raw.h) {
            err.setError("a planar YUV texture locks only whole", .{});
            return error.SdlFailed;
        }
        const renderer = try self.getRenderer();
        const name = try renderer.getName();
        if (!bounds.holdsPlanarLock(name, texture_format, dim(raw.w), dim(raw.h))) {
            err.setError("the {s} renderer's lock does not hold a whole {d}x{d} {t} image: update the texture instead", .{ name, raw.w, raw.h, texture_format });
            return error.SdlFailed;
        }
    }
};

/// `area` cut to the texture, as SDL cuts it, or null when it misses.
fn clipped(raw: *c.render.SDL_Texture, area: ?Rect) ?Rect {
    const whole: Rect = .{ .x = 0, .y = 0, .w = raw.w, .h = raw.h };
    const region = if (area) |a| rect.getIntersection(a, whole) orelse return null else whole;
    if (region.w <= 0 or region.h <= 0) return null;
    return region;
}

/// Fails a lock of no pixels: on unlock SDL may convert the area to the
/// format it draws, and those loops copy pixels for a width of 0 too
/// (`SDL_blit.h:608`).
fn refuseEmptyLock() Error {
    err.setError("a texture's lock needs an area with pixels in the texture", .{});
    return error.SdlFailed;
}

/// A size or pitch that is not negative, for the byte counts.
fn dim(value: c_int) u64 {
    return aegis.int.cast(u64, value) catch aegis.assert.never("a size or pitch here is not negative");
}

/// Where a plane starts in a block of pixels already found to hold it.
fn blockOffset(offset: u64) usize {
    return aegis.int.cast(usize, offset) catch aegis.assert.never("a plane starts inside its block");
}

/// Stops the program, in every build, unless `len` bytes hold `need`.
fn expectHolds(len: usize, need: u64) void {
    aegis.assert.invariant(len >= need, "zplatform.render: a pixel buffer is shorter than the rows SDL reads from it (render.updateLen)");
}

const plane_pitch_contract = "zplatform.render: a YUV plane takes a pitch of 0 or more";

/// Stops the program, in every build, unless `plane` holds `rows` rows of
/// `row` bytes at its pitch.
fn expectPlane(plane: Texture.Plane, rows: u64, row: u64) void {
    aegis.assert.invariant(plane.pitch >= 0, plane_pitch_contract);
    expectHolds(plane.bytes.len, bounds.planeLen(rows, row, dim(plane.pitch)));
}

/// Stops the program, in every build, unless an attribute of `len` values
/// at `stride` holds `count`.
fn expectAttribute(stride: c_int, len: usize, count: usize) void {
    aegis.assert.invariant(stride >= 0, "zplatform.render: a vertex attribute's stride is 0 or more");
    aegis.assert.invariant(len >= count, "zplatform.render: a vertex attribute holds fewer values than the vertices drawn");
}
