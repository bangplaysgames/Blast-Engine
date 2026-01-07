# Blast Engine Design Document

## Version 1.0
**Date**: January 6, 2026  
**Authors**: Collaborative design based on project discussions  
**Purpose**: This document provides a comprehensive blueprint for Blast Engine, a cross-platform game development engine built in Zig. It outlines the architecture, features, and implementation strategies to create a Unity-like integrated development environment (IDE) with a shared core for editors and exported games. The design emphasizes modularity, performance, and renderer-agnostic abstractions to support multi-platform deployment and runtime flexibility.

## 1. Overview
Blast Engine is a game development engine designed for creating, editing, and deploying games across desktop, mobile, and console platforms. It adopts a layered architecture:
- **Core Layer**: Shared foundation for rendering, input, ECS, assets, physics, audio, and scripting. Renderer-agnostic API ensures compatibility with Vulkan and Direct3D 11/12 (D3D) where applicable.
- **Editor Layer**: DVUI-based tools for scene editing, asset management, and previews. Excluded from game builds.
- **Game Layer**: User-defined content (scenes, scripts, prefabs) that runs on core; previewed in editor and packaged for exports.

Key Goals:
- Unity-like user experience (UX) with WYSIWYG editing, detachable panels, and live previews.
- High performance via Zig's safety and optimization.
- Multi-platform support: Desktop (Windows/Linux/macOS), Mobile (Android/iOS), Consoles (Switch, PS5, Xbox via SDKs).
- Renderer flexibility: Vulkan (primary for cross-platform) and D3D11/12 (Windows-specific), with runtime switching in exported games via state-preserving relaunch.
- Scripting: Hybrid Lua (live parsing) and Zig (hot-reloading), cooked for exports.
- UI: Shared DVUI backend in core for editor tools and game HUDs, with 3D projections.

Dependencies: DVUI (UI), Mach (gamedev utils), zig-vulkan (Vulkan), zig-dx (D3D), zig-lua (Lua), SDL3 (audio/windowing fallbacks), stb_image/glTF (assets), tree-sitter (editor syntax).

## 2. Architecture
### 2.1 Layers
- **Core Layer** (`src/core/`): 
  - Handles runtime essentials: Rendering, input, ECS, assets, physics, audio, networking.
  - Renderer-agnostic API (detailed in Section 3).
  - Shared between editor previews and exported games for consistency.
  - Scripting engine embeds Lua and supports Zig plugins.
- **Editor Layer** (`src/editor/`): 
  - Builds on core + DVUI for UX elements: Panels, viewport, node editor, code editor.
  - Conditional compilation excludes this from game builds.
- **Game Layer** (`src/game/`): 
  - User projects import this as a template; contains scenes, scripts, assets.
  - Loaded dynamically in editor for previews; statically linked in exports.

Project Structure:
```
blast-engine/
├── build.zig          # Modes: editor, game; targets platforms
├── src/
│   ├── core/          # Renderer abstractions, ECS, etc.
│   ├── editor/        # DVUI panels, viewport, tools
│   └── game/          # User templates (e.g., example_scene.zig/lua)
├── deps/              # zig-vulkan, zig-dx, dvui, mach, zig-lua
├── examples/          # Sample projects
└── tools/             # Cooking scripts
```

Build Modes: `zig build editor` (full IDE), `zig build game` (core + game only).

