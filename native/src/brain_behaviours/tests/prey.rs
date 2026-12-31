// Whom raiders attack: a liner or a hauler, however big, and no warship; and in what order: who shoots at them, then the engines
// of what they came to rob, which they leave alone once it cannot move.
use super::super::capital_run::CapitalRun;
use super::*;
use crate::capital_brain::{BrainPoint, POINT_ENGINE};
use crate::prey::Craft;
use crate::rows::ROLE_CIVILIAN;
use crate::v3::{dot, length, normalized, sub};

const LINER: i64 = 700;

// Whom a raider picks with a capital 1.5 km off its side.
fn picked(civilian: bool, raiders_ix: Option<u32>) -> i64 {
    let at = Vector3::new(0.0, 9000.0, 0.0);
    let mut rows = rows_with(&[(RAIDER, 1, at), (LINER, 0, at + Vector3::new(1500.0, 0.0, 0.0))], 300.0, 0.0);
    rows.kinds[2] = 1;
    rows.radii[2] = 300.0;
    let mut bench = Bench::new(rows);
    let spec = CapitalSpec { body: LINER, civilian, ..CapitalSpec::default() };
    bench.field.capitals = vec![(LINER, Arc::new(spec))];
    bench.field.raiders_ix = raiders_ix;
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    brain.wanted_target_id
}

#[test]
fn raiders_attack_a_liner_and_leave_a_warship_alone() {
    assert_eq!(picked(false, None), LINER, "any other pilot takes the warship");
    assert_ne!(picked(false, Some(1)), LINER, "a raider does not");
    assert_eq!(picked(true, Some(1)), LINER, "but a liner is prey");
}

const HAULER: i64 = 500;
const ESCORT: i64 = 600;
const ENGINE: Vector3 = Vector3::new(0.0, 0.0, 60.0);
const GUN: Vector3 = Vector3::new(0.0, 12.0, -30.0);

// A raider at `at` in the frame of a hauler that lies 20 km off the station, its bow to -z, and an escort `escort` off the hauler.
fn raid(at: Vector3, escort: Vector3, stopped: bool) -> (Bench, Vector3) {
    let hauler = Vector3::new(0.0, 20_000.0, 0.0);
    let mut rows = rows_with(&[(RAIDER, 1, hauler + at), (HAULER, 0, hauler), (ESCORT, 0, hauler + escort)], 300.0, 0.0);
    rows.roles[2] = ROLE_CIVILIAN;
    rows.radii[2] = 70.0;
    if at.z < 0.0 {
        // Ahead of it, turned about to face it.
        rows.bases[1] = Basis { rows: [Vector3::new(-1.0, 0.0, 0.0), Vector3::new(0.0, 1.0, 0.0), Vector3::new(0.0, 0.0, -1.0)] };
    }
    let mut bench = Bench::new(rows);
    bench.field.raiders_ix = Some(1);
    let engines = if stopped { vec![] } else { vec![ENGINE] };
    bench.field.crafts = Arc::new(HashMap::from([(HAULER, Craft { engines, guns: vec![GUN], reach_m: 12.0 })]));
    (bench, hauler)
}

// A bolt of `shooter` that passes the raider `miss` m off in a second.
fn shoot(bench: &mut Bench, shooter: i64, miss: f32) {
    let at = bench.rows.positions[1] + Vector3::new(miss, 0.0, 500.0);
    let b = &mut bench.bolts;
    b.ids.push(1);
    b.positions.push(at);
    b.velocities.push(Vector3::new(0.0, 0.0, -500.0));
    b.last_steps.push(Vector3::ZERO);
    b.faction_ix.push(0);
    b.shooters.push(shooter);
    b.kinds.push(0);
    b.radii.push(0.5);
    let (crafts, raiders_ix) = (bench.field.crafts.clone(), bench.field.raiders_ix);
    bench.field.build(&bench.rows, &bench.bolts, bench.grid.cell_m);
    (bench.field.crafts, bench.field.raiders_ix) = (crafts, raiders_ix);
}

fn cease_fire(bench: &mut Bench) {
    bench.bolts = Bolts::default();
    bench.field.build(&bench.rows, &bench.bolts, bench.grid.cell_m);
}

const ASTERN: Vector3 = Vector3::new(0.0, 0.0, 900.0);
const NEARBY: Vector3 = Vector3::new(150.0, 0.0, 800.0);

#[test]
fn a_raider_goes_for_the_hauler_and_not_for_the_escort_beside_it() {
    let (mut bench, _) = raid(ASTERN, NEARBY, false);
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, HAULER);
    // Any other pilot takes the nearer ship, and knows nothing of parts.
    bench.field.raiders_ix = None;
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, ESCORT);
    assert_eq!(brain.part_aimed_at().1, 0.0);
}

