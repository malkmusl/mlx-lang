// mlx-vulkan's test over a driver in Mlx the library carries itself
// (dispatch.mlx's rooms, vulkan.mlx's `carry`), run with the test build of
// projects/brix/vulkan/library/host.mlx in the library's place
// (tools/check_voyager_driver.sh; MLX_VULKAN_CARD=host):
// - the driver found is the library's own;
// - vkGetInstanceProcAddr and vkGetDeviceProcAddr give this library's
//   exports, never the driver's functions, and null for a command the
//   driver does not have;
// - a command it does not have, called all the same, ends no process: a
//   recorded one makes vkEndCommandBuffer fail, once, and the next
//   recording is good; one that answers a VkResult answers an error;
// - four threads of C that make, use and end objects at once, each on its
//   own room;
// - a buffer filled by a submit, read back.
// Prints "ok" at the end, or what failed.
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <vulkan/vulkan.h>

int mlxVulkanOwnDriver(void);

#define CHECK(x) do { if (!(x)) { printf("line %d: %s\n", __LINE__, #x); return 1; } } while (0)
#define GOOD(x) do { VkResult r_ = (x); if (r_ != VK_SUCCESS) { printf("line %d: %s answered %d\n", __LINE__, #x, r_); return 1; } } while (0)

static VkInstance instance;
static VkPhysicalDevice physical;
static VkDevice device;
static uint32_t memoryType;

// Of the driver, and called through a pointer by ANGLE.
static const char* const had[] = { "vkDestroyInstance", "vkEnumeratePhysicalDevices", "vkGetPhysicalDeviceProperties2", "vkCreateDevice", "vkGetDeviceQueue", "vkQueueSubmit", "vkWaitForFences", "vkAllocateMemory", "vkCreateImage", "vkCreateSampler", "vkCreateGraphicsPipelines", "vkCmdBindDescriptorSets", "vkCmdDraw", "vkCmdDrawIndexed", "vkCmdExecuteCommands", "vkCmdPipelineBarrier", "vkCmdCopyBufferToImage", "vkCreateRenderPass2KHR" };
// Of the registry, and none the driver has.
static const char* const lacked[] = { "vkCreateSwapchainKHR", "vkCmdTraceRaysKHR", "vkCmdDrawIndirectByteCountEXT", "vkCmdDrawMeshTasksEXT", "vkGetMemoryFdKHR", "vkNoSuchCommand" };

static int objects(void)
{
    VkBufferCreateInfo bufferInfo = { VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, 0, 0, 4096, VK_BUFFER_USAGE_TRANSFER_DST_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT, VK_SHARING_MODE_EXCLUSIVE, 0, 0 };
    VkCommandPoolCreateInfo poolInfo = { VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, 0, VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT, 0 };
    VkCommandPool pool;
    GOOD(vkCreateCommandPool(device, &poolInfo, 0, &pool));
    for (int round = 0; round < 100; round++) {
        VkBuffer buffer;
        GOOD(vkCreateBuffer(device, &bufferInfo, 0, &buffer));
        VkMemoryRequirements needs;
        vkGetBufferMemoryRequirements(device, buffer, &needs);
        CHECK(needs.size >= 4096 && (needs.memoryTypeBits >> memoryType) & 1);
        VkMemoryAllocateInfo allocation = { VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, 0, needs.size, memoryType };
        VkDeviceMemory memory;
        GOOD(vkAllocateMemory(device, &allocation, 0, &memory));
        GOOD(vkBindBufferMemory(device, buffer, memory, 0));
        void* bytes;
        GOOD(vkMapMemory(device, memory, 0, VK_WHOLE_SIZE, 0, &bytes));
        memset(bytes, round, 4096);
        CHECK(((unsigned char*)bytes)[4095] == round);
        VkCommandBufferAllocateInfo buffers = { VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, 0, pool, VK_COMMAND_BUFFER_LEVEL_PRIMARY, 1 };
        VkCommandBuffer commands;
        GOOD(vkAllocateCommandBuffers(device, &buffers, &commands));
        VkCommandBufferBeginInfo begin = { VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, 0, 0, 0 };
        GOOD(vkBeginCommandBuffer(commands, &begin));
        VkBufferCopy copy = { 0, 2048, 2048 };
        vkCmdCopyBuffer(commands, buffer, buffer, 1, &copy);
        GOOD(vkEndCommandBuffer(commands));
        vkFreeCommandBuffers(device, pool, 1, &commands);
        vkDestroyBuffer(device, buffer, 0);
        vkFreeMemory(device, memory, 0);
    }
    vkDestroyCommandPool(device, pool, 0);
    return 0;
}

