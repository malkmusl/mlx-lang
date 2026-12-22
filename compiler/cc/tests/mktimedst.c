// mktime takes tm_isdst: positive, the time given is daylight saving
// time; zero, standard time; negative, whichever is in force. In Berlin,
// 12:00 standard time on 1 July is 13:00 daylight time, 12:00 daylight
// time on 15 January is 11:00 standard time, and the hour that comes
// twice on 27 October is told apart. mlxlibc ignored tm_isdst: an hour
// off.
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static void try(const char *what, int month, int day, int hour, int minute, int isdst) {
    struct tm tm = {0};
    tm.tm_year = 124;
    tm.tm_mon = month - 1;
    tm.tm_mday = day;
    tm.tm_hour = hour;
    tm.tm_min = minute;
    tm.tm_isdst = isdst;
    long seconds = (long)mktime(&tm);
    printf("%s, isdst %d: %ld, then %02d:%02d isdst %d\n", what, isdst, seconds, tm.tm_hour, tm.tm_min, tm.tm_isdst);
}

int main(void) {
    setenv("TZ", "Europe/Berlin", 1);
    tzset();
    for (int isdst = -1; isdst <= 1; isdst++) try("1 July 12:00", 7, 1, 12, 0, isdst);
    for (int isdst = -1; isdst <= 1; isdst++) try("15 January 12:00", 1, 15, 12, 0, isdst);
    try("27 October 02:30", 10, 27, 2, 30, 0);
    try("27 October 02:30", 10, 27, 2, 30, 1);
    return 0;
}
