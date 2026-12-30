// The behaviours' tests: the bench and fixtures every theme shares; the cases live in one file per theme.
use std::collections::HashMap;
use std::sync::Arc;

use godot::builtin::{Basis, Vector3};

use super::*;
use crate::kernels::contact::{Grid, Query, Work, sorted_cells_into};
use crate::relations;
use crate::rows::{Bolts, FLAG_DISABLED, FLAG_HULK, FLAG_HULL_ACTIVE, FLAG_RIGID, ROLE_SURFACE, Rows, Surface};
use crate::surface;

mod big_hull;
mod capital_run;
mod carrier_wing;
mod civilians;
mod flight;
mod gates;
mod hearing;
mod prey;
mod shelter_runs;
mod station;
mod unarmed;
mod way_out;
mod wing;

const STATION: i64 = 100;
const RAIDER: i64 = 200;
// Factions: 0 the station's people, 1 raiders.
const RAIDER_SEES: [u8; 2] = [relations::HOSTILE, relations::FRIENDLY];

// The station: one box 100 m across and `2 * half_z` long about its origin, spinning at `spin` about +z.
fn hull(half_z: f64, spin: f64) -> Surface {
    let p = vec![0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 50.0, 50.0, half_z];
    surface::from_packed(&p, spin)
}

// Row 0 the station, then a ship per `(id, faction, at)`.
fn rows_with(ships: &[(i64, u32, Vector3)], half_z: f64, spin: f64) -> Rows {
    let mut map = HashMap::new();
    map.insert(STATION, Arc::new(hull(half_z, spin)));
    let mut rows = Rows {
        body_ids: vec![STATION],
        ids: vec![STATION],
        positions: vec![Vector3::ZERO],
        velocities: vec![Vector3::ZERO],
        bases: vec![Basis::IDENTITY],
        angular: vec![Vector3::ZERO],
        radii: vec![half_z + 60.0],
        rigid: vec![false],
        is_static: vec![false],
        is_mine: vec![false],
        reach: vec![0.0],
        faction_ix: vec![0],
        flags: vec![FLAG_HULL_ACTIVE],
        kinds: vec![6],
        hull_fraction: vec![1.0],
        target_ids: vec![-1],
        name_ids: vec![0],
        roles: vec![ROLE_SURFACE],
        surfaces: Some(Arc::new(map)),
        ..Rows::default()
    };
    for &(id, faction, at) in ships {
        rows.body_ids.push(id);
        rows.ids.push(id);
        rows.positions.push(at);
        rows.velocities.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(Vector3::ZERO);
        rows.radii.push(8.0);
        rows.rigid.push(true);
        rows.is_static.push(false);
        rows.is_mine.push(false);
        rows.reach.push(0.0);
        rows.faction_ix.push(faction);
        rows.flags.push(FLAG_RIGID | FLAG_HULL_ACTIVE);
        rows.kinds.push(0);
        rows.hull_fraction.push(1.0);
        rows.target_ids.push(-1);
        rows.name_ids.push(0);
        rows.roles.push(0);
    }
    rows.id_rows = rows.ids.iter().enumerate().map(|(r, &id)| (id, r as u32)).collect();
    rows.id_rows.sort_unstable();
    rows
}

fn capability() -> Capability {
    Capability {
        a_main: 40.0,
        a_retro: 30.0,
        a_rcs_x: 20.0,
        a_rcs_y: 20.0,
        rate_max: Vector3::new(1.5, 1.5, 2.0),
        alpha_max: Vector3::new(4.0, 4.0, 4.0),
    }
}

