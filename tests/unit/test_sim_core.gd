extends SimCoreCase
## The engine-free guard (architecture §17.13): the native kernels, row tables, brains, tiers, weapons and the step job hold
## no way to the engine, the native maths never reach the C runtime, and the sync points are the only places the core touches
## the engine. Other tests read its file lists.

# --- the engine seam ---------------------------------------------------------------------------------------------------


## The kernels (`native/src/kernels.rs` and its modules) and the row tables they read (`native/src/rows.rs`) must hold no way to the
## engine: no engine object handle, class, Variant, property read, singleton, instance id, no path into another module of
## the crate and no `godot::` path but the maths and string value types named below. Checked line by line on the source;
## comments are skipped, block comments are refused outright so nothing hides in one.
const KERNEL_FILE: String = "res://native/src/kernels.rs"
const KERNEL_CHILD_FILES: Array[String] = ["res://native/src/kernels/contact.rs", "res://native/src/kernels/sweep.rs",
		"res://native/src/kernels/ram.rs", "res://native/src/kernels/flight.rs", "res://native/src/kernels/pilot.rs", "res://native/src/kernels/round.rs", "res://native/src/kernels/bars.rs",
		"res://native/src/kernels/statics.rs", "res://native/src/kernels/rock_stream.rs", "res://native/src/crossing_kernels/pilots.rs"]
const ROWS_FILE: String = "res://native/src/rows.rs"
const KERNEL_USERS: Array[String] = ["res://native/src/contact_field.rs", "res://native/src/hit_sweep.rs",
		"res://native/src/ram_phase.rs", "res://native/src/flight_step.rs", "res://native/src/pilot_kernels.rs",
		"res://native/src/brain_step.rs"]
## The bolt kernels (M4-T35): the bolt step, the cannon gate and spawn and the multimesh transforms, held to the kernels'
## rules; they import the row tables and the shared vector maths, nothing else.
const BOLT_KERNEL_FILE: String = "res://native/src/bolt_kernels.rs"
const BOLT_KERNEL_USERS: Array[String] = ["res://native/src/bolt_rows.rs", "res://native/src/cannons.rs"]
const BOLT_KERNEL_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::{Basis, Vector3};", "use crate::rows::",
		"use crate::v3::", "use super::*;"]  # super: the quarantine tests (M5-T36)
## The brains' engine-free files (M4-T17): the shared vector maths, the brain maths and the behaviours, held to the kernels'
## rules; they may import each other and the kernels, nothing else.
## M5-T16: the civilians' flight (`civilian.rs`) is one of them, and the behaviours may import it.
const BRAIN_FILES: Array[String] = ["res://native/src/v3.rs", "res://native/src/brain_maths.rs", "res://native/src/hull_ahead.rs",
		"res://native/src/brain_behaviours.rs", "res://native/src/civilian.rs", "res://native/src/prey.rs", "res://native/src/keep_out.rs", "res://native/src/stopping.rs",
		"res://native/src/brain_behaviours/steer.rs", "res://native/src/brain_behaviours/tick.rs",
		"res://native/src/brain_behaviours/ram.rs", "res://native/src/brain_behaviours/retreat.rs",
		"res://native/src/brain_behaviours/evade.rs", "res://native/src/brain_behaviours/attack.rs",
		"res://native/src/brain_behaviours/attack_brain.rs", "res://native/src/brain_behaviours/attack_slash.rs",
		"res://native/src/brain_behaviours/guard.rs", "res://native/src/brain_behaviours/formation.rs",
		"res://native/src/brain_behaviours/rally.rs", "res://native/src/brain_behaviours/follow_path.rs",
		"res://native/src/brain_behaviours/idle.rs", "res://native/src/brain_behaviours/reach.rs", "res://native/src/brain_behaviours/way_out.rs",
		"res://native/src/brain_behaviours/mirror.rs", "res://native/src/brain_behaviours/think.rs", "res://native/src/brain_behaviours/sweep.rs"]
## The behaviours' modules import each other through their parent (`use super::`), and the parent its modules (`use self::`).
const BRAIN_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::Vector3;", "use godot::builtin::{Basis, Vector3};",
		"use crate::rows::", "use crate::v3::", "use crate::brain_maths::", "use crate::kernels::", "use crate::civilian;", "use crate::hull_ahead::", "use crate::stopping::",
		"use crate::prey;", "use crate::prey::", "use crate::stealth;", "use crate::surface;", "use crate::keep_out::", "use crate::keep_out;", "use crate::capital_brain::", "use crate::station_target::", "use super::", "use self::"]
## The big hulls' surfaces (M7-T06): the station's volumes, nearest points, the sweep and the drum's skin speed, held to the
## kernels' rules; they import the row tables and the vector maths only. The core's shell (`surface_rows.rs`) reaches them.
const SURFACE_KERNEL_FILE: String = "res://native/src/surface.rs"
const SURFACE_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::rows::", "use crate::v3::"]
const SURFACE_PART_FILES: Array[String] = ["res://native/src/surface/way.rs", "res://native/src/surface/inside.rs"]  # a pilot's way round one; its box
const SOLID_POINT_FILE: String = "res://native/src/solid_point.rs"  # where a hull is solid, to aim at
const SOLID_POINT_USE_ALLOWED: Array[String] = ["use crate::rows::", "use crate::surface::", "use super::*;"]
const STATION_TARGET_FILE: String = "res://native/src/station_target.rs"  # where a station's attackers aim, for their brains and guns
const STATION_TARGET_USE_ALLOWED: Array[String] = ["use godot::builtin::Vector3;", "use crate::rows::", "use crate::surface::", "use crate::turret_kernels::", "use crate::v3::"]
const RELATIONS_FILE: String = "res://native/src/relations.rs"  # how the factions regard each other, which every kernel may read
const KERNEL_FORBIDDEN: Array[String] = ["Gd<", "Variant", "InstanceId", "instance_id", "singleton", "PhysicsServer",
		"godot_error", "godot_print", "godot_warn", "#[func]", "#[godot_api]", "GodotClass", ".get(&", ".call(", "Node",
		"RigidBody", "StringName", "GString", "Scs", "pub use", "/*", "unsafe"]
const ROWS_FORBIDDEN: Array[String] = ["Gd<", "Variant", "InstanceId", "instance_id", "singleton", "PhysicsServer",
		"godot_error", "godot_print", "godot_warn", "#[func]", "#[godot_api]", "GodotClass", ".get(&", ".call(", "Node",
		"RigidBody", "Scs", "pub use", "/*", "unsafe", "Object", "Array", "Packed", "GString"]
## The only `use` lines the kernels may hold: the standard library, two maths builtins, and the row tables' plain data.
const KERNEL_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::Vector3;", "use godot::builtin::{Basis, Vector3};",
		"use crate::rows::{Bolts, FLAG_RIGID, Rows};", "use crate::rows::{FLAG_RIGID, Rows};", "use crate::rows::{Rows, SurfaceVolume};", "use crate::rows::Rows;", "use super::pilot::",
		"use crate::v3::", "use crate::surface;", "use crate::station_target::", "use crate::rows::seen_ix;"]  # surface: the big hulls' volumes (M7-T06), engine-free too
