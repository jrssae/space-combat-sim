// Civilians: fire that comes close frightens them, they flee toward their kin or a station that shelters them, and
// an attacked one keeps running, or turns on a pursuer it cannot shake when armed.
use super::*;
use crate::civilian;
use crate::relations;
use crate::surface;
use crate::v3::{add, dot, normalized, scale, sub};

// A bolt of faction `faction` from `shooter`, at `at` flying at `v`.
fn bolt(bench: &mut Bench, shooter: i64, faction: u32, at: Vector3, v: Vector3) {
    let b = &mut bench.bolts;
    b.ids.push(900 + b.ids.len() as i64);
    b.positions.push(at);
    b.velocities.push(v);
    b.last_steps.push(Vector3::ZERO);
    b.faction_ix.push(faction);
    b.shooters.push(shooter);
    b.kinds.push(0);
    b.radii.push(0.5);
    bench.field.build(&bench.rows, &bench.bolts, bench.grid.cell_m);
}

// A civilian (the thinking row, of the station's people) far from the station, a fighter of its own people 600 m off its
// beam, and a kin freighter 3 km ahead to run to.
fn civilian_bench() -> Bench {
    let at = Vector3::new(0.0, 0.0, 30_000.0);
    let ships = [
        (RAIDER, 0, at),
        (400, 0, at + Vector3::new(600.0, 0.0, 0.0)),
        (401, 0, at + Vector3::new(0.0, 0.0, -3000.0)),
    ];
    let mut rows = rows_with(&ships, 500.0, 0.0);
    rows.roles[1] = crate::rows::ROLE_CIVILIAN;
    rows.roles[3] = crate::rows::ROLE_CIVILIAN;
    Bench::new(rows)
}

// The civilian thinks as one of the station's people: its own side friendly, raiders hostile.
fn civilian_think(bench: &mut Bench, brain: &mut Brain, now_s: f64) -> Output {
    let inputs = Inputs {
        relations: &[relations::FRIENDLY, relations::HOSTILE],
        own_body_id: RAIDER,
        now_s,
        dt: 1.0 / 60.0,
        hull_fraction: 1.0,
        self_id: RAIDER,
        selected_id: 0,
        last_hit_s: NEVER,
        last_bolt_hit_s: NEVER,
        last_attacker_id: 0,
        friendly_fire: false,
        origin: [0.0; 3],
        nearest_k: 12,
        static_k: 8,
        lean: false,
        keep_outs: &[],
        wrecks: &Rows::default(),
        gates: &Rows::default(),
    };
    brain.think(
        &bench.rows,
        &bench.bolts,
        &mut Work { grid: &bench.grid, query: &mut bench.query },
        &bench.field,
        1,
        &mut bench.scratch,
        &mut bench.keep,
        &inputs,
    )
}

fn civilian_brain() -> Brain {
    let mut brain = raider_brain(&[KIND_RETREAT, KIND_IDLE]);
    brain.ship.radius = 40.0;
    brain
}

#[test]
fn a_civilian_flees_from_a_friends_fire_that_comes_close_and_toward_its_kin() {
    let mut bench = civilian_bench();
    let mut brain = civilian_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "nothing to fear yet");
    // The fighter's bolt passes 30 m from the civilian's centre: inside its hull's radius and the margin.
    let at = bench.rows.positions[1];
    bolt(&mut bench, 400, 0, at + Vector3::new(500.0, 30.0, 0.0), Vector3::new(-900.0, 0.0, 0.0));
    civilian_think(&mut bench, &mut brain, 1.1);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT), "it runs");
    assert!(brain.flight_flags().1, "and its alarm spreads to its kin");
    let wish = normalized(brain.desired_velocity);
    assert!(wish.z < -0.9, "to its kin ahead (M5's rule), not to the friend that fired: {wish:?}");
    assert!(wish.x <= 0.01, "and no nearer the ship that fired: {wish:?}");
    assert_eq!(brain.provoked_by, 0, "stray fire: the shooter had something else selected");
    // The bolt gone, the fright holds for the panic's time, then it calms.
    bench.bolts = Bolts::default();
    bench.field.build(&bench.rows, &bench.bolts, bench.grid.cell_m);
    civilian_think(&mut bench, &mut brain, 10.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT), "still running 9 s on");
    civilian_think(&mut bench, &mut brain, 1.1 + civilian::PANIC_HOLD_S + 2.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "calm again");
}

