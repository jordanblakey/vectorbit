# SteamPipe Upload Setup

Ready-to-use SteamPipe scaffolding for **Vectorscope** (`builds/windows/Vectorscope.exe` and `builds/windows-demo/Vectorscope.exe`).

## Before First Upload

1. **Create the Base & Demo AppIDs & Windows Depots** in Steamworks.
2. **Replace placeholders** (`REPLACE_WITH_BASE_APP_ID`, `REPLACE_WITH_BASE_WIN_DEPOT_ID`, `REPLACE_WITH_DEMO_APP_ID`, `REPLACE_WITH_DEMO_WIN_DEPOT_ID`) in:
   - `.github/workflows/deploy-steam-demo.yml`
   - `tools/steampipe/app_build_base.vdf`
   - `tools/steampipe/depot_build_base_win.vdf`
   - `tools/steampipe/app_build_demo.vdf`
   - `tools/steampipe/depot_build_demo_win.vdf`
3. **Configure GitHub Secrets** for `.github/workflows/deploy-steam-demo.yml`:
   - `STEAM_USERNAME` — Steamworks build account username
   - `STEAM_CONFIG_VDF` — base64-encoded `config.vdf` (recommended for Steam Guard)

## Manual Local Upload

```powershell
# 1. Export Windows release build (with embedded PCK)
.\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe --headless --path . --export-release "Windows Desktop"

# 2. Upload via steamcmd
steamcmd +login <STEAM_USERNAME> +run_app_build "$PWD\tools\steampipe\app_build_base.vdf" +quit
```
