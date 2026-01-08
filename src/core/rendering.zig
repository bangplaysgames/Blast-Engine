const std = @import("std");
const build_options = @import("build_options");
const mesh_mod = @import("mesh.zig");

pub const vulkan_c = @import("vulkan_c.zig");
pub const VulkanRenderer = @import("vulkan_renderer.zig").VulkanRenderer;
pub const SoftwareRenderer = @import("software_renderer.zig").SoftwareRenderer;

/// Renderer backend interface - all renderers must implement this
pub const Renderer = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        deinit: *const fn (ptr: *anyopaque) void,
        resize: *const fn (ptr: *anyopaque, width: u32, height: u32) anyerror!void,
        beginFrame: *const fn (ptr: *anyopaque, clear_color: [3]u8) anyerror!void,
        endFrame: *const fn (ptr: *anyopaque) anyerror!void,
        setCamera: *const fn (ptr: *anyopaque, proj_matrix: [16]f32, view_matrix: [16]f32) anyerror!void,
        drawMesh: *const fn (ptr: *anyopaque, vertices: []const mesh_mod.Vertex, faces: []const mesh_mod.Face, transform: [16]f32) anyerror!void,
        getPixels: *const fn (ptr: *anyopaque) []const u8,
    };

    pub fn deinit(self: Renderer) void {
        self.vtable.deinit(self.ptr);
    }

    pub fn resize(self: Renderer, width: u32, height: u32) !void {
        return self.vtable.resize(self.ptr, width, height);
    }

    pub fn beginFrame(self: Renderer, clear_color: [3]u8) !void {
        return self.vtable.beginFrame(self.ptr, clear_color);
    }

    pub fn endFrame(self: Renderer) !void {
        return self.vtable.endFrame(self.ptr);
    }

    pub fn setCamera(self: Renderer, proj_matrix: [16]f32, view_matrix: [16]f32) !void {
        return self.vtable.setCamera(self.ptr, proj_matrix, view_matrix);
    }

    pub fn drawMesh(self: Renderer, vertices: []const mesh_mod.Vertex, faces: []const mesh_mod.Face, transform: [16]f32) !void {
        return self.vtable.drawMesh(self.ptr, vertices, faces, transform);
    }

    pub fn getPixels(self: Renderer) []const u8 {
        return self.vtable.getPixels(self.ptr);
    }
};

/// Create a renderer based on build options
pub fn createRenderer(allocator: std.mem.Allocator, width: u32, height: u32) !Renderer {
    std.log.info("Creating {s} renderer ({} x {})...", .{ @tagName(build_options.renderer), width, height });

    switch (build_options.renderer) {
        .software => {
            const sw = try SoftwareRenderer.init(allocator, width, height);
            return sw.renderer();
        },
        .vulkan => {
            const vk_renderer = try VulkanRenderer.init(allocator, width, height);
            return vk_renderer.renderer();
        },
        else => {
            std.log.err("Unsupported renderer: {s}", .{@tagName(build_options.renderer)});
            return error.UnsupportedRenderer;
        },
    }
}

test "renderer interface" {
    const allocator = std.testing.allocator;
    _ = allocator;
    // Tests will be added when renderer backends are implemented
}
