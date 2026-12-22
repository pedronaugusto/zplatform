/* Linked into every C tool the build runs (build/linux.zig, `cTool`), on a
 * Windows host only.
 *
 * There the C library writes "\r\n" for each "\n" to standard output and to a
 * file opened with "w", so the headers the tools write would differ from the
 * ones they write on every other host. This turns that off before `main` runs,
 * for the tool's own streams and for each file it opens. */
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>

__attribute__((constructor)) static void binary_output(void)
{
    if (_set_fmode(_O_BINARY) != 0 || _setmode(_fileno(stdout), _O_BINARY) == -1) {
        fputs("cannot write standard output as binary\n", stderr);
        exit(1);
    }
}
#endif