## The only `use` lines the row tables may hold: the standard library and the value types the columns are made of. No engine
## string: the worker threads share the rows (M4-T18), and an engine string cannot be shared between threads.
const ROWS_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::{Basis, Vector3};"]
## The defensive turrets' kernels (M5-T21): the mounts, the attacker memory, the pick (run in the AI job) and the aim, gate
## and shot, held to the kernels' rules; they import the row tables, the vector maths and the brains' intercept maths.
const TURRET_KERNEL_FILE: String = "res://native/src/turret_kernels.rs"
const TURRET_KERNEL_FILES: Array[String] = [TURRET_KERNEL_FILE, "res://native/src/turret_kernels/own_hull.rs",
		"res://native/src/turret_kernels/rig.rs", "res://native/src/turret_kernels/twins.rs", "res://native/src/turret_kernels/hunt.rs"]
const TURRET_KERNEL_USERS: Array[String] = ["res://native/src/turret_rows.rs", "res://native/src/brain_step.rs"]
const TURRET_KERNEL_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::{Basis, Vector3};",
		"use godot::builtin::Vector3;", "use crate::rows::", "use crate::stealth;", "use crate::v3::", "use crate::brain_maths::", "use crate::grid_kernels::", "use crate::intercept_kernels::", "use crate::round_pace::",
		"use crate::kernels::contact::", "use super::", "use self::"]
## The station grid's kinds (M7-T07): the guns' pick, the latch and the interceptors, held to the kernels' rules.
const GRID_KERNEL_FILE: String = "res://native/src/grid_kernels.rs"
const GRID_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::capital_far_fire::far_aim;",
		"use crate::capital_gun_kernels::aim_allowance;", "use crate::intercept_kernels::", "use crate::kernels::contact::", "use crate::rows::",
		"use crate::stealth;", "use crate::surface;", "use crate::sweep_cells::", "use crate::turret_kernels::", "use crate::v3::"]
## The interceptor batteries the grid and the capitals share (M10-T13): held to the kernels' rules; they import the row tables,
## the surfaces' maths, the broad phase's cells, the turret kernels' frames and the brains' lead only. The grid's shell
## (`turret_rows.rs`) and the capitals' kernel (`capital_intercepts.rs`) both call it.
## The lane run into a jump gate's mouth (M10-T115): the brains' job flies a lined-up ship with it; its shell is `ScsLaneRun`.
const LANE_RUN_FILE: String = "res://native/src/lane_run.rs"
const LANE_RUN_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::brain_maths::", "use crate::kernels::{bars, pilot};", "use crate::rows::Rows;", "use crate::stopping;", "use crate::v3::"]
const LANE_RUN_USERS: Array[String] = ["res://native/src/lane_run_rows.rs", "res://native/src/brain_step.rs"]
const INTERCEPT_KERNEL_FILE: String = "res://native/src/intercept_kernels.rs"
const INTERCEPT_KERNEL_USE_ALLOWED: Array[String] = ["use std::collections::", "use godot::builtin::{Basis, Vector3};",
		"use crate::brain_maths::Lead;", "use crate::round_pace::", "use crate::rows::", "use crate::surface;", "use crate::sweep_cells::", "use crate::turret_kernels::", "use crate::v3::"]
## The capitals' interceptor batteries (M10-T13): the guarded sets, the perceived hostility and the batteries' tick on the shared
## model, held to the kernels' rules. The shell (`capital_gun_rows.rs`) is what GDScript reaches.
const CAPITAL_INTERCEPT_FILE: String = "res://native/src/capital_intercepts.rs"
const CAPITAL_INTERCEPT_USE_ALLOWED: Array[String] = ["use std::collections::", "use godot::builtin::Vector3;",
		"use crate::round_pace::", "use crate::capital_far_fire::", "use crate::capital_gun_arcs as arcs;", "use crate::capital_gun_kernels::", "use crate::intercept_kernels::",
		"use crate::rows::", "use crate::sweep_cells::", "use crate::turret_kernels", "use crate::v3::", "use crate::capital_targets::"]
## The docking kernel (M10-T19): held to the kernels' rules; its shell (`dock_rows.rs`) is what GDScript reaches.
const DOCK_KERNEL_FILES: Array[String] = ["res://native/src/dock_kernels.rs", "res://native/src/dock_kernels/lane.rs", "res://native/src/dock_kernels/draw.rs", "res://native/src/dock_kernels/ahead.rs", "res://native/src/off_hull.rs"]
const DOCK_KERNEL_USER: String = "res://native/src/dock_rows.rs"
const DOCK_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::v3::", "use lane::", "use super::{", "use crate::hull_ahead::", "use crate::rows::Rows;"]
## Which hulls a blast touches, held to the kernels' rules. The shell (`blast_rows.rs`) is what GDScript reaches.
const BLAST_KERNEL_FILE: String = "res://native/src/blast_kernels.rs"
const BLAST_KERNEL_USER: String = "res://native/src/blast_rows.rs"
const BLAST_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::rows::", "use crate::surface::", "use crate::v3::"]
const CAPITAL_TARGETS_FILE: String = "res://native/src/capital_targets.rs"  # what the beams' and the guns' mounts take for a target
## The capital beams, held to the kernels' rules; the shell (`beam_rows.rs`) is what GDScript reaches.
const BEAM_KERNEL_FILES: Array[String] = ["res://native/src/beam_kernels.rs", "res://native/src/beam_kernels/bay_lane.rs", "res://native/src/beam_kernels/burning.rs", "res://native/src/beam_kernels/hold.rs", "res://native/src/beam_kernels/piloted.rs", "res://native/src/beam_kernels/pod.rs", "res://native/src/keep_clear.rs"]
const BEAM_KERNEL_USER: String = "res://native/src/beam_rows.rs"
const BEAM_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::rows::", "use crate::surface::",
		"use crate::crossing_kernels::", "use crate::friend_lane::", "use crate::on_trigger::", "use crate::stealth;", "use crate::v3::", "use super::{", "use hold::", "use bay_lane::",
		"use crate::capital_gun_arcs::", "use crate::turret_kernels as tk;", "use godot::builtin::Vector3;", "use crate::station_target::", "use crate::capital_targets::", "use crate::keep_clear::", "use super::*;"]
## The check for friends in a capital's line of fire, which the gun and beam kernels ask, and the guns' side of it.
## A guided round's speed and turn through its life, for the launchers, the far ships' rounds and whoever aims at one.
const ROUND_PACE_FILE: String = "res://native/src/round_pace.rs"
const ROUND_PACE_USE_ALLOWED: Array[String] = ["use godot::builtin::Vector3;", "use crate::brain_maths::", "use crate::rows::", "use crate::v3::"]
const GUN_SPEC_FILE: String = "res://native/src/capital_gun_kernels/spec.rs"
const GUN_SPEC_USE_ALLOWED: Array[String] = ["use super::FLIGHT_SHARE;", "use crate::round_pace::Pace;", "use crate::turret_kernels::Gun;"]
const FRIEND_LANE_FILE: String = "res://native/src/friend_lane.rs"
const FRIEND_LANE_USE_ALLOWED: Array[String] = ["use godot::builtin::Vector3;", "use crate::kernels::pilot::CLEARANCE_M;", "use crate::rows::",
		"use crate::surface::", "use crate::v3::"]
const GUN_FRIENDS_FILE: String = "res://native/src/capital_gun_kernels/friends.rs"
const GUN_FRIENDS_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use super::{", "use crate::brain_maths::solve;", "use crate::friend_lane::",
		"use crate::round_pace::", "use crate::v3::", "use crate::weapon_kernels::", "use crate::station_target::"]
