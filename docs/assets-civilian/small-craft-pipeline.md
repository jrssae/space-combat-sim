# Civilian small-craft pipeline

The Centauri shuttle and Minbari Flyer share the civilian small-craft pipeline but have separate measurements, parts, appearance and hardpoints: [Centauri shuttle](ships/centauri-shuttle.md) and [Minbari Flyer](ships/minbari-flyer.md).

## Runtime and integration shared by the pair

Both ships are finalized catalogue civilians (`centauri`, `minbari`) in the ship line-up. `traffic_only` keeps them out of
`ShipCatalog.civilian_types`, preserving older scenarios' seeded hulls; encounter pools can opt in, and free flight has two
of each. Neither has a docking-port entry. Babylon 5's tunnel docking draws them only when pooled; the Centauri shuttle folds
its wings 110 degrees while passing the bay mouth. The shuttle flies the `civilian` profile and the Flyer the `civilian_armed`
profile. Exact thrust, weapons and ShipSpec values stay on the ship pages.

`ShipSpec.main_plume_scale` (default 1) sizes main plumes against the Starfury. A hull with `main_plumes` false (the gravitic
craft) draws no main plume; its thrust still uses its ShipSpec values. The Flyer's two spindles glow on the hull, while plume effects
come from its four forward blade pods when braking or turning and from its vectored inner pods during sideways or vertical
thrust. Its armed profile pursues first and turns on one pursuer it cannot shake after 8 seconds, when the pursuer is at most
three times its size and its own hull is above half. The forward blade pods sit in dark-lined modelled holes.

An `rcs[]` port may specify `radius` in metres, the `retro` tag (draw its pod's braking thrust in place of a pod retro nozzle),
or `vector` angles (`up_deg`, `down_deg`, `left_deg`, `right_deg`) for a plume that swings against requested side thrust.

Checks: `test_centauri_minbari_craft.py` and `test_ea_shuttles.py` had 129 cases together at T58; the first has 79 after T97.
`tests/integration/test_centauri_minbari_craft.gd` covers six import, flight, drive, weapon, plume, break-up and combat cases.
Flight sheets are in `references/screenshots/M10-T58 Centauri shuttle and Minbari Flyer/stage2/`; visual approval remains a
maintainer review `(H)`.
