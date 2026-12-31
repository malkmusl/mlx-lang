// The GPU compositor's frames handed to the window without a copy on the
// processor (PORT.md, "Compositing"): the composed frame is a VkImage of
// the port's on ANGLE's VkDevice (B8G8R8A8, the desktop's ARGB words in
// memory), which ANGLE renders into as an EGLImage
// (EGL_ANGLE_vulkan_image), and the window's buffer (a wl_shm pool's
// memory) is imported into the same device as host memory
// (VK_EXT_external_memory_host, which ANGLE enables where the driver has
// it): a copy on ANGLE's queue writes the frame into the buffer the
// Wayland compositor reads. MlxLayerTreeHost.cpp does the GL and EGL side
// (the image, glReleaseTexturesANGLE before the copy and
// glAcquireTexturesANGLE after, the queue's lock), and may have another
// thread wait for the copy (mlxVulkanPresenterFinish); this file, compiled
// with vulkan/vulkan.h (mlx-vulkan's) in libANGLE.a, the Vulkan side.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <vulkan/vulkan.h>

namespace {

struct Presenter {
    VkPhysicalDevice physicalDevice { VK_NULL_HANDLE };
    VkDevice device { VK_NULL_HANDLE };
    VkQueue queue { VK_NULL_HANDLE };
    uint32_t family { 0 };
    VkDeviceSize hostAlignment { 4096 };
    PFN_vkGetMemoryHostPointerPropertiesEXT hostPointerProperties { nullptr };
    VkCommandPool pool { VK_NULL_HANDLE };
    VkCommandBuffer commands { VK_NULL_HANDLE };
    VkFence fence { VK_NULL_HANDLE };
    VkImage image { VK_NULL_HANDLE };
    VkDeviceMemory imageMemory { VK_NULL_HANDLE };
    VkImageCreateInfo imageInfo { };
    // The window's buffers imported (their pages pinned by the driver:
    // on amdgpu tens of milliseconds for a frame's worth), kept across
    // frames: a window has a few buffers, reused frame after frame. An
    // import unused for a while goes, as the window's buffers do on a
    // resize.
    struct Import {
        uintptr_t base { 0 };
        VkDeviceSize size { 0 };
        VkBuffer buffer { VK_NULL_HANDLE };
        VkDeviceMemory memory { VK_NULL_HANDLE };
        uint64_t lastUsed { 0 };
    };
    static constexpr int importCount = 4;
    static constexpr uint64_t importKept = 60;
    Import imports[importCount];
    uint64_t copies { 0 };
    // (The device lost, or a copy it never ended: nothing is asked of it
    // any more.)
    bool lost { false };
    // The last copy submitted and not waited for yet
    // (mlxVulkanPresenterFinish), and whether its import was new.
    bool copying { false };
    bool fresh { false };
    struct timespec submitted { };
    double submitMilliseconds { 0 };
};

// How long a copy is waited for: a card that hangs is given up by its
// driver long before; past this the driver itself is taken for hung, and
// the window goes on without it.
constexpr uint64_t copyWaitNanoseconds = 10ull * 1000 * 1000 * 1000;

// The most rectangles one copy takes; more are copied as the whole.
constexpr int mostRectangles = 32;

void freeImport(Presenter& p, Presenter::Import& import)
{
    if (import.buffer)
        vkDestroyBuffer(p.device, import.buffer, nullptr);
    if (import.memory)
        vkFreeMemory(p.device, import.memory, nullptr);
    import = { };
}

uint32_t memoryType(Presenter& p, uint32_t bits, VkMemoryPropertyFlags wanted)
{
    VkPhysicalDeviceMemoryProperties properties;
    vkGetPhysicalDeviceMemoryProperties(p.physicalDevice, &properties);
    for (uint32_t i = 0; i < properties.memoryTypeCount; ++i) {
        if ((bits & (1u << i)) && (properties.memoryTypes[i].propertyFlags & wanted) == wanted)
            return i;
    }
    for (uint32_t i = 0; i < properties.memoryTypeCount; ++i) {
        if (bits & (1u << i))
            return i;
    }
    return UINT32_MAX;
}

void destroyImage(Presenter& p)
{
    if (p.image)
        vkDestroyImage(p.device, p.image, nullptr);
    if (p.imageMemory)
        vkFreeMemory(p.device, p.imageMemory, nullptr);
    p.image = VK_NULL_HANDLE;
    p.imageMemory = VK_NULL_HANDLE;
}

// The copy submitted last, waited for: 1 when it is done, -1 when the device
// is lost, or did not end it.
int finishCopy(Presenter& p)
{
    p.copying = false;
    VkResult result = vkWaitForFences(p.device, 1, &p.fence, VK_TRUE, copyWaitNanoseconds);
    if (result != VK_TIMEOUT)
        vkResetFences(p.device, 1, &p.fence);
    static bool trace = getenv("MLX_TRACE_COMPOSITOR");
    if (trace) {
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        double waited = (now.tv_sec - p.submitted.tv_sec) * 1000.0 + (now.tv_nsec - p.submitted.tv_nsec) / 1e6;
        fprintf(stderr, "presenter: import %s, submit %.1f wait %.1f ms\n", p.fresh ? "new" : "kept", p.submitMilliseconds, waited);
    }
    if (result != VK_ERROR_DEVICE_LOST && result != VK_TIMEOUT)
        return result == VK_SUCCESS ? 1 : 0;
    // (Lost, the device has stopped, and the window's memory is free of
    // it. Not ended, the copy may still write there: it keeps its hold.)
    p.lost = true;
    if (result == VK_ERROR_DEVICE_LOST) {
        for (auto& import : p.imports)
            freeImport(p, import);
    }
    return -1;
}

// The image layout GL_EXT_semaphore names (what glReleaseTexturesANGLE
// gives) as Vulkan's.
VkImageLayout vulkanLayout(uint32_t glLayout)
{
    switch (glLayout) {
    case 0x958D: return VK_IMAGE_LAYOUT_GENERAL;
    case 0x958E: return VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
    case 0x958F: return VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL;
    case 0x9590: return VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL;
    case 0x9591: return VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    case 0x9592: return VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
    case 0x9593: return VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
    default: return VK_IMAGE_LAYOUT_UNDEFINED;
    }
}

} // namespace