// `civilian_bench` moved to hold 300 m off the station's flank, where the station is among its contacts.
fn station_side_bench() -> Bench {
    let at = Vector3::new(0.0, 300.0, 0.0);
    let ships = [
        (RAIDER, 0, at),
        (400, 0, at + Vector3::new(600.0, 0.0, 0.0)),
        (401, 0, at + Vector3::new(0.0, 0.0, -3000.0)),
    ];
    let mut rows = rows_with(&ships, 500.0, 0.0);
    rows.roles[1] = crate::rows::ROLE_CIVILIAN;
    rows.roles[3] = crate::rows::ROLE_CIVILIAN;
    Bench::new(rows)
}

#[test]
fn the_stations_own_grid_fire_does_not_frighten_its_traffic() {
    // A grid bolt (its shooter the station's body) passes 30 m from the civilian, the station having it selected.
    let mut bench = station_side_bench();
    bench.rows.target_ids[0] = RAIDER;
    let at = bench.rows.positions[1];
    let mut brain = civilian_brain();
    bolt(&mut bench, STATION, 0, at + Vector3::new(500.0, 30.0, 0.0), Vector3::new(-900.0, 0.0, 0.0));
    civilian_think(&mut bench, &mut brain, 1.0);
    assert!(bench.scratch.contacts.contains(&0), "the station is a contact");
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "the station's fire is not aimed at its traffic");
    assert_eq!(brain.provoked_by, 0, "nor a provocation");
    // The same pass by a friendly fighter's bolt still frightens it.
    let mut bench = station_side_bench();
    let mut brain = civilian_brain();
    bolt(&mut bench, 400, 0, at + Vector3::new(500.0, 30.0, 0.0), Vector3::new(-900.0, 0.0, 0.0));
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT));
}

#[test]
fn fire_from_a_ship_that_has_the_civilian_selected_is_a_provocation_and_a_wide_miss_is_nothing() {
    let mut bench = civilian_bench();
    let mut brain = civilian_brain();
    let at = bench.rows.positions[1];
    // 200 m wide of a 40 m hull: no fright.
    bolt(&mut bench, 400, 0, at + Vector3::new(500.0, 200.0, 0.0), Vector3::new(-900.0, 0.0, 0.0));
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT));
    assert_eq!(brain.provoked_by, 0);
    // Close, with the civilian selected by the shooter: the turrets are told.
    bench.bolts = Bolts::default();
    bench.rows.target_ids[2] = RAIDER;
    bolt(&mut bench, 400, 0, at + Vector3::new(500.0, 10.0, 0.0), Vector3::new(-900.0, 0.0, 0.0));
    civilian_think(&mut bench, &mut brain, 1.1);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT));
    assert_eq!(brain.provoked_by, 400, "fired on by the ship that selected it");
    // A fighter (not a civilian) under the same fire does not run: M5's rule stands for every other ship.
    let mut bench = civilian_bench();
    bench.rows.roles[1] = 0;
    let mut brain = civilian_brain();
    bolt(&mut bench, 400, 0, at + Vector3::new(500.0, 10.0, 0.0), Vector3::new(-900.0, 0.0, 0.0));
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT));
}

// --- a civilian under attack -----------------------------------------------------------------------------------------

const ATTACKER: i64 = 500;

// Turned about its top to face +z.
const FACING_BACK: Basis = Basis {
    rows: [Vector3::new(-1.0, 0.0, 0.0), Vector3::new(0.0, 1.0, 0.0), Vector3::new(0.0, 0.0, -1.0)],
};

