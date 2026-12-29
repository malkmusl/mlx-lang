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
     - a closed descriptor: dup2 to itself, F_GETFD and F_GETFL say
       EBADF; dup3 of a descriptor to itself says EINVAL;
     - fcntl's F_DUPFD from 700: the lowest free descriptor from there
       on, and the copies below it (nearly 200) given back; from past
       the table EINVAL;
     - poll of 100 descriptors (one native wait takes 64): the ready one
       at the end, a deadline with none ready, a byte that comes while
       it waits, a closed one; an entry of -1 waits as if it were not
       there, a state nobody asked for is not told; select over them,
       and over a closed one (EBADF);
     - fopen, opendir and mmap through descriptors there; mmap of a
       file opened only to be written says EACCES;
     - getrlimit's RLIMIT_NOFILE and sysconf's _SC_OPEN_MAX: 4,095;
     - a program this one's child becomes has descriptor 3000, and its
       close_range closes it there;
     - close_range from the seventeenth of them on closes all above:
       the next open is that descriptor again.
   Prints "descriptors ok" and exits 0; on a failure, what failed. */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

/* (mlx-cc's headers have none of these yet; mlxlibc exports them.) */
int pipe2(int descriptors[2], int flags);
int dup3(int from, int to, int flags);
struct span { long seconds, microseconds; };
int select(int count, unsigned long* reads, unsigned long* writes, unsigned long* excepts, struct span* limit);
int close_range(unsigned first, unsigned last, unsigned flags);
struct limit { unsigned long now, most; };
int getrlimit(int resource, struct limit* limit);

static int failures;
#define CHECK(condition, ...) do { if (!(condition)) { printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static int opened[500];

