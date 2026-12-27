// Civilians' runs to a station's shelter and their ways back to their routes, flown for minutes: their brains think as
// far ships do (20 Hz) and a plain flight model (each hull's own thrust, turn rates and angular accelerations) moves them.
// The freighters at the offsets that rammed Babylon 5 (150 m nearer and farther) arrive slowly enough to stop and go round
// the hull on their way back, never touching it.
use super::*;
use crate::relations;
use crate::rows::ROLE_CIVILIAN;
use crate::v3::{AXIS_SIGN, add, length, mul_cw, normalized, scale, xform};

// The station: a spine 500 m square and 5 km long down z, and a cross arm 2 km wide near its +z end.
fn station_hull() -> Surface {
    let box_at = |centre: [f64; 3], half: [f64; 3]| {
        vec![0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, centre[0], centre[1], centre[2], half[0], half[1], half[2]]
    };
    let mut p = box_at([0.0, 0.0, 0.0], [250.0, 250.0, 2500.0]);
    p.extend(box_at([0.0, 0.0, 1800.0], [1000.0, 120.0, 120.0]));
    surface::from_packed(&p, 0.0)
}

// A hull as a civilian flies it: what its engines and thrusters give, its size and how fast it starts a turn.
struct Hull {
    capability: Capability,
    radius: f64,
}

// The Skylark and the Saturn freighter, as the game's ships give them.
fn skylark() -> Hull {
    Hull {
        capability: Capability {
            a_main: 5.0,
            a_retro: 1.67,
            a_rcs_x: 1.0,
            a_rcs_y: 1.0,
            rate_max: Vector3::new(0.276, 0.276, 0.368),
            alpha_max: Vector3::new(0.091, 0.093, 0.097),
        },
        radius: 34.5,
    }
}

fn saturn() -> Hull {
    Hull {
        capability: Capability {
            a_main: 3.0,
            a_retro: 1.2,
            a_rcs_x: 0.5,
            a_rcs_y: 0.5,
            rate_max: Vector3::new(0.171, 0.171, 0.229),
            alpha_max: Vector3::new(0.057, 0.057, 0.057),
        },
        radius: 62.1,
    }
}

// The `civilian` profile's pilot in `hull` (the body `id`), on `route`.
fn civilian_pilot(hull: &Hull, id: i64, route: Route) -> Brain {
    let profile = Profile {
        weights: [1.0; KINDS],
        stickiness: 0.15,
        emergency_margin: 0.4,
        min_dwell_s: 1.0,
        retreat_within_m: 3000.0,
        cruise_mps: 80.0,
        fires: false,
        idle_hold: true,
        ..Profile::default()
    };
    let mut brain = Brain::new(profile, Temperament::new(0.2, 0.0), id, &[KIND_RETREAT, KIND_FOLLOW_PATH, KIND_IDLE]);
    brain.ship = Ship {
        capability: hull.capability,
        radius: hull.radius,
        tie_hash: 54321 + id,
        own_body_id: id,
        self_id: id,
        ..Ship::default()
    };
    brain.retreat.retreat_within_m = 3000.0;
    brain.ctx.route = Some(route);
    brain
}

// How a ship's run went: how far off the skin it started, the nearest it came to the skin while it ran and at all,
// and whether it took up its route again and reached its point.
#[derive(Debug)]
struct Run {
    start_m: f64,
    nearest_running_m: f64,
    nearest_m: f64,
    fled: bool,
    rejoined: bool,
    reached: bool,
}

// One freighter of the run: its row, hull, pilot, what its last think asked, its turn rate (body) and how it went.
struct Flyer {
    row: usize,
    hull: Hull,
    brain: Brain,
    cmd: brain_maths::FlightCmd,
    spin: Vector3,
    run: Run,
}

const SKYLARK_ID: i64 = RAIDER;
const SATURN_ID: i64 = 600;
const ATTACKER_ID: i64 = 500;

