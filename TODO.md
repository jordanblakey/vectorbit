# TODO

## Triage

*(All triage items slotted into P0–P3 below!)*

---

## P0 — Critical

*(No P0 items)*

## P1 — High

- [ ] ******Replace Steam AppID/DepotID placeholders in `.github/workflows/deploy-steam-demo.yml` and `tools/steampipe/*.vdf`******
  - `todo: [type:chore | joy:3 | impact:P1 | energy:M | time:~4h]`
- [ ] **Star discovery system (graph traversal loop):** — Star Map starts blank, letting you ping/mark the nearest undiscovered star; arriving at a star requires completing a system task to earn jump fuel and unlock the node permanently. Each star system can contain planets, moons, gate courses, asteroid belts, comets, satellites, space stations, etc. Once discovered, any star can be marked and jumped to directly.
  - `todo: [type:feature | joy:3 | impact:P1 | energy:M | time:~4h]`

## P2 — Medium

- [ ] **Consider adding a prograde (velocity vector) marker on the HUD for high-speed zero-G gate alignment**
  - `todo: [type:feature | joy:3 | impact:P2 | energy:M | time:~4h]`
- [ ] **Long-range interstellar travel & fuel loop:** — longer jumps (100+ km scale), hyperspace fuel consumption, and fuel-scooping/recharging by skimming a star's corona (like `VEGA`)
  - `todo: [type:feature | joy:3 | impact:P2 | energy:M | time:~4h]`
- [ ] **Stranded distress beacon (FTL-style):** — run out of fuel in deep interstellar space → activate a pulsing vectorscope distress beacon to get rescued or attract events
  - `todo: [type:feature | joy:3 | impact:P2 | energy:M | time:~4h]`
- [ ] **Populate more visitable Star Map stars:** — `VEGA` (amber GPU beam icosphere, `260m` orbit) and `REGULUS` (blue-white GPU beam icosphere + looping prominence arcs, `360m` orbit) are live; next: `ALTAIR`, `ANTARES`, `SIRIUS`, etc.
  - `todo: [type:feature | joy:3 | impact:P2 | energy:M | time:~4h]`
- [ ] **HUD polish:** — prograde velocity marker remaining *(overlapping waypoint label stacking/deduping, amber waypoint names, Flight vs. Course HUD grouping, and CRT gravity-well minimap are done!)*
  - `todo: [type:polish | joy:3 | impact:P2 | energy:S | time:~2h]`
- [ ] **Floating origin:** — keep the ship/camera near `(0, 0, 0)` so 32-bit float precision stays razor-sharp at 100s–1,000s of km
  - `todo: [type:feature | joy:3 | impact:P2 | energy:M | time:~4h]`

## P3 — Low

*(No P3 items)*

---

## Done

- [x] **Add `icon.png` / `icon.ico` under `assets/images/` and wire them into `project.godot` and `export_presets.cfg`**
  - `todo: [type:polish | joy:3 | impact:P2 | energy:S | time:~2h]`
- [x] **Add a gate-clear SFX chime & subtle thruster/jump audio (Pico-POKEY `VectorSFX` + real-time `AudioStreamGenerator`)**
  - `todo: [type:polish | joy:4 | impact:P2 | energy:S | time:~2h]`
- [x] **Write more Strudel tracks in the dreamy CRT Drift vibe (15-track seamless crossfading OST, `AudioWorkletNode` headless renderer, renamed `BEAM LULLABY`, fixed reverb pops)**
  - `todo: [type:polish | joy:4 | impact:P2 | energy:M | time:~4h]`
