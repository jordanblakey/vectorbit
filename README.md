# Vectorbit

A zero-G 6DOF vectorscope flight time-trial game built in **Godot 4.8** (`gl_compatibility`).

**Play online / download:** [jordanblakey.itch.io/vectorbit](https://jordanblakey.itch.io/vectorbit)

## Running Locally

1. Open [Godot 4.8](https://godotengine.org/download/).
2. Import `project.godot`.
3. Press **Play** (`F5`).

Headless smoke test (from the project root):

```bash
godot --headless --path . --quit
```

## Builds & Deployment

Pushes to `main` (ignoring `README.md` and `TODO.md`) trigger:

- [`.github/workflows/deploy-itch.yml`](.github/workflows/deploy-itch.yml) — Exports **Web** and **Windows Demo** release builds and pushes to itch.io via `butler` when `BUTLER_API_KEY` is configured.
- [`.github/workflows/deploy-steam-demo.yml`](.github/workflows/deploy-steam-demo.yml) — Exports **Windows Desktop** and **Windows Demo** release builds and uploads via `steamcmd` when `STEAM_USERNAME` and `STEAM_CONFIG_VDF` are configured (replace placeholder AppID/DepotID values before enabling).

## Project Structure

- `project.godot` — Godot 4.8 project configuration
- `export_presets.cfg` — `Windows Desktop`, `Web`, and `Windows Demo` export presets
- `addons/` — Editor plugins and native extensions
- `assets/` — Fonts, images, music, and sound effects
- `marketing/` — Store assets and promotional materials
- `scenes/` — Scene files (`.tscn`)
- `scripts/` — GDScript files (`.gd`) — CI writes `scripts/build_info.gd` at build time
- `shaders/` — Custom shaders (`.gdshader`)
- `tools/` — Developer utilities and SteamPipe VDF templates