fn raider_brain(kinds: &[u8]) -> Brain {
    let tactics = Tactics {
        closing_far_mps: 120.0,
        closing_near_mps: 60.0,
        near_range_m: 1500.0,
        face_lead_delta_v_mps: 40.0,
        fire_range_m: 1200.0,
        fire_cone_deg: 2.5,
        fire_miss_m: 5.0,
        break_range_m: 300.0,
        max_time_on_target_s: 8.0,
        break_speed_mps: 120.0,
        break_duration_s: 2.5,
        extend_min_s: 4.0,
        extend_range_m: 1400.0,
        max_speed_mps: 0.0,
    };
    let profile = Profile {
        weights: [1.0; KINDS],
        stickiness: 0.1,
        emergency_margin: 0.3,
        min_dwell_s: 1.0,
        cruise_mps: 80.0,
        fires: true,
        tactics,
        ..Profile::default()
    };
    let mut brain = Brain::new(profile, Temperament::new(0.5, 0.5), 7, kinds);
    brain.ship = Ship {
        capability: capability(),
        muzzle_speed_mps: 900.0,
        weapon_lifetime_s: 2.0,
        radius: 8.0,
        tie_hash: 12345,
        own_body_id: RAIDER,
        self_id: RAIDER,
        ..Ship::default()
    };
    brain
}

struct Bench {
    rows: Rows,
    bolts: Bolts,
    grid: Grid,
    field: Field,
    query: Query,
    scratch: Scratch,
    keep: Vec<i64>,
    wrecks: Rows,
    gates: Rows,
    hull_fraction: f64,
}

impl Bench {
    fn new(rows: Rows) -> Bench {
        let bolts = Bolts::default();
        let mut grid = Grid { cell_m: 5000.0, ..Grid::default() };
        sorted_cells_into(&rows.positions, grid.cell_m, &mut grid.cells);
        let mut field = Field::default();
        field.build(&rows, &bolts, grid.cell_m);
        Bench { rows, bolts, grid, field, query: Query::default(), scratch: Scratch::default(), keep: Vec::new(), wrecks: Rows::default(), gates: Rows::default(), hull_fraction: 1.0 }
    }

    // One think of `brain` (the row whose id is `RAIDER`) at `now_s`, hit last by `attacker` at `hit_s`, seeing `k` nearest.
    fn think(&mut self, brain: &mut Brain, now_s: f64, attacker: i64, hit_s: f64, k: i64) -> Output {
        self.think_shot(brain, now_s, attacker, hit_s, f64::NEG_INFINITY, k)
    }

    // As `think`, with its last bolt hit at `bolt_hit_s`.
    fn think_shot(&mut self, brain: &mut Brain, now_s: f64, attacker: i64, hit_s: f64, bolt_hit_s: f64, k: i64) -> Output {
        let own_row = self.rows.ids.iter().position(|&id| id == RAIDER).unwrap();
        let inputs = Inputs {
            relations: &RAIDER_SEES,
            own_body_id: RAIDER,
            now_s,
            dt: 1.0 / 60.0,
            hull_fraction: self.hull_fraction,
            self_id: RAIDER,
            selected_id: 0,
            last_hit_s: hit_s,
            last_bolt_hit_s: bolt_hit_s,
            last_attacker_id: attacker,
            friendly_fire: false,
            origin: [0.0; 3],
            nearest_k: k,
            static_k: 8,
            lean: false,
            keep_outs: &[],
            wrecks: &self.wrecks,
            gates: &self.gates,
        };
        brain.think(
            &self.rows,
            &self.bolts,
            &mut Work { grid: &self.grid, query: &mut self.query },
            &self.field,
            own_row,
            &mut self.scratch,
            &mut self.keep,
            &inputs,
        )
    }
}

const NEVER: f64 = f64::NEG_INFINITY;

fn move_row(bench: &mut Bench, row: usize, at: Vector3) {
    bench.rows.positions[row] = at;
    bench.field.build(&bench.rows, &bench.bolts, bench.grid.cell_m);
}

// The flights' leader and a second wingman.
const LEADER: i64 = 300;
const MATE: i64 = 400;

fn wingman(slot: Vector3) -> Brain {
    let mut brain = raider_brain(&[KIND_FORMATION, KIND_IDLE]);
    brain.ctx.order = ORDER_FORM_ON_ME;
    brain.ctx.leader_id = LEADER;
    brain.ctx.has_slot = true;
    brain.ctx.slot_offset = slot;
    brain.ctx.wing_ids = vec![LEADER, MATE];
    brain
}
