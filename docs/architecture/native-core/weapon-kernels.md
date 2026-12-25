# Native core: The weapon kernels (T20).

## The weapon kernels (T20).
```
native/src/weapon_kernels.rs      a gun's limited turn, the angle between two directions, a missile's proportional navigation;
                                  plain data in and out, no engine type
native/src/weapon_maths.rs        ScsWeaponMaths: the same maths and `brain_maths::solve` (the lead), for the tests only
```

- **What it is.** The aim and guidance maths of the capitals' guns and launchers (`capital_gun_kernels`, section 22.7). The rest
  of T20's weapon rows (picks, beams, launches and interceptors of M4's stand-in capitals) went with the stand-ins (M10-T45): the
  capitals' own kernels decide them (`capital_gun_rows.rs`, `beam_rows.rs`), the mines are `MineField` (section 22.9) and the
  ships' defensive turrets `turret_kernels.rs` (section 17.13's turrets).
- **Bit for bit.** The kernels repeat the engine's arithmetic: `InterceptMath.solve` in 64 bits, the limited turn as the
  engine's `angle_to` (`atan2f`) and axis-angle `rotated`, proportional navigation with a scalar rounded to 32 bits before it
  scales a vector, and the same comparisons (`<` and `<=`).
- **Thread-ready.** Each kernel is a pure function: no statics, no interior mutability, no caches.
- **Tests**: `test_turret_kernel` (the aim maths on seeded inputs against `tests/fixtures/parity/turret_kernel.json`),
  `test_missile_kernel` (the guidance on seeded inputs against its recording), `test_missile_guidance` (a crossing fighter hit
  within the missile's life, missed at a tenth of the turn rate), `test_weapon_rows_battle` (a seeded 30 s `battle` at 100 with
  its capitals Omegas: hits within 10 %), and `test_sim_core`'s engine-free check of `weapon_kernels.rs`.
