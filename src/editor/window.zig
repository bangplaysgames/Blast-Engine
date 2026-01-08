const std = @import("std");
const dvui = @import("dvui");
const SDLBackend = @import("sdl-backend");

pub const Window = struct {
    backend: SDLBackend,
    window: dvui.Window,
    allocator: std.mem.Allocator,

    /// Get access to the SDL backend for direct rendering
    pub fn getBackend(self: *Window) *SDLBackend {
        return &self.backend;
    }

    pub fn init(allocator: std.mem.Allocator, title: [:0]const u8, width: u32, height: u32) !*Window {
        const win = try allocator.create(Window);
        errdefer allocator.destroy(win);

        win.allocator = allocator;

        // Initialize SDL3GPU backend (creates and owns OS window)
        win.backend = try SDLBackend.initWindow(.{
            .allocator = allocator,
            .size = .{ .w = @floatFromInt(width), .h = @floatFromInt(height) },
            .min_size = .{ .w = 800.0, .h = 600.0 },
            .vsync = false, // Disable vsync for benchmarking
            .title = title,
        });
        errdefer win.backend.deinit();

        // Initialize dvui Window (maps onto a single OS window)
        win.window = try dvui.Window.init(@src(), allocator, win.backend.backend(), .{
            .theme = switch (win.backend.preferredColorScheme() orelse .light) {
                .light => dvui.Theme.builtin.adwaita_light,
                .dark => dvui.Theme.builtin.adwaita_dark,
            },
        });

        return win;
    }

    pub fn deinit(self: *Window) void {
        self.window.deinit();
        self.backend.deinit();
        self.allocator.destroy(self);
    }

    pub fn beginFrame(self: *Window) !void {
        // Begin dvui frame - pass 'false' to beginWait to not wait for events
        // This ensures continuous rendering for animations
        const nstime = self.window.beginWait(false);
        try self.window.begin(nstime);
    }

    pub fn processEvents(self: *Window) !void {
        // Send all SDL events to dvui for processing
        _ = try self.backend.addAllEvents(&self.window);
    }

    pub fn shouldClose(self: *Window) bool {
        _ = self;
        // Check for window close or quit events
        for (dvui.events()) |*e| {
            if (e.evt == .window and e.evt.window.action == .close) return true;
            if (e.evt == .app and e.evt.app.action == .quit) return true;
        }
        return false;
    }

    pub fn endFrame(self: *Window) !void {
        // End dvui frame
        _ = try self.window.end(.{});

        // Cursor management
        try self.backend.setCursor(self.window.cursorRequested());
        try self.backend.textInputRect(self.window.textInputRequested());

        // Render frame to OS
        try self.backend.renderPresent();

        // Don't wait for events - poll immediately for continuous rendering
        // This ensures smooth animation
        _ = try self.backend.waitEventTimeout(0);
    }
};
