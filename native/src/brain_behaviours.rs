//! The AI pilot's behaviours in native code (M4-T17b, docs/architecture.md 17.13): `AiContext.refresh`, `AiPilot`'s scoring
//! and selection, and the nine behaviours (ram, retreat, evade, attack with `AttackBrain` and `AttackSlash`, guard,
//! formation, rally, follow path, idle), as a pure function of the core's frozen rows and one ship's state. The maths
//! repeats the GDScript step for step: 32-bit vectors, 64-bit scalars, a scalar rounded to 32 bits before it scales a
//! vector, the engine's order of operations and its rolls, so a native brain and its GDScript twin give the same bits.
//! Plain data in and out, the caller's scratch, no engine type (the guard in `test_sim_core` reads this file).
use std::f64::consts::TAU;
use std::sync::Arc;

use godot::builtin::{Basis, Vector3};

use crate::brain_maths::{
    self, Capability, FlightCmd, Manoeuvre, Pcg, Pose, Temperament, hash_seed,
};
use crate::capital_brain::{CapitalSpec, RunTuning};
use crate::civilian;
use crate::keep_out::{self, KeepOut};
use crate::surface;
use crate::kernels::{contact, pilot};
use crate::rows::{Bolts, Rows};
use crate::v3::{
    RIGHT, UP, add, clampf, col_b, col_c, cross, deg_to_rad, dist_sq, distance, div_s, dot, length,
    length_squared, limit_length, maxf, minf, neg, normalized, rad_to_deg, rotated, scale,
    snappedf, sub, xform,
};

mod capital_run;
use capital_run::{CapitalRun, KIND_CAPITAL};

/// The behaviour kinds in `AiPilot.TIE_ORDER`.
pub const KINDS: usize = 9;
pub const KIND_RAM: u8 = 0;
pub const KIND_RETREAT: u8 = 1;
pub const KIND_EVADE: u8 = 2;
pub const KIND_ATTACK: u8 = 3;
pub const KIND_GUARD: u8 = 4;
pub const KIND_FORMATION: u8 = 5;
pub const KIND_RALLY: u8 = 6;
pub const KIND_FOLLOW_PATH: u8 = 7;
pub const KIND_IDLE: u8 = 8;
pub const KIND_NAMES: [&str; KINDS] = [
    "ram",
    "retreat",
    "evade",
    "attack",
    "guard",
    "formation",
    "rally",
    "follow_path",
    "idle",
];

/// `AiContext.Order`.
pub const ORDER_ENGAGE_AT_WILL: u8 = 0;
pub const ORDER_ATTACK_MY_TARGET: u8 = 1;
pub const ORDER_FORM_ON_ME: u8 = 2;
pub const ORDER_COVER_ME: u8 = 3;
/// The hold-fire orders (M8-T19): in formation slots on the leader, or stopped where the ship is, and no shot either way.
pub const ORDER_FORM_HOLD_FIRE: u8 = 4;
pub const ORDER_HOLD_POSITION: u8 = 5;

const SENSOR_RANGE_M: f64 = 5000.0;
const KEEP_ATTACKER_S: f64 = brain_maths::PROVOKED_S;
const URGENT_SEEK_HORIZON_S: f64 = 0.25;
const COVER_LEASH_M: f64 = 3000.0;
const TARGET_NONE: i64 = -1;
/// A big hull whose skin is within this of a ship is one of its contacts whatever the nearest-k cut kept (M7-T10): far
/// enough to see it coming at any speed a fighter flies near it.
pub const SURFACE_SIGHT_M: f64 = 2000.0;
/// Fire passing within this of a civilian's hull (its radius added) frightens it (M7-T29).
pub const CLOSE_FIRE_M: f64 = 15.0;

/// A ship's constants as its brain needs them: the capability, where the bolts leave (ship frame), the weapon's muzzle
/// speed and lifetime, the hull's bounding radius, and the avoidance tie-break (`hash(display_name)`).
#[derive(Clone, Copy, Debug, Default)]
pub struct Ship {
    pub capability: Capability,
    pub muzzle_local: Vector3,
    pub muzzle_speed_mps: f64,
    pub weapon_lifetime_s: f64,
    pub radius: f64,
    pub tie_hash: i64,
    pub own_body_id: i64,
    pub self_id: i64,
}

/// `RaiderTactics`.
#[derive(Clone, Copy, Debug, Default)]
pub struct Tactics {
    pub closing_far_mps: f64,
    pub closing_near_mps: f64,
    pub near_range_m: f64,
    pub face_lead_delta_v_mps: f64,
    pub fire_range_m: f64,
    pub fire_cone_deg: f64,
    pub fire_miss_m: f64,
    pub break_range_m: f64,
    pub max_time_on_target_s: f64,
    pub break_speed_mps: f64,
    pub break_duration_s: f64,
    pub extend_min_s: f64,
    pub extend_range_m: f64,
    pub max_speed_mps: f64,
}

/// `AiProfile` with its tactics: the pilot's character, as given (`base`) or scaled by the temperament (`profile`).
#[derive(Clone, Copy, Debug, Default)]
pub struct Profile {
    pub weights: [f64; KINDS],
    pub stickiness: f64,
    pub emergency_margin: f64,
    pub min_dwell_s: f64,
    pub retreat_below: f64,
    pub retreat_within_m: f64,
    pub cruise_mps: f64,
    pub aim_error_deg: f64,
    pub fires: bool,
    pub slashing: bool,
    pub idle_hold: bool,
    /// How many pursuers an armed civilian turns on once it cannot shake them (M10 Q97); 0: it only runs.
    pub fight_odds: f64,
    pub tactics: Tactics,
}

impl Profile {
    /// `AiTemperament.apply`: a copy with the weights, the retreat threshold, the aim error and the attack's miss gate,
    /// engage and break-off ranges scaled.
    pub fn scaled(&self, t: &Temperament) -> Profile {
        let mut out = *self;
        out.weights[KIND_ATTACK as usize] =
            t.weight(self.weights[KIND_ATTACK as usize], t.attack_weight_factor());
        out.weights[KIND_EVADE as usize] =
            t.weight(self.weights[KIND_EVADE as usize], t.evade_weight_factor());
        out.weights[KIND_RETREAT as usize] = t.weight(
            self.weights[KIND_RETREAT as usize],
            t.retreat_weight_factor(),
        );
        out.retreat_below = clampf(self.retreat_below * t.retreat_threshold_factor(), 0.0, 1.0);
        out.aim_error_deg = self.aim_error_deg * t.aim_factor();
        out.tactics.fire_miss_m = self.tactics.fire_miss_m * t.miss_factor();
        out.tactics.near_range_m = self.tactics.near_range_m * t.press_factor();
        out.tactics.break_range_m = self.tactics.break_range_m * t.press_factor();
        out
    }
}

/// What the driver gives a think beside the rows: the ship's hull and ids, the clock, the hits, the frame origin, the
/// settings, and its relation to each faction of the core's table.
pub struct Inputs<'a> {
    pub relations: &'a [u8],
    pub own_body_id: i64,
    pub now_s: f64,
    pub dt: f64,
    pub hull_fraction: f64,
    pub self_id: i64,
    pub selected_id: i64,
    pub last_hit_s: f64,
    pub last_bolt_hit_s: f64,
    pub last_attacker_id: i64,
    pub friendly_fire: bool,
    pub origin: [f64; 3],
    pub nearest_k: i64,
    pub static_k: i64,
    /// A low-attention tier row's think (M4-T22 fix round 2): it skips what a tier row cannot use, the rocks and mines, the
    /// incoming fire and the avoidance (a tier row collides with nothing and no bolt flies in a tier fight).
    pub lean: bool,
    /// The jump vortices' no-go volumes this tick (M8-T17): every think keeps out of them, but those that leave it alone.
    pub keep_outs: &'a [KeepOut],
}

/// The per-ship scratch a think fills: the picked lists and the context's split (owned by the caller, reused).
#[derive(Default)]
pub struct Scratch {
    pub contacts: Vec<i32>,
    pub statics: Vec<i32>,
    pub broadcasts: Vec<i32>,
    pub lists: pilot::Lists,
    pub bolt_candidates: Vec<u32>,
    named: Vec<u32>,
    lane_contacts: Vec<i32>,
    friend_rows: Vec<i32>,
    hostile_row: Vec<bool>,
    friendly_row: Vec<bool>,
}

/// What the host builds once per tick over the rows and bolts for every think: the bolts by grid cell with the fastest
/// bolt's speed (the incoming-fire query then visits the cells a bolt could reach the ship from), and the rows with a
/// broadcast reach, in row order.
#[derive(Default)]
pub struct Field {
    pub bolt_cells: Vec<((i32, i32, i32), u32)>,
    pub max_bolt_speed: f64,
    pub broadcasters: Vec<u32>,
    /// The ships' rows alone (no rocks or mines), in scan order: what the nearest-contacts query walks, the same contacts
    /// for fewer rows and no sort (M4-T22 fix round 2).
    pub ship_rows: Vec<u32>,
    /// The rows of every name a brain asks for (an objective or a guarded ship, lowered), in row order: matched once per
    /// rows version, not per think (M4-T18).
    pub named: Vec<(String, Vec<u32>)>,
    /// Civilians fleeing (M5-T16), by row, as their last thinks left them: running from a threat or an alarm, and of those
    /// the ones that see a threat themselves (their alarm spreads, Q25). Marked by the job before its pass, every tick.
    pub fleeing: Vec<bool>,
    pub alarmed: Vec<bool>,
    /// The big hulls' rows (M7-T10), in row order: a think adds the ones whose skin is near to its contacts, however many
    /// ships crowd the nearest-k cut.
    pub surface_rows: Vec<u32>,
    /// The working weapon mounts on big hulls (the station's grid), in slot order: what an attack on the hull aims at.
    /// Filled by the job from the launch's copy of the mounts, before any think.
    pub sub_points: Vec<SubPoint>,
    /// The capital ships as their brains know them (M10-T16), by body id, sorted: what a fighter's attack run on one reads
    /// (its mounts' arcs, its subsystems); the runs' numbers; and the raiders' faction index (they never attack a warship).
    pub capitals: Vec<(i64, Arc<CapitalSpec>)>,
    pub runs: RunTuning,
    pub raiders_ix: Option<u32>,
}

/// A weapon mount on a big hull as an attacker sees it (M7-T10): its hull's row, its slot and its place in the hull's frame.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SubPoint {
    pub row: u32,
    pub slot: u32,
    pub local: Vector3,
}

impl Field {
    /// Builds the field for this tick's rows and bolts.
    pub fn build(&mut self, rows: &Rows, bolts: &Bolts, cell_m: f64) {
        contact::sorted_cells_into(&bolts.positions, cell_m, &mut self.bolt_cells);
        self.ship_rows.clear();
        // A ship sheltered inside a station (M7-T62) is no one's contact.
        self.ship_rows.extend(
            (0..rows.positions.len() as u32)
                .filter(|&i| !rows.is_static[i as usize] && !rows.is_sheltered(i as usize)),
        );
        self.max_bolt_speed = bolts
            .velocities
            .iter()
            .map(|v| f64::from(length(*v)))
            .fold(0.0, f64::max);
        self.broadcasters.clear();
        self.broadcasters.extend(
            (0..rows.reach.len())
                .filter(|&i| rows.reach[i] > 0.0 && !rows.is_sheltered(i))
                .map(|i| i as u32),
        );
        self.surface_rows.clear();
        self.surface_rows
            .extend((0..rows.positions.len() as u32).filter(|&i| rows.surface(i as usize).is_some()));
    }

    /// Marks the fleeing civilians among `brains` on the rows (`row_of` gives a body's row, -1 for none): one pass over the
    /// brains before the thinks, so every think reads the same marks whatever thread runs it.
    pub fn mark_flight<'b>(
        &mut self,
        rows: &Rows,
        brains: impl Iterator<Item = &'b Brain>,
        row_of: impl Fn(i64) -> i64,
    ) {
        let n = rows.ids.len();
        self.fleeing.clear();
        self.alarmed.clear();
        for brain in brains {
            let Ok(r) = usize::try_from(row_of(brain.ship.own_body_id)) else {
                continue;
            };
            if r >= n || !rows.is_civilian(r) {
                continue;
            }
            // Sized on the first civilian: a tick with none marks nothing and costs one pass over the brains.
            if self.fleeing.len() != n {
                self.fleeing.resize(n, false);
                self.alarmed.resize(n, false);
            }
            let (fleeing, alarmed) = brain.flight_flags();
            self.fleeing[r] = fleeing;
            self.alarmed[r] = alarmed;
        }
    }

    /// Indexes the rows of each wanted name (empty names skipped, each name once).
    pub fn index_names<'a>(&mut self, rows: &Rows, wanted: impl Iterator<Item = &'a str>) {
        self.named.clear();
        for key in wanted {
            if key.is_empty() || self.named.iter().any(|(k, _)| k == key) {
                continue;
            }
            let list = rows_named(rows, key);
            self.named.push((key.to_string(), list));
        }
    }
}

// Every row named `key`, in row order.
fn rows_named(rows: &Rows, key: &str) -> Vec<u32> {
    let wanted = rows.name_id(key);
    if wanted == 0 {
        return Vec::new();
    }
    rows.name_ids
        .iter()
        .enumerate()
        .filter(|(_, n)| **n == wanted)
        .map(|(r, _)| r as u32)
        .collect()
}

/// A route a pilot leads (`Route`): waypoints as universe positions with a demo (kind + 1, 0 for none) and a hold.
#[derive(Clone, Debug, Default)]
pub struct Route {
    pub points: Vec<[f64; 3]>,
    pub demos: Vec<u8>,
    pub holds: Vec<f64>,
    pub cruise_mps: f64,
    pub pace_id: i64,
    pub loops: bool,
    pub yield_to_attack: bool,
    /// A docking lane (M7-T10): flown along its legs with every thruster, slowing into a waypoint that holds, arriving
    /// within `arrival_m`; `faces` and `spins` say how the hull is held on the way to each waypoint (zero: nose along the
    /// leg, no roll): the nose's direction, and a turn rate to match (a tunnel that turns), both in the World's axes.
    pub precise: bool,
    pub arrival_m: f64,
    pub faces: Vec<Vector3>,
    pub spins: Vec<Vector3>,
}

impl Route {
    fn next_index(&self, index: usize) -> i64 {
        if index + 1 < self.points.len() {
            return (index + 1) as i64;
        }
        if self.loops && !self.points.is_empty() {
            0
        } else {
            -1
        }
    }

    fn pace_factor(lag_m: f64) -> f64 {
        clampf((1500.0 - lag_m) / (1500.0 - 600.0), 0.0, 1.0)
    }

    fn pace_speed(&self, lag_m: f64) -> f64 {
        self.cruise_mps * Self::pace_factor(lag_m)
    }

    fn should_wait(lag_m: f64, waiting: bool) -> bool {
        if waiting {
            lag_m >= 800.0
        } else {
            lag_m > 1600.0
        }
    }
}

/// The wing's view and the pilot's own fields of `AiContext`, set from outside the brain and kept across ticks.
#[derive(Clone, Debug, Default)]
pub struct Context {
    pub order: u8,
    pub leader_id: i64,
    pub leader_target_id: i64,
    pub engage_radius_m: f64,
    pub has_slot: bool,
    pub slot_offset: Vector3,
    pub wing_ids: Vec<i64>,
    pub link: Option<[f64; 3]>,
    pub link_velocity: Vector3,
    pub objective_key: String,
    /// The marker id of the row the objective's name matched in the latest think (0 for none), a readout.
    pub objective_id: i64,
    pub guard_post: Option<[f64; 3]>,
    pub guard_key: String,
    pub guard_id: i64,
    pub guard_offset: Vector3,
    pub guard_radius_m: f64,
    pub route: Option<Route>,
    pub attack_target_id: i64,
    pub current_target_id: i64,
    /// A flight of three's rules (M8-T19): `cover` draws the pilot onto whoever attacks a flight-mate (`wing_ids`); a
    /// wingman farther than `cohesion_m` from its lead (0: no limit) has `strayed` and attacks nothing until it is back
    /// within `rejoined_m`. `strayed` is the brain's own, worked out every think.
    pub cover: bool,
    pub cohesion_m: f64,
    pub rejoined_m: f64,
    pub strayed: bool,
    /// The evasion's leash (M8-T06, `AiContext.leash_m`): a wingman evading farther than this from its lead breaks toward
    /// the lead instead of on away (0: none).
    pub leash_m: f64,
    /// A long rejoin (M8-T17, `AiContext.catch_up_m`, `catch_up_mps`; data/wings/flights.json): a ship in formation farther
    /// than `catch_up_m` from its slot closes at up to `catch_up_mps`, braking back to formation's own closing in time
    /// (0: none).
    pub catch_up_m: f64,
    pub catch_up_mps: f64,
    /// Weapons free in formation (M8-T13, `AiContext.form_engage_m`, `form_leash_m`, `form_off_slot_s`; data/wings/
    /// flights.json): under FORM ON ME a ship in formation shoots at a hostile within `form_engage_m` of its leader from any
    /// bearing, turning its guns on it while its thrusters keep the slot; it lets the slot slip at most `form_leash_m`, for at
    /// most `form_off_slot_s`, then flies back before it shoots again (0: only what crosses its leader's nose).
    pub form_engage_m: f64,
    pub form_leash_m: f64,
    pub form_off_slot_s: f64,
    /// The squadron lost half its ships on a capital (M10-T16, `AiContext.capital_abort`, set by `WingDirector`): its
    /// fighters regroup off any capital they were running on and hold their fire there.
    pub capital_abort: bool,
}

impl Context {
    pub fn new() -> Self {
        Context {
            engage_radius_m: 2000.0,
            guard_radius_m: 1500.0,
            ..Default::default()
        }
    }

    /// `AiContext.clear_wing`.
    pub fn clear_wing(&mut self) {
        self.order = ORDER_ENGAGE_AT_WILL;
        self.leader_id = 0;
        self.leader_target_id = 0;
        self.engage_radius_m = 2000.0;
        self.has_slot = false;
        self.slot_offset = Vector3::ZERO;
        self.link = None;
        self.link_velocity = Vector3::ZERO;
        self.wing_ids.clear();
        self.cover = false;
        self.cohesion_m = 0.0;
        self.rejoined_m = 0.0;
        self.strayed = false;
        self.leash_m = 0.0;
        self.catch_up_m = 0.0;
        self.catch_up_mps = 0.0;
        self.form_engage_m = 0.0;
        self.form_leash_m = 0.0;
        self.form_off_slot_s = 0.0;
        self.capital_abort = false;
    }
}

/// Whether `order` lets the pilot attack nothing: form on me and both hold-fire orders.
fn stands_down(order: u8) -> bool {
    matches!(order, ORDER_FORM_ON_ME | ORDER_FORM_HOLD_FIRE | ORDER_HOLD_POSITION)
}

/// Whether `order` forbids every shot (M8-T19).
fn holds_fire(order: u8) -> bool {
    matches!(order, ORDER_FORM_HOLD_FIRE | ORDER_HOLD_POSITION)
}

// This tick's perception of the own ship, as `Perception` carries it.
#[derive(Clone, Copy)]
struct Percept {
    now_s: f64,
    position: Vector3,
    basis: Basis,
    velocity: Vector3,
    angular: Vector3,
    forward: Vector3,
    hull_fraction: f64,
    muzzle_offset: Vector3,
    incoming_fire: i64,
    last_hit_s: f64,
    last_bolt_hit_s: f64,
    last_attacker_id: i64,
    friendly_fire: bool,
    origin: [f64; 3],
}

impl Percept {
    fn pose(&self) -> Pose {
        Pose {
            now_s: self.now_s,
            position: self.position,
            basis: self.basis,
            velocity: self.velocity,
            angular: self.angular,
            origin: self.origin,
        }
    }

    fn local_of(&self, point: [f64; 3]) -> Vector3 {
        self.pose().local_of(point)
    }
}

// This tick's derived context (`AiContext.refresh`): the leader, the objective and the guard post as rows.
#[derive(Clone, Copy, Default)]
struct Derived {
    leader: i32,
    objective: i32,
    objective_range_m: f64,
    guarding: bool,
    guard_point: Vector3,
    guard_velocity: Vector3,
    guarded: i32,
}

/// Everything a behaviour reads this tick: the rows, the picked lists, the split and the own perception.
struct Tick<'a> {
    rows: &'a Rows,
    // The own row and the field's marks of fleeing civilians (M5-T16).
    own_row: usize,
    fleeing: &'a [bool],
    alarmed: &'a [bool],
    // The big hulls' rows, for a civilian's shelter at a station of its people or a neutral port (M7-T55).
    hulls: &'a [u32],
    points: &'a [SubPoint],
    capitals: &'a [(i64, Arc<CapitalSpec>)],
    runs: RunTuning,
    raiders_ix: Option<u32>,
    relations: &'a [u8],
    contacts: &'a [i32],
    broadcasts: &'a [i32],
    lists: &'a pilot::Lists,
    p: Percept,
    d: Derived,
    // The context's wing fields the behaviours read, copied so a behaviour needs no borrow of the brain.
    ctx_guard_radius_sq: f64,
    ctx_slot_offset: Vector3,
    ctx_link: Option<[f64; 3]>,
    ctx_link_velocity: Vector3,
    ctx_leash_m: f64,
    ctx_catch_up: (f64, f64),
    ctx_form_fire: (f64, f64, f64),
    ctx_capital_abort: bool,
}

