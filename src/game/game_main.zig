const std = @import("std");
const core = @import("core");
const build_options = @import("build_options");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    std.log.info("=== Blast Engine Game ===", .{});
    std.log.info("Build mode: {s}", .{@tagName(build_options.build_mode)});
    std.log.info("Renderer: {s}", .{@tagName(build_options.renderer)});

    // Initialize core systems
    try core.init(allocator);
    defer core.deinit();

    std.log.info("Game started successfully!", .{});
    std.log.info("Press Ctrl+C to exit", .{});

    // TODO: Load game scene
    // TODO: Enter main game loop

    // For now, just wait for a moment to verify everything loads
    std.Thread.sleep(1 * std.time.ns_per_s);

    std.log.info("Game shutting down...", .{});
}
