//! The AI pilot's behaviours in native code (M4-T17b, docs/architecture.md 17.13): `AiContext.refresh`, `AiPilot`'s scoring
//! and selection, and the nine behaviours (ram, retreat, evade, attack with `AttackBrain` and `AttackSlash`, guard,
//! formation, rally, follow path, idle), as a pure function of the core's frozen rows and one ship's state. The maths
//! repeats the GDScript step for step: 32-bit vectors, 64-bit scalars, a scalar rounded to 32 bits before it scales a
//! vector, the engine's order of operations and its rolls, so a native brain and its GDScript twin give the same bits.
//! Plain data in and out, the caller's scratch, no engine type (the guard in `test_sim_core` reads these files).
//! This file holds the shared types, the brain and its selection; each behaviour, the think and the mirror have their own
//! module under `brain_behaviours/`.
use std::sync::Arc;

use godot::builtin::Vector3;

use crate::brain_maths::{self, Capability, FlightCmd, Temperament, hash_seed};
use crate::capital_brain::{CapitalSpec, RunTuning};
use crate::keep_out::KeepOut;
use crate::kernels::{contact, pilot};
use crate::prey;
use crate::rows::{Bolts, Rows};
use crate::v3::{clampf, length};

mod attack;
mod attack_brain;
mod attack_slash;
mod capital_run;
mod evade;
mod follow_path;
mod formation;
mod guard;
mod idle;
mod mirror;
mod rally;
mod ram;
mod reach;
mod retreat;
mod steer;
mod sweep;
mod think;
mod tick;
pub mod way_out;

use crate::kernels::round::Side;

use self::attack::AttackState;
use self::evade::EvadeState;
use self::follow_path::PathState;
use self::formation::FormationState;
use self::guard::GuardState;
use self::rally::RallyState;
use self::ram::RamState;
use self::retreat::RetreatState;
use self::tick::Tick;

/// The behaviour kinds in `PilotWire.TIE_ORDER`.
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
/// One that needs longer to get out of a hull's way sees it that much sooner, up to this, m.
pub const SURFACE_SIGHT_MAX_M: f64 = 6000.0;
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
    /// The pieces of broken-up big ships, as rows of their own that nothing but the avoidance reads.
    pub wrecks: &'a Rows,
    /// The arms of the jumpgates, a row a gate, for the avoidance alone too.
    pub gates: &'a Rows,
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
    /// The big hulls beyond the contacts that a fast ship may not stop short of: for its way out alone.
    far_hulls: Vec<i32>,
    wreck_pieces: Vec<i32>,
    near_gates: Vec<i32>,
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
    /// The stations whose alert is raised (M10-T160, Q178): each one's centre and radius, m. Filled by the job before any think.
    pub alert_zones: Vec<(Vector3, f64)>,
    /// What raiders prey on, by body: the small civilian craft's live parts; who the far tier's guns last shot at; the numbers.
    pub crafts: Arc<prey::Crafts>,
    pub shots_at: prey::ShotsAt,
    pub raiders: prey::Tuning,
    /// The ships that shoot at any raider, by marker, as the raiders' last thinks left them: what shoots at one of a raid is every
    /// raider's to silence. Marked by the job before its pass, every tick.
    pub raid_foes: Vec<i64>,
}

