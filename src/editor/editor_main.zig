const std = @import("std");
const core = @import("core");
const dvui = @import("dvui");
const build_options = @import("build_options");
const Window = @import("window.zig").Window;
const Viewport3D = @import("viewport.zig").Viewport3D;
const SDLBackend = @import("sdl-backend");

const RendererType = enum {
    software,
    sdl_gpu,
};

const EditorState = struct {
    allocator: std.mem.Allocator,
    current_renderer_type: RendererType,
    software_renderer: ?core.rendering.Renderer,
    sdl_gpu_renderer: ?core.rendering.Renderer,
    fps: u32,
    window: ?*Window,

    fn init(allocator: std.mem.Allocator) !EditorState {
        return EditorState{
            .allocator = allocator,
            .current_renderer_type = .software,
            .software_renderer = null,
            .sdl_gpu_renderer = null,
            .fps = 0,
            .window = null,
        };
    }

    fn deinit(self: *EditorState) void {
        if (self.software_renderer) |r| r.deinit();
        if (self.sdl_gpu_renderer) |r| r.deinit();
    }

    fn getCurrentRenderer(self: *EditorState) ?core.rendering.Renderer {
        return switch (self.current_renderer_type) {
            .software => self.software_renderer,
            .sdl_gpu => self.sdl_gpu_renderer,
        };
    }

    fn switchRenderer(self: *EditorState, renderer_type: RendererType, width: u32, height: u32) !void {
        // Create the renderer if it doesn't exist
        switch (renderer_type) {
            .software => {
                if (self.software_renderer == null) {
                    std.log.info("Creating software renderer ({} x {})...", .{width, height});
                    const SoftwareRenderer = @import("core").rendering.SoftwareRenderer;
                    const sw = try SoftwareRenderer.init(self.allocator, width, height);
                    self.software_renderer = sw.renderer();
                }
            },
            .sdl_gpu => {
                if (self.sdl_gpu_renderer == null) {
                    if (self.window == null) return error.WindowNotAvailable;
                    const device = self.window.?.getBackend().device;
                    std.log.info("Creating SDL3GPU renderer ({} x {})...", .{width, height});
                    const SDLGPURenderer = core.sdl_gpu_renderer.SDLGPURenderer;
                    const gpu = try SDLGPURenderer.init(self.allocator, device, width, height);
                    self.sdl_gpu_renderer = gpu.renderer();
                }
            },
        }

        self.current_renderer_type = renderer_type;
        std.log.info("Switched to {s} renderer", .{@tagName(renderer_type)});
    }
};

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    std.log.info("=== Blast Engine Editor ===", .{});
    std.log.info("Build mode: {s}", .{@tagName(build_options.build_mode)});

    // Initialize core systems
    try core.init(allocator);
    defer core.deinit();

    // Create main editor window
    const window = try Window.init(allocator, "Blast Engine Editor", 1280, 720);
    defer window.deinit();

    std.log.info("Editor window created, entering main loop...", .{});

    // Create scene
    var scene = try core.scene.Scene.init(allocator);
    defer scene.deinit();
    scene.camera.setPosition(0.0, 0.0, 5.0); // Move camera back

    // Create editor state with runtime renderer management
    var editor_state = try EditorState.init(allocator);
    defer editor_state.deinit();

    // Store window pointer for SDL3GPU renderer access
    editor_state.window = window;

    // Start with software renderer (more mature)
    try editor_state.switchRenderer(.software, 512, 512);

    // Create viewport and assign scene
    var viewport = Viewport3D{
        .renderer = editor_state.getCurrentRenderer(),
        .scene = &scene,
    };

    // Use nanosecond precision for delta time
    var last_time = std.time.nanoTimestamp();
    var frame_count: u32 = 0;
    var fps_timer: f64 = 0.0;

    // Main event loop
    while (true) {
        // Calculate delta time in seconds using nanosecond precision
        const current_time = std.time.nanoTimestamp();
        const delta_time = @as(f32, @floatFromInt(current_time - last_time)) / 1_000_000_000.0;
        last_time = current_time;

        // FPS counter
        frame_count += 1;
        fps_timer += delta_time;
        if (fps_timer >= 1.0) {
            editor_state.fps = frame_count;
            frame_count = 0;
            fps_timer = 0.0;
        }

        // Update scene
        scene.update(delta_time);

        // Begin frame
        try window.beginFrame();

        // Process SDL events
        try window.processEvents();

        // Check for close
        if (window.shouldClose()) break;

        // Update viewport renderer from editor state
        viewport.renderer = editor_state.getCurrentRenderer();

        // Render editor UI with viewport and scene
        try renderEditorUI(&viewport, &scene, &editor_state, delta_time);

        // End frame and present
        try window.endFrame();
    }

    std.log.info("Editor shutting down...", .{});
}

