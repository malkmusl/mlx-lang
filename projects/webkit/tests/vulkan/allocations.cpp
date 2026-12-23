// The port's stand-in for the Vulkan Memory Allocator (port/angle/
// vk_mem_alloc_wrapper.cpp) over a device of its own (the vk functions
// below, in place of a driver's): what is handed out never overlaps, holds
// its alignment, bufferImageGranularity and nonCoherentAtomSize, is mapped
// at its own place, takes few memory objects and few maps, goes on when the
// device has no more room, and all of it goes back. Built and run by
// tools/check_voyager_driver.sh; the output is allocations.expected.
#include "libANGLE/renderer/vulkan/vk_mem_alloc_wrapper.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <mutex>
#include <set>
#include <thread>
#include <vector>

namespace
{
constexpr VkDeviceSize MiB = 1024 * 1024;

struct Memory
{
    VkDeviceSize size;
    uint32_t type;
    std::vector<uint8_t> bytes;
    bool mapped;
};

struct Resource
{
    VkMemoryRequirements requirements;
    Memory *memory;
    VkDeviceSize offset;
};

struct Device
{
    std::mutex lock;
    std::set<Memory *> memories;
    size_t most = 0;
    size_t maps = 0;
    size_t objectsAllowed = SIZE_MAX;
    VkDeviceSize granularity = 1;
    VkDeviceSize atom = 1;
    VkMemoryPropertyFlags flags[3] = { VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_CACHED_BIT };
    VkMappedMemoryRange lastRange {};
} device;

int failures = 0;

void Check(bool good, const char *what)
{
    if (good)
        return;
    printf("FAIL %s\n", what);
    ++failures;
}

template <typename T, typename H>
T *As(H handle)
{
    return reinterpret_cast<T *>(handle);
}
}  // namespace

