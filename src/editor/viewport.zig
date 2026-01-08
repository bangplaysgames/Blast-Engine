const std = @import("std");
const dvui = @import("dvui");
const core = @import("core");

/// Viewport widget - displays the rendered output from a camera/scene using a renderer backend
pub const Viewport3D = struct {
    renderer: ?core.rendering.Renderer = null,
    scene: ?*core.scene.Scene = null,
    width: u32 = 512,
    height: u32 = 512,

    pub fn render(self: *Viewport3D, delta_time: f32) !void {
        _ = delta_time;

        // Render scene using renderer backend
        if (self.renderer) |renderer| {
            if (self.scene) |scene| {
                // Calculate aspect ratio
                const aspect = @as(f32, @floatFromInt(self.width)) / @as(f32, @floatFromInt(self.height));

                // Render scene to renderer's pixel buffer or texture
                try scene.render(renderer, aspect);

                // Display the rendered image using pixel buffer
                const pixels = renderer.getPixels();

                // Create image source for display
                const source = dvui.ImageSource{ .pixels = .{
                    .rgba = pixels,
                    .width = self.width,
                    .height = self.height,
                    .interpolation = .linear,
                    .invalidation = .bytes,
                } };

                // Display the rendered image
                _ = dvui.image(@src(), .{ .source = source }, .{});
            } else {
                dvui.label(@src(), "No scene loaded", .{}, .{});
            }
        } else {
            dvui.label(@src(), "No renderer initialized", .{}, .{});
        }
    }
};
