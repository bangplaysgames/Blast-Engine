const std = @import("std");

// Re-export core systems
pub const rendering = @import("rendering.zig");
pub const camera = @import("camera.zig");
pub const scene = @import("scene.zig");
pub const mesh = @import("mesh.zig");
pub const logging = @import("logging.zig");
pub const ecs = @import("ecs.zig");
pub const input = @import("input.zig");
pub const assets = @import("assets.zig");
pub const audio = @import("audio.zig");
pub const scripting = @import("scripting.zig");
pub const sdl_gpu_renderer = @import("sdl_gpu_renderer.zig");

// Version info
pub const version = std.SemanticVersion{
    .major = 0,
    .minor = 0,
    .patch = 1,
};

var core_logger: ?*logging.Logger = null;

/// Initialize the Blast Engine core systems
pub fn init(allocator: std.mem.Allocator) !void {
    // Initialize logging first
    core_logger = try logging.Logger.init(allocator, logging.getLogPath());

    logging.info("Blast Engine v{any} initializing...", .{version});
    logging.info("Log file: {s}", .{logging.getLogPath()});

    // Core initialization will happen here

    logging.info("Core systems initialized", .{});
}

/// Shutdown core systems
pub fn deinit() void {
    logging.info("Shutting down core systems...", .{});

    if (core_logger) |logger| {
        logger.flush();
        logger.deinit();
        core_logger = null;
    }
}

test "core init and deinit" {
    const allocator = std.testing.allocator;
    try init(allocator);
    deinit();
}
