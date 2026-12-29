# TODO

- [ ] Replace Steam AppID/DepotID placeholders in `.github/workflows/deploy-steam-demo.yml` and `tools/steampipe/*.vdf`
- [ ] Add `icon.png` / `icon.ico` under `assets/images/` and wire them into `project.godot` and `export_presets.cfg`
- [ ] Consider adding a prograde (velocity vector) marker on the HUD for high-speed zero-G gate alignment
- [x] Add a gate-clear SFX chime & subtle thruster/jump audio (Pico-POKEY `VectorSFX` + real-time `AudioStreamGenerator`)
- [x] Write more Strudel tracks in the dreamy **CRT Drift** vibe (added 7 new tracks, 10-track seamless crossfading OST)
- [ ] **Long-range interstellar travel & fuel loop:** longer jumps (100+ km scale), hyperspace fuel consumption, and fuel-scooping/recharging by skimming a star's corona (like `VEGA`)
- [ ] **Stranded distress beacon (FTL-style):** run out of fuel in deep interstellar space → activate a pulsing vectorscope distress beacon to get rescued or attract events
- [ ] **Populate more visitable Star Map stars:** turn additional catalog stars (`ALTAIR`, `ANTARES`, `SIRIUS`, etc.) into unique real-space systems with distinct colors, ring geometries, and gravity wells
- [ ] **HUD polish:** prograde velocity marker + offset/dedupe overlapping waypoint labels when two beacons align on screen
- [ ] **Floating origin:** keep the ship/camera near `(0, 0, 0)` so 32-bit float precision stays razor-sharp at 100s–1,000s of km
