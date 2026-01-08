const std = @import("std");
const mesh = @import("mesh.zig");
const logging = @import("logging.zig");
const rendering = @import("rendering.zig");

/// Software rasterizer backend for the Renderer interface
pub const SoftwareRenderer = struct {
    allocator: std.mem.Allocator,
    width: u32,
    height: u32,
    pixels: []u8, // RGBA format, owned by renderer
    depth_buffer: []f32, // Depth buffer, owned by renderer

    // Camera state
    proj_matrix: [16]f32,
    view_matrix: [16]f32,

    // Background color for current frame
    clear_color: [3]u8,

    /// Initialize software renderer
    pub fn init(allocator: std.mem.Allocator, width: u32, height: u32) !*SoftwareRenderer {
        const self = try allocator.create(SoftwareRenderer);
        errdefer allocator.destroy(self);

        const pixel_count = width * height * 4; // RGBA
        const pixels = try allocator.alloc(u8, pixel_count);
        errdefer allocator.free(pixels);

        const depth_count = width * height;
        const depth_buffer = try allocator.alloc(f32, depth_count);
        errdefer allocator.free(depth_buffer);

        self.* = .{
            .allocator = allocator,
            .width = width,
            .height = height,
            .pixels = pixels,
            .depth_buffer = depth_buffer,
            .proj_matrix = std.mem.zeroes([16]f32),
            .view_matrix = std.mem.zeroes([16]f32),
            .clear_color = .{ 0, 0, 0 },
        };

        return self;
    }

    /// Cleanup software renderer
    pub fn deinit(self: *SoftwareRenderer) void {
        self.allocator.free(self.depth_buffer);
        self.allocator.free(self.pixels);
        self.allocator.destroy(self);
    }

    /// Resize the render target
    pub fn resize(self: *SoftwareRenderer, width: u32, height: u32) !void {
        // Free old buffers
        self.allocator.free(self.depth_buffer);
        self.allocator.free(self.pixels);

        // Allocate new buffers
        const pixel_count = width * height * 4;
        self.pixels = try self.allocator.alloc(u8, pixel_count);

        const depth_count = width * height;
        self.depth_buffer = try self.allocator.alloc(f32, depth_count);

        self.width = width;
        self.height = height;
    }

    /// Begin a frame with clear color
    pub fn beginFrame(self: *SoftwareRenderer, clear_color: [3]u8) !void {
        self.clear_color = clear_color;

        // Clear color buffer
        for (0..self.height) |y| {
            for (0..self.width) |x| {
                const idx = (y * self.width + x) * 4;
                self.pixels[idx + 0] = clear_color[0];
                self.pixels[idx + 1] = clear_color[1];
                self.pixels[idx + 2] = clear_color[2];
                self.pixels[idx + 3] = 255;
            }
        }

        // Clear depth buffer
        for (self.depth_buffer) |*d| {
            d.* = std.math.floatMax(f32);
        }
    }

    /// End the current frame
    pub fn endFrame(self: *SoftwareRenderer) !void {
        // Nothing to do for software renderer
        _ = self;
    }

    /// Set camera matrices
    pub fn setCamera(self: *SoftwareRenderer, proj_matrix: [16]f32, view_matrix: [16]f32) !void {
        self.proj_matrix = proj_matrix;
        self.view_matrix = view_matrix;
    }

    /// Draw a mesh with given transform
    pub fn drawMesh(
        self: *SoftwareRenderer,
        vertices: []const mesh.Vertex,
        faces: []const mesh.Face,
        transform: [16]f32,
    ) !void {
        const w_f = @as(f32, @floatFromInt(self.width));
        const h_f = @as(f32, @floatFromInt(self.height));

        // Render each triangle
        for (faces) |face| {
            const v0 = vertices[face.indices[0]];
            const v1 = vertices[face.indices[1]];
            const v2 = vertices[face.indices[2]];

            // Transform vertices
            const p0 = transformVertex(v0.pos, transform, self.view_matrix, self.proj_matrix);
            const p1 = transformVertex(v1.pos, transform, self.view_matrix, self.proj_matrix);
            const p2 = transformVertex(v2.pos, transform, self.view_matrix, self.proj_matrix);

            // Perspective divide and viewport transform
            const s0 = toScreenSpace(p0, w_f, h_f);
            const s1 = toScreenSpace(p1, w_f, h_f);
            const s2 = toScreenSpace(p2, w_f, h_f);

            // Backface culling - cull triangles facing away from camera
            const edge1_x = s1[0] - s0[0];
            const edge1_y = s1[1] - s0[1];
            const edge2_x = s2[0] - s0[0];
            const edge2_y = s2[1] - s0[1];
            const cross = edge1_x * edge2_y - edge1_y * edge2_x;
            if (cross < 0) { // Cull if cross product is negative
                continue;
            }

            // Rasterize triangle
            rasterizeTriangle(
                self.pixels,
                self.depth_buffer,
                self.width,
                self.height,
                s0,
                s1,
                s2,
                v0.color,
                v1.color,
                v2.color,
            );

            // Draw black wireframe edges
            drawLine(self.pixels, self.width, self.height, s0, s1);
            drawLine(self.pixels, self.width, self.height, s1, s2);
            drawLine(self.pixels, self.width, self.height, s2, s0);
        }
    }

    /// Get pixel buffer for display
    pub fn getPixels(self: *SoftwareRenderer) []const u8 {
        return self.pixels;
    }

    /// Create a Renderer interface from this SoftwareRenderer
    pub fn renderer(self: *SoftwareRenderer) rendering.Renderer {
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
        const self: *SoftwareRenderer = @ptrCast(@alignCast(ptr));
        self.deinit();
    }

    fn resizeImpl(ptr: *anyopaque, width: u32, height: u32) anyerror!void {
        const self: *SoftwareRenderer = @ptrCast(@alignCast(ptr));
        try self.resize(width, height);
    }

    fn beginFrameImpl(ptr: *anyopaque, clear_color: [3]u8) anyerror!void {
        const self: *SoftwareRenderer = @ptrCast(@alignCast(ptr));
        try self.beginFrame(clear_color);
    }

    fn endFrameImpl(ptr: *anyopaque) anyerror!void {
        const self: *SoftwareRenderer = @ptrCast(@alignCast(ptr));
        try self.endFrame();
    }

    fn setCameraImpl(ptr: *anyopaque, proj_matrix: [16]f32, view_matrix: [16]f32) anyerror!void {
        const self: *SoftwareRenderer = @ptrCast(@alignCast(ptr));
        try self.setCamera(proj_matrix, view_matrix);
    }

    fn drawMeshImpl(
        ptr: *anyopaque,
        vertices: []const mesh.Vertex,
        faces: []const mesh.Face,
        transform: [16]f32,
    ) anyerror!void {
        const self: *SoftwareRenderer = @ptrCast(@alignCast(ptr));
        try self.drawMesh(vertices, faces, transform);
    }

    fn getPixelsImpl(ptr: *anyopaque) []const u8 {
        const self: *SoftwareRenderer = @ptrCast(@alignCast(ptr));
        return self.getPixels();
    }
};

