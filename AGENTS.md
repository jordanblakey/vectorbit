# Vectorbit — Agent Guidelines

## Build & Deployment Notes
- Engine: **Godot 4.8-stable** (`gl_compatibility` renderer).
- Local engine binary lives in `Godot_v4.8-stable_win64.exe/` (gitignored).
- CI/CD:
  - `.github/workflows/deploy-itch.yml` exports **Web** and **Windows Demo** builds on pushes to `main` and pushes via `butler` when `BUTLER_API_KEY` is configured.
  - `.github/workflows/deploy-steam-demo.yml` exports **Windows Desktop** and **Windows Demo** builds on pushes to `main` and uploads via `steamcmd` when `STEAM_USERNAME` and `STEAM_CONFIG_VDF` are configured.
- Always run a headless check after script/scene changes before committing:
  `Godot_v4.8-stable_win64_console.exe --headless --path . --quit`

## Rendering: CPU vs. GPU
- **CPU (`VectorscopeRenderer` + `shaders/vectorscope_beam.gdshader`):** default for the player ship, dynamic/morphing FX (flares, plumes, ripples), Star Map, beacons, and vector text.
- **GPU (`MultiMeshInstance3D` + `shaders/vectorscope_beam_mix.gdshader`):** use for dense rigid/repeating 3D geometry (stars like `VEGA`/`REGULUS`, planets, stations, asteroid belts).
  - Build meshes at **unit radius (`1.0`)** and scale via the `MultiMesh` transform (Godot normalizes `ARRAY_NORMAL`).
  - Use explicit **`render_priority = -10` (back) / `+10` (front)** via `next_pass` for clean self-sorting in `gl_compatibility` without Z-fighting or additive shimmer.
  - Tune `min_px_atten`, `dist_atten_scale`, and `flicker_amount` per star/object material for clean far-range appearance.
