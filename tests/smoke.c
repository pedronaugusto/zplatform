/* zplatform smoke test: SDL built from source starts, draws, plays and quits.
 *
 * It runs headless: the offscreen video driver, the software renderer and the
 * dummy audio driver. It prints nothing on success; on failure it prints
 * SDL_GetError() and exits 1. */

#include <SDL3/SDL.h>
#include <stdio.h>

/* The headers must be the pinned SDL's, not another copy on the system. */
#if SDL_MAJOR_VERSION != 3 || SDL_MINOR_VERSION != 4 || SDL_MICRO_VERSION != 22
#error "smoke.c was compiled against headers that are not SDL 3.4.22"
#endif

static int fail(const char *what)
{
    fprintf(stderr, "smoke: %s: %s\n", what, SDL_GetError());
    SDL_Quit();
    return 1;
}

int main(int argc, char **argv)
{
    (void)argc;
    (void)argv;

    if (!SDL_SetHint(SDL_HINT_VIDEO_DRIVER, "offscreen")) {
        return fail("SDL_SetHint(video driver)");
    }
    if (!SDL_SetHint(SDL_HINT_AUDIO_DRIVER, "dummy")) {
        return fail("SDL_SetHint(audio driver)");
    }
    if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_EVENTS | SDL_INIT_AUDIO)) {
        return fail("SDL_Init");
    }

    /* And the library must be the pinned SDL's too. */
    const int version = SDL_GetVersion();
    if (version != SDL_VERSIONNUM(3, 4, 22)) {
        SDL_SetError("SDL_GetVersion() is %d, expected %d", version, SDL_VERSIONNUM(3, 4, 22));
        return fail("version");
    }

    /* A window that asks for no graphics API gets SDL_WINDOW_OPENGL on macOS,
     * whatever the video driver (SDL_DefaultGraphicsBackends, SDL_video.c:287).
     * The offscreen driver does OpenGL through EGL, which macOS does not have,
     * so that window would fail. The external-graphics-context property is
     * SDL's way to skip that default; the software renderer draws into the
     * window's framebuffer either way. */
    const SDL_PropertiesID props = SDL_CreateProperties();
    if (!props) {
        return fail("SDL_CreateProperties");
    }
    SDL_SetStringProperty(props, SDL_PROP_WINDOW_CREATE_TITLE_STRING, "zplatform smoke");
    SDL_SetNumberProperty(props, SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, 64);
    SDL_SetNumberProperty(props, SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, 64);
    SDL_SetBooleanProperty(props, SDL_PROP_WINDOW_CREATE_EXTERNAL_GRAPHICS_CONTEXT_BOOLEAN, true);
    SDL_Window *window = SDL_CreateWindowWithProperties(props);
    SDL_DestroyProperties(props);
    if (!window) {
        return fail("SDL_CreateWindowWithProperties");
    }
    SDL_Renderer *renderer = SDL_CreateRenderer(window, "software");
    if (!renderer) {
        return fail("SDL_CreateRenderer");
    }
    if (!SDL_SetRenderDrawColor(renderer, 0x20, 0x40, 0x80, 0xff) || !SDL_RenderClear(renderer)) {
        return fail("clear");
    }
    SDL_Surface *pixels = SDL_RenderReadPixels(renderer, NULL);
    if (!pixels) {
        return fail("SDL_RenderReadPixels");
    }
    Uint8 r = 0, g = 0, b = 0, a = 0;
    if (!SDL_ReadSurfacePixel(pixels, 32, 32, &r, &g, &b, &a)) {
        SDL_DestroySurface(pixels);
        return fail("SDL_ReadSurfacePixel");
    }
    SDL_DestroySurface(pixels);
    if (r != 0x20 || g != 0x40 || b != 0x80) {
        SDL_SetError("pixel (32, 32) is %02x%02x%02x, expected 204080", r, g, b);
        return fail("read back");
    }

    const SDL_AudioSpec spec = { SDL_AUDIO_F32, 2, 48000 };
    SDL_AudioStream *stream = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, NULL, NULL);
    if (!stream) {
        return fail("SDL_OpenAudioDeviceStream");
    }
    if (!SDL_ResumeAudioStreamDevice(stream)) {
        return fail("SDL_ResumeAudioStreamDevice");
    }

    const Uint32 type = SDL_RegisterEvents(1);
    if (type == 0) {
        return fail("SDL_RegisterEvents");
    }
    SDL_Event event;
    SDL_zero(event);
    event.type = type;
    event.user.code = 42;
    if (!SDL_PushEvent(&event)) {
        return fail("SDL_PushEvent");
    }
    bool seen = false;
    SDL_Event polled;
    while (SDL_PollEvent(&polled)) {
        if (polled.type == type && polled.user.code == 42) {
            seen = true;
        }
    }
    if (!seen) {
        SDL_SetError("the pushed user event was not polled");
        return fail("events");
    }

    SDL_DestroyAudioStream(stream);
    SDL_DestroyRenderer(renderer);
    SDL_DestroyWindow(window);
    SDL_Quit();
    return 0;
}
