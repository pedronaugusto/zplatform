//! The filesystem as SDL sees it (`SDL_filesystem.h`): the folders a program
//! and its user have on each platform, and operations on files and
//! directories by path.
//!
//! Paths are UTF-8, in the platform's own form: `/` separates everywhere,
//! and on Windows `\` does too. A relative path is taken from the current
//! directory. Symbolic links are followed, but for `getPathInfo` on Windows
//! and `removePath`. Every folder a function here
//! returns ends with one separator (`\` on Windows, `/` elsewhere), so a
//! file's name goes straight after it.
//!
//! Who owns a returned path differs, and the types say it: `getBasePath` and
//! `getUserFolder` return SDL's own copy as a `[:0]const u8`, which is
//! never freed by the caller; `getPrefPath` and `getCurrentDirectory`
//! return an `OwnedString`, the caller's to free.
//!
//! None of it needs `init`. Any thread may call any function here. All of
//! it reads or changes the disk on the calling thread, so none of it
//! belongs in a frame, but for the two cached paths after their first call.

const c = @import("c.zig");
const callback = @import("callback.zig");
const directory_walk = @import("directory_walk.zig");
const err = @import("error.zig");
const mirror = @import("mirror.zig");
const ownership = @import("ownership.zig");
const time = @import("time.zig");

const Error = err.Error;
const OwnedString = ownership.OwnedString;

//=============================================================================
// Folders
//=============================================================================

/// The directory the program was run from, where the files it ships with
/// are: the executable's own directory, or on macOS the `Resources`
/// directory of the app's bundle, when it has one. It ends with a
/// separator. It may be read-only.
///
/// The string is SDL's, kept until `zplatform.quit`: do not free it. SDL asks
/// the system once and keeps the answer, so later calls allocate nothing.
/// The first call is best made before other threads make theirs: SDL fills
/// its copy without a lock, and two first calls at once can leak one.
///
/// Fails when the system does not say where the program is (a Linux
/// sandbox with no `/proc`). SDL sets no message for that, so `lastError`
/// may then hold an older one.
pub fn getBasePath() Error![:0]const u8 {
    return ownership.borrowed(try err.nonNull(c.filesystem.SDL_GetBasePath())).?;
}

/// The directory for this user's files of the app `app` by `org`: saves,
/// settings. SDL creates it, and its parents, when it is not there. It ends
/// with a separator. The caller's: free it with `deinit`.
///
/// `org` and `app` each become one directory's name, so give letters,
/// digits and spaces only, and never change them once released: they are
/// where the user's files are. A null or empty `org` leaves its directory
/// out. Each call asks the system and touches the disk: keep the result.
///
/// Fails when the system names no such place (on Linux, neither
/// `XDG_DATA_HOME` nor `HOME` is set) or the directory cannot be created.
/// On macOS SDL does not report that last failure, and the path returned
/// may not exist. On Linux an `XDG_DATA_HOME` that is set but empty gives
/// a path at the root of the disk (UPSTREAM.md).
pub fn getPrefPath(org: ?[:0]const u8, app: [:0]const u8) Error!OwnedString {
    const path = try err.nonNull(c.filesystem.SDL_GetPrefPath(ownership.cString(org), app));
    return .adopt(ownership.borrowed(path).?);
}