// The station, a civilian of its people (the thinking row) at `civilian_at` and a raider at `raider_at`.
fn attacked_bench(civilian_at: Vector3, raider_at: Vector3) -> Bench {
    let ships = [(RAIDER, 0, civilian_at), (ATTACKER, 1, raider_at)];
    let mut rows = rows_with(&ships, 500.0, 0.0);
    rows.roles[1] = crate::rows::ROLE_CIVILIAN;
    Bench::new(rows)
}

// The civilian's brain with the `civilian` profile's flee range.
fn attacked_brain() -> Brain {
    let mut brain = civilian_brain();
    brain.retreat.retreat_within_m = 3000.0;
    brain
}

#[test]
fn an_attacked_civilian_keeps_running_while_its_attacker_swings_out_for_another_pass() {
    // The m5-054 report: a raider pulling out beyond the flee range turned the civilian back onto its route at once.
    let at = Vector3::new(0.0, 0.0, 30_000.0);
    let mut bench = attacked_bench(at, at + Vector3::new(0.0, 0.0, -2000.0));
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT), "it runs from a raider 2 km off");
    move_row(&mut bench, 2, at + Vector3::new(0.0, 0.0, -4000.0));
    civilian_think(&mut bench, &mut brain, 6.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT), "still running with the raider 4 km off, swinging round");
    civilian_think(&mut bench, &mut brain, 1.0 + civilian::PANIC_HOLD_S + 1.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "calm once it has kept off for the panic's time");
    // The plain retreat for every other ship is unchanged: it runs only while the raider is near.
    let mut bench = attacked_bench(at, at + Vector3::new(0.0, 0.0, -2000.0));
    bench.rows.roles[1] = 0;
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT));
    move_row(&mut bench, 2, at + Vector3::new(0.0, 0.0, -4000.0));
    civilian_think(&mut bench, &mut brain, 6.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "a fighter's retreat ends with the threat's range");
}

// An armed civilian: the `civilian_armed` profile's flee range and odds, with the attack to turn to.
fn armed_brain() -> Brain {
    let mut brain = raider_brain(&[KIND_RETREAT, KIND_ATTACK, KIND_IDLE]);
    brain.ship.radius = 20.0;
    brain.retreat.retreat_within_m = 3000.0;
    brain.retreat.fight_odds = 1.0;
    brain
}

// The armed civilian's kind after thinks at 1 s, 5 s and 10 s with its pursuers held where they are.
fn kinds_over_a_chase(bench: &mut Bench, brain: &mut Brain) -> [i32; 3] {
    let mut out = [0; 3];
    for (k, now_s) in [1.0, 5.0, 10.0].into_iter().enumerate() {
        civilian_think(bench, brain, now_s);
        out[k] = brain.current_kind();
    }
    out
}

#[test]
fn an_armed_civilian_flees_first_and_turns_on_one_pursuer_it_cannot_shake() {
    let (flee, fight) = (i32::from(KIND_RETREAT), i32::from(KIND_ATTACK));
    let at = Vector3::new(0.0, 0.0, 30_000.0);
    let near = at + Vector3::new(0.0, 0.0, -1000.0);
    // One raider holding 1 km off: it runs, still runs four seconds on, and has turned on it by ten.
    let mut bench = attacked_bench(at, near);
    assert_eq!(kinds_over_a_chase(&mut bench, &mut armed_brain()), [flee, flee, fight]);
    // The same raider loitering beyond half the flee range is not a pursuit: it keeps running.
    let mut bench = attacked_bench(at, at + Vector3::new(0.0, 0.0, -2500.0));
    assert_eq!(kinds_over_a_chase(&mut bench, &mut armed_brain()), [flee, flee, flee]);
    // Two pursuers are more than its odds.
    let ships = [(RAIDER, 0, at), (ATTACKER, 1, near), (ATTACKER + 1, 1, near + Vector3::new(200.0, 0.0, 0.0))];
    let mut rows = rows_with(&ships, 500.0, 0.0);
    rows.roles[1] = crate::rows::ROLE_CIVILIAN;
    assert_eq!(kinds_over_a_chase(&mut Bench::new(rows), &mut armed_brain()), [flee, flee, flee]);
    // A pursuer far bigger than itself is no fight.
    let mut bench = attacked_bench(at, near);
    bench.rows.radii[2] = 200.0;
    assert_eq!(kinds_over_a_chase(&mut bench, &mut armed_brain()), [flee, flee, flee]);
    // An unarmed civilian with the same attack to hand never turns.
    let mut bench = attacked_bench(at, near);
    let mut plain = armed_brain();
    plain.retreat.fight_odds = 0.0;
    assert_eq!(kinds_over_a_chase(&mut bench, &mut plain), [flee, flee, flee]);
}

