/* libmlxsqlite3.so.0 for brixOS (tools/check_brix_libc.sh), linked by
 * soname. std.sql's brixOS module in a plugin has no thread-local area
 * (builtin.thread_locals is false there), so its recursive mutexes ask
 * thread_self for the caller on every enter instead of keeping the id.
 * One connection on :memory: shared by four pthreads (SQLITE_OPEN_FULLMUTEX:
 * every call holds the connection's mutex, and sqlite3_exec enters it
 * again for each statement it runs), each inserting its rows; the counts
 * and sums are SQLite's, and the database is intact. */
#include <pthread.h>
#include <sqlite3.h>
#include <stdio.h>

#define THREADS 4
#define ROWS 50

static sqlite3 *shared;

static void *inserter(void *argument)
{
    int thread = (int)(long)argument;
    long failures = 0;
    char sql[80];
    for (int i = 0; i < ROWS; i++) {
        snprintf(sql, sizeof sql, "INSERT INTO s(thread, i) VALUES (%d, %d)", thread, i);
        if (sqlite3_exec(shared, sql, NULL, NULL, NULL) != SQLITE_OK)
            failures++;
    }
    return (void *)failures;
}

static int show(void *unused, int count, char **values, char **names)
{
    (void)unused;
    (void)names;
    for (int k = 0; k < count; k++)
        printf("%s%s", k ? "|" : "", values[k] ? values[k] : "NULL");
    printf("\n");
    return 0;
}

int main(void)
{
    int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX;
    if (sqlite3_open_v2(":memory:", &shared, flags, NULL) != SQLITE_OK) {
        puts("open failed");
        return 1;
    }
    if (sqlite3_exec(shared, "CREATE TABLE s(thread INTEGER, i INTEGER)", NULL, NULL, NULL) != SQLITE_OK) {
        printf("create failed: %s\n", sqlite3_errmsg(shared));
        return 2;
    }
    pthread_t threads[THREADS];
    for (long t = 0; t < THREADS; t++) {
        if (pthread_create(&threads[t], NULL, inserter, (void *)t) != 0) {
            puts("pthread_create failed");
            return 3;
        }
    }
    long failures = 0;
    for (int t = 0; t < THREADS; t++) {
        void *result = NULL;
        pthread_join(threads[t], &result);
        failures += (long)result;
    }
    printf("shared connection failures %ld\n", failures);
    sqlite3_exec(shared, "SELECT thread, count(*), sum(i) FROM s GROUP BY thread ORDER BY thread", show, NULL, NULL);
    sqlite3_exec(shared, "PRAGMA integrity_check", show, NULL, NULL);
    sqlite3_close(shared);
    puts("sqlite3 ok");
    return 0;
}