## The line of a gun or beam locked ahead: where the two sides' shots cross. Its users are the gun and the beam kernels.
const CROSSING_KERNEL_FILE: String = "res://native/src/crossing_kernels.rs"
const CROSSING_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::v3::"]
## The capital guns and launchers (M10-T14): the mounts' pick, aim and fire and the missiles' guidance, held to the kernels'
## rules; they import the row tables, the surfaces' and the brains' maths, the turret kernels' aim and the missile
## steering only. The shell (`capital_gun_rows.rs`) is what GDScript reaches.
const CAPITAL_GUN_KERNEL_FILE: String = "res://native/src/capital_gun_kernels.rs"
const CAPITAL_GUN_KERNEL_USER: String = "res://native/src/capital_gun_rows.rs"
const CAPITAL_GUN_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::brain_maths::",
		"use crate::capital_gun_arcs as arcs;", "use crate::crossing_kernels::", "use crate::friend_lane::", "use crate::gun_house::", "use crate::intercept_kernels::", "use crate::on_trigger::", "use crate::rows::", "use crate::stealth;", "use crate::surface::", "use crate::turret_fold::", "use crate::turret_kernels::", "use crate::v3::", "use crate::weapon_kernels::", "use friends::", "use launchers::", "use locked_ahead::", "use upkeep::", "use crate::station_target::", "use crate::capital_targets::", "use crate::keep_clear::"]
const LOCKED_AHEAD_FILE: String = "res://native/src/capital_gun_kernels/locked_ahead.rs"  # guns whose shots cross at the target's range
const LOCKED_AHEAD_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use godot::builtin::Vector3;", "use crate::brain_maths::",
		"use crate::crossing_kernels::", "use crate::friend_lane::", "use crate::rows::", "use crate::turret_kernels::", "use crate::v3::", "use super::{", "use crate::station_target::"]
## Their part for the mounts on a pilot's trigger, and what those share with the beams and the mine layers.
const PILOTED_FILE: String = "res://native/src/capital_gun_kernels/piloted.rs"
const PILOTED_USE_ALLOWED: Array[String] = ["use crate::capital_targets::", "use godot::builtin::{Basis, Vector3};", "use crate::on_trigger::", "use crate::stealth;", "use crate::turret_kernels as tk;", "use crate::v3::", "use super::{"]
## Their part for the guns that take turns, the launchers and the guided rounds, and for the missiles a fighter carries under its wings.
const RAIN_FILE: String = "res://native/src/capital_gun_kernels/rain.rs"  # guns that fire unevenly
const RAIN_USE_ALLOWED: Array[String] = ["use super::Mount;", "use crate::turret_kernels::unit_hash;"]
const LAUNCHER_FILES: Array[String] = ["res://native/src/capital_gun_kernels/housemates.rs", "res://native/src/capital_gun_kernels/charged.rs", "res://native/src/capital_gun_kernels/turns.rs", "res://native/src/capital_gun_kernels/aim_again.rs", "res://native/src/capital_gun_kernels/saving.rs", "res://native/src/capital_gun_kernels/launchers.rs", "res://native/src/capital_gun_kernels/racks.rs", "res://native/src/capital_gun_kernels/one_by_one.rs", "res://native/src/capital_gun_kernels/upkeep.rs"]
const LAUNCHERS_USE_ALLOWED: Array[String] = ["use crate::capital_targets::", "use godot::builtin::{Basis, Vector3};", "use godot::builtin::Basis;", "use godot::builtin::Vector3;", "use crate::on_trigger::", "use crate::tier_fire::roll;", "use crate::stealth;", "use crate::round_pace::",
		"use crate::friend_lane::", "use crate::rows::", "use crate::turret_kernels as tk;", "use crate::v3::", "use crate::weapon_kernels::", "use super::", "use crate::station_target::"]
const ON_TRIGGER_FILE: String = "res://native/src/on_trigger.rs"
## The guns that turn through an arc, the turrets that fold, and the housings with several weapons on them: held to the kernels' rules; they import the mounts and the turrets' maths.
const CAPITAL_GUN_ARC_FILES: Array[String] = ["res://native/src/capital_gun_arcs.rs", "res://native/src/turret_fold.rs", "res://native/src/gun_house.rs"]
const CAPITAL_GUN_ARCS_USE_ALLOWED: Array[String] = ["use std::f64::consts::", "use godot::builtin::Vector3;", "use godot::builtin::{Basis, Vector3};", "use crate::v3::",
		"use crate::capital_gun_arcs as arcs;", "use crate::capital_gun_kernels::", "use crate::intercept_kernels::", "use crate::turret_kernels", "use crate::capital_targets::", "use crate::station_target::", "use crate::weapon_kernels::"]
## The far capitals' fire (M10-T85), a far ship's mounts as seeded rolls, and its batteries' shared pulses (shell: `capital_gun_rows.rs`).
const CAPITAL_FAR_PULSES_FILE: String = "res://native/src/capital_far_pulses.rs"
const CAPITAL_FAR_FIRE_FILE: String = "res://native/src/capital_far_fire.rs"
const CAPITAL_FAR_FIRE_USE_ALLOWED: Array[String] = ["use std::collections::HashMap;", "use godot::builtin::{Basis, Vector3};", "use crate::capital_far_pulses::", "use crate::capital_gun_arcs as arcs;", "use crate::capital_gun_kernels::",
		"use crate::rows::", "use crate::surface::", "use crate::tier_fire::roll;", "use crate::turret_kernels as tk;", "use crate::v3::", "use crate::station_target::"]
## The mines and their layers (M10-T15): a mine's triggers, touches, flights and the battle's laying, held to the kernels' rules;
## they import the row tables, the surfaces' and the vector maths (and each other). Their shell is `mine_rows.rs`.
## The damage store (M10-T75): every hull's, section's and part's points, the rules, the beams' batch and the blasts' maths
## (M10-T76), held to the kernels' rules; they import the maths and each other only. The shells (`damage_rows.rs`, `beam_rows.rs`,
## `blast_batch.rs`) are what GDScript reaches.
const DAMAGE_KERNEL_FILES: Array[String] = ["res://native/src/damage_store.rs", "res://native/src/damage_store/capital.rs",
		"res://native/src/damage_store/station.rs", "res://native/src/damage_store/landing.rs",
		"res://native/src/damage_store/blasts.rs", "res://native/src/damage_store/healing.rs", "res://native/src/damage_store/mending.rs"]
const DAMAGE_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::Vector3;", "use godot::builtin::{Basis, Vector3};",
		"use std::collections::HashMap;", "use crate::v3::", "use super::", "use capital::", "use station::"]
## Where a side still fights, for a ship that may come back: it imports the row tables, the turrets' relations and the vector maths.
const FIGHTS_FILE: String = "res://native/src/fights.rs"
const MINE_KERNEL_FILES: Array[String] = ["res://native/src/mine_kernels.rs", "res://native/src/mine_layers.rs"]
const MINE_KERNEL_USER: String = "res://native/src/mine_rows.rs"
const MINE_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::Vector3;", "use crate::capital_gun_kernels::",
		"use crate::mine_kernels::", "use crate::on_trigger::", "use crate::rows::", "use crate::surface::", "use crate::v3::"]
