const std = @import("std");
const dvui = @import("dvui");
const mesh_mod = @import("mesh.zig");
const rendering = @import("rendering.zig");
const SDLBackend = @import("sdl-backend");
const sdl = SDLBackend.c;

/// SDL3GPU-based renderer using DVUI's device for zero-copy rendering
pub const SDLGPURenderer = struct {
    allocator: std.mem.Allocator,
    device: *sdl.SDL_GPUDevice,

    width: u32,
    height: u32,
    render_target: ?dvui.TextureTarget,

    // GPU resources
    vertex_buffer: ?*sdl.SDL_GPUBuffer,
    vertex_transfer: ?*sdl.SDL_GPUTransferBuffer,
    vertex_capacity: u32,

    uniform_buffer: ?*sdl.SDL_GPUBuffer,
    uniform_transfer: ?*sdl.SDL_GPUTransferBuffer,

    vertex_shader: ?*sdl.SDL_GPUShader,
    fragment_shader: ?*sdl.SDL_GPUShader,
    pipeline: ?*sdl.SDL_GPUGraphicsPipeline,

    // Depth buffer
    depth_texture: ?*sdl.SDL_GPUTexture,

    // Command buffer
    cmd_buffer: ?*sdl.SDL_GPUCommandBuffer,

    // Swapchain texture (for rendering)
    swapchain_texture: ?*sdl.SDL_GPUTexture,

    // Readback buffer (for getPixels)
    readback_buffer: ?*sdl.SDL_GPUTransferBuffer,
    readback_pixels: []const u8,

    // Camera state
    model_matrix: [16]f32,
    view_matrix: [16]f32,
    proj_matrix: [16]f32,
    clear_color: [3]u8,

    // Rendering state
    in_frame: bool = false,

    pub fn init(allocator: std.mem.Allocator, device: *sdl.SDL_GPUDevice, width: u32, height: u32) !*SDLGPURenderer {
        const self = try allocator.create(SDLGPURenderer);
        errdefer allocator.destroy(self);

        self.* = .{
            .allocator = allocator,
            .device = device,
            .width = width,
            .height = height,
            .render_target = null, // Will be created on first use
            .vertex_buffer = null,
            .vertex_transfer = null,
            .vertex_capacity = 0,
            .uniform_buffer = null,
            .uniform_transfer = null,
            .vertex_shader = null,
            .fragment_shader = null,
            .pipeline = null,
            .depth_texture = null,
            .cmd_buffer = null,
            .swapchain_texture = null,
            .readback_buffer = null,
            .readback_pixels = &[_]u8{},
            .model_matrix = [_]f32{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 },
            .view_matrix = std.mem.zeroes([16]f32),
            .proj_matrix = std.mem.zeroes([16]f32),
            .clear_color = .{ 20, 30, 60 },
            .in_frame = false,
        };

        try self.createShaders();
        try self.createPipeline();
        try self.createDepthTexture();
        try self.createSwapchainTexture();
        try self.createReadbackBuffer();
        try self.createUniformBuffer();
        try self.createVertexBuffer(10000);

        std.log.info("SDL3GPU renderer initialized ({} x {})", .{ width, height });
        return self;
    }

    fn createShaders(self: *SDLGPURenderer) !void {
        const vert_spv = @embedFile("viewport.vert.spv");
        const frag_spv = @embedFile("viewport.frag.spv");

        const vert_info = sdl.SDL_GPUShaderCreateInfo{
            .code_size = vert_spv.len,
            .code = vert_spv.ptr,
            .entrypoint = "main",
            .format = sdl.SDL_GPU_SHADERFORMAT_SPIRV,
            .stage = sdl.SDL_GPU_SHADERSTAGE_VERTEX,
            .num_samplers = 0,
            .num_storage_textures = 0,
            .num_storage_buffers = 1, // One readonly storage buffer for MVP matrices
            .num_uniform_buffers = 0,
            .props = 0,
        };

        self.vertex_shader = sdl.SDL_CreateGPUShader(self.device, &vert_info) orelse {
            std.log.err("Failed to create vertex shader: {s}", .{sdl.SDL_GetError()});
            return error.ShaderCreationFailed;
        };

        const frag_info = sdl.SDL_GPUShaderCreateInfo{
            .code_size = frag_spv.len,
            .code = frag_spv.ptr,
            .entrypoint = "main",
            .format = sdl.SDL_GPU_SHADERFORMAT_SPIRV,
            .stage = sdl.SDL_GPU_SHADERSTAGE_FRAGMENT,
            .num_samplers = 0,
            .num_storage_textures = 0,
            .num_storage_buffers = 0,
            .num_uniform_buffers = 0,
            .props = 0,
        };

        self.fragment_shader = sdl.SDL_CreateGPUShader(self.device, &frag_info) orelse {
            std.log.err("Failed to create fragment shader: {s}", .{sdl.SDL_GetError()});
            return error.ShaderCreationFailed;
        };
    }

    fn createPipeline(self: *SDLGPURenderer) !void {
        const vertex_input_state = sdl.SDL_GPUVertexInputState{
            .vertex_attributes = &[_]sdl.SDL_GPUVertexAttribute{
                .{ .location = 0, .format = sdl.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, .offset = 0 },
                .{ .location = 1, .format = sdl.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, .offset = 12 },
            },
            .num_vertex_attributes = 2,
            .vertex_buffer_descriptions = &[_]sdl.SDL_GPUVertexBufferDescription{
                .{ .slot = 0, .pitch = 24, .input_rate = sdl.SDL_GPU_VERTEXINPUTRATE_VERTEX },
            },
            .num_vertex_buffers = 1,
        };

        const rasterizer_state = sdl.SDL_GPURasterizerState{
            .fill_mode = sdl.SDL_GPU_FILLMODE_FILL,
            .cull_mode = sdl.SDL_GPU_CULLMODE_BACK,
            .front_face = sdl.SDL_GPU_FRONTFACE_CLOCKWISE,
            .depth_bias_constant_factor = 0,
            .depth_bias_clamp = 0,
            .depth_bias_slope_factor = 0,
            .enable_depth_bias = false,
            .enable_depth_clip = false,
        };

        const multisample_state = sdl.SDL_GPUMultisampleState{
            .sample_count = sdl.SDL_GPU_SAMPLECOUNT_1,
            .enable_mask = false,
        };

        const depth_stencil_state = sdl.SDL_GPUDepthStencilState{
            .enable_depth_test = false, // Disabled for now
            .enable_depth_write = false,
            .compare_op = sdl.SDL_GPU_COMPAREOP_LESS,
            .enable_stencil_test = false,
        };

        const blend_state = sdl.SDL_GPUColorTargetBlendState{
            .enable_blend = false,
        };

        const target_info = sdl.SDL_GPUGraphicsPipelineTargetInfo{
            .num_color_targets = 1,
            .color_target_descriptions = &[_]sdl.SDL_GPUColorTargetDescription{
                .{
                    .format = sdl.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM,
                    .blend_state = blend_state,
                },
            },
        };

        const pipeline_info = sdl.SDL_GPUGraphicsPipelineCreateInfo{
            .vertex_shader = self.vertex_shader,
            .fragment_shader = self.fragment_shader,
            .vertex_input_state = vertex_input_state,
            .primitive_type = sdl.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST,
            .rasterizer_state = rasterizer_state,
            .multisample_state = multisample_state,
            .depth_stencil_state = depth_stencil_state,
            .target_info = target_info,
            .props = 0,
        };

        self.pipeline = sdl.SDL_CreateGPUGraphicsPipeline(self.device, &pipeline_info) orelse {
            std.log.err("Failed to create pipeline: {s}", .{sdl.SDL_GetError()});
            return error.PipelineCreationFailed;
        };
    }

    fn createUniformBuffer(self: *SDLGPURenderer) !void {
        const size = 192; // 3 matrices * 16 floats * 4 bytes

        self.uniform_buffer = sdl.SDL_CreateGPUBuffer(self.device, &.{
            .usage = sdl.SDL_GPU_BUFFERUSAGE_GRAPHICS_STORAGE_READ,
            .size = size,
            .props = 0,
        }) orelse {
            std.log.err("Failed to create uniform buffer: {s}", .{sdl.SDL_GetError()});
            return error.BufferCreationFailed;
        };

        self.uniform_transfer = sdl.SDL_CreateGPUTransferBuffer(self.device, &.{
            .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
            .size = size,
            .props = 0,
        }) orelse {
            std.log.err("Failed to create uniform transfer buffer: {s}", .{sdl.SDL_GetError()});
            return error.BufferCreationFailed;
        };
    }

    fn createVertexBuffer(self: *SDLGPURenderer, capacity: u32) !void {
        const vertex_size = 24; // 6 floats * 4 bytes
        const size = capacity * vertex_size;

        self.vertex_buffer = sdl.SDL_CreateGPUBuffer(self.device, &.{
            .usage = sdl.SDL_GPU_BUFFERUSAGE_VERTEX,
            .size = size,
            .props = 0,
        }) orelse {
            std.log.err("Failed to create vertex buffer: {s}", .{sdl.SDL_GetError()});
            return error.BufferCreationFailed;
        };

        self.vertex_transfer = sdl.SDL_CreateGPUTransferBuffer(self.device, &.{
            .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
            .size = size,
            .props = 0,
        }) orelse {
            std.log.err("Failed to create vertex transfer buffer: {s}", .{sdl.SDL_GetError()});
            return error.BufferCreationFailed;
        };

        self.vertex_capacity = capacity;
    }

    fn createDepthTexture(self: *SDLGPURenderer) !void {
        const depth_info = sdl.SDL_GPUTextureCreateInfo{
            .type = sdl.SDL_GPU_TEXTURETYPE_2D,
            .format = sdl.SDL_GPU_TEXTUREFORMAT_D32_FLOAT,
            .usage = sdl.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET,
            .width = self.width,
            .height = self.height,
            .layer_count_or_depth = 1,
            .num_levels = 1,
            .sample_count = sdl.SDL_GPU_SAMPLECOUNT_1,
            .props = 0,
        };

        self.depth_texture = sdl.SDL_CreateGPUTexture(self.device, &depth_info) orelse {
            std.log.err("Failed to create depth texture: {s}", .{sdl.SDL_GetError()});
            return error.TextureCreationFailed;
        };
    }

    fn createSwapchainTexture(self: *SDLGPURenderer) !void {
        // Create a texture that we can render to and then display
        const texture_info = sdl.SDL_GPUTextureCreateInfo{
            .type = sdl.SDL_GPU_TEXTURETYPE_2D,
            .format = sdl.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM,
            .usage = sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER | sdl.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET,
            .width = self.width,
            .height = self.height,
            .layer_count_or_depth = 1,
            .num_levels = 1,
            .sample_count = sdl.SDL_GPU_SAMPLECOUNT_1,
            .props = 0,
        };

        self.swapchain_texture = sdl.SDL_CreateGPUTexture(self.device, &texture_info) orelse {
            std.log.err("Failed to create swapchain texture: {s}", .{sdl.SDL_GetError()});
            return error.TextureCreationFailed;
        };
    }

    fn createReadbackBuffer(self: *SDLGPURenderer) !void {
        const pixel_size = self.width * self.height * 4;
        self.readback_buffer = sdl.SDL_CreateGPUTransferBuffer(self.device, &.{
            .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD,
            .size = pixel_size,
            .props = 0,
        }) orelse {
            std.log.err("Failed to create readback buffer: {s}", .{sdl.SDL_GetError()});
            return error.BufferCreationFailed;
        };
    }

    pub fn deinit(self: *SDLGPURenderer) void {
        if (self.readback_buffer) |b| sdl.SDL_ReleaseGPUTransferBuffer(self.device, b);
        if (self.swapchain_texture) |t| sdl.SDL_ReleaseGPUTexture(self.device, t);
        if (self.depth_texture) |t| sdl.SDL_ReleaseGPUTexture(self.device, t);
        if (self.vertex_transfer) |b| sdl.SDL_ReleaseGPUTransferBuffer(self.device, b);
        if (self.vertex_buffer) |b| sdl.SDL_ReleaseGPUBuffer(self.device, b);
        if (self.uniform_transfer) |b| sdl.SDL_ReleaseGPUTransferBuffer(self.device, b);
        if (self.uniform_buffer) |b| sdl.SDL_ReleaseGPUBuffer(self.device, b);
        if (self.pipeline) |p| sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, p);
        if (self.fragment_shader) |s| sdl.SDL_ReleaseGPUShader(self.device, s);
        if (self.vertex_shader) |s| sdl.SDL_ReleaseGPUShader(self.device, s);
        // Note: render_target cleanup is skipped as it requires DVUI context
        self.allocator.destroy(self);
    }

    pub fn resize(self: *SDLGPURenderer, width: u32, height: u32) !void {
        // Destroy old render target
        if (self.render_target) |rt| {
            dvui.currentWindow().backend.textureDestroy(.{
                .ptr = rt.ptr,
                .width = rt.width,
                .height = rt.height,
            });
        }
        if (self.swapchain_texture) |t| sdl.SDL_ReleaseGPUTexture(self.device, t);
        if (self.depth_texture) |t| sdl.SDL_ReleaseGPUTexture(self.device, t);
        if (self.readback_buffer) |b| sdl.SDL_ReleaseGPUTransferBuffer(self.device, b);

        self.render_target = try dvui.TextureTarget.create(width, height, .linear);
        self.width = width;
        self.height = height;

        try self.createDepthTexture();
        try self.createSwapchainTexture();
        try self.createReadbackBuffer();
    }

    pub fn beginFrame(self: *SDLGPURenderer, clear_color: [3]u8) !void {
        self.clear_color = clear_color;
        self.in_frame = true;

        // Acquire command buffer
        self.cmd_buffer = sdl.SDL_AcquireGPUCommandBuffer(self.device) orelse {
            std.log.err("Failed to acquire command buffer: {s}", .{sdl.SDL_GetError()});
            return error.CommandBufferFailed;
        };
    }

    pub fn endFrame(self: *SDLGPURenderer) !void {
        if (self.cmd_buffer) |cmd| {
            // Copy rendered image to readback buffer
            const download_pass = sdl.SDL_BeginGPUCopyPass(cmd);
            const readback_transfer = sdl.SDL_GPUTextureTransferInfo{
                .transfer_buffer = self.readback_buffer.?,
                .offset = 0,
            };
            const texture_region = sdl.SDL_GPUTextureRegion{
                .texture = self.swapchain_texture.?,
                .layer = 0,
                .mip_level = 0,
                .x = 0,
                .y = 0,
                .z = 0,
                .w = self.width,
                .h = self.height,
                .d = 1,
            };
            sdl.SDL_DownloadFromGPUTexture(
                download_pass,
                &texture_region,
                &readback_transfer,
            );
            sdl.SDL_EndGPUCopyPass(download_pass);

            _ = sdl.SDL_SubmitGPUCommandBuffer(cmd);
            self.cmd_buffer = null;
        }
        self.in_frame = false;
    }

    pub fn setCamera(self: *SDLGPURenderer, proj_matrix: [16]f32, view_matrix: [16]f32) !void {
        self.proj_matrix = proj_matrix;
        self.view_matrix = view_matrix;
    }

    pub fn drawMesh(
        self: *SDLGPURenderer,
        vertices: []const mesh_mod.Vertex,
        faces: []const mesh_mod.Face,
        transform: [16]f32,
    ) !void {
        // Store the model matrix
        self.model_matrix = transform;

        const num_vertices = faces.len * 3;
        if (num_vertices > self.vertex_capacity) {
            if (self.vertex_transfer) |b| sdl.SDL_ReleaseGPUTransferBuffer(self.device, b);
            if (self.vertex_buffer) |b| sdl.SDL_ReleaseGPUBuffer(self.device, b);
            try self.createVertexBuffer(@intCast(num_vertices * 2));
        }

        const vtx_data = @as([*]align(1) f32, @ptrCast(sdl.SDL_MapGPUTransferBuffer(self.device, self.vertex_transfer.?, false) orelse return error.MapFailed));
        var idx: u32 = 0;
        for (faces) |face| {
            for (face.indices) |v_idx| {
                const v = vertices[v_idx];
                vtx_data[idx * 6 + 0] = v.pos[0];
                vtx_data[idx * 6 + 1] = v.pos[1];
                vtx_data[idx * 6 + 2] = v.pos[2];
                vtx_data[idx * 6 + 3] = v.color[0];
                vtx_data[idx * 6 + 4] = v.color[1];
                vtx_data[idx * 6 + 5] = v.color[2];
                idx += 1;
            }
        }
        sdl.SDL_UnmapGPUTransferBuffer(self.device, self.vertex_transfer);

        // Prepare uniform buffer data (MVP matrices)
        const uniform_data = @as([*]align(1) f32, @ptrCast(sdl.SDL_MapGPUTransferBuffer(self.device, self.uniform_transfer.?, false) orelse return error.MapFailed));
        @memcpy(uniform_data[0..16], &self.model_matrix);
        @memcpy(uniform_data[16..32], &self.view_matrix);
        @memcpy(uniform_data[32..48], &self.proj_matrix);
        sdl.SDL_UnmapGPUTransferBuffer(self.device, self.uniform_transfer);

        const cmd = self.cmd_buffer orelse return error.NotInFrame;

        // Begin copy pass to upload buffers
        const copy_pass = sdl.SDL_BeginGPUCopyPass(cmd);

        // Upload vertex buffer
        const vert_transfer = sdl.SDL_GPUTransferBufferLocation{
            .transfer_buffer = self.vertex_transfer.?,
            .offset = 0,
        };
        const vert_buf = sdl.SDL_GPUBufferRegion{
            .buffer = self.vertex_buffer.?,
            .offset = 0,
            .size = @intCast(num_vertices * 24),
        };
        sdl.SDL_UploadToGPUBuffer(copy_pass, &vert_transfer, &vert_buf, false);

        // Upload uniform buffer (MVP matrices)
        const uniform_transfer_loc = sdl.SDL_GPUTransferBufferLocation{
            .transfer_buffer = self.uniform_transfer.?,
            .offset = 0,
        };
        const uniform_buf_region = sdl.SDL_GPUBufferRegion{
            .buffer = self.uniform_buffer.?,
            .offset = 0,
            .size = 192,
        };
        sdl.SDL_UploadToGPUBuffer(copy_pass, &uniform_transfer_loc, &uniform_buf_region, false);

        sdl.SDL_EndGPUCopyPass(copy_pass);

        // Begin render pass
        const color_target = sdl.SDL_GPUColorTargetInfo{
            .texture = self.swapchain_texture.?,
            .mip_level = 0,
            .layer_or_depth_plane = 0,
            .clear_color = .{
                .r = @as(f32, @floatFromInt(self.clear_color[0])) / 255.0,
                .g = @as(f32, @floatFromInt(self.clear_color[1])) / 255.0,
                .b = @as(f32, @floatFromInt(self.clear_color[2])) / 255.0,
                .a = 1.0,
            },
            .load_op = sdl.SDL_GPU_LOADOP_CLEAR,
            .store_op = sdl.SDL_GPU_STOREOP_STORE,
            .cycle = false,
        };

        const render_pass = sdl.SDL_BeginGPURenderPass(
            cmd,
            &color_target,
            1,
            null, // No depth target for now
        );

        // Bind pipeline
        sdl.SDL_BindGPUGraphicsPipeline(render_pass, self.pipeline);

        // Set viewport
        const viewport = sdl.SDL_GPUViewport{
            .x = 0.0,
            .y = 0.0,
            .w = @as(f32, @floatFromInt(self.width)),
            .h = @as(f32, @floatFromInt(self.height)),
            .min_depth = 0.0,
            .max_depth = 1.0,
        };
        sdl.SDL_SetGPUViewport(render_pass, &viewport);

        // Bind vertex buffer to slot 0
        const vert_binding = sdl.SDL_GPUBufferBinding{
            .buffer = self.vertex_buffer.?,
            .offset = 0,
        };
        sdl.SDL_BindGPUVertexBuffers(render_pass, 0, &vert_binding, 1);

        // Bind storage buffer (uniforms) - storage buffers use a different binding function
        // SDL_BindGPUVertexStorageBuffers expects an array of buffer pointers
        const uniform_buf_ptr = &self.uniform_buffer.?;
        sdl.SDL_BindGPUVertexStorageBuffers(render_pass, 0, uniform_buf_ptr, 1);

        // Draw
        sdl.SDL_DrawGPUPrimitives(render_pass, @intCast(num_vertices), 1, 0, 0);

        // End render pass
        sdl.SDL_EndGPURenderPass(render_pass);
    }

    pub fn getPixels(self: *SDLGPURenderer) []const u8 {
        // Map the readback buffer to get pixel data
        const data = sdl.SDL_MapGPUTransferBuffer(self.device, self.readback_buffer.?, false) orelse return &[_]u8{};
        self.readback_pixels = @as([*]const u8, @ptrCast(data))[0 .. self.width * self.height * 4];
        return self.readback_pixels;
    }

    pub fn getTexture(self: *SDLGPURenderer) dvui.Texture {
        return .{
            .ptr = self.render_target.?.ptr,
            .width = self.width,
            .height = self.height,
        };
    }

    pub fn renderer(self: *SDLGPURenderer) rendering.Renderer {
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

    fn deinitImpl(ptr: *anyopaque) void {
        const self: *SDLGPURenderer = @ptrCast(@alignCast(ptr));
        self.deinit();
    }

    fn resizeImpl(ptr: *anyopaque, width: u32, height: u32) anyerror!void {
        const self: *SDLGPURenderer = @ptrCast(@alignCast(ptr));
        return self.resize(width, height);
    }

    fn beginFrameImpl(ptr: *anyopaque, clear_color: [3]u8) anyerror!void {
        const self: *SDLGPURenderer = @ptrCast(@alignCast(ptr));
        return self.beginFrame(clear_color);
    }

    fn endFrameImpl(ptr: *anyopaque) anyerror!void {
        const self: *SDLGPURenderer = @ptrCast(@alignCast(ptr));
        return self.endFrame();
    }

    fn setCameraImpl(ptr: *anyopaque, proj_matrix: [16]f32, view_matrix: [16]f32) anyerror!void {
        const self: *SDLGPURenderer = @ptrCast(@alignCast(ptr));
        return self.setCamera(proj_matrix, view_matrix);
    }

    fn drawMeshImpl(ptr: *anyopaque, vertices: []const mesh_mod.Vertex, faces: []const mesh_mod.Face, transform: [16]f32) anyerror!void {
        const self: *SDLGPURenderer = @ptrCast(@alignCast(ptr));
        return self.drawMesh(vertices, faces, transform);
    }

    fn getPixelsImpl(ptr: *anyopaque) []const u8 {
        const self: *SDLGPURenderer = @ptrCast(@alignCast(ptr));
        return self.getPixels();
    }
};