/// One of the folders a user has, as SDL's `SDL_Folder`. No platform has
/// all of them; `getUserFolder` fails for one that is missing.
pub const Folder = enum(c.filesystem.SDL_Folder) {
    /// The user's home, or profile: for finding other things, not a place
    /// for files. Every desktop platform has it.
    home = c.filesystem.SDL_FOLDER_HOME,
    /// What lies on the desktop. Every desktop platform has it.
    desktop = c.filesystem.SDL_FOLDER_DESKTOP,
    /// Documents, where an app may offer to save the user's work.
    documents = c.filesystem.SDL_FOLDER_DOCUMENTS,
    /// Files downloaded from the internet.
    downloads = c.filesystem.SDL_FOLDER_DOWNLOADS,
    /// Music.
    music = c.filesystem.SDL_FOLDER_MUSIC,
    /// Pictures.
    pictures = c.filesystem.SDL_FOLDER_PICTURES,
    /// Files shared with the computer's other users. Not on Windows.
    publicshare = c.filesystem.SDL_FOLDER_PUBLICSHARE,
    /// Saved games. Windows only.
    savedgames = c.filesystem.SDL_FOLDER_SAVEDGAMES,
    /// Screenshots. Windows only.
    screenshots = c.filesystem.SDL_FOLDER_SCREENSHOTS,
    /// Templates for new files. Windows and Linux; SDL's header lists it
    /// for macOS, where SDL does not have it.
    templates = c.filesystem.SDL_FOLDER_TEMPLATES,
    /// Videos.
    videos = c.filesystem.SDL_FOLDER_VIDEOS,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.filesystem.SDL_Folder;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_FOLDER_";
    /// SDL's constants with the prefix and no field here: a count.
    pub const raw_omitted = .{"SDL_FOLDER_COUNT"};
};

/// The path of the user's `folder`, ending with a separator. SDL creates it
/// on macOS and Windows; on Linux it need not exist.
///
/// The string is SDL's, kept until `zplatform.quit`: do not free it. SDL asks
/// the system once for each folder and keeps the answer, so later calls
/// allocate nothing and see no change made since. First calls on two
/// threads at once can leak a copy, as `getBasePath`'s can.
///
/// Fails when the platform has no such folder (`Folder`), and on Linux when
/// the user's `user-dirs.dirs` names none (`home` and `desktop` need only
/// `HOME` there).
pub fn getUserFolder(folder: Folder) Error![:0]const u8 {
    return ownership.borrowed(try err.nonNull(c.filesystem.SDL_GetUserFolder(@backingInt(folder)))).?;
}

/// The process's current directory, which relative paths are taken from,
/// ending with a separator. The caller's: free it with `deinit`. Fails when
/// the system cannot say, as when the directory was deleted.
pub fn getCurrentDirectory() Error!OwnedString {
    const path = try err.nonNull(c.filesystem.SDL_GetCurrentDirectory());
    return .adopt(ownership.borrowed(path).?);
}

//=============================================================================
// Files and directories
//=============================================================================

/// What a path names, as SDL's `SDL_PathType`. SDL's `SDL_PATHTYPE_NONE` is
/// nothing at that path, which `getPathInfo` reports as an error.
pub const PathType = enum(c.filesystem.SDL_PathType) {
    /// Nothing. `getPathInfo` never returns it; a storage of the app's own
    /// (`storage.open`) could.
    none = c.filesystem.SDL_PATHTYPE_NONE,
    /// A file.
    file = c.filesystem.SDL_PATHTYPE_FILE,
    /// A directory.
    directory = c.filesystem.SDL_PATHTYPE_DIRECTORY,
    /// Something else: a device, a pipe, a socket; and on Windows a file
    /// marked offline, whose contents a cloud service has yet to fetch.
    other = c.filesystem.SDL_PATHTYPE_OTHER,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.filesystem.SDL_PathType;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_PATHTYPE_";
};

/// What the filesystem records about a path, as SDL's `SDL_PathInfo`. A
/// time that is not known is 0, the start of 1970.
pub const PathInfo = extern struct {
    /// What the path names.
    type: PathType,
    /// The file's size in bytes. 0 for a directory.
    size: u64 = 0,
    /// When it was created on Windows. On Linux and macOS it is when its
    /// status last changed (`st_ctime`: a rename, a change of permissions
    /// or of contents), which is not when it was created.
    create_time: time.Time = .fromRaw(0),
    /// When its contents last changed.
    modify_time: time.Time = .fromRaw(0),
    /// When it was last read, as far as the system keeps track.
    access_time: time.Time = .fromRaw(0),

    /// SDL's struct, which this one mirrors field for field.
    pub const Raw = c.filesystem.SDL_PathInfo;
};

