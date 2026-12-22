// statvfs and fstatvfs: f_frsize, f_flag and f_namemax are the
// kernel's f_frsize, f_flags (less ST_VALID, 0x20) and f_namelen, as the
// statfs system call gives them. mlxlibc read them from the wrong words:
// f_namemax got f_flags (4128 for /), f_flag a spare word (always 0).
#include <fcntl.h>
#include <stdio.h>
#include <sys/statvfs.h>
#include <unistd.h>

// The kernel's struct statfs on x86_64.
struct kernelStatfs {
    long type, bsize, blocks, bfree, bavail, files, ffree;
    int fsid[2];
    long namelen, frsize, flags, spare[4];
};

static void compare(const char *what, const char *path, const struct statvfs *s) {
    struct kernelStatfs k;
    if (syscall(137 /* statfs on x86_64 */, path, &k) != 0) { printf("%s: statfs failed\n", what); return; }
    printf("%s: f_frsize %s, f_flag %s, f_namemax %s\n", what,
           s->f_frsize == (unsigned long)k.frsize ? "the kernel's" : "another",
           s->f_flag == ((unsigned long)k.flags & ~0x20ul) ? "the kernel's" : "another",
           s->f_namemax == (unsigned long)k.namelen ? "the kernel's" : "another");
}

int main(void) {
    const char *paths[] = {"/", "/proc", "/tmp"};
    for (int i = 0; i < 3; i++) {
        struct statvfs s;
        if (statvfs(paths[i], &s) == 0) compare(paths[i], paths[i], &s);
        else printf("%s: statvfs failed\n", paths[i]);
    }
    int descriptor = open("/proc", O_RDONLY | O_DIRECTORY);
    struct statvfs s;
    if (fstatvfs(descriptor, &s) == 0) compare("fstatvfs /proc", "/proc", &s);
    else printf("fstatvfs failed\n");
    close(descriptor);
    return 0;
}
