// The ways ships used to fly into big hulls, each flown out: a hull that swings round, one a slow ship cannot stop short of, a
// drum that goes with its ship, and the pieces of a wreck.
use super::*;
use crate::v3::{AXIS_SIGN, col_a, col_b, col_c, cross, normalized, rotated, scale, sub, xform};

const DT: f64 = 1.0 / 60.0;
const DRUM: i64 = 101;
// The hull: 100 m across and 1,600 m long.
const HALF_Z: f64 = 800.0;

// A pilot on its way past the hull or a wreck's piece, thinking and flying for `seconds` while the hull turns at `spin` (rad/s, World).
pub(super) struct Flight {
    pub(super) bench: Bench,
    pub(super) brain: Brain,
    pub(super) spin: Vector3,
    pub(super) seconds: f64,
    // The least distance to the craft beside it, if there is one.
    mate_m: f64,
}

fn pilot_to(to: Vector3, mps: f64, cap: Capability) -> Brain {
    let mut brain = raider_brain(&[KIND_FOLLOW_PATH, KIND_IDLE]);
    brain.ship.capability = cap;
    brain.ctx.route = Some(Route {
        points: vec![[f64::from(to.x), f64::from(to.y), f64::from(to.z)]],
        demos: vec![0],
        holds: vec![0.0],
        cruise_mps: mps,
        ..Route::default()
    });
    brain
}

// A hauler: weak engines, and seconds to turn its nose.
pub(super) fn hauler() -> Capability {
    Capability {
        a_main: 5.0,
        a_retro: 3.0,
        a_rcs_x: 1.0,
        a_rcs_y: 1.0,
        rate_max: Vector3::new(0.2, 0.2, 0.3),
        alpha_max: Vector3::new(0.2, 0.2, 0.3),
    }
}

fn nose_along(v: Vector3) -> Basis {
    let z = scale(normalized(v), -1.0);
    let x = normalized(cross(Vector3::UP, z));
    Basis::from_cols(x, cross(z, x), z)
}

// `b` turned for `dt` s at `spin`, rad/s in the World's axes.
fn turned(b: &Basis, spin: Vector3, dt: f32) -> Basis {
    let rate = spin.length();
    let turn = |axis: Vector3| rotated(axis, scale(spin, 1.0 / rate), rate * dt);
    Basis::from_cols(turn(col_a(b)), turn(col_b(b)), turn(col_c(b)))
}

pub(super) fn flight(from: Vector3, velocity: Vector3, to: Vector3, cap: Capability) -> Flight {
    let mut bench = Bench::new(rows_with(&[(RAIDER, 1, from)], HALF_Z, 0.0));
    bench.rows.velocities[1] = velocity;
    bench.rows.bases[1] = nose_along(velocity);
    Flight { bench, brain: pilot_to(to, f64::from(velocity.length()), cap), spin: Vector3::ZERO, seconds: 12.0, mate_m: f64::INFINITY }
}

impl Flight {
    // The least distance to the hull and the wreck's piece, and where the pilot ended.
    pub(super) fn fly(&mut self) -> (f64, Vector3) {
        let mut least = f64::INFINITY;
        let cap = self.brain.ship.capability;
        for t in 0..(self.seconds / DT) as i32 {
            self.bench.rows.angular[0] = self.spin;
            let cmd = self.bench.think(&mut self.brain, f64::from(t) * DT, 0, NEVER, 16).flight;
            let rows = &mut self.bench.rows;
            let dt = DT as f32;
            if self.spin.length() > 0.0 {
                rows.bases[0] = turned(&rows.bases[0], self.spin, dt);
            }
            let b = rows.bases[1];
            let push = Vector3::new(
                cmd.strafe_x * cap.a_rcs_x as f32,
                cmd.strafe_y * cap.a_rcs_y as f32,
                (cmd.retro_left * cap.a_retro - cmd.main_left * cap.a_main) as f32,
            );
            rows.velocities[1] += xform(&b, push) * dt;
            let w = Vector3::new(cmd.rot.x * cap.rate_max.x, cmd.rot.y * cap.rate_max.y, cmd.rot.z * cap.rate_max.z) * AXIS_SIGN;
            if w.length() > 1e-6 {
                rows.bases[1] = turned(&b, xform(&b, w), dt);
            }
            let at = rows.positions[1] + rows.velocities[1] * dt;
            move_row(&mut self.bench, 1, at);
            // A craft beside it flies straight on.
            if self.bench.rows.positions.len() > 2 {
                let mate = self.bench.rows.positions[2] + self.bench.rows.velocities[2] * dt;
                move_row(&mut self.bench, 2, mate);
                self.mate_m = self.mate_m.min(f64::from((mate - at).length()));
            }
            for (rows, j) in [(&self.bench.rows, 0), (&self.bench.wrecks, 0), (&self.bench.gates, 0)] {
                if let Some((_, d)) = surface::nearest_of_row(rows, j, at) {
                    least = least.min(d);
                }
            }
        }
        (least, self.bench.rows.positions[1])
    }
}