#[test]
fn a_shot_that_comes_close_turns_a_raider_on_the_shooter_until_the_fire_stops() {
    let (mut bench, _) = raid(ASTERN, NEARBY, false);
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think(&mut brain, 10.0, 0, NEVER, 12);
    shoot(&mut bench, ESCORT, 8.0);
    bench.think(&mut brain, 11.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, ESCORT, "a near miss counts");
    cease_fire(&mut bench);
    bench.think(&mut brain, 15.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, ESCORT, "a few seconds longer");
    bench.think(&mut brain, 16.5, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, HAULER, "then back to the engines");
    // A shot that passes well clear of it is not at it.
    shoot(&mut bench, ESCORT, 60.0);
    bench.think(&mut brain, 17.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, HAULER);
}

#[test]
fn far_out_a_rolled_shot_or_a_hit_says_who_shoots() {
    let (mut bench, _) = raid(ASTERN, NEARBY, false);
    bench.field.shots_at.insert(RAIDER, (ESCORT, 10.0));
    let lean = |bench: &mut Bench, brain: &mut Brain, now_s: f64| {
        let inputs = Inputs {
            relations: &RAIDER_SEES,
            own_body_id: RAIDER,
            now_s,
            dt: 0.3,
            hull_fraction: 1.0,
            self_id: RAIDER,
            selected_id: 0,
            last_hit_s: NEVER,
            last_bolt_hit_s: NEVER,
            last_attacker_id: 0,
            friendly_fire: false,
            origin: [0.0; 3],
            nearest_k: 12,
            static_k: 0,
            lean: true,
            keep_outs: &[],
            wrecks: &Rows::default(),
            gates: &Rows::default(),
        };
        let mut work = Work { grid: &bench.grid, query: &mut bench.query };
        brain.think(&bench.rows, &bench.bolts, &mut work, &bench.field, 1, &mut bench.scratch, &mut bench.keep, &inputs);
        brain.wanted_target_id
    };
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    assert_eq!(lean(&mut bench, &mut brain, 11.0), ESCORT);
    assert_eq!(lean(&mut bench, &mut brain, 16.0), HAULER);
}

#[test]
fn a_raider_hit_by_a_ship_it_bumped_into_is_not_shot_at() {
    let (mut bench, _) = raid(ASTERN, NEARBY, true);
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    bench.think_shot(&mut brain, 10.0, HAULER, 9.9, NEVER, 12);
    assert_eq!(brain.wanted_target_id, ESCORT, "a stopped hauler that rolled into it");
    bench.think_shot(&mut brain, 10.0, HAULER, 9.9, 9.9, 12);
    assert_eq!(brain.wanted_target_id, HAULER, "one that fires at it");
}

#[test]
fn a_hauler_that_cannot_move_is_left_alone_unless_it_shoots() {
    // The escort is out of sight: nothing else to fight.
    let (mut bench, _) = raid(ASTERN, Vector3::new(9000.0, 0.0, 0.0), true);
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    for objective in ["", "hauler"] {
        brain.ctx.objective_key = objective.to_string();
        let mut names = crate::rows::NameTable::default();
        let hauler = names.intern("hauler");
        bench.rows.names = Some(Arc::new(names));
        bench.rows.name_ids[2] = hauler;
        let out = bench.think(&mut brain, 10.0, 0, NEVER, 12);
        assert_ne!(brain.wanted_target_id, HAULER, "objective {objective:?}");
        assert!(!out.fire);
    }
    // Its guns fire at the raider: it aims at the gun, not at the hull.
    shoot(&mut bench, HAULER, 5.0);
    bench.think(&mut brain, 11.0, 0, NEVER, 12);
    assert_eq!(brain.wanted_target_id, HAULER);
    assert_eq!(brain.part_aimed_at(), (GUN, 12.0));
}