## The capital ships' helm and brain (M10-T16): the helm's command, the brain's states, targets and attitude, held to the
## kernels' rules; they import the row tables, the surfaces' and the brains' maths, the contact grid and the fighters'
## avoidance (for the rocks ahead), the guns' question whether a friend stands in a line, and each other only. The shell (`capital_brain_rows.rs`) is what GDScript reaches; the AI
## job (`brain_step.rs`) thinks them.
const CAPITAL_BRAIN_FILES: Array[String] = ["res://native/src/capital_helm.rs", "res://native/src/capital_helm/post.rs", "res://native/src/capital_brain.rs", "res://native/src/capital_brain/on_post.rs",
		"res://native/src/capital_brain/attitude.rs", "res://native/src/capital_brain/targets.rs", "res://native/src/capital_brain/aim.rs",
		"res://native/src/capital_brain/launch.rs", "res://native/src/capital_brain/rocks.rs", "res://native/src/capital_brain/apart.rs",
		"res://native/src/capital_brain/clear_shot.rs", "res://native/src/capital_brain/stations.rs", "res://native/src/capital_brain/points.rs", "res://native/src/capital_brain/retreat.rs",
		"res://native/src/capital_brain/fields.rs", "res://native/src/capital_brain/gaps.rs", "res://native/src/capital_brain/bends.rs", "res://native/src/capital_brain/steady.rs", "res://native/src/capital_brain/bystanders.rs", "res://native/src/capital_brain/bystanders/line.rs", "res://native/src/capital_brain/own_carrier.rs", "res://native/src/capital_brain/runs.rs", "res://native/src/brain_behaviours/capital_run.rs"]
const CAPITAL_BRAIN_USE_ALLOWED: Array[String] = ["use crate::stealth;", "use std::sync::Arc;", "use std::cell::Cell;", "use std::f64::consts::", "use godot::builtin::Vector3;",
		"use godot::builtin::{Basis, Vector3};", "use crate::brain_maths::", "use crate::capital_helm::", "use crate::rows::",
		"use crate::friend_lane::", "use crate::keep_out::", "use crate::off_hull::", "use crate::surface::", "use crate::surface;", "use crate::v3::", "use crate::capital_brain::", "use crate::kernels::contact::",
		"use crate::kernels::pilot::", "use super::", "use crate::prey;", "use crate::station_target::", "use crate::station_target;", "use crate::turret_kernels::AimPoint;"]
## The engine voices' ship query (M5-T28): the ships near the listener from the rows, held to the kernels' rules; it imports
## the row tables and the vector maths only. The shell (`voice_rows.rs`) is what reaches it.
const VOICE_KERNEL_FILE: String = "res://native/src/voice_kernels.rs"
const VOICE_KERNEL_USER: String = "res://native/src/voice_rows.rs"
const VOICE_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::Vector3;", "use crate::rows::", "use crate::v3::"]
## The ram tracker (M5-T33): contacts, windows and one ram per pair per collision, held to the kernels' rules; it imports the
## vector maths only. The shell (`ram_contacts.rs`) reads Jolt and the rows for it.
const RAM_TRACKER_FILE: String = "res://native/src/ram_tracker.rs"
const RAM_TRACKER_USER: String = "res://native/src/ram_contacts.rs"
const RAM_TRACKER_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::Vector3;", "use crate::v3::"]
## The core's worker threads (M4-T18): engine-free, the standard library and rayon only.
const THREADS_FILE: String = "res://native/src/threads.rs"
const THREADS_USE_ALLOWED: Array[String] = ["use std::", "use rayon::"]


# Every non-comment line of `path` that names a forbidden token, a path into the crate, or a `godot::` path outside an
# allowed `use` line.
static func _engine_free_violations(path: String, forbidden: Array[String], use_allowed: Array[String]) -> PackedStringArray:
	var found := PackedStringArray()
	var source: String = FileAccess.get_file_as_string(path)
	if source.length() < 200:
		found.append("%s: missing or empty" % path)
		return found
	var lines: PackedStringArray = source.split("\n")
	for i: int in lines.size():
		var line: String = lines[i]
		var code: String = line.strip_edges()
		if code.begins_with("//"):
			continue  # comments may name what the code must not
		for token: String in forbidden:
			if line.contains(token):
				found.append("%s:%d: %s (%s)" % [path.get_file(), i + 1, code, token])
		if code.begins_with("use "):
			var allowed: bool = use_allowed.any(func(prefix: String) -> bool: return code.begins_with(prefix))
			if not allowed and not code.begins_with("use crate::relations"):
				found.append("%s:%d: %s (an import outside the allow-list)" % [path.get_file(), i + 1, code])
			continue
		# Outside a `use` line, no path leaves the module: not into the crate, not up a level, not into godot.
		for path_token: String in ["crate::", "super::", "godot::"]:
			if line.contains(path_token):
				found.append("%s:%d: %s (%s)" % [path.get_file(), i + 1, code, path_token])
	return found


