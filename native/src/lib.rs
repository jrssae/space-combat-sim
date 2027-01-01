// Entry point of the game's native library: registers every native class with Godot.
use godot::prelude::*;

mod bolt_kernels;
mod bolt_rows;
mod brain;
mod brain_behaviours;
mod brain_maths;
mod brain_step;
mod cannons;
mod civilian;
mod constants;
mod contact_field;
mod flight_step;
mod hit_sweep;
mod hull_ahead;
mod off_hull;
mod keep_clear;
mod keep_out;
mod kernels;
mod native_probe;
mod source_hash;
mod pilot_kernels;
mod ram_phase;
mod relations;
mod row_commands;
mod rows;
mod sim_core;
mod threads;
mod v3;
mod weapon_kernels;
mod weapon_maths;
mod wreckage;

// M9-T04: the kernels' maths give the bits recorded on Linux, on every platform.
#[cfg(test)]
mod maths_golden;

struct ScsNative;

#[gdextension]
unsafe impl ExtensionLibrary for ScsNative {
    // On a Mac the library starts before the renderer, to set how the renderer compiles shaders.
    #[cfg(target_os = "macos")]
    fn min_level() -> InitLevel {
        InitLevel::Servers
    }

    #[cfg(target_os = "macos")]
    fn on_stage_init(stage: InitStage) {
        if stage == InitStage::Servers {
            metal_shaders::speed_up_first_launch();
        }
    }
}

// How a Mac's first launch compiles its shaders.
#[cfg(target_os = "macos")]
mod metal_shaders;

// Ending the process when the engine's shutdown hangs.
mod process_exit;

// M4-T34: the cheaper bolt read at the core's sync points.
mod bolt_sync;

// M4-T34: the hit broad phase's grid with hashed cells, an engine-free kernel.
mod sweep_cells;

// M4-T21: the low-attention tier's rows and integrator, and the core's shell around them.
mod rotor_rows;
mod rotors;
mod tier;
mod tier_rows;

// How the tier's rows are drawn: the instances of every mesh, an engine-free kernel, and the core's shell around it.
mod tier_draw;
mod tier_draw_rows;

// M4-T22: the low-attention tier's fire, an engine-free kernel.
mod tier_fire;

// M5-T21: the defensive turrets, engine-free kernels and the core's shell around them.
mod grid_kernels;
mod gun_house;
mod gun_house_rows;
mod turret_fold;
mod turret_fold_rows;
mod turret_kernels;
mod turret_rows;
// M10-T13: the interceptor batteries the grid and the capitals share, an engine-free kernel.
mod intercept_kernels;

// M5-T28: the engine voices' ship query, an engine-free kernel and the core's shell around it.
mod voice_kernels;
mod voice_rows;
// M4-T23: the player's radar sphere, an engine-free kernel, and its shell.
mod radar_kernel;
mod radar_plot;
// A station's outline on it, an engine-free kernel and its shell.
mod radar_hull;
mod radar_outline;

// M6-T02: the ephemeris and the gravity on test particles, engine-free kernels (wired in by M6-T04).
mod ephemeris;
mod gravity;

// M6-T03: the ephemeris's binding for GDScript.
mod ephemeris_binding;

// M6-T04: the free-falling frame, an engine-free kernel, and its shell on the core.
mod friend_lane;
mod frame;
mod frame_rows;

// M5-T33: the ram tracker, an engine-free kernel, and its shell over Jolt's contacts and the core's rows.
mod ram_contacts;
mod ram_tracker;

// M6-T06: the static rows' shift (L4).
mod static_rows;

// M6-T21: which rocks live as Jolt bodies, an engine-free kernel and its shell over the core's rows.
mod rock_stream;

// M7-T06: big hulls with a surface of their own (the station), an engine-free kernel the core, the rams and the brains read.
mod solid_point;
// A station as a target: where its attackers aim, an engine-free kernel their brains and guns share.
mod station_target;
// What raiders prey on and who shoots at them, an engine-free kernel their brains, the far tier's guns and the core share.
mod prey;
mod prey_rows;
mod surface;
mod surface_rows;
// The jumpgates' arms, as the pilots and captains steer round them.
mod gate_rows;
// M10-T19: a carrier's docking, an engine-free kernel and its rows for GDScript.
mod dock_kernels;
mod dock_rows;
mod dock_watch;

// The lock on stealthy ships, an engine-free kernel; the core's methods around it are in `sim_core/stealth.rs`.
mod stealth;
// Where a side still fights, an engine-free kernel.
mod fights;

// M10-T115: the lane run into a jump gate's mouth, an engine-free kernel the brains' job flies and its calls for GDScript.
mod lane_run;
mod lane_run_rows;
// How a ship comes to rest at a point ahead, its turn about counted, an engine-free kernel.
mod stopping;

// M10-T09: the blast model's reach, an engine-free kernel and its shell on the core.
mod blast_kernels;
mod blast_rows;

// M10-T12: the capital beams, an engine-free kernel and its rows for GDScript.
mod beam_kernels;
mod beam_rows;

// Batches of hits landed on the damage store, and the answer GDScript reads of one: beams, far fire, blasts.
mod landing_batch;

// M10-T14: the capital turrets and missile launchers, an engine-free kernel and its rows for GDScript.
// M10-T85: far capitals fire as seeded rolls on the tier rows, stepped by the capital guns' shell.
mod capital_far_fire;
mod capital_far_pulses;
mod capital_far_rows;
mod capital_gun_arcs;
mod capital_gun_kernels;
mod capital_gun_rows;
mod capital_gun_uneven_rows;
mod capital_targets;
mod capital_tube_rows;
mod round_pace;
// Guns and beams locked ahead whose shots cross at the target's range, shared by the kernels above.
mod crossing_kernels;
// A capital's guns, beams and mine layers on its pilot's trigger, shared by the kernels above.
mod on_trigger;
// M10-T13: the capitals' interceptor batteries, an engine-free kernel stepped by the capital guns' shell.
mod capital_intercepts;
// M10-T16: the capital ships' helm and brain, engine-free kernels and the core's shell around them.
mod capital_brain;
mod capital_brain_rows;
mod capital_helm;
// M10-T15: mines and minefields, engine-free kernels and the core's shell around them.
mod mine_kernels;
mod mine_layers;
mod mine_rows;
mod missile_racks;
// M10-T75: the damage store (every hull's, section's and part's points), an engine-free kernel and its shell for GDScript.
mod damage_rows;
mod damage_store;
// M10-T76: every blast and its chain landed in one native batch on the damage store.
mod blast_batch;
// M10-T68: the ram resolver's swept test shape by shape, an engine-free kernel with a tree per hull, and its shell.
mod ram_sweep;
mod ram_sweep_rows;

// Ships that fly through a jump vortex's wall: an engine-free kernel and its shell.
mod vortex_wall_rows;
mod vortex_walls;