#[test]
fn a_run_at_the_engines_comes_in_from_astern() {
    // From astern it aims at the engine and closes on it.
    let (mut bench, hauler) = raid(Vector3::new(0.0, 0.0, 500.0), Vector3::new(9000.0, 0.0, 0.0), false);
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    let mut fired = false;
    for k in 0..30 {
        fired |= bench.think(&mut brain, 10.0 + 0.1 * f64::from(k), 0, NEVER, 12).fire;
    }
    assert_eq!(brain.part_aimed_at(), (ENGINE, 12.0));
    assert!(fired, "nose on the engine, in range");
    // From ahead the hull is in the way: it holds its fire and flies round to a place astern.
    let (mut bench, _) = raid(Vector3::new(0.0, 0.0, -900.0), Vector3::new(9000.0, 0.0, 0.0), false);
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    for k in 0..30 {
        assert!(!bench.think(&mut brain, 10.0 + 0.1 * f64::from(k), 0, NEVER, 12).fire);
    }
    let goal = brain.attack.goal.expect("somewhere to go");
    assert!(dot(normalized(sub(goal, hauler + ENGINE)), Vector3::new(0.0, 0.0, 1.0)) >= 0.5, "astern of the engine: {goal:?}");
}

#[test]
fn a_liner_is_stopped_by_the_same_rule() {
    let at = Vector3::new(0.0, 9000.0, 0.0);
    let mut rows = rows_with(&[(RAIDER, 1, at + Vector3::new(0.0, 0.0, 1200.0)), (LINER, 0, at)], 300.0, 0.0);
    rows.kinds[2] = 1;
    rows.radii[2] = 300.0;
    let mut bench = Bench::new(rows);
    bench.field.raiders_ix = Some(1);
    let engine = |x: f32, works: bool| BrainPoint {
        at: Vector3::new(x, 0.0, 280.0),
        aim: Vector3::new(x, 0.0, 270.0),
        kind: POINT_ENGINE,
        works,
        half: Vector3::ZERO,
    };
    let mut told = |works: bool| {
        let spec = CapitalSpec { body: LINER, civilian: true, points: vec![engine(-20.0, false), engine(20.0, works)], ..CapitalSpec::default() };
        bench.field.capitals = vec![(LINER, Arc::new(spec))];
        let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
        bench.think(&mut brain, 10.0, 0, NEVER, 12);
        (brain.wanted_target_id, brain.part_aimed_at())
    };
    assert_eq!(told(true), (LINER, (Vector3::new(20.0, 0.0, 280.0), 20.0)), "the engine that still works");
    assert_ne!(told(false).0, LINER, "both gone: it drifts, and is left alone");
}

#[test]
fn two_raiders_on_one_line_slide_apart() {
    let line = Vector3::new(0.0, 0.0, 1.0);
    let (a, b) = (CapitalRun::new(3).aside(line), CapitalRun::new(4).aside(line));
    for way in [a, b] {
        assert!((length(way) - 1.0).abs() < 1e-5 && dot(way, line).abs() < 1e-5, "square to the line: {way:?}");
    }
    assert!(length(sub(a, b)) > 0.3, "not the same way: {a:?} {b:?}");
    assert_eq!(a, CapitalRun::new(3).aside(line), "and always the same for one pilot");
}

// A pilot at `RAIDER`'s row with its main engines shot out, flying at `v`, and a rock of 60 m `ahead` of it.
fn stopped_crew(v: Vector3, ahead: Option<Vector3>) -> Output {
    let at = Vector3::new(0.0, 9000.0, 0.0);
    let mut sky = vec![(RAIDER, 1, at)];
    sky.extend(ahead.map(|to| (HAULER, 0, at + to)));
    let mut rows = rows_with(&sky, 300.0, 0.0);
    rows.velocities[1] = v;
    if ahead.is_some() {
        rows.is_static[2] = true;
        rows.rigid[2] = false;
        rows.radii[2] = 60.0;
    }
    let mut bench = Bench::new(rows);
    bench.field.crafts = Arc::new(HashMap::from([(RAIDER, Craft { reach_m: 12.0, ..Craft::default() })]));
    bench.think(&mut raider_brain(&[KIND_ATTACK, KIND_IDLE]), 10.0, 0, NEVER, 12)
}

#[test]
fn a_crew_without_engines_brakes_and_turns_its_bow_on_its_way_to_do_it() {
    let way = Vector3::new(0.0, 0.0, -80.0);
    assert!(stopped_crew(way, None).flight.brake, "bow on its way: it brakes as it lies");
    assert!(stopped_crew(Vector3::ZERO, None).flight.brake, "and stays put");
    let aside = stopped_crew(Vector3::new(80.0, 0.0, 0.0), None).flight;
    assert!(!aside.brake && aside.rot.y > 0.0, "it turns right, onto its way: {aside:?}");
    assert!(aside.strafe_x < 0.0, "its side thrusters brake meanwhile");
}