#[test]
fn an_armed_civilian_that_shook_its_pursuer_runs_first_again_the_next_time() {
    let (flee, fight) = (i32::from(KIND_RETREAT), i32::from(KIND_ATTACK));
    let at = Vector3::new(0.0, 0.0, 30_000.0);
    let near = at + Vector3::new(0.0, 0.0, -1000.0);
    let mut bench = attacked_bench(at, near);
    let mut brain = armed_brain();
    assert_eq!(kinds_over_a_chase(&mut bench, &mut brain), [flee, flee, fight]);
    // The raider pulls out past the flee range: the stand is over.
    move_row(&mut bench, 2, at + Vector3::new(0.0, 0.0, -4500.0));
    civilian_think(&mut bench, &mut brain, 12.0);
    assert_ne!(brain.current_kind(), fight, "nothing left inside its flee range to stand against");
    move_row(&mut bench, 2, near);
    civilian_think(&mut bench, &mut brain, 60.0);
    assert_eq!(brain.current_kind(), flee, "a new chase starts with a run");
    civilian_think(&mut bench, &mut brain, 69.0);
    assert_eq!(brain.current_kind(), fight);
}

#[test]
fn a_civilian_burns_its_main_engine_to_turn_its_run_around() {
    // A freighter flying at the raider at 100 m/s: its nose goes onto the change of velocity, not the new heading, so the
    // main engine (which fires only near the nose's line) can do the work its weak thrusters cannot.
    let at = Vector3::new(0.0, 0.0, 30_000.0);
    let mut bench = attacked_bench(at, at + Vector3::new(0.0, 0.0, -2500.0));
    bench.rows.velocities[1] = Vector3::new(0.0, 0.0, -100.0);
    let mut brain = attacked_brain();
    // Nose already on the change of velocity (+z: away from the raider and against its run).
    bench.rows.bases[1] = FACING_BACK;
    let out = civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT));
    assert!(out.flight.main_left > 0.5, "the main engine burns: {}", out.flight.main_left);
}

