/* Descriptors beyond the first 64 in mlxlibc on brixOS
   (tools/check_brix_libc.sh; docs/internals/threads/SMART-THREADS.md,
   step K6): a process's table has 4,095 slots, and the C library's
   descriptors are their numbers.
     - 500 opens: each a higher number than the one before (the lowest
       free one: a program begins with a free descriptor or two among
       those it was given), all of them below 520; a read through one
       past 255;
     - pipe2 with O_NONBLOCK there: F_GETFL says so and a read of the
       empty pipe says EAGAIN (the library's own flag, a bit a
       descriptor);
     - dup2 to descriptor 3000 (one call, whatever lies between), to
       itself, and past the table (EBADF); O_NONBLOCK goes with a copy
       and not with what takes a descriptor's place;
     - fcntl's F_DUPFD from 700: the lowest free descriptor from there
       on, and the copies below it (nearly 200) given back;
     - getrlimit's RLIMIT_NOFILE and sysconf's _SC_OPEN_MAX: 4,095;
     - close_range from the seventeenth of them on closes all above:
       the next open is that descriptor again.
   Prints "descriptors ok" and exits 0; on a failure, what failed. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

/* (mlx-cc's headers have none of these yet; mlxlibc exports them.) */
int pipe2(int descriptors[2], int flags);
int close_range(unsigned first, unsigned last, unsigned flags);
struct limit { unsigned long now, most; };
int getrlimit(int resource, struct limit* limit);

static int failures;
#define CHECK(condition, ...) do { if (!(condition)) { printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static int opened[500];

int main(void)
{
    const char* path = "/system/programs/libmlxc.so.1";
    unsigned char bytes[8];
    int count = 0;
    int previous = 2;
    while (count < 500) {
        int next = open(path, O_RDONLY);
        if (next <= previous) {
            printf("open %d gave %d after %d\n", count, next, previous);
            failures++;
            break;
        }
        opened[count] = next;
        previous = next;
        count++;
    }
    int first = opened[0];
    int last = opened[499];
    CHECK(count == 500 && last < 520, "500 opens end at descriptor %d", last);
    int high = opened[400];
    CHECK(high > 255 && read(high, bytes, 4) == 4 && bytes[0] == 0x7f && bytes[1] == 'E' && bytes[2] == 'L' && bytes[3] == 'F', "read of descriptor %d", high);
    if (failures == 0) printf("500 opens, each a higher descriptor; a read through one past 255 ok\n");

    int before = failures;
    int ends[2] = { -1, -1 };
    CHECK(pipe2(ends, O_NONBLOCK) == 0 && ends[0] == last + 1 && ends[1] == last + 2, "pipe2 gave %d and %d after %d", ends[0], ends[1], last);
    CHECK((fcntl(ends[0], F_GETFL) & O_NONBLOCK) != 0, "F_GETFL of descriptor %d has no O_NONBLOCK", ends[0]);
    errno = 0;
    CHECK(read(ends[0], bytes, 1) == -1 && errno == EAGAIN, "read of the empty pipe: errno %d (not EAGAIN)", errno);
    CHECK(write(ends[1], "x", 1) == 1 && read(ends[0], bytes, 1) == 1 && bytes[0] == 'x', "a byte through the pipe");
    if (failures == before) printf("pipe2 O_NONBLOCK past descriptor 500: EAGAIN, a byte ok\n");

    before = failures;
    errno = 0;
    CHECK(dup2(first, 3000) == 3000, "dup2 to 3000: errno %d", errno);
    CHECK(read(3000, bytes, 4) == 4 && bytes[1] == 'E', "read of descriptor 3000");
    CHECK(dup2(3000, 3000) == 3000, "dup2 to itself");
    errno = 0;
    CHECK(dup2(first, 4095) == -1 && errno == EBADF, "dup2 past the table: errno %d (not EBADF)", errno);
    CHECK(dup2(ends[0], 3001) == 3001 && (fcntl(3001, F_GETFL) & O_NONBLOCK) != 0, "dup2 of the pipe's end keeps O_NONBLOCK");
    CHECK(dup2(first, 3001) == 3001 && (fcntl(3001, F_GETFL) & O_NONBLOCK) == 0, "dup2 of a file over it drops O_NONBLOCK");
    if (failures == before) printf("dup2 to descriptor 3000, to itself, past the table ok\n");

    before = failures;
    int from = fcntl(first, F_DUPFD, 700);
    CHECK(from == 700, "F_DUPFD from 700 gave %d", from);
    int next = open(path, O_RDONLY);
    CHECK(next == last + 3, "the copies below were not given back: open gave %d, not %d", next, last + 3);
    if (failures == before) printf("F_DUPFD from 700, the copies below given back ok\n");

    before = failures;
    struct limit limit = { 0, 0 };
    CHECK(getrlimit(7, &limit) == 0 && limit.now == 4095 && limit.most == 4095, "RLIMIT_NOFILE says %lu and %lu", limit.now, limit.most);
    CHECK(sysconf(4) == 4095, "_SC_OPEN_MAX says %ld", sysconf(4));
    /* (From the seventeenth open on: what the program was given, its
       directory among it, is in the descriptors below 16 and stays.) */
    CHECK(close_range((unsigned)opened[16], ~0u, 0) == 0, "close_range");
    int again = open(path, O_RDONLY);
    CHECK(again == opened[16], "after close_range an open gave %d, not %d", again, opened[16]);
    CHECK(read(opened[15], bytes, 1) == 1, "close_range closed descriptor %d, below its first", opened[15]);
    errno = 0;
    CHECK(read(3000, bytes, 1) == -1 && errno == EBADF, "descriptor 3000 is still open after close_range");
    CHECK(read(700, bytes, 1) == -1, "descriptor 700 is still open after close_range");
    if (failures == before) printf("RLIMIT_NOFILE, close_range over all of them ok\n");

    if (failures == 0) printf("descriptors ok\n");
    return failures == 0 ? 0 : 1;
}