func test_the_kernels_hold_no_engine_type() -> void:
	var violations: PackedStringArray = _engine_free_violations(KERNEL_FILE, KERNEL_FORBIDDEN, KERNEL_USE_ALLOWED)
	for kernel_file: String in KERNEL_CHILD_FILES:
		violations.append_array(_engine_free_violations(kernel_file, KERNEL_FORBIDDEN, KERNEL_USE_ALLOWED))
	violations.append_array(_engine_free_violations(ROWS_FILE, ROWS_FORBIDDEN, ROWS_USE_ALLOWED))
	violations.append_array(_engine_free_violations(RELATIONS_FILE, KERNEL_FORBIDDEN, [] as Array[String]))
	violations.append_array(_engine_free_violations(BOLT_KERNEL_FILE, KERNEL_FORBIDDEN, BOLT_KERNEL_USE_ALLOWED))
	for user: String in BOLT_KERNEL_USERS:
		assert_true(FileAccess.get_file_as_string(user).contains("use crate::bolt_kernels"), "%s reads the bolt kernels" % user)
	for brain_file: String in BRAIN_FILES:
		violations.append_array(_engine_free_violations(brain_file, KERNEL_FORBIDDEN, BRAIN_USE_ALLOWED))
	violations.append_array(_engine_free_violations(THREADS_FILE, KERNEL_FORBIDDEN, THREADS_USE_ALLOWED))
	for turret_file: String in TURRET_KERNEL_FILES:
		violations.append_array(_engine_free_violations(turret_file, KERNEL_FORBIDDEN, TURRET_KERNEL_USE_ALLOWED))
	violations.append_array(_engine_free_violations(GRID_KERNEL_FILE, KERNEL_FORBIDDEN, GRID_KERNEL_USE_ALLOWED))
	assert_true(FileAccess.get_file_as_string("res://native/src/turret_rows.rs").contains("use crate::grid_kernels::"), "the turrets' shell reads the grid's kernels")
	violations.append_array(_engine_free_violations(VOICE_KERNEL_FILE, KERNEL_FORBIDDEN, VOICE_KERNEL_USE_ALLOWED))
	violations.append_array(_engine_free_violations(RAM_TRACKER_FILE, KERNEL_FORBIDDEN, RAM_TRACKER_USE_ALLOWED))
	violations.append_array(_engine_free_violations(SURFACE_KERNEL_FILE, KERNEL_FORBIDDEN, SURFACE_KERNEL_USE_ALLOWED) + _engine_free_violations(SURFACE_PART_FILES[0], KERNEL_FORBIDDEN, SOLID_POINT_USE_ALLOWED) + _engine_free_violations(SURFACE_PART_FILES[1], KERNEL_FORBIDDEN, SOLID_POINT_USE_ALLOWED))
	violations.append_array(_engine_free_violations(SOLID_POINT_FILE, KERNEL_FORBIDDEN, SOLID_POINT_USE_ALLOWED) + _engine_free_violations(STATION_TARGET_FILE, KERNEL_FORBIDDEN, STATION_TARGET_USE_ALLOWED))
	assert_true(FileAccess.get_file_as_string("res://native/src/surface_rows.rs").contains("use crate::surface;"), "the core's shell reads the surfaces")
	for path: String in DOCK_KERNEL_FILES:
		violations.append_array(_engine_free_violations(path, KERNEL_FORBIDDEN, DOCK_KERNEL_USE_ALLOWED))
		assert_false(FileAccess.get_file_as_string(path).contains("static mut"), "no shared state in the docking kernel")
	assert_true(FileAccess.get_file_as_string(DOCK_KERNEL_USER).contains("use crate::dock_kernels::"), "the shell reads the docking kernel")
	violations.append_array(_engine_free_violations(BLAST_KERNEL_FILE, KERNEL_FORBIDDEN, BLAST_KERNEL_USE_ALLOWED))
	assert_true(FileAccess.get_file_as_string(BLAST_KERNEL_USER).contains("use crate::blast_kernels"), "the shell reads the blast kernel")
	assert_false(FileAccess.get_file_as_string(BLAST_KERNEL_FILE).contains("static mut"), "no shared state in the blast kernel")
	violations.append_array(_engine_free_violations(CAPITAL_TARGETS_FILE, KERNEL_FORBIDDEN, ["use godot::builtin::Vector3;", "use crate::rows::", "use crate::station_target::"]))
	for path: String in BEAM_KERNEL_FILES:
		violations.append_array(_engine_free_violations(path, KERNEL_FORBIDDEN, BEAM_KERNEL_USE_ALLOWED))
		assert_false(FileAccess.get_file_as_string(path).contains("static mut"), "no shared state in the beam kernel")
	violations.append_array(_engine_free_violations(CROSSING_KERNEL_FILE, KERNEL_FORBIDDEN, CROSSING_KERNEL_USE_ALLOWED))
	assert_true(FileAccess.get_file_as_string(BEAM_KERNEL_USER).contains("use crate::beam_kernels"), "the shell reads the beam kernel")
	for path: String in DAMAGE_KERNEL_FILES:
		violations.append_array(_engine_free_violations(path, KERNEL_FORBIDDEN, DAMAGE_KERNEL_USE_ALLOWED))
		assert_false(FileAccess.get_file_as_string(path).contains("static mut"), "no shared state in %s" % path.get_file())
	for shell: String in ["res://native/src/damage_rows.rs", "res://native/src/beam_rows.rs"]:
		assert_true(FileAccess.get_file_as_string(shell).contains("use crate::damage_store"), "%s reads the damage store" % shell.get_file())
	for path: String in MINE_KERNEL_FILES:
		violations.append_array(_engine_free_violations(path, KERNEL_FORBIDDEN, MINE_KERNEL_USE_ALLOWED))
		assert_false(FileAccess.get_file_as_string(path).contains("static mut"), "no shared state in %s" % path.get_file())
	assert_true(FileAccess.get_file_as_string(MINE_KERNEL_USER).contains("use crate::mine_kernels::"), "the shell reads the mine kernel")
	violations.append_array(_engine_free_violations(CAPITAL_GUN_KERNEL_FILE, KERNEL_FORBIDDEN, CAPITAL_GUN_KERNEL_USE_ALLOWED))
	violations.append_array(_engine_free_violations(LOCKED_AHEAD_FILE, KERNEL_FORBIDDEN, LOCKED_AHEAD_USE_ALLOWED))
	violations.append_array(_engine_free_violations(PILOTED_FILE, KERNEL_FORBIDDEN, PILOTED_USE_ALLOWED))
	violations.append_array(_engine_free_violations(RAIN_FILE, KERNEL_FORBIDDEN, RAIN_USE_ALLOWED))
	for path: String in LAUNCHER_FILES:
		violations.append_array(_engine_free_violations(path, KERNEL_FORBIDDEN, LAUNCHERS_USE_ALLOWED))
	violations.append_array(_engine_free_violations(ROUND_PACE_FILE, KERNEL_FORBIDDEN, ROUND_PACE_USE_ALLOWED))
	violations.append_array(_engine_free_violations(GUN_SPEC_FILE, KERNEL_FORBIDDEN, GUN_SPEC_USE_ALLOWED))
	violations.append_array(_engine_free_violations(FIGHTS_FILE, KERNEL_FORBIDDEN, LOCKED_AHEAD_USE_ALLOWED))
	violations.append_array(_engine_free_violations(FRIEND_LANE_FILE, KERNEL_FORBIDDEN, FRIEND_LANE_USE_ALLOWED))
	violations.append_array(_engine_free_violations(GUN_FRIENDS_FILE, KERNEL_FORBIDDEN, GUN_FRIENDS_USE_ALLOWED))
	violations.append_array(_engine_free_violations(ON_TRIGGER_FILE, KERNEL_FORBIDDEN, [] as Array[String]))
	assert_true(FileAccess.get_file_as_string(CAPITAL_GUN_KERNEL_USER).contains("use crate::capital_gun_kernels"), "the shell reads the capital gun kernel")
	assert_false(FileAccess.get_file_as_string(CAPITAL_GUN_KERNEL_FILE).contains("static mut"), "no shared state in the capital gun kernel")
	for arc_file: String in CAPITAL_GUN_ARC_FILES:
		violations.append_array(_engine_free_violations(arc_file, KERNEL_FORBIDDEN, CAPITAL_GUN_ARCS_USE_ALLOWED))
		assert_false(FileAccess.get_file_as_string(arc_file).contains("static mut"), "no shared state in %s" % arc_file)
	violations.append_array(_engine_free_violations(CAPITAL_FAR_FIRE_FILE, KERNEL_FORBIDDEN, CAPITAL_FAR_FIRE_USE_ALLOWED))
	violations.append_array(_engine_free_violations(CAPITAL_FAR_PULSES_FILE, KERNEL_FORBIDDEN, ["use std::collections::HashMap;", "use crate::intercept_kernels::"] as Array[String]))
	assert_true(FileAccess.get_file_as_string(CAPITAL_GUN_KERNEL_USER).contains("use crate::capital_far_fire::"), "the shell reads the far fire's kernel")
	assert_false(FileAccess.get_file_as_string(CAPITAL_FAR_FIRE_FILE).contains("static mut"), "no shared state in the far fire's kernel")
	violations.append_array(_engine_free_violations(INTERCEPT_KERNEL_FILE, KERNEL_FORBIDDEN, INTERCEPT_KERNEL_USE_ALLOWED))
	violations.append_array(_engine_free_violations(LANE_RUN_FILE, KERNEL_FORBIDDEN, LANE_RUN_USE_ALLOWED))
	assert_false(FileAccess.get_file_as_string(LANE_RUN_FILE).contains("static mut"), "no shared state in the lane run")
	for user: String in LANE_RUN_USERS:
		assert_true(FileAccess.get_file_as_string(user).contains("use crate::lane_run"), "%s reads the lane run" % user.get_file())
	for path: String in CAPITAL_BRAIN_FILES:
		violations.append_array(_engine_free_violations(path, KERNEL_FORBIDDEN, CAPITAL_BRAIN_USE_ALLOWED))
		assert_false(FileAccess.get_file_as_string(path).contains("static mut"), "no shared state in %s" % path.get_file())
	assert_true(FileAccess.get_file_as_string("res://native/src/capital_brain_rows.rs").contains("use crate::capital_brain::"), "the shell reads the capital brain")
	assert_true(FileAccess.get_file_as_string("res://native/src/brain_step.rs").contains("capital_brain::think_all("),
			"the AI job thinks the capitals")
	violations.append_array(_engine_free_violations(CAPITAL_INTERCEPT_FILE, KERNEL_FORBIDDEN, CAPITAL_INTERCEPT_USE_ALLOWED))
	for path: String in [INTERCEPT_KERNEL_FILE, CAPITAL_INTERCEPT_FILE]:
		assert_false(FileAccess.get_file_as_string(path).contains("static mut"), "no shared state in %s" % path.get_file())
	# One battery model for both (Q81): the grid's shell and the capitals' kernel fire through the same function.
	assert_true(FileAccess.get_file_as_string("res://native/src/turret_rows/interceptors.rs").contains("ik::fire_battery("),
			"the grid's batteries fire through the shared kernel")
	# The capitals' picks and fires in two calls, the ones `fire_battery` is made of, since a turning gun fires only once laid.
	for call: String in ["ik::pick_battery(", "ik::fire_battery_at("]:
		assert_true(FileAccess.get_file_as_string(CAPITAL_INTERCEPT_FILE).contains(call), "the capitals' batteries fire through the shared kernel")
	assert_true(FileAccess.get_file_as_string(CAPITAL_GUN_KERNEL_USER).contains("use crate::capital_intercepts"),
			"the capital guns' shell steps the interceptors")
	assert_true(FileAccess.get_file_as_string(RAM_TRACKER_USER).contains("use crate::ram_tracker::"), "the shell reads the ram tracker")
	assert_true(FileAccess.get_file_as_string(VOICE_KERNEL_FILE).contains("pub fn ships_near("), "the voice kernel holds ships_near")
	assert_true(FileAccess.get_file_as_string(VOICE_KERNEL_USER).contains("use crate::voice_kernels"), "the shell reads the voice kernel")
	assert_eq(violations.size(), 0, "no engine type, call, crate path or stray import in the kernels, the row tables or the brains: %s" % violations)
	var turret_source: String = FileAccess.get_file_as_string(TURRET_KERNEL_FILE)
	for part: String in ["pub fn pick<", "pub fn pick_all<", "pub fn aim(", "pub fn gate(", "pub fn spread(", "pub struct Memory",
			"pub struct Mounts"]:
		assert_true(turret_source.contains(part), "the turret kernels hold %s" % part)
	for turret_file: String in TURRET_KERNEL_FILES:
		var turret_text: String = FileAccess.get_file_as_string(turret_file)
		assert_false(turret_text.contains("static mut") or turret_text.contains("thread_local") or turret_text.contains("Cell<"),
				"no shared mutable state in %s (the pick runs on the step's thread)" % turret_file.get_file())
	for user: String in TURRET_KERNEL_USERS:
		assert_true(FileAccess.get_file_as_string(user).contains("use crate::turret_kernels::"), "%s reads the turret kernels" % user)
	var source: String = FileAccess.get_file_as_string(KERNEL_FILE)
	assert_true(source.contains("pub mod contact") and source.contains("pub mod sweep") and source.contains("pub mod ram")
			and source.contains("pub mod flight"), "the four kernels are there")
	# The four classes take their maths from the kernels, so a query or step cannot grow an engine call outside the module.
	for user: String in KERNEL_USERS:
		assert_true(FileAccess.get_file_as_string(user).contains("use crate::kernels::"), "%s reads the kernels" % user)