// The station's run as the free flight has it: a Skylark leaving 9 km out (plus `offset_m`) at 120 m/s, a Saturn coming in
// 3.5 km farther out, a raider holding still 2 km off the Skylark's beam (within its flee range, beyond the Saturn's). The
// Skylark runs to the station's far side, the Saturn on its alarm; together they close up. Once the raider is out of sight
// and their panic spent, the Skylark takes its way out beyond the station and the Saturn its docking lane's entry beyond
// it. Flown for `for_s`; the Skylark's run, then the Saturn's.
fn fly_run(offset_m: f64, for_s: f64) -> [Run; 2] {
    const DT: f64 = 1.0 / 60.0;
    const THINK_EVERY: usize = 3;
    let out = (9000.0 + offset_m) as f32;
    let ships = [
        (SKYLARK_ID, 0, Vector3::new(out, 0.0, 0.0)),
        (ATTACKER_ID, 1, Vector3::new(out, 0.0, 2000.0)),
        (SATURN_ID, 0, Vector3::new(out + 3500.0, 0.0, 0.0)),
    ];
    let mut rows = rows_with(&ships, 2500.0, 0.0);
    Arc::make_mut(rows.surfaces.as_mut().unwrap()).insert(STATION, Arc::new(station_hull()));
    rows.radii[0] = 2900.0;
    let mut flyers = [
        Flyer { row: 1, hull: skylark(), brain: civilian_pilot(&skylark(), SKYLARK_ID, beyond_the_station()),
            cmd: brain_maths::FlightCmd::default(), spin: Vector3::ZERO, run: Run::new() },
        Flyer { row: 3, hull: saturn(), brain: civilian_pilot(&saturn(), SATURN_ID, lane_entry_beyond_the_station()),
            cmd: brain_maths::FlightCmd::default(), spin: Vector3::ZERO, run: Run::new() },
    ];
    // Outbound along +x, nose first; inbound along -x.
    for (f, dir) in flyers.iter().zip([1.0_f32, -1.0]) {
        rows.roles[f.row] = ROLE_CIVILIAN;
        rows.radii[f.row] = f.hull.radius;
        rows.velocities[f.row] = Vector3::new(120.0 * dir, 0.0, 0.0);
        rows.bases[f.row] = Basis::from_cols(Vector3::new(0.0, 0.0, dir), Vector3::UP, Vector3::new(-dir, 0.0, 0.0));
    }
    let mut bench = Bench::new(rows);
    let steps = (for_s / DT) as usize;
    for step in 0..steps {
        if step % THINK_EVERY == 0 {
            sorted_cells_into(&bench.rows.positions, bench.grid.cell_m, &mut bench.grid.cells);
            bench.field.build(&bench.rows, &bench.bolts, bench.grid.cell_m);
            let ids = &bench.rows.ids;
            bench.field.mark_flight(&bench.rows, flyers.iter().map(|f| &f.brain), |id| {
                ids.iter().position(|&i| i == id).map_or(-1, |r| r as i64)
            });
            for f in &mut flyers {
                f.cmd = civilian_think_every(&mut bench, &mut f.brain, f.row, step as f64 * DT, THINK_EVERY as f64 * DT)
                    .flight;
                let kind = f.brain.current_kind();
                f.run.fled |= kind == i32::from(KIND_RETREAT) && f.brain.describe().state == "shelter";
                f.run.rejoined |= f.run.fled && kind == i32::from(KIND_FOLLOW_PATH);
                f.run.reached |= f.run.rejoined && !f.brain.path.visited.is_empty();
            }
        }
        for f in &mut flyers {
            fly(&mut bench.rows, f.row, &mut f.spin, &f.hull.capability, &f.cmd, DT);
            let at = bench.rows.positions[f.row];
            let skin = surface::nearest_of_row(&bench.rows, 0, at).map_or(f64::INFINITY, |(_, d)| d);
            if step == 0 {
                f.run.start_m = skin;
            }
            f.run.nearest_m = f.run.nearest_m.min(skin);
            if f.brain.current_kind() == i32::from(KIND_RETREAT) {
                f.run.nearest_running_m = f.run.nearest_running_m.min(skin);
            }
        }
    }
    flyers.map(|f| f.run)
}

impl Run {
    fn new() -> Run {
        Run {
            start_m: f64::NAN,
            nearest_running_m: f64::INFINITY,
            nearest_m: f64::INFINITY,
            fled: false,
            rejoined: false,
            reached: false,
        }
    }
}

// One think of the civilian on row `row` at `now_s`, `dt` after its last.
fn civilian_think_every(bench: &mut Bench, brain: &mut Brain, row: usize, now_s: f64, dt: f64) -> Output {
    let id = brain.ship.own_body_id;
    let inputs = Inputs {
        relations: &[relations::FRIENDLY, relations::HOSTILE],
        own_body_id: id,
        now_s,
        dt,
        hull_fraction: 1.0,
        self_id: id,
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
        row,
        &mut bench.scratch,
        &mut bench.keep,
        &inputs,
    )
}

