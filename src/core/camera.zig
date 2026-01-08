const std = @import("std");

/// Projection mode for cameras
pub const ProjectionMode = enum {
    /// Orthographic projection (no perspective, parallel lines stay parallel)
    /// Used for 2D games and isometric views
    orthographic,

    /// Perspective projection (frustum with vanishing points)
    /// Used for 3D games with realistic depth perception
    perspective,
};

/// Transform for positioning the camera in 3D space
pub const Transform = struct {
    position: [3]f32 = .{ 0.0, 0.0, 0.0 },
    rotation: [3]f32 = .{ 0.0, 0.0, 0.0 }, // Euler angles in radians
    scale: [3]f32 = .{ 1.0, 1.0, 1.0 },
};

/// Camera represents a viewpoint into the 3D scene
pub const Camera = struct {
    /// Transform (position, rotation, scale)
    transform: Transform = .{},

    /// Current projection mode
    projection_mode: ProjectionMode = .perspective,

    /// Field of view in degrees (only used in perspective mode)
    fov: f32 = 60.0,

    /// Orthographic size (height of view in world units, width calculated from aspect)
    /// Only used in orthographic mode
    ortho_size: f32 = 10.0,

    /// Near clipping plane distance
    near_clip: f32 = 0.1,

    /// Far clipping plane distance
    far_clip: f32 = 1000.0,

    /// Build the projection matrix based on current mode and aspect ratio
    pub fn buildProjectionMatrix(self: *const Camera, aspect_ratio: f32) [16]f32 {
        return switch (self.projection_mode) {
            .perspective => perspectiveMatrix(self.fov, aspect_ratio, self.near_clip, self.far_clip),
            .orthographic => orthographicMatrix(self.ortho_size, aspect_ratio, self.near_clip, self.far_clip),
        };
    }

    /// Build the view matrix from camera transform
    pub fn buildViewMatrix(self: *const Camera) [16]f32 {
        // Simple translation-only view matrix (camera looks down -Z axis)
        // View matrix = inverse of camera transform
        // For translation-only: just negate the position
        const pos = self.transform.position;
        return .{
            1.0, 0.0, 0.0, 0.0,
            0.0, 1.0, 0.0, 0.0,
            0.0, 0.0, 1.0, 0.0,
            -pos[0], -pos[1], -pos[2], 1.0,
        };
    }

    /// Set projection mode to perspective
    pub fn setPerspective(self: *Camera, fov_degrees: f32) void {
        self.projection_mode = .perspective;
        self.fov = fov_degrees;
    }

    /// Set projection mode to orthographic
    pub fn setOrthographic(self: *Camera, size: f32) void {
        self.projection_mode = .orthographic;
        self.ortho_size = size;
    }

    /// Set camera position
    pub fn setPosition(self: *Camera, x: f32, y: f32, z: f32) void {
        self.transform.position = .{ x, y, z };
    }

    /// Set camera rotation (Euler angles in radians)
    pub fn setRotation(self: *Camera, pitch: f32, yaw: f32, roll: f32) void {
        self.transform.rotation = .{ pitch, yaw, roll };
    }

    /// Look at a target position from current camera position
    pub fn lookAt(self: *Camera, target: [3]f32) void {
        // TODO: Implement lookAt
        _ = self;
        _ = target;
    }
};

/// Build a perspective projection matrix (right-handed, depth [0, 1])
/// fov_degrees: Field of view in degrees
/// aspect: Width / Height ratio
/// near: Near clipping plane
/// far: Far clipping plane
fn perspectiveMatrix(fov_degrees: f32, aspect: f32, near: f32, far: f32) [16]f32 {
    const fov_rad = fov_degrees * std.math.pi / 180.0;
    const tan_half_fov = @tan(fov_rad / 2.0);

    var mat = [_]f32{0.0} ** 16;

    // Column-major order - depth range [0, 1] (Vulkan-compatible)
    mat[0] = 1.0 / (aspect * tan_half_fov); // [0,0]
    mat[5] = 1.0 / tan_half_fov; // [1,1]
    mat[10] = far / (near - far); // [2,2]
    mat[11] = -1.0; // [2,3]
    mat[14] = -(far * near) / (far - near); // [3,2]

    return mat;
}

/// Build an orthographic projection matrix (right-handed, depth [0, 1])
/// size: Height of the view volume in world units (width calculated from aspect)
/// aspect: Width / Height ratio
/// near: Near clipping plane
/// far: Far clipping plane
fn orthographicMatrix(size: f32, aspect: f32, near: f32, far: f32) [16]f32 {
    const height = size;
    const width = size * aspect;
    const left = -width / 2.0;
    const right = width / 2.0;
    const bottom = -height / 2.0;
    const top = height / 2.0;

    var mat = [_]f32{0.0} ** 16;

    // Column-major order - depth range [0, 1] (Vulkan-compatible)
    mat[0] = 2.0 / (right - left); // [0,0]
    mat[5] = 2.0 / (top - bottom); // [1,1]
    mat[10] = 1.0 / (near - far); // [2,2]
    mat[12] = -(right + left) / (right - left); // [3,0]
    mat[13] = -(top + bottom) / (top - bottom); // [3,1]
    mat[14] = near / (near - far); // [3,2]
    mat[15] = 1.0; // [3,3]

    return mat;
}

test "camera perspective matrix" {
    var camera = Camera{};
    camera.setPerspective(60.0);
    const proj = camera.buildProjectionMatrix(16.0 / 9.0);
    // Just verify it doesn't crash
    _ = proj;
}

test "camera orthographic matrix" {
    var camera = Camera{};
    camera.setOrthographic(10.0);
    const proj = camera.buildProjectionMatrix(16.0 / 9.0);
    // Just verify it doesn't crash
    _ = proj;
}