#[test]
fn a_crew_without_engines_slides_clear_of_a_rock_while_it_brakes() {
    let way = Vector3::new(0.0, 0.0, -80.0);
    let cmd = stopped_crew(way, Some(Vector3::new(10.0, 0.0, -180.0))).flight;
    assert!(!cmd.brake && cmd.strafe_x < 0.0, "off to the side the rock is not on: {cmd:?}");
    assert!(cmd.retro_left > 0.9 && cmd.main_left == 0.0, "its retros go on braking: {cmd:?}");
    assert!(stopped_crew(way, Some(Vector3::new(0.0, 0.0, 180.0))).flight.brake, "one behind it does not matter");
}

// Whom the raider goes for at `now_s`.
fn errand(bench: &mut Bench, brain: &mut Brain, now_s: f64) -> i64 {
    bench.think(brain, now_s, 0, NEVER, 12);
    brain.wanted_target_id
}

// A raider ordered to attack something far off (`HAULER`, by name), and a warship or a fighter near it.
fn sent_out(warship: bool, orders: u8) -> (Bench, Brain) {
    let at = Vector3::new(0.0, 20_000.0, 0.0);
    let goal = at + Vector3::new(0.0, 0.0, -30_000.0);
    let mut rows = rows_with(&[(RAIDER, 1, at), (HAULER, 0, goal), (LINER, 0, at + Vector3::new(1500.0, 0.0, 0.0))], 300.0, 0.0);
    let mut names = crate::rows::NameTable::default();
    rows.name_ids[2] = names.intern("goal");
    rows.names = Some(Arc::new(names));
    let mut bench = Bench::new(rows);
    if warship {
        bench.rows.kinds[3] = 1;
        bench.rows.radii[3] = 300.0;
        bench.field.capitals = vec![(LINER, Arc::new(CapitalSpec { body: LINER, ..CapitalSpec::default() }))];
    }
    bench.field.raiders_ix = Some(1);
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    brain.ctx.objective_key = "goal".to_string();
    brain.ctx.order = orders;
    (bench, brain)
}

#[test]
fn a_raider_sent_at_something_turns_on_a_ship_that_shoots_at_it_and_goes_back() {
    for warship in [true, false] {
        for orders in [ORDER_ENGAGE_AT_WILL, ORDER_ATTACK_MY_TARGET] {
            let what = format!("warship {warship}, orders {orders}");
            let (mut bench, mut brain) = sent_out(warship, orders);
            let passes_by = warship || orders == ORDER_ATTACK_MY_TARGET;
            assert_eq!(errand(&mut bench, &mut brain, 10.0) != LINER, passes_by, "{what}: nobody shoots");
            let capitals = bench.field.capitals.clone();
            shoot(&mut bench, LINER, 8.0);
            bench.field.capitals = capitals.clone();
            assert_eq!(errand(&mut bench, &mut brain, 11.0), LINER, "{what}: under fire");
            cease_fire(&mut bench);
            (bench.field.capitals, bench.field.raiders_ix) = (capitals, Some(1));
            assert_eq!(errand(&mut bench, &mut brain, 15.0), LINER, "{what}: a few seconds longer");
            assert_eq!(errand(&mut bench, &mut brain, 16.5) != LINER, passes_by, "{what}: the fire is over");
        }
    }
}

#[test]
fn a_raider_in_a_wing_keeps_to_the_target_its_leader_names() {
    let (mut bench, mut brain) = sent_out(false, ORDER_ATTACK_MY_TARGET);
    brain.ctx.leader_target_id = HAULER;
    shoot(&mut bench, LINER, 8.0);
    assert_ne!(errand(&mut bench, &mut brain, 11.0), LINER);
}

#[test]
fn a_warship_too_far_off_to_be_seen_does_not_draw_a_raider_away() {
    let (mut bench, mut brain) = sent_out(true, ORDER_ATTACK_MY_TARGET);
    bench.rows.positions[3] = bench.rows.positions[1] + Vector3::new(12_000.0, 0.0, 0.0);
    let capitals = bench.field.capitals.clone();
    shoot(&mut bench, LINER, 8.0);
    bench.field.capitals = capitals;
    assert_ne!(errand(&mut bench, &mut brain, 11.0), LINER);
}

// A raider sent at a hauler 8 km off that broadcasts nothing, as a stealthy ship does to its enemies.
fn sent_at_a_silent_ship() -> (Bench, Brain) {
    let (mut bench, mut brain) = sent_out(false, ORDER_ENGAGE_AT_WILL);
    let at = bench.rows.positions[1];
    move_row(&mut bench, 2, at + Vector3::new(8000.0, 0.0, 0.0));
    move_row(&mut bench, 3, at + Vector3::new(0.0, 0.0, 40_000.0));
    brain.ctx.objective_key = "goal".to_string();
    (bench, brain)
}

