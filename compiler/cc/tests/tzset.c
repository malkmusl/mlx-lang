// The local zone follows $TZ: tzset reads it again and sets tzname,
// timezone and daylight; localtime and mktime (as if tzset ran first)
// take a changed $TZ too. mlxlibc read the zone once: timezone 0,
// daylight 0, tzname UTC/UTC, and New York's time after TZ=Asia/Tokyo.
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static void zone(const char *name) {
    setenv("TZ", name, 1);
    tzset();
    printf("%s: timezone %ld, daylight %d, tzname %s/%s\n", name, timezone, daylight, tzname[0], tzname[1]);
}

// (Tokyo: glibc takes daylight and tzname[1] from the zone file's last
// daylight saving type, JDT of 1951; mlxlibc from its rule, which has
// none. Its offset is the same.)
static void zoneOffset(const char *name) {
    setenv("TZ", name, 1);
    tzset();
    printf("%s: timezone %ld, tzname[0] %s\n", name, timezone, tzname[0]);
}

static void at(const char *what, time_t when) {
    struct tm tm;
    localtime_r(&when, &tm);
    printf("  %s: %02d:%02d, isdst %d, gmtoff %ld\n", what, tm.tm_hour, tm.tm_min, tm.tm_isdst, tm.tm_gmtoff);
}

int main(void) {
    const time_t summer = 1719835200; // 2024-07-01 12:00 UTC
    const time_t winter = 1705320000; // 2024-01-15 12:00 UTC
    zone("America/New_York");
    at("summer", summer);
    at("winter", winter);
    zoneOffset("Asia/Tokyo");
    at("summer", summer);
    zone("Europe/Berlin");
    at("summer", summer);
    zone("UTC");
    at("summer", summer);

    // localtime and mktime without tzset.
    setenv("TZ", "Australia/Sydney", 1);
    struct tm *local = localtime(&summer);
    printf("localtime after TZ=Australia/Sydney: %02d:%02d, gmtoff %ld\n", local->tm_hour, local->tm_min, local->tm_gmtoff);
    setenv("TZ", "Europe/Berlin", 1);
    struct tm noon = {0};
    noon.tm_year = 124;
    noon.tm_mon = 6;
    noon.tm_mday = 1;
    noon.tm_hour = 12;
    noon.tm_isdst = -1;
    printf("mktime after TZ=Europe/Berlin: %ld\n", (long)mktime(&noon));
    return 0;
}
