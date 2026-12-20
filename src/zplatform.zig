//! zplatform: all of SDL3 for Zig.
//!
//! `c` is SDL exactly, one namespace per header. The rest is the Zig API
//! over it: errors, ownership, thread rules, callbacks and the memory seam,
//! then one namespace per SDL subsystem.

/// The raw layer: SDL 3.4.22 exactly, one namespace per SDL header.
pub const c = @import("c.zig");

/// SDL's failure convention as Zig errors, and SDL's message.
pub const @"error" = @import("error.zig");
/// The errors a wrapper returns.
pub const Error = @"error".Error;
/// SDL's message for the last failure on the calling thread, borrowed.
pub const lastError = @"error".lastError;

/// Memory SDL hands back: owned memory and views of SDL's arrays.
pub const ownership = @import("ownership.zig");
/// Memory SDL allocated for the caller to free with `deinit`.
pub const Owned = ownership.Owned;
/// A string SDL allocated for the caller to free with `deinit`.
pub const OwnedString = ownership.OwnedString;

/// The main-thread assertion and the owning-thread check.
pub const thread_class = @import("thread_class.zig");

/// Thunks that let SDL call a method on a Zig context.
pub const callback = @import("callback.zig");

/// The memory seam: SDL's allocations through a Zig allocator.
pub const memory = @import("memory.zig");

/// Starting and stopping SDL, the main thread, and the app's metadata.
pub const init = @import("init.zig");

/// Hints: named strings that change how SDL behaves.
pub const hints = @import("hints.zig");

/// Properties: SDL's named values, grouped under an ID.
pub const properties = @import("properties.zig");
/// A group of properties.
pub const Properties = properties.Properties;

/// SDL's log.
pub const log = @import("log.zig");

/// SDL's version, built against and running.
pub const version = @import("version.zig");

/// SDL's assertions, their handler and their report.
pub const assert = @import("assert.zig");

/// GUIDs: SDL's 16-byte device IDs.
pub const guid = @import("guid.zig");

/// The platform SDL runs on.
pub const platform = @import("platform.zig");

/// SDL's clock, waiting, and timers.
pub const timer = @import("timer.zig");

/// Wall-clock time and the calendar.
pub const time = @import("time.zig");