fn renderEditorUI(viewport: *Viewport3D, scene: *core.scene.Scene, editor_state: *EditorState, delta_time: f32) !void {
    // Main container with window styling to prevent flickering
    {
        var vbox = dvui.box(@src(), .{ .dir = .vertical }, .{ .style = .window, .background = true, .expand = .both });
        defer vbox.deinit();

        // Header
        dvui.label(@src(), "Blast Engine Editor", .{}, .{ .font = .{ .size = 24 } });

        // Renderer selection controls
        {
            var hbox = dvui.box(@src(), .{ .dir = .horizontal }, .{});
            defer hbox.deinit();

            dvui.label(@src(), "Renderer:", .{}, .{});

            // Software renderer button
            if (dvui.button(@src(), "Software", .{}, .{
                .color_fill = if (editor_state.current_renderer_type == .software)
                    dvui.Color{ .r = 0x40, .g = 0x80, .b = 0xFF }
                else
                    dvui.Color{ .r = 0x40, .g = 0x40, .b = 0x40 },
            })) {
                editor_state.switchRenderer(.software, viewport.width, viewport.height) catch |err| {
                    std.log.err("Failed to switch to software renderer: {}", .{err});
                };
            }

            // SDL3GPU renderer button
            if (dvui.button(@src(), "SDL3GPU", .{}, .{
                .color_fill = if (editor_state.current_renderer_type == .sdl_gpu)
                    dvui.Color{ .r = 0x40, .g = 0xFF, .b = 0x40 }
                else
                    dvui.Color{ .r = 0x40, .g = 0x40, .b = 0x40 },
            })) {
                editor_state.switchRenderer(.sdl_gpu, viewport.width, viewport.height) catch |err| {
                    std.log.err("Failed to switch to SDL3GPU renderer: {}", .{err});
                };
            }

            // FPS display
            if (editor_state.fps > 0) {
                dvui.label(@src(), "FPS: {d:>3}", .{editor_state.fps}, .{
                    .color_text = dvui.Color{ .r = 0xFF, .g = 0xFF, .b = 0xFF },
                    .font = .{ .size = 14 },
                });
            } else {
                dvui.label(@src(), "FPS: ---", .{}, .{
                    .color_text = dvui.Color{ .r = 0xFF, .g = 0xFF, .b = 0xFF },
                    .font = .{ .size = 14 },
                });
            }
        }

        // Camera projection mode controls
        {
            var hbox = dvui.box(@src(), .{ .dir = .horizontal }, .{});
            defer hbox.deinit();

            dvui.label(@src(), "Projection:", .{}, .{});

            if (dvui.button(@src(), "Perspective", .{}, .{
                .color_fill = if (scene.camera.projection_mode == .perspective)
                    dvui.Color{ .r = 0x40, .g = 0x80, .b = 0xFF }
                else
                    dvui.Color{ .r = 0x40, .g = 0x40, .b = 0x40 },
            })) {
                scene.camera.setPerspective(60.0);
                std.log.info("Switched to Perspective projection", .{});
            }

            if (dvui.button(@src(), "Orthographic", .{}, .{
                .color_fill = if (scene.camera.projection_mode == .orthographic)
                    dvui.Color{ .r = 0xFF, .g = 0x40, .b = 0xFF }
                else
                    dvui.Color{ .r = 0x40, .g = 0x40, .b = 0x40 },
            })) {
                scene.camera.setOrthographic(10.0);
                std.log.info("Switched to Orthographic projection", .{});
            }

            // Display current mode info
            switch (scene.camera.projection_mode) {
                .perspective => {
                    dvui.label(@src(), "  |  FOV: 60°", .{}, .{
                        .color_text = dvui.Color{ .r = 0x88, .g = 0x88, .b = 0x88 },
                    });
                },
                .orthographic => {
                    dvui.label(@src(), "  |  Size: 10 units", .{}, .{
                        .color_text = dvui.Color{ .r = 0x88, .g = 0x88, .b = 0x88 },
                    });
                },
            }
        }

        // Viewport area
        var scroll = dvui.scrollArea(@src(), .{}, .{ .expand = .both });
        defer scroll.deinit();

        // Render 3D viewport inside the scroll area
        try viewport.render(delta_time);
    }
}
