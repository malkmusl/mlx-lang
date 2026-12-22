// dirent.h: scandir with alphasort, readdir_r, seekdir to a cookie
// (d_off: ext4 hashes them into 64 bits, which an int would cut), and
// telldir: seekdir(telldir()) comes back to the entry readdir was to
// return next, at the start and after entries. In a fresh directory
// under /tmp, removed at the end.
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static char directory[64] = "/tmp/mlx-dirent.XXXXXX";

static int notDot(const struct dirent *entry) { return entry->d_name[0] != '.'; }

static const char *name(struct dirent *entry) { return entry ? entry->d_name : "(end)"; }

int main(void) {
    if (!mkdtemp(directory)) { printf("mkdtemp failed\n"); return 1; }
    char path[128];
    for (int i = 0; i < 6; i++) {
        snprintf(path, sizeof path, "%s/f%d", directory, i);
        close(open(path, O_CREAT | O_WRONLY, 0644));
    }

    struct dirent **list;
    int count = scandir(directory, &list, notDot, alphasort);
    printf("scandir: %d:", count);
    for (int i = 0; i < count; i++) {
        printf(" %s", list[i]->d_name);
        free(list[i]);
    }
    free(list);
    printf("\n");

    DIR *dir = opendir(directory);
    struct dirent entry, *result;
    int entries = 0;
    while (readdir_r(dir, &entry, &result) == 0 && result) entries++;
    printf("readdir_r: %d entries\n", entries);

    // seekdir to the cookie of the place after an entry.
    rewinddir(dir);
    readdir(dir);
    long cookie = readdir(dir)->d_off;
    char next[256];
    strcpy(next, name(readdir(dir)));
    readdir(dir);
    seekdir(dir, cookie);
    printf("seekdir to a d_off: %s\n", strcmp(name(readdir(dir)), next) == 0 ? "the entry after it" : "another entry");

    // telldir at the start.
    rewinddir(dir);
    long start = telldir(dir);
    strcpy(next, name(readdir(dir)));
    readdir(dir);
    seekdir(dir, start);
    printf("seekdir(telldir()) at the start: %s\n", strcmp(name(readdir(dir)), next) == 0 ? "the first entry again" : "another entry");

    // telldir after entries: the place before the one readdir returns
    // next (mlxlibc answered the place after it, and that entry was lost).
    for (int after = 1; after <= 6; after++) {
        rewinddir(dir);
        for (int i = 0; i < after; i++) readdir(dir);
        long place = telldir(dir);
        strcpy(next, name(readdir(dir)));
        readdir(dir);
        seekdir(dir, place);
        if (strcmp(name(readdir(dir)), next) != 0) {
            printf("seekdir(telldir()) after %d entries: another entry\n", after);
            entries = -1;
        }
    }
    if (entries >= 0) printf("seekdir(telldir()) after 1 to 6 entries: the same entry again\n");
    closedir(dir);

    for (int i = 0; i < 6; i++) {
        snprintf(path, sizeof path, "%s/f%d", directory, i);
        unlink(path);
    }
    rmdir(directory);
    return 0;
}