### 2.2 Modularity and Abstractions
- All core systems use interfaces/abstract types (Zig's structs with function pointers or comptime generics) for extensibility.
- Platform abstractions: Conditional compilation for backends (e.g., Vulkan on Linux/Android, D3D on Windows).
- State Management: Serializable ECS and script states for saves, including renderer switches.

## 3. Rendering System
The rendering system is a cornerstone of the core layer, designed to be fully renderer-agnostic. This allows seamless integration across platforms and enables runtime switching between Vulkan and D3D11/12 in exported games.

### 3.1 Renderer Options
- **Vulkan**: Primary backend for all platforms (desktop, mobile via MoltenVK on iOS/macOS, Android). Chosen for modern features, performance, and cross-platform support.
- **Direct3D 11/12**: Windows-only alternatives for legacy hardware or specific optimizations. D3D12 for high-end, D3D11 as fallback.
- Fallbacks: OpenGL/ES via ANGLE for older devices; Raylib for rapid prototyping (editor only).

### 3.2 Agnostic API Design
- **Abstraction Layer**: Define a `Renderer` interface in `core/rendering.zig`:
  - Methods: `init(allocator)`, `deinit()`, `beginFrame()`, `endFrame()`, `drawMesh(mesh, transform)`, `setProjection(matrix)`, `renderToTexture(target)`.
  - Backends implement this (e.g., `VulkanRenderer`, `D3D12Renderer` structs).
  - Comptime selection: Use build flags (e.g., `-Drenderer=vulkan`) to choose backend; runtime switching overrides via config.
- **Pipeline**: 
  - Scene graph feeds draw calls through ECS (render components reference meshes/textures).
  - Supports 2D/3D, shaders (SPIR-V for Vulkan, HLSL for D3D—transpile if needed).
  - DVUI Integration: Render DVUI frames to textures for overlays or 3D projections (billboards with MVP matrices).
- **3D Projections for UI**: Core handles render-to-texture for DVUI output, applying to 3D quads with billboarding/occlusion. Custom shaders for warping/perspective.

### 3.3 Runtime Switching in Exported Games
- **Mechanism**: Inherent core feature—games expose a config option (e.g., via menu or CLI arg) to switch renderers.
  - Process: On switch request:
    1. Serialize state (ECS entities, script vars, camera, etc.) to a temp file (JSON or Zig's pack).
    2. Shutdown current app gracefully.
    3. Relaunch self with new renderer flag (e.g., `blast-game.exe --renderer=d3d12`).
    4. Load serialized state on init, restoring seamlessly.
  - Platforms: Works on desktop; mobile/consoles use static backends (no switch) due to app store restrictions.
  - Edge Cases: Handle incompatible features (e.g., Vulkan extensions not in D3D) with fallbacks or warnings.
- **Why Relaunch?**: Avoids complex dual-backend loading; preserves performance. Zig's fast startup minimizes downtime (<1s).

### 3.4 Implementation Notes
- Bindings: zig-vulkan (for Vulkan), zig-dx (for D3D—community-maintained in 2026).
- Performance: Use validation layers in debug; optimize with Zig's allocators.
- Testing: Editor previews test all backends; exports validate switches.

## 4. UI Integration
- **Backend in Core**: DVUI's backend (SDL3GPU/Raylib) embedded for shared 2D UI rendering.
- **Features**: Fonts/images via stb/FreeType; animations with easing/timers/AnimateWidget.
- **Game Usage**: HUDs, menus; 3D projections via core rendering.
- **Editor Usage**: Builds complex tools on DVUI (panels, modals).

## 5. Editor User Experience
- **Panels and Windows**: Detachable DVUI windows; secondary "Host Window" toggle (View > Secondary Host Window) for multi-monitor docking.
- **Asset Importing**: Intelligent previews (isometric 3D renders, image thumbs) via core offscreen rendering.
- **Viewport**: Centerpiece with play/pause toolbar; live WYSIWYG updates.
- **Node Editor**: Dynamic nodes from exposed vars (@expose in Zig, metatables in Lua); visual flow, generates Lua/Zig code.
- **Code Editor**: DVUI textEntry with tree-sitter (Lua/Zig modes); external IDE integration; live parsing/hot-reload.
- **WYSIWYG**: Drag-drop assets, click-to-apply inspectors, gizmos for transforms.

## 6. Scripting System
- **Hybrid**: Lua for live parsing (interpreted, hot-reload via file watch); Zig for compiled/hot-reload (dynamic libs).
- **Exposure**: Annotations mark vars for nodes/editor.
- **Lifecycle**: Unified interface for behaviors.
- **Cooking**: Transpile Lua to Zig or embed VM; static link Zig for exports.

## 7. Asset Management
- **Importers**: Custom modules for glTF (3D), PNG/JPEG (images), WAV (audio via SDL).
- **Pipeline**: Async loading, thumbnails, serialization for scenes.
- **Animations**: 3D via mesh loader (skeletal/keyframe); UI via DVUI native.

## 8. Platform Support
- **Cross-Compilation**: Zig targets (e.g., -Dtarget=aarch64-android).
- **Specifics**: Mobile touch input; console SDK wrappers (libnx for Switch).
- **Audio**: SDL3 for cross-platform.
- **Challenges**: Console certification; mobile perf (limit DVUI redraws).

## 9. Build and Packaging (Cooking)
- **Modes**: Editor builds include all layers; game exports strip editor.
- **Process**: Scan scripts/assets, compile/transpile, bundle (static exes/APKs).
- **Tools**: Custom zig scripts for packaging.

## 10. Roadmap and Challenges
- **Phases**: 1. Core rendering/abstractions. 2. Editor UX. 3. Scripting. 4. Platforms. 5. Optimizations.
- **Challenges**: DVUI extensions (docking); hot-reload stability; renderer switches on edge hardware.
- **Future**: Networking, visual scripting enhancements, community plugins.

This document serves as the foundation—iterate as implementation progresses.