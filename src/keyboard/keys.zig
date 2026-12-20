//! Keys (`SDL_scancode.h`, `SDL_keycode.h`): a key by where it sits on the
//! keyboard (`Scancode`), by the symbol the layout gives it (`Keycode`),
//! and the modifiers held with it (`Keymod`).
//!
//! `Scancode.a` is the key in the position of a US keyboard's "A", which a
//! French layout labels "Q". Use a scancode for what does not depend on the
//! layout, such as movement on WASD.
//!
//! A key that types a character has that character's Unicode code point as
//! its keycode, unshifted (`Keycode.a` is 'a', also with Shift held); one
//! that does not has its scancode with `Keycode.scancode_mask` set, or a
//! value of SDL's own with `Keycode.extended_mask` set.

const std = @import("std");
const c = @import("../c.zig");
const err = @import("../error.zig");
const ownership = @import("../ownership.zig");

const Error = err.Error;

/// A key by its position, as SDL's `SDL_Scancode`. Each value is the USB
/// usage ID of that position. SDL reports values no field names (an
/// unnamed USB usage, the range from 400 SDL hands out at run time), so
/// the enum is open; every value is below `count`.
///
/// SDL's `SDL_SCANCODE_RESERVED` (400, the first value SDL hands out at
/// run time) and `SDL_SCANCODE_COUNT` (512, one past the last value) mark
/// ranges and name no key: they are `reserved` and `count` here, not
/// fields.
pub const Scancode = enum(c.scancode.SDL_Scancode) {
    unknown = c.scancode.SDL_SCANCODE_UNKNOWN,
    a = c.scancode.SDL_SCANCODE_A,
    b = c.scancode.SDL_SCANCODE_B,
    c = c.scancode.SDL_SCANCODE_C,
    d = c.scancode.SDL_SCANCODE_D,
    e = c.scancode.SDL_SCANCODE_E,
    f = c.scancode.SDL_SCANCODE_F,
    g = c.scancode.SDL_SCANCODE_G,
    h = c.scancode.SDL_SCANCODE_H,
    i = c.scancode.SDL_SCANCODE_I,
    j = c.scancode.SDL_SCANCODE_J,
    k = c.scancode.SDL_SCANCODE_K,
    l = c.scancode.SDL_SCANCODE_L,
    m = c.scancode.SDL_SCANCODE_M,
    n = c.scancode.SDL_SCANCODE_N,
    o = c.scancode.SDL_SCANCODE_O,
    p = c.scancode.SDL_SCANCODE_P,
    q = c.scancode.SDL_SCANCODE_Q,
    r = c.scancode.SDL_SCANCODE_R,
    s = c.scancode.SDL_SCANCODE_S,
    t = c.scancode.SDL_SCANCODE_T,
    u = c.scancode.SDL_SCANCODE_U,
    v = c.scancode.SDL_SCANCODE_V,
    w = c.scancode.SDL_SCANCODE_W,
    x = c.scancode.SDL_SCANCODE_X,
    y = c.scancode.SDL_SCANCODE_Y,
    z = c.scancode.SDL_SCANCODE_Z,
    @"1" = c.scancode.SDL_SCANCODE_1,
    @"2" = c.scancode.SDL_SCANCODE_2,
    @"3" = c.scancode.SDL_SCANCODE_3,
    @"4" = c.scancode.SDL_SCANCODE_4,
    @"5" = c.scancode.SDL_SCANCODE_5,
    @"6" = c.scancode.SDL_SCANCODE_6,
    @"7" = c.scancode.SDL_SCANCODE_7,
    @"8" = c.scancode.SDL_SCANCODE_8,
    @"9" = c.scancode.SDL_SCANCODE_9,
    @"0" = c.scancode.SDL_SCANCODE_0,
    @"return" = c.scancode.SDL_SCANCODE_RETURN,
    escape = c.scancode.SDL_SCANCODE_ESCAPE,
    backspace = c.scancode.SDL_SCANCODE_BACKSPACE,
    tab = c.scancode.SDL_SCANCODE_TAB,
    space = c.scancode.SDL_SCANCODE_SPACE,
    minus = c.scancode.SDL_SCANCODE_MINUS,
    equals = c.scancode.SDL_SCANCODE_EQUALS,
    leftbracket = c.scancode.SDL_SCANCODE_LEFTBRACKET,
    rightbracket = c.scancode.SDL_SCANCODE_RIGHTBRACKET,
    backslash = c.scancode.SDL_SCANCODE_BACKSLASH,
    nonushash = c.scancode.SDL_SCANCODE_NONUSHASH,
    semicolon = c.scancode.SDL_SCANCODE_SEMICOLON,
    apostrophe = c.scancode.SDL_SCANCODE_APOSTROPHE,
    grave = c.scancode.SDL_SCANCODE_GRAVE,
    comma = c.scancode.SDL_SCANCODE_COMMA,
    period = c.scancode.SDL_SCANCODE_PERIOD,
    slash = c.scancode.SDL_SCANCODE_SLASH,
    capslock = c.scancode.SDL_SCANCODE_CAPSLOCK,
    f1 = c.scancode.SDL_SCANCODE_F1,
    f2 = c.scancode.SDL_SCANCODE_F2,
    f3 = c.scancode.SDL_SCANCODE_F3,
    f4 = c.scancode.SDL_SCANCODE_F4,
    f5 = c.scancode.SDL_SCANCODE_F5,
    f6 = c.scancode.SDL_SCANCODE_F6,
    f7 = c.scancode.SDL_SCANCODE_F7,
    f8 = c.scancode.SDL_SCANCODE_F8,
    f9 = c.scancode.SDL_SCANCODE_F9,
    f10 = c.scancode.SDL_SCANCODE_F10,
    f11 = c.scancode.SDL_SCANCODE_F11,
    f12 = c.scancode.SDL_SCANCODE_F12,
    printscreen = c.scancode.SDL_SCANCODE_PRINTSCREEN,
    scrolllock = c.scancode.SDL_SCANCODE_SCROLLLOCK,
    pause = c.scancode.SDL_SCANCODE_PAUSE,
    insert = c.scancode.SDL_SCANCODE_INSERT,
    home = c.scancode.SDL_SCANCODE_HOME,
    pageup = c.scancode.SDL_SCANCODE_PAGEUP,
    delete = c.scancode.SDL_SCANCODE_DELETE,
    end = c.scancode.SDL_SCANCODE_END,
    pagedown = c.scancode.SDL_SCANCODE_PAGEDOWN,
    right = c.scancode.SDL_SCANCODE_RIGHT,
    left = c.scancode.SDL_SCANCODE_LEFT,
    down = c.scancode.SDL_SCANCODE_DOWN,
    up = c.scancode.SDL_SCANCODE_UP,
    numlockclear = c.scancode.SDL_SCANCODE_NUMLOCKCLEAR,
    kp_divide = c.scancode.SDL_SCANCODE_KP_DIVIDE,
    kp_multiply = c.scancode.SDL_SCANCODE_KP_MULTIPLY,
    kp_minus = c.scancode.SDL_SCANCODE_KP_MINUS,
    kp_plus = c.scancode.SDL_SCANCODE_KP_PLUS,
    kp_enter = c.scancode.SDL_SCANCODE_KP_ENTER,
    kp_1 = c.scancode.SDL_SCANCODE_KP_1,
    kp_2 = c.scancode.SDL_SCANCODE_KP_2,
    kp_3 = c.scancode.SDL_SCANCODE_KP_3,
    kp_4 = c.scancode.SDL_SCANCODE_KP_4,
    kp_5 = c.scancode.SDL_SCANCODE_KP_5,
    kp_6 = c.scancode.SDL_SCANCODE_KP_6,
    kp_7 = c.scancode.SDL_SCANCODE_KP_7,
    kp_8 = c.scancode.SDL_SCANCODE_KP_8,
    kp_9 = c.scancode.SDL_SCANCODE_KP_9,
    kp_0 = c.scancode.SDL_SCANCODE_KP_0,
    kp_period = c.scancode.SDL_SCANCODE_KP_PERIOD,
    nonusbackslash = c.scancode.SDL_SCANCODE_NONUSBACKSLASH,
    application = c.scancode.SDL_SCANCODE_APPLICATION,
    power = c.scancode.SDL_SCANCODE_POWER,
    kp_equals = c.scancode.SDL_SCANCODE_KP_EQUALS,
    f13 = c.scancode.SDL_SCANCODE_F13,
    f14 = c.scancode.SDL_SCANCODE_F14,
    f15 = c.scancode.SDL_SCANCODE_F15,
    f16 = c.scancode.SDL_SCANCODE_F16,
    f17 = c.scancode.SDL_SCANCODE_F17,
    f18 = c.scancode.SDL_SCANCODE_F18,
    f19 = c.scancode.SDL_SCANCODE_F19,
    f20 = c.scancode.SDL_SCANCODE_F20,
    f21 = c.scancode.SDL_SCANCODE_F21,
    f22 = c.scancode.SDL_SCANCODE_F22,
    f23 = c.scancode.SDL_SCANCODE_F23,
    f24 = c.scancode.SDL_SCANCODE_F24,
    execute = c.scancode.SDL_SCANCODE_EXECUTE,
    help = c.scancode.SDL_SCANCODE_HELP,
    menu = c.scancode.SDL_SCANCODE_MENU,
    select = c.scancode.SDL_SCANCODE_SELECT,
    stop = c.scancode.SDL_SCANCODE_STOP,
    again = c.scancode.SDL_SCANCODE_AGAIN,
    undo = c.scancode.SDL_SCANCODE_UNDO,
    cut = c.scancode.SDL_SCANCODE_CUT,
    copy = c.scancode.SDL_SCANCODE_COPY,
    paste = c.scancode.SDL_SCANCODE_PASTE,
    find = c.scancode.SDL_SCANCODE_FIND,
    mute = c.scancode.SDL_SCANCODE_MUTE,
    volumeup = c.scancode.SDL_SCANCODE_VOLUMEUP,
    volumedown = c.scancode.SDL_SCANCODE_VOLUMEDOWN,
    kp_comma = c.scancode.SDL_SCANCODE_KP_COMMA,
    kp_equalsas400 = c.scancode.SDL_SCANCODE_KP_EQUALSAS400,
    international1 = c.scancode.SDL_SCANCODE_INTERNATIONAL1,
    international2 = c.scancode.SDL_SCANCODE_INTERNATIONAL2,
    international3 = c.scancode.SDL_SCANCODE_INTERNATIONAL3,
    international4 = c.scancode.SDL_SCANCODE_INTERNATIONAL4,
    international5 = c.scancode.SDL_SCANCODE_INTERNATIONAL5,
    international6 = c.scancode.SDL_SCANCODE_INTERNATIONAL6,
    international7 = c.scancode.SDL_SCANCODE_INTERNATIONAL7,
    international8 = c.scancode.SDL_SCANCODE_INTERNATIONAL8,
    international9 = c.scancode.SDL_SCANCODE_INTERNATIONAL9,
    lang1 = c.scancode.SDL_SCANCODE_LANG1,
    lang2 = c.scancode.SDL_SCANCODE_LANG2,
    lang3 = c.scancode.SDL_SCANCODE_LANG3,
    lang4 = c.scancode.SDL_SCANCODE_LANG4,
    lang5 = c.scancode.SDL_SCANCODE_LANG5,
    lang6 = c.scancode.SDL_SCANCODE_LANG6,
    lang7 = c.scancode.SDL_SCANCODE_LANG7,
    lang8 = c.scancode.SDL_SCANCODE_LANG8,
    lang9 = c.scancode.SDL_SCANCODE_LANG9,
    alterase = c.scancode.SDL_SCANCODE_ALTERASE,
    sysreq = c.scancode.SDL_SCANCODE_SYSREQ,
    cancel = c.scancode.SDL_SCANCODE_CANCEL,
    clear = c.scancode.SDL_SCANCODE_CLEAR,
    prior = c.scancode.SDL_SCANCODE_PRIOR,
    return2 = c.scancode.SDL_SCANCODE_RETURN2,
    separator = c.scancode.SDL_SCANCODE_SEPARATOR,
    out = c.scancode.SDL_SCANCODE_OUT,
    oper = c.scancode.SDL_SCANCODE_OPER,
    clearagain = c.scancode.SDL_SCANCODE_CLEARAGAIN,
    crsel = c.scancode.SDL_SCANCODE_CRSEL,
    exsel = c.scancode.SDL_SCANCODE_EXSEL,
    front = c.scancode.SDL_SCANCODE_FRONT,
    kp_00 = c.scancode.SDL_SCANCODE_KP_00,
    kp_000 = c.scancode.SDL_SCANCODE_KP_000,
    thousandsseparator = c.scancode.SDL_SCANCODE_THOUSANDSSEPARATOR,
    decimalseparator = c.scancode.SDL_SCANCODE_DECIMALSEPARATOR,
    currencyunit = c.scancode.SDL_SCANCODE_CURRENCYUNIT,
    currencysubunit = c.scancode.SDL_SCANCODE_CURRENCYSUBUNIT,
    kp_leftparen = c.scancode.SDL_SCANCODE_KP_LEFTPAREN,
    kp_rightparen = c.scancode.SDL_SCANCODE_KP_RIGHTPAREN,
    kp_leftbrace = c.scancode.SDL_SCANCODE_KP_LEFTBRACE,
    kp_rightbrace = c.scancode.SDL_SCANCODE_KP_RIGHTBRACE,
    kp_tab = c.scancode.SDL_SCANCODE_KP_TAB,
    kp_backspace = c.scancode.SDL_SCANCODE_KP_BACKSPACE,
    kp_a = c.scancode.SDL_SCANCODE_KP_A,
    kp_b = c.scancode.SDL_SCANCODE_KP_B,
    kp_c = c.scancode.SDL_SCANCODE_KP_C,
    kp_d = c.scancode.SDL_SCANCODE_KP_D,
    kp_e = c.scancode.SDL_SCANCODE_KP_E,
    kp_f = c.scancode.SDL_SCANCODE_KP_F,
    kp_xor = c.scancode.SDL_SCANCODE_KP_XOR,
    kp_power = c.scancode.SDL_SCANCODE_KP_POWER,
    kp_percent = c.scancode.SDL_SCANCODE_KP_PERCENT,
    kp_less = c.scancode.SDL_SCANCODE_KP_LESS,
    kp_greater = c.scancode.SDL_SCANCODE_KP_GREATER,
    kp_ampersand = c.scancode.SDL_SCANCODE_KP_AMPERSAND,
    kp_dblampersand = c.scancode.SDL_SCANCODE_KP_DBLAMPERSAND,
    kp_verticalbar = c.scancode.SDL_SCANCODE_KP_VERTICALBAR,
    kp_dblverticalbar = c.scancode.SDL_SCANCODE_KP_DBLVERTICALBAR,
    kp_colon = c.scancode.SDL_SCANCODE_KP_COLON,
    kp_hash = c.scancode.SDL_SCANCODE_KP_HASH,
    kp_space = c.scancode.SDL_SCANCODE_KP_SPACE,
    kp_at = c.scancode.SDL_SCANCODE_KP_AT,
    kp_exclam = c.scancode.SDL_SCANCODE_KP_EXCLAM,
    kp_memstore = c.scancode.SDL_SCANCODE_KP_MEMSTORE,
    kp_memrecall = c.scancode.SDL_SCANCODE_KP_MEMRECALL,
    kp_memclear = c.scancode.SDL_SCANCODE_KP_MEMCLEAR,
    kp_memadd = c.scancode.SDL_SCANCODE_KP_MEMADD,
    kp_memsubtract = c.scancode.SDL_SCANCODE_KP_MEMSUBTRACT,
    kp_memmultiply = c.scancode.SDL_SCANCODE_KP_MEMMULTIPLY,
    kp_memdivide = c.scancode.SDL_SCANCODE_KP_MEMDIVIDE,
    kp_plusminus = c.scancode.SDL_SCANCODE_KP_PLUSMINUS,
    kp_clear = c.scancode.SDL_SCANCODE_KP_CLEAR,
    kp_clearentry = c.scancode.SDL_SCANCODE_KP_CLEARENTRY,
    kp_binary = c.scancode.SDL_SCANCODE_KP_BINARY,
    kp_octal = c.scancode.SDL_SCANCODE_KP_OCTAL,
    kp_decimal = c.scancode.SDL_SCANCODE_KP_DECIMAL,
    kp_hexadecimal = c.scancode.SDL_SCANCODE_KP_HEXADECIMAL,
    lctrl = c.scancode.SDL_SCANCODE_LCTRL,
    lshift = c.scancode.SDL_SCANCODE_LSHIFT,
    lalt = c.scancode.SDL_SCANCODE_LALT,
    lgui = c.scancode.SDL_SCANCODE_LGUI,
    rctrl = c.scancode.SDL_SCANCODE_RCTRL,
    rshift = c.scancode.SDL_SCANCODE_RSHIFT,
    ralt = c.scancode.SDL_SCANCODE_RALT,
    rgui = c.scancode.SDL_SCANCODE_RGUI,
    mode = c.scancode.SDL_SCANCODE_MODE,
    sleep = c.scancode.SDL_SCANCODE_SLEEP,
    wake = c.scancode.SDL_SCANCODE_WAKE,
    channel_increment = c.scancode.SDL_SCANCODE_CHANNEL_INCREMENT,
    channel_decrement = c.scancode.SDL_SCANCODE_CHANNEL_DECREMENT,
    media_play = c.scancode.SDL_SCANCODE_MEDIA_PLAY,
    media_pause = c.scancode.SDL_SCANCODE_MEDIA_PAUSE,
    media_record = c.scancode.SDL_SCANCODE_MEDIA_RECORD,
    media_fast_forward = c.scancode.SDL_SCANCODE_MEDIA_FAST_FORWARD,
    media_rewind = c.scancode.SDL_SCANCODE_MEDIA_REWIND,
    media_next_track = c.scancode.SDL_SCANCODE_MEDIA_NEXT_TRACK,
    media_previous_track = c.scancode.SDL_SCANCODE_MEDIA_PREVIOUS_TRACK,
    media_stop = c.scancode.SDL_SCANCODE_MEDIA_STOP,
    media_eject = c.scancode.SDL_SCANCODE_MEDIA_EJECT,
    media_play_pause = c.scancode.SDL_SCANCODE_MEDIA_PLAY_PAUSE,
    media_select = c.scancode.SDL_SCANCODE_MEDIA_SELECT,
    ac_new = c.scancode.SDL_SCANCODE_AC_NEW,
    ac_open = c.scancode.SDL_SCANCODE_AC_OPEN,
    ac_close = c.scancode.SDL_SCANCODE_AC_CLOSE,
    ac_exit = c.scancode.SDL_SCANCODE_AC_EXIT,
    ac_save = c.scancode.SDL_SCANCODE_AC_SAVE,
    ac_print = c.scancode.SDL_SCANCODE_AC_PRINT,
    ac_properties = c.scancode.SDL_SCANCODE_AC_PROPERTIES,
    ac_search = c.scancode.SDL_SCANCODE_AC_SEARCH,
    ac_home = c.scancode.SDL_SCANCODE_AC_HOME,
    ac_back = c.scancode.SDL_SCANCODE_AC_BACK,
    ac_forward = c.scancode.SDL_SCANCODE_AC_FORWARD,
    ac_stop = c.scancode.SDL_SCANCODE_AC_STOP,
    ac_refresh = c.scancode.SDL_SCANCODE_AC_REFRESH,
    ac_bookmarks = c.scancode.SDL_SCANCODE_AC_BOOKMARKS,
    softleft = c.scancode.SDL_SCANCODE_SOFTLEFT,
    softright = c.scancode.SDL_SCANCODE_SOFTRIGHT,
    call = c.scancode.SDL_SCANCODE_CALL,
    endcall = c.scancode.SDL_SCANCODE_ENDCALL,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.scancode.SDL_Scancode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDL_SCANCODE_";
    /// SDL's constants with the prefix and no field here: range markers,
    /// which name no key.
    pub const raw_omitted = .{ "SDL_SCANCODE_RESERVED", "SDL_SCANCODE_COUNT" };

    /// The first value SDL hands out at run time for a key no USB usage
    /// names.
    pub const reserved: Scancode = @fromBackingInt(c.scancode.SDL_SCANCODE_RESERVED);
    /// The number of scancodes: every value is below it, and
    /// `keyboard.getState` has this many keys.
    pub const count: usize = c.scancode.SDL_SCANCODE_COUNT;

    /// The key this position gives with the modifiers of `modstate` held,
    /// by the current keyboard layout. With `key_event` true, it is the key
    /// a key event would report, after `SDL_HINT_KEYCODE_OPTIONS`;
    /// otherwise the layout's plain translation.
    ///
    /// SDL does not make it thread-safe: no other thread may call this or
    /// another layout function (the name lookups, `Keycode.getScancode`)
    /// at the same time, or change the layout by pumping events.
    pub fn getKey(self: Scancode, modstate: Keymod, key_event: bool) Keycode {
        return @fromBackingInt(c.keyboard.SDL_GetKeyFromScancode(@backingInt(self), @backingInt(modstate), key_event));
    }

    /// A name for the position, such as "Left Shift", or "" when SDL has
    /// none (which includes a value past `count`). The names differ by
    /// platform ("Left GUI" on Linux, "Left Windows" on Windows), and two
    /// positions may share one ("Return"), so they suit display, not
    /// storage.
    ///
    /// The string is SDL's: its own table's, or the one `setName` gave it.
    /// It stays valid until `setName` changes this position's name. SDL
    /// does not make it thread-safe, as `getKey` says.
    pub fn getName(self: Scancode) [:0]const u8 {
        return ownership.borrowed(c.keyboard.SDL_GetScancodeName(@backingInt(self))) orelse "";
    }

    /// Gives the position the name `name`, which `getName` then returns.
    /// SDL does not copy it: `name` must stay valid as long as SDL runs, or
    /// until another `setName` of this position. Fails for a value past
    /// `count`. SDL does not make it thread-safe, as `getKey` says.
    pub fn setName(self: Scancode, name: [:0]const u8) Error!void {
        return err.ok(c.keyboard.SDL_SetScancodeName(@backingInt(self), name));
    }

    /// The position whose name is `name`, matched without case, or null
    /// when no position has that name (SDL then sets `lastError`). SDL does
    /// not make it thread-safe, as `getKey` says.
    pub fn getFromName(name: [:0]const u8) ?Scancode {
        const found = c.keyboard.SDL_GetScancodeFromName(name);
        if (found == c.scancode.SDL_SCANCODE_UNKNOWN) return null;
        return @fromBackingInt(found);
    }
};

