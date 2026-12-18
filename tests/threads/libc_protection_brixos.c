/* PROT_NONE in mlxlibc on brixOS (tools/check_brix_libc.sh): the kernel's
   pages have no protection of their own, so sys_calls.brixos.mlx makes
   PROT_NONE memory_map's reservations (addresses without pages, which
   fault), as JavaScriptCore's wasm memories need (a guard and what the
   memory has not grown into fault, and its fault handler makes the fault
   a wasm trap):
     - mprotect PROT_NONE in a mapping: a touch faults at its address (a
       SIGSEGV handler with SA_SIGINFO sees si_addr), the handler's
       mprotect PROT_READ | PROT_WRITE of the page makes the access go on
       (a fresh page, zero: a reservation keeps no bytes, where Linux's
       PROT_NONE keeps them); the mapping's other pages keep their bytes,
       and mprotect of the rest maps it without a fault;
     - mmap PROT_NONE: a reservation; mprotect maps its first pages, which
       take bytes without a fault, and the page after them faults (a wasm
       memory grown, its end);
     - madvise MADV_DONTNEED leaves a reserved range reserved (it still
       faults) and gives back an accessible one's pages (zero again);
     - a MAP_FIXED mapping inside a reservation is no reservation any more:
       mprotect of the whole range keeps its bytes;
     - mprotect between other protections (a JIT's PROT_READ | PROT_EXEC
       and back to writable) keeps a mapping's bytes;
     - fork while another thread changes protections all the time (the
       table of reserved ranges is under a lock that thread holds most of
       the time): each child maps, reserves and unmaps, and exits, none
       is left waiting for a lock no thread of its own will give back.
   Prints a line each and "protection ok", exits 0; on a failure, what
   failed. */
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define PAGE 4096

static volatile int faults;
static char *volatile fault_address;
static int failures;
#define CHECK(condition, ...) do { if (!(condition)) { printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

/* A fault: its address noted, its page made accessible, the access made
   again. */
static void on_fault(int signal_number, siginfo_t *info, void *context)
{
    (void)signal_number;
    (void)context;
    faults++;
    fault_address = info->si_addr;
    char *page = (char *)((uintptr_t)info->si_addr & ~(uintptr_t)(PAGE - 1));
    if (mprotect(page, PAGE, PROT_READ | PROT_WRITE) != 0)
        _exit(3);
}

/* The byte at `address` read; whether that faulted there. */
static int touch_faults(char *address, char *value)
{
    int before = faults;
    fault_address = 0;
    *value = *(volatile char *)address;
    return faults == before + 1 && fault_address == address;
}

