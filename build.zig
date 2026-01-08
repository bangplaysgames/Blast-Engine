const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    // Default to ReleaseFast for better performance
    const optimize = b.standardOptimizeOption(.{
        .preferred_optimize_mode = .ReleaseFast,
    });

    // Build options
    const build_mode = b.option(
        enum { editor, game },
        "mode",
        "Build mode: editor (full IDE) or game (runtime only)",
    ) orelse .editor;

    const renderer = b.option(
        enum { software, vulkan, d3d11, d3d12 },
        "renderer",
        "Renderer backend: software (CPU rasterizer), vulkan, d3d11, or d3d12",
    ) orelse .software;

    // ============================================================
    // Dependencies
    // ============================================================

    // DVUI - UI framework with SDL3GPU backend
    const dvui_dep = b.dependency("dvui", .{
        .target = target,
        .optimize = optimize,
        .backend = .sdl3gpu,
    });
    const dvui_mod = dvui_dep.module("dvui_sdl3gpu");
    const sdl_backend_mod = dvui_dep.module("sdl3");

    // Lua scripting
    const zlua_dep = b.dependency("zlua", .{
        .target = target,
        .optimize = optimize,
        .lang = .lua54, // Use Lua 5.4
    });
    const zlua_mod = zlua_dep.module("zlua");

    // TODO: Vulkan will be implemented via raw C bindings
    // vulkan-zig requires Zig 0.16+, but DVUI requires 0.15.x
    // We'll link to the Vulkan C library directly once we implement the renderer

    // ============================================================
    // Core Module - shared between editor and game
    // ============================================================

    const core_mod = b.addModule("core", .{
        .root_source_file = b.path("src/core/core.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Add Vulkan include paths for C imports (needed by vulkan_c.zig)
    if (target.result.os.tag == .windows) {
        core_mod.addIncludePath(.{ .cwd_relative = "C:/VulkanSDK/1.4.321.1/Include" });
    }

    // Add dependencies to core
    core_mod.addImport("dvui", dvui_mod);
    core_mod.addImport("ziglua", zlua_mod);
    core_mod.addImport("sdl-backend", sdl_backend_mod); // For SDL3GPU renderer
    // TODO: Will add raw Vulkan C bindings when implementing renderer
    // core_mod.addImport("vulkan", vulkan_mod);

    // Add build options to core
    const core_options = b.addOptions();
    core_options.addOption(@TypeOf(renderer), "renderer", renderer);
    core_mod.addImport("build_options", core_options.createModule());

    // ============================================================
    // Build executable based on mode
    // ============================================================

    const exe_name = if (build_mode == .editor) "BlastEditor" else "BlastGame";
    const root_source = if (build_mode == .editor)
        b.path("src/editor/editor_main.zig")
    else
        b.path("src/game/game_main.zig");

    const exe = b.addExecutable(.{
        .name = exe_name,
        .root_module = b.createModule(.{
            .root_source_file = root_source,
            .target = target,
            .optimize = optimize,
        }),
    });

    // Add core module to executable
    exe.root_module.addImport("core", core_mod);
    exe.root_module.addImport("dvui", dvui_mod);
    exe.root_module.addImport("sdl-backend", sdl_backend_mod);
    exe.root_module.addImport("ziglua", zlua_mod);
    // TODO: Will add raw Vulkan C bindings when implementing renderer
    // exe.root_module.addImport("vulkan", vulkan_mod);

    // Add build options to executable
    const exe_options = b.addOptions();
    exe_options.addOption(@TypeOf(build_mode), "build_mode", build_mode);
    exe_options.addOption(@TypeOf(renderer), "renderer", renderer);
    exe.root_module.addImport("build_options", exe_options.createModule());

    // Link system libraries based on platform
    if (target.result.os.tag == .windows) {
        exe.linkSystemLibrary("user32");
        exe.linkSystemLibrary("gdi32");
        exe.linkSystemLibrary("opengl32");

        // Vulkan SDK paths
        exe.addLibraryPath(.{ .cwd_relative = "C:/VulkanSDK/1.4.321.1/Lib" });
        exe.addIncludePath(.{ .cwd_relative = "C:/VulkanSDK/1.4.321.1/Include" });
        exe.linkSystemLibrary("vulkan-1");

        if (renderer == .d3d11 or renderer == .d3d12) {
            exe.linkSystemLibrary("d3d11");
            exe.linkSystemLibrary("dxgi");
            if (renderer == .d3d12) {
                exe.linkSystemLibrary("d3d12");
            }
        }
    } else if (target.result.os.tag == .linux) {
        exe.linkSystemLibrary("X11");
        exe.linkSystemLibrary("GL");
        exe.linkSystemLibrary("vulkan");
    } else if (target.result.os.tag.isDarwin()) {
        exe.linkSystemLibrary("Cocoa");
        exe.linkSystemLibrary("OpenGL");
        exe.linkSystemLibrary("Metal");
        exe.linkSystemLibrary("vulkan"); // Via MoltenVK
    }

    exe.linkLibC();

    b.installArtifact(exe);

    // ============================================================
    // Run command
    // ============================================================

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());

    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    const run_step = b.step("run", "Run the application");
    run_step.dependOn(&run_cmd.step);

    // ============================================================
    // Convenience build steps
    // ============================================================

    const editor_step = b.step("editor", "Build and run the editor");
    editor_step.dependOn(&run_cmd.step);

    const game_step = b.step("game", "Build and run the game");
    game_step.dependOn(&run_cmd.step);

    // ============================================================
    // Tests
    // ============================================================

    const core_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/core/core.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    core_tests.root_module.addImport("dvui", dvui_mod);
    core_tests.root_module.addImport("ziglua", zlua_mod);
    // TODO: Will add raw Vulkan C bindings when implementing renderer
    // core_tests.root_module.addImport("vulkan", vulkan_mod);

    const run_core_tests = b.addRunArtifact(core_tests);

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_core_tests.step);
}