impl Tick<'_> {
    // The capital whose body is `body`, as its brain knows it (M10-T16).
    fn capital_spec(&self, body: i64) -> Option<&CapitalSpec> {
        self.capitals
            .binary_search_by_key(&body, |e| e.0)
            .ok()
            .map(|k| self.capitals[k].1.as_ref())
    }

    // Whether row `j` is a warship a raider leaves alone (D12.10): a capital ship with a brain (the bench's stand-ins until
    // T45 are not), no civilian.
    fn raider_shuns(&self, j: usize) -> bool {
        self.raiders_ix == Some(self.rows.faction_ix[self.own_row])
            && self.rows.kinds.get(j).copied() == Some(KIND_CAPITAL)
            && !self.rows.is_civilian(j)
            && self.capital_spec(self.rows.body_ids[j]).is_some()
    }

    // Contact `k`'s row.
    fn row(&self, k: usize) -> usize {
        self.contacts[k] as usize
    }

    fn relation(&self, row: usize) -> u8 {
        self.relations
            .get(self.rows.seen_ix(row, self.rows.faction_ix[self.own_row]) as usize)
            .copied()
            .unwrap_or(pilot::NEUTRAL)
    }

    // `Contact.forward` and `up`: the nose and the top, unit, as the scan stamps them.
    fn forward_of(&self, row: usize) -> Vector3 {
        neg(normalized(col_c(&self.rows.bases[row])))
    }

    fn up_of(&self, row: usize) -> Vector3 {
        normalized(col_b(&self.rows.bases[row]))
    }

    // Whether the thinking ship is a civilian hull (M5-T16).
    fn own_civilian(&self) -> bool {
        self.rows.is_civilian(self.own_row)
    }

    // The civilian flight's view of this think (M5-T16); `brake_mps2` 0 where nothing is flown from it.
    fn civilian_view(&self, radius: f64, speed_mps: f64, brake_mps2: f64) -> civilian::View<'_> {
        civilian::View {
            rows: self.rows,
            contacts: self.contacts,
            own_row: self.own_row,
            radius,
            speed_mps,
            fleeing: self.fleeing,
            shun: -1,
            hulls: self.hulls,
            brake_mps2,
        }
    }

    // How far from its centre a target's surface lies (M5-T16): a civilian hull's radius, so an attack's ranges are
    // measured to a 260 m freighter's skin; 0 for any other target, whose ranges stay centre to centre.
    // A big hull with a surface (M7-T06, the station) lies as far off as its nearest volume: what is left of the centre
    // range once that is taken off.
    fn surface_of(&self, target_id: i64) -> f64 {
        let r = self.rows.row_of_id(target_id);
        match usize::try_from(r) {
            Ok(j) if self.rows.is_civilian(j) => self.rows.radii[j],
            Ok(j) => self.big_hull_depth(j, self.p.position),
            _ => 0.0,
        }
    }

    // How much nearer than its centre row `j`'s surface lies from `at` (M7-T06); 0 for a row without one.
    fn big_hull_depth(&self, j: usize, at: Vector3) -> f64 {
        match surface::nearest_of_row(self.rows, j, at) {
            Some((_, d)) => maxf(f64::from(length(sub(self.rows.positions[j], at))) - d, 0.0),
            None => 0.0,
        }
    }

    // Whether a hostile big hull is among the contacts (M7-T10): the ship is fighting at a station.
    fn at_hostile_hull(&self) -> bool {
        self.contacts.iter().any(|&r| {
            let j = r as usize;
            self.rows.surface(j).is_some() && self.relation(j) == pilot::HOSTILE
        })
    }

    // Row `j`'s velocity at World point `at`: a turning hull's skin moves under it (M7-T10).
    fn velocity_at(&self, j: usize, at: Vector3) -> Vector3 {
        match self.rows.surface(j) {
            Some(s) if s.spin_rad_s != 0.0 => add(
                self.rows.velocities[j],
                surface::surface_velocity(&self.rows.bases[j], self.rows.positions[j], s.spin_rad_s, at),
            ),
            _ => self.rows.velocities[j],
        }
    }

    // Hostile `h` (a place in the hostile list) as a row.
    fn hostile_row(&self, h: usize) -> usize {
        self.row(self.lists.hostiles[h] as usize)
    }

    // `AiContext.in_guard_zone`.
    fn in_guard_zone(&self, row: usize) -> bool {
        if self.d.guarded >= 0
            && self.rows.target_ids[row] == self.rows.ids[self.d.guarded as usize]
        {
            return true;
        }
        f64::from(dist_sq(self.rows.positions[row], self.d.guard_point)) <= self.ctx_guard_radius_sq
    }
}

impl<'a> Tick<'a> {
    #[allow(clippy::too_many_arguments)]
    fn new(
        rows: &'a Rows,
        field: &'a Field,
        own_row: usize,
        relations: &'a [u8],
        contacts: &'a [i32],
        broadcasts: &'a [i32],
        lists: &'a pilot::Lists,
        p: Percept,
        d: Derived,
        ctx: &Context,
    ) -> Self {
        Tick {
            rows,
            own_row,
            fleeing: &field.fleeing,
            alarmed: &field.alarmed,
            hulls: &field.surface_rows,
            points: &field.sub_points,
            capitals: &field.capitals,
            runs: field.runs,
            raiders_ix: field.raiders_ix,
            relations,
            contacts,
            broadcasts,
            lists,
            p,
            d,
            ctx_guard_radius_sq: ctx.guard_radius_m * ctx.guard_radius_m,
            ctx_slot_offset: ctx.slot_offset,
            ctx_link: ctx.link,
            ctx_link_velocity: ctx.link_velocity,
            ctx_leash_m: ctx.leash_m,
            ctx_catch_up: (ctx.catch_up_m, ctx.catch_up_mps),
            ctx_form_fire: (ctx.form_engage_m, ctx.form_leash_m, ctx.form_off_slot_s),
            ctx_capital_abort: ctx.capital_abort,
        }
    }
}

// --- the brain ---------------------------------------------------------------------------------------------------------

/// A pilot's brain: `AiPilot` with its behaviours and their states.
pub struct Brain {
    pub base: Profile,
    pub temperament: Temperament,
    pub profile: Profile,
    pub ship: Ship,
    pub ctx: Context,
    pub behaviours: Vec<u8>,
    weights: Vec<f64>,
    pub raw: Vec<f64>,
    pub weighted: Vec<f64>,
    pub current: i32,
    pub dwell_s: f64,
    pub switches: i64,
    reacted_hit_s: f64,
    // The first bolt hit since it last reacted (Q80): a burst is answered on time, not once it stops.
    unanswered_hit_s: f64,
    pub wanted_target_id: i64,
    pub avoid_exempt_id: i64,
    pub has_desired_velocity: bool,
    pub desired_velocity: Vector3,
    pub desired_all_axes: bool,
    pub avoiding: bool,
    pub avoiding_urgent: bool,
    pub contacts_seen: i64,
    /// The body whose close fire, with this civilian selected, the last think saw (0 none): the job tells the turrets.
    pub provoked_by: i64,
    ram: RamState,
    retreat: RetreatState,
    evade: EvadeState,
    attack: AttackState,
    guard: GuardState,
    formation: FormationState,
    rally: RallyState,
    path: PathState,
}

/// What one think gives back: the command and the mirrored state.
#[derive(Clone, Copy, Debug, Default)]
pub struct Output {
    pub flight: FlightCmd,
    pub fire: bool,
}

impl Brain {
    /// The route from its first waypoint again.
    pub fn restart_route(&mut self) {
        self.path.reset();
    }

    /// `AiPilot._init`: the profile scaled by the temperament, the behaviours given (in tie order), each retuned.
    pub fn new(base: Profile, temperament: Temperament, seed: i64, kinds: &[u8]) -> Self {
        let profile = base.scaled(&temperament);
        let mut brain = Brain {
            base,
            temperament,
            profile,
            ship: Ship::default(),
            ctx: Context::new(),
            behaviours: Vec::new(),
            weights: Vec::new(),
            raw: Vec::new(),
            weighted: Vec::new(),
            current: -1,
            dwell_s: 0.0,
            switches: 0,
            reacted_hit_s: f64::NEG_INFINITY,
            unanswered_hit_s: f64::NEG_INFINITY,
            wanted_target_id: TARGET_NONE,
            avoid_exempt_id: 0,
            has_desired_velocity: false,
            desired_velocity: Vector3::ZERO,
            desired_all_axes: false,
            avoiding: false,
            avoiding_urgent: false,
            contacts_seen: 0,
            provoked_by: 0,
            ram: RamState::new(hash_seed(seed, "ram")),
            retreat: RetreatState::new(&profile),
            evade: EvadeState::new(hash_seed(seed, "evade")),
            attack: AttackState::new(&profile, hash_seed(seed, "attack")),
            guard: GuardState::new(&profile),
            formation: FormationState::new(&profile),
            rally: RallyState::new(&profile),
            path: PathState::default(),
        };
        for &kind in kinds {
            brain.add_behaviour(kind);
        }
        brain
    }

    /// `AiPilot.add_behaviour`: at its tie-order place, retuned, weighted by the profile.
    pub fn add_behaviour(&mut self, kind: u8) -> bool {
        if usize::from(kind) >= KINDS || self.behaviours.contains(&kind) {
            return false;
        }
        let at = self
            .behaviours
            .iter()
            .position(|&k| k > kind)
            .unwrap_or(self.behaviours.len());
        if self.current >= at as i32 {
            self.current += 1;
        }
        self.behaviours.insert(at, kind);
        self.weights
            .insert(at, self.profile.weights[usize::from(kind)]);
        self.raw.insert(at, 0.0);
        self.weighted.insert(at, 0.0);
        self.retune_one(kind);
        true
    }

    /// `AiPilot.set_temperament`: skill and aggression change live and every behaviour retunes.
    pub fn set_temperament(&mut self, temperament: Temperament) {
        self.temperament = temperament;
        self.profile = self.base.scaled(&temperament);
        let kinds: Vec<u8> = self.behaviours.clone();
        for (i, kind) in kinds.iter().enumerate() {
            self.retune_one(*kind);
            self.weights[i] = self.profile.weights[usize::from(*kind)];
        }
    }

    fn retune_one(&mut self, kind: u8) {
        match kind {
            KIND_RAM => self.ram.retune(&self.temperament),
            KIND_RETREAT => self.retreat.retune(&self.profile),
            KIND_EVADE => self.evade.retune(&self.temperament),
            KIND_ATTACK => self.attack.retune(&self.profile, &self.temperament),
            _ => {}
        }
    }

    /// `AiPilot.reset`: back to the starting state, every behaviour's too.
    pub fn reset(&mut self) {
        self.current = -1;
        self.dwell_s = 0.0;
        self.switches = 0;
        self.reacted_hit_s = f64::NEG_INFINITY;
        self.unanswered_hit_s = f64::NEG_INFINITY;
        self.avoid_exempt_id = 0;
        for v in self.raw.iter_mut() {
            *v = 0.0;
        }
        for v in self.weighted.iter_mut() {
            *v = 0.0;
        }
        self.wanted_target_id = TARGET_NONE;
        self.ram.reset();
        self.retreat.reset();
        self.evade.reset();
        self.attack.reset();
        self.guard.reset();
        self.formation.reset();
        self.rally.reset();
        self.path.reset();
    }

    /// The place of `kind` among the behaviours, or -1.
    pub fn index_of(&self, kind: u8) -> i32 {
        self.behaviours
            .iter()
            .position(|&k| k == kind)
            .map_or(-1, |i| i as i32)
    }

    pub fn current_kind(&self) -> i32 {
        if self.current < 0 {
            -1
        } else {
            i32::from(self.behaviours[self.current as usize])
        }
    }

    /// `BehaviourRam.commit` from outside (a test seam the facade mirrors).
    pub fn ram_commit(&mut self, target_id: i64) {
        self.ram.committed = true;
        self.ram.target_id_value = target_id;
    }

    /// What the last think left of a civilian's flight (M5-T16): fleeing (running from a threat or an alarm, or dodging
    /// fire) and alarmed (doing so from a threat it saw itself, whose alarm spreads to its people, Q25).
    pub fn flight_flags(&self) -> (bool, bool) {
        match u8::try_from(self.current_kind()) {
            Ok(KIND_RETREAT) => (true, self.retreat.threatened),
            Ok(KIND_EVADE) => (true, true),
            _ => (false, false),
        }
    }

    /// Whether the ram is committed now (the facade's GDScript flag follows it every think).
    pub fn ram_committed(&self) -> bool {
        self.ram.committed
    }

    /// `BehaviourRam.commit` called between thinks: commits to the target the last think would have picked (the attack's
    /// target, else the nearest hostile) and returns its id, 0 when there was none.
    pub fn ram_commit_now(&mut self) -> i64 {
        if self.ram.pick != 0 {
            self.ram.committed = true;
            self.ram.target_id_value = self.ram.pick;
        }
        self.ram.pick
    }

    /// `AiPilot.keep_ids`: the contacts kept beyond the nearest k.
    fn keep_ids(&self, out: &mut Vec<i64>) {
        out.clear();
        out.extend_from_slice(&self.ctx.wing_ids);
        for id in [
            self.ctx.leader_id,
            self.ctx.leader_target_id,
            self.ctx.current_target_id,
            self.ctx.attack_target_id,
        ] {
            if id > 0 {
                out.push(id);
            }
        }
        if let Some(route) = &self.ctx.route
            && route.pace_id != 0
        {
            out.push(route.pace_id);
        }
        if self.wanted_target_id > 0 {
            out.push(self.wanted_target_id);
        }
    }

    /// One think (`AiPilotDriver.step` from the perception to the command): the lists picked from the rows as the driver
    /// picks them, `AiContext.refresh`, the selection, the behaviour in control, the avoidance filter and the re-seek.
    /// None when the ship has no row this tick.
    #[allow(clippy::too_many_arguments)]
    pub fn think(
        &mut self,
        rows: &Rows,
        bolts: &Bolts,
        work: &mut contact::Work<'_>,
        field: &Field,
        own_row: usize,
        scratch: &mut Scratch,
        keep_scratch: &mut Vec<i64>,
        inputs: &Inputs,
    ) -> Output {
        // The perception of the own row.
        let basis = rows.bases[own_row];
        let p = Percept {
            now_s: inputs.now_s,
            position: rows.positions[own_row],
            basis,
            velocity: rows.velocities[own_row],
            angular: rows.angular[own_row],
            forward: neg(col_c(&basis)),
            hull_fraction: inputs.hull_fraction,
            muzzle_offset: xform(&basis, self.ship.muzzle_local),
            incoming_fire: 0,
            last_hit_s: inputs.last_hit_s,
            last_bolt_hit_s: inputs.last_bolt_hit_s,
            last_attacker_id: inputs.last_attacker_id,
            friendly_fire: inputs.friendly_fire,
            origin: inputs.origin,
        };
        // The lists, as `ContactScan` picks them: the nearest k (the nearest hostile and the keeps when the cut left any
        // out), the nearest statics, the incoming fire and the broadcasts.
        let view = contact::View {
            body_ids: &rows.body_ids,
            positions: &rows.positions,
            body_faction: &rows.faction_ix,
            body_flags: &rows.flags,
            observer: rows.faction_ix[own_row],
            is_ship: &rows.rigid,
            reach: &rows.reach,
            is_static: &rows.is_static,
            is_mine: &rows.is_mine,
            radii: &rows.radii,
            bolt_positions: &bolts.positions,
            bolt_velocities: &bolts.velocities,
            bolt_faction: &bolts.faction_ix,
            bolt_shooters: &bolts.shooters,
        };
        scratch.hostile_row.clear();
        scratch.friendly_row.clear();
        for &r in inputs.relations {
            scratch.hostile_row.push(r == pilot::HOSTILE);
            scratch.friendly_row.push(r == pilot::FRIENDLY);
        }
        contact::nearest_among(
            &view,
            work.query,
            &field.ship_rows,
            Some(&scratch.hostile_row),
            inputs.own_body_id,
            p.position,
            inputs.nearest_k,
            SENSOR_RANGE_M,
            &mut scratch.contacts,
        );
        if scratch.contacts.last() == Some(&-1) {
            scratch.contacts.pop();
            self.keep_ids(keep_scratch);
            if inputs.selected_id != 0 {
                keep_scratch.push(inputs.selected_id);
            }
            if inputs.last_attacker_id != 0 && inputs.now_s - inputs.last_hit_s <= KEEP_ATTACKER_S {
                keep_scratch.push(inputs.last_attacker_id);
            }
            let range_sq = SENSOR_RANGE_M * SENSOR_RANGE_M;
            for &id in keep_scratch.iter() {
                if id > 0 {
                    keep(
                        rows,
                        &mut scratch.contacts,
                        rows.row_of_id(id),
                        inputs.own_body_id,
                        p.position,
                        range_sq,
                    );
                }
            }
            // Every row with the objective's or the guarded ship's name, as `ContactScan._keep_named` keeps them: from the
            // tick's name index, or matched now for a name pushed since it was built.
            for key in [&self.ctx.objective_key, &self.ctx.guard_key] {
                if key.is_empty() {
                    continue;
                }
                scratch.named.clear();
                match field.named.iter().find(|(k, _)| k == key) {
                    Some((_, list)) => scratch.named.extend_from_slice(list),
                    None => {
                        let wanted = rows.name_id(key);
                        if wanted != 0 {
                            scratch.named.extend(
                                rows.name_ids
                                    .iter()
                                    .enumerate()
                                    .filter(|(_, n)| **n == wanted)
                                    .map(|(r, _)| r as u32),
                            );
                        }
                    }
                }
                for i in 0..scratch.named.len() {
                    keep(
                        rows,
                        &mut scratch.contacts,
                        scratch.named[i] as i32,
                        inputs.own_body_id,
                        p.position,
                        range_sq,
                    );
                }
            }
            scratch.contacts.sort_unstable();
        }
        // A big hull near enough to matter is a contact however crowded the cut was (M7-T10): its skin always reaches
        // avoidance, the fire lane and the attack.
        for &r in &field.surface_rows {
            let (j, i) = (r as usize, r as i32);
            if rows.body_ids[j] == inputs.own_body_id || scratch.contacts.contains(&i) {
                continue;
            }
            if f64::from(distance(rows.positions[j], p.position)) - rows.radii[j] > SURFACE_SIGHT_M {
                continue;
            }
            if surface::nearest_of_row(rows, j, p.position).is_some_and(|(_, d)| d <= SURFACE_SIGHT_M) {
                let at = scratch.contacts.partition_point(|&x| x < i);
                scratch.contacts.insert(at, i);
            }
        }
        if inputs.lean {
            scratch.statics.clear();
        } else {
            contact::statics_into(
                &view,
                work,
                &scratch.friendly_row,
                inputs.own_body_id,
                p.position,
                inputs.static_k,
                SENSOR_RANGE_M,
                &mut scratch.statics,
            );
        }
        let mut p = p;
        // No bolt can be incoming from farther than the fastest bolt and the ship's own speed carry in the horizon, plus
        // the miss distance: the grid gives the same count as the loop over every bolt.
        let reach_max = (field.max_bolt_speed + f64::from(length(p.velocity))) * 2.0 + 15.0 + 1.0;
        p.incoming_fire = if inputs.lean {
            0
        } else {
            contact::incoming_near(
                &view,
                &scratch.hostile_row,
                inputs.own_body_id,
                p.position,
                p.velocity,
                &field.bolt_cells,
                work.grid.cell_m,
                reach_max,
                &mut scratch.bolt_candidates,
            )
        };
        contact::broadcasts_among(
            &view,
            &field.broadcasters,
            inputs.own_body_id,
            p.position,
            SENSOR_RANGE_M,
            &mut scratch.broadcasts,
        );
        self.contacts_seen = scratch.contacts.len() as i64;
        // A civilian is frightened by any ship's fire that comes close to its hull (M7-T29), and when that ship had it
        // selected the fire was meant: its turrets may answer (the job hands the pair to the turrets' memory).
        self.provoked_by = 0;
        if !inputs.lean && rows.is_civilian(own_row) {
            let shooter = contact::close_fire_from(
                &view,
                inputs.own_body_id,
                p.position,
                p.velocity,
                self.ship.radius + CLOSE_FIRE_M,
                &field.bolt_cells,
                work.grid.cell_m,
                reach_max + self.ship.radius,
                &mut scratch.bolt_candidates,
            );
            if let Some(&r) = scratch.contacts.iter().find(|&&r| rows.body_ids[r as usize] == shooter && shooter != 0) {
                let j = r as usize;
                let relation = inputs.relations.get(rows.seen_ix(j, rows.faction_ix[own_row]) as usize).copied().unwrap_or(pilot::NEUTRAL);
                // A hostile's fire is M5's business (the threat list); this is for everyone else's. A big hull's (the
                // station's grid) is aimed past its traffic, not at it (M7-T40).
                if relation != pilot::HOSTILE && rows.surface(j).is_none() {
                    self.retreat.scare(shooter, p.now_s);
                    if rows.target_ids[j] == rows.ids[own_row] {
                        self.provoked_by = shooter;
                    }
                }
            }
        }
        // `AiContext.refresh`.
        pilot::context_lists(
            rows,
            inputs.relations,
            rows.faction_ix[own_row],
            &scratch.contacts,
            p.position,
            inputs.self_id,
            self.ctx.leader_id,
            &mut scratch.lists,
        );
        let mut tick = Tick::new(
            rows,
            field,
            own_row,
            inputs.relations,
            &scratch.contacts,
            &scratch.broadcasts,
            &scratch.lists,
            p,
            Derived {
                leader: -1,
                objective: -1,
                objective_range_m: f64::INFINITY,
                guarding: false,
                guard_point: Vector3::ZERO,
                guard_velocity: Vector3::ZERO,
                guarded: -1,
            },
            &self.ctx,
        );
        let mut d = tick.d;
        if scratch.lists.leader >= 0 {
            d.leader = scratch.contacts[scratch.lists.leader as usize];
        }
        if !self.ctx.guard_key.is_empty() {
            let guarded = first_named(rows, &scratch.contacts, &self.ctx.guard_key);
            self.ctx.guard_id = if guarded >= 0 {
                rows.ids[guarded as usize]
            } else {
                0
            };
            if guarded >= 0 {
                let g = guarded as usize;
                let forward = tick.forward_of(g);
                let up = tick.up_of(g);
                let right = cross(forward, up);
                let o = self.ctx.guard_offset;
                d.guard_point = sub(
                    add(add(rows.positions[g], scale(right, o.x)), scale(up, o.y)),
                    scale(forward, o.z),
                );
                d.guard_velocity = rows.velocities[g];
                d.guarding = true;
                d.guarded = guarded;
            }
        } else if let Some(post) = self.ctx.guard_post {
            d.guard_point = p.local_of(post);
            d.guard_velocity = Vector3::ZERO;
            d.guarding = true;
        }
        if !self.ctx.objective_key.is_empty() {
            let mut objective = first_named(rows, &scratch.contacts, &self.ctx.objective_key);
            if objective < 0 {
                objective = first_named(rows, &scratch.broadcasts, &self.ctx.objective_key);
            }
            self.ctx.objective_id = if objective >= 0 {
                rows.ids[objective as usize]
            } else {
                0
            };
            if objective >= 0 {
                d.objective = objective;
                d.objective_range_m =
                    f64::from(distance(rows.positions[objective as usize], p.position));
            }
        }
        tick.d = d;
        self.ctx.strayed = strayed(&tick, &self.ctx);
        // `AiPilot.think`.
        self.select(&tick, inputs.dt);
        let mut out = Output::default();
        let mut detouring = false;
        self.has_desired_velocity = false;
        self.desired_all_axes = false;
        if self.current < 0 {
            self.wanted_target_id = TARGET_NONE;
        } else {
            let kind = self.behaviours[self.current as usize];
            let mut cmd = FlightCmd::default();
            let mut fire = false;
            let mut wish = Wish::default();
            match kind {
                KIND_RAM => self.ram.think(&tick, &self.ship, &mut cmd, &mut wish),
                KIND_RETREAT => self.retreat.think(&tick, &self.ship, &mut cmd, &mut wish),
                KIND_EVADE => self
                    .evade
                    .think(&tick, &self.ship, inputs.dt, &mut cmd, &mut wish),
                KIND_ATTACK => {
                    fire = self
                        .attack
                        .think(&tick, &self.ship, inputs.dt, &mut cmd, &mut wish)
                }
                KIND_GUARD => self.guard.think(&tick, &self.ship, &mut cmd, &mut wish),
                KIND_FORMATION => {
                    // A ship in its slot shoots at what comes into its guns' reach unless the order holds its fire
                    // (M8-T19); only a pilot that attacks at all, and never a passive one.
                    let gunner = (!holds_fire(self.ctx.order)
                        && !self.attack.passive
                        && self.index_of(KIND_ATTACK) >= 0)
                        .then(|| Gunner {
                            tactics: self.profile.tactics,
                            aim: self.attack.aim_offset_at(tick.p.now_s),
                        });
                    fire = self.formation.think(
                        &tick,
                        &self.ship,
                        inputs.dt,
                        self.ctx.order == ORDER_HOLD_POSITION,
                        gunner,
                        &mut cmd,
                        &mut wish,
                    )
                }
                KIND_RALLY => self.rally.think(&tick, &self.ship, &mut cmd, &mut wish),
                KIND_FOLLOW_PATH => self.path.think(
                    &tick,
                    &self.ship,
                    &self.ctx.route,
                    inputs.dt,
                    &mut cmd,
                    &mut wish,
                ),
                _ => cmd.brake = self.profile.idle_hold,
            }
            // A run whose straight way lies through a big hull flies round the hull instead (M7-T10).
            if kind == KIND_ATTACK
                && let Some(goal) = self.attack.goal
                && let Some(round) = detour(&tick, &self.ship, goal, self.profile.tactics.closing_far_mps)
            {
                let dv = sub(round, tick.p.velocity);
                let nose = if f64::from(length(dv)) > 1.0 { dv } else { round };
                cmd = FlightCmd::default();
                cmd.rot = brain_maths::face(&tick.p.basis, nose, self.ship.capability.rate_max, brain_maths::K_FACE);
                seek_velocity(&mut cmd, &tick.p, &self.ship.capability, round, false, &mut wish);
                fire = false;
                detouring = true;
            }
            self.desired_velocity = wish.velocity;
            self.has_desired_velocity = wish.has;
            self.desired_all_axes = wish.all_axes;
            self.wanted_target_id = match kind {
                KIND_ATTACK => self.attack.target_id(),
                KIND_RAM => self.ram.target_id(),
                KIND_FOLLOW_PATH => self.path.target_id(&self.ctx.route),
                KIND_FORMATION => self.formation.target_id(),
                _ => TARGET_NONE,
            };
            self.ctx.current_target_id = self.wanted_target_id.max(0);
            if kind == KIND_ATTACK && self.wanted_target_id > 0 {
                self.ctx.attack_target_id = self.wanted_target_id;
            }
            self.avoid_exempt_id = if kind == KIND_RAM && self.ram.committed {
                self.ram.target_id_value
            } else {
                0
            };
            if !self.profile.fires {
                fire = false;
            }
            out.flight = cmd;
            out.fire = fire;
        }
        self.ram.remember_pick(&tick, &self.ctx);
        // `AiPilotDriver._avoid`: the brain's wish through the avoidance filter, re-sought when it changed.
        // Flying round a hull is avoiding it, whether or not the filter below changes anything more.
        self.avoiding = detouring;
        self.avoiding_urgent = false;
        let mut steered: Option<Vector3> = None;
        if !inputs.lean
            && !out.flight.brake
            && !(scratch.contacts.is_empty() && scratch.statics.is_empty())
        {
            let wish = if self.has_desired_velocity {
                self.desired_velocity
            } else {
                p.velocity
            };
            let cap = &self.ship.capability;
            // A docking lane leads through a big hull's openings (a tunnel, a bay's mouth): the lane is trusted against
            // the hulls, and only ships and rocks are dodged on it (M7-T10).
            let on_lane = self.current_kind() == i32::from(KIND_FOLLOW_PATH)
                && self.ctx.route.as_ref().is_some_and(|r| r.precise);
            if on_lane {
                scratch.lane_contacts.clear();
                scratch.lane_contacts.extend(
                    scratch.contacts.iter().copied().filter(|&r| rows.surface(r as usize).is_none()),
                );
            }
            // A wingman forming up keeps off its friends whatever the dodges ask (M7-T76).
            scratch.friend_rows.clear();
            if self.current_kind() == i32::from(KIND_FORMATION) {
                let relation = |j: usize| inputs.relations.get(rows.seen_ix(j, rows.faction_ix[own_row]) as usize).copied();
                scratch.friend_rows.extend(scratch.contacts.iter().copied().filter(|&r| {
                    let j = r as usize;
                    j != own_row
                        && rows.rigid[j]
                        && rows.surface(j).is_none()
                        && relation(j) == Some(pilot::FRIENDLY)
                }));
            }
            let avoided = pilot::avoid_keeping_off(
                rows,
                &pilot::Ship {
                    position: p.position,
                    velocity: p.velocity,
                    radius: self.ship.radius,
                    a_retro: cap.a_retro,
                    rate_max_x: f64::from(cap.rate_max.x),
                    rate_max_y: f64::from(cap.rate_max.y),
                    a_rcs_x: cap.a_rcs_x,
                    a_rcs_y: cap.a_rcs_y,
                    tie_hash: self.ship.tie_hash,
                },
                if on_lane { &scratch.lane_contacts } else { &scratch.contacts },
                &scratch.statics,
                self.avoid_exempt_id,
                &scratch.friend_rows,
                wish,
            );
            if avoided.v_des != wish || avoided.pull_out {
                self.avoiding = true;
                self.avoiding_urgent = avoided.urgent;
                let horizon = if avoided.urgent {
                    URGENT_SEEK_HORIZON_S
                } else {
                    brain_maths::HORIZON_S
                };
                brain_maths::apply_seek(
                    &mut out.flight,
                    &brain_maths::seek(
                        p.velocity,
                        avoided.v_des,
                        &p.basis,
                        cap,
                        horizon,
                        (self.has_desired_velocity && self.desired_all_axes) || avoided.pull_out,
                    ),
                );
                // Falling at a big hull (M7-T10): the nose goes where the burn must, and the guns wait.
                if avoided.pull_out {
                    let dv = sub(avoided.v_des, p.velocity);
                    if f64::from(length(dv)) > brain_maths::COAST_BELOW_MPS {
                        out.flight.rot = brain_maths::face(&p.basis, dv, cap.rate_max, brain_maths::K_FACE);
                    }
                    out.fire = false;
                }
                steered = Some(avoided.v_des);
            }
        }
        // A jump vortex announced or open kills what it forms or closes on (M8-T17): every wish keeps out of its volume.
        if !inputs.keep_outs.is_empty() {
            let cap = &self.ship.capability;
            let wish = steered.unwrap_or(if self.has_desired_velocity && !out.flight.brake {
                self.desired_velocity
            } else {
                p.velocity
            });
            let ship = keep_out::Ship {
                position: p.position,
                velocity: p.velocity,
                radius: self.ship.radius,
                a_brake: cap.a_retro.max(cap.a_main * 0.5),
                body_id: inputs.own_body_id,
                tie_hash: self.ship.tie_hash,
            };
            if let Some((v_des, urgent)) = keep_out::steer(inputs.keep_outs, inputs.origin, &ship, wish) {
                self.avoiding = true;
                self.avoiding_urgent |= urgent;
                out.flight.brake = false;
                let horizon = if urgent { URGENT_SEEK_HORIZON_S } else { brain_maths::HORIZON_S };
                brain_maths::apply_seek(&mut out.flight, &brain_maths::seek(p.velocity, v_des, &p.basis, cap, horizon, true));
                if urgent {
                    let dv = sub(v_des, p.velocity);
                    if f64::from(length(dv)) > brain_maths::COAST_BELOW_MPS {
                        out.flight.rot = brain_maths::face(&p.basis, dv, cap.rate_max, brain_maths::K_FACE);
                    }
                }
            }
        }
        out
    }