#[test]
fn an_attacked_civilian_runs_round_to_the_far_side_of_a_station_of_its_people() {
    // The station (faction 0, the civilian's) 5 km off; the raider on the civilian's far side from it.
    let at = Vector3::new(5000.0, 0.0, 0.0);
    let mut bench = attacked_bench(at, Vector3::new(6500.0, 0.0, 1500.0));
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT));
    let seen = brain.describe();
    assert_eq!(seen.state, "shelter", "the station is a shelter");
    assert!(seen.names.contains(&("goal", STATION)), "to the station: {:?}", seen.names);
    // The far side lies through the hull from here: it flies round the hull, no nearer the raider.
    let wish = normalized(brain.desired_velocity);
    let to_raider = normalized(sub(bench.rows.positions[2], at));
    assert!(dot(wish, to_raider) < 0.0, "no nearer the raider: {wish:?}");
    let ahead = add(at, scale(wish, 10_000.0));
    assert!(!surface::way::segment_enters(&bench.rows, 0, at, ahead, 40.0), "round the hull, not into it: {wish:?}");
    let civilian_seen = civilian::View {
        rows: &bench.rows,
        contacts: &[],
        own_row: 1,
        radius: 40.0,
        speed_mps: 130.0,
        fleeing: &[],
        shun: -1,
        hulls: &bench.field.surface_rows,
        capitals: &[],
        brake_mps2: 0.0,
    };
    let point = civilian::station_point(&civilian_seen, 0, bench.rows.positions[2]);
    assert!(point.x < 0.0 && point.z < 0.0, "the point is on the station's far side from the raider: {point:?}");
    let (_, skin) = surface::nearest_of_row(&bench.rows, 0, point).unwrap();
    assert!((skin - civilian::STATION_STANDOFF_M - 40.0).abs() < 1.0, "off its skin by the standoff: {skin}");
    // A fellow freighter nearer than the station's skin: the station is still the shelter.
    let mut bench = attacked_bench(at, Vector3::new(6500.0, 0.0, 1500.0));
    let kin = bench.rows.ids.len();
    bench.rows.body_ids.push(401);
    bench.rows.ids.push(401);
    for col in [&mut bench.rows.positions, &mut bench.rows.velocities, &mut bench.rows.angular] {
        col.push(Vector3::ZERO);
    }
    bench.rows.positions[kin] = at + Vector3::new(0.0, 0.0, -800.0);
    bench.rows.bases.push(Basis::IDENTITY);
    bench.rows.radii.push(40.0);
    bench.rows.rigid.push(true);
    bench.rows.is_static.push(false);
    bench.rows.is_mine.push(false);
    bench.rows.reach.push(0.0);
    bench.rows.faction_ix.push(0);
    bench.rows.flags.push(FLAG_RIGID | FLAG_HULL_ACTIVE);
    bench.rows.kinds.push(0);
    bench.rows.hull_fraction.push(1.0);
    bench.rows.target_ids.push(-1);
    bench.rows.name_ids.push(0);
    bench.rows.roles.push(crate::rows::ROLE_CIVILIAN);
    bench.rows.id_rows = bench.rows.ids.iter().enumerate().map(|(r, &id)| (id, r as u32)).collect();
    bench.rows.id_rows.sort_unstable();
    let bench_rows = std::mem::take(&mut bench.rows);
    let mut bench = Bench::new(bench_rows);
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert!(brain.describe().names.contains(&("goal", STATION)), "the station before a fellow freighter");
    // A station of another people is no shelter.
    let mut bench = attacked_bench(at, Vector3::new(6500.0, 0.0, 1500.0));
    bench.rows.faction_ix[0] = 2;
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.describe().state, "extend", "straight away instead");
}

// Makes the bench's station a neutral port (Babylon 5).
fn make_port(rows: &mut Rows) {
    let map = Arc::make_mut(rows.surfaces.as_mut().unwrap());
    Arc::make_mut(map.get_mut(&STATION).unwrap()).port = true;
}

#[test]
fn babylon_5_shelters_an_attacked_civilian_of_another_people() {
    // Babylon 5 is a neutral port, so a Narn freighter runs to it as an Earth Alliance one does; the station is of
    // another people (faction 2) and a port.
    let at = Vector3::new(5000.0, 0.0, 0.0);
    let mut bench = attacked_bench(at, Vector3::new(6500.0, 0.0, 1500.0));
    bench.rows.faction_ix[0] = 2;
    make_port(&mut bench.rows);
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT));
    let seen = brain.describe();
    assert_eq!(seen.state, "shelter", "the port is a shelter");
    assert!(seen.names.contains(&("goal", STATION)), "to the station: {:?}", seen.names);
    let wish = normalized(brain.desired_velocity);
    assert!(dot(wish, normalized(sub(bench.rows.positions[2], at))) < 0.0, "no nearer the raider: {wish:?}");
    // Under the port's guns it keeps its course too: the docking lanes stay untouched.
    let near = Vector3::new(0.0, 300.0, 0.0);
    let mut bench = attacked_bench(near, near + Vector3::new(0.0, 1500.0, 0.0));
    bench.rows.faction_ix[0] = 2;
    make_port(&mut bench.rows);
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "under the port's guns");
}