/// What the filesystem records about `path`. Fails when nothing is there,
/// or it cannot be asked: this is also how to test that a path exists.
///
/// A symbolic link is followed to what it names on Linux and macOS. On
/// Windows SDL asks for the attributes of the link itself, so a link to a
/// file reports a size that is not the file's (0), and one that leads
/// nowhere is reported as there.
pub fn getPathInfo(path: [:0]const u8) Error!PathInfo {
    var info: PathInfo = undefined;
    try err.ok(c.filesystem.SDL_GetPathInfo(path, mirror.cast(*c.filesystem.SDL_PathInfo, &info)));
    return info;
}

/// Creates the directory `path`, and each parent that is missing. One that
/// is there already is a success. Fails when a file is in the way or the
/// system refuses, and leaves the parents it made by then.
pub fn createDirectory(path: [:0]const u8) Error!void {
    return err.ok(c.filesystem.SDL_CreateDirectory(path));
}

/// Deletes the file, or the empty directory, at `path`. A symbolic link is
/// deleted itself, not what it names. Nothing at `path` is a success (on
/// Windows, only when the directory it would be in exists). Fails for a
/// directory that is not empty, and when the system refuses.
pub fn removePath(path: [:0]const u8) Error!void {
    return err.ok(c.filesystem.SDL_RemovePath(path));
}

/// Renames the file or directory `old` to `new`, replacing a file that is
/// at `new`. `new`'s directory must exist. Fails when the two are on
/// different filesystems (copy and delete instead), and when the system
/// refuses.
pub fn renamePath(old: [:0]const u8, new: [:0]const u8) Error!void {
    return err.ok(c.filesystem.SDL_RenamePath(old, new));
}

/// What `copyFile` can fail with: SDL's failures, or `error.SamePath` when
/// it was given one path twice.
pub const CopyError = Error || error{SamePath};

/// Copies the file `old` to `new`, replacing a file that is there. Only the
/// contents are copied on Linux and macOS, not permissions or times. The
/// copy is not atomic: a failure, or a program that ends during it, leaves
/// a partial file at `new`; copy to another name and `renamePath` it when
/// that matters.
///
/// `old` and `new` must not be one file. On Linux and macOS SDL empties
/// `new` before it reads `old`, so a file copied onto itself is lost, and
/// SDL calls that a success. Two spellings of one path that differ in
/// repeated or trailing separators or in `.` parts return
/// `error.SamePath` and touch nothing. What only the disk can tell is not
/// detected: a link, a `..`, an absolute path beside a relative one, a name
/// in another case or Unicode form on a filesystem that ignores it.
pub fn copyFile(old: [:0]const u8, new: [:0]const u8) CopyError!void {
    if (directory_walk.samePath(old, new, .filesystem)) return error.SamePath;
    return err.ok(c.filesystem.SDL_CopyFile(old, new));
}

//=============================================================================
// Listing a directory
//=============================================================================

/// What an enumeration's `entry` tells SDL to do next, as SDL's
/// `SDL_EnumerationResult`: `.@"continue"`, `.success` or `.failure`.
pub const EnumerationResult = directory_walk.EnumerationResult;

/// What an enumeration with a context of type `Context` can fail with:
/// SDL's failures, and the errors the context's `entry` returns.
pub const EnumerateError = directory_walk.EnumerateError;

