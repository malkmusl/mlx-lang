/* Plugins of Mlx built for brixOS without --stack-arena
   (tools/check_brix_libc.sh): each export maps an arena of its own on entry
   and unmaps it on return by brixOS's memory_map and memory_unmap, so the
   kernel's log has no "linux call:" of this program.
     arena_plugin_touch (libc_plugin_arena_brixos.mlx) writes a word in each
       of 256 pages of its call's arena, which reads zero first: 1 MiB a
       call, 400 calls, more than the machine's 256 MiB, which only arenas
       unmapped on return give back;
     mlx_switch_inside (plugin_arena_switch.mlx) switches to a part of its
       arena, so its export unmaps the base it kept in its frame (a program
       that switches arenas), 2000 calls.
   Prints "plugin arenas ok". */
#include <stdio.h>

extern unsigned long arena_plugin_touch(unsigned long pages);
extern unsigned long mlx_switch_inside(void);

int main(void) {
    for (int i = 0; i < 400; i++) {
        unsigned long sum = arena_plugin_touch(256);
        if (sum != 256UL * 257UL / 2UL) {
            printf("arena_plugin_touch call %d: %lu\n", i, sum);
            return 1;
        }
    }
    for (int i = 0; i < 2000; i++) {
        unsigned long result = mlx_switch_inside();
        if (result != 7) {
            printf("mlx_switch_inside call %d: %lu\n", i, result);
            return 2;
        }
    }
    printf("plugin arenas ok\n");
    return 0;
}