/// A weapon mount on a big hull as an attacker sees it (M7-T10): its hull's row, its slot, its place in the hull's frame and the
/// body it holds as its target (0 none).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SubPoint {
    pub row: u32,
    pub slot: u32,
    pub local: Vector3,
    pub target: i64,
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

    /// Marks who shoots at the raiders among `brains` that are in play, as `mark_flight` marks the civilians.
    pub fn mark_raid_foes<'b>(&mut self, now_s: f64, brains: impl Iterator<Item = &'b Brain>, row_of: impl Fn(i64) -> i64) {
        self.raid_foes.clear();
        for brain in brains {
            let foe = brain.shooter.live(now_s, self.raiders.shot_at_s);
            if foe != 0 && !self.raid_foes.contains(&foe) && row_of(brain.ship.own_body_id) >= 0 {
                self.raid_foes.push(foe);
            }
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
    /// leg, no roll): the nose's direction, and a turn rate to match (a tunnel that turns), both in the World's axes. `rolls`:
    /// how far the hull's top is turned about the spin from the turning surface's own up (radians; an opening turned in its
    /// drum, so the hull lies square to the opening).
    pub precise: bool,
    pub arrival_m: f64,
    pub faces: Vec<Vector3>,
    pub spins: Vec<Vector3>,
    pub rolls: Vec<f32>,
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

/// The ship a pilot keeps near (`AiContext.reach_*`), by its marker id (0: no limit): at most `out_m` from its hull, back
/// within `back_m` once it was farther, and its `place` in the ship's frame.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Reach {
    pub ship_id: i64,
    pub out_m: f64,
    pub back_m: f64,
    pub place: Vector3,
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
    /// within `rejoined_m`. `strayed` is the brain's own, worked out every think. The lead gets only `rejoined_m`:
    /// idle, it waits for a wingman out past it (`idle`).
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
    /// flights.json): under FORM ON ME a ship in formation shoots at a hostile in its guns' range from any bearing, one within
    /// `form_engage_m` of its leader first, turning its guns on it while its thrusters keep the slot; more than `form_leash_m` off
    /// the slot, or longer than `form_off_slot_s`, a burn back goes before a shot (0: only what crosses its leader's nose).
    pub form_engage_m: f64,
    pub form_leash_m: f64,
    pub form_off_slot_s: f64,
    /// The squadron lost half its ships on a capital (M10-T16, `AiContext.capital_abort`, set by `WingDirector`): its
    /// fighters regroup off any capital they were running on and hold their fire there.
    pub capital_abort: bool,
    /// The pilot flies in a carrier's wing (`AiContext.carrier_wing`): its leader, a wingmate or the carrier itself, and
    /// the target it is sent at are found on the rows at any range, a carrier that leads is measured from its hull, and
    /// it keeps off its friends in a fight as in formation.
    pub carrier_wing: bool,
    /// The carrier the pilot keeps near, and whether it is past that limit and on its way back (the brain's own).
    pub reach: Reach,
    pub out_of_reach: bool,
}

impl Context {
    pub fn new() -> Self {
        Context {
            engage_radius_m: 2000.0,
            guard_radius_m: 1500.0,
            ..Default::default()
        }
    }

    /// Whether the pilot's orders name row `j`: its leader's target under ATTACK MY TARGET, or its objective.
    fn is_sent_at(&self, rows: &Rows, j: usize) -> bool {
        let named = || {
            let wanted = rows.name_id(&self.objective_key);
            !self.objective_key.is_empty() && wanted != 0 && rows.name_ids[j] == wanted
        };
        (self.order == ORDER_ATTACK_MY_TARGET && self.leader_target_id != 0 && rows.ids[j] == self.leader_target_id) || named()
    }

    /// Whether it is ordered to attack with nobody to name the target: it goes for its objective, and answers who shoots at it.
    fn is_on_its_own_errand(&self) -> bool {
        self.order == ORDER_ATTACK_MY_TARGET && self.leader_target_id == 0 && !self.carrier_wing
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
        self.carrier_wing = false;
        self.reach = Reach::default();
        self.out_of_reach = false;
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
    // The side by which it goes round a big hull.
    side: Side,
    // Past the hull it still has the speed aside it went round with: its nose stays where the burn back on course needs it.
    coming_back: bool,
    pub avoiding: bool,
    pub avoiding_urgent: bool,
    pub contacts_seen: i64,
    /// The body whose close fire, with this civilian selected, the last think saw (0 none): the job tells the turrets.
    pub provoked_by: i64,
    /// A raider's: the ship it stops first, the one that shoots at it.
    shooter: prey::Shooter,
    /// A raider's: a hauler was in sight at its last think.
    at_prey: bool,
    /// A raider's: it goes round the ship it has stopped (`idle`).
    circles: bool,
    ram: RamState,
    retreat: RetreatState,
    evade: EvadeState,
    attack: AttackState,
    guard: GuardState,
    formation: FormationState,
    rally: RallyState,
    path: PathState,
    way_out: way_out::WayOut,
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
            side: Side::default(),
            coming_back: false,
            avoiding: false,
            avoiding_urgent: false,
            contacts_seen: 0,
            provoked_by: 0,
            shooter: prey::Shooter::default(),
            at_prey: false,
            circles: false,
            ram: RamState::new(hash_seed(seed, "ram")),
            retreat: RetreatState::new(&profile),
            evade: EvadeState::new(hash_seed(seed, "evade")),
            attack: AttackState::new(&profile, hash_seed(seed, "attack")),
            guard: GuardState::new(&profile),
            formation: FormationState::new(&profile),
            rally: RallyState::new(&profile),
            path: PathState::default(),
            way_out: way_out::WayOut::default(),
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
        self.shooter = prey::Shooter::default();
        self.at_prey = false;
        self.circles = false;
        self.ram.reset();
        self.retreat.reset();
        self.evade.reset();
        self.attack.reset();
        self.guard.reset();
        self.formation.reset();
        self.rally.reset();
        self.path.reset();
        self.way_out = way_out::WayOut::default();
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
        if self.at_prey && self.shooter.id > 0 {
            out.push(self.shooter.id);
        }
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
        let fled = self.current_kind() == i32::from(KIND_RETREAT);
        self.current = index;
        self.dwell_s = 0.0;
        self.switches += 1;
        match self.behaviours[index as usize] {
            KIND_ATTACK => self.attack.enter(),
            KIND_EVADE => self.evade.enter(),
            KIND_FORMATION => self.formation.enter(),
            KIND_FOLLOW_PATH => {
                self.path.enter();
                // Back to the route from a flee: the leg there goes round the big hulls (a civilian's only).
                self.path.rejoining = fled;
            }
            _ => {}
        }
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

#[cfg(test)]
mod tests;
