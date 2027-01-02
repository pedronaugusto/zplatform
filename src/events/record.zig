//! The event watches `events.addWatch` made and that have not ended. Not part
//! of the API.
//!
//! SDL tells one watch from another by its function and userdata alone, and
//! an old one from a new one of the same context not at all (UPSTREAM.md). So
//! SDL is given a number for a watch in place of a pointer to the app's
//! context, and none twice: a removal takes out its own watch or none, and a
//! call that SDL makes for a watch already removed finds nothing to call.
//!
//! SDL calls a watch with its list's lock held, and any thread may add one or
//! remove one meanwhile, so the records have a lock of their own. It is open
//! again before a context is called.

const std = @import("std");
const aegis = @import("aegis");
const SpinLock = @import("../atomic.zig").SpinLock;
const c = @import("../c.zig");
const callback = @import("../callback.zig");
const err = @import("../error.zig");
const ownership = @import("../ownership.zig");
const target = @import("../target.zig");

/// What a watch calls: the app's context and its method.
pub const Watcher = struct {
    context: *anyopaque,
    call: *const fn (context: *anyopaque, event: *c.events.SDL_Event) void,
};

/// One watch, from before SDL is given it until after SDL has dropped it, in
/// SDL's memory.
const Record = struct {
    name: *Name,
    watcher: Watcher,
    next: ?*Record,
};

var records: ?*Record = null;

/// The last number given as a name.
var numbers: usize = 0;

var guard: SpinLock = .{};

/// Takes `guard`. A try at a time, since a thread that waits in SDL's lock
/// owes SDL its memory at its end on Windows.
fn enter() void {
    while (!guard.tryLock()) {
        if (comptime !target.std_threads) {
            // A wait that a thread of a lower priority can run in, since a
            // console's system may give the processor to no other.
            c.timer.SDL_Delay(1);
        } else std.Thread.yield() catch std.atomic.spinLoopHint();
    }
}

/// What SDL is given for a watch: the callback's userdata.
pub const Name = opaque {
    /// Records a watch of `watcher`'s. Fails when SDL has no memory for it.
    pub fn begin(watcher: Watcher) err.Error!*Name {
        const block = try err.nonNull(c.stdinc.SDL_malloc(@sizeOf(Record)));
        const record = ownership.structPointer(Record, block);
        enter();
        defer guard.unlock();
        numbers += 1;
        const name = callback.numbered(Name, numbers);
        record.* = .{ .name = name, .watcher = watcher, .next = records };
        records = record;
        return name;
    }

    /// Ends the record, once SDL has dropped the watch or refused it.
    pub fn end(self: *Name) void {
        const record = self.take() orelse aegis.assert.never("zplatform.events: a watch was removed twice");
        c.stdinc.SDL_free(record);
    }

    /// SDL's watch callback. SDL ignores its result.
    pub fn watch(self: *Name, event: ?*c.events.SDL_Event) bool {
        const watcher = self.find() orelse return true;
        watcher.call(watcher.context, event orelse return true);
        return true;
    }

    fn find(self: *Name) ?Watcher {
        enter();
        defer guard.unlock();
        var at = records;
        while (at) |record| : (at = record.next) {
            if (record.name == self) return record.watcher;
        }
        return null;
    }

    fn take(self: *Name) ?*Record {
        enter();
        defer guard.unlock();
        var link = &records;
        while (link.*) |record| : (link = &record.next) {
            if (record.name != self) continue;
            link.* = record.next;
            return record;
        }
        return null;
    }
};