extern "C" {
VKAPI_ATTR void VKAPI_CALL vkGetPhysicalDeviceMemoryProperties(VkPhysicalDevice, VkPhysicalDeviceMemoryProperties *out)
{
    *out = {};
    out->memoryTypeCount = 3;
    for (uint32_t type = 0; type < 3; ++type)
        out->memoryTypes[type] = { device.flags[type], type ? 1u : 0u };
    out->memoryHeapCount = 2;
    out->memoryHeaps[0] = { 8192 * MiB, VK_MEMORY_HEAP_DEVICE_LOCAL_BIT };
    out->memoryHeaps[1] = { 4096 * MiB, 0 };
}

VKAPI_ATTR void VKAPI_CALL vkGetPhysicalDeviceProperties(VkPhysicalDevice, VkPhysicalDeviceProperties *out)
{
    *out = {};
    out->limits.bufferImageGranularity = device.granularity;
    out->limits.nonCoherentAtomSize = device.atom;
}

VKAPI_ATTR VkResult VKAPI_CALL vkAllocateMemory(VkDevice, const VkMemoryAllocateInfo *info, const VkAllocationCallbacks *, VkDeviceMemory *out)
{
    std::lock_guard<std::mutex> guard(device.lock);
    if (device.memories.size() >= device.objectsAllowed)
        return VK_ERROR_TOO_MANY_OBJECTS;
    auto *memory = new Memory { info->allocationSize, info->memoryTypeIndex, {}, false };
    device.memories.insert(memory);
    device.most = std::max(device.most, device.memories.size());
    *out = reinterpret_cast<VkDeviceMemory>(memory);
    return VK_SUCCESS;
}

VKAPI_ATTR void VKAPI_CALL vkFreeMemory(VkDevice, VkDeviceMemory handle, const VkAllocationCallbacks *)
{
    std::lock_guard<std::mutex> guard(device.lock);
    auto *memory = As<Memory>(handle);
    Check(device.memories.erase(memory) == 1, "a memory object freed twice");
    Check(!memory->mapped, "a memory object freed mapped");
    delete memory;
}

VKAPI_ATTR VkResult VKAPI_CALL vkMapMemory(VkDevice, VkDeviceMemory handle, VkDeviceSize offset, VkDeviceSize size, VkMemoryMapFlags, void **data)
{
    auto *memory = As<Memory>(handle);
    Check(!memory->mapped, "a memory object mapped twice");
    Check(device.flags[memory->type] & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT, "memory mapped the processor does not see");
    Check(!offset && size == VK_WHOLE_SIZE, "a memory object mapped in part");
    memory->mapped = true;
    memory->bytes.resize(memory->size);
    device.maps += 1;
    *data = memory->bytes.data();
    return VK_SUCCESS;
}

VKAPI_ATTR void VKAPI_CALL vkUnmapMemory(VkDevice, VkDeviceMemory handle)
{
    Check(As<Memory>(handle)->mapped, "memory unmapped that was not mapped");
    As<Memory>(handle)->mapped = false;
}

VKAPI_ATTR VkResult VKAPI_CALL vkFlushMappedMemoryRanges(VkDevice, uint32_t, const VkMappedMemoryRange *range)
{
    device.lastRange = *range;
    return VK_SUCCESS;
}

VKAPI_ATTR VkResult VKAPI_CALL vkInvalidateMappedMemoryRanges(VkDevice, uint32_t, const VkMappedMemoryRange *range)
{
    device.lastRange = *range;
    return VK_SUCCESS;
}

// (The size asked is the requirement; the alignment in the queue family's
// place, the types allowed in the usage's.)
VKAPI_ATTR VkResult VKAPI_CALL vkCreateBuffer(VkDevice, const VkBufferCreateInfo *info, const VkAllocationCallbacks *, VkBuffer *out)
{
    *out = reinterpret_cast<VkBuffer>(new Resource { { info->size, info->queueFamilyIndexCount, info->usage }, nullptr, 0 });
    return VK_SUCCESS;
}

VKAPI_ATTR void VKAPI_CALL vkDestroyBuffer(VkDevice, VkBuffer handle, const VkAllocationCallbacks *) { delete As<Resource>(handle); }

VKAPI_ATTR void VKAPI_CALL vkGetBufferMemoryRequirements(VkDevice, VkBuffer handle, VkMemoryRequirements *out) { *out = As<Resource>(handle)->requirements; }

VKAPI_ATTR VkResult VKAPI_CALL vkBindBufferMemory(VkDevice, VkBuffer handle, VkDeviceMemory memory, VkDeviceSize offset)
{
    As<Resource>(handle)->memory = As<Memory>(memory);
    As<Resource>(handle)->offset = offset;
    return VK_SUCCESS;
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateImage(VkDevice, const VkImageCreateInfo *, const VkAllocationCallbacks *, VkImage *) { return VK_ERROR_UNKNOWN; }
VKAPI_ATTR void VKAPI_CALL vkDestroyImage(VkDevice, VkImage handle, const VkAllocationCallbacks *) { delete As<Resource>(handle); }
VKAPI_ATTR void VKAPI_CALL vkGetImageMemoryRequirements(VkDevice, VkImage handle, VkMemoryRequirements *out) { *out = As<Resource>(handle)->requirements; }
VKAPI_ATTR VkResult VKAPI_CALL vkBindImageMemory(VkDevice, VkImage handle, VkDeviceMemory memory, VkDeviceSize offset)
{
    As<Resource>(handle)->memory = As<Memory>(memory);
    As<Resource>(handle)->offset = offset;
    return VK_SUCCESS;
}
}

namespace
{
struct Held
{
    bool image;
    Resource *resource;
    VmaAllocation allocation;
    uint32_t type;
};

VkResult MakeImage(VmaAllocator allocator, VkDeviceSize size, VkDeviceSize alignment, bool alone, Held *out)
{
    auto *resource = new Resource { { size, alignment, 7 }, nullptr, 0 };
    VkImage image = reinterpret_cast<VkImage>(resource);
    VkDeviceSize sizeOut = 0;
    *out = { true, resource, VK_NULL_HANDLE, 0 };
    VkResult result = vma::AllocateAndBindMemoryForImage(allocator, &image, 0, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, 0, alone, &out->allocation, &out->type, &sizeOut);
    if (result == VK_SUCCESS)
        Check(sizeOut == size, "an image's size");
    else
        delete resource;
    return result;
}

VkResult MakeBuffer(VmaAllocator allocator, VkDeviceSize size, VkDeviceSize alignment, VkMemoryPropertyFlags flags, bool mapped, Held *out)
{
    VkBufferCreateInfo info {};
    info.size = size;
    info.usage = 7;
    info.queueFamilyIndexCount = static_cast<uint32_t>(alignment);
    VkBuffer buffer = VK_NULL_HANDLE;
    *out = { false, nullptr, VK_NULL_HANDLE, 0 };
    VkResult result = vma::CreateBuffer(allocator, &info, flags, flags, mapped, &out->type, &buffer, &out->allocation);
    out->resource = As<Resource>(buffer);
    return result;
}

void Free(VmaAllocator allocator, Held &held)
{
    vma::FreeMemory(allocator, held.allocation);
    delete held.resource;
}

// Every two resources of one memory object apart, an image's neighbours by
// whole pages of the granularity, a non-coherent one's by whole atoms.
void CheckPlaces(const std::vector<Held> &all)
{
    std::map<Memory *, std::map<VkDeviceSize, const Held *>> placed;
    for (auto &held : all)
    {
        auto &resource = *held.resource;
        Check(resource.offset % resource.requirements.alignment == 0, "an alignment");
        Check(resource.offset + resource.requirements.size <= resource.memory->size, "a range past its memory");
        Check(placed[resource.memory].emplace(resource.offset, &held).second, "two at one place");
    }
    for (auto &[memory, ranges] : placed)
    {
        const Held *before = nullptr;
        for (auto &[offset, held] : ranges)
        {
            if (before)
            {
                VkDeviceSize end = before->resource->offset + before->resource->requirements.size;
                Check(end <= offset, "two ranges over each other");
                if (before->image != held->image)
                    Check((end - 1) / device.granularity != offset / device.granularity, "a page of the granularity shared");
                if (memory->type == 2)
                    Check((end - 1) / device.atom != offset / device.atom, "an atom shared");
            }
            before = held;
        }
    }
}

uint64_t state = 0x9E3779B97F4A7C15ull;
uint64_t Random(uint64_t below)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return state % below;
}

VmaAllocator Start()
{
    VmaAllocator allocator = VK_NULL_HANDLE;
    vma::InitAllocator(VK_NULL_HANDLE, VK_NULL_HANDLE, VK_NULL_HANDLE, 0, 8 * MiB, &allocator);
    device.most = 0;
    device.maps = 0;
    return allocator;
}

void End(VmaAllocator allocator)
{
    vma::DestroyAllocator(allocator);
    Check(device.memories.empty(), "memory left behind");
}
}  // namespace