static void* thread(void* failed)
{
    *(int*)failed = objects();
    return 0;
}

static int commandsLacked(void)
{
    VkCommandPoolCreateInfo poolInfo = { VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, 0, VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT, 0 };
    VkCommandPool pool;
    GOOD(vkCreateCommandPool(device, &poolInfo, 0, &pool));
    VkCommandBufferAllocateInfo buffers = { VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, 0, pool, VK_COMMAND_BUFFER_LEVEL_PRIMARY, 1 };
    VkCommandBuffer commands;
    GOOD(vkAllocateCommandBuffers(device, &buffers, &commands));
    VkCommandBufferBeginInfo begin = { VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, 0, 0, 0 };
    GOOD(vkBeginCommandBuffer(commands, &begin));
    // (An extension's export of this library, of which the driver knows
    // nothing.)
    void (*trace)(VkCommandBuffer, uint32_t, uint32_t, VkBuffer, VkDeviceSize, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "vkCmdDrawIndirectByteCountEXT");
    CHECK(trace);
    trace(commands, 1, 0, 0, 0, 0, 4);
    CHECK(vkEndCommandBuffer(commands) < 0);
    GOOD(vkResetCommandBuffer(commands, 0));
    GOOD(vkBeginCommandBuffer(commands, &begin));
    GOOD(vkEndCommandBuffer(commands));
    VkResult (*swapchain)(VkDevice, const void*, const void*, uint64_t*) = dlsym(RTLD_DEFAULT, "vkCreateSwapchainKHR");
    CHECK(swapchain);
    uint64_t chain = 0;
    CHECK(swapchain(device, 0, 0, &chain) < 0 && !chain);
    vkDestroyCommandPool(device, pool, 0);
    return 0;
}

static int filled(void)
{
    VkBufferCreateInfo bufferInfo = { VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, 0, 0, 4096, VK_BUFFER_USAGE_TRANSFER_DST_BIT, VK_SHARING_MODE_EXCLUSIVE, 0, 0 };
    VkBuffer buffer;
    GOOD(vkCreateBuffer(device, &bufferInfo, 0, &buffer));
    VkMemoryAllocateInfo allocation = { VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, 0, 4096, memoryType };
    VkDeviceMemory memory;
    GOOD(vkAllocateMemory(device, &allocation, 0, &memory));
    GOOD(vkBindBufferMemory(device, buffer, memory, 0));
    uint32_t* words;
    GOOD(vkMapMemory(device, memory, 0, VK_WHOLE_SIZE, 0, (void**)&words));
    memset(words, 0, 4096);
    VkCommandPoolCreateInfo poolInfo = { VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, 0, 0, 0 };
    VkCommandPool pool;
    GOOD(vkCreateCommandPool(device, &poolInfo, 0, &pool));
    VkCommandBufferAllocateInfo buffers = { VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, 0, pool, VK_COMMAND_BUFFER_LEVEL_PRIMARY, 1 };
    VkCommandBuffer commands;
    GOOD(vkAllocateCommandBuffers(device, &buffers, &commands));
    VkCommandBufferBeginInfo begin = { VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, 0, VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT, 0 };
    GOOD(vkBeginCommandBuffer(commands, &begin));
    vkCmdFillBuffer(commands, buffer, 256, 1024, 0x12345678u);
    VkMemoryBarrier host = { VK_STRUCTURE_TYPE_MEMORY_BARRIER, 0, VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_HOST_READ_BIT };
    vkCmdPipelineBarrier(commands, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0, 1, &host, 0, 0, 0, 0);
    GOOD(vkEndCommandBuffer(commands));
    VkFenceCreateInfo fenceInfo = { VK_STRUCTURE_TYPE_FENCE_CREATE_INFO, 0, 0 };
    VkFence fence;
    GOOD(vkCreateFence(device, &fenceInfo, 0, &fence));
    VkQueue queue;
    vkGetDeviceQueue(device, 0, 0, &queue);
    VkSubmitInfo submit = { VK_STRUCTURE_TYPE_SUBMIT_INFO, 0, 0, 0, 0, 1, &commands, 0, 0 };
    GOOD(vkQueueSubmit(queue, 1, &submit, fence));
    GOOD(vkWaitForFences(device, 1, &fence, VK_TRUE, 10000000000ull));
    for (int k = 0; k < 1024; k++)
        CHECK(words[k] == (k >= 64 && k < 320 ? 0x12345678u : 0));
    GOOD(vkDeviceWaitIdle(device));
    vkDestroyFence(device, fence, 0);
    vkDestroyCommandPool(device, pool, 0);
    vkDestroyBuffer(device, buffer, 0);
    vkFreeMemory(device, memory, 0);
    return 0;
}