#[test]
fn a_raider_finds_the_ship_it_was_sent_at_though_it_is_silent() {
    let (mut bench, mut brain) = sent_at_a_silent_ship();
    assert_eq!(errand(&mut bench, &mut brain, 10.0), HAULER);
    brain.ctx.objective_key = String::new();
    assert_ne!(errand(&mut bench, &mut brain, 11.0), HAULER, "only the one it was sent at");
    let (mut bench, mut brain) = sent_at_a_silent_ship();
    bench.field.raiders_ix = None;
    assert_ne!(errand(&mut bench, &mut brain, 10.0), HAULER, "any other pilot has to hear it");
    let (mut bench, mut brain) = sent_at_a_silent_ship();
    bench.rows.flags[2] = crate::rows::FLAG_TIER;
    assert_eq!(errand(&mut bench, &mut brain, 10.0), HAULER, "far from the player too");
    let (mut bench, mut brain) = sent_at_a_silent_ship();
    bench.rows.flags[2] = 0;
    assert_ne!(errand(&mut bench, &mut brain, 10.0), HAULER, "nor one that is out of play");
}

#[test]
fn the_guns_of_a_stopped_hauler_that_shoots_at_one_raider_are_every_raiders_business() {
    let away = Vector3::new(9000.0, 0.0, 0.0);
    let (mut bench, _) = raid(ASTERN, away, true);
    let mut shot_at = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    shoot(&mut bench, HAULER, 5.0);
    bench.think(&mut shot_at, 10.0, 0, NEVER, 12);
    let mark = |bench: &mut Bench, now_s: f64| bench.field.mark_raid_foes(now_s, std::iter::once(&shot_at), |_| 1);
    // Nobody shoots at this one.
    cease_fire(&mut bench);
    let mut mate = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    assert_ne!(errand(&mut bench, &mut mate, 10.5), HAULER, "it knows of no shooter");
    mark(&mut bench, 10.5);
    assert_eq!(errand(&mut bench, &mut mate, 10.5), HAULER);
    assert_eq!(mate.part_aimed_at(), (GUN, 12.0), "at the gun, not at the hull");
    // With its last gun out there is nothing left to silence.
    bench.field.crafts = Arc::new(HashMap::from([(HAULER, Craft { reach_m: 12.0, ..Craft::default() })]));
    assert_ne!(errand(&mut bench, &mut mate, 10.6), HAULER);
    // The marks end with the fire.
    mark(&mut bench, 30.0);
    assert!(bench.field.raid_foes.is_empty());
}

#[test]
fn the_guns_of_a_stopped_hauler_do_not_outrank_a_fighter_near_by() {
    let (mut bench, _) = raid(ASTERN, NEARBY, true);
    bench.field.raid_foes = vec![HAULER];
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    assert_eq!(errand(&mut bench, &mut brain, 10.0), ESCORT);
}

#[test]
fn a_raider_circles_the_ship_it_has_stopped_and_does_not_drift_off() {
    for start in [ASTERN, Vector3::new(4000.0, 300.0, 0.0), Vector3::new(1.0, 0.0, 0.0)] {
        let (mut bench, hauler) = raid(start, Vector3::new(19_000.0, 0.0, 0.0), true);
        let mut names = crate::rows::NameTable::default();
        bench.rows.name_ids[2] = names.intern("hauler");
        bench.rows.names = Some(Arc::new(names));
        let drift = Vector3::new(0.0, 0.0, -50.0);
        bench.rows.velocities[2] = drift;
        let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
        brain.ctx.objective_key = "hauler".to_string();
        let (dt, mut sides) = (0.1_f32, [false; 2]);
        let mut first = None;
        for k in 0..1800_u16 {
            let out = bench.think(&mut brain, 10.0 + 0.1 * f64::from(k), 0, NEVER, 12);
            assert!(!out.fire);
            assert!(brain.has_desired_velocity, "it flies somewhere");
            let v = brain.desired_velocity;
            bench.rows.velocities[1] = v;
            let at = bench.rows.positions[1] + v * dt;
            let prize = hauler + drift * (0.1 * f32::from(k + 1));
            bench.rows.positions[2] = prize;
            move_row(&mut bench, 1, at);
            if k > 600 {
                let off = sub(at, prize);
                let m = length(off);
                assert!((600.0..1300.0).contains(&m), "{start:?}: {m} m off after {k} looks");
                let from = *first.get_or_insert(off);
                sides[usize::from(dot(from, off) < 0.0)] = true;
            }
        }
        assert_eq!(sides, [true; 2], "{start:?}: round it, not beside it");
    }
}