    // `AiPilot.select`: scores the behaviours and hands control over by the rule.
    fn select(&mut self, tick: &Tick, dt: f64) {
        self.dwell_s += dt;
        let mut best: i32 = -1;
        let mut best_score = 0.0;
        for i in 0..self.behaviours.len() {
            let weight = self.weights[i];
            let raw = if weight > 0.0 {
                clampf(self.score(self.behaviours[i], tick), 0.0, 1.0)
            } else {
                0.0
            };
            let weighted = raw * weight;
            self.raw[i] = raw;
            self.weighted[i] = weighted;
            if weighted > best_score {
                best_score = weighted;
                best = i as i32;
            }
        }
        let evade_index = self.index_of(KIND_EVADE);
        if evade_index >= 0 && self.weights[evade_index as usize] > 0.0 {
            let hit_s = tick.p.last_bolt_hit_s;
            if hit_s > self.reacted_hit_s && self.unanswered_hit_s == f64::NEG_INFINITY {
                self.unanswered_hit_s = hit_s;
            }
            let committed = self.current_kind() == i32::from(KIND_RAM) && self.ram.committed;
            if self.unanswered_hit_s > f64::NEG_INFINITY
                && !committed
                && tick.p.now_s + dt - self.unanswered_hit_s >= self.temperament.reaction_s() - 1e-6
            {
                self.reacted_hit_s = hit_s;
                self.unanswered_hit_s = f64::NEG_INFINITY;
                if self.current != evade_index {
                    self.switch_to(evade_index);
                }
                self.evade.on_hit();
                return;
            }
            if self.current == evade_index && self.evade.locked() {
                return;
            }
        }
        if best < 0 {
            let idle = self.index_of(KIND_IDLE);
            if idle >= 0 && idle != self.current {
                self.switch_to(idle);
            }
            return;
        }
        if best == self.current {
            return;
        }
        if self.current < 0 {
            self.switch_to(best);
            return;
        }
        let current_score = self.weighted[self.current as usize];
        let lead_needed = if self.dwell_s < self.profile.min_dwell_s {
            self.profile.emergency_margin
        } else {
            self.profile.stickiness
        };
        if current_score <= 0.0 || best_score > current_score + lead_needed {
            self.switch_to(best);
        }
    }

    fn score(&mut self, kind: u8, tick: &Tick) -> f64 {
        match kind {
            KIND_RAM => self.ram.score(tick, &self.ctx),
            KIND_RETREAT => self.retreat.score(tick, &self.ctx),
            KIND_EVADE => self.evade.score(tick, &self.ctx),
            KIND_ATTACK => {
                let score = self.attack.score(tick, &self.ctx);
                // An armed civilian attacks only once it has turned on its pursuers (M10 Q97); retreat scores first.
                if self.retreat.fight_odds > 0.0 && !self.retreat.standing {
                    0.0
                } else {
                    score
                }
            }
            KIND_GUARD => self.guard.score(tick, &self.ctx),
            KIND_FORMATION => self.formation.score(tick, &self.ctx),
            KIND_RALLY => self.rally.score(tick, &self.ctx),
            KIND_FOLLOW_PATH => self.path.score(tick, &self.ctx),
            _ => IDLE_SCORE,
        }
    }

    fn switch_to(&mut self, index: i32) {
        self.current = index;
        self.dwell_s = 0.0;
        self.switches += 1;
        match self.behaviours[index as usize] {
            KIND_ATTACK => self.attack.enter(),
            KIND_EVADE => self.evade.enter(),
            KIND_FORMATION => self.formation.enter(),
            KIND_FOLLOW_PATH => self.path.enter(),
            _ => {}
        }
    }

    // --- the mirrored state and the console ---------------------------------------------------------------------

    /// The behaviour in control's state the facade mirrors into its GDScript objects, up to `MIRROR` numbers.
    pub fn mirror(&self, out: &mut [f64; MIRROR]) {
        *out = [0.0; MIRROR];
        match self.current_kind() {
            k if k == i32::from(KIND_ATTACK) => {
                let a = &self.attack;
                out[0] = f64::from(u8::from(a.uses_slash));
                out[1] = f64::from(a.brain.state);
                out[2] = f64::from(u8::from(a.brain.firing));
                out[3] = a.brain.on_target_s;
                out[4] = a.brain.state_time_s;
                out[5] = f64::from(a.slash.state);
                out[6] = f64::from(u8::from(a.slash.firing));
                out[7] = f64::from(u8::from(a.slash.in_gate));
                out[8] = a.slash.passes as f64;
                out[9] = a.slash.time_on_target_s;
                out[10] = a.slash.state_time_s;
                out[11] = f64::from(u8::from(a.transit));
            }
            k if k == i32::from(KIND_EVADE) => {
                out[0] = self.evade.jinks as f64;
                out[1] = self.evade.jink_left_s;
                out[2] = self.evade.lock_until_jinks as f64;
            }
            k if k == i32::from(KIND_RAM) => {
                out[0] = f64::from(u8::from(self.ram.committed));
                out[1] = self.ram.rolls as f64;
                out[2] = self.ram.max_friends_seen as f64;
                let (hi, lo) = split_id(self.ram.target_id_value);
                out[3] = hi;
                out[4] = lo;
            }
            k if k == i32::from(KIND_FORMATION) => {
                out[0] = self.formation.slot_error_m;
                out[1] = f64::from(u8::from(self.formation.on_link));
                out[2] = f64::from(u8::from(self.formation.firing));
                out[3] = f64::from(u8::from(self.formation.holding));
            }
            k if k == i32::from(KIND_GUARD) => out[0] = self.guard.post_error_m,
            k if k == i32::from(KIND_FOLLOW_PATH) => {
                out[0] = self.path.index as f64;
                out[1] = f64::from(self.path.phase);
                out[2] = self.path.lag_m;
                out[3] = self.path.visited.len() as f64;
                out[4] = self.path.results.len() as f64;
                out[5] = self.path.hold_left_s;
            }
            _ => {}
        }
    }

    /// The console's `describe()` for the behaviour in control (`behaviour`, `state`, `for_s` and its own fields); the
    /// shell adds the scores and resolves the ids to names.
    pub fn describe(&self) -> Describe {
        let mut d = Describe::default();
        let kind = self.current_kind();
        d.behaviour = if kind < 0 {
            "none".to_string()
        } else {
            KIND_NAMES[kind as usize].to_string()
        };
        d.for_s = if kind < 0 {
            0.0
        } else {
            snappedf(self.dwell_s, 0.1)
        };
        d.state = "none".to_string();
        if kind < 0 {
            return d;
        }
        match kind as u8 {
            KIND_ATTACK => self.attack.describe(&mut d),
            KIND_EVADE => self.evade.describe(&mut d),
            KIND_RETREAT => self.retreat.describe(&mut d),
            KIND_RAM => self.ram.describe(&mut d),
            KIND_FORMATION => self.formation.describe(&mut d),
            KIND_GUARD => self.guard.describe(&mut d),
            KIND_RALLY => self.rally.describe(&mut d),
            KIND_FOLLOW_PATH => self.path.describe(&self.ctx.route, &mut d),
            _ => {
                d.state = if self.profile.idle_hold {
                    "hold"
                } else {
                    "coast"
                }
                .to_string()
            }
        }
        d
    }

    /// `BehaviourFollowPath.visited` and the finished demos' results, for the facade's mirror.
    pub fn path_visited(&self) -> &[i32] {
        &self.path.visited
    }

    pub fn path_results(&self) -> &[PathResult] {
        &self.path.results
    }
}

/// `MIRROR` numbers of behaviour state ride on every think's output.
pub const MIRROR: usize = 12;
const IDLE_SCORE: f64 = 0.05;