/// Transform vertex through model, view, and projection matrices
fn transformVertex(pos: [3]f32, model: [16]f32, view: [16]f32, proj: [16]f32) [4]f32 {
    // Model transform (object space -> world space)
    const world_pos = [4]f32{
        model[0] * pos[0] + model[4] * pos[1] + model[8] * pos[2] + model[12],
        model[1] * pos[0] + model[5] * pos[1] + model[9] * pos[2] + model[13],
        model[2] * pos[0] + model[6] * pos[1] + model[10] * pos[2] + model[14],
        model[3] * pos[0] + model[7] * pos[1] + model[11] * pos[2] + model[15],
    };

    // View transform (world space -> view/camera space)
    const view_pos = [4]f32{
        view[0] * world_pos[0] + view[4] * world_pos[1] + view[8] * world_pos[2] + view[12] * world_pos[3],
        view[1] * world_pos[0] + view[5] * world_pos[1] + view[9] * world_pos[2] + view[13] * world_pos[3],
        view[2] * world_pos[0] + view[6] * world_pos[1] + view[10] * world_pos[2] + view[14] * world_pos[3],
        view[3] * world_pos[0] + view[7] * world_pos[1] + view[11] * world_pos[2] + view[15] * world_pos[3],
    };

    // Projection transform (view space -> clip space)
    return [4]f32{
        proj[0] * view_pos[0] + proj[4] * view_pos[1] + proj[8] * view_pos[2] + proj[12] * view_pos[3],
        proj[1] * view_pos[0] + proj[5] * view_pos[1] + proj[9] * view_pos[2] + proj[13] * view_pos[3],
        proj[2] * view_pos[0] + proj[6] * view_pos[1] + proj[10] * view_pos[2] + proj[14] * view_pos[3],
        proj[3] * view_pos[0] + proj[7] * view_pos[1] + proj[11] * view_pos[2] + proj[15] * view_pos[3],
    };
}

/// Convert clip space to screen space
fn toScreenSpace(clip: [4]f32, width: f32, height: f32) [3]f32 {
    const w = clip[3];
    const ndc_x = clip[0] / w;
    const ndc_y = clip[1] / w;
    const ndc_z = clip[2] / w;

    return [3]f32{
        (ndc_x + 1.0) * 0.5 * width,
        (1.0 - ndc_y) * 0.5 * height, // Flip Y for screen coords
        ndc_z,
    };
}

