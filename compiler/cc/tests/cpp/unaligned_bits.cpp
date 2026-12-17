#include <bit>
#include <cstdint>
#include <cstdio>
#include <cstring>
// unalignedLoad's memcpy into a local: one load of the source, unless the
// source is written in between. <bit>'s counts through the builtins, in
// constant expressions too. A local zeroed then initialized: a constant
// in the blocks after.
template<typename T> inline T unalignedLoad(const void* p) { T result; std::memcpy(&result, p, sizeof(T)); return result; }
__attribute__((noinline)) unsigned loads(uint8_t* bytes) {
    uint16_t a = unalignedLoad<uint16_t>(bytes + 1);
    uint32_t b; std::memcpy(&b, bytes + 3, 4);
    bytes[3] = 0xee;
    uint64_t c = unalignedLoad<uint64_t>(bytes + 1);
    uint32_t d; std::memcpy(&d, bytes + 3, 4); bytes[4] = 0x11; 
    return a + b + (unsigned)(c >> 8) + d;
}
static_assert(std::countl_zero(uint8_t(1)) == 7);
static_assert(std::countl_zero(uint16_t(0x100)) == 7);
static_assert(std::countl_zero(uint64_t(1)) == 63);
static_assert(std::countr_zero(uint64_t(1) << 40) == 40);
static_assert(std::popcount(uint64_t(0xff00ff00ff00ff00)) == 32);
static_assert(std::bit_width(5u) == 3);
__attribute__((noinline)) int across(unsigned x) { const int w = 32; if (x == 0) return w; return (int)x * w - (32 - w); }
int main(int argc, char**) {
    uint8_t bytes[16];
    for (int i = 0; i < 16; i++) bytes[i] = (uint8_t)(i * 37 + 1);
    printf("%u\n", loads(bytes));
    volatile unsigned long long v = 0x00f0000000000000ULL * argc;
    printf("%d %d %d %d %d %d %d\n", std::countl_zero((uint64_t)v), std::countr_zero((uint64_t)v), std::popcount((uint64_t)v),
        std::countl_zero((uint8_t)(argc << 3)), std::countl_zero((uint16_t)0), std::bit_width((uint32_t)(argc * 1000)), std::countr_zero((uint8_t)0));
    printf("%d %d\n", across(0), across(3));
}