/// Calls `context.entry(dirname, fname)` for each entry of the directory
/// `path`, in no particular order, without `.` and `..`, and not going into
/// subdirectories.
///
/// `context` is a value or a pointer whose type has
/// `pub fn entry(self, dirname: [:0]const u8, fname: [:0]const u8)`
/// returning an `EnumerationResult`, or an error union of one. An `entry`
/// that enumerates again with its own context type names its error set
/// (`error{...}!EnumerationResult`): Zig cannot infer a set from itself.
///
/// `dirname` is `path` ending with one separator, and `fname` the entry's
/// name, so the two together are the entry's path. Both strings are SDL's,
/// valid only until `entry` returns: copy what is kept. `entry` runs on the
/// calling thread, before this returns, with no lock held, so it may call
/// anything here, another enumeration included.
///
/// An error `entry` returns stops the enumeration, and this returns that
/// error: SDL is told of a failure, and nothing unwinds through it.
/// `.success` stops it early and is a success, the same as reaching the end.
///
/// Whether an entry created or removed during the enumeration, by `entry`
/// or anyone, is reported is up to the system; every other entry is
/// reported once. Removing the entry `entry` is given is safe on the
/// systems SDL's own backends run on; to change more, collect the names
/// first, or use `globDirectory`.
///
/// Fails when `path` is not a directory that can be read. A read error
/// after it was opened ends the enumeration as if at its end: SDL does not
/// report it. An empty `path` fails on Linux and macOS and lists the drives
/// on Windows.
pub fn enumerateDirectory(path: [:0]const u8, context: anytype) EnumerateError(@TypeOf(context))!void {
    var walk: directory_walk.Walk(@TypeOf(context), .filesystem) = .{ .context = context };
    var entry = callback.once(c.filesystem.SDL_EnumerateDirectoryCallback, "entry", &walk);
    return walk.finish(c.filesystem.SDL_EnumerateDirectory(path, entry.function(), entry.userdata()));
}

/// How a glob matches, as SDL's `SDL_GlobFlags`.
pub const GlobFlags = packed struct(c.filesystem.SDL_GlobFlags) {
    /// Match without regard to case, by Unicode's simple and full case
    /// folding.
    caseinsensitive: bool = false,
    /// Bits SDL names nothing for.
    reserved_1_31: u31 = 0,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.filesystem.SDL_GlobFlags;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_GLOB_";
};

/// Why a case-insensitive glob is refused before SDL is asked, which would
/// match the wrong part of each path, or read past a string's end
/// (UPSTREAM.md): `error.FoldChangesLength` and `error.InvalidUtf8`.
pub const FoldError = directory_walk.FoldError;

/// What a glob can fail with: SDL's failures, and the refusals of a
/// case-insensitive one.
pub const GlobError = Error || FoldError;

/// The paths under the directory `path` that match `pattern`, relative to
/// `path`: a list and its strings in one allocation, the caller's, which
/// one `deinit` frees. The strings die with it.
///
/// In `pattern`, `*` stands for any run of bytes and `?` for any one byte,
/// neither for a separator: a character outside ASCII takes one `?` for
/// each of its bytes in UTF-8. A `/` goes into a subdirectory:
/// `levels/*.map` matches files in `levels`. A null pattern matches
/// everything, in every subdirectory at any depth. No match is an empty
/// list, not a failure. The order is no particular one. On Windows a result
/// in a subdirectory is spelled with `\`, which a pattern's `/` matches.
///
/// SDL follows symbolic links to directories (on Windows, a link to a
/// directory is one), so a link to a directory above it is walked again and
/// again until the system refuses the path, for its links or its length;
/// and one matching subdirectory that cannot be read fails the whole glob.
///
/// Fails when `path` cannot be read, and with `FoldError` for a `path` or
/// `pattern` SDL would misread when it ignores case. For a null pattern case
/// does not matter, and nothing is refused. SDL folds the names it finds as
/// well, which nothing can check first: one that ends inside a UTF-8
/// sequence, which Linux allows, is read up to two bytes past its end.
pub fn globDirectory(path: [:0]const u8, pattern: ?[:0]const u8, flags: GlobFlags) GlobError!ownership.Owned([]const [*:0]u8) {
    if (flags.caseinsensitive) if (pattern) |text| try directory_walk.checkFolded(path, text);
    var count: c_int = 0;
    const list = try err.nonNull(c.filesystem.SDL_GlobDirectory(path, ownership.cString(pattern), @backingInt(flags), &count));
    return .adopt(ownership.pointerSlice(list, count));
}