#[test]
fn a_hull_that_swings_round_does_not_catch_a_ship_that_passes_it() {
    // Past the flank, 100 to 450 m off, while the hull yaws at 20 degrees a second: its ends come round at 280 m/s.
    for (off, along) in [(150.0, 1400.0), (150.0, 700.0), (150.0, 300.0), (300.0, 1000.0), (300.0, 300.0), (500.0, 700.0), (500.0, -100.0)] {
        let mut f = flight(Vector3::new(off, 0.0, along), Vector3::new(0.0, 0.0, -120.0), Vector3::new(off, 0.0, -9000.0), capability());
        f.spin = Vector3::new(0.0, -0.35, 0.0);
        let (least, _) = f.fly();
        assert!(least > 30.0, "{off} m off, {along} m along it: the hull came within {least:.0} m");
    }
}

#[test]
fn the_way_out_does_not_lead_into_a_wingmate() {
    let v = Vector3::new(0.0, 0.0, -120.0);
    for (off, along) in [(150.0, 1400.0), (150.0, 700.0), (150.0, 300.0), (300.0, 300.0), (500.0, -100.0)] {
        let from = Vector3::new(off, 0.0, along);
        let passing = |mate: Option<Vector3>, seconds: f64| {
            let mut f = flight(from, v, Vector3::new(off, 0.0, -9000.0), capability());
            if let Some(beside) = mate {
                f.bench = Bench::new(rows_with(&[(RAIDER, 1, from), (RAIDER + 1, 1, from + beside)], HALF_Z, 0.0));
                f.bench.rows.velocities[1] = v;
                f.bench.rows.velocities[2] = v;
                f.bench.rows.bases[1] = nose_along(v);
            }
            f.spin = Vector3::new(0.0, -0.35, 0.0);
            f.seconds = seconds;
            f
        };
        // Alone it leaves its way to this side; the wingmate then flies 45 m off on just that side.
        let aside = (1..=24).map(|k| {
            let seconds = 0.5 * f64::from(k);
            sub(passing(None, seconds).fly().1, from + v * seconds as f32)
        });
        let aside = aside.into_iter().find(|to| to.length() > 20.0).expect("it gets out of the way");
        let mut f = passing(Some(scale(normalized(aside), 45.0)), 12.0);
        let (least, _) = f.fly();
        assert!(least > 15.0, "{off} m off, {along} m along the hull: it came within {least:.0} m");
        assert!(f.mate_m > 20.0, "{off} m off, {along} m along the hull: the two came within {:.0} m", f.mate_m);
    }
}

#[test]
fn a_still_hull_is_left_to_avoidance() {
    let mut f = flight(Vector3::new(300.0, 0.0, 700.0), Vector3::new(0.0, 0.0, -120.0), Vector3::new(300.0, 0.0, -9000.0), capability());
    for t in 0..60 {
        f.bench.think(&mut f.brain, f64::from(t) * DT, 0, NEVER, 16);
        assert!(!f.brain.way_out.is_on(), "it passes clear of the hull");
    }
    // Straight at the flank from 900 m: a nimble ship can still stop, so its run goes on as avoidance lets it.
    let mut f = flight(Vector3::new(900.0, 0.0, 0.0), Vector3::new(-150.0, 0.0, 0.0), Vector3::new(-9000.0, 0.0, 0.0), capability());
    f.bench.think(&mut f.brain, 0.0, 0, NEVER, 16);
    assert!(!f.brain.way_out.is_on(), "it can stop or turn off by itself");
}

#[test]
fn a_ship_that_touches_the_hull_already_has_no_way_out_to_choose() {
    // As one in its launch bay: every way begins at the skin, so none is better than another, however hard it stops.
    let mut f = flight(Vector3::new(52.0, 0.0, 300.0), Vector3::new(-30.0, 0.0, 0.0), Vector3::new(-9000.0, 0.0, 300.0), capability());
    for t in 0..30 {
        f.bench.think(&mut f.brain, f64::from(t) * DT, 0, NEVER, 16);
        assert!(!f.brain.way_out.is_on(), "it is not pushed anywhere");
    }
}

