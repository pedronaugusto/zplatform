//! Text input with an input method: committed text, the composition and
//! its candidate list, read from events. The build runs it on SDL's dummy
//! video driver, where no input method composes and it exits after its
//! frames.
const zplatform = @import("zplatform");

// --- README:text_input ---
const events = zplatform.events;
const keyboard = zplatform.keyboard;

/// A one-line text field: what was typed, and what the input method is
/// composing. Event text lasts until the next drain, so the field copies it.
const Field = struct {
    typed: [256]u8 = undefined,
    typed_len: usize = 0,
    composition: [256]u8 = undefined,
    composition_len: usize = 0,
    /// The bytes of the composition to highlight.
    selection: ?events.TextRange = null,
    /// How many candidates the input method offers, and which is selected.
    candidates: usize = 0,
    selected: ?usize = null,

    fn handle(field: *Field, event: *const events.Event) void {
        switch (event.kind()) {
            // Committed text: from key presses, or a composition the input
            // method finished. Text that does not fit is dropped whole.
            .text_input => |input| {
                const text = input.getText();
                if (text.len > field.typed.len - field.typed_len) return;
                @memcpy(field.typed[field.typed_len..][0..text.len], text);
                field.typed_len += text.len;
            },
            // The composition so far. It replaces the last one; empty ends it.
            .text_editing => |editing| {
                const text = editing.getText();
                if (text.len > field.composition.len) return;
                @memcpy(field.composition[0..text.len], text);
                field.composition_len = text.len;
                field.selection = editing.getSelectionBytes();
            },
            // The words offered for the composition, `list.getCandidates().at(i)`.
            .text_editing_candidates => |list| {
                field.candidates = list.getCandidates().len();
                field.selected = list.getSelected();
            },
            else => {},
        }
    }
};

pub fn main() !void {
    // The app draws the composition and the candidates itself.
    try zplatform.hints.set(zplatform.c.hints.SDL_HINT_IME_IMPLEMENTED_UI, "composition,candidates", .{});
    try zplatform.init(.{ .video = true });
    defer zplatform.quit();

    const window = try zplatform.video.createWindow(.{ .title = "Text", .width = 640, .height = 480 });
    defer window.destroy();

    try keyboard.startTextInput(window, .{ .input_type = .text, .multiline = false });
    // The field's place in the window, so the input method's own window
    // sits beside it; the cursor is 0 pixels into it.
    try keyboard.setTextInputArea(window, .{ .x = 40, .y = 200, .w = 560, .h = 32 }, 0);

    var field: Field = .{};
    var buffer: [64]events.Event = undefined;
    for (0..60) |_| {
        var batch = try events.drain(&buffer);
        while (batch.next()) |event| field.handle(event);
    }
    try keyboard.stopTextInput(window);
}
// --- README:text_input ---
