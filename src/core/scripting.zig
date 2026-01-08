const std = @import("std");

/// Scripting system - Lua and Zig hot-reload support
pub const ScriptingEngine = struct {
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) !*ScriptingEngine {
        const engine = try allocator.create(ScriptingEngine);
        engine.* = .{
            .allocator = allocator,
        };
        return engine;
    }

    pub fn deinit(self: *ScriptingEngine) void {
        self.allocator.destroy(self);
    }

    pub fn executeScript(self: *ScriptingEngine, script: []const u8) !void {
        _ = self;
        _ = script;
        // TODO: Implement Lua execution
    }
};

test "scripting engine" {
    const allocator = std.testing.allocator;

    const engine = try ScriptingEngine.init(allocator);
    defer engine.deinit();

    try engine.executeScript("print('Hello from Lua')");
}