#[test]
fn a_ship_that_cannot_stop_goes_round_the_hull() {
    // At 150 m/s a hauler needs over 3 km to stop, and the hull lies across its way.
    for off in [0.0, 300.0] {
        let from = Vector3::new(2600.0, 0.0, off);
        let mut f = flight(from, Vector3::new(-150.0, 0.0, 0.0), Vector3::new(-9000.0, 0.0, off), hauler());
        f.seconds = 30.0;
        let (least, end) = f.fly();
        assert!(least > 8.0, "it came within {least:.0} m, {off} m off the middle");
        assert!(end.x < 0.0, "it went by, not back: {end:?}");
    }
}

#[test]
fn a_hull_seen_from_afar_serves_the_way_out_alone() {
    // Avoidance, the formation and the fire lane read the contacts: a hull beyond the sensors among them would bend a fast ship's way too early.
    for (off, near) in [(5400.0, false), (1500.0, true)] {
        let mut f = flight(Vector3::new(off, 0.0, 0.0), Vector3::new(-600.0, 0.0, 0.0), Vector3::new(-9000.0, 0.0, 0.0), hauler());
        f.bench.think(&mut f.brain, 0.0, 0, NEVER, 16);
        assert_eq!(f.bench.scratch.contacts.contains(&0), near, "{off} m off: a contact");
        assert!(f.bench.scratch.far_hulls.contains(&0), "{off} m off: its way out knows it");
    }
}

#[test]
fn a_piece_of_a_wreck_is_flown_round() {
    let mut f = flight(Vector3::new(3000.0, 0.0, 0.0), Vector3::new(0.0, 0.0, -120.0), Vector3::new(3000.0, 0.0, -9000.0), capability());
    f.bench.wrecks = rows_with(&[], 60.0, 0.0);
    f.bench.wrecks.positions[0] = Vector3::new(3010.0, 5.0, -700.0);
    let (least, end) = f.fly();
    assert!(least > 8.0, "it came within {least:.0} m of the piece");
    assert!(end.z < -900.0, "and went on: {end:?}");
}

// The hull with a drum of its own row round it, both at `hull_v`; the drum's row has no motion, as the scan reads it.
fn with_drum(f: &mut Flight, hull_v: Vector3, turns: bool) {
    let rows = &mut f.bench.rows;
    // An arm of the drum: 40 m wide, from 200 to 300 m off the axis, at the hull's middle.
    let arm = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 250.0, 0.0, 20.0, 50.0, 60.0];
    let mut drum = surface::from_packed(&arm, 0.0);
    drum.named_by = STATION;
    drum.turns = turns;
    let mut map = rows.surfaces.as_deref().cloned().unwrap_or_default();
    map.insert(DRUM, Arc::new(drum));
    rows.surfaces = Some(Arc::new(map));
    let more = rows_with(&[], HALF_Z, 0.0);
    rows.extend_from(&more);
    let last = rows.ids.len() - 1;
    (rows.ids[last], rows.body_ids[last]) = (DRUM, DRUM);
    rows.velocities[0] = hull_v;
    rows.index_ids();
    rows.mark_carried(|body| (body == STATION).then_some(0));
    let at = rows.positions[1];
    move_row(&mut f.bench, 1, at);
}

#[test]
fn a_drum_goes_with_its_ship() {
    // Side by side at 120 m/s, 150 m off the drum's arm: nothing closes.
    let v = Vector3::new(0.0, 0.0, -120.0);
    let mut f = flight(Vector3::new(0.0, 450.0, 200.0), v, Vector3::new(0.0, 450.0, -90_000.0), capability());
    with_drum(&mut f, v, false);
    assert_eq!(f.bench.rows.moves_at(2), v, "the drum's row moves at its ship's speed");
    f.bench.think(&mut f.brain, 0.0, 0, NEVER, 16);
    assert!(!f.brain.avoiding, "beside a ship at its own speed there is nothing to avoid");
    // The same ship at rest beside the moving one, ahead of the arm and in its way: the arm comes at it.
    let mut f = flight(Vector3::new(0.0, 250.0, -260.0), Vector3::new(0.0, 0.0, -1.0), Vector3::new(0.0, 250.0, -300.0), capability());
    with_drum(&mut f, v, false);
    f.bench.think(&mut f.brain, 0.0, 0, NEVER, 16);
    assert!(f.brain.avoiding_urgent, "a drum that comes at the ship is a threat");
}

#[test]
fn a_ship_keeps_off_the_whole_ring_a_drum_sweeps() {
    // Through the ring opposite the arm, where nothing is at this moment.
    let way = Vector3::new(0.0, 0.0, -100.0);
    for (turns, off) in [(false, false), (true, true)] {
        let mut f = flight(Vector3::new(0.0, -250.0, 300.0), way, Vector3::new(0.0, -250.0, -9000.0), capability());
        with_drum(&mut f, Vector3::ZERO, turns);
        f.bench.think(&mut f.brain, 0.0, 0, NEVER, 16);
        assert_eq!(f.brain.avoiding, off, "turning: {turns}");
    }
}