int main(void)
{
    CHECK(mlxVulkanOwnDriver() == 1);
    VkApplicationInfo application = { VK_STRUCTURE_TYPE_APPLICATION_INFO, 0, "own", 1, "own", 1, VK_API_VERSION_1_1 };
    VkInstanceCreateInfo instanceInfo = { VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, 0, 0, &application, 0, 0, 0, 0 };
    GOOD(vkCreateInstance(&instanceInfo, 0, &instance));
    uint32_t count = 1;
    GOOD(vkEnumeratePhysicalDevices(instance, &count, &physical));
    CHECK(count == 1);
    float priority = 1;
    VkDeviceQueueCreateInfo queueInfo = { VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, 0, 0, 0, 1, &priority };
    const char* extension = "VK_KHR_create_renderpass2";
    VkDeviceCreateInfo deviceInfo = { VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, 0, 0, 1, &queueInfo, 0, 0, 1, &extension, 0 };
    GOOD(vkCreateDevice(physical, &deviceInfo, 0, &device));
    VkPhysicalDeviceMemoryProperties memory;
    vkGetPhysicalDeviceMemoryProperties(physical, &memory);
    const VkMemoryPropertyFlags wanted = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
    while (memoryType < memory.memoryTypeCount && (memory.memoryTypes[memoryType].propertyFlags & wanted) != wanted)
        memoryType++;
    CHECK(memoryType < memory.memoryTypeCount);

    for (unsigned k = 0; k < sizeof had / sizeof *had; k++) {
        void* const export = dlsym(RTLD_DEFAULT, had[k]);
        void* const ofInstance = (void*)vkGetInstanceProcAddr(instance, had[k]);
        void* const ofDevice = (void*)vkGetDeviceProcAddr(device, had[k]);
        // (An instance's command is not a device's.)
        const int instances = k < 4;
        if (!export || (ofInstance != export && strcmp(had[k], "vkCreateRenderPass2KHR")) || ofDevice != (instances ? 0 : export)) {
            printf("%s: the library's %p, of the instance %p, of the device %p\n", had[k], export, ofInstance, ofDevice);
            return 1;
        }
    }
    for (unsigned k = 0; k < sizeof lacked / sizeof *lacked; k++) {
        if (vkGetInstanceProcAddr(instance, lacked[k]) || vkGetDeviceProcAddr(device, lacked[k])) {
            printf("%s: a function of a command the driver does not have\n", lacked[k]);
            return 1;
        }
    }
    if (commandsLacked() || filled())
        return 1;

    pthread_t threads[4];
    int failed[4];
    for (int k = 0; k < 4; k++)
        CHECK(!pthread_create(&threads[k], 0, thread, &failed[k]));
    for (int k = 0; k < 4; k++) {
        pthread_join(threads[k], 0);
        CHECK(!failed[k]);
    }
    vkDestroyDevice(device, 0);
    vkDestroyInstance(instance, 0);
    printf("ok\n");
    return 0;
}
