/* Non-blocking descriptors in mlxlibc on brixOS (tools/check_brix_libc.sh):
   brixOS's native read and write wait until they can go on, so O_NONBLOCK
   is the C library's (sys_calls.brixos.mlx's nonBlocking): a read or
   write of a descriptor made non-blocking that would wait says EAGAIN.
     - a pipe made non-blocking by fcntl's F_SETFL, as Voyager makes its
       wake-up pipe: F_GETFL says O_NONBLOCK; a read of it empty says
       EAGAIN, after a byte written it reads the byte and then EAGAIN
       again (a drain until EAGAIN ends), and once the write end is
       closed 0; the write end stays blocking;
     - pipe2 with O_NONBLOCK: both ends; writes of 1,000 bytes fill the
       pipe up to EAGAIN, the one there is no room for all of included
       (PIPE_BUF: it is not split), and a read takes the bytes back;
     - F_SETFL without O_NONBLOCK makes the descriptor wait again: a
       thread's read waits for a byte another thread writes later;
     - a copy (dup) takes the flag; socketpair with SOCK_NONBLOCK, ioctl's
       FIONBIO and MSG_DONTWAIT do the same; a regular file read with
       O_NONBLOCK reads (a node never waits).
   Prints "non-blocking ok" and exits 0; on a failure, what failed. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>

/* (mlx-cc's unistd.h has no pipe2 yet; mlxlibc exports it.) */
int pipe2(int descriptors[2], int flags);

static int failures;
#define CHECK(condition, ...) do { if (!(condition)) { printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

/* A read that should say EAGAIN. */
static void expect_again(int descriptor, const char* what)
{
    char byte;
    errno = 0;
    ssize_t got = read(descriptor, &byte, 1);
    CHECK(got == -1 && errno == EAGAIN, "%s: read gave %zd, errno %d (not EAGAIN)", what, got, errno);
}

static int late_writer;

static void* write_later(void* unused)
{
    (void)unused;
    usleep(200000);
    (void)!write(late_writer, "w", 1);
    return 0;
}

