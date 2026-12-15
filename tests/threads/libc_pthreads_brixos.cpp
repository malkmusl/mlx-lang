extern "C" {
#include <pthread.h>
#include <stdio.h>
}

struct Task {
    int value;
};

static void *run(void *argument) {
    Task *task = static_cast<Task *>(argument);
    task->value += 7;
    return task;
}

int main() {
    Task tasks[2] = {{10}, {20}};
    pthread_t threads[2];
    for (int i = 0; i < 2; i++) {
        if (pthread_create(&threads[i], 0, run, &tasks[i]) != 0) return 1;
    }
    for (int i = 0; i < 2; i++) {
        void *result = 0;
        if (pthread_join(threads[i], &result) != 0 || result != &tasks[i]) return 2;
    }
    if (tasks[0].value != 17 || tasks[1].value != 27) return 3;
    puts("C++ pthreads ok");
    return 0;
}