#[test]
fn panic_sends_a_civilian_to_a_station_of_its_people_away_from_the_alarm() {
    // The alarmed kin (row 2) 3 km off toward +x; the station at the origin, 6 km off the panicked civilian (row 1).
    let at = Vector3::new(6000.0, 0.0, 0.0);
    let rows = rows_with(&[(RAIDER, 0, at), (401, 0, at + Vector3::new(3000.0, 0.0, 0.0))], 500.0, 0.0);
    let hulls = [0_u32];
    let seen = civilian::View {
        rows: &rows,
        contacts: &[2],
        own_row: 1,
        radius: 40.0,
        speed_mps: 130.0,
        fleeing: &[],
        shun: -1,
        hulls: &hulls,
        capitals: &[],
        brake_mps2: 0.0,
    };
    let flight = civilian::flee_alarm(&seen, 2);
    assert_eq!(flight.goal, 0, "to the station");
    assert!(flight.shelter);
    assert!(flight.point.x < 0.0, "on its far side from the alarm: {:?}", flight.point);
    assert!(flight.velocity.x < -100.0, "away from the alarm, toward the station: {:?}", flight.velocity);
}

#[test]
fn a_civilian_under_a_stations_guns_keeps_its_course() {
    // 300 m off the station's flank (its docking lane's place): a raider 1.5 km off does not turn it.
    let at = Vector3::new(0.0, 300.0, 0.0);
    let mut bench = attacked_bench(at, at + Vector3::new(0.0, 1500.0, 0.0));
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "under the guns");
}

#[test]
fn a_civilian_running_round_to_a_stations_far_side_keeps_running_under_its_guns() {
    // Council round 1 (O2): its way round the hull passes within the cover; it must not drop the run there.
    let mut bench = attacked_bench(Vector3::new(5000.0, 0.0, 0.0), Vector3::new(6500.0, 0.0, 1500.0));
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.describe().state, "shelter", "(it runs to the station)");
    let inside = Vector3::new(700.0, 0.0, 0.0); // 650 m off the hull's skin, inside the cover
    move_row(&mut bench, 1, inside);
    move_row(&mut bench, 2, inside + Vector3::new(1500.0, 0.0, 800.0));
    civilian_think(&mut bench, &mut brain, 2.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT), "still running round, under the guns");
    // Once the run is over the shelter goes with it: back under the guns it keeps its course again.
    move_row(&mut bench, 2, Vector3::new(0.0, 0.0, -60_000.0));
    civilian_think(&mut bench, &mut brain, 3.0 + civilian::PANIC_HOLD_S);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "(calm, the raider gone)");
    move_row(&mut bench, 2, inside + Vector3::new(1500.0, 0.0, 800.0));
    civilian_think(&mut bench, &mut brain, 4.0 + civilian::PANIC_HOLD_S);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "a new raider under the guns does not turn it");
}

#[test]
fn a_civilian_scared_under_a_stations_guns_goes_back_to_its_course_after_the_fright() {
    // Council round 2 (N1): a friend's bolt grazes it on the lane during a raid; it runs for the fright's time, then keeps
    // its course again, the raider still in range.
    let mut bench = station_side_bench();
    bench.rows.faction_ix[3] = 1; // row 3 is now the raider, 1.5 km off its side
    bench.rows.roles[3] = 0;
    let at = bench.rows.positions[1];
    move_row(&mut bench, 3, at + Vector3::new(0.0, 1500.0, 0.0));
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "(under the guns, the raider does not turn it)");
    bolt(&mut bench, 400, 0, at + Vector3::new(500.0, 30.0, 0.0), Vector3::new(-900.0, 0.0, 0.0));
    civilian_think(&mut bench, &mut brain, 2.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT), "the friend's fire frightens it");
    let seen = brain.describe();
    assert_eq!(seen.state, "shelter", "(to the station's far side)");
    assert!(seen.names.contains(&("goal", STATION)), "(the station): {:?}", seen.names);
    bench.bolts = Bolts::default();
    bench.field.build(&bench.rows, &bench.bolts, bench.grid.cell_m);
    civilian_think(&mut bench, &mut brain, 2.0 + civilian::PANIC_HOLD_S + 1.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "back to its course, the raider still 1.5 km off");
}

