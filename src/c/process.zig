//! SDL_process.h, SDL 3.4.22.
const SDL_IOStream = @import("iostream.zig").SDL_IOStream;
const SDL_PropertiesID = @import("properties.zig").SDL_PropertiesID;
const CEnum = @import("enum.zig").CEnum;

pub const SDL_Process = opaque {};

pub extern fn SDL_CreateProcess(args: ?[*:null]const ?[*:0]const u8, pipe_stdio: bool) ?*SDL_Process;

pub const SDL_ProcessIO = CEnum;
pub const SDL_PROCESS_STDIO_INHERITED: SDL_ProcessIO = 0;
pub const SDL_PROCESS_STDIO_NULL: SDL_ProcessIO = 1;
pub const SDL_PROCESS_STDIO_APP: SDL_ProcessIO = 2;
pub const SDL_PROCESS_STDIO_REDIRECT: SDL_ProcessIO = 3;

pub extern fn SDL_CreateProcessWithProperties(props: SDL_PropertiesID) ?*SDL_Process;

pub const SDL_PROP_PROCESS_CREATE_ARGS_POINTER = "SDL.process.create.args";
pub const SDL_PROP_PROCESS_CREATE_ENVIRONMENT_POINTER = "SDL.process.create.environment";
pub const SDL_PROP_PROCESS_CREATE_WORKING_DIRECTORY_STRING = "SDL.process.create.working_directory";
pub const SDL_PROP_PROCESS_CREATE_STDIN_NUMBER = "SDL.process.create.stdin_option";
pub const SDL_PROP_PROCESS_CREATE_STDIN_POINTER = "SDL.process.create.stdin_source";
pub const SDL_PROP_PROCESS_CREATE_STDOUT_NUMBER = "SDL.process.create.stdout_option";
pub const SDL_PROP_PROCESS_CREATE_STDOUT_POINTER = "SDL.process.create.stdout_source";
pub const SDL_PROP_PROCESS_CREATE_STDERR_NUMBER = "SDL.process.create.stderr_option";
pub const SDL_PROP_PROCESS_CREATE_STDERR_POINTER = "SDL.process.create.stderr_source";
pub const SDL_PROP_PROCESS_CREATE_STDERR_TO_STDOUT_BOOLEAN = "SDL.process.create.stderr_to_stdout";
pub const SDL_PROP_PROCESS_CREATE_BACKGROUND_BOOLEAN = "SDL.process.create.background";
pub const SDL_PROP_PROCESS_CREATE_CMDLINE_STRING = "SDL.process.create.cmdline";

pub extern fn SDL_GetProcessProperties(process: ?*SDL_Process) SDL_PropertiesID;

pub const SDL_PROP_PROCESS_PID_NUMBER = "SDL.process.pid";
pub const SDL_PROP_PROCESS_STDIN_POINTER = "SDL.process.stdin";
pub const SDL_PROP_PROCESS_STDOUT_POINTER = "SDL.process.stdout";
pub const SDL_PROP_PROCESS_STDERR_POINTER = "SDL.process.stderr";
pub const SDL_PROP_PROCESS_BACKGROUND_BOOLEAN = "SDL.process.background";

pub extern fn SDL_ReadProcess(process: ?*SDL_Process, datasize: ?*usize, exitcode: ?*c_int) ?*anyopaque;
pub extern fn SDL_GetProcessInput(process: ?*SDL_Process) ?*SDL_IOStream;
pub extern fn SDL_GetProcessOutput(process: ?*SDL_Process) ?*SDL_IOStream;
pub extern fn SDL_KillProcess(process: ?*SDL_Process, force: bool) bool;
pub extern fn SDL_WaitProcess(process: ?*SDL_Process, block: bool, exitcode: ?*c_int) bool;
pub extern fn SDL_DestroyProcess(process: ?*SDL_Process) void;