/// A key by its symbol, as SDL's `SDL_Keycode`. The fields are SDL's named
/// keys; a key that types a character not named here is that character's
/// code point, so the enum is open.
///
/// SDL's `SDLK_EXTENDED_MASK` and `SDLK_SCANCODE_MASK` are bits of a
/// keycode, not keys: they are `extended_mask` and `scancode_mask` here,
/// not fields.
pub const Keycode = enum(c.keycode.SDL_Keycode) {
    unknown = c.keycode.SDLK_UNKNOWN,
    @"return" = c.keycode.SDLK_RETURN,
    escape = c.keycode.SDLK_ESCAPE,
    backspace = c.keycode.SDLK_BACKSPACE,
    tab = c.keycode.SDLK_TAB,
    space = c.keycode.SDLK_SPACE,
    exclaim = c.keycode.SDLK_EXCLAIM,
    dblapostrophe = c.keycode.SDLK_DBLAPOSTROPHE,
    hash = c.keycode.SDLK_HASH,
    dollar = c.keycode.SDLK_DOLLAR,
    percent = c.keycode.SDLK_PERCENT,
    ampersand = c.keycode.SDLK_AMPERSAND,
    apostrophe = c.keycode.SDLK_APOSTROPHE,
    leftparen = c.keycode.SDLK_LEFTPAREN,
    rightparen = c.keycode.SDLK_RIGHTPAREN,
    asterisk = c.keycode.SDLK_ASTERISK,
    plus = c.keycode.SDLK_PLUS,
    comma = c.keycode.SDLK_COMMA,
    minus = c.keycode.SDLK_MINUS,
    period = c.keycode.SDLK_PERIOD,
    slash = c.keycode.SDLK_SLASH,
    @"0" = c.keycode.SDLK_0,
    @"1" = c.keycode.SDLK_1,
    @"2" = c.keycode.SDLK_2,
    @"3" = c.keycode.SDLK_3,
    @"4" = c.keycode.SDLK_4,
    @"5" = c.keycode.SDLK_5,
    @"6" = c.keycode.SDLK_6,
    @"7" = c.keycode.SDLK_7,
    @"8" = c.keycode.SDLK_8,
    @"9" = c.keycode.SDLK_9,
    colon = c.keycode.SDLK_COLON,
    semicolon = c.keycode.SDLK_SEMICOLON,
    less = c.keycode.SDLK_LESS,
    equals = c.keycode.SDLK_EQUALS,
    greater = c.keycode.SDLK_GREATER,
    question = c.keycode.SDLK_QUESTION,
    at = c.keycode.SDLK_AT,
    leftbracket = c.keycode.SDLK_LEFTBRACKET,
    backslash = c.keycode.SDLK_BACKSLASH,
    rightbracket = c.keycode.SDLK_RIGHTBRACKET,
    caret = c.keycode.SDLK_CARET,
    underscore = c.keycode.SDLK_UNDERSCORE,
    grave = c.keycode.SDLK_GRAVE,
    a = c.keycode.SDLK_A,
    b = c.keycode.SDLK_B,
    c = c.keycode.SDLK_C,
    d = c.keycode.SDLK_D,
    e = c.keycode.SDLK_E,
    f = c.keycode.SDLK_F,
    g = c.keycode.SDLK_G,
    h = c.keycode.SDLK_H,
    i = c.keycode.SDLK_I,
    j = c.keycode.SDLK_J,
    k = c.keycode.SDLK_K,
    l = c.keycode.SDLK_L,
    m = c.keycode.SDLK_M,
    n = c.keycode.SDLK_N,
    o = c.keycode.SDLK_O,
    p = c.keycode.SDLK_P,
    q = c.keycode.SDLK_Q,
    r = c.keycode.SDLK_R,
    s = c.keycode.SDLK_S,
    t = c.keycode.SDLK_T,
    u = c.keycode.SDLK_U,
    v = c.keycode.SDLK_V,
    w = c.keycode.SDLK_W,
    x = c.keycode.SDLK_X,
    y = c.keycode.SDLK_Y,
    z = c.keycode.SDLK_Z,
    leftbrace = c.keycode.SDLK_LEFTBRACE,
    pipe = c.keycode.SDLK_PIPE,
    rightbrace = c.keycode.SDLK_RIGHTBRACE,
    tilde = c.keycode.SDLK_TILDE,
    delete = c.keycode.SDLK_DELETE,
    plusminus = c.keycode.SDLK_PLUSMINUS,
    capslock = c.keycode.SDLK_CAPSLOCK,
    f1 = c.keycode.SDLK_F1,
    f2 = c.keycode.SDLK_F2,
    f3 = c.keycode.SDLK_F3,
    f4 = c.keycode.SDLK_F4,
    f5 = c.keycode.SDLK_F5,
    f6 = c.keycode.SDLK_F6,
    f7 = c.keycode.SDLK_F7,
    f8 = c.keycode.SDLK_F8,
    f9 = c.keycode.SDLK_F9,
    f10 = c.keycode.SDLK_F10,
    f11 = c.keycode.SDLK_F11,
    f12 = c.keycode.SDLK_F12,
    printscreen = c.keycode.SDLK_PRINTSCREEN,
    scrolllock = c.keycode.SDLK_SCROLLLOCK,
    pause = c.keycode.SDLK_PAUSE,
    insert = c.keycode.SDLK_INSERT,
    home = c.keycode.SDLK_HOME,
    pageup = c.keycode.SDLK_PAGEUP,
    end = c.keycode.SDLK_END,
    pagedown = c.keycode.SDLK_PAGEDOWN,
    right = c.keycode.SDLK_RIGHT,
    left = c.keycode.SDLK_LEFT,
    down = c.keycode.SDLK_DOWN,
    up = c.keycode.SDLK_UP,
    numlockclear = c.keycode.SDLK_NUMLOCKCLEAR,
    kp_divide = c.keycode.SDLK_KP_DIVIDE,
    kp_multiply = c.keycode.SDLK_KP_MULTIPLY,
    kp_minus = c.keycode.SDLK_KP_MINUS,
    kp_plus = c.keycode.SDLK_KP_PLUS,
    kp_enter = c.keycode.SDLK_KP_ENTER,
    kp_1 = c.keycode.SDLK_KP_1,
    kp_2 = c.keycode.SDLK_KP_2,
    kp_3 = c.keycode.SDLK_KP_3,
    kp_4 = c.keycode.SDLK_KP_4,
    kp_5 = c.keycode.SDLK_KP_5,
    kp_6 = c.keycode.SDLK_KP_6,
    kp_7 = c.keycode.SDLK_KP_7,
    kp_8 = c.keycode.SDLK_KP_8,
    kp_9 = c.keycode.SDLK_KP_9,
    kp_0 = c.keycode.SDLK_KP_0,
    kp_period = c.keycode.SDLK_KP_PERIOD,
    application = c.keycode.SDLK_APPLICATION,
    power = c.keycode.SDLK_POWER,
    kp_equals = c.keycode.SDLK_KP_EQUALS,
    f13 = c.keycode.SDLK_F13,
    f14 = c.keycode.SDLK_F14,
    f15 = c.keycode.SDLK_F15,
    f16 = c.keycode.SDLK_F16,
    f17 = c.keycode.SDLK_F17,
    f18 = c.keycode.SDLK_F18,
    f19 = c.keycode.SDLK_F19,
    f20 = c.keycode.SDLK_F20,
    f21 = c.keycode.SDLK_F21,
    f22 = c.keycode.SDLK_F22,
    f23 = c.keycode.SDLK_F23,
    f24 = c.keycode.SDLK_F24,
    execute = c.keycode.SDLK_EXECUTE,
    help = c.keycode.SDLK_HELP,
    menu = c.keycode.SDLK_MENU,
    select = c.keycode.SDLK_SELECT,
    stop = c.keycode.SDLK_STOP,
    again = c.keycode.SDLK_AGAIN,
    undo = c.keycode.SDLK_UNDO,
    cut = c.keycode.SDLK_CUT,
    copy = c.keycode.SDLK_COPY,
    paste = c.keycode.SDLK_PASTE,
    find = c.keycode.SDLK_FIND,
    mute = c.keycode.SDLK_MUTE,
    volumeup = c.keycode.SDLK_VOLUMEUP,
    volumedown = c.keycode.SDLK_VOLUMEDOWN,
    kp_comma = c.keycode.SDLK_KP_COMMA,
    kp_equalsas400 = c.keycode.SDLK_KP_EQUALSAS400,
    alterase = c.keycode.SDLK_ALTERASE,
    sysreq = c.keycode.SDLK_SYSREQ,
    cancel = c.keycode.SDLK_CANCEL,
    clear = c.keycode.SDLK_CLEAR,
    prior = c.keycode.SDLK_PRIOR,
    return2 = c.keycode.SDLK_RETURN2,
    separator = c.keycode.SDLK_SEPARATOR,
    out = c.keycode.SDLK_OUT,
    oper = c.keycode.SDLK_OPER,
    clearagain = c.keycode.SDLK_CLEARAGAIN,
    crsel = c.keycode.SDLK_CRSEL,
    exsel = c.keycode.SDLK_EXSEL,
    front = c.keycode.SDLK_FRONT,
    kp_00 = c.keycode.SDLK_KP_00,
    kp_000 = c.keycode.SDLK_KP_000,
    thousandsseparator = c.keycode.SDLK_THOUSANDSSEPARATOR,
    decimalseparator = c.keycode.SDLK_DECIMALSEPARATOR,
    currencyunit = c.keycode.SDLK_CURRENCYUNIT,
    currencysubunit = c.keycode.SDLK_CURRENCYSUBUNIT,
    kp_leftparen = c.keycode.SDLK_KP_LEFTPAREN,
    kp_rightparen = c.keycode.SDLK_KP_RIGHTPAREN,
    kp_leftbrace = c.keycode.SDLK_KP_LEFTBRACE,
    kp_rightbrace = c.keycode.SDLK_KP_RIGHTBRACE,
    kp_tab = c.keycode.SDLK_KP_TAB,
    kp_backspace = c.keycode.SDLK_KP_BACKSPACE,
    kp_a = c.keycode.SDLK_KP_A,
    kp_b = c.keycode.SDLK_KP_B,
    kp_c = c.keycode.SDLK_KP_C,
    kp_d = c.keycode.SDLK_KP_D,
    kp_e = c.keycode.SDLK_KP_E,
    kp_f = c.keycode.SDLK_KP_F,
    kp_xor = c.keycode.SDLK_KP_XOR,
    kp_power = c.keycode.SDLK_KP_POWER,
    kp_percent = c.keycode.SDLK_KP_PERCENT,
    kp_less = c.keycode.SDLK_KP_LESS,
    kp_greater = c.keycode.SDLK_KP_GREATER,
    kp_ampersand = c.keycode.SDLK_KP_AMPERSAND,
    kp_dblampersand = c.keycode.SDLK_KP_DBLAMPERSAND,
    kp_verticalbar = c.keycode.SDLK_KP_VERTICALBAR,
    kp_dblverticalbar = c.keycode.SDLK_KP_DBLVERTICALBAR,
    kp_colon = c.keycode.SDLK_KP_COLON,
    kp_hash = c.keycode.SDLK_KP_HASH,
    kp_space = c.keycode.SDLK_KP_SPACE,
    kp_at = c.keycode.SDLK_KP_AT,
    kp_exclam = c.keycode.SDLK_KP_EXCLAM,
    kp_memstore = c.keycode.SDLK_KP_MEMSTORE,
    kp_memrecall = c.keycode.SDLK_KP_MEMRECALL,
    kp_memclear = c.keycode.SDLK_KP_MEMCLEAR,
    kp_memadd = c.keycode.SDLK_KP_MEMADD,
    kp_memsubtract = c.keycode.SDLK_KP_MEMSUBTRACT,
    kp_memmultiply = c.keycode.SDLK_KP_MEMMULTIPLY,
    kp_memdivide = c.keycode.SDLK_KP_MEMDIVIDE,
    kp_plusminus = c.keycode.SDLK_KP_PLUSMINUS,
    kp_clear = c.keycode.SDLK_KP_CLEAR,
    kp_clearentry = c.keycode.SDLK_KP_CLEARENTRY,
    kp_binary = c.keycode.SDLK_KP_BINARY,
    kp_octal = c.keycode.SDLK_KP_OCTAL,
    kp_decimal = c.keycode.SDLK_KP_DECIMAL,
    kp_hexadecimal = c.keycode.SDLK_KP_HEXADECIMAL,
    lctrl = c.keycode.SDLK_LCTRL,
    lshift = c.keycode.SDLK_LSHIFT,
    lalt = c.keycode.SDLK_LALT,
    lgui = c.keycode.SDLK_LGUI,
    rctrl = c.keycode.SDLK_RCTRL,
    rshift = c.keycode.SDLK_RSHIFT,
    ralt = c.keycode.SDLK_RALT,
    rgui = c.keycode.SDLK_RGUI,
    mode = c.keycode.SDLK_MODE,
    sleep = c.keycode.SDLK_SLEEP,
    wake = c.keycode.SDLK_WAKE,
    channel_increment = c.keycode.SDLK_CHANNEL_INCREMENT,
    channel_decrement = c.keycode.SDLK_CHANNEL_DECREMENT,
    media_play = c.keycode.SDLK_MEDIA_PLAY,
    media_pause = c.keycode.SDLK_MEDIA_PAUSE,
    media_record = c.keycode.SDLK_MEDIA_RECORD,
    media_fast_forward = c.keycode.SDLK_MEDIA_FAST_FORWARD,
    media_rewind = c.keycode.SDLK_MEDIA_REWIND,
    media_next_track = c.keycode.SDLK_MEDIA_NEXT_TRACK,
    media_previous_track = c.keycode.SDLK_MEDIA_PREVIOUS_TRACK,
    media_stop = c.keycode.SDLK_MEDIA_STOP,
    media_eject = c.keycode.SDLK_MEDIA_EJECT,
    media_play_pause = c.keycode.SDLK_MEDIA_PLAY_PAUSE,
    media_select = c.keycode.SDLK_MEDIA_SELECT,
    ac_new = c.keycode.SDLK_AC_NEW,
    ac_open = c.keycode.SDLK_AC_OPEN,
    ac_close = c.keycode.SDLK_AC_CLOSE,
    ac_exit = c.keycode.SDLK_AC_EXIT,
    ac_save = c.keycode.SDLK_AC_SAVE,
    ac_print = c.keycode.SDLK_AC_PRINT,
    ac_properties = c.keycode.SDLK_AC_PROPERTIES,
    ac_search = c.keycode.SDLK_AC_SEARCH,
    ac_home = c.keycode.SDLK_AC_HOME,
    ac_back = c.keycode.SDLK_AC_BACK,
    ac_forward = c.keycode.SDLK_AC_FORWARD,
    ac_stop = c.keycode.SDLK_AC_STOP,
    ac_refresh = c.keycode.SDLK_AC_REFRESH,
    ac_bookmarks = c.keycode.SDLK_AC_BOOKMARKS,
    softleft = c.keycode.SDLK_SOFTLEFT,
    softright = c.keycode.SDLK_SOFTRIGHT,
    call = c.keycode.SDLK_CALL,
    endcall = c.keycode.SDLK_ENDCALL,
    left_tab = c.keycode.SDLK_LEFT_TAB,
    level5_shift = c.keycode.SDLK_LEVEL5_SHIFT,
    multi_key_compose = c.keycode.SDLK_MULTI_KEY_COMPOSE,
    lmeta = c.keycode.SDLK_LMETA,
    rmeta = c.keycode.SDLK_RMETA,
    lhyper = c.keycode.SDLK_LHYPER,
    rhyper = c.keycode.SDLK_RHYPER,
    _,

    /// SDL's type, which this one mirrors value for value.
    pub const Raw = c.keycode.SDL_Keycode;
    /// The prefix of the SDL constants that name the values.
    pub const raw_prefix = "SDLK_";
    /// SDL's constants with the prefix and no field here: bits of a
    /// keycode, not keys.
    pub const raw_omitted = .{ "SDLK_EXTENDED_MASK", "SDLK_SCANCODE_MASK" };

    /// The bit set in the keycodes SDL defines for keys that have neither
    /// a character nor a USB usage (`left_tab`, `lmeta`, ...).
    pub const extended_mask: c.keycode.SDL_Keycode = c.keycode.SDLK_EXTENDED_MASK;
    /// The bit set in the keycode of a key that types no character, over
    /// its scancode (`fromScancode`).
    pub const scancode_mask: c.keycode.SDL_Keycode = c.keycode.SDLK_SCANCODE_MASK;

    /// The keycode SDL gives a key that types no character: `position`
    /// with `scancode_mask` set (SDL's `SDL_SCANCODE_TO_KEYCODE`). It does
    /// not consult the layout; `Scancode.getKey` does.
    pub fn fromScancode(position: Scancode) Keycode {
        return @fromBackingInt(c.keycode.SDL_SCANCODE_TO_KEYCODE(@backingInt(position)));
    }

    /// The scancode and modifiers that type this key on the current layout,
    /// the first SDL finds, or null when none does. SDL does not make it
    /// thread-safe, as `Scancode.getKey` says.
    pub fn getScancode(self: Keycode) ?Keystroke {
        var modstate: c.keycode.SDL_Keymod = 0;
        const position = c.keyboard.SDL_GetScancodeFromKey(@backingInt(self), &modstate);
        if (position == c.scancode.SDL_SCANCODE_UNKNOWN) return null;
        return .{ .scancode = @fromBackingInt(position), .modstate = @fromBackingInt(modstate) };
    }

    /// A name for the key: the character it types, upper case where the
    /// layout has one ("A", "É"), or a word ("Return", "Left Shift"); ""
    /// for a key with none. Fails only when SDL cannot allocate the name.
    ///
    /// The string is SDL's. A key with no character gives its scancode's
    /// name, as `Scancode.getName` keeps it; a character's name is SDL's
    /// copy for the calling thread, allocated once per distinct name, which
    /// stays valid until the thread exits or SDL quits on it. SDL does not
    /// make it thread-safe, as `Scancode.getKey` says.
    pub fn getName(self: Keycode) Error![:0]const u8 {
        return std.mem.span(try err.nonNull(c.keyboard.SDL_GetKeyName(@backingInt(self))));
    }

    /// The key whose name is `name`, as `getName` gives names (a single
    /// character is its own key), or null when no key has it (SDL then
    /// sets `lastError`). SDL does not make it thread-safe, as
    /// `Scancode.getKey` says.
    pub fn getFromName(name: [:0]const u8) ?Keycode {
        const found = c.keyboard.SDL_GetKeyFromName(name);
        if (found == c.keycode.SDLK_UNKNOWN) return null;
        return @fromBackingInt(found);
    }
};

