// ANGLE's vma:: interface (vk_mem_alloc_wrapper.h) without the Vulkan
// Memory Allocator: WebKit's copy of ANGLE leaves third_party's
// vulkan_memory_allocator out, and the port builds no third-party library.
// What ANGLE asks of it, on Vulkan's own calls:
//
// - allocations are ranges of blocks, one VkDeviceMemory each, of the
//   memory type VMA would choose: of the resource's types and the required
//   flags, the one with the most of the preferred flags. A block is as
//   VMA's: the first of a type an eighth of ANGLE's preferred size (1 MiB
//   of 8), each next one twice it, never past an eighth of its heap; past
//   sixteen blocks of a type larger ones (up to 64 MiB), since a driver
//   has room for a few hundred memory objects a program only (brixOS: 512,
//   256 of them mapped for the card). What takes more than half a block,
//   and what ANGLE asks to have alone, is a memory object of its own;
// - an image takes whole pages of bufferImageGranularity, so no neighbour
//   can share one with it;
// - a block is mapped whole, once, when something in it is first mapped,
//   and stays so; flushes and invalidations are aligned to nonCoherentAtomSize, and none
//   for coherent memory;
// - a virtual block (ANGLE's buffer suballocation) hands out ranges first
//   fit, the linear flag's order being an optimization only.
#include "libANGLE/renderer/vulkan/vk_mem_alloc_wrapper.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <vector>

namespace
{
// A device memory object, and what of it is free (offset, size: no two
// ranges touch).
struct Block
{
    VkDeviceMemory memory;
    VkDeviceSize size;
    uint32_t type;
    uint32_t used;
    void *mapped;
    std::map<VkDeviceSize, VkDeviceSize> free;
};
}  // namespace

struct VmaAllocator_T
{
    VkPhysicalDevice physicalDevice;
    VkDevice device;
    VkPhysicalDeviceMemoryProperties memory;
    VkDeviceSize atomSize;
    VkDeviceSize imageGranularity;
    VkDeviceSize preferredBlockSize;
    std::mutex lock;
    // (Of each memory type: the blocks shared, in the order made.)
    std::vector<std::unique_ptr<Block>> blocks[VK_MAX_MEMORY_TYPES];
    uint32_t objectCount;
    VkDeviceSize objectBytes;
    uint64_t allocationCount;
    uint64_t allocationBytes;
};

struct VmaAllocation_T
{
    Block *block;
    // (A memory object of its own: the block is this allocation's.)
    bool alone;
    VkDeviceSize offset;
    VkDeviceSize size;
    // (What it takes of the block: its size rounded up.)
    VkDeviceSize taken;
};

struct VirtualRange
{
    VkDeviceSize size;
    void *userData;
};

struct VmaVirtualBlock_T
{
    VkDeviceSize size;
    std::map<VkDeviceSize, VirtualRange> ranges;
};

