const std = @import("std");

/// Input system - handles keyboard, mouse, gamepad, touch
pub const InputSystem = struct {
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) !*InputSystem {
        const system = try allocator.create(InputSystem);
        system.* = .{
            .allocator = allocator,
        };
        return system;
    }

    pub fn deinit(self: *InputSystem) void {
        self.allocator.destroy(self);
    }

    pub fn update(self: *InputSystem) void {
        _ = self;
        // Process input events
    }
};

test "input system" {
    const allocator = std.testing.allocator;

    const input = try InputSystem.init(allocator);
    defer input.deinit();

    input.update();
}