#[test]
fn a_civilian_running_to_a_warship_of_its_people_keeps_its_course_under_a_stations_guns() {
    // Council round 2 (N1): only a run to the station itself goes on under its guns.
    let at = Vector3::new(5000.0, 0.0, 0.0);
    let ships = [
        (RAIDER, 0, at),
        (ATTACKER, 1, at + Vector3::new(1500.0, 0.0, 1500.0)),
        (400, 0, at + Vector3::new(-300.0, 0.0, 0.0)),
    ];
    let mut rows = rows_with(&ships, 500.0, 0.0);
    rows.roles[1] = crate::rows::ROLE_CIVILIAN;
    let mut bench = Bench::new(rows);
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT));
    let seen = brain.describe();
    assert_eq!(seen.state, "shelter", "(it shelters by the warship)");
    assert!(seen.names.contains(&("goal", 400)), "(the warship, not the station): {:?}", seen.names);
    let inside = Vector3::new(700.0, 0.0, 0.0); // 650 m off the hull's skin, inside the cover
    move_row(&mut bench, 1, inside);
    move_row(&mut bench, 2, inside + Vector3::new(1500.0, 0.0, 800.0));
    move_row(&mut bench, 3, inside + Vector3::new(-100.0, 0.0, 0.0));
    civilian_think(&mut bench, &mut brain, 2.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "under the guns it keeps its course");
}

// Whether the civilian's last describe says a station's alert holds it (Q178).
fn held(brain: &Brain) -> bool {
    brain.describe().flags.iter().any(|&(k, v)| k == "held" && v)
}

#[test]
fn a_civilian_that_fled_within_a_stations_alert_waits_for_its_all_clear() {
    // Q178: civilians near the station resume their routes only at the station's all clear, not at their own.
    let at = Vector3::new(0.0, 0.0, 30_000.0);
    let gone = Vector3::new(0.0, 0.0, 300_000.0); // the raider out of every sensor's range
    let mut bench = attacked_bench(at, at + Vector3::new(0.0, 0.0, -2000.0));
    bench.field.alert_zones = vec![(Vector3::ZERO, 40_000.0)]; // a station at the origin, its alert raised
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT), "it runs from a raider 2 km off");
    assert!(!held(&brain), "its own threat runs it, not the alert");
    move_row(&mut bench, 2, gone);
    civilian_think(&mut bench, &mut brain, 2.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT), "the raider gone, it keeps running while the alert holds");
    assert!(held(&brain), "held by the station's alert");
    civilian_think(&mut bench, &mut brain, 1.0 + civilian::PANIC_HOLD_S + 30.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT), "long past its own panic's time, still waiting");
    bench.field.alert_zones.clear(); // the all clear
    civilian_think(&mut bench, &mut brain, 1.0 + civilian::PANIC_HOLD_S + 31.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "the all clear: back to its route");
    assert!(!held(&brain));
    // Outside the alert's radius a civilian keeps its own rule: the raider gone from sight, it is calm at once.
    let mut bench = attacked_bench(at, at + Vector3::new(0.0, 0.0, -2000.0));
    bench.field.alert_zones = vec![(Vector3::ZERO, 20_000.0)];
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT));
    move_row(&mut bench, 2, gone);
    civilian_think(&mut bench, &mut brain, 2.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "30 km off a station whose alert reaches 20 km");
    // An alert alone makes no civilian run: only one that fled is held.
    let mut bench = attacked_bench(at, gone);
    bench.field.alert_zones = vec![(Vector3::ZERO, 40_000.0)];
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_ne!(brain.current_kind(), i32::from(KIND_RETREAT), "nothing near and never fled: on its route");
}

#[test]
fn a_civilian_beside_a_liner_of_its_people_runs_from_a_raider() {
    // The hull it lies 300 m off is a capital, not a station: it does not wait there as in a docking lane.
    let at = Vector3::new(0.0, 300.0, 0.0);
    let mut bench = attacked_bench(at, at + Vector3::new(0.0, 1500.0, 0.0));
    bench.rows.kinds[0] = 1;
    bench.rows.rigid[0] = true;
    let mut brain = attacked_brain();
    civilian_think(&mut bench, &mut brain, 1.0);
    assert_eq!(brain.current_kind(), i32::from(KIND_RETREAT));
    assert_ne!(brain.describe().state, "shelter");
}