/// A key's position and the modifiers held, as `Keycode.getScancode`
/// finds them.
pub const Keystroke = struct {
    /// The key's position.
    scancode: Scancode,
    /// The modifiers held with it.
    modstate: Keymod,
};

/// The modifier keys held, as SDL's `SDL_Keymod`: each key on its side,
/// and the lock keys' states. `ctrl`, `shift`, `alt` and `gui` test
/// either side.
///
/// SDL's `SDL_KMOD_NONE` is no bit, the empty set `.{}`; `SDL_KMOD_CTRL`,
/// `SDL_KMOD_SHIFT`, `SDL_KMOD_ALT` and `SDL_KMOD_GUI` are both sides of a
/// modifier, two bits, which the methods of those names test.
pub const Keymod = packed struct(c.keycode.SDL_Keymod) {
    /// Left Shift.
    lshift: bool = false,
    /// Right Shift.
    rshift: bool = false,
    /// The Level 5 Shift key.
    level5: bool = false,
    reserved_3_5: u3 = 0,
    /// Left Ctrl.
    lctrl: bool = false,
    /// Right Ctrl.
    rctrl: bool = false,
    /// Left Alt (Option on a Mac).
    lalt: bool = false,
    /// Right Alt (Option on a Mac, AltGr on some layouts).
    ralt: bool = false,
    /// Left GUI (Windows, Command).
    lgui: bool = false,
    /// Right GUI (Windows, Command).
    rgui: bool = false,
    /// Num Lock is on.
    num: bool = false,
    /// Caps Lock is on.
    caps: bool = false,
    /// AltGr is held.
    mode: bool = false,
    /// Scroll Lock is on.
    scroll: bool = false,

    /// SDL's type, which this one mirrors bit for bit.
    pub const Raw = c.keycode.SDL_Keymod;
    /// The prefix of the SDL constants that name the flags.
    pub const raw_prefix = "SDL_KMOD_";
    /// SDL's constants with the prefix and no field here: no bit, and the
    /// two-bit sets the methods below test.
    pub const raw_omitted = .{ "SDL_KMOD_NONE", "SDL_KMOD_CTRL", "SDL_KMOD_SHIFT", "SDL_KMOD_ALT", "SDL_KMOD_GUI" };

    /// Whether either Ctrl is held (`SDL_KMOD_CTRL`).
    pub fn ctrl(self: Keymod) bool {
        return self.lctrl or self.rctrl;
    }

    /// Whether either Shift is held (`SDL_KMOD_SHIFT`).
    pub fn shift(self: Keymod) bool {
        return self.lshift or self.rshift;
    }

    /// Whether either Alt is held (`SDL_KMOD_ALT`).
    pub fn alt(self: Keymod) bool {
        return self.lalt or self.ralt;
    }

    /// Whether either GUI key is held (`SDL_KMOD_GUI`).
    pub fn gui(self: Keymod) bool {
        return self.lgui or self.rgui;
    }
};
