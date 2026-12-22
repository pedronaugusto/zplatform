const std = @import("std");
const app = @import("../app.zig");
const c = @import("../c.zig");
const headless = @import("../testing/headless.zig");

const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectError = std.testing.expectError;

test "the app's metadata reads back, and null removes it" {
    try headless.setUp();
    const props = c.init;
    try app.setMetadata(.{ .name = "zplatform tests", .version = "1.2.3", .identifier = "org.zplatform.tests" });
    try expectEqualStrings("zplatform tests", app.getMetadataProperty(props.SDL_PROP_APP_METADATA_NAME_STRING).?);
    try expectEqualStrings("1.2.3", app.getMetadataProperty(props.SDL_PROP_APP_METADATA_VERSION_STRING).?);
    try expectEqualStrings("org.zplatform.tests", app.getMetadataProperty(props.SDL_PROP_APP_METADATA_IDENTIFIER_STRING).?);

    try app.setMetadataProperty(props.SDL_PROP_APP_METADATA_CREATOR_STRING, "the zplatform authors");
    try expectEqualStrings("the zplatform authors", app.getMetadataProperty(props.SDL_PROP_APP_METADATA_CREATOR_STRING).?);
    try app.setMetadataProperty(props.SDL_PROP_APP_METADATA_CREATOR_STRING, null);
    try expectEqual(@as(?[:0]const u8, null), app.getMetadataProperty(props.SDL_PROP_APP_METADATA_CREATOR_STRING));

    try app.setMetadata(.{});
    try expectEqual(@as(?[:0]const u8, null), app.getMetadataProperty(props.SDL_PROP_APP_METADATA_VERSION_STRING));
    // The type has a default.
    try expectEqualStrings("application", app.getMetadataProperty(props.SDL_PROP_APP_METADATA_TYPE_STRING).?);
}

test "a metadata name SDL does not list is refused" {
    try headless.setUp();
    try expectError(error.SdlFailed, app.setMetadataProperty("zplatform.not.metadata", "x"));
    try expectEqual(@as(?[:0]const u8, null), app.getMetadataProperty("zplatform.not.metadata"));
}
