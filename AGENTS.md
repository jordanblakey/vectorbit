# Vectorscope — Agent Guidelines

## Build & Deployment Notes
- Engine: **Godot 4.8-stable** (`gl_compatibility` renderer).
- Local engine binary lives in `Godot_v4.8-stable_win64.exe/` (gitignored).
- CI/CD:
  - `.github/workflows/deploy-itch.yml` exports **Web** and **Windows Demo** builds on pushes to `main` and pushes via `butler` when `BUTLER_API_KEY` is configured.
  - `.github/workflows/deploy-steam-demo.yml` exports **Windows Desktop** and **Windows Demo** builds on pushes to `main` and uploads via `steamcmd` when `STEAM_USERNAME` and `STEAM_CONFIG_VDF` are configured.
- Always run a headless check after script/scene changes before committing:
  `Godot_v4.8-stable_win64_console.exe --headless --path . --quit`