## M9-T04 (Q1): the native maths take their transcendentals from the `libm` crate, never the C runtime, so the library gives the
## same bits on Linux and Windows. The std float methods, `mul_add` and the engine's and glam's trig all reach the platform's libm.
const C_MATHS_PATTERNS: Array[String] = [
	"\\.(sin|cos|tan|asin|acos|atan|atan2|sinh|cosh|tanh|asinh|acosh|atanh|sin_cos|exp|exp2|exp_m1|ln|ln_1p|log|log2|log10|powf|powi|cbrt|hypot|mul_add)\\(",
	"\\b(f32|f64)::(sin|cos|tan|asin|acos|atan|atan2|sinh|cosh|tanh|asinh|acosh|atanh|sin_cos|exp|exp2|exp_m1|ln|ln_1p|log|log2|log10|powf|powi|cbrt|hypot|mul_add)\\b",
	"from_euler\\(|from_axis_angle\\(|\\.angle_to\\(|\\.signed_angle_to\\(|\\.slerp\\(|\\.rotated\\(|Quaternion|\\.get_euler\\(",
]


# The lines of `source` (comments skipped) that call into the C runtime's maths.
static func _c_maths_calls(source: String, patterns: Array[RegEx]) -> PackedStringArray:
	var found := PackedStringArray()
	var lines: PackedStringArray = source.split("\n")
	for i: int in lines.size():
		var code: String = lines[i].strip_edges()
		if code.begins_with("//"):
			continue
		for pattern: RegEx in patterns:
			if pattern.search(code) != null:
				found.append("%d: %s" % [i + 1, code])
	return found


func test_the_native_maths_never_reach_the_c_runtime() -> void:
	var patterns: Array[RegEx] = []
	for text: String in C_MATHS_PATTERNS:
		patterns.append(RegEx.create_from_string(text))
	# The guard must catch what it guards against, or a broken pattern would pass everything.
	for bad: String in ["let s = angle.sin();", "y.atan2(x)", "f64::cos(a)", "a.mul_add(b, c)", "Basis::from_euler(e)",
			"v.rotated(axis, a)", "q: Quaternion", "x.hypot(y)", "x.ln()"]:
		assert_eq(_c_maths_calls(bad, patterns).size(), 1, "the guard catches %s" % bad)
	for good: String in ["let s = libm::sin(angle);", "v3::rotated(v, axis, a)", "rotated(v, axis, a)", "x.sqrt()", "// x.sin()"]:
		assert_eq(_c_maths_calls(good, patterns).size(), 0, "the guard lets %s pass" % good)
	var files: PackedStringArray = NativeSources.code_files("res://native/src")
	assert_gt(files.size(), 40, "the guard sees the native sources")
	var violations := PackedStringArray()
	for path: String in files:
		for hit: String in _c_maths_calls(FileAccess.get_file_as_string(path), patterns):
			violations.append("%s:%s" % [path.trim_prefix("res://native/src/"), hit])
	assert_eq(violations.size(), 0, "native maths through the C runtime (use libm::): %s" % violations)
	assert_true(FileAccess.get_file_as_string("res://native/src/v3.rs").contains("libm::cosf("), "the kernels call libm")