static long milliseconds(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

/* What the child's program does ("cdescriptors inherited"): descriptor
   3000 is its parent's; close_range closes it with the rest. */
static int inherited(void)
{
    unsigned char bytes[4];
    if (pread(3000, bytes, 4, 0) != 4 || bytes[1] != 'E') return 2;
    if (close_range(3, ~0u, 0) != 0) return 3;
    errno = 0;
    if (pread(3000, bytes, 4, 0) != -1 || errno != EBADF) return 4;
    return open("/system/programs/libmlxc.so.1", O_RDONLY) == 3 ? 0 : 5;
}

#define MANY 100
static struct pollfd many[MANY];

/* `many`: copies of the empty pipe's read end, none told yet. */
static void unready(int reader)
{
    for (int k = 0; k < MANY; k++) {
        if (many[k].fd <= 0) many[k].fd = dup(reader);
        many[k].events = POLLIN;
        many[k].revents = 0x7fff;
    }
}

static int told(void)
{
    int count = 0;
    for (int k = 0; k < MANY; k++) count += many[k].revents != 0;
    return count;
}

static void member(unsigned long* set, int descriptor) { set[descriptor / 64] |= 1ul << (descriptor % 64); }

static int isMember(const unsigned long* set, int descriptor) { return (int)(set[descriptor / 64] >> (descriptor % 64) & 1); }

static void polls(int reader, int writer)
{
    int before = failures;
    int other[2] = { -1, -1 };
    unsigned char byte;
    CHECK(pipe2(other, 0) == 0, "a second pipe");
    unready(reader);
    int place = many[MANY - 1].fd;
    many[MANY - 1].fd = other[0];
    long start = milliseconds();
    int ready = poll(many, MANY, 60);
    long took = milliseconds() - start;
    CHECK(ready == 0 && told() == 0 && took >= 59, "poll of 100, none ready: %d, %d told, after %ld ms", ready, told(), took);
    CHECK(write(other[1], "y", 1) == 1, "a byte into the second pipe");
    unready(reader);
    ready = poll(many, MANY, 5000);
    CHECK(ready == 1 && told() == 1 && many[MANY - 1].revents == POLLIN, "poll of 100, the last ready: %d, %d told, revents %d", ready, told(), many[MANY - 1].revents);
    CHECK(read(other[0], &byte, 1) == 1 && byte == 'y', "the byte of the second pipe");
    int child = fork();
    if (child == 0) {
        struct timespec pause = { 0, 80000000 };
        nanosleep(&pause, 0);
        _exit(write(other[1], "z", 1) == 1 ? 0 : 1);
    }
    unready(reader);
    start = milliseconds();
    ready = poll(many, MANY, 60000);
    took = milliseconds() - start;
    CHECK(ready == 1 && told() == 1 && many[MANY - 1].revents == POLLIN && took < 30000, "poll of 100, the last ready while it waits: %d, %d told, after %ld ms", ready, told(), took);
    int status = -1;
    CHECK(waitpid(child, &status, 0) == child && status == 0, "the child that writes: %d", status);
    CHECK(read(other[0], &byte, 1) == 1 && byte == 'z', "the child's byte");
    unready(reader);
    many[80].fd = 2999;
    ready = poll(many, MANY, 60000);
    CHECK(ready == 1 && told() == 1 && many[80].revents == POLLNVAL, "poll of 100, a closed one: %d, %d told, revents %d", ready, told(), many[80].revents);
    if (failures == before) printf("poll of 100 descriptors: none, the last, one that comes, a closed one ok\n");

    before = failures;
    many[80].fd = -1;
    struct pollfd few[3] = { { -1, POLLIN, 7 }, { reader, POLLIN, 7 }, { writer, POLLIN, 7 } };
    start = milliseconds();
    ready = poll(few, 3, 60);
    took = milliseconds() - start;
    CHECK(ready == 0 && few[0].revents == 0 && few[1].revents == 0 && few[2].revents == 0 && took >= 59, "poll with an entry of -1 and a state not asked for: %d (%d %d %d) after %ld ms", ready, few[0].revents, few[1].revents, few[2].revents, took);
    few[2].events = POLLOUT;
    ready = poll(few, 3, 5000);
    CHECK(ready == 1 && few[2].revents == POLLOUT, "poll with an entry of -1, the third ready: %d, revents %d", ready, few[2].revents);
    if (failures == before) printf("poll with an entry of -1, a state nobody asked for ok\n");

    before = failures;
    unsigned long readers[16];
    unsigned long writers[16];
    memset(readers, 0, sizeof readers);
    memset(writers, 0, sizeof writers);
    int highest = other[0];
    for (int k = 0; k < MANY - 1; k++) {
        if (many[k].fd < 0) continue;
        member(readers, many[k].fd);
        if (many[k].fd > highest) highest = many[k].fd;
    }
    member(readers, other[0]);
    CHECK(write(other[1], "s", 1) == 1, "a byte into the second pipe");
    struct span limit = { 5, 0 };
    ready = select(highest + 1, readers, writers, 0, &limit);
    int members = 0;
    for (int k = 0; k <= highest; k++) members += isMember(readers, k);
    CHECK(ready == 1 && members == 1 && isMember(readers, other[0]), "select of 99, one ready: %d, %d members", ready, members);
    CHECK(read(other[0], &byte, 1) == 1 && byte == 's', "the byte select told of");
    memset(readers, 0, sizeof readers);
    member(readers, 999);
    limit.seconds = 5;
    errno = 0;
    ready = select(1000, readers, 0, 0, &limit);
    CHECK(ready == -1 && errno == EBADF, "select of a closed descriptor: %d, errno %d", ready, errno);
    if (failures == before) printf("select of 99 descriptors past the first 500, of a closed one ok\n");
    for (int k = 0; k < MANY - 1; k++) if (many[k].fd >= 0) close(many[k].fd);
    close(place);
    close(other[0]);
    close(other[1]);
}

static void library(const char* path)
{
    int before = failures;
    char bytes[4] = { 0, 0, 0, 0 };
    FILE* file = fopen(path, "r");
    CHECK(file != 0 && fileno(file) > 500 && fread(bytes, 1, 4, file) == 4 && bytes[1] == 'E', "fopen past descriptor 500");
    if (file != 0) CHECK(fclose(file) == 0, "fclose");
    DIR* directory = opendir("/system/programs");
    int entries = 0;
    if (directory != 0) while (readdir(directory) != 0) entries++;
    CHECK(directory != 0 && entries > 3, "opendir past descriptor 500: %d entries", entries);
    if (directory != 0) closedir(directory);
    unsigned char* mapped = mmap(0, 4096, PROT_READ, MAP_PRIVATE, 3000, 0);
    CHECK(mapped != MAP_FAILED && mapped[1] == 'E', "mmap of descriptor 3000");
    if (mapped != MAP_FAILED) munmap(mapped, 4096);
    /* A file opened only to be written is not mapped: EACCES, not zeros. */
    int blind = open("/temporary/descriptors-blind", O_WRONLY | O_CREAT | O_TRUNC, 0600);
    CHECK(blind >= 0 && write(blind, "word", 4) == 4, "a file opened to be written");
    errno = 0;
    mapped = mmap(0, 4096, PROT_READ, MAP_PRIVATE, blind, 0);
    CHECK(mapped == MAP_FAILED && errno == EACCES, "mmap of a file opened to be written: errno %d", errno);
    close(blind);
    unlink("/temporary/descriptors-blind");
    if (failures == before) printf("fopen, opendir and mmap past descriptor 500 ok\n");
}

int main(int count_, char** arguments)
{
    if (count_ > 1 && strcmp(arguments[1], "inherited") == 0) return inherited();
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
    errno = 0;
    CHECK(dup2(2998, 2998) == -1 && errno == EBADF, "dup2 of a closed descriptor to itself: errno %d (not EBADF)", errno);
    errno = 0;
    CHECK(fcntl(2998, F_GETFD) == -1 && errno == EBADF, "F_GETFD of a closed descriptor: errno %d (not EBADF)", errno);
    errno = 0;
    CHECK(fcntl(2998, F_GETFL) == -1 && errno == EBADF, "F_GETFL of a closed descriptor: errno %d (not EBADF)", errno);
    errno = 0;
    CHECK(dup3(first, first, 0) == -1 && errno == EINVAL, "dup3 to itself: errno %d (not EINVAL)", errno);
    if (failures == before) printf("a closed descriptor's dup2, F_GETFD and F_GETFL, dup3 to itself ok\n");

    before = failures;
    int from = fcntl(first, F_DUPFD, 700);
    CHECK(from == 700, "F_DUPFD from 700 gave %d", from);
    int next = open(path, O_RDONLY);
    CHECK(next == last + 3, "the copies below were not given back: open gave %d, not %d", next, last + 3);
    errno = 0;
    CHECK(fcntl(first, F_DUPFD, 4095) == -1 && errno == EINVAL, "F_DUPFD from 4095: errno %d (not EINVAL)", errno);
    if (failures == before) printf("F_DUPFD from 700, the copies below given back ok\n");

    polls(ends[0], ends[1]);
    library(path);

    before = failures;
    int child = fork();
    if (child == 0) {
        char* const words[] = { "cdescriptors", "inherited", 0 };
        char* const none[] = { 0 };
        execve("/system/programs/cdescriptors", words, none);
        _exit(9);
    }
    int status = -1;
    CHECK(waitpid(child, &status, 0) == child && status == 0, "the program with this one's descriptors ended with %d", status >> 8);
    if (failures == before) printf("a program given descriptor 3000, its close_range ok\n");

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