int main(void)
{
    /* fcntl's F_SETFL on a pipe's read end, as Voyager's wake-up pipe. */
    int ends[2];
    CHECK(pipe(ends) == 0, "pipe failed");
    CHECK(!(fcntl(ends[0], F_GETFL) & O_NONBLOCK), "a new pipe is non-blocking");
    CHECK(fcntl(ends[0], F_SETFL, fcntl(ends[0], F_GETFL) | O_NONBLOCK) == 0, "F_SETFL failed");
    CHECK(fcntl(ends[0], F_GETFL) & O_NONBLOCK, "F_GETFL does not say O_NONBLOCK");
    expect_again(ends[0], "an empty non-blocking pipe");
    CHECK(write(ends[1], "ab", 2) == 2, "a write of the pipe failed");
    char drained[16];
    ssize_t total = 0, got;
    while ((got = read(ends[0], drained, sizeof(drained))) > 0)
        total += got;
    CHECK(total == 2 && got == -1 && errno == EAGAIN, "a drain read %zd bytes and ended with %zd, errno %d", total, got, errno);
    CHECK(!(fcntl(ends[1], F_GETFL) & O_NONBLOCK), "the write end became non-blocking too");
    close(ends[1]);
    CHECK(read(ends[0], drained, 1) == 0, "the pipe's end is not read as 0 once its writer closed");
    close(ends[0]);
    printf("F_SETFL O_NONBLOCK on a pipe: EAGAIN, the byte, EAGAIN, the end ok\n");

    /* pipe2: both ends; the pipe filled up to EAGAIN. */
    CHECK(pipe2(ends, O_NONBLOCK) == 0, "pipe2 failed");
    CHECK((fcntl(ends[0], F_GETFL) & O_NONBLOCK) && (fcntl(ends[1], F_GETFL) & O_NONBLOCK), "pipe2's ends are not both non-blocking");
    expect_again(ends[0], "pipe2's empty read end");
    char block[1000];
    memset(block, 'x', sizeof(block));
    long written = 0;
    for (int k = 0; k < 100000; k++) {
        got = write(ends[1], block, sizeof(block));
        if (got < 0)
            break;
        written += got;
    }
    CHECK(got == -1 && errno == EAGAIN && written > 0, "a full pipe's write gave %zd, errno %d after %ld bytes", got, errno, written);
    /* (4,000 of the pipe's 4,096 bytes: the write of 1,000 was not split,
       and one of what is left goes.) */
    CHECK(written == 4000, "%ld bytes went into the pipe, not 4 x 1000", written);
    got = write(ends[1], block, 96);
    CHECK(got == 96, "a write of the 96 bytes left gave %zd, errno %d", got, errno);
    if (got > 0)
        written += got;
    CHECK(write(ends[1], block, 1) == -1 && errno == EAGAIN, "a full pipe took a byte");
    long taken = 0;
    while ((got = read(ends[0], block, sizeof(block))) > 0)
        taken += got;
    CHECK(taken == written && got == -1 && errno == EAGAIN, "%ld bytes written, %ld read back", written, taken);
    printf("pipe2 O_NONBLOCK: a full pipe says EAGAIN, its bytes read back ok\n");

    /* Back to waiting: F_SETFL without O_NONBLOCK, a byte written later
       by another thread. */
    CHECK(fcntl(ends[0], F_SETFL, 0) == 0 && !(fcntl(ends[0], F_GETFL) & O_NONBLOCK), "F_SETFL 0 left O_NONBLOCK");
    late_writer = ends[1];
    pthread_t writer;
    pthread_create(&writer, 0, write_later, 0);
    char byte = 0;
    CHECK(read(ends[0], &byte, 1) == 1 && byte == 'w', "a blocking read did not wait for the byte written later");
    pthread_join(writer, 0);
    printf("F_SETFL without O_NONBLOCK: the read waits ok\n");

    /* A copy takes the flag; FIONBIO; socketpair; MSG_DONTWAIT. */
    CHECK(fcntl(ends[0], F_SETFL, O_NONBLOCK) == 0, "F_SETFL failed");
    int copy = dup(ends[0]);
    CHECK(copy >= 0 && (fcntl(copy, F_GETFL) & O_NONBLOCK), "dup's copy is not non-blocking");
    expect_again(copy, "a non-blocking descriptor's copy");
    close(copy);
    close(ends[0]);
    close(ends[1]);
    CHECK(pipe(ends) == 0, "pipe failed");
    int on = 1;
    CHECK(ioctl(ends[0], FIONBIO, &on) == 0, "FIONBIO failed");
    expect_again(ends[0], "a pipe made non-blocking by FIONBIO");
    close(ends[0]);
    close(ends[1]);
    int pair[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK, 0, pair) == 0, "socketpair failed");
    expect_again(pair[0], "a SOCK_NONBLOCK socketpair");
    close(pair[0]);
    close(pair[1]);
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0, "socketpair failed");
    errno = 0;
    got = recv(pair[0], &byte, 1, MSG_DONTWAIT);
    CHECK(got == -1 && errno == EAGAIN, "recv with MSG_DONTWAIT gave %zd, errno %d", got, errno);
    close(pair[0]);
    close(pair[1]);
    printf("dup, FIONBIO, SOCK_NONBLOCK and MSG_DONTWAIT ok\n");

    /* A file never waits. */
    int file = open("/temporary/nonblocking.txt", O_CREAT | O_TRUNC | O_RDWR | O_NONBLOCK, 0600);
    CHECK(file >= 0 && write(file, "file", 4) == 4 && lseek(file, 0, SEEK_SET) == 0, "the file was not written");
    CHECK(read(file, drained, sizeof(drained)) == 4 && read(file, drained, sizeof(drained)) == 0, "a non-blocking file does not read its bytes and its end");
    close(file);
    unlink("/temporary/nonblocking.txt");
    printf("a file opened O_NONBLOCK reads ok\n");

    if (failures)
        return 1;
    printf("non-blocking ok\n");
    return 0;
}
