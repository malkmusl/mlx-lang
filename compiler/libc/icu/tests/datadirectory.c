/* Where the library finds cldr.dat when the program leaves the directory
   it started in (tools/check_unicode.sh runs it with a relative
   LD_LIBRARY_PATH, so the loader's path of libmlxunicode.so, dladdr's,
   is relative too): the program changes to the directory its argument
   names before the first lookup, and the data is found beside the
   library all the same (/proc/self/maps after the loader's path). Prints
   the name of German in French and the lookup's status. */
#include <stdio.h>
#include <unistd.h>
#include <unicode/uldnames.h>
#include <unicode/ustring.h>

int main(int argc, char **argv)
{
    if (argc > 1 && chdir(argv[1]) != 0)
        return 2;
    UErrorCode status = U_ZERO_ERROR;
    ULocaleDisplayNames *names = uldn_open("fr", ULDN_STANDARD_NAMES, &status);
    UChar name[64];
    int32_t length = uldn_localeDisplayName(names, "de", name, 64, &status);
    char text[128];
    UErrorCode converted = U_ZERO_ERROR;
    text[0] = 0;
    if (U_SUCCESS(status))
        u_strToUTF8(text, sizeof text, NULL, name, length, &converted);
    printf("%s %s\n", text, u_errorName(status));
    uldn_close(names);
    return 0;
}
