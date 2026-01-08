const std = @import("std");
const camera = @import("camera.zig");
const mesh = @import("mesh.zig");
const logging = @import("logging.zig");
const rendering = @import("rendering.zig");

/// Scene contains all objects to be rendered
pub const Scene = struct {
    camera: camera.Camera,
    cube_mesh: ?mesh.Mesh = null,
    allocator: ?std.mem.Allocator = null,

    /// Cube rotation for demo
    cube_rotation_y: f32 = 0.0,

    pub fn init(allocator: std.mem.Allocator) !Scene {
        const cube = try mesh.Mesh.createCube(allocator);
        return .{
            .camera = camera.Camera{},
            .cube_mesh = cube,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *Scene) void {
        if (self.cube_mesh) |*cube| {
            if (self.allocator) |alloc| {
                cube.deinit(alloc);
            }
        }
    }

    /// Update scene state
    pub fn update(self: *Scene, delta_time: f32) void {
        // Rotate cube
        self.cube_rotation_y += delta_time * 1.5;
        if (self.cube_rotation_y > std.math.pi * 2.0) {
            self.cube_rotation_y -= std.math.pi * 2.0;
        }
    }

    /// Render the scene using the provided renderer
    pub fn render(self: *const Scene, renderer: rendering.Renderer, aspect: f32) !void {
        const cube = self.cube_mesh orelse {
            logging.err("No cube mesh in scene", .{});
            return;
        };

        // Build transformation matrices
        const proj = self.camera.buildProjectionMatrix(aspect);
        const view = self.camera.buildViewMatrix();
        const model = buildModelMatrix(self.cube_rotation_y);

        // Set clear color based on projection mode
        const clear_color: [3]u8 = switch (self.camera.projection_mode) {
            .perspective => .{ 20, 30, 60 }, // Blue for perspective
            .orthographic => .{ 40, 20, 40 }, // Purple for orthographic
        };

        try renderer.beginFrame(clear_color);
        try renderer.setCamera(proj, view);
        try renderer.drawMesh(cube.vertices, cube.faces, model);
        try renderer.endFrame();
    }

};

/// Build model matrix (rotation around Y and X axes for better 3D view)
fn buildModelMatrix(rotation_y: f32) [16]f32 {
    const cos_y = @cos(rotation_y);
    const sin_y = @sin(rotation_y);

    // Add X rotation for better 3D effect
    const rotation_x = rotation_y * 0.5;
    const cos_x = @cos(rotation_x);
    const sin_x = @sin(rotation_x);

    // Combined rotation matrix (Y * X) with 1.5x scale
    const scale: f32 = 1.5; // Make cube bigger
    return [16]f32{
        cos_y * scale,           sin_x * sin_y * scale,  cos_x * sin_y * scale, 0.0,
        0.0,                     cos_x * scale,          -sin_x * scale,        0.0,
        -sin_y * scale,          sin_x * cos_y * scale,  cos_x * cos_y * scale, 0.0,
        0.0,                     0.0,                    0.0,                   1.0,
    };
}
