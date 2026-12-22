/* What ThreadSanitizer's run of the tests leaves out of its reports, by the
 * library or the function at fault. Its runtime calls this function as it starts,
 * before anything may be instrumented. build.zig compiles the file into the
 * test programs of that run alone. */

#if defined(__APPLE__)
__attribute__((visibility("default"), weak))
#endif
__attribute__((no_sanitize("thread"), used))
const char *__tsan_default_suppressions(void)
{
    return
        /* libdbus takes two locks of one connection in one order as it sends
         * and in the other as it removes a filter, on one thread here. Both
         * are its own. */
        "deadlock:libdbus-1.so.3\n"
        /* SDL takes the log's lock and then the hints' here, and the other way
         * round where its own watcher of SDL_LOGGING calls it (UPSTREAM.md). */
        "deadlock:SDL_ResetLogPriorities\n"
        /* On Linux, SDL stops HIDAPI's libusb thread with a plain int that the
         * thread reads with no lock (UPSTREAM.md). Only a race this function
         * is itself one side of. */
        "race_top:^stop_event_thread$\n";
}
