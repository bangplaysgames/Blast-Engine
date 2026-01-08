// Raw Vulkan C bindings
// This provides direct access to Vulkan API without vulkan-zig dependency

pub const c = @cImport({
    @cDefine("VK_USE_PLATFORM_WIN32_KHR", {});
    @cInclude("vulkan/vulkan.h");
});

// Re-export common Vulkan types for convenience
pub const Instance = c.VkInstance;
pub const PhysicalDevice = c.VkPhysicalDevice;
pub const Device = c.VkDevice;
pub const Queue = c.VkQueue;
pub const CommandPool = c.VkCommandPool;
pub const CommandBuffer = c.VkCommandBuffer;
pub const Semaphore = c.VkSemaphore;
pub const Fence = c.VkFence;
pub const Buffer = c.VkBuffer;
pub const DeviceMemory = c.VkDeviceMemory;
pub const Image = c.VkImage;
pub const ImageView = c.VkImageView;
pub const Framebuffer = c.VkFramebuffer;
pub const RenderPass = c.VkRenderPass;
pub const Pipeline = c.VkPipeline;
pub const PipelineLayout = c.VkPipelineLayout;
pub const DescriptorSetLayout = c.VkDescriptorSetLayout;
pub const DescriptorPool = c.VkDescriptorPool;
pub const DescriptorSet = c.VkDescriptorSet;
pub const ShaderModule = c.VkShaderModule;
pub const Swapchain = c.VkSwapchainKHR;
pub const SurfaceKHR = c.VkSurfaceKHR;

// Common constants
pub const SUCCESS = c.VK_SUCCESS;
pub const SUBPASS_EXTERNAL = c.VK_SUBPASS_EXTERNAL;
pub const QUEUE_FAMILY_IGNORED = c.VK_QUEUE_FAMILY_IGNORED;

// Result checking helper
pub fn check(result: c.VkResult) !void {
    if (result != SUCCESS) {
        return error.VulkanError;
    }
}