/// A `describe()` in plain data: the fields a behaviour reports, ids for the shell to name.
#[derive(Clone, Debug, Default)]
pub struct Describe {
    pub behaviour: String,
    pub state: String,
    pub for_s: f64,
    pub numbers: Vec<(&'static str, f64)>,
    pub flags: Vec<(&'static str, bool)>,
    pub ints: Vec<(&'static str, i64)>,
    pub texts: Vec<(&'static str, String)>,
    /// Fields that name a contact by its id (the shell looks the name up).
    pub names: Vec<(&'static str, i64)>,
}

/// One finished demo's result (`BehaviourFollowPath.results`): the manoeuvre's outcome, its kind and the waypoint.
#[derive(Clone, Debug)]
pub struct PathResult {
    pub outcome: brain_maths::Outcome,
    pub demo: u8,
    pub index: i64,
}

/// The id as two non-negative halves that fit a double exactly (the facade puts them back together).
pub fn split_id(id: i64) -> (f64, f64) {
    if id <= 0 {
        return (id as f64, 0.0);
    }
    let u = id as u64;
    ((u >> 32) as f64, (u & 0xffff_ffff) as f64)
}

// A behaviour's wish this tick (`seek_velocity`).
#[derive(Clone, Copy, Default)]
struct Wish {
    velocity: Vector3,
    has: bool,
    all_axes: bool,
}

// `AiBehaviour.seek_velocity`: the thrust toward `v_des` into `cmd` and the wish recorded.
fn seek_velocity(
    cmd: &mut FlightCmd,
    p: &Percept,
    cap: &Capability,
    v_des: Vector3,
    all_axes: bool,
    wish: &mut Wish,
) {
    wish.velocity = v_des;
    wish.has = true;
    wish.all_axes = all_axes;
    brain_maths::apply_seek(
        cmd,
        &brain_maths::seek(
            p.velocity,
            v_des,
            &p.basis,
            cap,
            brain_maths::HORIZON_S,
            all_axes,
        ),
    );
}


// The velocity that takes a ship round a big hull standing between it and `goal` (M7-T10), or none when the way is clear:
// out to beyond the girth of every hull in sight (so never into the slot between the spine and the drum), then round the
// hull's long axis the shorter way toward the goal's side, drifting along the axis to the goal's station. The straight way
// is tested to a keep-off distance short of the goal, so a goal on the hull itself (a mount) is reached from its own side.
fn detour(tick: &Tick, ship: &Ship, goal: Vector3, speed: f64) -> Option<Vector3> {
    let from = tick.p.position;
    let to = sub(goal, from);
    let dist = f64::from(length(to));
    let keep = ship.radius + pilot::MARGIN_M;
    let short = keep + pilot::SLIDE_BAND_M;
    if dist <= short {
        return None;
    }
    let end = add(from, scale(to, (1.0 - short / dist) as f32));
    let (mut blocked, mut girth) = (None, 0.0_f64);
    for &r in tick.contacts {
        let j = r as usize;
        let Some(s) = tick.rows.surface(j) else {
            continue;
        };
        girth = girth.max(s.girth);
        if blocked.is_none() && surface::segment_enters(tick.rows, j, from, end, keep) {
            blocked = Some(j);
        }
    }
    let j = blocked?;
    let (basis, origin) = (&tick.rows.bases[j], tick.rows.positions[j]);
    let q = surface::into_body(basis, origin, from);
    let g = surface::into_body(basis, origin, goal);
    let r = libm::hypot(q[0], q[1]);
    let out = if r > 1e-3 { [q[0] / r, q[1] / r] } else { [1.0, 0.0] };
    let mut round = [-out[1], out[0]];
    let side = round[0] * g[0] + round[1] * g[1];
    if side < 0.0 || (side == 0.0 && ship.tie_hash & 1 == 1) {
        round = [-round[0], -round[1]];
    }
    let v = if r < girth + short {
        let k = std::f64::consts::FRAC_1_SQRT_2 * speed;
        [(out[0] + round[0]) * k, (out[1] + round[1]) * k, 0.0]
    } else {
        [round[0] * speed, round[1] * speed, clampf((g[2] - q[2]) * 0.2, -0.5 * speed, 0.5 * speed)]
    };
    Some(add(surface::from_body(basis, Vector3::ZERO, v), tick.rows.velocities[j]))
}

// The first row of `list` named `wanted`, as `AiContext._named` finds it among the contacts every tick (M4-T18: a parked
// or far row with the same name earlier in the rows never hides the listed one); -1 for none.
fn first_named(rows: &Rows, list: &[i32], wanted: &str) -> i32 {
    // An empty wanted name, or one no row was ever given, matches nothing.
    let wanted = rows.name_id(wanted);
    if wanted == 0 {
        return -1;
    }
    list.iter()
        .copied()
        .find(|&r| r >= 0 && rows.name_ids[r as usize] == wanted)
        .unwrap_or(-1)
}

// `ContactScan._keep`: adds row `i` to a nearest-k selection when it is in range, not the ship's own and not in it yet.
fn keep(rows: &Rows, chosen: &mut Vec<i32>, i: i32, own_body_id: i64, at: Vector3, range_sq: f64) {
    if i < 0 {
        return;
    }
    let j = i as usize;
    if rows.body_ids[j] != own_body_id
        && !chosen.contains(&i)
        && f64::from(dist_sq(rows.positions[j], at)) <= range_sq
        && !rows.is_static[j]
        && !rows.is_sheltered(j)
    {
        chosen.push(i);
    }
}

// `AiContext.may_attack` for hostile `h` (a place in the hostile list).
fn may_attack(tick: &Tick, ctx: &Context, h: usize) -> bool {
    if ctx.strayed {
        return false;
    }
    let row = tick.hostile_row(h);
    if tick.d.guarding && !tick.in_guard_zone(row) {
        return false;
    }
    match ctx.order {
        order if stands_down(order) => false,
        ORDER_ATTACK_MY_TARGET => {
            ctx.leader_target_id != 0 && tick.rows.ids[row] == ctx.leader_target_id
        }
        ORDER_COVER_ME => {
            if tick.d.leader < 0 {
                return ctx.link.is_none();
            }
            let leader_at = tick.rows.positions[tick.d.leader as usize];
            if f64::from(dist_sq(tick.p.position, leader_at)) > COVER_LEASH_M * COVER_LEASH_M {
                return false;
            }
            f64::from(dist_sq(tick.rows.positions[row], leader_at))
                <= ctx.engage_radius_m * ctx.engage_radius_m
        }
        _ => true,
    }
}

// `AiContext.has_attackable`.
fn has_attackable(tick: &Tick, ctx: &Context) -> bool {
    if ctx.strayed {
        return false;
    }
    match ctx.order {
        order if stands_down(order) => return false,
        ORDER_ENGAGE_AT_WILL if !tick.d.guarding => return !tick.lists.hostiles.is_empty(),
        _ => {}
    }
    (0..tick.lists.hostiles.len()).any(|h| may_attack(tick, ctx, h))
}

fn may_retreat(ctx: &Context) -> bool {
    !stands_down(ctx.order)
}

// Whether a flight's wingman is too far from its lead to fight (M8-T19, `Context.strayed`): past `cohesion_m` it has
// strayed, and stays so until it is back within `rejoined_m`, so the flight fights as a group. The lead is where its row
// is, or where the wing's link puts it while it is out of sight.
fn strayed(tick: &Tick, ctx: &Context) -> bool {
    if ctx.cohesion_m <= 0.0 {
        return false;
    }
    let lead_at = if tick.d.leader >= 0 {
        tick.rows.positions[tick.d.leader as usize]
    } else if let Some(link) = ctx.link {
        tick.p.local_of(link)
    } else {
        return false;
    };
    let away_m = f64::from(distance(tick.p.position, lead_at));
    away_m > if ctx.strayed { ctx.rejoined_m } else { ctx.cohesion_m }
}

// --- ram ---------------------------------------------------------------------------------------------------------------

struct RamState {
    may_ram: bool,
    seed: i64,
    rng: Pcg,
    committed: bool,
    target_id_value: i64,
    rolls: i64,
    max_friends_seen: i64,
    eligible_since_s: f64,
    target: i32,
    // The target `commit` would take as of the last think (the attack's target, else the nearest hostile), for a commit
    // from outside between thinks; 0 for none.
    pick: i64,
}

impl RamState {
    const HULL_BELOW: f64 = 0.25;
    const ALLIES_LEFT_SHARE: f64 = 0.25;
    const ROLL_EVERY_S: f64 = 5.0;
    const COMMIT_CHANCE: f64 = 0.35;
    const CLOSURE_MPS: f64 = 200.0;

    fn new(seed: i64) -> Self {
        let mut s = RamState {
            may_ram: false,
            seed,
            rng: Pcg::seeded(seed),
            committed: false,
            target_id_value: 0,
            rolls: 0,
            max_friends_seen: 0,
            eligible_since_s: f64::NEG_INFINITY,
            target: -1,
            pick: 0,
        };
        s.reset();
        s
    }

    // Remembers the target a commit from outside would take now.
    fn remember_pick(&mut self, tick: &Tick, ctx: &Context) {
        let mut pick = Self::hostile(tick, ctx.current_target_id);
        if pick < 0 {
            let mut best = f64::INFINITY;
            for h in 0..tick.lists.hostiles.len() {
                if tick.lists.ranges[h] < best {
                    best = tick.lists.ranges[h];
                    pick = tick.hostile_row(h) as i32;
                }
            }
        }
        self.pick = if pick >= 0 {
            tick.rows.ids[pick as usize]
        } else {
            0
        };
    }

    fn retune(&mut self, t: &Temperament) {
        self.may_ram = t.may_ram();
        if !self.may_ram {
            self.committed = false;
        }
    }

    fn reset(&mut self) {
        self.rng = Pcg::seeded(self.seed);
        self.committed = false;
        self.target_id_value = 0;
        self.rolls = 0;
        self.max_friends_seen = 0;
        self.eligible_since_s = f64::NEG_INFINITY;
        self.target = -1;
    }

    // `BehaviourRam._hostile`: the hostile with this id, as a row, or -1.
    fn hostile(tick: &Tick, wanted: i64) -> i32 {
        if wanted == 0 {
            return -1;
        }
        for h in 0..tick.lists.hostiles.len() {
            let row = tick.hostile_row(h);
            if tick.rows.ids[row] == wanted {
                return row as i32;
            }
        }
        -1
    }

    fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        if !self.may_ram {
            return 0.0;
        }
        if self.committed {
            self.target = Self::hostile(tick, self.target_id_value);
            if self.target < 0 {
                self.committed = false;
                self.target_id_value = 0;
                self.eligible_since_s = f64::NEG_INFINITY;
                return 0.0;
            }
            return 1.0;
        }
        let mut friends: i64 = 0;
        for k in 0..tick.contacts.len() {
            let row = tick.row(k);
            if tick.rows.rigid[row] && tick.relation(row) == pilot::FRIENDLY {
                friends += 1;
            }
        }
        self.max_friends_seen = self.max_friends_seen.max(friends);
        let eligible = tick.p.hull_fraction < Self::HULL_BELOW
            && friends as f64 <= Self::ALLIES_LEFT_SHARE * self.max_friends_seen as f64
            && !tick.lists.hostiles.is_empty();
        if !eligible {
            self.eligible_since_s = f64::NEG_INFINITY;
            return 0.0;
        }
        if self.eligible_since_s == f64::NEG_INFINITY {
            self.eligible_since_s = tick.p.now_s - Self::ROLL_EVERY_S;
        }
        while tick.p.now_s - self.eligible_since_s >= Self::ROLL_EVERY_S {
            self.eligible_since_s += Self::ROLL_EVERY_S;
            self.rolls += 1;
            if f64::from(self.rng.randf()) < Self::COMMIT_CHANCE {
                self.commit(tick, ctx);
                break;
            }
        }
        if self.committed { 1.0 } else { 0.0 }
    }

    // `BehaviourRam.commit`: the attack's target, else the nearest hostile ship.
    fn commit(&mut self, tick: &Tick, ctx: &Context) -> bool {
        let mut pick = Self::hostile(tick, ctx.current_target_id);
        if pick < 0 {
            let mut best = f64::INFINITY;
            for h in 0..tick.lists.hostiles.len() {
                if tick.lists.ranges[h] < best {
                    best = tick.lists.ranges[h];
                    pick = tick.hostile_row(h) as i32;
                }
            }
        }
        if pick < 0 {
            return false;
        }
        self.committed = true;
        self.target_id_value = tick.rows.ids[pick as usize];
        self.target = pick;
        true
    }

    fn think(&mut self, tick: &Tick, ship: &Ship, cmd: &mut FlightCmd, wish: &mut Wish) {
        if self.target < 0 {
            return;
        }
        let p = &tick.p;
        let t = self.target as usize;
        let los = sub(tick.rows.positions[t], p.position);
        let los_dir = if f64::from(length(los)) > 1e-3 {
            normalized(los)
        } else {
            p.forward
        };
        let v_des = add(
            tick.rows.velocities[t],
            scale(los_dir, Self::CLOSURE_MPS as f32),
        );
        let dv = sub(v_des, p.velocity);
        cmd.rot = brain_maths::face(
            &p.basis,
            if f64::from(length(dv)) > 5.0 {
                dv
            } else {
                los_dir
            },
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, true, wish);
    }

    fn target_id(&self) -> i64 {
        if self.committed {
            self.target_id_value
        } else {
            TARGET_NONE
        }
    }

    fn describe(&self, d: &mut Describe) {
        d.state = if self.committed {
            "committed"
        } else {
            "not committed"
        }
        .to_string();
        d.names.push((
            "target",
            if self.committed {
                self.target_id_value
            } else {
                0
            },
        ));
        d.ints.push(("rolls", self.rolls));
    }
}

// --- retreat -----------------------------------------------------------------------------------------------------------

struct RetreatState {
    retreat_below: f64,
    speed_mps: f64,
    retreat_within_m: f64,
    from_id: i64,
    from_range_m: f64,
    // The civilian flight (M5-T16): whether the last think saw a threat (its alarm spreads), until when an alarm keeps it
    // running, the alarm the last score heard (a row, -1 none), and the ship it runs to and whether it shelters there.
    threatened: bool,
    panic_until_s: f64,
    alarm_row: i32,
    goal_id: i64,
    shelter: bool,
    // Whether a run to a station's far side is under way, and whether it began outside the station's cover (council
    // round 2, N1): only such a run goes on under the guns.
    station_run: bool,
    ran_from_outside: bool,
    // Fire that came close (M7-T29): the body that fired it, of any side, and until when it keeps a civilian running.
    scare_body: i64,
    scare_until_s: f64,
    // Until when a civilian keeps running from hostiles in sight after one last came near or hit it (M7-T55), so an
    // attacker swinging out for its next pass never turns it back onto its route.
    threat_until_s: f64,
    // An armed civilian (M10 Q97): how many pursuers it will take on (0: it only runs), since when a hostile has been
    // inside its flee range, and whether it has turned on them.
    fight_odds: f64,
    chased_since_s: f64,
    standing: bool,
}

impl RetreatState {
    const EXTRA_MPS: f64 = 50.0;
    const SCORE_MIN: f64 = 0.85;
    /// How long an armed civilian runs before it turns on pursuers it has not shaken (M10 Q97): it flees first.
    const FLEE_FIRST_S: f64 = 8.0;
    /// The share of its flee range a pursuer is still within when the run has not shaken it.
    const PURSUED_SHARE: f64 = 0.5;
    /// The hull it needs left to think a fight winnable.
    const FIGHT_HULL: f64 = 0.5;
    /// A hostile this many times its own size is no fight for it.
    const FIGHT_SIZE: f64 = 3.0;
    /// Below this much velocity left to change, a civilian's nose goes where it is heading rather than where it burns.
    const BURN_FACE_MPS: f64 = 5.0;

    fn new(profile: &Profile) -> Self {
        RetreatState {
            retreat_below: profile.retreat_below,
            speed_mps: profile.cruise_mps + Self::EXTRA_MPS,
            retreat_within_m: 0.0,
            from_id: 0,
            from_range_m: -1.0,
            threatened: false,
            panic_until_s: f64::NEG_INFINITY,
            alarm_row: -1,
            goal_id: 0,
            shelter: false,
            station_run: false,
            ran_from_outside: false,
            scare_body: 0,
            scare_until_s: f64::NEG_INFINITY,
            threat_until_s: f64::NEG_INFINITY,
            fight_odds: 0.0,
            chased_since_s: f64::INFINITY,
            standing: false,
        }
    }

    fn retune(&mut self, profile: &Profile) {
        self.retreat_below = profile.retreat_below;
        self.speed_mps = profile.cruise_mps + Self::EXTRA_MPS;
        self.retreat_within_m = profile.retreat_within_m;
        self.fight_odds = profile.fight_odds;
    }

    fn reset(&mut self) {
        self.threatened = false;
        self.panic_until_s = f64::NEG_INFINITY;
        self.alarm_row = -1;
        self.goal_id = 0;
        self.shelter = false;
        self.station_run = false;
        self.ran_from_outside = false;
        self.scare_body = 0;
        self.scare_until_s = f64::NEG_INFINITY;
        self.threat_until_s = f64::NEG_INFINITY;
        self.chased_since_s = f64::INFINITY;
        self.standing = false;
    }

    // Whether an armed civilian turns on its pursuers this think (M10 Q97). It flees first: only after `FLEE_FIRST_S` with
    // an armed hostile inside its flee range, and that hostile still close or hitting it, is it pursued. The fight is
    // winnable against no more of them than its odds, none far bigger than itself, with its hull mostly whole.
    fn stands(&mut self, tick: &Tick) -> bool {
        if self.fight_odds <= 0.0 || self.retreat_within_m <= 0.0 {
            return false;
        }
        let p = &tick.p;
        let own_radius = tick.rows.radii[tick.own_row];
        let mut near = 0.0;
        let mut nearest = f64::INFINITY;
        let mut outmatched = false;
        for h in 0..tick.lists.hostiles.len() {
            let d = tick.lists.ranges[h];
            let row = tick.hostile_row(h);
            if d > self.retreat_within_m || tick.rows.is_civilian(row) {
                continue;
            }
            near += 1.0;
            nearest = minf(nearest, d);
            outmatched |= tick.rows.surface(row).is_some() || tick.rows.radii[row] > Self::FIGHT_SIZE * own_radius;
        }
        if near == 0.0 {
            // Shaken off: the next chase starts with a run again.
            self.chased_since_s = f64::INFINITY;
            self.standing = false;
            return false;
        }
        self.chased_since_s = minf(self.chased_since_s, p.now_s);
        let hit = p.now_s - p.last_bolt_hit_s <= brain_maths::PROVOKED_S;
        let pursued = p.now_s - self.chased_since_s >= Self::FLEE_FIRST_S
            && (self.standing || hit || nearest <= self.retreat_within_m * Self::PURSUED_SHARE);
        let winnable = !outmatched && near <= self.fight_odds && p.hull_fraction >= Self::FIGHT_HULL;
        self.standing = pursued && winnable;
        self.standing
    }

    fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        let score = self.score_now(tick, ctx);
        // A retreat that scores nothing ends, and its shelter with it.
        if score <= 0.0 {
            self.shelter = false;
            self.station_run = false;
            self.ran_from_outside = false;
        }
        score
    }

    fn score_now(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        if !may_retreat(ctx) {
            return 0.0;
        }
        let civilian = tick.own_civilian();
        // A civilian runs on its people's alarm too (Q25), with no threat of its own in sight, and from whoever's fire
        // came close, hostile or not (M7-T29); and keeps running while its attackers are in sight (M7-T55).
        let panicked = civilian && (self.panicked(tick) | self.attacked(tick));
        let stands = civilian && self.stands(tick);
        let scared = civilian && self.scared_by(tick) >= 0;
        // Under the guns of a station that shelters it a civilian keeps its course against raiders (M7-T55): a docking lane
        // is no place to turn. A friend's fire close by still frightens it: the guns do not answer that. One that began its
        // run to the station's far side outside the cover keeps running: its way round the hull passes under the guns.
        if civilian && !self.ran_from_outside && civilian::under_cover(&tick.civilian_view(0.0, self.speed_mps, 0.0)) {
            return if scared { Self::SCORE_MIN } else { 0.0 };
        }
        let panicked = panicked || scared;
        if tick.lists.hostiles.is_empty() {
            return if panicked { Self::SCORE_MIN } else { 0.0 };
        }
        let hull = tick.p.hull_fraction;
        let mut low = 0.0;
        if self.retreat_below > 0.0 && hull < self.retreat_below {
            low = Self::SCORE_MIN + (1.0 - Self::SCORE_MIN) * (1.0 - hull / self.retreat_below);
        }
        if stands {
            return low;
        }
        if self.retreat_within_m > 0.0 && low < Self::SCORE_MIN {
            for &d in &tick.lists.ranges {
                if d <= self.retreat_within_m {
                    return Self::SCORE_MIN;
                }
            }
        }
        if panicked && low < Self::SCORE_MIN {
            return Self::SCORE_MIN;
        }
        low
    }

    // Whether a civilian is still running from an attack (M7-T55): a hostile within its flee range, or a hit, holds it
    // `PANIC_HOLD_S` on, as long as a hostile stays in sight.
    fn attacked(&mut self, tick: &Tick) -> bool {
        let p = &tick.p;
        let mut until = p.last_bolt_hit_s + civilian::PANIC_HOLD_S;
        if self.retreat_within_m > 0.0 && tick.lists.ranges.iter().any(|&d| d <= self.retreat_within_m) {
            until = maxf(until, p.now_s + civilian::PANIC_HOLD_S);
        }
        self.threat_until_s = maxf(self.threat_until_s, until);
        !tick.lists.hostiles.is_empty() && p.now_s < self.threat_until_s
    }

    // A civilian's burn toward `v_des` (M7-T55): its nose on the change of velocity, so the main engine does what a
    // freighter's weak thrusters cannot, every thruster helping while it turns.
    fn burn(cmd: &mut FlightCmd, p: &Percept, ship: &Ship, v_des: Vector3, fallback: Vector3, wish: &mut Wish) {
        let dv = sub(v_des, p.velocity);
        let nose = if f64::from(length(dv)) > Self::BURN_FACE_MPS {
            dv
        } else if f64::from(length(v_des)) > 1.0 {
            v_des
        } else {
            fallback
        };
        cmd.rot = brain_maths::face(&p.basis, nose, ship.capability.rate_max, brain_maths::K_FACE);
        seek_velocity(cmd, p, &ship.capability, v_des, true, wish);
    }

    // Notes fire that came close from `body` at `now_s`: the civilian runs from it for `PANIC_HOLD_S`.
    fn scare(&mut self, body: i64, now_s: f64) {
        self.scare_body = body;
        self.scare_until_s = now_s + civilian::PANIC_HOLD_S;
    }

    // The row of the ship whose close fire still frightens this civilian, when it is among the contacts; else -1.
    fn scared_by(&self, tick: &Tick) -> i32 {
        if self.scare_body == 0 || tick.p.now_s >= self.scare_until_s {
            return -1;
        }
        tick.contacts
            .iter()
            .copied()
            .find(|&r| tick.rows.body_ids[r as usize] == self.scare_body)
            .unwrap_or(-1)
    }

    // Whether an alarm keeps this civilian running: one heard now (it holds `PANIC_HOLD_S` on), or one heard lately.
    fn panicked(&mut self, tick: &Tick) -> bool {
        self.alarm_row = civilian::nearest_alarm(&tick.civilian_view(0.0, self.speed_mps, 0.0), tick.alarmed);
        if self.alarm_row >= 0 {
            self.panic_until_s = tick.p.now_s + civilian::PANIC_HOLD_S;
        }
        tick.p.now_s < self.panic_until_s
    }

    fn think(&mut self, tick: &Tick, ship: &Ship, cmd: &mut FlightCmd, wish: &mut Wish) {
        let p = &tick.p;
        let mut away = Vector3::ZERO;
        let mut threat: i32 = -1;
        self.from_id = 0;
        self.from_range_m = f64::INFINITY;
        self.goal_id = 0;
        self.shelter = false;
        for h in 0..tick.lists.hostiles.len() {
            let row = tick.hostile_row(h);
            let off = sub(p.position, tick.rows.positions[row]);
            let d = maxf(f64::from(length(off)), 1.0);
            away = add(away, div_s(off, (d * d) as f32));
            if d < self.from_range_m {
                self.from_range_m = d;
                self.from_id = tick.rows.ids[row];
                threat = row as i32;
            }
        }
        // No hostile in sight, but someone's fire came close: that ship is the threat (M7-T29).
        if threat < 0 && tick.own_civilian() {
            threat = self.scared_by(tick);
            if let Ok(t) = usize::try_from(threat) {
                let off = sub(p.position, tick.rows.positions[t]);
                self.from_range_m = maxf(f64::from(length(off)), 1.0);
                self.from_id = tick.rows.ids[t];
                away = off;
            }
        }
        self.threatened = threat >= 0;
        if f64::from(length_squared(away)) < 1e-18 {
            away = p.forward;
        }
        let dir = normalized(away);
        // A civilian runs to its people (Q24, Q25); every other ship, and a civilian with nobody to run to, straight away.
        let brake = ship.capability.a_retro;
        let flight = if !tick.own_civilian() {
            None
        } else if let Ok(t) = usize::try_from(threat) {
            let mut view = tick.civilian_view(ship.radius, self.speed_mps, brake);
            view.shun = threat; // never to the ship it runs from, were it of its own people
            civilian::flee_from(&view, dir, tick.rows.positions[t])
        } else {
            Some(civilian::flee_alarm(
                &tick.civilian_view(ship.radius, self.speed_mps, brake),
                self.alarm_row,
            ))
        };
        let station_run = flight
            .as_ref()
            .is_some_and(|f| f.shelter && usize::try_from(f.goal).is_ok_and(|g| tick.rows.surface(g).is_some()));
        if station_run && !self.station_run {
            self.ran_from_outside = !civilian::under_cover(&tick.civilian_view(0.0, self.speed_mps, 0.0));
        } else if !station_run {
            self.ran_from_outside = false;
        }
        self.station_run = station_run;
        let Some(flight) = flight else {
            if tick.own_civilian() {
                Self::burn(cmd, p, ship, scale(dir, self.speed_mps as f32), dir, wish);
                return;
            }
            cmd.rot =
                brain_maths::face(&p.basis, dir, ship.capability.rate_max, brain_maths::K_FACE);
            seek_velocity(
                cmd,
                p,
                &ship.capability,
                scale(dir, self.speed_mps as f32),
                false,
                wish,
            );
            return;
        };
        let mut velocity = flight.velocity;
        if let Ok(g) = usize::try_from(flight.goal) {
            self.goal_id = tick.rows.ids[g];
            self.shelter = flight.shelter;
            // A station's far side is reached round its hull, never through it.
            if tick.rows.surface(g).is_some()
                && let Some(round) = detour(tick, ship, flight.point, self.speed_mps)
            {
                velocity = round;
            }
        }
        Self::burn(cmd, p, ship, velocity, dir, wish);
    }

    fn describe(&self, d: &mut Describe) {
        d.state = if self.shelter {
            "shelter".to_string()
        } else if self.goal_id != 0 {
            "to_kin".to_string()
        } else {
            "extend".to_string()
        };
        d.names.push(("from", self.from_id));
        if self.goal_id != 0 {
            d.names.push(("goal", self.goal_id));
        }
        d.numbers.push((
            "range_m",
            if self.from_range_m < f64::INFINITY && self.from_range_m >= 0.0 {
                snappedf(self.from_range_m, 1.0)
            } else {
                -1.0
            },
        ));
    }
}

// --- evade -------------------------------------------------------------------------------------------------------------

struct EvadeState {
    seed: i64,
    rng: Pcg,
    side: Vector3,
    jink_left_s: f64,
    jinks: i64,
    threat: i32,
    threat_id: i64,
    reason: u8,
    base_velocity: Vector3,
    fresh: bool,
    // Past the leash (`Context.leash_m`): the evasion is carrying the ship back toward its lead.
    leashed: bool,
    lock_until_jinks: i64,
    jink_scale: f64,
    spread_deg: f64,
    reaction_s: f64,
    awareness: f64,
    threat_since_s: f64,
    cos_cone: f64,
}

impl EvadeState {
    const RANGE_M: f64 = 1200.0;
    const NOSE_CONE_DEG: f64 = 15.0;
    const HIT_MEMORY_S: f64 = 2.0;
    const TAIL_SCORE_MIN: f64 = 0.75;
    const INCOMING_SCORE: f64 = 0.6;
    const HIT_SCORE: f64 = 0.5;
    const JINK_MIN_S: f32 = 2.0;
    const JINK_MAX_S: f32 = 4.0;
    const JINK_SPEED_MPS: f32 = 100.0;
    const REVERSAL_SPREAD_DEG: f64 = 45.0;
    const LEASH_CLOSE_MPS: f32 = 150.0;
    const LEASH_BACK: f64 = 0.5;
    const REASON_NAMES: [&'static str; 4] = ["", "tail", "fire", "hit"];

    fn new(seed: i64) -> Self {
        let mut s = EvadeState {
            seed,
            rng: Pcg::seeded(seed),
            side: Vector3::ZERO,
            jink_left_s: 0.0,
            jinks: 0,
            threat: -1,
            threat_id: 0,
            reason: 0,
            base_velocity: Vector3::ZERO,
            fresh: true,
            leashed: false,
            lock_until_jinks: 0,
            jink_scale: 1.0,
            spread_deg: Self::REVERSAL_SPREAD_DEG,
            reaction_s: 0.0,
            awareness: 1.0,
            threat_since_s: f64::NEG_INFINITY,
            cos_cone: libm::cos(deg_to_rad(Self::NOSE_CONE_DEG)),
        };
        s.reset();
        s
    }

    fn reset(&mut self) {
        self.rng = Pcg::seeded(self.seed);
        self.side = Vector3::ZERO;
        self.jink_left_s = 0.0;
        self.jinks = 0;
        self.threat = -1;
        self.threat_id = 0;
        self.reason = 0;
        self.fresh = true;
        self.leashed = false;
        self.lock_until_jinks = 0;
        self.threat_since_s = f64::NEG_INFINITY;
    }

    fn retune(&mut self, t: &Temperament) {
        self.jink_scale = t.jink_factor();
        self.spread_deg = t.reversal_spread_deg();
        self.reaction_s = t.reaction_s();
        self.awareness = t.awareness();
    }

    fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        let p = &tick.p;
        self.threat = -1;
        self.threat_id = 0;
        self.reason = 0;
        let mut best = 0.0;
        for h in 0..tick.lists.hostiles.len() {
            let d = tick.lists.ranges[h];
            if d > Self::RANGE_M || d < 1e-3 {
                continue;
            }
            let off = neg(tick.lists.offsets[h]);
            if dot(p.forward, off) <= 0.0 {
                continue;
            }
            let row = tick.hostile_row(h);
            if f64::from(dot(tick.forward_of(row), div_s(off, d as f32))) < self.cos_cone {
                continue;
            }
            let s = Self::TAIL_SCORE_MIN + (1.0 - Self::TAIL_SCORE_MIN) * (1.0 - d / Self::RANGE_M);
            if s > best {
                best = s;
                self.threat = row as i32;
                self.reason = 1;
            }
        }
        if best < Self::INCOMING_SCORE && p.incoming_fire > 0 {
            best = Self::INCOMING_SCORE;
            self.reason = 2;
        }
        if best > 0.0 {
            if self.threat_since_s == f64::NEG_INFINITY {
                self.threat_since_s = p.now_s;
            }
            if p.now_s - self.threat_since_s < self.reaction_s - 1e-6 {
                best = 0.0;
                self.threat = -1;
                self.reason = 0;
            }
        } else {
            self.threat_since_s = f64::NEG_INFINITY;
        }
        if best < Self::HIT_SCORE && p.now_s - p.last_hit_s < Self::HIT_MEMORY_S {
            best = Self::HIT_SCORE;
            self.reason = 3;
        }
        if best > 0.0 && self.threat < 0 {
            self.threat = Self::likely_shooter(tick);
        }
        if self.threat >= 0 {
            self.threat_id = tick.rows.ids[self.threat as usize];
        }
        if best > 0.0
            && self.reason != 3
            && self.threat >= 0
            && self.threat_id != ctx.attack_target_id
        {
            best = clampf(best * self.awareness, 0.0, 1.0);
        }
        best
    }

    fn enter(&mut self) {
        self.fresh = true;
        self.leashed = false;
        self.lock_until_jinks = 0;
    }

    fn on_hit(&mut self) {
        self.lock_until_jinks = if self.fresh { 2 } else { self.jinks + 2 };
    }

    fn locked(&self) -> bool {
        self.jinks < self.lock_until_jinks
    }

    fn think(&mut self, tick: &Tick, ship: &Ship, dt: f64, cmd: &mut FlightCmd, wish: &mut Wish) {
        let p = &tick.p;
        let mut line_of_fire = p.forward;
        if self.threat >= 0 {
            let at = tick.rows.positions[self.threat as usize];
            if f64::from(dist_sq(at, p.position)) > 1e-6 {
                line_of_fire = normalized(sub(p.position, at));
            }
        }
        if self.fresh {
            self.fresh = false;
            self.base_velocity = p.velocity;
            self.jinks = 0;
            self.new_jink(line_of_fire);
        } else {
            self.jink_left_s -= dt;
            if self.jink_left_s <= 0.0 {
                self.new_jink(line_of_fire);
            }
        }
        self.keep_to_leash(tick);
        let across = self.across(line_of_fire);
        let mut v_des = add(self.base_velocity, scale(across, Self::JINK_SPEED_MPS));
        if tick.ctx_leash_m > 0.0 {
            // On a leash it jinks among its wing, or comes back into it: it keeps off its wingmates as a ship rejoining
            // its slot does (M7-T76). M8-T13's seeded fight lost two to a jink across the formation without this.
            v_des = FormationState::kept_apart(tick, ship, v_des);
        }
        let dv = sub(v_des, p.velocity);
        cmd.rot = brain_maths::face(
            &p.basis,
            if f64::from(length(dv)) > 1.0 {
                dv
            } else {
                across
            },
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
    }

    // `BehaviourEvade._keep_to_leash`: a wingman on a leash does not let a chaser drag it off. Past the leash the jinks
    // ride on a course back toward its lead (its row, else where the wing's link puts it); back, it stays with the lead.
    fn keep_to_leash(&mut self, tick: &Tick) {
        if tick.ctx_leash_m <= 0.0 {
            return;
        }
        let p = &tick.p;
        let (lead_at, lead_velocity) = if tick.d.leader >= 0 {
            let l = tick.d.leader as usize;
            (tick.rows.positions[l], tick.rows.velocities[l])
        } else if let Some(link) = tick.ctx_link {
            (p.local_of(link), tick.ctx_link_velocity)
        } else {
            self.leashed = false;
            return;
        };
        let to_lead = sub(lead_at, p.position);
        let away_m = length(to_lead);
        let was = self.leashed;
        let limit = if was { Self::LEASH_BACK * tick.ctx_leash_m } else { tick.ctx_leash_m };
        self.leashed = f64::from(away_m) > limit;
        if self.leashed {
            self.base_velocity = add(lead_velocity, scale(div_s(to_lead, away_m), Self::LEASH_CLOSE_MPS));
        } else if was {
            self.base_velocity = lead_velocity;
        }
    }

    // `BehaviourEvade._likely_shooter`: the nearest hostile aiming at us, else the one pointing closest.
    fn likely_shooter(tick: &Tick) -> i32 {
        let mut aiming: i32 = -1;
        let mut aiming_d2 = f64::INFINITY;
        let mut closest: i32 = -1;
        let mut closest_dot = f64::NEG_INFINITY;
        for h in 0..tick.lists.hostiles.len() {
            let row = tick.hostile_row(h);
            let off = sub(tick.p.position, tick.rows.positions[row]);
            let d2 = f64::from(length_squared(off));
            if d2 < 1e-6 {
                continue;
            }
            let d = f64::from(dot(tick.forward_of(row), div_s(off, d2.sqrt() as f32)));
            if d >= libm::cos(deg_to_rad(Self::NOSE_CONE_DEG)) && d2 < aiming_d2 {
                aiming_d2 = d2;
                aiming = row as i32;
            }
            if d > closest_dot {
                closest_dot = d;
                closest = row as i32;
            }
        }
        if aiming >= 0 { aiming } else { closest }
    }

    fn new_jink(&mut self, line_of_fire: Vector3) {
        if self.jinks == 0 {
            let angle = self.rng.randf_range(0.0, std::f32::consts::TAU);
            self.side = rotated(Self::perpendicular(line_of_fire), line_of_fire, angle);
        } else {
            let spread = self.spread_deg as f32;
            let angle = deg_to_rad(f64::from(self.rng.randf_range(-spread, spread)));
            self.side = rotated(neg(self.across(line_of_fire)), line_of_fire, angle as f32);
        }
        self.jink_left_s =
            f64::from(self.rng.randf_range(Self::JINK_MIN_S, Self::JINK_MAX_S)) * self.jink_scale;
        self.jinks += 1;
    }

    fn across(&self, line_of_fire: Vector3) -> Vector3 {
        let s = sub(self.side, scale(line_of_fire, dot(self.side, line_of_fire)));
        if f64::from(length_squared(s)) < 0.01 {
            return Self::perpendicular(line_of_fire);
        }
        normalized(s)
    }

    fn perpendicular(v: Vector3) -> Vector3 {
        let helper = if f64::from(dot(v, UP)).abs() < 0.95 {
            UP
        } else {
            RIGHT
        };
        normalized(cross(v, helper))
    }

    fn describe(&self, d: &mut Describe) {
        d.state = format!(
            "jink {} ({})",
            self.jinks,
            Self::REASON_NAMES[usize::from(self.reason)]
        );
        d.names.push(("threat", self.threat_id));
        d.numbers
            .push(("jink_left_s", snappedf(self.jink_left_s, 0.1)));
    }
}

// --- attack ------------------------------------------------------------------------------------------------------------

const ATTACK_W_NEAR: f64 = 0.4;
const ATTACK_W_CLOSING: f64 = 0.2;
const ATTACK_W_ATTACKING_FRIEND: f64 = 0.3;
const ATTACK_W_DAMAGED: f64 = 0.1;
const ATTACK_KEEP_BONUS: f64 = 0.1;
/// At a hostile big hull, whoever fired at the ship last outranks every other target (M7-T10, the maintainer's raid rule).
const ATTACK_W_ANSWER: f64 = 1.0;
/// In a flight (M8-T19) whoever attacks a flight-mate outranks every other target, and a wingman otherwise goes for its
/// lead's target, so the three fight one enemy together.
const ATTACK_W_COVER: f64 = 1.0;
const ATTACK_W_GROUP: f64 = 0.5;
const ATTACK_CLOSING_FULL_MPS: f64 = 200.0;
const ATTACK_SCORE_BASE: f64 = 0.3;
const ATTACK_SCORE_SPAN: f64 = 0.5;
const ATTACK_INV_SENSOR_RANGE: f64 = 1.0 / SENSOR_RANGE_M;
const ATTACK_OBJECTIVE_VALUE: f64 = 1.0;
const ATTACK_TRANSIT_MAX_MPS: f64 = 1000.0;
const ATTACK_TRANSIT_BRAKE_FRACTION: f64 = 0.5;

struct AttackState {
    seed: i64,
    aim_error_rad: f64,
    target: i32,
    target_id: i64,
    target_is_objective: bool,
    engaged_id: i64,
    // The weapon mount a run on a big hull aims at (its slot), kept while it works; -1 for none (M7-T10).
    aim_slot: i64,
    // Where this think's run is headed (the target, or the point of a big hull it aims at); none without a target.
    goal: Option<Vector3>,
    time_s: f64,
    transit: bool,
    passive: bool,
    uses_slash: bool,
    slash_chance: f64,
    close_pass_chance: f64,
    run_rng: Pcg,
    last_brain_state: u8,
    last_slash_state: u8,
    wander: [f64; 8],
    brain: AttackBrainState,
    slash: SlashState,
    // The runs on a capital ship (M10-T16), when that is the target.
    run: CapitalRun,
    on_capital: bool,
}

impl AttackState {
    fn new(profile: &Profile, seed: i64) -> Self {
        let mut s = AttackState {
            seed,
            aim_error_rad: deg_to_rad(profile.aim_error_deg),
            target: -1,
            target_id: 0,
            target_is_objective: false,
            engaged_id: 0,
            aim_slot: -1,
            goal: None,
            time_s: 0.0,
            transit: false,
            passive: false,
            uses_slash: false,
            slash_chance: 0.0,
            close_pass_chance: 0.0,
            run_rng: Pcg::seeded(0),
            last_brain_state: 0,
            last_slash_state: 0,
            wander: [0.0; 8],
            brain: AttackBrainState::new(profile.tactics, hash_seed(seed, "attack brain")),
            slash: SlashState::new(profile.tactics),
            run: CapitalRun::new(seed),
            on_capital: false,
        };
        s.reset();
        s
    }

    fn retune(&mut self, profile: &Profile, t: &Temperament) {
        self.brain.tactics = profile.tactics;
        self.aim_error_rad = deg_to_rad(profile.aim_error_deg);
        self.passive = t.never_starts();
        self.slash.tactics = profile.tactics;
        self.slash_chance = if profile.slashing {
            t.slash_chance()
        } else {
            0.0
        };
        self.close_pass_chance = t.close_pass_chance();
        self.roll_run();
    }

    fn reset(&mut self) {
        self.brain.reset();
        self.slash.reset();
        self.run_rng = Pcg::seeded(hash_seed(self.seed, "runs"));
        self.roll_run();
        self.target = -1;
        self.target_id = 0;
        self.target_is_objective = false;
        self.engaged_id = 0;
        self.aim_slot = -1;
        self.time_s = 0.0;
        self.transit = false;
        self.run.restart(0);
        self.on_capital = false;
        let mut rng = Pcg::seeded(hash_seed(self.seed, "aim"));
        for axis in 0..2 {
            let k = axis * 4;
            self.wander[k] = f64::from(rng.randf_range(0.05, 0.15));
            self.wander[k + 1] = f64::from(rng.randf_range(0.15, 0.35));
            self.wander[k + 2] = f64::from(rng.randf_range(0.0, std::f32::consts::TAU));
            self.wander[k + 3] = f64::from(rng.randf_range(0.0, std::f32::consts::TAU));
        }
    }

    fn roll_run(&mut self) {
        self.uses_slash =
            self.slash_chance > 0.0 && f64::from(self.run_rng.randf()) < self.slash_chance;
        self.slash.pass_offset_m = if f64::from(self.run_rng.randf()) < self.close_pass_chance {
            SlashState::CLOSE_PASS_OFFSET_M
        } else {
            SlashState::PASS_OFFSET_M
        };
    }

    fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        let p = &tick.p;
        let keep_id = if self.target_id != 0 {
            self.target_id
        } else {
            self.engaged_id
        };
        self.target = -1;
        self.target_id = 0;
        self.target_is_objective = false;
        let mut best = f64::NEG_INFINITY;
        let mut at_will = ctx.order == ORDER_ENGAGE_AT_WILL && !tick.d.guarding && !ctx.strayed;
        let mut provoker: i64 = 0;
        let lead_target: i64 = if ctx.cover && ctx.cohesion_m > 0.0 && tick.d.leader >= 0 {
            tick.rows.target_ids[tick.d.leader as usize]
        } else {
            0
        };
        if self.passive {
            at_will = false;
            if p.last_attacker_id != 0 && p.now_s - p.last_hit_s <= brain_maths::PROVOKED_S {
                provoker = p.last_attacker_id;
            }
        }
        // A raid at a station answers whoever is firing at it first, the station's fighters or the station itself.
        let answer: i64 = if p.last_attacker_id != 0
            && p.now_s - p.last_hit_s <= KEEP_ATTACKER_S
            && tick.at_hostile_hull()
        {
            p.last_attacker_id
        } else {
            0
        };
        for h in 0..tick.lists.hostiles.len() {
            let row = tick.hostile_row(h);
            let id = tick.rows.ids[row];
            if self.passive && id != provoker {
                continue;
            }
            if !at_will && !may_attack(tick, ctx, h) {
                continue;
            }
            if tick.raider_shuns(row) {
                continue;
            }
            let los = tick.lists.offsets[h];
            // A big civilian hull is as near as its skin (M5-T16): a raider picks a freighter by how close it really is.
            let d = if tick.rows.is_civilian(row) {
                maxf(tick.lists.ranges[h] - tick.rows.radii[row], 1e-3)
            } else if tick.rows.surface(row).is_some() {
                maxf(tick.lists.ranges[h] - tick.big_hull_depth(row, p.position), 1e-3)
            } else {
                tick.lists.ranges[h]
            };
            let mut value = ATTACK_W_NEAR * clampf(1.0 - d * ATTACK_INV_SENSOR_RANGE, 0.0, 1.0);
            if d > 1e-3 {
                let closing = f64::from(dot(sub(p.velocity, tick.rows.velocities[row]), los));
                value +=
                    ATTACK_W_CLOSING * clampf(closing / (d * ATTACK_CLOSING_FULL_MPS), 0.0, 1.0);
            }
            if tick.lists.friendly_ids.contains(&tick.rows.target_ids[row]) {
                value += ATTACK_W_ATTACKING_FRIEND;
            }
            let hull = tick.rows.hull_fraction[row];
            if hull >= 0.0 {
                value += ATTACK_W_DAMAGED * (1.0 - hull);
            }
            if id == keep_id {
                value += ATTACK_KEEP_BONUS;
            }
            if id == answer {
                value += ATTACK_W_ANSWER;
            }
            if ctx.cover {
                if ctx.wing_ids.contains(&tick.rows.target_ids[row]) {
                    value += ATTACK_W_COVER;
                }
                if lead_target > 0 && id == lead_target {
                    value += ATTACK_W_GROUP;
                }
            }
            if value > best {
                best = value;
                self.target = row as i32;
                self.target_id = id;
            }
        }
        // The station's guns hit it last: the station is the answer (its mounts are aimed at in `think`).
        if answer != 0
            && at_will
            && let Ok(j) = usize::try_from(tick.rows.row_of_id(answer))
            && tick.rows.surface(j).is_some()
            && tick.relation(j) == pilot::HOSTILE
            && !tick.raider_shuns(j)
            && tick.contacts.contains(&(j as i32))
        {
            let range = f64::from(distance(tick.rows.positions[j], p.position));
            let d = maxf(range - tick.big_hull_depth(j, p.position), 1e-3);
            let value = ATTACK_W_ANSWER
                + ATTACK_W_NEAR * clampf(1.0 - d * ATTACK_INV_SENSOR_RANGE, 0.0, 1.0)
                + if answer == keep_id { ATTACK_KEEP_BONUS } else { 0.0 };
            if value > best {
                best = value;
                self.target = j as i32;
                self.target_id = answer;
            }
        }
        if self.target < 0 {
            if tick.d.objective >= 0 && !stands_down(ctx.order) && !ctx.strayed && !self.passive {
                self.target = tick.d.objective;
                self.target_id = tick.rows.ids[tick.d.objective as usize];
                self.target_is_objective = true;
                return clampf(
                    ATTACK_SCORE_BASE + ATTACK_SCORE_SPAN * ATTACK_OBJECTIVE_VALUE,
                    0.0,
                    1.0,
                );
            }
            return 0.0;
        }
        // The same body as the objective is the objective's contact too (the GDScript compares the one object).
        self.target_is_objective = self.target == tick.d.objective;
        clampf(ATTACK_SCORE_BASE + ATTACK_SCORE_SPAN * best, 0.0, 1.0)
    }

    fn enter(&mut self) {
        self.engaged_id = 0;
    }

    // Returns whether the trigger is held.
    fn think(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        self.transit = false;
        self.goal = None;
        self.on_capital = false;
        if self.target < 0 {
            self.brain.firing = false;
            return false;
        }
        // A big hull is flown at until its skin, not its centre 4 km inside it, is in sensor range (M7-T10).
        let on_hull = tick.rows.surface(self.target as usize).is_some();
        let far_m = if on_hull {
            tick.d.objective_range_m - tick.big_hull_depth(self.target as usize, tick.p.position)
        } else {
            tick.d.objective_range_m
        };
        if self.target_is_objective && far_m > SENSOR_RANGE_M {
            self.transit_to(tick, ship, tick.d.objective_range_m, cmd, wish);
            return false;
        }
        if self.target_id != self.engaged_id {
            self.engaged_id = self.target_id;
            self.aim_slot = -1;
            self.roll_run();
            self.slash.restart();
            self.brain.restart();
        } else if self.uses_slash
            && self.slash.state == SlashState::PASS
            && self.last_slash_state != SlashState::PASS
        {
            self.roll_run();
            if !self.uses_slash {
                self.brain.restart();
            }
        } else if !self.uses_slash
            && self.brain.state == AttackBrainState::APPROACH
            && self.last_brain_state == AttackBrainState::EXTEND
        {
            self.roll_run();
            if self.uses_slash {
                self.slash.restart();
            }
        }
        self.last_slash_state = self.slash.state;
        self.last_brain_state = self.brain.state;
        self.time_s += dt;
        let aim = self.aim_offset_at(self.time_s);
        self.brain.aim_offset_rad = aim;
        self.slash.aim_offset_rad = aim;
        let t = self.target as usize;
        // A capital ship is taken by attack runs on its subsystems, set up where its arcs cover least (M10-T16, D12.10).
        if on_hull
            && tick.rows.kinds[t] == KIND_CAPITAL
            && let Some(spec) = tick.capital_spec(tick.rows.body_ids[t])
        {
            self.uses_slash = false;
            self.on_capital = true;
            let runs = tick.runs;
            let firing = self.run.engage(
                tick,
                ship,
                &mut self.brain,
                spec,
                t,
                self.target_id,
                &runs,
                tick.ctx_capital_abort,
                dt,
                cmd,
                wish,
            );
            self.brain.firing = firing;
            self.goal = Some(self.run.goal);
            return firing;
        }
        // A run on a big hull goes for one of its weapon mounts, else its nearest skin: a point, flown as a gun run
        // (a slashing pass would carry on through the hull).
        let (target_position, target_velocity, surface_m) = if on_hull {
            let at = self.hull_aim(tick, t);
            self.uses_slash = false;
            (at.0, tick.velocity_at(at.1, at.0), 0.0)
        } else {
            (
                tick.rows.positions[t],
                tick.rows.velocities[t],
                tick.surface_of(self.target_id),
            )
        };
        self.goal = Some(target_position);
        if self.uses_slash {
            self.slash.engage(
                tick,
                ship,
                self.target_id,
                target_position,
                target_velocity,
                surface_m,
                dt,
                cmd,
                wish,
            )
        } else {
            self.brain.engage(
                tick,
                ship,
                self.target_id,
                target_position,
                target_velocity,
                surface_m,
                dt,
                cmd,
                wish,
            )
        }
    }

    fn target_id(&self) -> i64 {
        if self.target >= 0 {
            self.target_id
        } else {
            TARGET_NONE
        }
    }

    // Where a run on big hull `t` aims (M7-T10) and the row that point rides on: the mount it aimed at last while that
    // still works, else the nearest working mount on a hostile hull (the weapon systems first), else the hull's nearest
    // skin. Equal distances go to the lower slot.
    fn hull_aim(&mut self, tick: &Tick, t: usize) -> (Vector3, usize) {
        let from = tick.p.position;
        let mut best: Option<(f32, Vector3, usize, u32)> = None;
        for sp in tick.points {
            let j = sp.row as usize;
            if j >= tick.rows.ids.len() || tick.relation(j) != pilot::HOSTILE {
                continue;
            }
            let at = add(xform(&tick.rows.bases[j], sp.local), tick.rows.positions[j]);
            if i64::from(sp.slot) == self.aim_slot {
                return (at, j);
            }
            let d = dist_sq(at, from);
            if best.is_none_or(|(b, _, _, _)| d < b) {
                best = Some((d, at, j, sp.slot));
            }
        }
        if let Some((_, at, j, slot)) = best {
            self.aim_slot = i64::from(slot);
            return (at, j);
        }
        self.aim_slot = -1;
        match surface::nearest_of_row(tick.rows, t, from) {
            Some((at, _)) => (at, t),
            None => (tick.rows.positions[t], t),
        }
    }

    // `BehaviourAttack._transit_to`: closes on a far objective as fast as the ship can still stop by the near scan's edge.
    fn transit_to(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        range_m: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) {
        self.transit = true;
        self.engaged_id = 0;
        self.brain.firing = false;
        let p = &tick.p;
        let t = self.target as usize;
        let los_dir = div_s(sub(tick.rows.positions[t], p.position), range_m as f32);
        let brake = ATTACK_TRANSIT_BRAKE_FRACTION * ship.capability.a_main;
        let arrive = (2.0 * brake * maxf(range_m - SENSOR_RANGE_M, 0.0)).sqrt();
        let v_des = add(
            tick.rows.velocities[t],
            scale(
                los_dir,
                clampf(
                    arrive,
                    self.brain.tactics.closing_far_mps,
                    ATTACK_TRANSIT_MAX_MPS,
                ) as f32,
            ),
        );
        let dv = sub(v_des, p.velocity);
        cmd.rot = brain_maths::face(
            &p.basis,
            if f64::from(length(dv)) > 1.0 {
                normalized(dv)
            } else {
                los_dir
            },
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
    }

    // `BehaviourAttack.aim_offset_at`: the slowly wandering lead offset, radians right and up, as a Vector2.
    fn aim_offset_at(&self, t_s: f64) -> (f32, f32) {
        if self.aim_error_rad <= 0.0 {
            return (0.0, 0.0);
        }
        let mut out = [0.0f32; 2];
        for (axis, slot) in out.iter_mut().enumerate() {
            let k = axis * 4;
            let w = &self.wander;
            *slot = (self.aim_error_rad
                * (0.6 * libm::sin(TAU * w[k] * t_s + w[k + 2])
                    + 0.4 * libm::sin(TAU * w[k + 1] * t_s + w[k + 3]))) as f32;
        }
        (out[0], out[1])
    }

    fn describe(&self, d: &mut Describe) {
        if self.target < 0 && self.target_id == 0 {
            d.state = "no target".to_string();
            return;
        }
        d.names.push(("target", self.target_id));
        if self.aim_slot >= 0 {
            d.numbers.push(("aim_mount", self.aim_slot as f64));
        }
        if self.transit {
            d.state = "transit".to_string();
            d.flags.push(("firing", false));
            return;
        }
        if self.on_capital {
            d.state = format!("capital {}", self.run.leg_name());
            d.numbers.push(("range_m", snappedf(self.run.last_range_m, 1.0)));
            d.numbers.push(("runs", self.run.runs as f64));
            d.flags.push(("firing", self.run.firing));
            return;
        }
        let (state, range_m, firing) = if self.uses_slash {
            (
                SlashState::STATE_NAMES[usize::from(self.slash.state)],
                self.slash.last_range_m,
                self.slash.firing,
            )
        } else {
            (
                AttackBrainState::STATE_NAMES[usize::from(self.brain.state)],
                self.brain.last_range_m,
                self.brain.firing,
            )
        };
        d.state = state.to_string();
        d.numbers.push((
            "range_m",
            if range_m < f64::INFINITY {
                snappedf(range_m, 1.0)
            } else {
                -1.0
            },
        ));
        d.flags.push(("firing", firing));
    }
}

// The lead turned by the aim error (`AttackBrain._offset`, `AttackSlash._offset`).
fn aim_offset(lead_dir: Vector3, aim: (f32, f32)) -> Vector3 {
    let helper = if f64::from(dot(lead_dir, UP)).abs() < 0.95 {
        UP
    } else {
        RIGHT
    };
    let right = normalized(cross(lead_dir, helper));
    let up = cross(right, lead_dir);
    normalized(add(
        add(lead_dir, scale(right, libm::tan(f64::from(aim.0)) as f32)),
        scale(up, libm::tan(f64::from(aim.1)) as f32),
    ))
}

// `FireLane.clear_seen` along the nose.
fn lane_clear(tick: &Tick, range_m: f64, target_id: i64) -> bool {
    pilot::fire_lane(
        tick.rows,
        tick.relations,
        tick.rows.faction_ix[tick.own_row],
        tick.contacts,
        tick.p.position,
        tick.p.forward,
        range_m,
        target_id,
        tick.p.friendly_fire,
    )
}

struct AttackBrainState {
    tactics: Tactics,
    state: u8,
    state_time_s: f64,
    on_target_s: f64,
    firing: bool,
    lead_error_deg: f64,
    aim_offset_rad: (f32, f32),
    seed: i64,
    side: f64,
    rng: Pcg,
    last_range_m: f64,
}

impl AttackBrainState {
    const APPROACH: u8 = 0;
    const BREAK: u8 = 1;
    const EXTEND: u8 = 2;
    const STATE_NAMES: [&'static str; 3] = ["approach", "break", "extend"];

    fn new(tactics: Tactics, seed: i64) -> Self {
        let mut s = AttackBrainState {
            tactics,
            state: Self::APPROACH,
            state_time_s: 0.0,
            on_target_s: 0.0,
            firing: false,
            lead_error_deg: 0.0,
            aim_offset_rad: (0.0, 0.0),
            seed,
            side: 1.0,
            rng: Pcg::seeded(seed),
            last_range_m: f64::INFINITY,
        };
        s.reset();
        s
    }

    fn reset(&mut self) {
        self.state = Self::APPROACH;
        self.state_time_s = 0.0;
        self.on_target_s = 0.0;
        self.firing = false;
        self.rng = Pcg::seeded(self.seed);
        self.side = if f64::from(self.rng.randf()) < 0.5 {
            1.0
        } else {
            -1.0
        };
        self.last_range_m = f64::INFINITY;
    }

    fn restart(&mut self) {
        self.enter(Self::APPROACH);
        self.firing = false;
        self.last_range_m = f64::INFINITY;
    }

    fn enter(&mut self, next: u8) {
        self.state = next;
        self.state_time_s = 0.0;
        if next == Self::APPROACH {
            self.on_target_s = 0.0;
        }
        if next == Self::BREAK {
            self.side = if f64::from(self.rng.randf()) < 0.5 {
                1.0
            } else {
                -1.0
            };
        }
    }

    // Perpendicular to the line of sight, on the seeded side.
    fn across(&self, los_dir: Vector3) -> Vector3 {
        let up = if f64::from(dot(los_dir, UP)).abs() < 0.95 {
            UP
        } else {
            RIGHT
        };
        scale(normalized(cross(los_dir, up)), self.side as f32)
    }

    // `AttackBrain.engage`: one tick of the gun run. Returns whether the trigger is held.
    #[allow(clippy::too_many_arguments)]
    fn engage(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        target_id: i64,
        target_position: Vector3,
        target_velocity: Vector3,
        surface_m: f64,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        let p = &tick.p;
        self.firing = false;
        let los = sub(target_position, p.position);
        let range_m = f64::from(length(los));
        if range_m < 1e-3 {
            return false;
        }
        // The run's ranges and miss gate to a big hull's skin (M5-T16); centre to centre for every other target.
        let (gap_m, miss_m) = if surface_m > 0.0 {
            (maxf(range_m - surface_m, 1.0), self.tactics.fire_miss_m + 0.5 * surface_m)
        } else {
            (range_m, self.tactics.fire_miss_m)
        };
        self.last_range_m = range_m;
        let los_dir = div_s(los, range_m as f32);
        self.state_time_s += dt;
        let lead = brain_maths::solve(
            add(p.position, p.muzzle_offset),
            p.velocity,
            target_position,
            target_velocity,
            ship.muzzle_speed_mps,
            ship.weapon_lifetime_s,
        );
        let mut lead_dir = if lead.ok { lead.aim_dir } else { los_dir };
        if self.aim_offset_rad != (0.0, 0.0) {
            lead_dir = aim_offset(lead_dir, self.aim_offset_rad);
        }
        let mut v_des = Vector3::ZERO;
        let mut face_dir = lead_dir;
        let t = self.tactics;
        let mut cap = t.max_speed_mps;
        match self.state {
            Self::APPROACH => {
                if gap_m < t.fire_range_m {
                    self.on_target_s += dt;
                }
                if gap_m < t.break_range_m || self.on_target_s >= t.max_time_on_target_s {
                    self.enter(Self::BREAK);
                } else {
                    let closing = if gap_m > t.near_range_m {
                        t.closing_far_mps
                    } else {
                        t.closing_near_mps
                    };
                    v_des = add(target_velocity, scale(los_dir, closing as f32));
                    cap = maxf(cap, f64::from(length(target_velocity))) + closing;
                    let dv = sub(v_des, p.velocity);
                    face_dir = if f64::from(length(dv)) < t.face_lead_delta_v_mps {
                        lead_dir
                    } else {
                        normalized(dv)
                    };
                    self.lead_error_deg = rad_to_deg(brain_maths::angle_to(&p.basis, lead_dir));
                    let cone_deg = minf(
                        t.fire_cone_deg,
                        rad_to_deg(libm::atan(miss_m / gap_m)),
                    );
                    self.firing = gap_m < t.fire_range_m
                        && self.lead_error_deg < cone_deg
                        && lane_clear(tick, range_m, target_id);
                }
            }
            Self::BREAK => {
                if self.state_time_s >= t.break_duration_s {
                    self.enter(Self::EXTEND);
                } else {
                    v_des = add(
                        target_velocity,
                        scale(self.across(los_dir), t.break_speed_mps as f32),
                    );
                    let dv = sub(v_des, p.velocity);
                    face_dir = if f64::from(length(dv)) > 1.0 {
                        normalized(dv)
                    } else {
                        p.forward
                    };
                }
            }
            _ => {
                if self.state_time_s >= t.extend_min_s && gap_m > t.extend_range_m {
                    self.enter(Self::APPROACH);
                } else {
                    v_des = sub(target_velocity, scale(los_dir, t.closing_far_mps as f32));
                    let dv = sub(v_des, p.velocity);
                    face_dir = if f64::from(length(dv)) > 1.0 {
                        normalized(dv)
                    } else {
                        p.forward
                    };
                }
            }
        }
        if t.max_speed_mps > 0.0 && f64::from(length(v_des)) > cap {
            v_des = scale(normalized(v_des), cap as f32);
        }
        cmd.rot = brain_maths::face(
            &p.basis,
            face_dir,
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
        self.firing
    }
}

struct SlashState {
    tactics: Tactics,
    state: u8,
    state_time_s: f64,
    firing: bool,
    in_gate: bool,
    lead_error_deg: f64,
    time_on_target_s: f64,
    passes: i64,
    pass_offset_m: f64,
    aim_offset_rad: (f32, f32),
    last_range_m: f64,
    last_lead_dir: Vector3,
}

impl SlashState {
    const PASS: u8 = 0;
    const TURN: u8 = 1;
    const CHASE: u8 = 2;
    const STATE_NAMES: [&'static str; 3] = ["pass", "turn", "chase"];
    const PASS_OFFSET_M: f64 = 200.0;
    const CLOSE_PASS_OFFSET_M: f64 = 100.0;
    const CHASE_RANGE_M: f64 = 500.0;
    const CHASE_CLOSING_MPS: f64 = 60.0;
    const CHASE_OPENING_MPS: f64 = 30.0;
    const CHASE_GAIN: f64 = 0.1;
    const LOST_RANGE_FACTOR: f64 = 1.5;
    const ON_TARGET_DEG: f64 = 10.0;

    fn new(tactics: Tactics) -> Self {
        SlashState {
            tactics,
            state: Self::PASS,
            state_time_s: 0.0,
            firing: false,
            in_gate: false,
            lead_error_deg: 0.0,
            time_on_target_s: 0.0,
            passes: 0,
            pass_offset_m: Self::PASS_OFFSET_M,
            aim_offset_rad: (0.0, 0.0),
            last_range_m: f64::INFINITY,
            last_lead_dir: Vector3::ZERO,
        }
    }

    fn reset(&mut self) {
        self.state = Self::PASS;
        self.state_time_s = 0.0;
        self.firing = false;
        self.in_gate = false;
        self.time_on_target_s = 0.0;
        self.passes = 0;
        self.last_range_m = f64::INFINITY;
        self.last_lead_dir = Vector3::ZERO;
    }

    fn restart(&mut self) {
        self.enter(Self::PASS);
        self.last_range_m = f64::INFINITY;
        self.last_lead_dir = Vector3::ZERO;
        self.firing = false;
    }

    fn enter(&mut self, next: u8) {
        self.state = next;
        self.state_time_s = 0.0;
    }

    // `AttackSlash.engage`. Returns whether the trigger is held.
    #[allow(clippy::too_many_arguments)]
    fn engage(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        target_id: i64,
        target_position: Vector3,
        target_velocity: Vector3,
        surface_m: f64,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        let p = &tick.p;
        self.firing = false;
        self.in_gate = false;
        let los = sub(target_position, p.position);
        let range_m = f64::from(length(los));
        if range_m < 1e-3 {
            return false;
        }
        // The pass's ranges and miss gate to a big hull's skin (M5-T16); centre to centre for every other target.
        let (gap_m, miss_m) = if surface_m > 0.0 {
            (maxf(range_m - surface_m, 1.0), self.tactics.fire_miss_m + 0.5 * surface_m)
        } else {
            (range_m, self.tactics.fire_miss_m)
        };
        let los_dir = div_s(los, range_m as f32);
        self.state_time_s += dt;
        let lead = brain_maths::solve(
            add(p.position, p.muzzle_offset),
            p.velocity,
            target_position,
            target_velocity,
            ship.muzzle_speed_mps,
            ship.weapon_lifetime_s,
        );
        let mut lead_dir = if lead.ok { lead.aim_dir } else { los_dir };
        if self.aim_offset_rad != (0.0, 0.0) {
            lead_dir = aim_offset(lead_dir, self.aim_offset_rad);
        }
        self.lead_error_deg = rad_to_deg(brain_maths::angle_to(&p.basis, lead_dir));
        let mut lead_omega = Vector3::ZERO;
        if self.last_lead_dir != Vector3::ZERO && dt > 0.0 {
            lead_omega = div_s(cross(self.last_lead_dir, lead_dir), dt as f32);
        }
        self.last_lead_dir = lead_dir;
        let t = self.tactics;
        let cone_deg = minf(
            t.fire_cone_deg,
            rad_to_deg(libm::atan(miss_m / gap_m)),
        );
        self.in_gate = gap_m < t.fire_range_m && self.lead_error_deg < cone_deg;
        if self.in_gate {
            self.time_on_target_s += dt;
        }
        let opening = range_m > self.last_range_m;
        let closing_rate = -f64::from(dot(sub(target_velocity, p.velocity), los_dir));
        self.last_range_m = range_m;
        let mut v_des: Vector3;
        let mut face_dir = lead_dir;
        let mut tracking = true;
        let mut all_axes = false;
        let mut cap = t.max_speed_mps;
        match self.state {
            Self::PASS => {
                if opening && gap_m < t.fire_range_m {
                    self.passes += 1;
                    self.enter(Self::TURN);
                }
            }
            Self::TURN => {
                if self.lead_error_deg < Self::ON_TARGET_DEG && closing_rate > 0.0 {
                    self.enter(Self::CHASE);
                }
            }
            _ => {
                if gap_m > t.fire_range_m * Self::LOST_RANGE_FACTOR {
                    self.enter(Self::PASS);
                }
            }
        }
        match self.state {
            Self::PASS => {
                v_des = add(
                    target_velocity,
                    scale(
                        self.pass_dir(p, target_velocity, los, los_dir),
                        t.closing_far_mps as f32,
                    ),
                );
                cap = maxf(cap, f64::from(length(target_velocity))) + t.closing_far_mps;
                let dv = sub(v_des, p.velocity);
                if f64::from(length(dv)) >= t.face_lead_delta_v_mps && gap_m >= t.fire_range_m {
                    face_dir = normalized(dv);
                    tracking = false;
                }
            }
            Self::TURN => {
                v_des = add(
                    target_velocity,
                    scale(los_dir, Self::CHASE_CLOSING_MPS as f32),
                );
                cap = maxf(cap, f64::from(length(target_velocity))) + Self::CHASE_CLOSING_MPS;
                all_axes = true;
            }
            _ => {
                let closure = clampf(
                    (gap_m - Self::CHASE_RANGE_M) * Self::CHASE_GAIN,
                    -Self::CHASE_OPENING_MPS,
                    Self::CHASE_CLOSING_MPS,
                );
                v_des = add(target_velocity, scale(los_dir, closure as f32));
                cap = maxf(cap, f64::from(length(target_velocity))) + Self::CHASE_CLOSING_MPS;
                all_axes = true;
            }
        }
        if t.max_speed_mps > 0.0 && f64::from(length(v_des)) > cap {
            v_des = scale(normalized(v_des), cap as f32);
        }
        self.firing = self.in_gate && lane_clear(tick, range_m, target_id);
        cmd.rot = if tracking {
            brain_maths::face_tracking(
                &p.basis,
                face_dir,
                lead_omega,
                ship.capability.rate_max,
                brain_maths::K_FACE,
            )
        } else {
            brain_maths::face(
                &p.basis,
                face_dir,
                ship.capability.rate_max,
                brain_maths::K_FACE,
            )
        };
        seek_velocity(cmd, p, &ship.capability, v_des, all_axes, wish);
        self.firing
    }

    // `AttackSlash._pass_dir`: a course by the target on the side the ship is already moving to.
    fn pass_dir(
        &self,
        p: &Percept,
        target_velocity: Vector3,
        los: Vector3,
        los_dir: Vector3,
    ) -> Vector3 {
        let rel_v = sub(p.velocity, target_velocity);
        let mut side = sub(rel_v, scale(los_dir, dot(rel_v, los_dir)));
        if f64::from(length_squared(side)) < 1.0 {
            let up = col_b(&p.basis);
            side = sub(up, scale(los_dir, dot(up, los_dir)));
        }
        if f64::from(length_squared(side)) < 1e-6 {
            return los_dir;
        }
        normalized(add(los, scale(normalized(side), self.pass_offset_m as f32)))
    }
}

// --- guard -------------------------------------------------------------------------------------------------------------

struct GuardState {
    cruise_mps: f64,
    post_error_m: f64,
}

impl GuardState {
    const SCORE: f64 = 0.25;
    const STAND_BY_SCORE: f64 = 0.1;
    const K_PER_S: f64 = 0.4;
    const NEAR_RANGE_M: f64 = 300.0;
    const NEAR_CLOSURE_MPS: f64 = 40.0;
    const FACE_DV_MPS: f64 = 20.0;
    const ON_POST_M: f64 = 50.0;

    fn new(profile: &Profile) -> Self {
        GuardState {
            cruise_mps: profile.cruise_mps,
            post_error_m: -1.0,
        }
    }

    fn reset(&mut self) {
        self.post_error_m = -1.0;
    }

    fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        if !tick.d.guarding {
            return 0.0;
        }
        if has_attackable(tick, ctx) {
            Self::STAND_BY_SCORE
        } else {
            Self::SCORE
        }
    }

    fn think(&mut self, tick: &Tick, ship: &Ship, cmd: &mut FlightCmd, wish: &mut Wish) {
        let p = &tick.p;
        let error = sub(tick.d.guard_point, p.position);
        self.post_error_m = f64::from(length(error));
        let cap = if self.post_error_m <= Self::NEAR_RANGE_M {
            Self::NEAR_CLOSURE_MPS
        } else {
            self.cruise_mps
        };
        let mut closure = scale(error, Self::K_PER_S as f32);
        if f64::from(length(closure)) > cap {
            closure = scale(normalized(closure), cap as f32);
        }
        let v_des = add(tick.d.guard_velocity, closure);
        let dv = sub(v_des, p.velocity);
        if f64::from(length(dv)) > Self::FACE_DV_MPS {
            cmd.rot =
                brain_maths::face(&p.basis, dv, ship.capability.rate_max, brain_maths::K_FACE);
        }
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
    }

    fn describe(&self, d: &mut Describe) {
        d.state = if self.post_error_m >= 0.0 && self.post_error_m <= Self::ON_POST_M {
            "on post"
        } else {
            "return"
        }
        .to_string();
        d.numbers.push(("post_m", snappedf(self.post_error_m, 1.0)));
    }
}

// --- formation ---------------------------------------------------------------------------------------------------------

struct FormationState {
    far_closure_mps: f64,
    slot_error_m: f64,
    on_link: bool,
    // The leader's way near a big hull (M7-T38), newest last: points relative to that hull's place, so a rebase leaves them.
    crumbs: [Vector3; FormationState::CRUMBS],
    crumb_count: usize,
    crumb_head: usize,
    crumb_hull: i64,
    last_crumb_s: f64,
    trailing: bool,
    // The axis a wingman comes round its leader about while its slot lies across the leader (M7-T76), kept until it is
    // round, so every wingman goes the way the slots went.
    swing_axis: Option<Vector3>,
    last_leader_id: i64,
    last_leader_velocity: Vector3,
    last_s: f64,
    cos_slow_down: f64,
    max_lean_rad: f64,
    // Shooting from the slot (M8-T19): the hostile the nose follows (0 none) and whether the trigger is held.
    fire_target_id: i64,
    firing: bool,
    // Stopped where it was under the order to hold position (M8-T19).
    holding: bool,
    // On a long rejoin (M8-T17): closing faster than formation's own until it has braked back to it.
    catching_up: bool,
    // Weapons free in formation (M8-T13): since when the slot has slipped while shooting, and whether it flies back first.
    off_since_s: f64,
    returning: bool,
}

/// A long rejoin's closing cap (M8-T17): a ship in formation `distance_m` from its slot, closing at `towards_mps`, on the rejoin
/// already (`on`) or not, with the band's `beyond_m` and `fast_mps`, formation's own far closure `base_mps` from `settle_m` in,
/// and the braking it plans with, m/s^2. The cap follows the braking curve down to `base_mps` at `settle_m`, at most
/// `fast_mps`; the rejoin starts beyond `beyond_m` and ends once the ship is back to formation's own closing or inside
/// `settle_m`. Returns the cap (0 when it is off) and whether the rejoin goes on.
#[allow(clippy::too_many_arguments)]
pub fn catch_up_cap(
    distance_m: f64,
    towards_mps: f64,
    on: bool,
    beyond_m: f64,
    fast_mps: f64,
    base_mps: f64,
    settle_m: f64,
    brake_mps2: f64,
) -> (f64, bool) {
    let on = if distance_m > beyond_m && beyond_m > 0.0 {
        true
    } else {
        on && distance_m > settle_m && towards_mps > base_mps
    };
    if !on {
        return (0.0, false);
    }
    let curve = (base_mps * base_mps + 2.0 * brake_mps2.max(0.1) * (distance_m - settle_m).max(0.0)).sqrt();
    (curve.min(fast_mps).max(base_mps), true)
}

// What a ship in formation shoots with (M8-T19): its attack's fire gate and this tick's aim error.
#[derive(Clone, Copy)]
struct Gunner {
    tactics: Tactics,
    aim: (f32, f32),
}

impl FormationState {
    const SCORE: f64 = 0.25;
    const STAND_BY_SCORE: f64 = 0.1;
    const K_PER_S: f32 = 0.4;
    const LEAD_S: f32 = 0.5;
    const NEAR_CLOSURE_MPS: f64 = 60.0;
    const FAR_RANGE_M: f64 = 1500.0;
    const FAR_EXTRA_MPS: f64 = 100.0;
    const ALIGN_RANGE_M: f64 = 150.0;
    const IN_SLOT_M: f64 = 25.0;
    const FACE_DV_MPS: f64 = 30.0;
    const MAX_LEAN_DEG: f64 = 40.0;
    const MAX_PATH_RATE_RAD_S: f32 = 0.35;
    const FEED_FORWARD_FULL_MPS: f64 = 30.0;
    // The trail (M7-T38): how many of the leader's points are kept, how often one is laid, the least a wingman trails it by,
    // and how many points are tried for a clear way.
    const CRUMBS: usize = 64;
    const CRUMB_S: f64 = 0.25;
    const TRAIL_S: f64 = 0.5;
    const TRAIL_TRIES: usize = 16;
    // A friendly ship nearer than this is pushed off, m, at up to this speed, m/s (twice a Starfury's keep-off: slots 56 m
    // apart are left alone).
    const SEPARATION_M: f64 = pilot::KEEP_OFF_FRIEND_M;
    const SEPARATION_MPS: f64 = 40.0;
    // The moment a wingman takes to start a stop short of a friend, s.
    const SETTLE_S: f64 = 1.0;
    // Coming round the leader (M7-T76): how far round the aim leads the ship, and where it is round, rad; how far out,
    // against its slot's distance, a ship still comes round rather than flying in; how far off the leader's way a wingman
    // aims while the leader burns toward it harder than `SWING_BURN_MPS2`, m.
    const SWING_STEP_RAD: f64 = 0.785;
    const SWING_DONE_RAD: f64 = 0.35;
    const SWING_REACH: f64 = 3.0;
    const SWING_CLEAR_M: f64 = 50.0;
    const SWING_BURN_MPS2: f64 = 8.0;
    // A wish closing on a big hull slower than this is no fall, m/s.
    const HOLD_MATCHED_MPS: f64 = 3.0;
    // A ship in its slot turns its guns on a hostile this far off its leader's nose at most, deg (M8-T19).
    const FIRE_ARC_DEG: f64 = 40.0;
    // A long rejoin brakes on this share of the ship's stronger of its mains and retros, so it never overshoots (M8-T17).
    const CATCH_UP_BRAKE_SHARE: f64 = 0.75;

    fn new(profile: &Profile) -> Self {
        FormationState {
            far_closure_mps: profile.cruise_mps + Self::FAR_EXTRA_MPS,
            slot_error_m: -1.0,
            on_link: false,
            crumbs: [Vector3::ZERO; Self::CRUMBS],
            crumb_count: 0,
            crumb_head: 0,
            crumb_hull: 0,
            last_crumb_s: f64::NEG_INFINITY,
            trailing: false,
            swing_axis: None,
            last_leader_id: 0,
            last_leader_velocity: Vector3::ZERO,
            last_s: f64::NEG_INFINITY,
            cos_slow_down: libm::cos(deg_to_rad(180.0 - brain_maths::RETRO_CONE_DEG)),
            max_lean_rad: deg_to_rad(Self::MAX_LEAN_DEG),
            fire_target_id: 0,
            firing: false,
            holding: false,
            catching_up: false,
            off_since_s: f64::NEG_INFINITY,
            returning: false,
        }
    }

    fn reset(&mut self) {
        self.slot_error_m = -1.0;
        self.on_link = false;
        self.last_leader_id = 0;
        self.last_s = f64::NEG_INFINITY;
        self.crumb_count = 0;
        self.crumb_hull = 0;
        self.last_crumb_s = f64::NEG_INFINITY;
        self.trailing = false;
        self.swing_axis = None;
        self.fire_target_id = 0;
        self.firing = false;
        self.holding = false;
        self.catching_up = false;
        self.off_since_s = f64::NEG_INFINITY;
        self.returning = false;
    }

    fn enter(&mut self) {
        self.last_s = f64::NEG_INFINITY;
    }

    fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        // Holding position needs no leader: the ship stops where it is.
        if ctx.order == ORDER_HOLD_POSITION {
            return Self::SCORE;
        }
        if !ctx.has_slot || (tick.d.leader < 0 && ctx.link.is_none()) {
            return 0.0;
        }
        if has_attackable(tick, ctx) {
            Self::STAND_BY_SCORE
        } else {
            Self::SCORE
        }
    }

    // Returns whether the trigger is held.
    #[allow(clippy::too_many_arguments)]
    fn think(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        dt: f64,
        hold: bool,
        gunner: Option<Gunner>,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) -> bool {
        let p = &tick.p;
        self.fire_target_id = 0;
        self.firing = false;
        self.holding = hold;
        // Hold position (M8-T19): the brake stops the ship against the reference and keeps it there.
        if hold {
            self.on_link = false;
            self.trailing = false;
            cmd.brake = true;
            return false;
        }
        let leader = tick.d.leader;
        let slot;
        let mut slot_velocity;
        let mut slot_accel = Vector3::ZERO;
        let mut leader_accel = Vector3::ZERO;
        self.on_link = false;
        if leader >= 0 {
            let l = leader as usize;
            let leader_position = tick.rows.positions[l];
            let leader_velocity = tick.rows.velocities[l];
            let leader_id = tick.rows.ids[l];
            let forward = tick.forward_of(l);
            let up = tick.up_of(l);
            slot = slot_point(leader_position, forward, up, tick.ctx_slot_offset);
            slot_velocity = leader_velocity;
            let since = p.now_s - self.last_s;
            let speed_sq = f64::from(length_squared(leader_velocity));
            if leader_id == self.last_leader_id
                && dt > 0.0
                && (since - dt).abs() < 0.5 * dt
                && speed_sq > 1.0
            {
                leader_accel = div_s(
                    sub(leader_velocity, self.last_leader_velocity),
                    since as f32,
                );
                let mut path_rate = limit_length(
                    div_s(cross(leader_velocity, leader_accel), speed_sq as f32),
                    Self::MAX_PATH_RATE_RAD_S,
                );
                path_rate = scale(
                    path_rate,
                    minf(1.0, speed_sq.sqrt() / Self::FEED_FORWARD_FULL_MPS) as f32,
                );
                let arm = sub(slot, leader_position);
                slot_velocity = add(slot_velocity, cross(path_rate, arm));
                slot_accel = add(leader_accel, cross(path_rate, cross(path_rate, arm)));
            }
            self.last_leader_id = leader_id;
            self.last_leader_velocity = leader_velocity;
            self.last_s = p.now_s;
        } else if let Some(link) = tick.ctx_link {
            self.on_link = true;
            slot = p.local_of(link);
            slot_velocity = tick.ctx_link_velocity;
        } else {
            return false;
        }
        let to_slot = sub(slot, p.position);
        self.slot_error_m = f64::from(length(to_slot));
        // Near a big hull a slot inside or beside the skin, or across the hull, is left for the leader's own way (M7-T38).
        self.trailing = false;
        if leader >= 0 {
            let l = leader as usize;
            self.lay_crumb(tick, tick.rows.positions[l], p.now_s);
            if let Some(v_des) = self.trail(tick, ship, slot, l) {
                let v_des = Self::held_off(tick, ship, v_des);
                self.trailing = true;
                cmd.rot = brain_maths::face(
                    &p.basis,
                    self.heading(p.velocity, v_des, None),
                    ship.capability.rate_max,
                    brain_maths::K_FACE,
                );
                seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
                return false;
            }
        }
        let aim = if leader >= 0 {
            let l = leader as usize;
            let (forward, up) = (tick.forward_of(l), tick.up_of(l));
            let leader_at = tick.rows.positions[l];
            let aim = self.swing(leader_at, forward, up, p.position, slot).unwrap_or(slot);
            Self::clear_of_burn(leader_at, leader_accel, up, aim)
        } else {
            slot
        };
        let error = add(sub(aim, p.position), scale(sub(slot_velocity, p.velocity), Self::LEAD_S));
        let mut cap = if self.slot_error_m <= Self::FAR_RANGE_M {
            Self::NEAR_CLOSURE_MPS
        } else {
            self.far_closure_mps
        };
        // A long rejoin (M8-T17): far off the ship closes fast, and brakes back to formation's own closing in time.
        let (catch_up_m, catch_up_mps) = tick.ctx_catch_up;
        if catch_up_mps > self.far_closure_mps {
            let towards = if self.slot_error_m > 1e-3 {
                f64::from(dot(sub(p.velocity, slot_velocity), to_slot)) / self.slot_error_m
            } else {
                0.0
            };
            let brake = Self::CATCH_UP_BRAKE_SHARE * ship.capability.a_retro.max(ship.capability.a_main);
            let (fast_cap, on) = catch_up_cap(
                self.slot_error_m,
                towards,
                self.catching_up,
                catch_up_m,
                catch_up_mps,
                self.far_closure_mps,
                Self::FAR_RANGE_M,
                brake,
            );
            self.catching_up = on;
            cap = cap.max(fast_cap);
        } else {
            self.catching_up = false;
        }
        let mut v_des = add(
            add(
                slot_velocity,
                limit_length(scale(error, Self::K_PER_S), cap as f32),
            ),
            scale(slot_accel, brain_maths::HORIZON_S as f32),
        );
        // Every friendly ship is kept off, not only near a big hull (M7-T76): a wing re-forming after its leader turns
        // about must not come back through itself.
        v_des = Self::kept_apart(tick, ship, v_des);
        v_des = Self::held_off(tick, ship, v_des);
        let rate = ship.capability.rate_max;
        let free = self.weapons_free(tick, gunner.is_some(), leader);
        if leader >= 0 && (self.slot_error_m <= Self::ALIGN_RANGE_M || free.is_some()) {
            let l = leader as usize;
            let a_need = div_s(sub(v_des, p.velocity), brain_maths::HORIZON_S as f32);
            let nose = brain_maths::lean_toward(
                tick.forward_of(l),
                a_need,
                minf(ship.capability.a_rcs_x, ship.capability.a_rcs_y),
                self.max_lean_rad,
            );
            // In its slot the ship turns its guns on a hostile in reach, and the thrusters keep the slot (M8-T19).
            let shot = gunner.and_then(|g| self.shot(tick, ship, &g, tick.forward_of(l), free));
            let mut rot = brain_maths::face(
                &p.basis,
                shot.map_or(nose, |s| s.0),
                rate,
                brain_maths::K_FACE,
            );
            rot.z =
                brain_maths::align_roll(&p.basis, tick.up_of(l), rate, brain_maths::K_FACE) as f32;
            cmd.rot = rot;
            seek_velocity(cmd, p, &ship.capability, v_des, true, wish);
            self.firing = shot.is_some_and(|s| s.1);
        } else {
            let leader_forward = if leader >= 0 {
                Some(tick.forward_of(leader as usize))
            } else {
                None
            };
            cmd.rot = brain_maths::face(
                &p.basis,
                self.heading(p.velocity, v_des, leader_forward),
                rate,
                brain_maths::K_FACE,
            );
            seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
        }
        self.firing
    }

    // The shot a ship in its slot takes (M8-T19): where its nose goes and whether the trigger is held. The nearest hostile
    // ship inside the guns' range and within `FIRE_ARC_DEG` of the leader's nose (`forward`) is led as an attack leads it;
    // the trigger is held on the attack's own gate (the lead inside the cone, no friend in the lane). None with no such
    // hostile. A big hull is left to an attack run on its mounts.
    /// `free`, weapons free (M8-T13): also any hostile within that radius of this point (the leader), from any bearing.
    fn shot(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        gunner: &Gunner,
        forward: Vector3,
        free: Option<(Vector3, f64)>,
    ) -> Option<(Vector3, bool)> {
        let p = &tick.p;
        let t = &gunner.tactics;
        let cos_arc = libm::cos(deg_to_rad(Self::FIRE_ARC_DEG));
        let mut best: Option<(usize, f64)> = None;
        for h in 0..tick.lists.hostiles.len() {
            let range_m = tick.lists.ranges[h];
            if range_m < 1e-3 || range_m >= t.fire_range_m || best.is_some_and(|(_, b)| range_m >= b) {
                continue;
            }
            if tick.rows.surface(tick.hostile_row(h)).is_some() {
                continue;
            }
            let in_arc = f64::from(dot(tick.lists.offsets[h], forward)) >= range_m * cos_arc;
            let near_lead = free.is_some_and(|(at, radius)| {
                f64::from(dist_sq(tick.rows.positions[tick.hostile_row(h)], at)) <= radius * radius
            });
            if !in_arc && !near_lead {
                continue;
            }
            best = Some((h, range_m));
        }
        let (h, range_m) = best?;
        let row = tick.hostile_row(h);
        let id = tick.rows.ids[row];
        let lead = brain_maths::solve(
            add(p.position, p.muzzle_offset),
            p.velocity,
            tick.rows.positions[row],
            tick.rows.velocities[row],
            ship.muzzle_speed_mps,
            ship.weapon_lifetime_s,
        );
        let mut lead_dir = if lead.ok {
            lead.aim_dir
        } else {
            div_s(tick.lists.offsets[h], range_m as f32)
        };
        if gunner.aim != (0.0, 0.0) {
            lead_dir = aim_offset(lead_dir, gunner.aim);
        }
        let lead_error_deg = rad_to_deg(brain_maths::angle_to(&p.basis, lead_dir));
        let cone_deg = minf(t.fire_cone_deg, rad_to_deg(libm::atan(t.fire_miss_m / range_m)));
        self.fire_target_id = id;
        Some((lead_dir, lead_error_deg < cone_deg && lane_clear(tick, range_m, id)))
    }

    // Weapons free in formation (M8-T13): under FORM ON ME with a gunner, the leader's place and the engage radius, while the
    // slot has slipped no more than the leash for no longer than the limit; once past either the ship flies back to its slot
    // (within `IN_SLOT_M`) before it may shoot off the leader's nose again. Never on a long rejoin. None otherwise.
    fn weapons_free(&mut self, tick: &Tick, gunner: bool, leader: i32) -> Option<(Vector3, f64)> {
        let (engage_m, leash_m, off_slot_s) = tick.ctx_form_fire;
        let now = tick.p.now_s;
        if !gunner || leader < 0 || engage_m <= 0.0 || self.catching_up {
            self.off_since_s = f64::NEG_INFINITY;
            self.returning = false;
            return None;
        }
        if self.returning {
            if self.slot_error_m > Self::IN_SLOT_M {
                return None;
            }
            self.returning = false;
            self.off_since_s = f64::NEG_INFINITY;
        }
        if self.slot_error_m <= Self::IN_SLOT_M {
            self.off_since_s = f64::NEG_INFINITY;
        } else if self.off_since_s == f64::NEG_INFINITY {
            self.off_since_s = now;
        }
        if self.slot_error_m > leash_m || (self.off_since_s.is_finite() && now - self.off_since_s > off_slot_s) {
            self.returning = true;
            return None;
        }
        Some((tick.rows.positions[leader as usize], engage_m))
    }

    // The hostile the ship's guns follow from its slot, for its targeting computer.
    fn target_id(&self) -> i64 {
        if self.fire_target_id != 0 {
            self.fire_target_id
        } else {
            TARGET_NONE
        }
    }

    // The point a wingman at `own` flies for instead of `slot` while the slot lies across its leader at `leader_at` (M7-T76:
    // the leader turned about, so a straight way back to the slot runs through the leader and the rest of the wing). The
    // ship comes round a step at a time at its own distance from the leader, over the leader's top from its left and under
    // it from its right (`forward`, `up`), so the two arms pass on different levels and each arm's ships on their own
    // circles. None when the slot is not across.
    fn swing(
        &mut self,
        leader_at: Vector3,
        forward: Vector3,
        up: Vector3,
        own: Vector3,
        slot: Vector3,
    ) -> Option<Vector3> {
        let rel_own = sub(own, leader_at);
        let rel_slot = sub(slot, leader_at);
        let (r_own, r_slot) = (f64::from(length(rel_own)), f64::from(length(rel_slot)));
        if r_own < 1.0 || r_slot < 1.0 || r_own > Self::SWING_REACH * r_slot + Self::SWING_CLEAR_M {
            self.swing_axis = None;
            return None;
        }
        if self.swing_axis.is_none() {
            if f64::from(dot(rel_own, rel_slot)) >= 0.0 {
                return None;
            }
            let over = if f64::from(dot(rel_own, cross(forward, up))) > 0.0 { neg(up) } else { up };
            let turn = cross(rel_own, over);
            self.swing_axis = Some(if f64::from(length(turn)) > 0.1 * r_own {
                normalized(turn)
            } else {
                normalized(cross(rel_own, rel_slot))
            });
        }
        let axis = self.swing_axis?;
        let (a_own, a_slot) = (f64::from(dot(rel_own, axis)), f64::from(dot(rel_slot, axis)));
        let flat_own = sub(rel_own, scale(axis, a_own as f32));
        let flat_slot = sub(rel_slot, scale(axis, a_slot as f32));
        let (f_own, f_slot) = (f64::from(length(flat_own)), f64::from(length(flat_slot)));
        let mut angle = libm::atan2(f64::from(dot(cross(flat_own, flat_slot), axis)), f64::from(dot(flat_own, flat_slot)));
        if angle < 0.0 {
            angle += TAU;
        }
        if f_own < 1.0 || angle < Self::SWING_DONE_RAD || angle > TAU - Self::SWING_DONE_RAD {
            self.swing_axis = None;
            return None;
        }
        let step = minf(angle, Self::SWING_STEP_RAD);
        let k = step / angle;
        let out = rotated(div_s(flat_own, f_own as f32), axis, step as f32);
        let aim = add(
            scale(out, (f_own + (f_slot - f_own) * k) as f32),
            scale(axis, (a_own + (a_slot - a_own) * k) as f32),
        );
        Some(add(leader_at, aim))
    }

    // `aim` moved off the line its leader at `leader_at` comes along while it burns toward the ship harder than
    // `SWING_BURN_MPS2` (M7-T76: turned about, it brakes back into the wing behind it faster than a wingman still turning
    // can), to `SWING_CLEAR_M` from it, on the side the aim is (`up` when it is on the line).
    fn clear_of_burn(leader_at: Vector3, leader_accel: Vector3, up: Vector3, aim: Vector3) -> Vector3 {
        let burn = f64::from(length(leader_accel));
        if burn <= Self::SWING_BURN_MPS2 {
            return aim;
        }
        let a_dir = div_s(leader_accel, burn as f32);
        let rel = sub(aim, leader_at);
        let along = f64::from(dot(rel, a_dir));
        let lateral = sub(rel, scale(a_dir, along as f32));
        let wide = f64::from(length(lateral));
        if along <= 0.0 || wide >= Self::SWING_CLEAR_M {
            return aim;
        }
        let flat_up = sub(up, scale(a_dir, dot(up, a_dir)));
        let side = if wide > 1.0 { div_s(lateral, wide as f32) } else { normalized(flat_up) };
        add(leader_at, add(scale(a_dir, along as f32), scale(side, Self::SWING_CLEAR_M as f32)))
    }

    // Lays the leader's point at `at` every `CRUMB_S` while a big hull is in sight, relative to the first resting one (the
    // turning drum's place is its axis, which does not turn). The trail is dropped when no hull is in sight or it changes.
    fn lay_crumb(&mut self, tick: &Tick, at: Vector3, now_s: f64) {
        let hull = tick
            .contacts
            .iter()
            .map(|&r| r as usize)
            .find(|&j| tick.rows.surface(j).is_some_and(|s| s.spin_rad_s == 0.0))
            .or_else(|| tick.contacts.iter().map(|&r| r as usize).find(|&j| tick.rows.surface(j).is_some()));
        let Some(h) = hull else {
            self.crumb_count = 0;
            self.crumb_hull = 0;
            return;
        };
        if tick.rows.body_ids[h] != self.crumb_hull {
            self.crumb_count = 0;
            self.crumb_hull = tick.rows.body_ids[h];
            self.last_crumb_s = f64::NEG_INFINITY;
        }
        if now_s - self.last_crumb_s < Self::CRUMB_S {
            return;
        }
        self.last_crumb_s = now_s;
        self.crumbs[self.crumb_head] = sub(at, tick.rows.positions[h]);
        self.crumb_head = (self.crumb_head + 1) % Self::CRUMBS;
        self.crumb_count = (self.crumb_count + 1).min(Self::CRUMBS);
    }

    // The velocity that takes the ship along the leader's way instead of to `slot` (M7-T38), or none while the slot is
    // clear of every big hull in sight and so is the straight way to it. On the trail the ship flies to the newest point of
    // the leader's way it reaches in a straight line that is old enough to keep it behind (its place in the formation sets
    // how far, so the wing goes through in file); with none, round the hull.
    fn trail(&self, tick: &Tick, ship: &Ship, slot: Vector3, l: usize) -> Option<Vector3> {
        let p = &tick.p;
        let keep = ship.radius + pilot::MARGIN_M;
        let clear_of = |a: Vector3, b: Vector3| {
            tick.contacts.iter().all(|&r| {
                let j = r as usize;
                tick.rows.surface(j).is_none() || !surface::segment_enters(tick.rows, j, a, b, keep)
            })
        };
        let near_skin = tick.contacts.iter().any(|&r| {
            let j = r as usize;
            tick.rows.surface(j).is_some()
                && surface::nearest_of_row(tick.rows, j, slot)
                    .is_some_and(|(_, d)| d < keep + 0.5 * pilot::SLIDE_BAND_M)
        });
        if !near_skin && clear_of(p.position, slot) {
            return None;
        }
        let leader_v = tick.rows.velocities[l];
        let speed = maxf(f64::from(length(leader_v)), 30.0);
        if self.crumb_count > 0 {
            let hull_at = tick
                .contacts
                .iter()
                .map(|&r| r as usize)
                .find(|&j| tick.rows.body_ids[j] == self.crumb_hull)
                .map(|j| tick.rows.positions[j]);
            if let Some(origin) = hull_at {
                let offset = tick.ctx_slot_offset;
                let behind_m = 1.5 * (f64::from(length(offset)) + maxf(f64::from(offset.x), 0.0));
                let skip = ((Self::TRAIL_S + behind_m / speed) / Self::CRUMB_S).ceil() as usize;
                for k in (skip..self.crumb_count).take(Self::TRAIL_TRIES) {
                    let at = (self.crumb_head + Self::CRUMBS - 1 - k) % Self::CRUMBS;
                    let point = add(origin, self.crumbs[at]);
                    if clear_of(p.position, point) {
                        let error = sub(point, p.position);
                        let closure = limit_length(scale(error, Self::K_PER_S), Self::NEAR_CLOSURE_MPS as f32);
                        return Some(Self::kept_apart(tick, ship, add(scale(normalized(error), speed as f32), closure)));
                    }
                }
            }
        }
        detour(tick, ship, slot, self.far_closure_mps)
    }

    // `v_des` kept off every friendly ship (M7-T38, everywhere since M7-T76): one the ship is closing on within the room it
    // needs to stop is a wall the wish may not close on, and one nearer than `SEPARATION_M` is pushed off. A wing pushed off its slots (by a big
    // hull, or its leader turning about) comes back fast, and must not come back through its leader or a wingmate.
    fn kept_apart(tick: &Tick, ship: &Ship, v_des: Vector3) -> Vector3 {
        let p = &tick.p;
        // The worst stop: across the nose on the side thrusters, after a moment to settle; near a big hull, after
        // avoidance's urgent turn as well (M7-T38), since a ship pulling out of the hull's way may be turned away.
        let a_stop = maxf(minf(ship.capability.a_rcs_x, ship.capability.a_rcs_y), 0.01);
        let settle_s = if tick.contacts.iter().any(|&r| tick.rows.surface(r as usize).is_some()) {
            let rate = f64::from(ship.capability.rate_max.x.min(ship.capability.rate_max.y));
            0.5 * std::f64::consts::PI / maxf(rate, 0.01) + Self::SETTLE_S
        } else {
            Self::SETTLE_S
        };
        let mut out = v_des;
        for &r in tick.contacts {
            let j = r as usize;
            if j == tick.own_row
                || !tick.rows.rigid[j]
                || tick.rows.surface(j).is_some()
                || tick.relation(j) != pilot::FRIENDLY
            {
                continue;
            }
            let c_velocity = tick.rows.velocities[j];
            let Some((away, d)) = pilot::closing_wall(
                p.position,
                p.velocity,
                tick.rows.positions[j],
                c_velocity,
                Self::SEPARATION_M,
                settle_s,
                a_stop,
            ) else {
                continue;
            };
            let into = -f64::from(dot(sub(out, c_velocity), away));
            if into > 0.0 {
                out = add(out, scale(away, into as f32));
            }
            if d < Self::SEPARATION_M {
                let push = (Self::SEPARATION_M - d) / Self::SEPARATION_M * Self::SEPARATION_MPS;
                out = add(out, scale(away, push as f32));
            }
        }
        out
    }

    // `v_des` held off every big hull in sight (M7-T76): a wish that would carry the ship at a hull's face faster than it
    // could still stop short of it (a turn, then the retros, as avoidance reckons a stop) closes no faster than that, and
    // along the face it is left alone. The face is taken outside avoidance's slide band, so a wing whose leader flies into
    // the station holds off short of it instead of following it in and leaving avoidance to pull it out.
    fn held_off(tick: &Tick, ship: &Ship, v_des: Vector3) -> Vector3 {
        let p = &tick.p;
        let keep = ship.radius + pilot::MARGIN_M;
        let a_stop = maxf(ship.capability.a_retro, 0.01);
        let rate = f64::from(ship.capability.rate_max.x.min(ship.capability.rate_max.y));
        let turn_s = 0.5 * std::f64::consts::PI / maxf(rate, 0.01) + 1.0;
        let mut out = v_des;
        for &r in tick.contacts {
            let j = r as usize;
            if tick.rows.surface(j).is_none() {
                continue;
            }
            let c_velocity = tick.rows.velocities[j];
            let w = sub(out, c_velocity);
            let speed = f64::from(length(w));
            if speed <= Self::HOLD_MATCHED_MPS {
                continue;
            }
            let stop_s = turn_s + speed / a_stop;
            // Outside the band first; a ship already inside it holds off the keep-off distance itself.
            let entry = surface::path_entry(tick.rows, j, p.position, w, stop_s, keep + pilot::SLIDE_BAND_M)
                .or_else(|| surface::path_entry(tick.rows, j, p.position, w, stop_s, keep));
            let Some((t, n)) = entry else {
                continue;
            };
            let falling = -f64::from(dot(w, n));
            if falling <= Self::HOLD_MATCHED_MPS {
                continue;
            }
            let gap = falling * t;
            let most = a_stop * ((turn_s * turn_s + 2.0 * gap / a_stop).sqrt() - turn_s);
            if falling > most {
                out = add(out, scale(n, (falling - most) as f32));
            }
        }
        out
    }

    // `BehaviourFormation._heading`.
    fn heading(
        &self,
        velocity: Vector3,
        v_des: Vector3,
        leader_forward: Option<Vector3>,
    ) -> Vector3 {
        let dv = sub(v_des, velocity);
        let dv_len = f64::from(length(dv));
        if f64::from(length_squared(v_des)) < 1.0 {
            if dv_len > Self::FACE_DV_MPS {
                return dv;
            }
            return leader_forward.unwrap_or(Vector3::ZERO);
        }
        let along = normalized(v_des);
        if dv_len > Self::FACE_DV_MPS && f64::from(dot(dv, along)) > -self.cos_slow_down * dv_len {
            return dv;
        }
        v_des
    }

    fn describe(&self, d: &mut Describe) {
        let mut state = "in slot";
        if self.slot_error_m < 0.0 || self.slot_error_m > Self::ALIGN_RANGE_M {
            state = "joining";
        } else if self.slot_error_m > Self::IN_SLOT_M {
            state = "closing";
        }
        if self.on_link {
            state = "joining (link)";
        }
        if self.trailing {
            state = "trailing";
        }
        if self.holding {
            d.state = "holding".to_string();
            return;
        }
        d.state = state.to_string();
        d.numbers
            .push(("slot_error_m", snappedf(self.slot_error_m, 0.1)));
        if self.fire_target_id != 0 {
            d.names.push(("target", self.fire_target_id));
            d.flags.push(("firing", self.firing));
        }
    }
}

// `Formation.slot_point`: the World point of a body-frame offset from a leader.
fn slot_point(position: Vector3, forward: Vector3, up: Vector3, body_offset: Vector3) -> Vector3 {
    let right = cross(forward, up);
    sub(
        add(
            add(position, scale(right, body_offset.x)),
            scale(up, body_offset.y),
        ),
        scale(forward, body_offset.z),
    )
}

// --- rally -------------------------------------------------------------------------------------------------------------

struct RallyState {
    closure_mps: f64,
    to: i32,
    to_id: i64,
}

impl RallyState {
    const SCORE: f64 = 0.2;
    const ARRIVE_M: f64 = 1500.0;
    const EXTRA_MPS: f64 = 100.0;
    const FACE_DV_MPS: f64 = 20.0;

    fn new(profile: &Profile) -> Self {
        RallyState {
            closure_mps: profile.cruise_mps + Self::EXTRA_MPS,
            to: -1,
            to_id: 0,
        }
    }

    fn reset(&mut self) {}

    fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        self.to = -1;
        self.to_id = 0;
        // A ship told to hold its position does not leave it for a wingmate's fight (M8-T19).
        if ctx.wing_ids.is_empty() || ctx.order == ORDER_HOLD_POSITION || has_attackable(tick, ctx) {
            return 0.0;
        }
        let mut nearest = f64::INFINITY;
        for list in [tick.contacts, tick.broadcasts] {
            for &r in list {
                let row = r as usize;
                if tick.rows.target_ids[row] > 0 && ctx.wing_ids.contains(&tick.rows.ids[row]) {
                    let d2 = f64::from(dist_sq(tick.rows.positions[row], tick.p.position));
                    if d2 > Self::ARRIVE_M * Self::ARRIVE_M && d2 < nearest {
                        nearest = d2;
                        self.to = r;
                        self.to_id = tick.rows.ids[row];
                    }
                }
            }
        }
        if self.to >= 0 { Self::SCORE } else { 0.0 }
    }

    fn think(&mut self, tick: &Tick, ship: &Ship, cmd: &mut FlightCmd, wish: &mut Wish) {
        if self.to < 0 {
            return;
        }
        let p = &tick.p;
        let t = self.to as usize;
        let los = sub(tick.rows.positions[t], p.position);
        let v_des = add(
            tick.rows.velocities[t],
            scale(normalized(los), self.closure_mps as f32),
        );
        let dv = sub(v_des, p.velocity);
        cmd.rot = brain_maths::face(
            &p.basis,
            if f64::from(length(dv)) > Self::FACE_DV_MPS {
                dv
            } else {
                los
            },
            ship.capability.rate_max,
            brain_maths::K_FACE,
        );
        seek_velocity(cmd, p, &ship.capability, v_des, false, wish);
    }

    fn describe(&self, d: &mut Describe) {
        if self.to_id != 0 {
            d.names.push(("state", self.to_id));
        } else {
            d.state = "none".to_string();
        }
    }
}

// --- follow path -------------------------------------------------------------------------------------------------------

#[derive(Default)]
struct PathState {
    index: usize,
    phase: u8,
    lag_m: f64,
    manoeuvre: Option<Manoeuvre>,
    visited: Vec<i32>,
    results: Vec<PathResult>,
    demo_due: bool,
    hold_left_s: f64,
}

impl PathState {
    const SCORE: f64 = 0.5;
    const STAND_BY_SCORE: f64 = 0.1;
    const RUN_UP_FRACTION: f64 = 0.9;
    const LEAD: u8 = 0;
    const WAIT: u8 = 1;
    const RUN_UP: u8 = 2;
    const DEMO: u8 = 3;
    const HOLD: u8 = 4;
    const DONE: u8 = 5;
    const PHASE_NAMES: [&'static str; 6] = ["lead", "wait", "run_up", "demo", "hold", "done"];
    const ARRIVAL_M: f64 = 150.0;

    fn reset(&mut self) {
        self.index = 0;
        self.phase = Self::LEAD;
        self.lag_m = 0.0;
        self.manoeuvre = None;
        self.visited.clear();
        self.results.clear();
        self.demo_due = false;
        self.hold_left_s = 0.0;
    }

    fn enter(&mut self) {
        if self.phase == Self::DEMO
            && let Some(m) = &self.manoeuvre
        {
            self.manoeuvre = Manoeuvre::create(m.kind);
        }
    }

    fn score(&mut self, tick: &Tick, ctx: &Context) -> f64 {
        let Some(route) = &ctx.route else {
            return 0.0;
        };
        if route.points.is_empty() || self.phase == Self::DONE {
            return 0.0;
        }
        if route.yield_to_attack && has_attackable(tick, ctx) {
            return Self::STAND_BY_SCORE;
        }
        Self::SCORE
    }

    // `Route.lag_to`: the distance to the pace ship, INF out of sight, 0 without pacing.
    fn lag_to(tick: &Tick, route: &Route) -> f64 {
        if route.pace_id == 0 {
            return 0.0;
        }
        for k in 0..tick.contacts.len() {
            let row = tick.row(k);
            if tick.rows.ids[row] == route.pace_id {
                return f64::from(distance(tick.p.position, tick.rows.positions[row]));
            }
        }
        f64::INFINITY
    }

    #[allow(clippy::too_many_arguments)]
    fn think(
        &mut self,
        tick: &Tick,
        ship: &Ship,
        route: &Option<Route>,
        dt: f64,
        cmd: &mut FlightCmd,
        wish: &mut Wish,
    ) {
        let Some(route) = route else {
            return;
        };
        if route.points.is_empty() {
            return;
        }
        let p = &tick.p;
        self.lag_m = Self::lag_to(tick, route);
        self.settle(p, route);
        match self.phase {
            Self::LEAD if route.precise => self.fly_lane(tick, cmd, ship, route, wish),
            Self::LEAD => {
                let to = sub(p.local_of(route.points[self.index]), p.position);
                self.fly(cmd, p, ship, to, route.pace_speed(self.lag_m), wish);
            }
            Self::RUN_UP => {
                let dir = self.run_up_direction(p, route);
                self.fly(cmd, p, ship, dir, route.cruise_mps, wish);
            }
            Self::DEMO => {
                let Some(m) = self.manoeuvre.as_mut() else {
                    return;
                };
                *cmd = m.step(&p.pose(), &ship.capability, dt);
                wish.velocity = m.desired_velocity;
                wish.has = m.has_desired_velocity;
                wish.all_axes = false;
                if m.done {
                    self.finish_demo(route);
                }
            }
            Self::HOLD => {
                self.hold_left_s -= dt;
                // A hold in the turning drum keeps turning with it: the brake would stop the roll, and a wide hull
                // left behind by the drum meets the doorway's edge on its way out (M7-T61).
                if route.precise && Self::lane_spin(route, self.index).is_some() {
                    self.hold_lane(tick, cmd, ship, route, wish);
                    return;
                }
                cmd.brake = true;
                // A docking lane's hold keeps the hull as the lane asked (a freighter stern to the bay).
                if route.precise
                    && let Some(face) = route.faces.get(self.index)
                    && f64::from(length_squared(*face)) > 1e-12
                {
                    cmd.rot = brain_maths::face(&p.basis, *face, ship.capability.rate_max, brain_maths::K_FACE);
                }
            }
            _ => cmd.brake = true,
        }
    }

    fn target_id(&self, route: &Option<Route>) -> i64 {
        if self.phase == Self::WAIT
            && let Some(r) = route
            && r.pace_id != 0
        {
            return r.pace_id;
        }
        TARGET_NONE
    }

    // `BehaviourFollowPath._settle`: through the phases until one has something to fly this tick.
    fn settle(&mut self, p: &Percept, route: &Route) {
        for _ in 0..Self::PHASE_NAMES.len() {
            let before = self.phase;
            match self.phase {
                Self::LEAD => {
                    if Route::should_wait(self.lag_m, false) {
                        self.phase = Self::WAIT;
                    } else if f64::from(length(sub(
                        p.local_of(route.points[self.index]),
                        p.position,
                    ))) < Self::arrival_m(route)
                        || Self::passed(p, route, self.index)
                    {
                        self.arrive(route);
                    }
                }
                Self::WAIT => {
                    if !Route::should_wait(self.lag_m, true) {
                        self.phase = if self.demo_due {
                            Self::RUN_UP
                        } else {
                            Self::LEAD
                        };
                    }
                }
                Self::RUN_UP => {
                    if Route::should_wait(self.lag_m, true) {
                        self.phase = Self::WAIT;
                    } else if !self.manoeuvre.as_ref().is_some_and(Manoeuvre::needs_speed)
                        || f64::from(length(p.velocity)) >= Self::RUN_UP_FRACTION * route.cruise_mps
                    {
                        self.phase = Self::DEMO;
                    }
                }
                Self::HOLD if self.hold_left_s <= 0.0 => self.advance(route),
                _ => {}
            }
            if self.phase == before {
                return;
            }
        }
    }

    fn arrive(&mut self, route: &Route) {
        self.visited.push(self.index as i32);
        let demo = route.demos[self.index];
        if demo != 0 {
            self.demo_due = true;
            self.manoeuvre = Manoeuvre::create(demo - 1);
            self.phase = Self::RUN_UP;
        } else if route.holds[self.index] > 0.0 {
            self.hold_left_s = route.holds[self.index];
            self.phase = Self::HOLD;
        } else {
            self.advance(route);
        }
    }

    fn finish_demo(&mut self, route: &Route) {
        if let Some(m) = &self.manoeuvre {
            self.results.push(PathResult {
                outcome: m.result(),
                demo: m.kind,
                index: self.index as i64,
            });
        }
        self.demo_due = false;
        let hold = route.holds[self.index];
        if hold > 0.0 {
            self.hold_left_s = hold;
            self.phase = Self::HOLD;
        } else {
            self.advance(route);
        }
    }

    fn advance(&mut self, route: &Route) {
        self.demo_due = false;
        let next = route.next_index(self.index);
        if next < 0 {
            self.phase = Self::DONE;
            return;
        }
        self.index = next as usize;
        self.phase = Self::LEAD;
    }

    fn run_up_direction(&self, p: &Percept, route: &Route) -> Vector3 {
        let next = route.next_index(self.index);
        if next >= 0 {
            let to = sub(p.local_of(route.points[next as usize]), p.position);
            if f64::from(length(to)) > Self::ARRIVAL_M {
                return to;
            }
        }
        if f64::from(length(p.velocity)) > 1.0 {
            p.velocity
        } else {
            p.forward
        }
    }

    // How near a waypoint counts as reached: a docking lane's own distance, else `ARRIVAL_M`.
    fn arrival_m(route: &Route) -> f64 {
        if route.precise && route.arrival_m > 0.0 {
            route.arrival_m
        } else {
            Self::ARRIVAL_M
        }
    }

    // Whether a docking lane's waypoint that does not hold lies behind the ship along its leg: flown past, a little wide.
    fn passed(p: &Percept, route: &Route, index: usize) -> bool {
        if !route.precise || index == 0 || route.holds[index] > 0.0 {
            return false;
        }
        let goal = p.local_of(route.points[index]);
        let leg = sub(goal, p.local_of(route.points[index - 1]));
        f64::from(length(leg)) > 1.0 && f64::from(dot(sub(goal, p.position), leg)) <= 0.0
    }

    // One tick along a docking lane (M7-T10): along the leg to the waypoint with the sideways error steered out, slowing
    // into a waypoint that holds; the nose where the lane asks (a freighter backs in), any thruster doing the work; and
    // the hull turning with the lane's spin (a ship matches the drum's roll before its tunnel).
    fn fly_lane(&mut self, tick: &Tick, cmd: &mut FlightCmd, ship: &Ship, route: &Route, wish: &mut Wish) {
        let p = &tick.p;
        const LANE_GAIN: f64 = 0.5;
        const BRAKE_SHARE: f64 = 0.4;
        const CREEP_MPS: f64 = 3.0;
        let cap = &ship.capability;
        let goal = p.local_of(route.points[self.index]);
        let to = sub(goal, p.position);
        let d = f64::from(length(to));
        let toward = if d > 1e-6 { div_s(to, d as f32) } else { p.forward };
        let mut speed = route.cruise_mps;
        if route.holds[self.index] > 0.0 {
            let a_slow = BRAKE_SHARE * maxf(minf(cap.a_retro, minf(cap.a_rcs_x, cap.a_rcs_y)), 0.01);
            let stop = (2.0 * a_slow * maxf(d - 0.5 * Self::arrival_m(route), 0.0)).sqrt();
            speed = minf(speed, maxf(stop, CREEP_MPS));
        }
        let mut along = toward;
        let mut v_des = scale(toward, speed as f32);
        if self.index > 0 {
            let from = p.local_of(route.points[self.index - 1]);
            let leg = sub(goal, from);
            if f64::from(length(leg)) > 1.0 {
                along = normalized(leg);
                let off = sub(p.position, from);
                let side = sub(off, scale(along, dot(off, along)));
                let mut pull = scale(side, -LANE_GAIN as f32);
                let most = 0.5 * speed;
                if f64::from(length(pull)) > most {
                    pull = scale(normalized(pull), most as f32);
                }
                // Past the waypoint (an overshoot) the way along the leg is back to it.
                let left = f64::from(dot(to, along));
                let ahead = clampf(left / maxf(Self::arrival_m(route), 1.0), -1.0, 1.0);
                v_des = add(scale(along, (speed * ahead) as f32), pull);
            }
        }
        let face = route.faces.get(self.index).copied().unwrap_or(Vector3::ZERO);
        let nose = if f64::from(length_squared(face)) > 1e-12 { face } else { along };
        // A nose the lane fixes is brought round before the leg is flown (a freighter turns, then backs in): no way
        // made beyond a quarter turn off, all of it within `ALIGNED_COS`.
        if f64::from(length_squared(face)) > 1e-12 {
            const ALIGNED_COS: f64 = 0.9;
            let cos = f64::from(dot(p.forward, normalized(face)));
            v_des = scale(v_des, clampf(cos / ALIGNED_COS, 0.0, 1.0) as f32);
        }
        cmd.rot = brain_maths::face(&p.basis, nose, cap.rate_max, brain_maths::K_FACE);
        if let Some(spin) = Self::lane_spin(route, self.index) {
            cmd.rot.z = Self::lane_roll(tick, cap, spin) as f32;
        }
        seek_velocity(cmd, p, cap, v_des, true, wish);
    }

    // The turn rate a docking lane's waypoint asks to match about the nose, if any.
    fn lane_spin(route: &Route, index: usize) -> Option<Vector3> {
        route
            .spins
            .get(index)
            .copied()
            .filter(|s| f64::from(length_squared(*s)) > 1e-12)
    }

    // The roll that turns the hull with the lane's spin and lies it square in the turning hull nearby.
    fn lane_roll(tick: &Tick, cap: &Capability, spin: Vector3) -> f64 {
        let p = &tick.p;
        let mut roll = brain_maths::match_roll(&p.basis, spin, cap.rate_max);
        // Turning as fast as the tunnel is not yet lying square in it: the hull's top is also brought to the
        // turning hull's own (a 40 m span does not pass a 34 m tunnel on its side).
        if let Some(j) = tick
            .contacts
            .iter()
            .map(|&r| r as usize)
            .find(|&j| tick.rows.surface(j).is_some_and(|s| s.spin_rad_s != 0.0))
        {
            roll += brain_maths::align_roll(&p.basis, tick.up_of(j), cap.rate_max, brain_maths::K_FACE);
        }
        clampf(roll, -1.0, 1.0)
    }

    // Holding at a docking lane's waypoint that turns (the void behind the drum's doors): kept on the point by the
    // thrusters, the nose where it was or where the lane asks, the hull turning square with the drum.
    fn hold_lane(&mut self, tick: &Tick, cmd: &mut FlightCmd, ship: &Ship, route: &Route, wish: &mut Wish) {
        const HOLD_GAIN: f64 = 0.3;
        const HOLD_MPS: f64 = 2.0;
        let p = &tick.p;
        let cap = &ship.capability;
        let to = sub(p.local_of(route.points[self.index]), p.position);
        let mut v_des = scale(to, HOLD_GAIN as f32);
        if f64::from(length(v_des)) > HOLD_MPS {
            v_des = scale(normalized(v_des), HOLD_MPS as f32);
        }
        let face = route.faces.get(self.index).copied().unwrap_or(Vector3::ZERO);
        let nose = if f64::from(length_squared(face)) > 1e-12 { face } else { p.forward };
        cmd.rot = brain_maths::face(&p.basis, nose, cap.rate_max, brain_maths::K_FACE);
        if let Some(spin) = Self::lane_spin(route, self.index) {
            cmd.rot.z = Self::lane_roll(tick, cap, spin) as f32;
        }
        seek_velocity(cmd, p, cap, v_des, true, wish);
    }

    // `BehaviourFollowPath._fly`: nose along `to`, velocity toward it at `speed`.
    fn fly(
        &mut self,
        cmd: &mut FlightCmd,
        p: &Percept,
        ship: &Ship,
        to: Vector3,
        speed: f64,
        wish: &mut Wish,
    ) {
        let d = f64::from(length(to));
        let dir = if d > 1e-6 {
            div_s(to, d as f32)
        } else {
            p.forward
        };
        cmd.rot = brain_maths::face(&p.basis, dir, ship.capability.rate_max, brain_maths::K_FACE);
        seek_velocity(
            cmd,
            p,
            &ship.capability,
            scale(dir, speed as f32),
            false,
            wish,
        );
    }

    fn describe(&self, route: &Option<Route>, d: &mut Describe) {
        d.state = Self::PHASE_NAMES[usize::from(self.phase)].to_string();
        match route {
            Some(r) => d
                .texts
                .push(("nav", format!("NAV {}/{}", self.index + 1, r.points.len()))),
            None => d.texts.push(("nav", "none".to_string())),
        }
        d.numbers.push((
            "lag_m",
            if self.lag_m < f64::INFINITY {
                snappedf(self.lag_m, 1.0)
            } else {
                -1.0
            },
        ));
        let demo = match route {
            Some(r)
                if self.phase != Self::DONE
                    && self.index < r.points.len()
                    && r.demos[self.index] != 0 =>
            {
                brain_maths::MANOEUVRE_NAMES[usize::from(r.demos[self.index] - 1)].to_string()
            }
            _ => "none".to_string(),
        };
        d.texts.push(("demo", demo));
        if self.phase == Self::DEMO
            && let Some(m) = &self.manoeuvre
        {
            d.texts.push(("step", m.state_name()));
        }
    }
}

#[cfg(test)]
mod tests;
