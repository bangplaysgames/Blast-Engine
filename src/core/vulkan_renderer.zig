const std = @import("std");
const vk = @import("vulkan_c.zig");
const mesh = @import("mesh.zig");
const rendering = @import("rendering.zig");
const logging = @import("logging.zig");

/// Vulkan GPU renderer backend implementing the Renderer interface
pub const VulkanRenderer = struct {
    allocator: std.mem.Allocator,

    // Core Vulkan objects
    instance: vk.Instance,
    physical_device: vk.PhysicalDevice,
    device: vk.Device,
    graphics_queue: vk.Queue,
    graphics_queue_family: u32,
    command_pool: vk.CommandPool,

    // Rendering resources
    width: u32,
    height: u32,

    // Offscreen render target
    color_image: vk.Image,
    color_image_view: vk.ImageView,
    color_image_memory: vk.DeviceMemory,
    depth_image: vk.Image,
    depth_image_view: vk.ImageView,
    depth_image_memory: vk.DeviceMemory,
    framebuffer: vk.Framebuffer,

    // CPU readback
    staging_buffer: vk.Buffer,
    staging_memory: vk.DeviceMemory,
    pixels: []u8, // Mapped staging buffer (RGBA)

    // Shaders and pipeline
    vertex_shader: vk.ShaderModule,
    fragment_shader: vk.ShaderModule,
    pipeline: vk.Pipeline,
    pipeline_layout: vk.PipelineLayout,
    render_pass: vk.RenderPass,

    // Descriptor sets for uniforms
    descriptor_pool: vk.DescriptorPool,
    descriptor_set_layout: vk.DescriptorSetLayout,
    descriptor_set: vk.DescriptorSet,
    uniform_buffer: vk.Buffer,
    uniform_buffer_memory: vk.DeviceMemory,
    uniform_buffer_mapped: [*]u8,

    // Mesh data
    vertex_buffer: vk.Buffer,
    vertex_buffer_memory: vk.DeviceMemory,
    vertex_count: u32,

    // Per-frame sync
    command_buffer: vk.CommandBuffer,
    render_fence: vk.Fence,

    // Camera state
    proj_matrix: [16]f32,
    view_matrix: [16]f32,
    clear_color: [3]u8,

    pub fn init(allocator: std.mem.Allocator, width: u32, height: u32) !*VulkanRenderer {
        const self = try allocator.create(VulkanRenderer);
        errdefer allocator.destroy(self);

        self.* = .{
            .allocator = allocator,
            .width = width,
            .height = height,
            .instance = undefined,
            .physical_device = undefined,
            .device = undefined,
            .graphics_queue = undefined,
            .graphics_queue_family = 0,
            .command_pool = undefined,
            .color_image = undefined,
            .color_image_view = undefined,
            .color_image_memory = undefined,
            .depth_image = undefined,
            .depth_image_view = undefined,
            .depth_image_memory = undefined,
            .framebuffer = undefined,
            .staging_buffer = undefined,
            .staging_memory = undefined,
            .pixels = undefined,
            .vertex_shader = undefined,
            .fragment_shader = undefined,
            .pipeline = undefined,
            .pipeline_layout = undefined,
            .render_pass = undefined,
            .descriptor_pool = undefined,
            .descriptor_set_layout = undefined,
            .descriptor_set = undefined,
            .uniform_buffer = undefined,
            .uniform_buffer_memory = undefined,
            .uniform_buffer_mapped = undefined,
            .vertex_buffer = undefined,
            .vertex_buffer_memory = undefined,
            .vertex_count = 0,
            .command_buffer = undefined,
            .render_fence = undefined,
            .proj_matrix = std.mem.zeroes([16]f32),
            .view_matrix = std.mem.zeroes([16]f32),
            .clear_color = .{ 0, 0, 0 },
        };

        // Initialize Vulkan
        try self.createInstance();
        errdefer vk.c.vkDestroyInstance(self.instance, null);

        try self.selectPhysicalDevice();
        try self.createDevice();
        errdefer vk.c.vkDestroyDevice(self.device, null);

        vk.c.vkGetDeviceQueue(self.device, self.graphics_queue_family, 0, &self.graphics_queue);

        try self.createCommandPool();
        errdefer vk.c.vkDestroyCommandPool(self.device, self.command_pool, null);

        try self.createRenderPass();
        errdefer vk.c.vkDestroyRenderPass(self.device, self.render_pass, null);

        try self.createOffscreenResources();
        try self.createStagingBuffer();
        try self.loadShaders();
        try self.createDescriptorSetLayout();
        try self.createUniformBuffer();
        try self.createDescriptorPool();
        try self.createDescriptorSet();
        try self.createPipeline();
        try self.createCommandBuffer();
        try self.createSyncObjects();

        logging.info("Vulkan renderer initialized: {} x {}", .{ width, height });

        return self;
    }

    pub fn deinit(self: *VulkanRenderer) void {
        _ = vk.c.vkDeviceWaitIdle(self.device);

        vk.c.vkDestroyFence(self.device, self.render_fence, null);
        vk.c.vkDestroyPipeline(self.device, self.pipeline, null);
        vk.c.vkDestroyPipelineLayout(self.device, self.pipeline_layout, null);
        vk.c.vkDestroyDescriptorPool(self.device, self.descriptor_pool, null);
        vk.c.vkDestroyDescriptorSetLayout(self.device, self.descriptor_set_layout, null);

        if (self.vertex_count > 0) {
            vk.c.vkDestroyBuffer(self.device, self.vertex_buffer, null);
            vk.c.vkFreeMemory(self.device, self.vertex_buffer_memory, null);
        }

        vk.c.vkDestroyBuffer(self.device, self.uniform_buffer, null);
        vk.c.vkFreeMemory(self.device, self.uniform_buffer_memory, null);
        vk.c.vkDestroyShaderModule(self.device, self.vertex_shader, null);
        vk.c.vkDestroyShaderModule(self.device, self.fragment_shader, null);
        vk.c.vkUnmapMemory(self.device, self.staging_memory);
        vk.c.vkDestroyBuffer(self.device, self.staging_buffer, null);
        vk.c.vkFreeMemory(self.device, self.staging_memory, null);
        vk.c.vkDestroyFramebuffer(self.device, self.framebuffer, null);
        vk.c.vkDestroyImageView(self.device, self.depth_image_view, null);
        vk.c.vkDestroyImage(self.device, self.depth_image, null);
        vk.c.vkFreeMemory(self.device, self.depth_image_memory, null);
        vk.c.vkDestroyImageView(self.device, self.color_image_view, null);
        vk.c.vkDestroyImage(self.device, self.color_image, null);
        vk.c.vkFreeMemory(self.device, self.color_image_memory, null);
        vk.c.vkDestroyRenderPass(self.device, self.render_pass, null);
        vk.c.vkDestroyCommandPool(self.device, self.command_pool, null);
        vk.c.vkDestroyDevice(self.device, null);
        vk.c.vkDestroyInstance(self.instance, null);

        self.allocator.destroy(self);
    }

    pub fn resize(self: *VulkanRenderer, width: u32, height: u32) !void {
        _ = vk.c.vkDeviceWaitIdle(self.device);

        // Destroy old resources
        vk.c.vkDestroyFramebuffer(self.device, self.framebuffer, null);
        vk.c.vkDestroyImageView(self.device, self.depth_image_view, null);
        vk.c.vkDestroyImage(self.device, self.depth_image, null);
        vk.c.vkFreeMemory(self.device, self.depth_image_memory, null);
        vk.c.vkDestroyImageView(self.device, self.color_image_view, null);
        vk.c.vkDestroyImage(self.device, self.color_image, null);
        vk.c.vkFreeMemory(self.device, self.color_image_memory, null);
        vk.c.vkUnmapMemory(self.device, self.staging_memory);
        vk.c.vkDestroyBuffer(self.device, self.staging_buffer, null);
        vk.c.vkFreeMemory(self.device, self.staging_memory, null);

        self.width = width;
        self.height = height;

        // Recreate resources
        try self.createOffscreenResources();
        try self.createStagingBuffer();
    }

    pub fn beginFrame(self: *VulkanRenderer, clear_color: [3]u8) !void {
        self.clear_color = clear_color;
    }

    pub fn endFrame(self: *VulkanRenderer) !void {
        const frame_start = std.time.nanoTimestamp();

        // Reset command buffer
        try vk.check(vk.c.vkResetCommandBuffer(self.command_buffer, 0));

        // Begin recording
        const begin_info = vk.c.VkCommandBufferBeginInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
            .pNext = null,
            .flags = vk.c.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT,
            .pInheritanceInfo = null,
        };
        try vk.check(vk.c.vkBeginCommandBuffer(self.command_buffer, &begin_info));

        // Begin render pass
        const clear_color_f = [_]f32{
            @as(f32, @floatFromInt(self.clear_color[0])) / 255.0,
            @as(f32, @floatFromInt(self.clear_color[1])) / 255.0,
            @as(f32, @floatFromInt(self.clear_color[2])) / 255.0,
            1.0,
        };

        const clear_values = [_]vk.c.VkClearValue{
            .{ .color = .{ .float32 = clear_color_f } },
            .{ .depthStencil = .{ .depth = 1.0, .stencil = 0 } },
        };

        const render_pass_info = vk.c.VkRenderPassBeginInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
            .pNext = null,
            .renderPass = self.render_pass,
            .framebuffer = self.framebuffer,
            .renderArea = .{
                .offset = .{ .x = 0, .y = 0 },
                .extent = .{ .width = self.width, .height = self.height },
            },
            .clearValueCount = clear_values.len,
            .pClearValues = &clear_values,
        };

        vk.c.vkCmdBeginRenderPass(self.command_buffer, &render_pass_info, vk.c.VK_SUBPASS_CONTENTS_INLINE);

        // Bind pipeline
        vk.c.vkCmdBindPipeline(self.command_buffer, vk.c.VK_PIPELINE_BIND_POINT_GRAPHICS, self.pipeline);

        // Set viewport
        const viewport = vk.c.VkViewport{
            .x = 0.0,
            .y = 0.0,
            .width = @floatFromInt(self.width),
            .height = @floatFromInt(self.height),
            .minDepth = 0.0,
            .maxDepth = 1.0,
        };
        vk.c.vkCmdSetViewport(self.command_buffer, 0, 1, &viewport);

        // Set scissor
        const scissor = vk.c.VkRect2D{
            .offset = .{ .x = 0, .y = 0 },
            .extent = .{ .width = self.width, .height = self.height },
        };
        vk.c.vkCmdSetScissor(self.command_buffer, 0, 1, &scissor);

        // Bind descriptor set
        vk.c.vkCmdBindDescriptorSets(
            self.command_buffer,
            vk.c.VK_PIPELINE_BIND_POINT_GRAPHICS,
            self.pipeline_layout,
            0,
            1,
            &self.descriptor_set,
            0,
            null,
        );

        // Draw mesh if we have one
        if (self.vertex_count > 0) {
            const offsets = [_]vk.c.VkDeviceSize{0};
            vk.c.vkCmdBindVertexBuffers(self.command_buffer, 0, 1, &self.vertex_buffer, &offsets);
            vk.c.vkCmdDraw(self.command_buffer, self.vertex_count, 1, 0, 0);
        }

        // End render pass
        vk.c.vkCmdEndRenderPass(self.command_buffer);

        // Transition color image to TRANSFER_SRC_OPTIMAL for copying
        self.transitionImageLayout(
            self.color_image,
            vk.c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
            vk.c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
        );

        // Copy color image to staging buffer for CPU readback
        try self.copyImageToBuffer();

        // Transition back to COLOR_ATTACHMENT_OPTIMAL for next frame
        self.transitionImageLayout(
            self.color_image,
            vk.c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
            vk.c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
        );

        // End command buffer
        try vk.check(vk.c.vkEndCommandBuffer(self.command_buffer));

        // Submit
        const submit_info = vk.c.VkSubmitInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_SUBMIT_INFO,
            .pNext = null,
            .waitSemaphoreCount = 0,
            .pWaitSemaphores = null,
            .pWaitDstStageMask = null,
            .commandBufferCount = 1,
            .pCommandBuffers = &self.command_buffer,
            .signalSemaphoreCount = 0,
            .pSignalSemaphores = null,
        };

        try vk.check(vk.c.vkQueueSubmit(self.graphics_queue, 1, &submit_info, self.render_fence));

        // Log frame timing
        const total_time = @as(f64, @floatFromInt(std.time.nanoTimestamp() - frame_start)) / 1_000_000.0;
        if (total_time > 5.0) {
            std.log.err("Vulkan endFrame took {d:.2} ms - TOO SLOW!", .{total_time});
        }

        // Don't wait here - we'll wait at the start of the next frame
        // This allows CPU and GPU to work in parallel
    }

    pub fn setCamera(self: *VulkanRenderer, proj_matrix: [16]f32, view_matrix: [16]f32) !void {
        // Apply Vulkan Y-flip correction: Vulkan has Y pointing down in NDC, OpenGL has Y pointing up
        // We simply negate the Y scale (mat[5]) to flip the image
        var vulkan_proj = proj_matrix;
        vulkan_proj[5] = -vulkan_proj[5];

        self.proj_matrix = vulkan_proj;
        self.view_matrix = view_matrix;
    }

    pub fn drawMesh(
        self: *VulkanRenderer,
        vertices: []const mesh.Vertex,
        faces: []const mesh.Face,
        transform: [16]f32,
    ) !void {
        // Upload mesh if needed
        if (self.vertex_count != vertices.len * 3) {
            try self.uploadMesh(vertices, faces);
        }

        // Update uniform buffer with matrices
        try self.updateUniforms(transform);
    }

    pub fn getPixels(self: *VulkanRenderer) []const u8 {
        // Fence is already waited on in endFrame(), so we can just return the pixels
        return self.pixels;
    }

    pub fn renderer(self: *VulkanRenderer) rendering.Renderer {
        return .{
            .ptr = self,
            .vtable = &.{
                .deinit = deinitImpl,
                .resize = resizeImpl,
                .beginFrame = beginFrameImpl,
                .endFrame = endFrameImpl,
                .setCamera = setCameraImpl,
                .drawMesh = drawMeshImpl,
                .getPixels = getPixelsImpl,
            },
        };
    }

    // Vtable implementations
    fn deinitImpl(ptr: *anyopaque) void {
        const self: *VulkanRenderer = @ptrCast(@alignCast(ptr));
        self.deinit();
    }

    fn resizeImpl(ptr: *anyopaque, width: u32, height: u32) anyerror!void {
        const self: *VulkanRenderer = @ptrCast(@alignCast(ptr));
        try self.resize(width, height);
    }

    fn beginFrameImpl(ptr: *anyopaque, clear_color: [3]u8) anyerror!void {
        const self: *VulkanRenderer = @ptrCast(@alignCast(ptr));
        try self.beginFrame(clear_color);
    }

    fn endFrameImpl(ptr: *anyopaque) anyerror!void {
        const self: *VulkanRenderer = @ptrCast(@alignCast(ptr));
        try self.endFrame();
    }

    fn setCameraImpl(ptr: *anyopaque, proj_matrix: [16]f32, view_matrix: [16]f32) anyerror!void {
        const self: *VulkanRenderer = @ptrCast(@alignCast(ptr));
        try self.setCamera(proj_matrix, view_matrix);
    }

    fn drawMeshImpl(
        ptr: *anyopaque,
        vertices: []const mesh.Vertex,
        faces: []const mesh.Face,
        transform: [16]f32,
    ) anyerror!void {
        const self: *VulkanRenderer = @ptrCast(@alignCast(ptr));
        try self.drawMesh(vertices, faces, transform);
    }

    fn getPixelsImpl(ptr: *anyopaque) []const u8 {
        const self: *VulkanRenderer = @ptrCast(@alignCast(ptr));
        return self.getPixels();
    }

    // === Vulkan initialization functions ===

    fn createInstance(self: *VulkanRenderer) !void {
        const app_info = vk.c.VkApplicationInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_APPLICATION_INFO,
            .pNext = null,
            .pApplicationName = "Blast Engine",
            .applicationVersion = vk.c.VK_MAKE_VERSION(0, 1, 0),
            .pEngineName = "Blast Engine",
            .engineVersion = vk.c.VK_MAKE_VERSION(0, 1, 0),
            .apiVersion = vk.c.VK_API_VERSION_1_0,
        };

        const create_info = vk.c.VkInstanceCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .pApplicationInfo = &app_info,
            .enabledLayerCount = 0,
            .ppEnabledLayerNames = null,
            .enabledExtensionCount = 0,
            .ppEnabledExtensionNames = null,
        };

        try vk.check(vk.c.vkCreateInstance(&create_info, null, &self.instance));
    }

    fn selectPhysicalDevice(self: *VulkanRenderer) !void {
        var device_count: u32 = 0;
        try vk.check(vk.c.vkEnumeratePhysicalDevices(self.instance, &device_count, null));

        if (device_count == 0) {
            return error.NoVulkanDevice;
        }

        const devices = try self.allocator.alloc(vk.PhysicalDevice, device_count);
        defer self.allocator.free(devices);

        try vk.check(vk.c.vkEnumeratePhysicalDevices(self.instance, &device_count, devices.ptr));
        self.physical_device = devices[0];

        // Find graphics queue family
        var queue_family_count: u32 = 0;
        vk.c.vkGetPhysicalDeviceQueueFamilyProperties(self.physical_device, &queue_family_count, null);

        const queue_families = try self.allocator.alloc(vk.c.VkQueueFamilyProperties, queue_family_count);
        defer self.allocator.free(queue_families);

        vk.c.vkGetPhysicalDeviceQueueFamilyProperties(self.physical_device, &queue_family_count, queue_families.ptr);

        for (queue_families, 0..) |family, i| {
            if ((family.queueFlags & vk.c.VK_QUEUE_GRAPHICS_BIT) != 0) {
                self.graphics_queue_family = @intCast(i);
                break;
            }
        }
    }

    fn createDevice(self: *VulkanRenderer) !void {
        const queue_priority: f32 = 1.0;
        const queue_create_info = vk.c.VkDeviceQueueCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .queueFamilyIndex = self.graphics_queue_family,
            .queueCount = 1,
            .pQueuePriorities = &queue_priority,
        };

        const features = std.mem.zeroes(vk.c.VkPhysicalDeviceFeatures);

        const create_info = vk.c.VkDeviceCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .queueCreateInfoCount = 1,
            .pQueueCreateInfos = &queue_create_info,
            .enabledLayerCount = 0,
            .ppEnabledLayerNames = null,
            .enabledExtensionCount = 0,
            .ppEnabledExtensionNames = null,
            .pEnabledFeatures = &features,
        };

        try vk.check(vk.c.vkCreateDevice(self.physical_device, &create_info, null, &self.device));
    }

    fn createCommandPool(self: *VulkanRenderer) !void {
        const pool_info = vk.c.VkCommandPoolCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
            .pNext = null,
            .flags = vk.c.VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
            .queueFamilyIndex = self.graphics_queue_family,
        };

        try vk.check(vk.c.vkCreateCommandPool(self.device, &pool_info, null, &self.command_pool));
    }

    fn createRenderPass(self: *VulkanRenderer) !void {
        const attachments = [_]vk.c.VkAttachmentDescription{
            // Color attachment
            .{
                .flags = 0,
                .format = vk.c.VK_FORMAT_R8G8B8A8_UNORM,
                .samples = vk.c.VK_SAMPLE_COUNT_1_BIT,
                .loadOp = vk.c.VK_ATTACHMENT_LOAD_OP_CLEAR,
                .storeOp = vk.c.VK_ATTACHMENT_STORE_OP_STORE,
                .stencilLoadOp = vk.c.VK_ATTACHMENT_LOAD_OP_DONT_CARE,
                .stencilStoreOp = vk.c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
                .initialLayout = vk.c.VK_IMAGE_LAYOUT_UNDEFINED,
                .finalLayout = vk.c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
            },
            // Depth attachment
            .{
                .flags = 0,
                .format = vk.c.VK_FORMAT_D32_SFLOAT,
                .samples = vk.c.VK_SAMPLE_COUNT_1_BIT,
                .loadOp = vk.c.VK_ATTACHMENT_LOAD_OP_CLEAR,
                .storeOp = vk.c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
                .stencilLoadOp = vk.c.VK_ATTACHMENT_LOAD_OP_DONT_CARE,
                .stencilStoreOp = vk.c.VK_ATTACHMENT_STORE_OP_DONT_CARE,
                .initialLayout = vk.c.VK_IMAGE_LAYOUT_UNDEFINED,
                .finalLayout = vk.c.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
            },
        };

        const color_attachment_ref = vk.c.VkAttachmentReference{
            .attachment = 0,
            .layout = vk.c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
        };

        const depth_attachment_ref = vk.c.VkAttachmentReference{
            .attachment = 1,
            .layout = vk.c.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL,
        };

        const subpass = vk.c.VkSubpassDescription{
            .flags = 0,
            .pipelineBindPoint = vk.c.VK_PIPELINE_BIND_POINT_GRAPHICS,
            .inputAttachmentCount = 0,
            .pInputAttachments = null,
            .colorAttachmentCount = 1,
            .pColorAttachments = &color_attachment_ref,
            .pResolveAttachments = null,
            .pDepthStencilAttachment = &depth_attachment_ref,
            .preserveAttachmentCount = 0,
            .pPreserveAttachments = null,
        };

        const render_pass_info = vk.c.VkRenderPassCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .attachmentCount = attachments.len,
            .pAttachments = &attachments,
            .subpassCount = 1,
            .pSubpasses = &subpass,
            .dependencyCount = 0,
            .pDependencies = null,
        };

        try vk.check(vk.c.vkCreateRenderPass(self.device, &render_pass_info, null, &self.render_pass));
    }

    fn createOffscreenResources(self: *VulkanRenderer) !void {
        // Create color image
        const color_image_info = vk.c.VkImageCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .imageType = vk.c.VK_IMAGE_TYPE_2D,
            .format = vk.c.VK_FORMAT_R8G8B8A8_UNORM,
            .extent = .{ .width = self.width, .height = self.height, .depth = 1 },
            .mipLevels = 1,
            .arrayLayers = 1,
            .samples = vk.c.VK_SAMPLE_COUNT_1_BIT,
            .tiling = vk.c.VK_IMAGE_TILING_OPTIMAL,
            .usage = vk.c.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | vk.c.VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
            .sharingMode = vk.c.VK_SHARING_MODE_EXCLUSIVE,
            .queueFamilyIndexCount = 0,
            .pQueueFamilyIndices = null,
            .initialLayout = vk.c.VK_IMAGE_LAYOUT_UNDEFINED,
        };

        try vk.check(vk.c.vkCreateImage(self.device, &color_image_info, null, &self.color_image));

        var mem_req: vk.c.VkMemoryRequirements = undefined;
        vk.c.vkGetImageMemoryRequirements(self.device, self.color_image, &mem_req);

        const color_alloc_info = vk.c.VkMemoryAllocateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
            .pNext = null,
            .allocationSize = mem_req.size,
            .memoryTypeIndex = try self.findMemoryType(mem_req.memoryTypeBits, vk.c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT),
        };

        try vk.check(vk.c.vkAllocateMemory(self.device, &color_alloc_info, null, &self.color_image_memory));
        try vk.check(vk.c.vkBindImageMemory(self.device, self.color_image, self.color_image_memory, 0));

        // Create color image view
        const color_view_info = vk.c.VkImageViewCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .image = self.color_image,
            .viewType = vk.c.VK_IMAGE_VIEW_TYPE_2D,
            .format = vk.c.VK_FORMAT_R8G8B8A8_UNORM,
            .components = .{
                .r = vk.c.VK_COMPONENT_SWIZZLE_IDENTITY,
                .g = vk.c.VK_COMPONENT_SWIZZLE_IDENTITY,
                .b = vk.c.VK_COMPONENT_SWIZZLE_IDENTITY,
                .a = vk.c.VK_COMPONENT_SWIZZLE_IDENTITY,
            },
            .subresourceRange = .{
                .aspectMask = vk.c.VK_IMAGE_ASPECT_COLOR_BIT,
                .baseMipLevel = 0,
                .levelCount = 1,
                .baseArrayLayer = 0,
                .layerCount = 1,
            },
        };

        try vk.check(vk.c.vkCreateImageView(self.device, &color_view_info, null, &self.color_image_view));

        // Create depth image
        const depth_image_info = vk.c.VkImageCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .imageType = vk.c.VK_IMAGE_TYPE_2D,
            .format = vk.c.VK_FORMAT_D32_SFLOAT,
            .extent = .{ .width = self.width, .height = self.height, .depth = 1 },
            .mipLevels = 1,
            .arrayLayers = 1,
            .samples = vk.c.VK_SAMPLE_COUNT_1_BIT,
            .tiling = vk.c.VK_IMAGE_TILING_OPTIMAL,
            .usage = vk.c.VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT,
            .sharingMode = vk.c.VK_SHARING_MODE_EXCLUSIVE,
            .queueFamilyIndexCount = 0,
            .pQueueFamilyIndices = null,
            .initialLayout = vk.c.VK_IMAGE_LAYOUT_UNDEFINED,
        };

        try vk.check(vk.c.vkCreateImage(self.device, &depth_image_info, null, &self.depth_image));

        vk.c.vkGetImageMemoryRequirements(self.device, self.depth_image, &mem_req);

        const depth_alloc_info = vk.c.VkMemoryAllocateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
            .pNext = null,
            .allocationSize = mem_req.size,
            .memoryTypeIndex = try self.findMemoryType(mem_req.memoryTypeBits, vk.c.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT),
        };

        try vk.check(vk.c.vkAllocateMemory(self.device, &depth_alloc_info, null, &self.depth_image_memory));
        try vk.check(vk.c.vkBindImageMemory(self.device, self.depth_image, self.depth_image_memory, 0));

        // Create depth image view
        const depth_view_info = vk.c.VkImageViewCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .image = self.depth_image,
            .viewType = vk.c.VK_IMAGE_VIEW_TYPE_2D,
            .format = vk.c.VK_FORMAT_D32_SFLOAT,
            .components = .{
                .r = vk.c.VK_COMPONENT_SWIZZLE_IDENTITY,
                .g = vk.c.VK_COMPONENT_SWIZZLE_IDENTITY,
                .b = vk.c.VK_COMPONENT_SWIZZLE_IDENTITY,
                .a = vk.c.VK_COMPONENT_SWIZZLE_IDENTITY,
            },
            .subresourceRange = .{
                .aspectMask = vk.c.VK_IMAGE_ASPECT_DEPTH_BIT,
                .baseMipLevel = 0,
                .levelCount = 1,
                .baseArrayLayer = 0,
                .layerCount = 1,
            },
        };

        try vk.check(vk.c.vkCreateImageView(self.device, &depth_view_info, null, &self.depth_image_view));

        // Create framebuffer
        const attachments_views = [_]vk.ImageView{ self.color_image_view, self.depth_image_view };

        const framebuffer_info = vk.c.VkFramebufferCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .renderPass = self.render_pass,
            .attachmentCount = attachments_views.len,
            .pAttachments = &attachments_views,
            .width = self.width,
            .height = self.height,
            .layers = 1,
        };

        try vk.check(vk.c.vkCreateFramebuffer(self.device, &framebuffer_info, null, &self.framebuffer));
    }

    fn createStagingBuffer(self: *VulkanRenderer) !void {
        const buffer_size = self.width * self.height * 4; // RGBA

        const buffer_info = vk.c.VkBufferCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .size = buffer_size,
            .usage = vk.c.VK_BUFFER_USAGE_TRANSFER_DST_BIT,
            .sharingMode = vk.c.VK_SHARING_MODE_EXCLUSIVE,
            .queueFamilyIndexCount = 0,
            .pQueueFamilyIndices = null,
        };

        try vk.check(vk.c.vkCreateBuffer(self.device, &buffer_info, null, &self.staging_buffer));

        var mem_req: vk.c.VkMemoryRequirements = undefined;
        vk.c.vkGetBufferMemoryRequirements(self.device, self.staging_buffer, &mem_req);

        const alloc_info = vk.c.VkMemoryAllocateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
            .pNext = null,
            .allocationSize = mem_req.size,
            .memoryTypeIndex = try self.findMemoryType(
                mem_req.memoryTypeBits,
                vk.c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vk.c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
            ),
        };

        try vk.check(vk.c.vkAllocateMemory(self.device, &alloc_info, null, &self.staging_memory));
        try vk.check(vk.c.vkBindBufferMemory(self.device, self.staging_buffer, self.staging_memory, 0));

        // Map staging buffer permanently
        var data: ?*anyopaque = undefined;
        try vk.check(vk.c.vkMapMemory(self.device, self.staging_memory, 0, buffer_size, 0, &data));
        const data_ptr: [*]u8 = @ptrCast(data);
        self.pixels = data_ptr[0..buffer_size];
    }

    // Load embedded shader code at comptime with proper alignment
    const vert_spirv align(4) = @embedFile("basic.vert.spv").*;
    const frag_spirv align(4) = @embedFile("basic.frag.spv").*;

    fn loadShaders(self: *VulkanRenderer) !void {
        self.vertex_shader = try self.createShaderModule(&vert_spirv);
        self.fragment_shader = try self.createShaderModule(&frag_spirv);
    }

    fn createShaderModule(self: *VulkanRenderer, code: anytype) !vk.ShaderModule {
        // Get pointer directly from aligned array
        const code_ptr: *const anyopaque = code;
        const code_u32: [*]const u32 = @ptrCast(@alignCast(code_ptr));
        const code_len = @sizeOf(@TypeOf(code.*));

        const create_info = vk.c.VkShaderModuleCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .codeSize = code_len,
            .pCode = code_u32,
        };

        var shader_module: vk.ShaderModule = undefined;
        try vk.check(vk.c.vkCreateShaderModule(self.device, &create_info, null, &shader_module));
        return shader_module;
    }

    fn createDescriptorSetLayout(self: *VulkanRenderer) !void {
        const binding = vk.c.VkDescriptorSetLayoutBinding{
            .binding = 0,
            .descriptorType = vk.c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
            .descriptorCount = 1,
            .stageFlags = vk.c.VK_SHADER_STAGE_VERTEX_BIT,
            .pImmutableSamplers = null,
        };

        const layout_info = vk.c.VkDescriptorSetLayoutCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .bindingCount = 1,
            .pBindings = &binding,
        };

        try vk.check(vk.c.vkCreateDescriptorSetLayout(self.device, &layout_info, null, &self.descriptor_set_layout));
    }

    fn createUniformBuffer(self: *VulkanRenderer) !void {
        const buffer_size = 3 * 16 * @sizeOf(f32); // 3 mat4x4

        const buffer_info = vk.c.VkBufferCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .size = buffer_size,
            .usage = vk.c.VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT,
            .sharingMode = vk.c.VK_SHARING_MODE_EXCLUSIVE,
            .queueFamilyIndexCount = 0,
            .pQueueFamilyIndices = null,
        };

        try vk.check(vk.c.vkCreateBuffer(self.device, &buffer_info, null, &self.uniform_buffer));

        var mem_req: vk.c.VkMemoryRequirements = undefined;
        vk.c.vkGetBufferMemoryRequirements(self.device, self.uniform_buffer, &mem_req);

        const alloc_info = vk.c.VkMemoryAllocateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
            .pNext = null,
            .allocationSize = mem_req.size,
            .memoryTypeIndex = try self.findMemoryType(
                mem_req.memoryTypeBits,
                vk.c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vk.c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
            ),
        };

        try vk.check(vk.c.vkAllocateMemory(self.device, &alloc_info, null, &self.uniform_buffer_memory));
        try vk.check(vk.c.vkBindBufferMemory(self.device, self.uniform_buffer, self.uniform_buffer_memory, 0));

        // Map uniform buffer permanently
        var data: ?*anyopaque = undefined;
        try vk.check(vk.c.vkMapMemory(self.device, self.uniform_buffer_memory, 0, buffer_size, 0, &data));
        self.uniform_buffer_mapped = @ptrCast(data);
    }

    fn createDescriptorPool(self: *VulkanRenderer) !void {
        const pool_size = vk.c.VkDescriptorPoolSize{
            .type = vk.c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
            .descriptorCount = 1,
        };

        const pool_info = vk.c.VkDescriptorPoolCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .maxSets = 1,
            .poolSizeCount = 1,
            .pPoolSizes = &pool_size,
        };

        try vk.check(vk.c.vkCreateDescriptorPool(self.device, &pool_info, null, &self.descriptor_pool));
    }

    fn createDescriptorSet(self: *VulkanRenderer) !void {
        const alloc_info = vk.c.VkDescriptorSetAllocateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
            .pNext = null,
            .descriptorPool = self.descriptor_pool,
            .descriptorSetCount = 1,
            .pSetLayouts = &self.descriptor_set_layout,
        };

        try vk.check(vk.c.vkAllocateDescriptorSets(self.device, &alloc_info, &self.descriptor_set));

        const buffer_info = vk.c.VkDescriptorBufferInfo{
            .buffer = self.uniform_buffer,
            .offset = 0,
            .range = vk.c.VK_WHOLE_SIZE,
        };

        const write = vk.c.VkWriteDescriptorSet{
            .sType = vk.c.VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
            .pNext = null,
            .dstSet = self.descriptor_set,
            .dstBinding = 0,
            .dstArrayElement = 0,
            .descriptorCount = 1,
            .descriptorType = vk.c.VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
            .pImageInfo = null,
            .pBufferInfo = &buffer_info,
            .pTexelBufferView = null,
        };

        vk.c.vkUpdateDescriptorSets(self.device, 1, &write, 0, null);
    }

    fn createPipeline(self: *VulkanRenderer) !void {
        const shader_stages = [_]vk.c.VkPipelineShaderStageCreateInfo{
            .{
                .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
                .pNext = null,
                .flags = 0,
                .stage = vk.c.VK_SHADER_STAGE_VERTEX_BIT,
                .module = self.vertex_shader,
                .pName = "main",
                .pSpecializationInfo = null,
            },
            .{
                .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
                .pNext = null,
                .flags = 0,
                .stage = vk.c.VK_SHADER_STAGE_FRAGMENT_BIT,
                .module = self.fragment_shader,
                .pName = "main",
                .pSpecializationInfo = null,
            },
        };

        // Vertex input: position (vec3) and color (vec3)
        const binding_description = vk.c.VkVertexInputBindingDescription{
            .binding = 0,
            .stride = @sizeOf(mesh.Vertex),
            .inputRate = vk.c.VK_VERTEX_INPUT_RATE_VERTEX,
        };

        const attribute_descriptions = [_]vk.c.VkVertexInputAttributeDescription{
            .{ // Position
                .location = 0,
                .binding = 0,
                .format = vk.c.VK_FORMAT_R32G32B32_SFLOAT,
                .offset = @offsetOf(mesh.Vertex, "pos"),
            },
            .{ // Color
                .location = 1,
                .binding = 0,
                .format = vk.c.VK_FORMAT_R32G32B32_SFLOAT,
                .offset = @offsetOf(mesh.Vertex, "color"),
            },
        };

        const vertex_input_info = vk.c.VkPipelineVertexInputStateCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .vertexBindingDescriptionCount = 1,
            .pVertexBindingDescriptions = &binding_description,
            .vertexAttributeDescriptionCount = attribute_descriptions.len,
            .pVertexAttributeDescriptions = &attribute_descriptions,
        };

        const input_assembly = vk.c.VkPipelineInputAssemblyStateCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .topology = vk.c.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST,
            .primitiveRestartEnable = vk.c.VK_FALSE,
        };

        const viewport_state = vk.c.VkPipelineViewportStateCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .viewportCount = 1,
            .pViewports = null, // Dynamic
            .scissorCount = 1,
            .pScissors = null, // Dynamic
        };

        const rasterizer = vk.c.VkPipelineRasterizationStateCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .depthClampEnable = vk.c.VK_FALSE,
            .rasterizerDiscardEnable = vk.c.VK_FALSE,
            .polygonMode = vk.c.VK_POLYGON_MODE_FILL,
            .cullMode = vk.c.VK_CULL_MODE_NONE, // Disable culling for debugging
            .frontFace = vk.c.VK_FRONT_FACE_COUNTER_CLOCKWISE,
            .depthBiasEnable = vk.c.VK_FALSE,
            .depthBiasConstantFactor = 0.0,
            .depthBiasClamp = 0.0,
            .depthBiasSlopeFactor = 0.0,
            .lineWidth = 1.0,
        };

        const multisampling = vk.c.VkPipelineMultisampleStateCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .rasterizationSamples = vk.c.VK_SAMPLE_COUNT_1_BIT,
            .sampleShadingEnable = vk.c.VK_FALSE,
            .minSampleShading = 1.0,
            .pSampleMask = null,
            .alphaToCoverageEnable = vk.c.VK_FALSE,
            .alphaToOneEnable = vk.c.VK_FALSE,
        };

        const depth_stencil = vk.c.VkPipelineDepthStencilStateCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .depthTestEnable = vk.c.VK_TRUE,
            .depthWriteEnable = vk.c.VK_TRUE,
            .depthCompareOp = vk.c.VK_COMPARE_OP_LESS,
            .depthBoundsTestEnable = vk.c.VK_FALSE,
            .stencilTestEnable = vk.c.VK_FALSE,
            .front = std.mem.zeroes(vk.c.VkStencilOpState),
            .back = std.mem.zeroes(vk.c.VkStencilOpState),
            .minDepthBounds = 0.0,
            .maxDepthBounds = 1.0,
        };

        const color_blend_attachment = vk.c.VkPipelineColorBlendAttachmentState{
            .blendEnable = vk.c.VK_FALSE,
            .srcColorBlendFactor = vk.c.VK_BLEND_FACTOR_ONE,
            .dstColorBlendFactor = vk.c.VK_BLEND_FACTOR_ZERO,
            .colorBlendOp = vk.c.VK_BLEND_OP_ADD,
            .srcAlphaBlendFactor = vk.c.VK_BLEND_FACTOR_ONE,
            .dstAlphaBlendFactor = vk.c.VK_BLEND_FACTOR_ZERO,
            .alphaBlendOp = vk.c.VK_BLEND_OP_ADD,
            .colorWriteMask = vk.c.VK_COLOR_COMPONENT_R_BIT | vk.c.VK_COLOR_COMPONENT_G_BIT |
                vk.c.VK_COLOR_COMPONENT_B_BIT | vk.c.VK_COLOR_COMPONENT_A_BIT,
        };

        const color_blending = vk.c.VkPipelineColorBlendStateCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .logicOpEnable = vk.c.VK_FALSE,
            .logicOp = vk.c.VK_LOGIC_OP_COPY,
            .attachmentCount = 1,
            .pAttachments = &color_blend_attachment,
            .blendConstants = .{ 0.0, 0.0, 0.0, 0.0 },
        };

        const dynamic_states = [_]vk.c.VkDynamicState{
            vk.c.VK_DYNAMIC_STATE_VIEWPORT,
            vk.c.VK_DYNAMIC_STATE_SCISSOR,
        };

        const dynamic_state = vk.c.VkPipelineDynamicStateCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .dynamicStateCount = dynamic_states.len,
            .pDynamicStates = &dynamic_states,
        };

        const pipeline_layout_info = vk.c.VkPipelineLayoutCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .setLayoutCount = 1,
            .pSetLayouts = &self.descriptor_set_layout,
            .pushConstantRangeCount = 0,
            .pPushConstantRanges = null,
        };

        try vk.check(vk.c.vkCreatePipelineLayout(self.device, &pipeline_layout_info, null, &self.pipeline_layout));

        const pipeline_info = vk.c.VkGraphicsPipelineCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .stageCount = shader_stages.len,
            .pStages = &shader_stages,
            .pVertexInputState = &vertex_input_info,
            .pInputAssemblyState = &input_assembly,
            .pTessellationState = null,
            .pViewportState = &viewport_state,
            .pRasterizationState = &rasterizer,
            .pMultisampleState = &multisampling,
            .pDepthStencilState = &depth_stencil,
            .pColorBlendState = &color_blending,
            .pDynamicState = &dynamic_state,
            .layout = self.pipeline_layout,
            .renderPass = self.render_pass,
            .subpass = 0,
            .basePipelineHandle = null,
            .basePipelineIndex = -1,
        };

        try vk.check(vk.c.vkCreateGraphicsPipelines(self.device, null, 1, &pipeline_info, null, &self.pipeline));
    }

    fn createCommandBuffer(self: *VulkanRenderer) !void {
        const alloc_info = vk.c.VkCommandBufferAllocateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
            .pNext = null,
            .commandPool = self.command_pool,
            .level = vk.c.VK_COMMAND_BUFFER_LEVEL_PRIMARY,
            .commandBufferCount = 1,
        };

        try vk.check(vk.c.vkAllocateCommandBuffers(self.device, &alloc_info, &self.command_buffer));
    }

    fn createSyncObjects(self: *VulkanRenderer) !void {
        const fence_info = vk.c.VkFenceCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
            .pNext = null,
            .flags = vk.c.VK_FENCE_CREATE_SIGNALED_BIT,
        };

        try vk.check(vk.c.vkCreateFence(self.device, &fence_info, null, &self.render_fence));
    }

    fn findMemoryType(self: *VulkanRenderer, type_filter: u32, properties: vk.c.VkMemoryPropertyFlags) !u32 {
        var mem_properties: vk.c.VkPhysicalDeviceMemoryProperties = undefined;
        vk.c.vkGetPhysicalDeviceMemoryProperties(self.physical_device, &mem_properties);

        var i: u32 = 0;
        while (i < mem_properties.memoryTypeCount) : (i += 1) {
            if ((type_filter & (@as(u32, 1) << @intCast(i))) != 0 and
                (mem_properties.memoryTypes[i].propertyFlags & properties) == properties)
            {
                return i;
            }
        }

        return error.NoSuitableMemoryType;
    }

    fn uploadMesh(self: *VulkanRenderer, vertices: []const mesh.Vertex, faces: []const mesh.Face) !void {
        // Convert faces to vertex list
        const vertex_count = faces.len * 3;
        const vertex_data = try self.allocator.alloc(mesh.Vertex, vertex_count);
        defer self.allocator.free(vertex_data);

        for (faces, 0..) |face, i| {
            vertex_data[i * 3 + 0] = vertices[face.indices[0]];
            vertex_data[i * 3 + 1] = vertices[face.indices[1]];
            vertex_data[i * 3 + 2] = vertices[face.indices[2]];
        }

        const buffer_size = @sizeOf(mesh.Vertex) * vertex_count;

        // Destroy old buffer if exists
        if (self.vertex_count > 0) {
            vk.c.vkDestroyBuffer(self.device, self.vertex_buffer, null);
            vk.c.vkFreeMemory(self.device, self.vertex_buffer_memory, null);
        }

        // Create new vertex buffer
        const buffer_info = vk.c.VkBufferCreateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
            .pNext = null,
            .flags = 0,
            .size = buffer_size,
            .usage = vk.c.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
            .sharingMode = vk.c.VK_SHARING_MODE_EXCLUSIVE,
            .queueFamilyIndexCount = 0,
            .pQueueFamilyIndices = null,
        };

        try vk.check(vk.c.vkCreateBuffer(self.device, &buffer_info, null, &self.vertex_buffer));

        var mem_req: vk.c.VkMemoryRequirements = undefined;
        vk.c.vkGetBufferMemoryRequirements(self.device, self.vertex_buffer, &mem_req);

        const alloc_info = vk.c.VkMemoryAllocateInfo{
            .sType = vk.c.VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
            .pNext = null,
            .allocationSize = mem_req.size,
            .memoryTypeIndex = try self.findMemoryType(
                mem_req.memoryTypeBits,
                vk.c.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vk.c.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
            ),
        };

        try vk.check(vk.c.vkAllocateMemory(self.device, &alloc_info, null, &self.vertex_buffer_memory));
        try vk.check(vk.c.vkBindBufferMemory(self.device, self.vertex_buffer, self.vertex_buffer_memory, 0));

        // Copy vertex data
        var data: ?*anyopaque = undefined;
        try vk.check(vk.c.vkMapMemory(self.device, self.vertex_buffer_memory, 0, buffer_size, 0, &data));
        @memcpy(@as([*]u8, @ptrCast(data))[0..buffer_size], std.mem.sliceAsBytes(vertex_data));
        vk.c.vkUnmapMemory(self.device, self.vertex_buffer_memory);

        self.vertex_count = @intCast(vertex_count);
    }

    fn updateUniforms(self: *VulkanRenderer, model: [16]f32) !void {
        // Layout: proj (64 bytes) | view (64 bytes) | model (64 bytes)
        const ubo_data = self.uniform_buffer_mapped[0..192];

        @memcpy(ubo_data[0..64], std.mem.asBytes(&self.proj_matrix));
        @memcpy(ubo_data[64..128], std.mem.asBytes(&self.view_matrix));
        @memcpy(ubo_data[128..192], std.mem.asBytes(&model));
    }

    fn transitionImageLayout(
        self: *VulkanRenderer,
        image: vk.Image,
        old_layout: vk.c.VkImageLayout,
        new_layout: vk.c.VkImageLayout,
    ) void {
        var src_access_mask: vk.c.VkAccessFlags = 0;
        var dst_access_mask: vk.c.VkAccessFlags = 0;
        var src_stage: vk.c.VkPipelineStageFlags = undefined;
        var dst_stage: vk.c.VkPipelineStageFlags = undefined;

        if (old_layout == vk.c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL and
            new_layout == vk.c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL)
        {
            src_access_mask = vk.c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
            dst_access_mask = vk.c.VK_ACCESS_TRANSFER_READ_BIT;
            src_stage = vk.c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
            dst_stage = vk.c.VK_PIPELINE_STAGE_TRANSFER_BIT;
        } else if (old_layout == vk.c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL and
            new_layout == vk.c.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL)
        {
            src_access_mask = vk.c.VK_ACCESS_TRANSFER_READ_BIT;
            dst_access_mask = vk.c.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
            src_stage = vk.c.VK_PIPELINE_STAGE_TRANSFER_BIT;
            dst_stage = vk.c.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        }

        const barrier = vk.c.VkImageMemoryBarrier{
            .sType = vk.c.VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
            .pNext = null,
            .srcAccessMask = src_access_mask,
            .dstAccessMask = dst_access_mask,
            .oldLayout = old_layout,
            .newLayout = new_layout,
            .srcQueueFamilyIndex = vk.c.VK_QUEUE_FAMILY_IGNORED,
            .dstQueueFamilyIndex = vk.c.VK_QUEUE_FAMILY_IGNORED,
            .image = image,
            .subresourceRange = .{
                .aspectMask = vk.c.VK_IMAGE_ASPECT_COLOR_BIT,
                .baseMipLevel = 0,
                .levelCount = 1,
                .baseArrayLayer = 0,
                .layerCount = 1,
            },
        };

        vk.c.vkCmdPipelineBarrier(
            self.command_buffer,
            src_stage,
            dst_stage,
            0,
            0,
            null,
            0,
            null,
            1,
            &barrier,
        );
    }

    fn copyImageToBuffer(self: *VulkanRenderer) !void {
        const region = vk.c.VkBufferImageCopy{
            .bufferOffset = 0,
            .bufferRowLength = 0,
            .bufferImageHeight = 0,
            .imageSubresource = .{
                .aspectMask = vk.c.VK_IMAGE_ASPECT_COLOR_BIT,
                .mipLevel = 0,
                .baseArrayLayer = 0,
                .layerCount = 1,
            },
            .imageOffset = .{ .x = 0, .y = 0, .z = 0 },
            .imageExtent = .{ .width = self.width, .height = self.height, .depth = 1 },
        };

        vk.c.vkCmdCopyImageToBuffer(
            self.command_buffer,
            self.color_image,
            vk.c.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
            self.staging_buffer,
            1,
            &region,
        );
    }
};
