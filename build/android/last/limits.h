/* The last limits.h of the ABI check's search path for Android, after the
   NDK's. The NDK's asks for the next one (`#include_next`), for a compiler that
   keeps its own behind the system's. Zig's is before it, and the next one would
   be that of the host's C library. */
