# Blast Engine

A cross-platform game development engine built in Zig with a Unity-like integrated development environment.

## Project Status

✅ **Initial Setup Complete** - Basic project structure and build system working!

## Quick Start

### Prerequisites
- Zig 0.15.2 or newer (using anyzig)
- Windows/Linux/macOS

### Building

**Editor Mode** (full IDE):
```bash
zig build
# or explicitly
zig build -Dmode=editor
```

**Game Mode** (runtime only):
```bash
zig build -Dmode=game
```

**Run the Editor:**
```bash
zig build run
```

**Run the Game:**
```bash
zig build run -Dmode=game
```

**Run Tests:**
```bash
zig build test
```

### Build Options

- `-Dmode=<editor|game>` - Build mode (default: editor)
- `-Drenderer=<vulkan|d3d11|d3d12>` - Renderer backend (default: vulkan)
- `-Dtarget=<target>` - Cross-compilation target
- `-Doptimize=<Debug|ReleaseSafe|ReleaseFast|ReleaseSmall>` - Optimization level

## Project Structure

```
blast-engine/
├── build.zig              # Build configuration
├── build.zig.zon          # Dependencies
├── src/
│   ├── core/             # Core engine layer (shared)
│   │   ├── core.zig      # Core entry point
│   │   ├── rendering.zig # Renderer abstraction
│   │   ├── ecs.zig       # Entity Component System
│   │   ├── input.zig     # Input system
│   │   ├── assets.zig    # Asset management
│   │   ├── audio.zig     # Audio system
│   │   └── scripting.zig # Lua/Zig scripting
│   ├── editor/           # Editor layer (excluded from game builds)
│   │   └── editor_main.zig
│   └── game/             # Game layer (user content)
│       └── game_main.zig
└── README.md
```

## Architecture

### Layers

1. **Core Layer** (`src/core/`)
   - Shared foundation for rendering, input, ECS, assets, physics, audio, scripting
   - Renderer-agnostic API supporting Vulkan and Direct3D 11/12
   - Used by both editor and exported games

2. **Editor Layer** (`src/editor/`)
   - DVUI-based tools for scene editing, asset management, and previews
   - Completely excluded from game builds via conditional compilation
   - Only included when building with `-Dmode=editor`

3. **Game Layer** (`src/game/`)
   - User-defined content (scenes, scripts, prefabs)
   - Runs on core layer
   - Packaged into standalone executables for distribution

### Build Modes

- **Editor Mode**: Builds `BlastEditor.exe` with full IDE capabilities
- **Game Mode**: Builds `BlastGame.exe` with only core + game layers (no editor overhead)

## Current Implementation Status

### ✅ Completed
- [x] Basic project structure
- [x] Build system with editor/game modes
- [x] Core module system
- [x] Placeholder systems (ECS, rendering, input, assets, audio, scripting)
- [x] Separate editor and game entry points
- [x] Renderer backend selection (build-time)
- [x] Basic tests

### 🚧 To Do (Next Steps)
- [ ] Implement basic rendering (via raw Vulkan C bindings or OpenGL)
- [ ] Implement archetype-based ECS
- [ ] Create basic editor UI with DVUI
- [ ] Add window management with SDL3
- [ ] Implement asset loading
- [ ] Add Lua scripting integration
- [ ] Build simple demo scene

## Dependencies

### ✅ Currently Integrated

- **DVUI (SDL3 backend)** - UI framework for editor and game UI - Working!
- **ziglua (Lua 5.4)** - Lua scripting engine - Working!
- **SDL3** - Audio, windowing, input (via DVUI backend) - Working!

### ⚠️ Dependency Compatibility Notes

- **vulkan-zig** - Requires Zig 0.16+, but DVUI requires Zig 0.15.x
  - **Solution**: Using raw Vulkan C bindings instead of vulkan-zig
  - We'll link directly to the Vulkan C library when implementing the renderer
  - Not a blocker - gives us more control over the Vulkan implementation

### 📋 To Add Later

- **zig-tree-sitter** - Syntax highlighting for code editor
- **stb** - Image loading
- Direct Vulkan C bindings (as alternative to vulkan-zig)

## Design Goals

- Unity-like user experience with WYSIWYG editing
- High performance via Zig's safety and optimization
- Multi-platform: Desktop (Windows/Linux/macOS), Mobile (Android/iOS), Consoles
- Renderer flexibility: Vulkan (primary) and D3D11/12 (Windows)
- Hybrid scripting: Lua (live parsing) and Zig (hot-reloading)

## License

TBD

## Contributing

Project in early development. More info coming soon.
