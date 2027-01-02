/* The port's half of the SDL that ci/given_sdl.zig runs over. It compiles only
   with the configuration, the headers and the revision `commonSdl` gives, and
   with the key its build script set. */
#include "SDL_build_config.h"
#include <SDL3/SDL.h>
#include <SDL3/SDL_revision.h>
#include <stdlib.h>

#ifndef SDL_THREADS_DISABLED
#error "the port's key is not in SDL_build_config.h"
#endif
#ifndef SDL_VIDEO_DRIVER_DUMMY
#error "a key every system shares is not in SDL_build_config.h"
#endif

/* SDL's files define each function under this name, and its dynamic API gives
   it the public one. `abort` is the C library's, which every SDL needs. */
extern Uint32 SDL_crc32_REAL(Uint32 crc, const void *data, size_t len);
Uint32 SDL_crc32(Uint32 crc, const void *data, size_t len)
{
    if (!data && len > 0) abort();
    return SDL_crc32_REAL(crc, data, len);
}

int SDL_GetVersion(void) { return SDL_VERSION; }
const char *SDL_GetRevision(void) { return SDL_REVISION; }