// A presenter on ANGLE's device (its handles from EGL_ANGLE_device_vulkan),
// or null when the device cannot import host memory.
extern "C" void* mlxVulkanPresenterCreate(void* physicalDevice, void* device, void* queue, uint32_t family)
{
    auto* p = new Presenter;
    p->physicalDevice = static_cast<VkPhysicalDevice>(physicalDevice);
    p->device = static_cast<VkDevice>(device);
    p->queue = static_cast<VkQueue>(queue);
    p->family = family;
    p->hostPointerProperties = reinterpret_cast<PFN_vkGetMemoryHostPointerPropertiesEXT>(vkGetDeviceProcAddr(p->device, "vkGetMemoryHostPointerPropertiesEXT"));
    VkPhysicalDeviceExternalMemoryHostPropertiesEXT host { };
    host.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_EXTERNAL_MEMORY_HOST_PROPERTIES_EXT;
    VkPhysicalDeviceProperties2 properties { };
    properties.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2;
    properties.pNext = &host;
    vkGetPhysicalDeviceProperties2(p->physicalDevice, &properties);
    if (host.minImportedHostPointerAlignment)
        p->hostAlignment = host.minImportedHostPointerAlignment;
    VkCommandPoolCreateInfo poolInfo { };
    poolInfo.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
    poolInfo.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
    poolInfo.queueFamilyIndex = family;
    VkFenceCreateInfo fenceInfo { };
    fenceInfo.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
    const char* failed = nullptr;
    if (!p->hostPointerProperties)
        failed = "no vkGetMemoryHostPointerPropertiesEXT";
    else if (vkCreateCommandPool(p->device, &poolInfo, nullptr, &p->pool) != VK_SUCCESS)
        failed = "no command pool";
    else if (vkCreateFence(p->device, &fenceInfo, nullptr, &p->fence) != VK_SUCCESS)
        failed = "no fence";
    if (failed) {
        if (getenv("MLX_TRACE_COMPOSITOR"))
            fprintf(stderr, "compositor: no presenter: %s\n", failed);
        if (p->pool)
            vkDestroyCommandPool(p->device, p->pool, nullptr);
        delete p;
        return nullptr;
    }
    VkCommandBufferAllocateInfo allocateInfo { };
    allocateInfo.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
    allocateInfo.commandPool = p->pool;
    allocateInfo.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    allocateInfo.commandBufferCount = 1;
    vkAllocateCommandBuffers(p->device, &allocateInfo, &p->commands);
    return p;
}