int main()
{
    // A large page's tiles: 1500 of 256 KiB, and a window's frame.
    {
        auto allocator = Start();
        std::vector<Held> all(1501);
        for (size_t k = 0; k < 1500; ++k)
            Check(MakeImage(allocator, 256 * 1024, 4096, false, &all[k]) == VK_SUCCESS, "a tile");
        Check(MakeImage(allocator, 3840 * 1080 * 4, 4096, true, &all[1500]) == VK_SUCCESS, "the frame");
        CheckPlaces(all);
        VkDeviceSize bytes = 0;
        for (auto *memory : device.memories)
            bytes += memory->size;
        printf("1500 tiles and a frame: %zu memory objects, %llu MiB for %llu\n", device.most, static_cast<unsigned long long>(bytes / MiB), 1500ull / 4 + 16);
        for (auto &held : all)
            Free(allocator, held);
        printf("all let go: %zu kept\n", device.memories.size());
        End(allocator);
    }
    // One small image: no block of 8 MiB for it.
    {
        auto allocator = Start();
        Held one;
        Check(MakeImage(allocator, 64 * 1024, 256, false, &one) == VK_SUCCESS, "an image");
        printf("one image of 64 KiB: a block of %llu KiB\n", static_cast<unsigned long long>((*device.memories.begin())->size / 1024));
        Free(allocator, one);
        End(allocator);
    }
    // Anything, in any order, with the hard limits of a real card.
    device.granularity = 65536;
    device.atom = 128;
    {
        auto allocator = Start();
        std::vector<Held> all;
        size_t made = 0;
        for (int step = 0; step < 6000; ++step)
        {
            if (all.size() < 300 && Random(100) < 55)
            {
                Held held;
                VkDeviceSize size = 1 + Random(Random(20) ? 300000 : 9 * MiB);
                VkDeviceSize alignment = VkDeviceSize { 1 } << Random(17);
                VkResult result;
                if (Random(2))
                    result = MakeImage(allocator, size, alignment, !Random(40), &held);
                else
                    result = MakeBuffer(allocator, size, alignment, device.flags[Random(3)], Random(2), &held);
                Check(result == VK_SUCCESS, "an allocation");
                all.push_back(held);
                ++made;
                if (!held.image && held.type)
                {
                    void *data = nullptr;
                    Check(vma::MapMemory(allocator, held.allocation, &data) == VK_SUCCESS, "a map");
                    Check(data == held.resource->memory->bytes.data() + held.resource->offset, "a mapped place");
                    *static_cast<uint8_t *>(data) = 1;
                    device.lastRange = {};
                    vma::FlushAllocation(allocator, held.allocation, size / 2, VK_WHOLE_SIZE);
                    auto &range = device.lastRange;
                    if (device.flags[held.type] & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)
                        Check(!range.memory, "coherent memory flushed");
                    else
                    {
                        VkDeviceSize memorySize = held.resource->memory->size;
                        Check(As<Memory>(range.memory) == held.resource->memory && range.offset % device.atom == 0 && (range.size % device.atom == 0 || range.offset + range.size == memorySize), "a flush by atoms");
                        Check(range.offset >= held.resource->offset && range.offset <= held.resource->offset + size / 2 && range.offset + range.size >= held.resource->offset + size && range.offset + range.size <= memorySize, "a flush's range");
                    }
                    vma::UnmapMemory(allocator, held.allocation);
                }
            }
            else if (!all.empty())
            {
                size_t which = Random(all.size());
                Free(allocator, all[which]);
                all[which] = all.back();
                all.pop_back();
            }
            if (step % 500 == 0)
                CheckPlaces(all);
        }
        CheckPlaces(all);
        printf("in any order: %s\n", device.most <= 128 && made > 2500 ? "at most 128 memory objects" : "too many memory objects");
        for (auto &held : all)
            Free(allocator, held);
        End(allocator);
    }
    // A device with room for a few objects only: what does not fit is
    // answered, and what is let go can be had again.
    device.objectsAllowed = 3;
    {
        auto allocator = Start();
        std::vector<Held> all;
        Held held;
        while (MakeImage(allocator, MiB / 2, 4096, false, &held) == VK_SUCCESS)
            all.push_back(held);
        CheckPlaces(all);
        printf("three objects hold %zu images of 512 KiB\n", all.size());
        Free(allocator, all.back());
        all.pop_back();
        Check(MakeImage(allocator, MiB / 2, 4096, false, &held) == VK_SUCCESS, "room again");
        all.push_back(held);
        for (auto &one : all)
            Free(allocator, one);
        End(allocator);
    }
    device.objectsAllowed = SIZE_MAX;
    // From four threads.
    {
        auto allocator = Start();
        std::vector<std::thread> threads;
        std::vector<Held> kept[4];
        for (int number = 0; number < 4; ++number)
        {
            threads.emplace_back([&, number] {
                auto &all = kept[number];
                for (int step = 0; step < 2000; ++step)
                {
                    Held held;
                    if (MakeImage(allocator, 4096 * (1 + (step * 7 + number) % 40), 4096, false, &held) == VK_SUCCESS)
                        all.push_back(held);
                    if (step % 3)
                    {
                        size_t which = static_cast<size_t>(step) * 31 % all.size();
                        Free(allocator, all[which]);
                        all[which] = all.back();
                        all.pop_back();
                    }
                }
            });
        }
        for (auto &thread : threads)
            thread.join();
        std::vector<Held> all;
        for (auto &some : kept)
            all.insert(all.end(), some.begin(), some.end());
        CheckPlaces(all);
        printf("four threads: %zu images\n", all.size());
        for (auto &held : all)
            Free(allocator, held);
        End(allocator);
    }
    printf("%d failures\n", failures);
    return failures ? 1 : 0;
}
