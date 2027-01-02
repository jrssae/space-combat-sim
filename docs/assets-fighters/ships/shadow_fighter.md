# Shadow fighter (`shadow_fighter`, M10-T41)

The Shadows' fighter, 40 m long (Q280, Q294).

| What | Where |
|---|---|
| Generator | `tools/procgen/assets/shadow_fighter.py` |
| Hull, break-up pieces, collision | `tools/procgen/parts/shadow_fighter_hull.py`, `shadow_craft_source.py`; rounding in `core/smooth_mesh.py` |
| Skin's numbers | `tools/procgen/styles/shadow_craft.py` (`FIGHTER`; the manifest's `shadow_skin` entry) |
| Shaders | `assets/shaders/hull_shadow_skin.gdshaderinc` (the battlecrab's, with the fighter's lights), `hull_shadow_skin_inside.gdshader` (the pilot's view) |
| In the game | `assets/ships/shadow_fighter.tres`, `assets/weapons/shadow_fighter_ball.tres`, `assets/ai/shadow_fighter.tres`, catalog id `shadow_fighter` (faction `shadows`); `ShadowSkinMaterial`: `set_shot`, `set_inside`; `SnoutLight` |
| Source model (Git LFS, "Badhaircut55", CC BY-NC-SA; `docs/third-party.md`) | `assets/source/shadow_fighter/Shadow_Fighter.stl` |
| Score | `python3 -m tools.refview.shadow_craft_score shadow_fighter --out <folder>` |

Frame: x starboard, y up, z aft from the snout's rim, authored. The model maps `--right=+x --up=+z --aft=-y`.

| Feature | Size, m | Place (x, y, z), m | Checked by |
|---|---|---|---|
| Hull | 23.1 x 10.2 x 40.0; 36 000 triangles | | outline, size |
| Snout, an open tube 4.9 deep | about 2.4 across | rim 0, 0.31, 0 | sections z 2.5, 6.5, x 0; close-up |
| Horns, jaw lobes (rounded, a pair each) | | 1.7, 3.3, 6.5; 1.0, -3.0, 4.0 | sections z 2.5, 6.5; close-ups |
| Spines (a pair each): front, lower, mid, upper, long | tips sharp | tips 9.1, 0.3, 10.2; 11.6, -5.0, 19.0; 10.6, 1.7, 23.2; 4.6, 5.0, 31.1; 6.4, -0.8, 40.0 | a section at the middle and near the tip of each |
| Tail spine | tip sharp | tip 0, 0.3, 36.0 | the same |
| Muzzle `snout`, fixed forward | ball 2.6, halo about 7 | 0, 0.31, -1.3: the ball clears the rim | gun sheet |
| Pilot's eye | 75 degrees high | 0, 2.0, 6.5, between the horns | cockpit sheet |
| Drive | no light, nozzle, or plume; `dark_drive = true` in its `.tres` | | `test_drive_light.gd` |

- **Shape.** The model's own shell: 3 628 facets rounded by subdivision so that the volume stays the model's (`fill`), the spines'
  points held, thinned to 36 000 triangles and mirrored to the last face.
- **Fidelity.** Top 0.98, side 0.98, front 0.97; length, width and height within 0.1 %; 19 sections, worst 0.92 (near the upper
  spine's tip); one hull.
- **Skin.** The battlecrab's hide with the net raised: strands dark violet and matte, about 0.4 m wide, cells low and black,
  0.78 m from middle to middle (the frames give 0.95 m on two, less on the one from above).
- **Sheen.** As in the show's still, the whole lit back shines, each cell evenly: roughness 0.66 and a tighter film at 0.34, the
  cells hardly leaning (`cell_lean` 0.08). `pearl` 0.75 turns the shine from a cool violet gray, where it is faint, to a warm pearl where it is
  bright; the sides away from the light go black. Beside the still, middle of the flank: 68, 55, 64 (of 255) against 62, 49, 55.
- **Lights.** `shot` 0 to 1: the snout goes from dim purple to blue-white before each ball and back after it (`SnoutLight`: up over
  the last 0.6 s of the reload while the trigger is held, down in 0.35 s). The drive gives no light,
  coasting or at full thrust, near or far.
- **From inside.** Nothing of the net within 25 degrees of the aim point; from there it fades in to a thin violet veil, 10 % opaque from 40 degrees on.
- **Break-up.** `core`, `snout`, `side_r`, `side_l`, `stern`; the pieces are open where they part.
- **Collision.** 27 primitives: 5 boxes along the body, two capsules a spine.
- **Far mesh.** 1 200 triangles from 316 m, its normals smooth, in the same skin; `assert_far_mesh_holds`.
- **The weapon** (`shadow_fighter_ball`): one blue-white ball from the snout every 1.5 s, 107 points, 700 m/s for 4 s. It is drawn as an
  evenly bright round ball with a soft halo, since its spec is no longer than it is wide (`BoltShape.is_ball`).
- **Mass and inertia** from the skin that shows: 81.7 t, (5 466 900, 6 640 200, 1 969 800) kg m2.
- **Flight** (set by hand): 36 m/s2 ahead and astern, 70, 70, 105 deg/s; gravitic. Hull 400: with its ball about two Starfuries, settled by
  the fight bench (M10-T90). `tier_hit_scale` 2.8 is the Nial's, not fitted for this ship.
- **Pilot.** `shadow_fighter`: the Vorlon fighter's, pressing harder (aggression 0.9), with attack numbers of its own (`shadow_tactics.tres`).
  Its ball is slow and comes every 1.5 s, so it circles near (250 to 550 m), and it uses its thrust: passes at up to 300 m/s, and a new
  course every 1.5 s, which brings the next slashing pass sooner. Four beat four Starfuries in 30 of 30 fights; with the Starfury's numbers in
  14 of 20.
- **Tests.** `tools/procgen/tests/test_shadow_fighter.py`, `test_shadow_craft_style.py`; `tests/unit/test_shadow_fighter.gd`, `test_snout_light.gd`,
  `test_bolt_shape.gd`, `test_shadow_skin_material.gd`; `tests/integration/test_shadow_fighter_in_flight.gd`; the fight in `test_faction_fights.gd`
  (`shadow_fight.json`).