// The presenter gone with its device lost. ANGLE, which lost it too, never
// lets go of its views of the image: the image, the pool and the fence go
// with the process. The window's memory is let go of here (every copy was
// waited for), unless mlxVulkanPresenterCopy did, or could not.
extern "C" void mlxVulkanPresenterAbandon(void* presenter)
{
    auto* p = static_cast<Presenter*>(presenter);
    if (!p)
        return;
    if (!p->lost) {
        for (auto& import : p->imports)
            freeImport(*p, import);
    }
    delete p;
}

extern "C" void mlxVulkanPresenterDestroy(void* presenter)
{
    auto* p = static_cast<Presenter*>(presenter);
    if (!p)
        return;
    // (Its copies were waited for; ANGLE's work on the image is finished
    // by the caller, glFinish: the queue is ANGLE's, not to be waited on
    // here unlocked.)
    destroyImage(*p);
    for (auto& import : p->imports)
        freeImport(*p, import);
    vkDestroyFence(p->device, p->fence, nullptr);
    vkDestroyCommandPool(p->device, p->pool, nullptr);
    delete p;
}

// The frame's image of WIDTH x HEIGHT (made anew, the last one gone): its
// VkImage into IMAGE and its VkImageCreateInfo into INFO, what
// eglCreateImageKHR's EGL_VULKAN_IMAGE_ANGLE takes; false when it cannot
// be made.
extern "C" bool mlxVulkanPresenterMakeImage(void* presenter, int width, int height, void** image, const void** info)
{
    auto& p = *static_cast<Presenter*>(presenter);
    destroyImage(p);
    VkImageCreateInfo& imageInfo = p.imageInfo;
    imageInfo = { };
    imageInfo.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
    imageInfo.imageType = VK_IMAGE_TYPE_2D;
    imageInfo.format = VK_FORMAT_B8G8R8A8_UNORM;
    imageInfo.extent = { static_cast<uint32_t>(width), static_cast<uint32_t>(height), 1 };
    imageInfo.mipLevels = 1;
    imageInfo.arrayLayers = 1;
    imageInfo.samples = VK_SAMPLE_COUNT_1_BIT;
    imageInfo.tiling = VK_IMAGE_TILING_OPTIMAL;
    imageInfo.usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_SAMPLED_BIT;
    imageInfo.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    imageInfo.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    if (vkCreateImage(p.device, &imageInfo, nullptr, &p.image) != VK_SUCCESS) {
        p.image = VK_NULL_HANDLE;
        return false;
    }
    VkMemoryRequirements requirements;
    vkGetImageMemoryRequirements(p.device, p.image, &requirements);
    VkMemoryAllocateInfo allocateInfo { };
    allocateInfo.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    allocateInfo.allocationSize = requirements.size;
    allocateInfo.memoryTypeIndex = memoryType(p, requirements.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    if (allocateInfo.memoryTypeIndex == UINT32_MAX || vkAllocateMemory(p.device, &allocateInfo, nullptr, &p.imageMemory) != VK_SUCCESS || vkBindImageMemory(p.device, p.image, p.imageMemory, 0) != VK_SUCCESS) {
        destroyImage(p);
        return false;
    }
    *image = reinterpret_cast<void*>(p.image);
    *info = &p.imageInfo;
    return true;
}

// The image's top left WIDTH x HEIGHT (in GL_LAYOUT, a GL_EXT_semaphore
// layout, as glReleaseTexturesANGLE left it; the layout it is left in, for
// glAcquireTexturesANGLE, into LAYOUT_AFTER) into
// PIXELS (STRIDE words a row: the window's buffer, its memory imported for
// the copy); LOCK and UNLOCK around the queue's use (ANGLE's
// eglLockVulkanQueueANGLE). Of it only the RECTANGLE_COUNT rectangles at
// RECTANGLES (x, y, width and height each, within the frame): PIXELS holds
// the rest; the whole when there are none, or too many. WAIT: waits for the
// copy: 1 when it is done. Without, 2: it is on its way, and nothing else is
// asked of the presenter until mlxVulkanPresenterFinish answered. 0 when the
// memory cannot be imported or the copy cannot be made (the caller reads the
// frame instead), -1 when the device is lost, or does not end the copy: the
// caller gives the GPU up; -2 when the driver refused the copy as it was
// submitted.
extern "C" int mlxVulkanPresenterCopy(void* presenter, uint32_t glLayout, uint32_t* layoutAfter, uint32_t* pixels, int width, int height, int stride, const int* rectangles, int rectangleCount, bool wait, void (*lock)(void*), void (*unlock)(void*), void* lockContext)
{
    auto& p = *static_cast<Presenter*>(presenter);
    *layoutAfter = glLayout;
    if (p.lost)
        return -1;
    if (!p.image || width <= 0 || height <= 0)
        return 0;
    VkBufferImageCopy regions[mostRectangles];
    uint32_t regionCount = 0;
    // The rows' memory, from an address the device's alignment allows.
    uintptr_t first = reinterpret_cast<uintptr_t>(pixels);
    uintptr_t end = first + (static_cast<uintptr_t>(height - 1) * stride + width) * 4;
    uintptr_t base = first / p.hostAlignment * p.hostAlignment;
    VkDeviceSize size = (end - base + p.hostAlignment - 1) / p.hostAlignment * p.hostAlignment;
    void* hostPointer = reinterpret_cast<void*>(base);
    ++p.copies;
    Presenter::Import* found = nullptr;
    bool fresh = false;
    Presenter::Import* oldest = &p.imports[0];
    for (auto& import : p.imports) {
        if (import.buffer && import.base == base && import.size == size)
            found = &import;
        else if (import.buffer && p.copies - import.lastUsed > Presenter::importKept)
            freeImport(p, import);
        if (import.lastUsed < oldest->lastUsed)
            oldest = &import;
    }
    if (!found) {
        // (A window of another size has other buffers. Those of the last
        // size go now: one made later at the same address, of the same
        // size again, would be taken for the one that was there, and on
        // brixOS an import holds the pages it was made of, not whatever is
        // at the address. Two buffers of one window can differ by the
        // pages they begin and end in.)
        for (auto& import : p.imports) {
            VkDeviceSize difference = import.size > size ? import.size - size : size - import.size;
            if (import.buffer && difference > 2 * p.hostAlignment)
                freeImport(p, import);
        }
        VkMemoryHostPointerPropertiesEXT hostProperties { };
        hostProperties.sType = VK_STRUCTURE_TYPE_MEMORY_HOST_POINTER_PROPERTIES_EXT;
        static bool trace = getenv("MLX_TRACE_COMPOSITOR");
        if (p.hostPointerProperties(p.device, VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT, hostPointer, &hostProperties) != VK_SUCCESS || !hostProperties.memoryTypeBits) {
            if (trace)
                fprintf(stderr, "presenter: the device takes no host pointer for the window's buffer\n");
            return 0;
        }
        VkExternalMemoryBufferCreateInfo external { };
        external.sType = VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_BUFFER_CREATE_INFO;
        external.handleTypes = VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT;
        VkBufferCreateInfo bufferInfo { };
        bufferInfo.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
        bufferInfo.pNext = &external;
        bufferInfo.size = size;
        bufferInfo.usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT;
        bufferInfo.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
        VkBuffer buffer = VK_NULL_HANDLE;
        if (vkCreateBuffer(p.device, &bufferInfo, nullptr, &buffer) != VK_SUCCESS)
            return 0;
        VkMemoryRequirements requirements;
        vkGetBufferMemoryRequirements(p.device, buffer, &requirements);
        VkImportMemoryHostPointerInfoEXT import { };
        import.sType = VK_STRUCTURE_TYPE_IMPORT_MEMORY_HOST_POINTER_INFO_EXT;
        import.handleType = VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT;
        import.pHostPointer = hostPointer;
        VkMemoryAllocateInfo allocateInfo { };
        allocateInfo.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
        allocateInfo.pNext = &import;
        allocateInfo.allocationSize = size;
        allocateInfo.memoryTypeIndex = memoryType(p, hostProperties.memoryTypeBits & requirements.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT);
        VkDeviceMemory memory = VK_NULL_HANDLE;
        VkResult allocated = allocateInfo.memoryTypeIndex == UINT32_MAX ? VK_ERROR_FEATURE_NOT_PRESENT : vkAllocateMemory(p.device, &allocateInfo, nullptr, &memory);
        if (allocated != VK_SUCCESS || vkBindBufferMemory(p.device, buffer, memory, 0) != VK_SUCCESS) {
            if (trace)
                fprintf(stderr, "presenter: the window's buffer could not be imported (VkResult %d, memory type %u, %llu bytes)\n", static_cast<int>(allocated), allocateInfo.memoryTypeIndex, static_cast<unsigned long long>(size));
            vkDestroyBuffer(p.device, buffer, nullptr);
            if (memory)
                vkFreeMemory(p.device, memory, nullptr);
            return 0;
        }
        freeImport(p, *oldest);
        found = oldest;
        fresh = true;
        found->base = base;
        found->size = size;
        found->buffer = buffer;
        found->memory = memory;
    }
    found->lastUsed = p.copies;
    VkBuffer buffer = found->buffer;
    VkResult result = VK_SUCCESS;
    bool refused = false;
    {
        VkImageLayout layout = vulkanLayout(glLayout);
        VkCommandBufferBeginInfo begin { };
        begin.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
        begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        vkResetCommandBuffer(p.commands, 0);
        vkBeginCommandBuffer(p.commands, &begin);
        // (After all ANGLE submitted before: its frame. The copy reads the
        // image in TRANSFER_SRC, which it is left in for ANGLE again.)
        VkImageMemoryBarrier toSource { };
        toSource.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
        toSource.srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT;
        toSource.dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
        toSource.oldLayout = layout;
        toSource.newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        toSource.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        toSource.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        toSource.image = p.image;
        toSource.subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };
        vkCmdPipelineBarrier(p.commands, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, nullptr, 0, nullptr, 1, &toSource);
        auto addRegion = [&](int x, int y, int regionWidth, int regionHeight) {
            VkBufferImageCopy& region = regions[regionCount++];
            region = { };
            region.bufferOffset = first - base + (static_cast<VkDeviceSize>(y) * stride + x) * 4;
            region.bufferRowLength = static_cast<uint32_t>(stride);
            region.bufferImageHeight = static_cast<uint32_t>(regionHeight);
            region.imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 };
            region.imageOffset = { x, y, 0 };
            region.imageExtent = { static_cast<uint32_t>(regionWidth), static_cast<uint32_t>(regionHeight), 1 };
        };
        if (rectangleCount > 0 && rectangleCount <= mostRectangles) {
            for (int i = 0; i < rectangleCount; ++i) {
                const int* rectangle = rectangles + i * 4;
                addRegion(rectangle[0], rectangle[1], rectangle[2], rectangle[3]);
            }
        } else
            addRegion(0, 0, width, height);
        vkCmdCopyImageToBuffer(p.commands, p.image, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, buffer, regionCount, regions);
        VkBufferMemoryBarrier toHost { };
        toHost.sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
        toHost.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
        toHost.dstAccessMask = VK_ACCESS_HOST_READ_BIT;
        toHost.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        toHost.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        toHost.buffer = buffer;
        toHost.offset = 0;
        toHost.size = VK_WHOLE_SIZE;
        VkImageMemoryBarrier back = toSource;
        back.srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
        back.dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT;
        back.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        back.newLayout = layout == VK_IMAGE_LAYOUT_UNDEFINED ? VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL : layout;
        if (layout == VK_IMAGE_LAYOUT_UNDEFINED)
            *layoutAfter = 0x9592;
        vkCmdPipelineBarrier(p.commands, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT | VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, nullptr, 1, &toHost, 1, &back);
        result = vkEndCommandBuffer(p.commands);
        if (result == VK_SUCCESS) {
            VkSubmitInfo submit { };
            submit.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
            submit.commandBufferCount = 1;
            submit.pCommandBuffers = &p.commands;
            struct timespec t0;
            clock_gettime(CLOCK_MONOTONIC, &t0);
            lock(lockContext);
            result = vkQueueSubmit(p.queue, 1, &submit, p.fence);
            unlock(lockContext);
            clock_gettime(CLOCK_MONOTONIC, &p.submitted);
            p.submitMilliseconds = (p.submitted.tv_sec - t0.tv_sec) * 1000.0 + (p.submitted.tv_nsec - t0.tv_nsec) / 1e6;
            p.fresh = fresh;
            if (result == VK_SUCCESS) {
                p.copying = true;
                return wait ? finishCopy(p) : 2;
            }
            refused = true;
        }
    }
    if (result != VK_ERROR_DEVICE_LOST)
        return refused ? -2 : 0;
    p.lost = true;
    for (auto& import : p.imports)
        freeImport(p, import);
    return -1;
}

// The copy that mlxVulkanPresenterCopy left on its way (2) waited for, by any
// thread, while no other asks anything of the presenter: 1 when it is done,
// -1 when the device is lost, or did not end it.
extern "C" int mlxVulkanPresenterFinish(void* presenter)
{
    auto& p = *static_cast<Presenter*>(presenter);
    return p.copying ? finishCopy(p) : 1;
}