func test_sync_in_and_sync_out_are_the_only_places_the_core_touches_the_engine() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var resolver := HitResolver.new()
	resolver.name = "HitResolver"
	add_child_autofree(resolver)
	var rams := RamResolver.new()
	rams.name = "RamResolver"
	rams.world = world
	add_child_autofree(rams)
	var sync_reads := PackedInt64Array()
	var fallback_reads := PackedInt64Array()
	for size: int in [10, 100]:
		for node: Node in world.get_children():
			if node != projectiles:
				node.free()
		for node: Node in projectiles.get_children():
			node.free()
		ContactScan.invalidate()
		var bodies: Array[Node3D] = _crowd(rng, size, size * 3, size)
		# Two assembled ships (a marker and a hull, as the game's ships have), far from the crowd, for the flight step.
		for i: int in 2:
			var c: Combatant = ShipAssembly.build(load(SPEC_PATH) as ShipSpec, world, projectiles, {
				ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE, ShipAssembly.OPT_DISPLAY_NAME: "FLIGHT %d" % i,
				ShipAssembly.OPT_LEAN: true})
			world.spawn(c.ship, world.to_universe(Vector3(20000.0 + 300.0 * i, 0.0, 0.0)))
			c.ship.set_flight_command(FlightCommand.new())
		var batch: FlightBatch = FlightBatch.attach(world)
		var core: SimCore = _core()
		# Two ticks with no kernel at all: the first reads every body's attributes once, the second is what the sync points
		# cost by themselves from then on.
		for i: int in 2:
			core.sync_now()
			core.sync_bolts_now()
			core.sync_out_now()
		var quiet: int = core.engine_calls()[0]
		core.sync_now()
		# A tick's worth of kernels over the rows: the scan's queries, the hit sweep, the ram broad phase and the flight step.
		var scan: ContactScan = ContactScan.shared(get_tree())
		for body: Node3D in bodies:
			var id: int = body.get_instance_id()
			scan.nearest_for(id, body.global_position, Factions.RAIDERS, 12)
			scan.statics_for(id, body.global_position, Factions.RAIDERS, 4)
			scan.incoming_fire(id, body.global_position, Vector3.ZERO, Factions.RAIDERS)
		resolver.broad_phase_pairs(1.0 / 60.0)
		rams.broad_phase_pairs(1.0 / 60.0, PackedInt64Array())
		# The flight step over the real ships: it reads its rows from the core and applies the forces (the one write).
		batch._physics_process(1.0 / 60.0)
		assert_eq(batch.source(), &"core", "the batch stepped the ships from the core")
		assert_eq(batch.fallback_reads, 0, "no ship had to be read from the physics server")
		core.sync_out_now()
		var calls: PackedInt64Array = core.engine_calls()
		sync_reads.append(calls[0])
		fallback_reads.append(calls[1])
		assert_gte(calls[0], 3 * bodies.size(), "the sync made at least three calls a body at %d bodies" % size)
		assert_eq(calls[0], quiet, "the sync points read nothing again for the queries and steps: the same calls as a quiet tick at %d bodies" % size)
	assert_eq(fallback_reads[0], 0, "no ship read from the physics server at 10 bodies")
	assert_eq(fallback_reads[1], 0, "none at 100 bodies either")
	assert_gt(sync_reads[1], sync_reads[0], "the sync reads once per body and bolt, so it grows with them")
	assert_lt(sync_reads[1], sync_reads[0] * 20, "and only with them")


# --- the weapon kernels ------------------------------------------------------------------------------------------------


## The weapon kernels (`native/src/weapon_kernels.rs`: a gun's limited turn, a missile's guidance) hold no way to the
## engine either, under the same tokens as the core's kernels; the capitals' guns and launchers read them through the crate path.
const WEAPON_KERNEL_FILE: String = "res://native/src/weapon_kernels.rs"
const WEAPON_KERNEL_USERS: Array[String] = ["res://native/src/capital_gun_kernels/friends.rs",
		"res://native/src/capital_gun_kernels/launchers.rs"]
const WEAPON_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::Vector3;", "use crate::v3::"]


func test_the_weapon_kernels_hold_no_engine_type() -> void:
	var violations: PackedStringArray = _engine_free_violations(WEAPON_KERNEL_FILE, KERNEL_FORBIDDEN, WEAPON_KERNEL_USE_ALLOWED)
	assert_eq(violations.size(), 0, "no engine type, call, crate path or stray import in the weapon kernels: %s" % violations)
	var source: String = FileAccess.get_file_as_string(WEAPON_KERNEL_FILE)
	for kernel: String in ["pub fn turned_toward", "pub fn angle_to", "pub fn steer"]:
		assert_true(source.contains(kernel), "the weapon kernels hold %s" % kernel)
	assert_false(source.contains("static mut") or source.contains("thread_local") or source.contains("Cell<"),
			"no shared mutable state in the weapon kernels (T18's threads)")
	for user: String in WEAPON_KERNEL_USERS:
		assert_true(FileAccess.get_file_as_string(user).contains("use crate::weapon_kernels::"), "%s reads the weapon kernels" % user)


# --- the AI step as a job (M4-T24) --------------------------------------------------------------------------------------


## The step's job (`native/src/brain_step.rs`: the batch over a snapshot of the rows, the hosted drivers' step, the
## commands written) runs on the step's worker thread, so it holds no way to the engine: the kernels' tokens are refused
## and it may import only the engine-free files (the rows, the vector maths, the brains, the kernels, the plain command
## row and the threads). The thread itself lives in `threads.rs`, under the same rule.
const BRAIN_STEP_FILE: String = "res://native/src/brain_step.rs"
const BRAIN_STEP_USE_ALLOWED: Array[String] = ["use std::", "use crate::prey;", "use crate::prey::", "use godot::builtin::Vector3;", "use godot::builtin::{Basis, Vector3};",
		"use crate::rows::", "use crate::v3::", "use crate::brain_maths::", "use crate::brain_behaviours::", "use crate::kernels::",
		"use crate::row_commands::RowCommand;", "use crate::row_commands::{CommandMap, IdMap, IdSet, RowCommand};",
		"use crate::row_commands::{CMD_LEN, EVENT_ENTER, EVENT_FIRE, EVENT_SELECT, EVENT_SETTLE};",
		"use crate::threads::", "use crate::turret_kernels::", "use crate::keep_out::", "use crate::capital_brain::",
		"use crate::lane_run;", "use crate::station_target;"]


## The low-attention tier's table and integrator (M4-T21): held to the kernels' rules; they import the row tables, the shared
## vector maths, the flight kernel and the command row, nothing else. The core's shell (`tier_rows.rs`) is what reaches them.
const TIER_FILE: String = "res://native/src/tier.rs"
const TIER_SHELL_FILE: String = "res://native/src/tier_rows.rs"
const TIER_DRAW_FILE: String = "res://native/src/tier_draw.rs"
const TIER_DRAW_SHELL_FILE: String = "res://native/src/tier_draw_rows.rs"
const TIER_DRAW_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::rotors::", "use crate::tier::", "use crate::v3::"]
const TIER_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::{Basis, Vector3};", "use crate::rows::",
		"use crate::v3::", "use crate::kernels::", "use crate::row_commands::RowCommand;",
		"use crate::row_commands::{CommandMap, IdMap, RowCommand};", "use crate::tier_draw::Own;"]


func test_the_tier_kernel_holds_no_engine_type() -> void:
	var violations: PackedStringArray = _engine_free_violations(TIER_FILE, KERNEL_FORBIDDEN, TIER_USE_ALLOWED)
	assert_eq(violations.size(), 0, "no engine type, call, crate path or stray import in the tier: %s" % violations)
	var source: String = FileAccess.get_file_as_string(TIER_FILE)
	for part: String in ["pub fn step(", "fn beat(", "pub fn rotate_basis(", "pub fn far_bodies(", "pub fn near_rows(",
			"pub fn append_to(", "pub fn fill_dots(", "pub fn clear_of_statics("]:
		assert_true(source.contains(part), "the tier holds %s" % part)
	assert_false(source.contains("static mut") or source.contains("thread_local") or source.contains("Cell<"),
			"no shared mutable state in the tier")
	assert_true(FileAccess.get_file_as_string(TIER_SHELL_FILE).contains("use crate::tier::"), "the shell reads the tier")
	violations = _engine_free_violations(TIER_DRAW_FILE, KERNEL_FORBIDDEN, TIER_DRAW_USE_ALLOWED)
	assert_eq(violations.size(), 0, "nor in how its rows are drawn: %s" % violations)
	assert_true(FileAccess.get_file_as_string(TIER_DRAW_SHELL_FILE).contains("use crate::tier_draw::"), "the shell reads that too")


