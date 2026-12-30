// A C++ program whose memory comes four ways (tools/check_leaks_cpp.sh):
// malloc, new, an allocator of its own two calls above malloc (as a
// browser's fastMalloc is), and mmap. With MLX_LEAK_CHECK=1 its memory
// file names each by the function that asked, and what the program says
// its memory is for. What it frees is in no place.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

extern "C" int mlx_memory_watched();
extern "C" void mlx_memory_note(const char*, size_t, size_t, int);
extern "C" void mlx_memory_mark();
extern "C" size_t mlx_memory_snapshot(char*, size_t);

struct Widget {
    char name[200];
    int number;
};

namespace own {

__attribute__((noinline)) void* fastAllocate(size_t size)
{
    void* block = malloc(size);
    memset(block, 1, size);
    return block;
}

__attribute__((noinline)) void* allocateBuffer(size_t count, size_t size)
{
    return fastAllocate(count * size);
}

template<typename T> struct List {
    T* items { nullptr };
    size_t count { 0 };
    __attribute__((noinline)) void grow(size_t to)
    {
        T* larger = static_cast<T*>(allocateBuffer(to, sizeof(T)));
        if (items) {
            memcpy(larger, items, count * sizeof(T));
            free(items);
        }
        items = larger;
        count = to;
    }
};

} // namespace own

__attribute__((noinline)) static void* leakWithMalloc()
{
    void* block = malloc(3000);
    memset(block, 2, 3000);
    return block;
}

__attribute__((noinline)) static Widget* leakWithNew()
{
    Widget* widget = new Widget;
    widget->number = 7;
    return widget;
}

__attribute__((noinline)) static void fillTable(own::List<long>& table)
{
    table.grow(1000);
    table.grow(5000);
}

__attribute__((noinline)) static void* mapPages(size_t length)
{
    void* pages = mmap(nullptr, length, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (pages == MAP_FAILED)
        return nullptr;
    memset(pages, 3, length / 2);
    return pages;
}

__attribute__((noinline)) static void comeAndGo()
{
    void* block = malloc(100000);
    memset(block, 4, 100000);
    free(block);
    void* pages = mapPages(1 << 20);
    munmap(pages, 1 << 20);
}

int main(int argc, char** argv)
{
    void* first = leakWithMalloc();
    // ("stay": some seconds of blocks that come and go before anything
    // asks for the file. A program that only runs has its memory written
    // as it goes, from its main thread.)
    if (argc > 1 && !strcmp(argv[1], "stay")) {
        for (int turn = 0; turn < 3000; ++turn) {
            free(malloc(64));
            if (turn % 100 == 99)
                usleep(100000);
        }
    }
    mlx_memory_mark();
    // (With an argument four more: a later moment of the same program,
    // for the comparison of two.)
    Widget* widgets[9] = { };
    int count = argc > 1 ? 9 : 5;
    for (int i = 0; i < count; ++i)
        widgets[i] = leakWithNew();
    own::List<long> table;
    fillTable(table);
    char* pages = static_cast<char*>(mapPages(4 << 20));
    // The upper half goes back: what stays is 2 MiB, from the same place.
    munmap(pages + (2 << 20), 2 << 20);
    comeAndGo();
    mlx_memory_note("frames of a film", 1500000, 4000000, 1);
    mlx_memory_note("live objects of a collector", 300000, 800000, 0);
    mlx_memory_note("frames of a film", 2500000, 4000000, 1);
    char path[4096];
    size_t length = mlx_memory_snapshot(path, sizeof(path));
    printf("watched %d, file %s\n", mlx_memory_watched(), length ? path : "none");
    return first && widgets[4] && table.items && pages ? 13 : 1;
}