/// Rasterize a triangle with color interpolation and depth testing
fn rasterizeTriangle(
    pixels: []u8,
    depth_buffer: []f32,
    width: u32,
    height: u32,
    p0: [3]f32,
    p1: [3]f32,
    p2: [3]f32,
    c0: [3]f32,
    c1: [3]f32,
    c2: [3]f32,
) void {
    // Bounding box
    const min_x = @max(0, @as(i32, @intFromFloat(@min(p0[0], @min(p1[0], p2[0])))));
    const max_x = @min(@as(i32, @intCast(width)) - 1, @as(i32, @intFromFloat(@max(p0[0], @max(p1[0], p2[0])))));
    const min_y = @max(0, @as(i32, @intFromFloat(@min(p0[1], @min(p1[1], p2[1])))));
    const max_y = @min(@as(i32, @intCast(height)) - 1, @as(i32, @intFromFloat(@max(p0[1], @max(p1[1], p2[1])))));

    // Edge function helper
    const edge = struct {
        fn func(ax: f32, ay: f32, bx: f32, by: f32, cx: f32, cy: f32) f32 {
            return (cx - ax) * (by - ay) - (cy - ay) * (bx - ax);
        }
    }.func;

    const area = edge(p0[0], p0[1], p1[0], p1[1], p2[0], p2[1]);
    if (@abs(area) < 0.0001) {
        return; // Skip degenerate triangles
    }

    const winding_sign = if (area > 0) @as(f32, 1.0) else @as(f32, -1.0);
    var y = min_y;
    while (y <= max_y) : (y += 1) {
        var x = min_x;
        while (x <= max_x) : (x += 1) {
            const px = @as(f32, @floatFromInt(x)) + 0.5;
            const py = @as(f32, @floatFromInt(y)) + 0.5;

            // Barycentric coordinates
            const w0 = edge(p1[0], p1[1], p2[0], p2[1], px, py) * winding_sign;
            const w1 = edge(p2[0], p2[1], p0[0], p0[1], px, py) * winding_sign;
            const w2 = edge(p0[0], p0[1], p1[0], p1[1], px, py) * winding_sign;

            if (w0 >= 0 and w1 >= 0 and w2 >= 0) {
                const abs_area = @abs(area);
                const b0 = w0 / abs_area;
                const b1 = w1 / abs_area;
                const b2 = w2 / abs_area;

                // Interpolate depth
                const z = p0[2] * b0 + p1[2] * b1 + p2[2] * b2;

                const ux = @as(u32, @intCast(x));
                const uy = @as(u32, @intCast(y));
                const idx = uy * width + ux;

                // Depth test
                if (z < depth_buffer[idx]) {
                    depth_buffer[idx] = z;

                    // Interpolate color
                    const r = c0[0] * b0 + c1[0] * b1 + c2[0] * b2;
                    const g = c0[1] * b0 + c1[1] * b1 + c2[1] * b2;
                    const b = c0[2] * b0 + c1[2] * b1 + c2[2] * b2;

                    const pixel_idx = idx * 4;
                    pixels[pixel_idx + 0] = @intFromFloat(r * 255.0);
                    pixels[pixel_idx + 1] = @intFromFloat(g * 255.0);
                    pixels[pixel_idx + 2] = @intFromFloat(b * 255.0);
                    pixels[pixel_idx + 3] = 255;
                }
            }
        }
    }
}

/// Draw a line between two points using Bresenham's algorithm
fn drawLine(pixels: []u8, width: u32, height: u32, p0: [3]f32, p1: [3]f32) void {
    var x0 = @as(i32, @intFromFloat(p0[0]));
    var y0 = @as(i32, @intFromFloat(p0[1]));
    const x1 = @as(i32, @intFromFloat(p1[0]));
    const y1 = @as(i32, @intFromFloat(p1[1]));

    const dx = @as(i32, @intCast(@abs(x1 - x0)));
    const dy = @as(i32, @intCast(@abs(y1 - y0)));
    const sx: i32 = if (x0 < x1) 1 else -1;
    const sy: i32 = if (y0 < y1) 1 else -1;
    var err = dx - dy;

    while (true) {
        // Draw pixel if in bounds
        if (x0 >= 0 and x0 < width and y0 >= 0 and y0 < height) {
            const ux0 = @as(u32, @intCast(x0));
            const uy0 = @as(u32, @intCast(y0));
            const idx = (uy0 * width + ux0) * 4;
            pixels[idx + 0] = 0; // Black
            pixels[idx + 1] = 0;
            pixels[idx + 2] = 0;
            pixels[idx + 3] = 255;
        }

        if (x0 == x1 and y0 == y1) break;

        const e2 = 2 * err;
        if (e2 > -dy) {
            err -= dy;
            x0 += sx;
        }
        if (e2 < dx) {
            err += dx;
            y0 += sy;
        }
    }
}