## The tier's fire (M4-T22): the to-hit chance, the seeded roll and the far rams' touch, held to the kernels'
## rules: plain numbers and rows in, plain numbers out.
const TIER_FIRE_FILE: String = "res://native/src/tier_fire.rs"
const TIER_FIRE_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::Vector3;", "use godot::builtin::{Basis, Vector3};",
		"use crate::rows::", "use crate::v3::"]


func test_the_tier_fire_kernel_holds_no_engine_type() -> void:
	var violations: PackedStringArray = _engine_free_violations(TIER_FIRE_FILE, KERNEL_FORBIDDEN, TIER_FIRE_USE_ALLOWED)
	assert_eq(violations.size(), 0, "no engine type, call, crate path or stray import in the tier's fire: %s" % violations)
	var source: String = FileAccess.get_file_as_string(TIER_FIRE_FILE)
	for part: String in ["pub fn hit_chance(", "pub fn roll(", "pub fn gate_excess_m(", "pub fn ram_touch("]:
		assert_true(source.contains(part), "the tier's fire holds %s" % part)
	assert_false(source.contains("static mut") or source.contains("thread_local") or source.contains("Cell<"),
			"no shared mutable state in the tier's fire")


func test_the_step_job_holds_no_engine_type() -> void:
	var violations: PackedStringArray = _engine_free_violations(BRAIN_STEP_FILE, KERNEL_FORBIDDEN, BRAIN_STEP_USE_ALLOWED)
	violations.append_array(_engine_free_violations(THREADS_FILE, KERNEL_FORBIDDEN, THREADS_USE_ALLOWED))
	assert_eq(violations.size(), 0, "no engine type, call, crate path or stray import in the step's job or its thread: %s" % violations)
	var source: String = FileAccess.get_file_as_string(BRAIN_STEP_FILE)
	for part: String in ["pub fn run(job: Job) -> Done", "fn run_batch", "fn queue_hosted", "fn write_commands", "fn settle_hosted"]:
		assert_true(source.contains(part), "the job holds %s" % part)
	assert_false(source.contains("static mut") or source.contains("thread_local") or source.contains("Cell<"),
			"no shared mutable state in the job")
	var threads: String = FileAccess.get_file_as_string(THREADS_FILE)
	assert_true(threads.contains("pub struct StepThread"), "the step's thread lives in threads.rs")
	# The compiler keeps engine handles out of a job: a Gd<T> is not Send without gdext's experimental-threads, and the
	# thread takes only Send jobs.
	assert_true(threads.contains("pub struct StepThread<J: Send + 'static, D: Send + 'static>"), "the thread takes Send jobs only")
	# The host hands the job nothing but plain data: it launches through the job's `run`, with no engine handle inside.
	var host: String = FileAccess.get_file_as_string("res://native/src/brain/job.rs")
	assert_true(host.contains("StepThread::start(STEP_THREAD, brain_step::run)"), "the host's thread runs the job's run")


## The ephemeris and the gravity on test particles (M6-T02): held to the kernels' rules and to the standard library alone,
## so the tick's gravity sample can be read on a worker or the main thread. T04 adds the shell that reaches them.
const EPHEMERIS_FILE: String = "res://native/src/ephemeris.rs"
const GRAVITY_FILE: String = "res://native/src/gravity.rs"
const EPHEMERIS_USE_ALLOWED: Array[String] = ["use std::"]


func test_the_ephemeris_kernel_holds_no_engine_type() -> void:
	var violations: PackedStringArray = _engine_free_violations(EPHEMERIS_FILE, KERNEL_FORBIDDEN, EPHEMERIS_USE_ALLOWED)
	violations.append_array(_engine_free_violations(GRAVITY_FILE, KERNEL_FORBIDDEN, EPHEMERIS_USE_ALLOWED))
	assert_eq(violations.size(), 0, "no engine type, call, crate path or stray import in the ephemeris or the gravity: %s" % violations)
	var ephemeris: String = FileAccess.get_file_as_string(EPHEMERIS_FILE)
	for part: String in ["pub struct Elements", "pub struct System", "pub fn solve_kepler(", "pub fn state_at(",
			"pub fn relative_state(", "pub fn sample(", "pub fn set_influence_radius(", "pub fn pull_gm(", "pub fn at_phase(",
			"pub fn add_on_orbit("]:
		assert_true(ephemeris.contains(part), "the ephemeris holds %s" % part)
	var gravity: String = FileAccess.get_file_as_string(GRAVITY_FILE)
	for part: String in ["pub fn zones(", "pub fn dominant(", "pub fn pull_at(", "pub fn residual(", "pub fn residual_rows(",
			"pub fn accel_at(", "pub fn tidal(", "pub fn tidal_rows(", "pub fn kick(", "pub fn drift(", "pub fn step(",
			"pub fn half_kick_back(", "pub fn velocity_at_tick("]:
		assert_true(gravity.contains(part), "the gravity kernel holds %s" % part)
	for source: String in [ephemeris, gravity]:
		assert_false(source.contains("static mut") or source.contains("thread_local") or source.contains("Cell<")
				or source.contains("f32"), "no shared mutable state and nothing narrower than 64-bit")


## The free-falling frame (M6-T04): a kernel over the ephemeris and the gravity alone, 64-bit; its shell on the core
## (`frame_rows.rs`) is what converts to the game's axes and its 32-bit vectors.
const FRAME_FILE: String = "res://native/src/frame.rs"
const FRAME_USER: String = "res://native/src/frame_rows.rs"
const FRAME_USE_ALLOWED: Array[String] = ["use crate::ephemeris::", "use crate::gravity;"]


func test_the_frame_kernel_holds_no_engine_type() -> void:
	var violations: PackedStringArray = _engine_free_violations(FRAME_FILE, KERNEL_FORBIDDEN, FRAME_USE_ALLOWED)
	assert_eq(violations.size(), 0, "no engine type, call or stray import in the frame: %s" % violations)
	var source: String = FileAccess.get_file_as_string(FRAME_FILE)
	for part: String in ["pub struct Frame", "pub enum Anchor", "pub fn sample(", "pub fn residual(", "pub fn step(",
			"pub fn anchor_in_orbit(", "pub fn anchor_on_rail("]:
		assert_true(source.contains(part), "the frame holds %s" % part)
	assert_false(source.contains("static mut") or source.contains("thread_local") or source.contains("Cell<")
			or source.contains("f32"), "no shared mutable state and nothing narrower than 64-bit")
	assert_true(FileAccess.get_file_as_string(FRAME_USER).contains("use crate::frame::"), "the shell reads the frame")


## The radar sphere's kernel (M4-T23): held to the kernels' rules; its shell (`radar_plot.rs`) is what reaches it.
const RADAR_KERNEL_FILE: String = "res://native/src/radar_kernel.rs"
const RADAR_KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Color, Vector2, Vector3};", "use crate::v3::{length_squared, xform_inv};"]


func test_the_radar_kernel_holds_no_engine_type() -> void:
	var violations: PackedStringArray = _engine_free_violations(RADAR_KERNEL_FILE, KERNEL_FORBIDDEN, RADAR_KERNEL_USE_ALLOWED)
	assert_eq(violations.size(), 0, "no engine type, call, crate path or stray import in the radar kernel: %s" % violations)
	assert_true(FileAccess.get_file_as_string(RADAR_KERNEL_FILE).contains("pub fn plot(") and FileAccess.get_file_as_string(RADAR_KERNEL_FILE).contains("pub fn fill_dots("),
			"the radar kernel holds the plot and the dot buffers")
	assert_true(FileAccess.get_file_as_string("res://native/src/radar_plot.rs").contains("use crate::radar_kernel::"),
			"the shell reads the kernel")