#[test]
fn a_hauler_in_a_tight_turn_lights_its_mains_only_once_they_push_it_clear() {
    // 700 m off the flank at 60 m/s; it has begun to turn its nose aside, up or down.
    let mains = |nose: Vector3| {
        let mut f = flight(Vector3::new(700.0, 0.0, 0.0), Vector3::new(-60.0, 0.0, 0.0), Vector3::new(-9000.0, 0.0, 0.0), hauler());
        f.bench.rows.bases[1] = nose_along(nose);
        let cmd = f.bench.think(&mut f.brain, 0.0, 0, NEVER, 16).flight;
        assert!(f.brain.side.tight(0.0), "it hardly gets round");
        cmd.main_left
    };
    let aside = |by: f32| [mains(Vector3::new(by, 1.0, 0.0)), mains(Vector3::new(by, -1.0, 0.0))];
    assert_eq!(aside(-1.2), [0.0; 2], "half at the hull still");
    assert!(aside(1.0).iter().any(|&m| m > 0.0), "past square to it");
}

// A freighter that goes round a hull turns as hard as it can and still seems to meet it for a while.
#[test]
fn a_ship_that_goes_round_is_left_to_it_unless_the_hull_swings() {
    use super::super::way_out::{Around, Body, WayOut, Wish};
    let mut ship = Ship { capability: capability(), radius: 20.0, ..Ship::default() };
    (ship.capability.a_main, ship.capability.a_rcs_x, ship.capability.a_rcs_y) = (6.0, 2.0, 2.0);
    let body = Body { now_s: 0.0, position: Vector3::new(350.0, 0.0, 0.0), basis: Basis::IDENTITY, velocity: Vector3::new(-60.0, 0.0, 0.0) };
    let takes_over = |goes_round: bool, spin: f32| {
        let mut rows = rows_with(&[], HALF_Z, 0.0);
        rows.angular[0] = Vector3::new(0.0, spin, 0.0);
        let wish = Wish { velocity: Vector3::new(-30.0, 50.0, 0.0), all_out: !goes_round, goes_round, alone: false, home: None };
        WayOut::default().steer(&Around::hulls(&rows, &[0], &[]), &body, &ship, &wish).is_some()
    };
    assert!(takes_over(false, 0.0), "one that only stops is on its way into it");
    assert!(!takes_over(true, 0.0), "one that goes round a hull that lies still keeps to its turn");
    assert!(takes_over(true, 0.1), "one that goes round a hull that swings gets out of its way");
}

#[test]
#[ignore = "a measurement"]
fn way_out_cost() {
    // A hull of 80 boxes, as a big capital has, turning at 20 degrees a second, and a pilot 200 m off its flank.
    let mut packed = Vec::new();
    for k in 0..80 {
        let along = -790.0 + 20.0 * f64::from(k);
        packed.extend([0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, along, 50.0, 50.0, 10.0]);
    }
    for (label, spin, off) in [("a still hull", 0.0, 250.0), ("a turn that passes", 0.35, 250.0), ("a way out", -0.35, 250.0), ("far off", -0.35, 2500.0)] {
        let mut f = flight(Vector3::new(off, 0.0, 300.0), Vector3::new(0.0, 0.0, -120.0), Vector3::new(off, 0.0, -9000.0), capability());
        let map = HashMap::from([(STATION, Arc::new(surface::from_packed(&packed, 0.0)))]);
        f.bench.rows.surfaces = Some(Arc::new(map));
        f.bench.rows.angular[0] = Vector3::new(0.0, spin, 0.0);
        f.bench.rows.radii[0] = 810.0;
        let mut spent = [0.0; 2];
        let mut looks = 0;
        for t in 0..20_000 {
            f.brain.way_out = Default::default();
            let started = std::time::Instant::now();
            f.bench.think(&mut f.brain, f64::from(t) * DT, 0, NEVER, 16);
            spent[0] += started.elapsed().as_secs_f64();
            looks += i32::from(f.brain.way_out.is_on());
            // The same think between two looks.
            let started = std::time::Instant::now();
            f.bench.think(&mut f.brain, f64::from(t) * DT, 0, NEVER, 16);
            spent[1] += started.elapsed().as_secs_f64();
        }
        println!("COST {label}: a think that looks {:.1} us, one that does not {:.1} us, on in {looks}", spent[0] * 50.0, spent[1] * 50.0);
    }
}