static void in_a_mapping(void)
{
    char *p = mmap(0, 16 * PAGE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(p != MAP_FAILED, "mmap of 16 pages failed");
    if (p == MAP_FAILED)
        return;
    for (int i = 0; i < 16; i++)
        p[i * PAGE] = (char)(i + 1);
    CHECK(mprotect(p + 4 * PAGE, 4 * PAGE, PROT_NONE) == 0, "mprotect PROT_NONE of pages 4 to 7 failed");
    char value = 1;
    CHECK(touch_faults(p + 5 * PAGE + 8, &value), "page 5 did not fault at its address (%d faults, at %p)", faults, (void *)fault_address);
    CHECK(value == 0, "page 5 read %d after its fault, not a fresh page's 0", value);
    CHECK(touch_faults(p + 4 * PAGE, &value), "page 4 did not fault");
    CHECK(p[0] == 1 && p[3 * PAGE] == 4 && p[8 * PAGE] == 9 && p[15 * PAGE] == 16, "the pages around lost their bytes");
    int before = faults;
    CHECK(mprotect(p + 4 * PAGE, 4 * PAGE, PROT_READ | PROT_WRITE) == 0, "mprotect PROT_READ | PROT_WRITE of pages 4 to 7 failed");
    p[6 * PAGE] = 42;
    p[7 * PAGE + 100] = 43;
    CHECK(faults == before && p[6 * PAGE] == 42 && p[7 * PAGE + 100] == 43, "pages 6 and 7 did not take bytes without a fault");
    CHECK(munmap(p, 16 * PAGE) == 0, "munmap failed");
    puts("mprotect PROT_NONE in a mapping: a touch faults at its address, the rest keeps its bytes ok");
}

static char *reserved;

static void reserved_by_mmap(void)
{
    reserved = mmap(0, 256 * PAGE, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    CHECK(reserved != MAP_FAILED, "mmap PROT_NONE of 256 pages failed");
    if (reserved == MAP_FAILED)
        return;
    CHECK(mprotect(reserved, 16 * PAGE, PROT_READ | PROT_WRITE) == 0, "mprotect of the first 16 pages failed");
    int before = faults;
    memset(reserved, 7, 16 * PAGE);
    CHECK(faults == before && reserved[16 * PAGE - 1] == 7, "the first 16 pages did not take bytes without a fault");
    char value = 1;
    CHECK(touch_faults(reserved + 16 * PAGE, &value), "the page after them did not fault");
    CHECK(touch_faults(reserved + 255 * PAGE + 4095, &value), "the reservation's last byte did not fault");
    puts("mmap PROT_NONE: a reservation, mprotect maps its pages, its end still faults ok");
}

static void dont_need(void)
{
    if (reserved == MAP_FAILED)
        return;
    CHECK(madvise(reserved + 32 * PAGE, 8 * PAGE, MADV_DONTNEED) == 0, "madvise of a reserved range failed");
    char value = 1;
    CHECK(touch_faults(reserved + 33 * PAGE, &value), "a reserved range did not fault after MADV_DONTNEED");
    CHECK(madvise(reserved, 32 * PAGE, MADV_DONTNEED) == 0, "madvise of an accessible range failed");
    int before = faults;
    CHECK(reserved[0] == 0 && reserved[15 * PAGE] == 0 && faults == before, "MADV_DONTNEED did not give back the accessible pages (zero again, no fault)");
    puts("MADV_DONTNEED leaves a reserved range reserved, gives back an accessible one's pages ok");
}

static void fixed_inside(void)
{
    if (reserved == MAP_FAILED)
        return;
    char *fixed = mmap(reserved + 64 * PAGE, 4 * PAGE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
    CHECK(fixed == reserved + 64 * PAGE, "mmap MAP_FIXED inside the reservation failed");
    int before = faults;
    fixed[0] = 11;
    fixed[3 * PAGE] = 12;
    CHECK(faults == before, "the MAP_FIXED mapping faulted");
    CHECK(mprotect(reserved, 256 * PAGE, PROT_READ | PROT_WRITE) == 0, "mprotect of the whole reservation failed");
    CHECK(fixed[0] == 11 && fixed[3 * PAGE] == 12, "mprotect of the whole range dropped the MAP_FIXED mapping's bytes");
    reserved[200 * PAGE] = 13;
    CHECK(faults == before && reserved[200 * PAGE] == 13, "the reservation mapped whole still faulted");
    CHECK(munmap(reserved, 256 * PAGE) == 0, "munmap of the reservation failed");
    puts("a MAP_FIXED mapping inside a reservation keeps its bytes through mprotect ok");
}

static void other_protections(void)
{
    char *code = mmap(0, 4 * PAGE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(code != MAP_FAILED, "mmap for the code failed");
    if (code == MAP_FAILED)
        return;
    memset(code, 0xC3, 4 * PAGE);
    CHECK(mprotect(code, 4 * PAGE, PROT_READ | PROT_EXEC) == 0, "mprotect PROT_READ | PROT_EXEC failed");
    CHECK(mprotect(code, PAGE, PROT_READ | PROT_WRITE | PROT_EXEC) == 0, "mprotect PROT_READ | PROT_WRITE | PROT_EXEC failed");
    CHECK((unsigned char)code[0] == 0xC3 && (unsigned char)code[4 * PAGE - 1] == 0xC3, "the code's bytes changed");
    munmap(code, 4 * PAGE);
    puts("mprotect between other protections keeps a mapping's bytes ok");
}

static volatile int changing = 1;

/* mprotect of one page to PROT_NONE and back, as fast as it goes. */
static void *change_protections(void *page)
{
    while (changing) {
        mprotect(page, PAGE, PROT_NONE);
        mprotect(page, PAGE, PROT_READ | PROT_WRITE);
    }
    return 0;
}

static void fork_while_changing(void)
{
    char *page = mmap(0, 4 * PAGE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(page != MAP_FAILED, "mmap for the changing thread failed");
    if (page == MAP_FAILED)
        return;
    pthread_t thread;
    CHECK(pthread_create(&thread, 0, change_protections, page + PAGE) == 0, "pthread_create failed");
    int stuck = 0;
    for (int round = 0; round < 20 && !stuck; round++) {
        pid_t child = fork();
        if (child == 0) {
            char *mine = mmap(0, 2 * PAGE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (mine == MAP_FAILED || mprotect(mine, PAGE, PROT_NONE) != 0 || mprotect(mine, PAGE, PROT_READ | PROT_WRITE) != 0 || munmap(mine, 2 * PAGE) != 0)
                _exit(4);
            _exit(0);
        }
        CHECK(child > 0, "fork %d failed", round);
        if (child <= 0)
            break;
        /* Up to 10 seconds (QEMU without KVM); a child still there then
           waits for the lock. */
        int status = 0;
        pid_t waited = 0;
        for (int tries = 0; tries < 1000 && waited == 0; tries++) {
            waited = waitpid(child, &status, WNOHANG);
            if (waited == 0) {
                struct timespec pause = { 0, 10 * 1000 * 1000 };
                nanosleep(&pause, 0);
            }
        }
        if (waited == 0) {
            kill(child, SIGKILL);
            waitpid(child, &status, 0);
            stuck = 1;
        }
        CHECK(!stuck, "the child of fork %d did not end: it waits for the lock of the reserved ranges", round);
        CHECK(stuck || (waited == child && WIFEXITED(status) && WEXITSTATUS(status) == 0), "the child of fork %d: wait %d, status 0x%x", round, (int)waited, status);
    }
    changing = 0;
    pthread_join(thread, 0);
    munmap(page, 4 * PAGE);
    puts("fork while another thread changes protections: each child maps and protects ok");
}

int main(void)
{
    struct sigaction action;
    memset(&action, 0, sizeof action);
    action.sa_sigaction = on_fault;
    action.sa_flags = SA_SIGINFO;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGSEGV, &action, 0) != 0)
        return 2;
    in_a_mapping();
    reserved_by_mmap();
    dont_need();
    fixed_inside();
    other_protections();
    fork_while_changing();
    if (failures)
        return 1;
    puts("protection ok");
    return 0;
}
