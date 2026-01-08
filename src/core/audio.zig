const std = @import("std");

/// Audio system - handles sound playback via SDL3
pub const AudioSystem = struct {
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) !*AudioSystem {
        const system = try allocator.create(AudioSystem);
        system.* = .{
            .allocator = allocator,
        };
        return system;
    }

    pub fn deinit(self: *AudioSystem) void {
        self.allocator.destroy(self);
    }

    pub fn playSound(self: *AudioSystem, sound_id: u32) void {
        _ = self;
        _ = sound_id;
        // TODO: Implement audio playback
    }
};

test "audio system" {
    const allocator = std.testing.allocator;

    const audio = try AudioSystem.init(allocator);
    defer audio.deinit();

    audio.playSound(0);
}
