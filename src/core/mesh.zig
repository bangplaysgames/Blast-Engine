const std = @import("std");

/// 3D Vertex with position and color
pub const Vertex = struct {
    pos: [3]f32,
    color: [3]f32,
};

/// Triangle face (indices into vertex array)
pub const Face = struct {
    indices: [3]u32,
};

/// Primitive mesh types available for creation
pub const PrimitiveType = enum {
    cube,
    sphere,
    cylinder,
    plane,
    capsule,
};

/// 3D Mesh
pub const Mesh = struct {
    vertices: []const Vertex,
    faces: []const Face,

    /// Create a primitive mesh of the specified type
    pub fn createPrimitive(allocator: std.mem.Allocator, primitive_type: PrimitiveType) !Mesh {
        return switch (primitive_type) {
            .cube => createCube(allocator),
            .sphere => createSphere(allocator, 16, 12), // Default subdivision
            .cylinder => createCylinder(allocator, 16), // Default segments
            .plane => createPlane(allocator),
            .capsule => createCapsule(allocator, 16),
        };
    }

    /// Create a cube mesh with colored faces (24 vertices, 4 per face for solid colors)
    pub fn createCube(allocator: std.mem.Allocator) !Mesh {
        // 24 vertices (4 per face, 6 faces) - each face has its own color
        const vertices = try allocator.alloc(Vertex, 24);

        // Front face (Z = -1) - Red
        vertices[0] = .{ .pos = .{ -1.0, -1.0, -1.0 }, .color = .{ 1.0, 0.0, 0.0 } };
        vertices[1] = .{ .pos = .{ 1.0, -1.0, -1.0 }, .color = .{ 1.0, 0.0, 0.0 } };
        vertices[2] = .{ .pos = .{ 1.0, 1.0, -1.0 }, .color = .{ 1.0, 0.0, 0.0 } };
        vertices[3] = .{ .pos = .{ -1.0, 1.0, -1.0 }, .color = .{ 1.0, 0.0, 0.0 } };

        // Back face (Z = +1) - Green
        vertices[4] = .{ .pos = .{ 1.0, -1.0, 1.0 }, .color = .{ 0.0, 1.0, 0.0 } };
        vertices[5] = .{ .pos = .{ -1.0, -1.0, 1.0 }, .color = .{ 0.0, 1.0, 0.0 } };
        vertices[6] = .{ .pos = .{ -1.0, 1.0, 1.0 }, .color = .{ 0.0, 1.0, 0.0 } };
        vertices[7] = .{ .pos = .{ 1.0, 1.0, 1.0 }, .color = .{ 0.0, 1.0, 0.0 } };

        // Left face (X = -1) - Blue
        vertices[8] = .{ .pos = .{ -1.0, -1.0, 1.0 }, .color = .{ 0.0, 0.0, 1.0 } };
        vertices[9] = .{ .pos = .{ -1.0, -1.0, -1.0 }, .color = .{ 0.0, 0.0, 1.0 } };
        vertices[10] = .{ .pos = .{ -1.0, 1.0, -1.0 }, .color = .{ 0.0, 0.0, 1.0 } };
        vertices[11] = .{ .pos = .{ -1.0, 1.0, 1.0 }, .color = .{ 0.0, 0.0, 1.0 } };

        // Right face (X = +1) - Yellow
        vertices[12] = .{ .pos = .{ 1.0, -1.0, -1.0 }, .color = .{ 1.0, 1.0, 0.0 } };
        vertices[13] = .{ .pos = .{ 1.0, -1.0, 1.0 }, .color = .{ 1.0, 1.0, 0.0 } };
        vertices[14] = .{ .pos = .{ 1.0, 1.0, 1.0 }, .color = .{ 1.0, 1.0, 0.0 } };
        vertices[15] = .{ .pos = .{ 1.0, 1.0, -1.0 }, .color = .{ 1.0, 1.0, 0.0 } };

        // Top face (Y = +1) - Cyan
        vertices[16] = .{ .pos = .{ -1.0, 1.0, -1.0 }, .color = .{ 0.0, 1.0, 1.0 } };
        vertices[17] = .{ .pos = .{ 1.0, 1.0, -1.0 }, .color = .{ 0.0, 1.0, 1.0 } };
        vertices[18] = .{ .pos = .{ 1.0, 1.0, 1.0 }, .color = .{ 0.0, 1.0, 1.0 } };
        vertices[19] = .{ .pos = .{ -1.0, 1.0, 1.0 }, .color = .{ 0.0, 1.0, 1.0 } };

        // Bottom face (Y = -1) - Magenta
        vertices[20] = .{ .pos = .{ -1.0, -1.0, 1.0 }, .color = .{ 1.0, 0.0, 1.0 } };
        vertices[21] = .{ .pos = .{ 1.0, -1.0, 1.0 }, .color = .{ 1.0, 0.0, 1.0 } };
        vertices[22] = .{ .pos = .{ 1.0, -1.0, -1.0 }, .color = .{ 1.0, 0.0, 1.0 } };
        vertices[23] = .{ .pos = .{ -1.0, -1.0, -1.0 }, .color = .{ 1.0, 0.0, 1.0 } };

        // 12 triangles (2 per face, 6 faces)
        const faces = try allocator.alloc(Face, 12);

        // Front face
        faces[0] = .{ .indices = .{ 0, 1, 2 } };
        faces[1] = .{ .indices = .{ 0, 2, 3 } };

        // Back face
        faces[2] = .{ .indices = .{ 4, 5, 6 } };
        faces[3] = .{ .indices = .{ 4, 6, 7 } };

        // Left face
        faces[4] = .{ .indices = .{ 8, 9, 10 } };
        faces[5] = .{ .indices = .{ 8, 10, 11 } };

        // Right face
        faces[6] = .{ .indices = .{ 12, 13, 14 } };
        faces[7] = .{ .indices = .{ 12, 14, 15 } };

        // Top face
        faces[8] = .{ .indices = .{ 16, 17, 18 } };
        faces[9] = .{ .indices = .{ 16, 18, 19 } };

        // Bottom face
        faces[10] = .{ .indices = .{ 20, 21, 22 } };
        faces[11] = .{ .indices = .{ 20, 22, 23 } };

        return .{
            .vertices = vertices,
            .faces = faces,
        };
    }

    /// Create a plane mesh (flat quad on XZ plane)
    pub fn createPlane(allocator: std.mem.Allocator) !Mesh {
        const vertices = try allocator.alloc(Vertex, 4);
        vertices[0] = .{ .pos = .{ -1.0, 0.0, -1.0 }, .color = .{ 0.8, 0.8, 0.8 } };
        vertices[1] = .{ .pos = .{ 1.0, 0.0, -1.0 }, .color = .{ 0.8, 0.8, 0.8 } };
        vertices[2] = .{ .pos = .{ 1.0, 0.0, 1.0 }, .color = .{ 0.8, 0.8, 0.8 } };
        vertices[3] = .{ .pos = .{ -1.0, 0.0, 1.0 }, .color = .{ 0.8, 0.8, 0.8 } };

        const faces = try allocator.alloc(Face, 2);
        faces[0] = .{ .indices = .{ 0, 1, 2 } };
        faces[1] = .{ .indices = .{ 0, 2, 3 } };

        return .{ .vertices = vertices, .faces = faces };
    }

    /// Create a sphere mesh using UV sphere generation
    pub fn createSphere(allocator: std.mem.Allocator, segments: u32, rings: u32) !Mesh {
        const vertex_count = (segments + 1) * (rings + 1);
        const vertices = try allocator.alloc(Vertex, vertex_count);

        // Generate vertices
        var vertex_idx: u32 = 0;
        var ring: u32 = 0;
        while (ring <= rings) : (ring += 1) {
            const phi = @as(f32, @floatFromInt(ring)) / @as(f32, @floatFromInt(rings)) * std.math.pi;
            const sin_phi = @sin(phi);
            const cos_phi = @cos(phi);

            var seg: u32 = 0;
            while (seg <= segments) : (seg += 1) {
                const theta = @as(f32, @floatFromInt(seg)) / @as(f32, @floatFromInt(segments)) * 2.0 * std.math.pi;
                const sin_theta = @sin(theta);
                const cos_theta = @cos(theta);

                const x = sin_phi * cos_theta;
                const y = cos_phi;
                const z = sin_phi * sin_theta;

                // Color based on height
                const color_value = (y + 1.0) * 0.5;
                vertices[vertex_idx] = .{
                    .pos = .{ x, y, z },
                    .color = .{ color_value, 0.5, 1.0 - color_value },
                };
                vertex_idx += 1;
            }
        }

        // Generate faces
        const face_count = segments * rings * 2;
        const faces = try allocator.alloc(Face, face_count);
        var face_idx: u32 = 0;

        ring = 0;
        while (ring < rings) : (ring += 1) {
            var seg: u32 = 0;
            while (seg < segments) : (seg += 1) {
                const current = ring * (segments + 1) + seg;
                const next = current + segments + 1;

                faces[face_idx] = .{ .indices = .{ current, next, current + 1 } };
                face_idx += 1;
                faces[face_idx] = .{ .indices = .{ current + 1, next, next + 1 } };
                face_idx += 1;
            }
        }

        return .{ .vertices = vertices, .faces = faces };
    }

    /// Create a cylinder mesh
    pub fn createCylinder(allocator: std.mem.Allocator, segments: u32) !Mesh {
        const vertex_count = segments * 4 + 2; // Side vertices + 2 center vertices for caps
        const vertices = try allocator.alloc(Vertex, vertex_count);

        // Generate side vertices (top and bottom rings)
        var seg: u32 = 0;
        while (seg < segments) : (seg += 1) {
            const theta = @as(f32, @floatFromInt(seg)) / @as(f32, @floatFromInt(segments)) * 2.0 * std.math.pi;
            const cos_t = @cos(theta);
            const sin_t = @sin(theta);

            // Bottom ring
            vertices[seg] = .{
                .pos = .{ cos_t, -1.0, sin_t },
                .color = .{ 0.3, 0.7, 0.3 },
            };
            // Top ring
            vertices[seg + segments] = .{
                .pos = .{ cos_t, 1.0, sin_t },
                .color = .{ 0.7, 0.3, 0.3 },
            };
            // Bottom cap vertices
            vertices[seg + segments * 2] = .{
                .pos = .{ cos_t, -1.0, sin_t },
                .color = .{ 0.5, 0.5, 0.5 },
            };
            // Top cap vertices
            vertices[seg + segments * 3] = .{
                .pos = .{ cos_t, 1.0, sin_t },
                .color = .{ 0.8, 0.8, 0.8 },
            };
        }

        // Center vertices for caps
        const bottom_center_idx = segments * 4;
        const top_center_idx = segments * 4 + 1;
        vertices[bottom_center_idx] = .{ .pos = .{ 0.0, -1.0, 0.0 }, .color = .{ 0.5, 0.5, 0.5 } };
        vertices[top_center_idx] = .{ .pos = .{ 0.0, 1.0, 0.0 }, .color = .{ 0.8, 0.8, 0.8 } };

        // Generate faces
        const face_count = segments * 4; // 2 per segment for sides, 1 per segment for each cap
        const faces = try allocator.alloc(Face, face_count);
        var face_idx: u32 = 0;

        seg = 0;
        while (seg < segments) : (seg += 1) {
            const next_seg = (seg + 1) % segments;

            // Side faces
            faces[face_idx] = .{ .indices = .{ seg, next_seg, seg + segments } };
            face_idx += 1;
            faces[face_idx] = .{ .indices = .{ next_seg, next_seg + segments, seg + segments } };
            face_idx += 1;

            // Bottom cap
            faces[face_idx] = .{ .indices = .{ bottom_center_idx, next_seg + segments * 2, seg + segments * 2 } };
            face_idx += 1;

            // Top cap
            faces[face_idx] = .{ .indices = .{ top_center_idx, seg + segments * 3, next_seg + segments * 3 } };
            face_idx += 1;
        }

        return .{ .vertices = vertices, .faces = faces };
    }

    /// Create a capsule mesh (cylinder with hemisphere caps)
    pub fn createCapsule(allocator: std.mem.Allocator, segments: u32) !Mesh {
        const rings_per_cap: u32 = 8;
        const vertex_count = segments * (2 + rings_per_cap * 2);
        const vertices = try allocator.alloc(Vertex, vertex_count);

        var vertex_idx: u32 = 0;

        // Bottom hemisphere
        var ring: u32 = 0;
        while (ring <= rings_per_cap) : (ring += 1) {
            const phi = std.math.pi * 0.5 + @as(f32, @floatFromInt(ring)) / @as(f32, @floatFromInt(rings_per_cap)) * std.math.pi * 0.5;
            const sin_phi = @sin(phi);
            const cos_phi = @cos(phi);
            const y_offset = cos_phi - 1.0;

            var seg: u32 = 0;
            while (seg < segments) : (seg += 1) {
                const theta = @as(f32, @floatFromInt(seg)) / @as(f32, @floatFromInt(segments)) * 2.0 * std.math.pi;
                const x = sin_phi * @cos(theta);
                const z = sin_phi * @sin(theta);

                vertices[vertex_idx] = .{
                    .pos = .{ x, y_offset, z },
                    .color = .{ 0.7, 0.5, 0.3 },
                };
                vertex_idx += 1;
            }
        }

        // Top hemisphere
        ring = 0;
        while (ring <= rings_per_cap) : (ring += 1) {
            const phi = @as(f32, @floatFromInt(ring)) / @as(f32, @floatFromInt(rings_per_cap)) * std.math.pi * 0.5;
            const sin_phi = @sin(phi);
            const cos_phi = @cos(phi);
            const y_offset = cos_phi + 1.0;

            var seg: u32 = 0;
            while (seg < segments) : (seg += 1) {
                const theta = @as(f32, @floatFromInt(seg)) / @as(f32, @floatFromInt(segments)) * 2.0 * std.math.pi;
                const x = sin_phi * @cos(theta);
                const z = sin_phi * @sin(theta);

                vertices[vertex_idx] = .{
                    .pos = .{ x, y_offset, z },
                    .color = .{ 0.3, 0.5, 0.7 },
                };
                vertex_idx += 1;
            }
        }

        // Generate faces (simplified - will connect all rings)
        const face_count = segments * rings_per_cap * 4;
        const faces = try allocator.alloc(Face, face_count);
        var face_idx: u32 = 0;

        // Connect bottom hemisphere rings
        ring = 0;
        while (ring < rings_per_cap) : (ring += 1) {
            var seg: u32 = 0;
            while (seg < segments) : (seg += 1) {
                const next_seg = (seg + 1) % segments;
                const current = ring * segments + seg;
                const next = (ring + 1) * segments + seg;
                const current_next = ring * segments + next_seg;
                const next_next = (ring + 1) * segments + next_seg;

                faces[face_idx] = .{ .indices = .{ current, next, current_next } };
                face_idx += 1;
                faces[face_idx] = .{ .indices = .{ current_next, next, next_next } };
                face_idx += 1;
            }
        }

        // Connect top hemisphere rings
        const top_start = segments * (rings_per_cap + 1);
        ring = 0;
        while (ring < rings_per_cap) : (ring += 1) {
            var seg: u32 = 0;
            while (seg < segments) : (seg += 1) {
                const next_seg = (seg + 1) % segments;
                const current = top_start + ring * segments + seg;
                const next = top_start + (ring + 1) * segments + seg;
                const current_next = top_start + ring * segments + next_seg;
                const next_next = top_start + (ring + 1) * segments + next_seg;

                faces[face_idx] = .{ .indices = .{ current, next, current_next } };
                face_idx += 1;
                faces[face_idx] = .{ .indices = .{ current_next, next, next_next } };
                face_idx += 1;
            }
        }

        return .{ .vertices = vertices, .faces = faces };
    }

    pub fn deinit(self: *Mesh, allocator: std.mem.Allocator) void {
        allocator.free(self.vertices);
        allocator.free(self.faces);
    }
};