namespace vma
{
namespace
{
uint32_t BitCount(uint32_t value)
{
    uint32_t count = 0;
    for (; value; value &= value - 1)
        ++count;
    return count;
}

// VMA's choice: of the types allowed, those with every required flag, the
// one missing the fewest preferred flags.
VkResult ChooseType(VmaAllocator allocator,
                    uint32_t typeBits,
                    VkMemoryPropertyFlags required,
                    VkMemoryPropertyFlags preferred,
                    uint32_t *typeOut)
{
    uint32_t best = UINT32_MAX;
    uint32_t bestCost = UINT32_MAX;
    for (uint32_t type = 0; type < allocator->memory.memoryTypeCount; ++type)
    {
        if (!(typeBits & (1u << type)))
            continue;
        VkMemoryPropertyFlags flags = allocator->memory.memoryTypes[type].propertyFlags;
        if ((flags & required) != required)
            continue;
        uint32_t cost = BitCount(preferred & ~flags);
        if (cost < bestCost)
        {
            best = type;
            bestCost = cost;
        }
    }
    if (best == UINT32_MAX)
        return VK_ERROR_FEATURE_NOT_PRESENT;
    *typeOut = best;
    return VK_SUCCESS;
}

// (Sizes of a program's resources: no sum of them comes near 2^64.)
VkDeviceSize RoundUp(VkDeviceSize value, VkDeviceSize to)
{
    return to > 1 ? (value + to - 1) / to * to : value;
}

bool Coherent(VmaAllocator allocator, uint32_t type)
{
    return allocator->memory.memoryTypes[type].propertyFlags & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
}

// A memory object of SIZE bytes, all free.
VkResult MakeBlock(VmaAllocator allocator, uint32_t type, VkDeviceSize size, std::unique_ptr<Block> *blockOut)
{
    VkMemoryAllocateInfo info = {};
    info.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    info.allocationSize = size;
    info.memoryTypeIndex = type;
    VkDeviceMemory memory = VK_NULL_HANDLE;
    VkResult result = vkAllocateMemory(allocator->device, &info, nullptr, &memory);
    if (result != VK_SUCCESS)
        return result;
    auto block = std::make_unique<Block>();
    block->memory = memory;
    block->size = size;
    block->type = type;
    block->used = 0;
    block->mapped = nullptr;
    block->free[0] = size;
    allocator->objectCount += 1;
    allocator->objectBytes += size;
    *blockOut = std::move(block);
    return VK_SUCCESS;
}

void FreeBlock(VmaAllocator allocator, Block &block)
{
    if (block.mapped)
        vkUnmapMemory(allocator->device, block.memory);
    vkFreeMemory(allocator->device, block.memory, nullptr);
    allocator->objectCount -= 1;
    allocator->objectBytes -= block.size;
}

VkResult MapBlock(VmaAllocator allocator, Block &block)
{
    if (block.mapped)
        return VK_SUCCESS;
    VkResult result = vkMapMemory(allocator->device, block.memory, 0, VK_WHOLE_SIZE, 0, &block.mapped);
    if (result != VK_SUCCESS)
        block.mapped = nullptr;
    return result;
}

// SIZE bytes of BLOCK at a multiple of ALIGNMENT, out of its first free
// range that holds them.
bool TakeRange(Block &block, VkDeviceSize size, VkDeviceSize alignment, VkDeviceSize *offsetOut)
{
    for (auto at = block.free.begin(); at != block.free.end(); ++at)
    {
        VkDeviceSize start = at->first;
        VkDeviceSize end = start + at->second;
        VkDeviceSize offset = RoundUp(start, alignment);
        if (offset >= end || end - offset < size)
            continue;
        block.free.erase(at);
        if (offset > start)
            block.free[start] = offset - start;
        if (offset + size < end)
            block.free[offset + size] = end - offset - size;
        block.used += 1;
        *offsetOut = offset;
        return true;
    }
    return false;
}

void GiveRange(Block &block, VkDeviceSize offset, VkDeviceSize size)
{
    auto next = block.free.lower_bound(offset);
    if (next != block.free.end() && next->first == offset + size)
    {
        size += next->second;
        next = block.free.erase(next);
    }
    if (next != block.free.begin())
    {
        auto before = std::prev(next);
        if (before->first + before->second == offset)
        {
            offset = before->first;
            size += before->second;
            block.free.erase(before);
        }
    }
    block.free[offset] = size;
    block.used -= 1;
}

// How large TYPE's next block may be (see above).
VkDeviceSize LargestBlock(VmaAllocator allocator, uint32_t type)
{
    constexpr size_t blocksOfASize = 16;
    constexpr VkDeviceSize mostBytes = 64 * 1024 * 1024;
    VkDeviceSize size = allocator->preferredBlockSize;
    for (size_t count = allocator->blocks[type].size(); count >= blocksOfASize && size < mostBytes; count -= blocksOfASize)
        size *= 2;
    VkDeviceSize heap = allocator->memory.memoryHeaps[allocator->memory.memoryTypes[type].heapIndex].size;
    return std::min(size, heap / 8);
}

// A range of a block of TYPE's, a new one when none has room; false when
// what is asked is better a memory object of its own.
bool TakeShared(VmaAllocator allocator, uint32_t type, VkDeviceSize size, VkDeviceSize alignment, VmaAllocation allocation)
{
    auto &blocks = allocator->blocks[type];
    VkDeviceSize largest = LargestBlock(allocator, type);
    if (size > largest / 2)
        return false;
    for (auto &block : blocks)
    {
        if (TakeRange(*block, size, alignment, &allocation->offset))
        {
            allocation->block = block.get();
            return true;
        }
    }
    // (As VMA: down to an eighth, but larger than the blocks there are
    // and twice what is asked.)
    VkDeviceSize most = 0;
    for (auto &block : blocks)
        most = std::max(most, block->size);
    VkDeviceSize wanted = largest;
    for (int step = 0; step < 3 && wanted / 2 > most && wanted / 2 >= size * 2; ++step)
        wanted /= 2;
    std::unique_ptr<Block> made;
    // (No room for so much: a half, down to what still holds it twice.)
    while (MakeBlock(allocator, type, wanted, &made) != VK_SUCCESS)
    {
        wanted /= 2;
        if (wanted < size * 2)
            return false;
    }
    if (!TakeRange(*made, size, alignment, &allocation->offset))
    {
        FreeBlock(allocator, *made);
        return false;
    }
    allocation->block = made.get();
    blocks.push_back(std::move(made));
    return true;
}

// What ALLOCATION took given back. An empty block goes unless it is its
// type's only empty one: a page that lets its last image go and makes the
// next one does not ask the system for memory each time.
void GiveBack(VmaAllocator allocator, VmaAllocation allocation)
{
    Block *block = allocation->block;
    if (allocation->alone)
    {
        FreeBlock(allocator, *block);
        delete block;
        return;
    }
    GiveRange(*block, allocation->offset, allocation->taken);
    if (block->used)
        return;
    auto &blocks = allocator->blocks[block->type];
    bool another = std::any_of(blocks.begin(), blocks.end(), [&](const auto &other) { return other.get() != block && !other->used; });
    if (!another)
        return;
    FreeBlock(allocator, *block);
    blocks.erase(std::find_if(blocks.begin(), blocks.end(), [&](const auto &other) { return other.get() == block; }));
}

VkResult Allocate(VmaAllocator allocator,
                  const VkMemoryRequirements &requirements,
                  uint32_t typeBits,
                  VkMemoryPropertyFlags required,
                  VkMemoryPropertyFlags preferred,
                  bool mapped,
                  bool image,
                  bool alone,
                  VmaAllocation *allocationOut)
{
    uint32_t type = 0;
    VkResult result = ChooseType(allocator, requirements.memoryTypeBits & typeBits, required, preferred, &type);
    if (result != VK_SUCCESS)
        return result;
    bool hostVisible = allocator->memory.memoryTypes[type].propertyFlags & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT;
    VkDeviceSize whole = image ? allocator->imageGranularity : 1;
    // (Flushed and invalidated by whole atoms: none shared.)
    if (hostVisible && !Coherent(allocator, type))
        whole = std::max(whole, allocator->atomSize);
    // (Both powers of two, as Vulkan has every alignment.)
    VkDeviceSize alignment = std::max(requirements.alignment, whole);
    auto allocation = std::make_unique<VmaAllocation_T>();
    allocation->size = requirements.size;
    allocation->taken = RoundUp(std::max<VkDeviceSize>(requirements.size, 1), whole);
    std::lock_guard<std::mutex> guard(allocator->lock);
    if (alone || !TakeShared(allocator, type, allocation->taken, alignment, allocation.get()))
    {
        std::unique_ptr<Block> made;
        result = MakeBlock(allocator, type, requirements.size, &made);
        if (result != VK_SUCCESS)
            return result;
        made->used = 1;
        made->free.clear();
        allocation->alone = true;
        allocation->offset = 0;
        allocation->block = made.release();
    }
    if (mapped && hostVisible)
    {
        result = MapBlock(allocator, *allocation->block);
        if (result != VK_SUCCESS)
        {
            GiveBack(allocator, allocation.get());
            return result;
        }
    }
    allocator->allocationCount += 1;
    allocator->allocationBytes += requirements.size;
    *allocationOut = allocation.release();
    return VK_SUCCESS;
}

// A range of an allocation for vkFlush/vkInvalidateMappedMemoryRanges, or
// false for coherent memory (nothing to do).
bool AtomRange(VmaAllocator allocator,
               VmaAllocation allocation,
               VkDeviceSize offset,
               VkDeviceSize size,
               VkMappedMemoryRange *range)
{
    if (Coherent(allocator, allocation->block->type))
        return false;
    VkDeviceSize atom = allocator->atomSize ? allocator->atomSize : 1;
    VkDeviceSize start = (allocation->offset + offset) / atom * atom;
    VkDeviceSize end = allocation->offset + (size == VK_WHOLE_SIZE ? allocation->size : offset + size);
    end = std::min(RoundUp(end, atom), allocation->block->size);
    *range = {};
    range->sType = VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE;
    range->memory = allocation->block->memory;
    range->offset = start;
    // (A whole number of atoms, or up to the memory's end.)
    range->size = end - start;
    return end > start;
}

VmaVirtualAllocation HandleOf(VkDeviceSize offset)
{
    return reinterpret_cast<VmaVirtualAllocation>(static_cast<uintptr_t>(offset + 1));
}
}  // namespace

VkResult InitAllocator(VkPhysicalDevice physicalDevice,
                       VkDevice device,
                       VkInstance instance,
                       uint32_t apiVersion,
                       VkDeviceSize preferredLargeHeapBlockSize,
                       VmaAllocator *pAllocator)
{
    VmaAllocator allocator = new VmaAllocator_T();
    allocator->physicalDevice = physicalDevice;
    allocator->device = device;
    vkGetPhysicalDeviceMemoryProperties(physicalDevice, &allocator->memory);
    VkPhysicalDeviceProperties properties;
    vkGetPhysicalDeviceProperties(physicalDevice, &properties);
    allocator->atomSize = properties.limits.nonCoherentAtomSize;
    allocator->imageGranularity = std::max<VkDeviceSize>(properties.limits.bufferImageGranularity, 1);
    allocator->preferredBlockSize = preferredLargeHeapBlockSize ? preferredLargeHeapBlockSize : 8 * 1024 * 1024;
    allocator->objectCount = 0;
    allocator->objectBytes = 0;
    allocator->allocationCount = 0;
    allocator->allocationBytes = 0;
    *pAllocator = allocator;
    return VK_SUCCESS;
}

void DestroyAllocator(VmaAllocator allocator)
{
    // (Before the device goes: vk::Renderer::onDestroy.)
    if (allocator)
    {
        for (auto &blocks : allocator->blocks)
        {
            for (auto &block : blocks)
                FreeBlock(allocator, *block);
        }
    }
    delete allocator;
}

void FreeMemory(VmaAllocator allocator, VmaAllocation allocation)
{
    if (!allocation)
        return;
    {
        std::lock_guard<std::mutex> guard(allocator->lock);
        allocator->allocationCount -= 1;
        allocator->allocationBytes -= allocation->size;
        GiveBack(allocator, allocation);
    }
    delete allocation;
}

VkResult CreateBuffer(VmaAllocator allocator,
                      const VkBufferCreateInfo *pBufferCreateInfo,
                      VkMemoryPropertyFlags requiredFlags,
                      VkMemoryPropertyFlags preferredFlags,
                      bool persistentlyMapped,
                      uint32_t *pMemoryTypeIndexOut,
                      VkBuffer *pBuffer,
                      VmaAllocation *pAllocation)
{
    VkResult result = vkCreateBuffer(allocator->device, pBufferCreateInfo, nullptr, pBuffer);
    if (result != VK_SUCCESS)
        return result;
    VkMemoryRequirements requirements;
    vkGetBufferMemoryRequirements(allocator->device, *pBuffer, &requirements);
    result = Allocate(allocator, requirements, UINT32_MAX, requiredFlags, preferredFlags, persistentlyMapped, false, false, pAllocation);
    if (result == VK_SUCCESS)
    {
        result = vkBindBufferMemory(allocator->device, *pBuffer, (*pAllocation)->block->memory, (*pAllocation)->offset);
        if (result != VK_SUCCESS)
        {
            FreeMemory(allocator, *pAllocation);
            *pAllocation = VK_NULL_HANDLE;
        }
    }
    if (result != VK_SUCCESS)
    {
        vkDestroyBuffer(allocator->device, *pBuffer, nullptr);
        *pBuffer = VK_NULL_HANDLE;
        return result;
    }
    *pMemoryTypeIndexOut = (*pAllocation)->block->type;
    return VK_SUCCESS;
}

VkResult AllocateAndBindMemoryForImage(VmaAllocator allocator,
                                       VkImage *pImage,
                                       VkMemoryPropertyFlags requiredFlags,
                                       VkMemoryPropertyFlags preferredFlags,
                                       uint32_t memoryTypeBits,
                                       bool allocateDedicatedMemory,
                                       VmaAllocation *pAllocationOut,
                                       uint32_t *pMemoryTypeIndexOut,
                                       VkDeviceSize *sizeOut)
{
    VkMemoryRequirements requirements;
    vkGetImageMemoryRequirements(allocator->device, *pImage, &requirements);
    VkResult result = Allocate(allocator, requirements, memoryTypeBits ? memoryTypeBits : UINT32_MAX, requiredFlags, preferredFlags, false, true, allocateDedicatedMemory, pAllocationOut);
    if (result != VK_SUCCESS)
        return result;
    result = vkBindImageMemory(allocator->device, *pImage, (*pAllocationOut)->block->memory, (*pAllocationOut)->offset);
    if (result != VK_SUCCESS)
    {
        FreeMemory(allocator, *pAllocationOut);
        *pAllocationOut = VK_NULL_HANDLE;
        return result;
    }
    *pMemoryTypeIndexOut = (*pAllocationOut)->block->type;
    *sizeOut = requirements.size;
    return VK_SUCCESS;
}

VkResult FindMemoryTypeIndexForBufferInfo(VmaAllocator allocator,
                                          const VkBufferCreateInfo *pBufferCreateInfo,
                                          VkMemoryPropertyFlags requiredFlags,
                                          VkMemoryPropertyFlags preferredFlags,
                                          bool persistentlyMappedBuffers,
                                          uint32_t *pMemoryTypeIndexOut)
{
    VkBuffer buffer = VK_NULL_HANDLE;
    VkResult result = vkCreateBuffer(allocator->device, pBufferCreateInfo, nullptr, &buffer);
    if (result != VK_SUCCESS)
        return result;
    VkMemoryRequirements requirements;
    vkGetBufferMemoryRequirements(allocator->device, buffer, &requirements);
    vkDestroyBuffer(allocator->device, buffer, nullptr);
    return ChooseType(allocator, requirements.memoryTypeBits, requiredFlags, preferredFlags, pMemoryTypeIndexOut);
}

VkResult FindMemoryTypeIndexForImageInfo(VmaAllocator allocator,
                                         const VkImageCreateInfo *pImageCreateInfo,
                                         VkMemoryPropertyFlags requiredFlags,
                                         VkMemoryPropertyFlags preferredFlags,
                                         bool allocateDedicatedMemory,
                                         uint32_t *pMemoryTypeIndexOut)
{
    VkImage image = VK_NULL_HANDLE;
    VkResult result = vkCreateImage(allocator->device, pImageCreateInfo, nullptr, &image);
    if (result != VK_SUCCESS)
        return result;
    VkMemoryRequirements requirements;
    vkGetImageMemoryRequirements(allocator->device, image, &requirements);
    vkDestroyImage(allocator->device, image, nullptr);
    return ChooseType(allocator, requirements.memoryTypeBits, requiredFlags, preferredFlags, pMemoryTypeIndexOut);
}

void GetMemoryTypeProperties(VmaAllocator allocator, uint32_t memoryTypeIndex, VkMemoryPropertyFlags *pFlags)
{
    *pFlags = allocator->memory.memoryTypes[memoryTypeIndex].propertyFlags;
}

VkResult MapMemory(VmaAllocator allocator, VmaAllocation allocation, void **ppData)
{
    std::lock_guard<std::mutex> guard(allocator->lock);
    VkResult result = MapBlock(allocator, *allocation->block);
    if (result != VK_SUCCESS)
        return result;
    *ppData = static_cast<uint8_t *>(allocation->block->mapped) + allocation->offset;
    return VK_SUCCESS;
}

void UnmapMemory(VmaAllocator allocator, VmaAllocation allocation)
{
    // (The block stays mapped until it goes.)
}

void FlushAllocation(VmaAllocator allocator, VmaAllocation allocation, VkDeviceSize offset, VkDeviceSize size)
{
    VkMappedMemoryRange range;
    if (AtomRange(allocator, allocation, offset, size, &range))
        vkFlushMappedMemoryRanges(allocator->device, 1, &range);
}

void InvalidateAllocation(VmaAllocator allocator, VmaAllocation allocation, VkDeviceSize offset, VkDeviceSize size)
{
    VkMappedMemoryRange range;
    if (AtomRange(allocator, allocation, offset, size, &range))
        vkInvalidateMappedMemoryRanges(allocator->device, 1, &range);
}

void BuildStatsString(VmaAllocator allocator, char **statsString, VkBool32 detailedMap)
{
    char *text = static_cast<char *>(malloc(200));
    std::lock_guard<std::mutex> guard(allocator->lock);
    snprintf(text, 200, "{\"Total\": {\"BlockCount\": %llu, \"BlockBytes\": %llu, \"AllocationCount\": %llu, \"AllocationBytes\": %llu}}",
             static_cast<unsigned long long>(allocator->objectCount),
             static_cast<unsigned long long>(allocator->objectBytes),
             static_cast<unsigned long long>(allocator->allocationCount),
             static_cast<unsigned long long>(allocator->allocationBytes));
    *statsString = text;
}

void FreeStatsString(VmaAllocator allocator, char *statsString)
{
    free(statsString);
}

VkResult CreateVirtualBlock(VkDeviceSize size, VirtualBlockCreateFlags flags, VmaVirtualBlock *pVirtualBlock)
{
    VmaVirtualBlock block = new VmaVirtualBlock_T();
    block->size = size;
    *pVirtualBlock = block;
    return VK_SUCCESS;
}

void DestroyVirtualBlock(VmaVirtualBlock virtualBlock)
{
    delete virtualBlock;
}

VkResult VirtualAllocate(VmaVirtualBlock virtualBlock,
                         VkDeviceSize size,
                         VkDeviceSize alignment,
                         VmaVirtualAllocation *pAllocation,
                         VkDeviceSize *pOffset)
{
    if (alignment == 0)
        alignment = 1;
    VkDeviceSize start = 0;
    for (const auto &[offset, range] : virtualBlock->ranges)
    {
        VkDeviceSize candidate = (start + alignment - 1) / alignment * alignment;
        if (candidate + size <= offset)
        {
            start = candidate;
            break;
        }
        start = offset + range.size;
    }
    VkDeviceSize candidate = (start + alignment - 1) / alignment * alignment;
    auto at = virtualBlock->ranges.lower_bound(candidate);
    if (candidate + size > virtualBlock->size || (at != virtualBlock->ranges.end() && candidate + size > at->first))
        return VK_ERROR_OUT_OF_DEVICE_MEMORY;
    virtualBlock->ranges[candidate] = { size, nullptr };
    *pAllocation = HandleOf(candidate);
    *pOffset = candidate;
    return VK_SUCCESS;
}

void VirtualFree(VmaVirtualBlock virtualBlock, VmaVirtualAllocation allocation, VkDeviceSize offset)
{
    virtualBlock->ranges.erase(offset);
}

VkBool32 IsVirtualBlockEmpty(VmaVirtualBlock virtualBlock)
{
    return virtualBlock->ranges.empty() ? VK_TRUE : VK_FALSE;
}

void GetVirtualAllocationInfo(VmaVirtualBlock virtualBlock,
                              VmaVirtualAllocation allocation,
                              VkDeviceSize offset,
                              VkDeviceSize *sizeOut,
                              void **pUserDataOut)
{
    auto at = virtualBlock->ranges.find(offset);
    *sizeOut = at == virtualBlock->ranges.end() ? 0 : at->second.size;
    *pUserDataOut = at == virtualBlock->ranges.end() ? nullptr : at->second.userData;
}

void ClearVirtualBlock(VmaVirtualBlock virtualBlock)
{
    virtualBlock->ranges.clear();
}

void SetVirtualAllocationUserData(VmaVirtualBlock virtualBlock, VkDeviceSize offset, void *pUserData)
{
    auto at = virtualBlock->ranges.find(offset);
    if (at != virtualBlock->ranges.end())
        at->second.userData = pUserData;
}

void CalculateVirtualBlockStats(VmaVirtualBlock virtualBlock, StatInfo *pStatInfo)
{
    *pStatInfo = {};
    pStatInfo->basicInfo.blockCount = 1;
    pStatInfo->basicInfo.blockBytes = virtualBlock->size;
    pStatInfo->allocationSizeMin = VK_WHOLE_SIZE;
    pStatInfo->unusedRangeSizeMin = VK_WHOLE_SIZE;
    VkDeviceSize end = 0;
    auto unused = [&](VkDeviceSize gap) {
        if (!gap)
            return;
        pStatInfo->unusedRangeCount += 1;
        if (gap < pStatInfo->unusedRangeSizeMin)
            pStatInfo->unusedRangeSizeMin = gap;
        if (gap > pStatInfo->unusedRangeSizeMax)
            pStatInfo->unusedRangeSizeMax = gap;
    };
    for (const auto &[offset, range] : virtualBlock->ranges)
    {
        pStatInfo->basicInfo.allocationCount += 1;
        pStatInfo->basicInfo.allocationBytes += range.size;
        if (range.size < pStatInfo->allocationSizeMin)
            pStatInfo->allocationSizeMin = range.size;
        if (range.size > pStatInfo->allocationSizeMax)
            pStatInfo->allocationSizeMax = range.size;
        unused(offset - end);
        end = offset + range.size;
    }
    unused(virtualBlock->size - end);
}

void BuildVirtualBlockStatsString(VmaVirtualBlock virtualBlock, char **ppStatsString, VkBool32 detailedMap)
{
    StatInfo info;
    CalculateVirtualBlockStats(virtualBlock, &info);
    char *text = static_cast<char *>(malloc(160));
    snprintf(text, 160, "{\"Size\": %llu, \"Allocations\": %u, \"AllocationBytes\": %llu}",
             static_cast<unsigned long long>(virtualBlock->size), info.basicInfo.allocationCount,
             static_cast<unsigned long long>(info.basicInfo.allocationBytes));
    *ppStatsString = text;
}

void FreeVirtualBlockStatsString(VmaVirtualBlock virtualBlock, char *pStatsString)
{
    free(pStatsString);
}
}  // namespace vma
