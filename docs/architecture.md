# Architecture index

Use this index to choose the current architecture page. The section numbers stay the same as in the preserved source.
Read only the topic page that covers the code or design you are changing.

## Topic pages

- [Overview: the code as it is now](architecture/overview.md)
- [Foundations](architecture/foundations.md)
- [Flight model](architecture/flight.md)
- [Input and debug console](architecture/input.md)
- [Rendering and camera](architecture/rendering.md)
- [Asset pipeline](architecture/assets.md)
- [World and long-term architecture](architecture/world.md)
- [Performance](architecture/performance.md)
- [Testing](architecture/testing.md)
- [Coding conventions](architecture/conventions.md)
- [Combat](architecture/combat.md)
- [AI and wingmen](architecture/ai.md)
- [Mission framework](architecture/missions.md)
- [Babylon 5 station](architecture/station.md)
- [Factions and capital ships](architecture/capital-ships.md)
- [Platforms](architecture/platforms.md)
- [Decisions index: every D id and each milestone's Q answers, one line each](architecture/decisions.md)

## Heading lookup

### 1. Tech stack (pinned)

Read [1. Tech stack (pinned)](architecture/foundations.md) — section 1.

### 2. Key decisions

Read [2. Key decisions](architecture/foundations.md) — section 2.

### 3. Project layout

Read [3. Project layout](architecture/foundations.md) — section 3.

### Main scene tree (`src/game/main.tscn`)

Read [Main scene tree (`src/game/main.tscn`)](architecture/foundations.md) — section Main.

### 4. Module boundaries

Read [4. Module boundaries](architecture/foundations.md) — section 4.

### 5. Newtonian flight model

Read [5. Newtonian flight model](architecture/flight.md) — section 5.

### 5.1 State, units, parameters

Read [5.1 State, units, parameters](architecture/flight.md) — section 5.1.

### 5.2 From command to forces

Read [5.2 From command to forces](architecture/flight.md) — section 5.2.

### 5.3 Integration

Read [5.3 Integration](architecture/flight.md) — section 5.3.

### 5.4 Mandatory project/body settings for true Newtonian motion

Read [5.4 Mandatory project/body settings for true Newtonian motion](architecture/flight.md) — section 5.4.

### 5.5 Flight assist semantics

Read [5.5 Flight assist semantics](architecture/flight.md) — section 5.5.

### 5.6 Limits and later work

Read [5.6 Limits and later work](architecture/flight.md) — section 5.6.

### 6. Input and the debug console

Read [6. Input and the debug console](architecture/input.md) — section 6.

### 6.1 Gamepad mapping (user-chosen layout)

Read [6.1 Gamepad mapping (user-chosen layout)](architecture/input.md) — section 6.1.

### 6.2 Commands

Read [6.2 Commands](architecture/input.md) — section 6.2.

### 6.3 Combat functions behind the buttons (M1)

Read [6.3 Combat functions behind the buttons (M1)](architecture/input.md) — section 6.3.

### 6.4 Debug console (` key)

Read [6.4 Debug console (` key)](architecture/input.md) — section 6.4.

### 7. Rendering pipeline

Read [7. Rendering pipeline](architecture/rendering.md) — section 7.

### 7.1 What is drawn how

Read [7.1 What is drawn how](architecture/rendering.md) — section 7.1.

### 7.2 Drawing order

Read [7.2 Drawing order](architecture/rendering.md) — section 7.2.

### 7.3 Lighting

Read [7.3 Lighting](architecture/rendering.md) — section 7.3.

### 7.4 Risks

Read [7.4 Risks](architecture/rendering.md) — section 7.4.

### 7.5 Lens flare and motion blur (M3-T25, Q23, Q26)

Read [7.5 Lens flare and motion blur (M3-T25, Q23, Q26)](architecture/rendering.md) — section 7.5.

### 7.6 Anti-aliasing and motion vectors (M4-T38, Q59, Q60)

Read [7.6 Anti-aliasing and motion vectors (M4-T38, Q59, Q60)](architecture/rendering.md) — section 7.6.

### 7.7 Upscaling: FSR 1.0 and FSR 2.2 (M4-T40, Q59, Q60)

Read [7.7 Upscaling: FSR 1.0 and FSR 2.2 (M4-T40, Q59, Q60)](architecture/rendering.md) — section 7.7.

### 7.8 Texture streaming (M9.6-T06)

Read [7.8 Texture streaming (M9.6-T06)](architecture/rendering.md) — section 7.8.

### 8. Camera

Read [8. Camera](architecture/rendering.md) — section 8.

### 9. Asset pipeline (`tools/procgen`)

Read [9. Asset pipeline (`tools/procgen`)](architecture/assets.md) — section 9.

### 9.1 `starfury_aurora`

Read [9.1 `starfury_aurora`](architecture/assets.md) — section 9.1.

### 9.2 `sky_default`

Read [9.2 `sky_default`](architecture/assets.md) — section 9.2.

### 9.3 `nav_buoy`

Read [9.3 `nav_buoy`](architecture/assets.md) — section 9.3.

### 9.4 `planet` (M6-T11, D68)

Read [9.4 `planet` (M6-T11, D68)](architecture/assets.md) — section 9.4.

### 9.5 Running

Read [9.5 Running](architecture/assets.md) — section 9.5.

### 10. Scale, units, world frame

Read [10. Scale, units, world frame](architecture/world/long-term.md) — section 10.

### 11. Performance targets (M1)

Read [11. Performance targets (M1)](architecture/performance/harness.md) — section 11.

### 12. Testing strategy

Read [12. Testing strategy](architecture/testing.md) — section 12.

### 13. Coding conventions

Read [13. Coding conventions](architecture/conventions.md) — section 13.

### 14. Long-term architecture

Read [14. Long-term architecture](architecture/world/long-term.md) — section 14.

### 14.1 Coordinates and frames at solar-system scale

Read [14.1 Coordinates and frames at solar-system scale](architecture/world/long-term.md) — section 14.1.

### 14.2 Gravity

Read [14.2 Gravity](architecture/world/long-term.md) — section 14.2.

### 14.3 Time acceleration

Read [14.3 Time acceleration](architecture/world/long-term.md) — section 14.3.

### 14.4 Far-field rendering and LOD ("model blurring")

Read [14.4 Far-field rendering and LOD ("model blurring")](architecture/world/long-term.md) — section 14.4.

### 14.5 Hyperspace

Read [14.5 Hyperspace](architecture/world/long-term.md) — section 14.5.

### 14.6 Scenes and the mission framework

Read [14.6 Scenes and the mission framework](architecture/world/long-term.md) — section 14.6.

### 14.7 AI, allies, towing, capital ships

Read [14.7 AI, allies, towing, capital ships](architecture/world/long-term.md) — section 14.7.

### 14.8 Procedural asset framework

Read [14.8 Procedural asset framework](architecture/world/long-term.md) — section 14.8.

### 14.9 Seams already in M1 (and what is deliberately not)

Read [14.9 Seams already in M1 (and what is deliberately not)](architecture/world/long-term.md) — section 14.9.

### 15. Combat sandbox (M2)

Read [15. Combat sandbox (M2)](architecture/combat.md) — section 15.

### 15.1 Decisions

Read [15.1 Decisions](architecture/combat.md) — section 15.1.

### 15.2 Layout additions

Read [15.2 Layout additions](architecture/combat.md) — section 15.2.

### 15.3 Tick order and data flow

Read [15.3 Tick order and data flow](architecture/combat.md) — section 15.3.

### 15.4 Hull and damage

Read [15.4 Hull and damage](architecture/combat.md) — section 15.4.

### 15.5 Hit detection

Read [15.5 Hit detection](architecture/combat.md) — section 15.5.

### 15.6 Pools (D22)

Read [15.6 Pools (D22)](architecture/combat.md) — section 15.6.

### 15.7 Destruction

Read [15.7 Destruction](architecture/combat.md) — section 15.7.

### 15.8 Pilot brains (the M3 seam)

Read [15.8 Pilot brains (the M3 seam)](architecture/combat.md) — section 15.8.

### 15.9 HUD

Read [15.9 HUD](architecture/combat.md) — section 15.9.

### 15.10 Scenarios and waves

Read [15.10 Scenarios and waves](architecture/combat.md) — section 15.10.

### 15.11 `raider_fighter` and chunks

Read [15.11 `raider_fighter` and chunks](architecture/combat.md) — section 15.11.

### 15.12 Control profiles

Read [15.12 Control profiles](architecture/combat.md) — section 15.12.

### 15.13 Console and settings (additions to §6.4)

Read [15.13 Console and settings (additions to §6.4)](architecture/combat.md) — section 15.13.

### 15.14 Testing additions

Read [15.14 Testing additions](architecture/combat.md) — section 15.14.

### 15.14b As built (M2 deviations from §15.1-§15.13)

Read [15.14b As built (M2 deviations from §15.1-§15.13)](architecture/combat/as-built-and-later.md) — section 15.14b.

### 15.15 Seams M2 leaves for later

Read [15.15 Seams M2 leaves for later](architecture/combat/as-built-and-later.md) — section 15.15.

### 15.16 Post-M2 additions

Read [15.16 Post-M2 additions](architecture/combat/as-built-and-later.md) — section 15.16.

### 15.17 What the HUD tells you in a fight

Read [15.17 What the HUD tells you in a fight](architecture/combat/fight-readouts.md) — section 15.17.

### 15.18 The tender's welder

Read [15.18 The tender's welder](architecture/combat/tender-welder.md) — section 15.18.

### 15.19 The player's standing

Read [15.19 The player's standing](architecture/combat/as-built-and-later.md) — section 15.19.

### 15.20 How large the HUD's text is

Read [15.20 How large the HUD's text is](architecture/combat/hud-text.md) — section 15.20.

### 16. AI pilots and wingmen (M3)

Read [16. AI pilots and wingmen (M3)](architecture/ai.md) — section 16.

### 16.1 Decisions

Read [16.1 Decisions](architecture/ai.md) — section 16.1.

### 16.2 Layout additions

Read [16.2 Layout additions](architecture/ai.md) — section 16.2.

### 16.3 Tick order (changes to §15.3)

Read [16.3 Tick order (changes to §15.3)](architecture/ai.md) — section 16.3.

### 16.4 Console and settings (additions to §6.4 and §15.13)

Read [16.4 Console and settings (additions to §6.4 and §15.13)](architecture/ai.md) — section 16.4.

### 16.5 Particles (M3-T23)

Read [16.5 Particles (M3-T23)](architecture/ai.md) — section 16.5.

### 16.6 As built (M3 deviations from §16.1-§16.5)

Read [16.6 As built (M3 deviations from §16.1-§16.5)](architecture/ai.md) — section 16.6.

### 17. Performance and scale (M4)

Read [17. Performance and scale (M4)](architecture/performance/harness.md) — section 17.

### 17.1 Benchmark harness (T01)

Read [17.1 Benchmark harness (T01)](architecture/performance/harness.md) — section 17.1.

### 17.2 Cycle 1: only the player's targeting keeps a list (T02)

Read [17.2 Cycle 1: only the player's targeting keeps a list (T02)](architecture/performance/harness.md) — section 17.2.

### 17.3 Cycle 2: the ram resolver's broad phase (T03)

Read [17.3 Cycle 2: the ram resolver's broad phase (T03)](architecture/performance/harness.md) — section 17.3.

### 17.4 Cycle 3: the AI think rate and nearest-k contacts (T04)

Read [17.4 Cycle 3: the AI think rate and nearest-k contacts (T04)](architecture/performance/harness.md) — section 17.4.

### 17.5 The native library (cycle 4, T05)

Read [17.5 The native library (cycle 4, T05)](architecture/performance/harness.md) — section 17.5.

### 17.6 The battle and typical layouts (T07)

Read [17.6 The battle and typical layouts (T07)](architecture/performance/harness.md) — section 17.6.

### 17.7 The hit broad phase and projectile kinds (T08)

Read [17.7 The hit broad phase and projectile kinds (T08)](architecture/performance/native-flight.md) — section 17.7.

### 17.8 The body registry and entity kinds (M4-T09)

Read [17.8 The body registry and entity kinds (M4-T09)](architecture/performance/native-flight.md) — section 17.8.

### 17.9 The native flight step (T10, N4)

Read [17.9 The native flight step (T10, N4)](architecture/performance/native-flight.md) — section 17.9.

### 17.10 Far-ship dots and the node diet for AI ships (T11)

Read [17.10 Far-ship dots and the node diet for AI ships (T11)](architecture/performance/native-flight.md) — section 17.10.

### 17.11 The battle's mines (T12)

Read [17.11 The battle's mines (T12)](architecture/performance/native-flight.md) — section 17.11.

### 17.12 Jolt collision layers and far-ship interpolation (T14)

Read [17.12 Jolt collision layers and far-ship interpolation (T14)](architecture/performance/native-flight.md) — section 17.12.

### 17.13 The native core (T15)

Read [17.13 The native core (T15)](architecture/native-core.md) — section 17.13.

### 17.14 The low-attention tier (T21)

Read [17.14 The low-attention tier (T21)](architecture/performance/low-attention-tier.md) — section 17.14.

### 17.16 Rocks and mines as static rows (T29)

Read [17.16 Rocks and mines as static rows (T29)](architecture/performance/rocks-and-splats.md) — section 17.16.

### 17.17 Splats against meshes: the render comparison (T27)

Read [17.17 Splats against meshes: the render comparison (T27)](architecture/performance/rocks-and-splats.md) — section 17.17.

### 17.18 The textured mesh pipeline (T30a)

Read [17.18 The textured mesh pipeline (T30a)](architecture/performance/textured-meshes.md) — section 17.18.

### T30b: the Starfury refined and wing liveries (Q34 to Q37)

Read [T30b: the Starfury refined and wing liveries (Q34 to Q37)](architecture/performance/textured-meshes.md) — section T30b:.

### T30d: every other hull textured, the mesh path the default

Read [T30d: every other hull textured, the mesh path the default](architecture/performance/textured-meshes.md) — section T30d:.

### 17.19 The sky without splats (T30c)

Read [17.19 The sky without splats (T30c)](architecture/performance/sky-and-upscaling.md) — section 17.19.

### 17.20 Removing Gaussian splats (T31)

Read [17.20 Removing Gaussian splats (T31)](architecture/performance/sky-and-upscaling.md) — section 17.20.

### 17.21 The frame's per-ship work in one pass per subsystem (T36)

Read [17.21 The frame's per-ship work in one pass per subsystem (T36)](architecture/performance/sky-and-upscaling.md) — section 17.21.

### 17.22 Anti-aliasing and motion vectors (T38)

Read [17.22 Anti-aliasing and motion vectors (T38)](architecture/performance/sky-and-upscaling.md) — section 17.22.

### 17.23 Upscaling (T40)

Read [17.23 Upscaling (T40)](architecture/performance/sky-and-upscaling.md) — section 17.23.

### 18. Mission framework and front end (M5)

Read [18. Mission framework and front end (M5)](architecture/missions/m5-decisions.md) — section 18.

### 18.1 Decisions

Read [18.1 Decisions](architecture/missions/m5-decisions.md) — section 18.1.

### 18.2 Layout additions

Read [18.2 Layout additions](architecture/missions/m5-decisions.md) — section 18.2.

### 18.3 Boot, scene changes and the console's startup scripts

Read [18.3 Boot, scene changes and the console's startup scripts](architecture/missions/front-end.md) — section 18.3.

### 18.4 Console and settings (additions to §6.4)

Read [18.4 Console and settings (additions to §6.4)](architecture/missions/front-end.md) — section 18.4.

### 18.5 Missions as built (T05)

Read [18.5 Missions as built (T05)](architecture/missions.md) — section 18.5.

### 18.6 Front end and pause menu as built (T02)

Read [18.6 Front end and pause menu as built (T02)](architecture/missions/front-end.md) — section 18.6.

### 18.7 The debrief as built (T09)

Read [18.7 The debrief as built (T09)](architecture/missions/front-end.md) — section 18.7.

### 18.8 Cinematics and locked controls as built (T08)

Read [18.8 Cinematics and locked controls as built (T08)](architecture/missions.md) — section 18.8.

### 18.9 Buoy defense as built (T10)

Read [18.9 Buoy defense as built (T10)](architecture/missions/m5-decisions.md) — section 18.9.

### 18.10 Defensive turrets as built (T21, D61)

Read [18.10 Defensive turrets as built (T21, D61)](architecture/combat/turrets-and-target-menu.md) — section 18.10.

### 18.11 Civilian ships in the game as built (T16, D58, D59, Q24, Q25, Q30, Q31)

Read [18.11 Civilian ships in the game as built (T16, D58, D59, Q24, Q25, Q30, Q31)](architecture/world/civilians-and-encounters.md) — section 18.11.

### 18.12 Free-flight encounters as built (T17, D58, Q3, Q9, Q12)

Read [18.12 Free-flight encounters as built (T17, D58, Q3, Q9, Q12)](architecture/world/civilians-and-encounters.md) — section 18.12.

### 18.13 Generated asteroids and belts as built (T29, D63, Q38)

Read [18.13 Generated asteroids and belts as built (T29, D63, Q38)](architecture/world/civilians-and-encounters.md) — section 18.13.

### 18.14 Civilian colours and hull sheen as built (T39)

Read [18.14 Civilian colours and hull sheen as built (T39)](architecture/world/civilians-and-encounters.md) — section 18.14.

### 18.15 Civilian escort as built (T30, D62, Q36 to Q42)

Read [18.15 Civilian escort as built (T30, D62, Q36 to Q42)](architecture/missions.md) — section 18.15.

### 18.16 Rock rams by the speed into the rock (T41)

Read [18.16 Rock rams by the speed into the rock (T41)](architecture/world/civilians-and-encounters.md) — section 18.16.

### 18.17 Row flight: the flight batch without a gather for native pilots (T31, L1)

Read [18.17 Row flight: the flight batch without a gather for native pilots (T31, L1)](architecture/performance/m5-performance-block.md) — section 18.17.

### 18.18 The hit resolver walks candidate bolts only (T32, L2)

Read [18.18 The hit resolver walks candidate bolts only (T32, L2)](architecture/performance/m5-performance-block.md) — section 18.18.

### 18.19 The target menu and the radial framework as built (T25, Q26, Q44)

Read [18.19 The target menu and the radial framework as built (T25, Q26, Q44)](architecture/combat/turrets-and-target-menu.md) — section 18.19.

### 18.20 The target preview as built (T43, Q44)

Read [18.20 The target preview as built (T43, Q44)](architecture/combat/turrets-and-target-menu.md) — section 18.20.

### 18.21 The focus pull as built (T44)

Read [18.21 The focus pull as built (T44)](architecture/combat/turrets-and-target-menu.md) — section 18.21.

### 18.22 The comms menu on the radial framework as built (T46, D54)

Read [18.22 The comms menu on the radial framework as built (T46, D54)](architecture/combat/turrets-and-target-menu.md) — section 18.22.

### 18.23 The ram tracker in native (T33, L3)

Read [18.23 The ram tracker in native (T33, L3)](architecture/performance/m5-performance-block.md) — section 18.23.

### 18.24 The core's sync without per-row allocations (T35, L8 and L9)

Read [18.24 The core's sync without per-row allocations (T35, L8 and L9)](architecture/performance/m5-performance-block.md) — section 18.24.

### 18.25 The radar's dot buffers filled natively (T34, L5)

Read [18.25 The radar's dot buffers filled natively (T34, L5)](architecture/performance/m5-performance-block.md) — section 18.25.

### 18.26 Flashes and shot sounds culled by range, the flash ring (T37, L6 and L7)

Read [18.26 Flashes and shot sounds culled by range, the flash ring (T37, L6 and L7)](architecture/performance/m5-performance-block.md) — section 18.26.

### 18.27 The pause backdrop as built (T42)

Read [18.27 The pause backdrop as built (T42)](architecture/missions/front-end.md) — section 18.27.

### 18.28 The start screen and the settings groups as built (T45)

Read [18.28 The start screen and the settings groups as built (T45)](architecture/missions/front-end.md) — section 18.28.

### 18.29 The smaller performance items and the constants table (T36, L12 and L13)

Read [18.29 The smaller performance items and the constants table (T36, L12 and L13)](architecture/performance/m5-performance-block.md) — section 18.29.

### 18.30 Civilian surfaces drawn per part, and the texture detail setting (T40)

Read [18.30 Civilian surfaces drawn per part, and the texture detail setting (T40)](architecture/performance/textured-meshes.md) — section 18.30.

### 18.31 The settings and controls menus and the audio buses as built (T03, T04)

Read [18.31 The settings and controls menus and the audio buses as built (T03, T04)](architecture/missions/front-end.md) — section 18.31.

### 18.32 The sound pass as built (T18, T19, T28, D60)

Read [18.32 The sound pass as built (T18, T19, T28, D60)](architecture/missions/sound.md) — section 18.32.

### 18.34 Compact menus and the pause menu's Quit as built (M7-T31)

Read [18.34 Compact menus and the pause menu's Quit as built (M7-T31)](architecture/missions/front-end.md) — section 18.34.

### 18.33 Tests and CI as built (T38, L14)

Read [18.33 Tests and CI as built (T38, L14)](architecture/testing.md) — section 18.33.

### 19. Epsilon space at true scale (M6)

Read [19. Epsilon space at true scale (M6)](architecture/world/true-scale-space.md) — section 19.

### 19.1 Decisions

Read [19.1 Decisions](architecture/world/true-scale-space.md) — section 19.1.

### 19.2 Layout additions

Read [19.2 Layout additions](architecture/world/true-scale-space.md) — section 19.2.

### 19.3 The moving frame (D64, T04, T05)

Read [19.3 The moving frame (D64, T04, T05)](architecture/world/true-scale-space.md) — section 19.3.

### 19.4 The ephemeris and gravity (D65, D66, T02, T03, T07)

Read [19.4 The ephemeris and gravity (D65, D66, T02, T03, T07)](architecture/world/true-scale-space.md) — section 19.4.

### 19.5 Flying under gravity (D67, T08)

Read [19.5 Flying under gravity (D67, T08)](architecture/world/true-scale-space.md) — section 19.5.

### 19.6 Scenarios at true scale (T09)

Read [19.6 Scenarios at true scale (T09)](architecture/world/true-scale-space.md) — section 19.6.

### 19.7 The rebase's cost (L4, AC2; T06, T21)

Read [19.7 The rebase's cost (L4, AC2; T06, T21)](architecture/world/true-scale-space.md) — section 19.7.

### 19.8 Scaled space, the planet and the sun (D68, T10 to T12; the planet's maps are §9.4)

Read [19.8 Scaled space, the planet and the sun (D68, T10 to T12; the planet's maps are §9.4)](architecture/world/true-scale-space.md) — section 19.8.

### 19.9 Far representations (D70, T15; changes §14.4)

Read [19.9 Far representations (D70, T15; changes §14.4)](architecture/world/true-scale-space.md) — section 19.9.

### 19.10 The jumpgate and the vortex (D69, Q12, T13, T14, T19)

Read [19.10 The jumpgate and the vortex (D69, Q12, T13, T14, T19)](architecture/world/jumpgate-and-vortex.md) — section 19.10.

### 19.11 Seams for time warp and hyperspace (D71)

Read [19.11 Seams for time warp and hyperspace (D71)](architecture/world/true-scale-space.md) — section 19.11.

### 19.12 Console and settings

Read [19.12 Console and settings](architecture/world/true-scale-space.md) — section 19.12.

### 19.13 Tests and measurements

Read [19.13 Tests and measurements](architecture/world/true-scale-space.md) — section 19.13.

### 19.14 Vortex detail by distance and mass arrivals (M6-T20)

Read [19.14 Vortex detail by distance and mass arrivals (M6-T20)](architecture/world/vortex-traffic.md) — section 19.14.

### 19.15 Ships fly the vortex funnel (M6-T22)

Read [19.15 Ships fly the vortex funnel (M6-T22)](architecture/world/vortex-traffic.md) — section 19.15.

### 19.16 Who may open a jump point (M6-T23)

Read [19.16 Who may open a jump point (M6-T23)](architecture/world/vortex-traffic.md) — section 19.16.

### 19.17 Known gaps (carried to later milestones)

Read [19.17 Known gaps (carried to later milestones)](architecture/world/true-scale-space.md) — section 19.17.

### 19.18 The raider strike carrier, early delivery (M12-T19, now M10-T19; merged into M8 by M8-T07)

Read [19.18 The raider strike carrier, early delivery (M12-T19, now M10-T19; merged into M8 by M8-T07)](architecture/world/long-term.md) — section 19.18.

### 20. The Babylon 5 station (M7)

Read [20. The Babylon 5 station (M7)](architecture/station.md) — section 20.

### 20.1 The station in the game (D74, T06)

Read [20.1 The station in the game (D74, T06)](architecture/station/station-and-launches.md) — section 20.1.

### 20.2 Cobra-bay launches (D76, T08)

Read [20.2 Cobra-bay launches (D76, T08)](architecture/station/station-and-launches.md) — section 20.2.

### 20.3 The defense grid (D75, T07)

Read [20.3 The defense grid (D75, T07)](architecture/station/defense-and-navigation.md) — section 20.3.

### 20.4 AI and traffic at the station (D74, D78, T10)

Read [20.4 AI and traffic at the station (D74, D78, T10)](architecture/station/traffic.md) — section 20.4.

### 20.5 Navigation targets and the hold-X interaction (T27)

Read [20.5 Navigation targets and the hold-X interaction (T27)](architecture/station/defense-and-navigation.md) — section 20.5.

### 20.6 The station's surfaces: texel tiers, the hull material and the two texture sets (T24)

Read [20.6 The station's surfaces: texel tiers, the hull material and the two texture sets (T24)](architecture/station/station-and-launches.md) — section 20.6.

### 20.7 The generator and its collision (D72, D73; T03 to T05, T19, T21, T22, T25, T32, T43)

Read [20.7 The generator and its collision (D72, D73; T03 to T05, T19, T21, T22, T25, T32, T43)](architecture/station/station-and-launches.md) — section 20.7.

### 20.8 The views behind the main menu (D77, Q182, Q183, Q670)

Read [20.8 The views behind the main menu (D77, Q182, Q183, Q670)](architecture/station/menu-views.md) — section 20.8.

### 20.9 Maintenance bots and cargo pods (Q11, D78; T11, T33 to T36)

Read [20.9 Maintenance bots and cargo pods (Q11, D78; T11, T33 to T36)](architecture/station/bots-tour-and-gaps.md) — section 20.9.

### 20.10 The exterior tour and the station scenarios (T12, T57)

Read [20.10 The exterior tour and the station scenarios (T12, T57)](architecture/station/bots-tour-and-gaps.md) — section 20.10.

### 20.11 Moving the player near the station (T63, T67; the frame's part is §19.3)

Read [20.11 Moving the player near the station (T63, T67; the frame's part is §19.3)](architecture/station/bots-tour-and-gaps.md) — section 20.11.

### 20.12 What M7 changed in earlier systems

Read [20.12 What M7 changed in earlier systems](architecture/station/bots-tour-and-gaps.md) — section 20.12.

### 20.13 Measurements and tests (AC10; T13)

Read [20.13 Measurements and tests (AC10; T13)](architecture/station/bots-tour-and-gaps.md) — section 20.13.

### 20.14 Known gaps (carried to later milestones)

Read [20.14 Known gaps (carried to later milestones)](architecture/station/bots-tour-and-gaps.md) — section 20.14.

### 21. The tutorial vertical slice (M8)

Read [21. The tutorial vertical slice (M8)](architecture/missions/m8-tutorial-slice.md) — section 21.

### 21.1 Docking for repair and relaunch (D82, T06)

Read [21.1 Docking for repair and relaunch (D82, T06)](architecture/station/docking.md) — section 21.1.

### 21.2 Flights of three and the hold-fire orders (D85, T19)

Read [21.2 Flights of three and the hold-fire orders (D85, T19)](architecture/ai.md) — section 21.2.

### 21.3 The tutorial mission and the seams it added (D79, T05)

Read [21.3 The tutorial mission and the seams it added (D79, T05)](architecture/missions.md) — section 21.3.

### 21.4 Measurements (AC11; T16)

Read [21.4 Measurements (AC11; T16)](architecture/missions/m8-tutorial-slice.md) — section 21.4.

### 21.5 Control checks (D80, T04)

Read [21.5 Control checks (D80, T04)](architecture/missions.md) — section 21.5.

### 21.6 The release builds (T15, AC10; M9-T07, T17)

Read [21.6 The release builds (T15, AC10; M9-T07, T17)](architecture/platforms.md) — section 21.6.

### 22. Factions and capital ships (M10)

Read [22. Factions and capital ships (M10)](architecture/capital-ships.md) — section 22.

### 22.1 The capital asset framework (D12.1; T05)

Read [22.1 The capital asset framework (D12.1; T05)](architecture/capital-ships/framework-hulls-damage.md) — section 22.1.

### 22.2 Capital ships in the game (D12.4; T07)

Read [22.2 Capital ships in the game (D12.4; T07)](architecture/capital-ships/framework-hulls-damage.md) — section 22.2.

### 22.3 Organic hulls and the sheen layer (D12.2; T06)

Read [22.3 Organic hulls and the sheen layer (D12.2; T06)](architecture/capital-ships/framework-hulls-damage.md) — section 22.3.

### 22.4 The blast model (D12.6; T09)

Read [22.4 The blast model (D12.6; T09)](architecture/capital-ships/framework-hulls-damage.md) — section 22.4.

### 22.5 Disabled hulks (D12.7; T10)

Read [22.5 Disabled hulks (D12.7; T10)](architecture/capital-ships/framework-hulls-damage.md) — section 22.5.

### 22.6 Beams (D12.9; T12)

Read [22.6 Beams (D12.9; T12)](architecture/capital-ships/weapons.md) — section 22.6.

### 22.7 Capital guns and missiles (D12.9; T14)

Read [22.7 Capital guns and missiles (D12.9; T14)](architecture/capital-ships/weapons.md) — section 22.7.

### 22.8 Interceptors (D12.9; T13, Q81)

Read [22.8 Interceptors (D12.9; T13, Q81)](architecture/capital-ships/weapons.md) — section 22.8.

### 22.9 Mines and minefields (D12.9; T15, Q20)

Read [22.9 Mines and minefields (D12.9; T15, Q20)](architecture/capital-ships/weapons.md) — section 22.9.

### 22.10 The capital brain and helm (D12.10; T16, Q70)

Read [22.10 The capital brain and helm (D12.10; T16, Q70)](architecture/capital-ships/brain.md) — section 22.10.

### 22.11 Carriers launch and recover (D12.10; T17, Q71, Q73)

Read [22.11 Carriers launch and recover (D12.10; T17, Q71, Q73)](architecture/capital-ships/carrier-launch.md) — section 22.11.

### 22.12 Docking at a ship (T53, Q84)

Read [22.12 Docking at a ship (T53, Q84)](architecture/capital-ships/ship-docking.md) — section 22.12.

### 22.13 Staged break-up (D12.8; T11)

Read [22.13 Staged break-up (D12.8; T11)](architecture/capital-ships/framework-hulls-damage.md) — section 22.13.

### 22.14 Far capitals fire (T85, Q55, Q72, Q78)

Read [22.14 Far capitals fire (T85, Q55, Q72, Q78)](architecture/capital-ships/weapons.md) — section 22.14.

### 22.15 Far meshes for capitals (T89)

Read [22.15 Far meshes for capitals (T89)](architecture/capital-ships/far-meshes.md) — section 22.15.

### 22.16 Orders for an allied capital (T77, Q74, Q100, Q101)

Read [22.16 Orders for an allied capital (T77, Q74, Q100, Q101)](architecture/capital-ships/capital-orders.md) — section 22.16.

### 22.17 Guns that turn through an arc

Read [22.17 Guns that turn through an arc](architecture/capital-ships/turning-guns.md) — section 22.17.

### 22.18 The pilot's seat in a capital

Read [22.18 The pilot's seat in a capital](architecture/capital-ships/flown-capital.md) — section 22.18.

### 22.22 Capital ships round rocks (Q148)

Read [22.22 Capital ships round rocks (Q148)](architecture/capital-ships/rocks.md) — section 22.22.

### 22.23 A capital moves for a clear shot (Q239)

Read [22.23 A capital moves for a clear shot (Q239)](architecture/capital-ships/clear-shot.md) — section 22.23.

### 22.24 The lock on stealthy ships (Q298)

Read [22.24 The lock on stealthy ships (Q298)](architecture/capital-ships/stealth.md) — section 22.24.

### 22.25 Capital ships round stations and wrecks

Read [22.25 Capital ships round stations and wrecks](architecture/capital-ships/stations.md) — section 22.25.

### 22.26 Healing and coming back

Read [22.26 Healing and coming back](architecture/capital-ships/healing.md) — section 22.26.

### 22.27 Fading in and out (Q223, Q305)

Read [22.27 Fading in and out (Q223, Q305)](architecture/capital-ships/phase-transit.md) — section 22.27.

### 22.28 Capital ships keep apart (Q304)

Read [22.28 Capital ships keep apart (Q304)](architecture/capital-ships/apart.md) — section 22.28.

### 22.29 A beaten capital retreats first, then jumps (Q305, Q317)

Read [22.29 A beaten capital retreats first, then jumps (Q305, Q317)](architecture/capital-ships/retreat.md) — section 22.29.
### 22.30 Aim points and the guns the helm aims (Q198, Q288)

Read [22.30 Aim points and the guns the helm aims (Q198, Q288)](architecture/capital-ships/aim-points.md) — section 22.30.

### 22.31 Parts with two poses, and emitters whose beams meet (M10-T36)

Read [22.31 Parts with two poses, and emitters whose beams meet (M10-T36)](architecture/capital-ships/posed-parts.md) — section 22.31.

### 22.32 Missiles under a fighter's wings (Q256, Q257)

Read [22.32 Missiles under a fighter's wings (Q256, Q257)](architecture/capital-ships/fighter-missiles.md) — section 22.32.

### 22.33 The big gun, beams in turn and turrets that fold

Read [22.33 The big gun, beams in turn and turrets that fold](architecture/capital-ships/big-gun-and-folding-turrets.md) — section 22.33.

### 22.34 A fighting captain keeps clear of civilians

Read [22.34 A fighting captain keeps clear of civilians](architecture/capital-ships/bystanders.md) — section 22.34.

### 22.35 A station on the capital framework

Read [22.35 A station on the capital framework](architecture/capital-ships/moored-stations.md) — section 22.35.

### 22.36 A platform on the capital framework

Read [22.36 A platform on the capital framework](architecture/capital-ships/platforms.md) — section 22.36.

### 22.37 A Primus throws rocks at planets

Read [22.37 A Primus throws rocks at planets](architecture/capital-ships/mass-driver.md) — section 22.37.

### 23. Platforms: Windows and other Linux distributions (M9)

Read [23. Platforms: Windows and other Linux distributions (M9)](architecture/platforms.md) — section 23.

### 23.1 Decisions

Read [23.1 Decisions](architecture/platforms.md) — section 23.1.

### 23.2 Parity across platforms (T04, T05, D9.5)

Read [23.2 Parity across platforms (T04, T05, D9.5)](architecture/platforms.md) — section 23.2.

### 23.3 What each check proves

Read [23.3 What each check proves](architecture/platforms.md) — section 23.3.

### 23.4 Per-OS code and the scripts (T01, T03, T06)

Read [23.4 Per-OS code and the scripts (T01, T03, T06)](architecture/platforms.md) — section 23.4.

### 23.5 Release layouts (T07, T17, T18)

Read [23.5 Release layouts (T07, T17, T18)](architecture/platforms.md) — section 23.5.

### 23.6 Keeping both platforms green (M9-T19)

Read [23.6 Keeping both platforms green (M9-T19)](architecture/platforms.md) — section 23.6.