// One physics tick of row `row` under `cmd`: the mains, retros and thrusters at their levels, the turn rate the command
// asks reached at the hull's angular acceleration, the brake against the ship's velocity at its retro's strength.
fn fly(rows: &mut Rows, row: usize, spin: &mut Vector3, cap: &Capability, cmd: &brain_maths::FlightCmd, dt: f64) {
    let basis = rows.bases[row];
    let main = 0.5 * (cmd.main_left + cmd.main_right) * cap.a_main;
    let retro = 0.5 * (cmd.retro_left + cmd.retro_right) * cap.a_retro;
    let body = Vector3::new(
        (f64::from(cmd.strafe_x) * cap.a_rcs_x) as f32,
        (f64::from(cmd.strafe_y) * cap.a_rcs_y) as f32,
        (retro - main) as f32,
    );
    let mut accel = xform(&basis, body);
    let v = rows.velocities[row];
    if cmd.brake && f64::from(length(v)) > 1e-3 {
        accel = scale(normalized(v), -(cap.a_retro.min(f64::from(length(v)) / dt)) as f32);
    }
    rows.velocities[row] = add(v, scale(accel, dt as f32));
    rows.positions[row] = add(rows.positions[row], scale(rows.velocities[row], dt as f32));
    let target = mul_cw(mul_cw(cmd.rot, AXIS_SIGN), cap.rate_max);
    let step = |w: f32, t: f32, alpha: f32| w + (t - w).clamp(-alpha * dt as f32, alpha * dt as f32);
    *spin = Vector3::new(
        step(spin.x, target.x, cap.alpha_max.x),
        step(spin.y, target.y, cap.alpha_max.y),
        step(spin.z, target.z, cap.alpha_max.z),
    );
    let rate = f64::from(length(*spin));
    if rate > 1e-9 {
        rows.bases[row] = (basis * Basis::from_axis_angle(normalized(*spin), (rate * dt) as f32)).orthonormalized();
    }
    rows.angular[row] = xform(&basis, *spin);
}

// A free point the station stands between the shelter and: the way back passes the hull.
fn beyond_the_station() -> Route {
    Route {
        points: vec![[0.0, 0.0, 7000.0]],
        demos: vec![0],
        holds: vec![0.0],
        cruise_mps: 120.0,
        ..Route::default()
    }
}

// A docking lane's entry beyond the station from the shelter, held at (an inbound freighter's way in).
fn lane_entry_beyond_the_station() -> Route {
    Route {
        points: vec![[-3000.0, 0.0, 4500.0]],
        demos: vec![0],
        holds: vec![6.0],
        cruise_mps: 120.0,
        precise: true,
        arrival_m: 100.0,
        faces: vec![Vector3::ZERO],
        spins: vec![Vector3::ZERO],
        ..Route::default()
    }
}

#[test]
fn freighters_fleeing_to_the_station_stop_short_of_it_and_go_round_it_back_to_their_routes() {
    for offset_m in [-150.0, 0.0, 150.0] {
        let runs = fly_run(offset_m, 480.0);
        for (run, (name, hull)) in runs.iter().zip([("skylark", skylark()), ("saturn", saturn())]) {
            let label = format!("{name} {offset_m:+} m: {run:?}");
            assert!(run.fled, "{label}: it runs to the station");
            // Its run ends with the raider out of sight and its panic spent, by then well in toward the station.
            assert!(run.nearest_running_m < 0.5 * run.start_m, "{label}: its run closes on the shelter");
            assert!(run.rejoined && run.reached, "{label}: it takes up its route again and reaches its point");
            assert!(run.nearest_m > hull.radius + pilot::MARGIN_M, "{label}: it never touches the station");
        }
    }
}

#[test]
fn the_stop_speed_lets_a_hull_turn_half_round_and_stop_in_the_room_it_has() {
    // A stop from the speed it gives takes the room by one of its two ways, the retro straight away or a half turn
    // first and then the main engine, each at the counted share, and overruns it by neither.
    let mut slow = saturn();
    slow.capability.rate_max = Vector3::new(0.017, 0.017, 0.023);
    slow.capability.alpha_max = Vector3::new(0.006, 0.006, 0.006);
    for hull in [skylark(), saturn(), slow] {
        let cap = &hull.capability;
        for room in [200.0, 1500.0, 6000.0] {
            let v = steer::stop_speed(cap, room);
            let (a, turn_s) = steer::stop_terms(cap);
            let flipped = v * turn_s + v * v / (2.0 * a);
            let retro = v * v / (2.0 * steer::STOP_SHARE * cap.a_retro);
            let used = flipped.min(retro);
            assert!((used - room).abs() < 1e-6 * room, "room {room}: {used}");
        }
        assert_eq!(steer::stop_speed(&hull.capability, 0.0), 0.0, "no room, no closing");
    }
}
