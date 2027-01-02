// The capital brain (M10-T16, D12.10): its states, its target and aim, its attitude and its stagger, on hand-made rows
// (test builds only, outside the kernel's engine-free guard).
use std::collections::HashMap;

use super::*;
use crate::capital_helm::{Helm, HelmSpec};
use crate::relations::FRIENDLY;
use crate::rows::{FLAG_HULL_ACTIVE, FLAG_RIGID, ROLE_SURFACE, Surface};
use crate::surface::from_packed;
use crate::v3::{dot, length, normalized};

mod breaking_off;
mod hunting;
mod on_post;
mod stations;
mod stealth;
mod withdraw;

const LIVE: u32 = FLAG_RIGID | FLAG_HULL_ACTIVE;

fn v(x: f32, y: f32, z: f32) -> Vector3 {
    Vector3::new(x, y, z)
}

// One capital row per (body, position, faction); body ids double as marker ids. Each has `hull()` as its surface.
fn rows_of(ships: &[(i64, Vector3, u32)]) -> Rows {
    let mut rows = Rows::default();
    let mut surfaces = HashMap::new();
    for &(body, at, faction) in ships {
        rows.body_ids.push(body);
        rows.ids.push(body);
        rows.faction_ix.push(faction);
        rows.positions.push(at);
        rows.velocities.push(Vector3::ZERO);
        rows.bases.push(Basis::IDENTITY);
        rows.angular.push(Vector3::ZERO);
        rows.radii.push(200.0);
        rows.kinds.push(KIND_CAPITAL);
        rows.flags.push(LIVE);
        rows.hull_ids.push(body + 1000);
        rows.handles.push(body);
        rows.rigid.push(true);
        rows.is_static.push(false);
        rows.is_mine.push(false);
        rows.hull_fraction.push(1.0);
        rows.target_ids.push(-1);
        rows.reach.push(0.0);
        rows.name_ids.push(0);
        rows.roles.push(ROLE_SURFACE);
        surfaces.insert(body, Arc::new(hull()));
    }
    rows.node_count = ships.len();
    rows.surfaces = Some(Arc::new(surfaces));
    rows.id_rows = rows.ids.iter().enumerate().map(|(r, &id)| (id, r as u32)).collect();
    rows.id_rows.sort();
    rows
}

// A long box along z (half extents 20 x 10 x 200).
fn hull() -> Surface {
    from_packed(&[0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 20.0, 10.0, 200.0], 0.0)
}

fn mount(at: Vector3, axis: Vector3, half_deg: f32, dps: f64, range_m: f64, kind: u8, role: u8) -> BrainMount {
    BrainMount {
        at,
        aim: at,
        axis: normalized(axis),
        cos_half: half_deg.to_radians().cos(),
        dps,
        range_m,
        kind,
        role,
        works: true,
        dry: false,
    }
}

// A broadside ship: four turrets on each flank (their cones round +-x), 10 dps each, 6 km.
fn broadside(body: i64) -> CapitalSpec {
    let mut mounts = Vec::new();
    for z in [-150.0, -50.0, 50.0, 150.0] {
        mounts.push(mount(v(21.0, 0.0, z), v(1.0, 0.0, 0.0), 85.0, 10.0, 6000.0, MOUNT_TURRET, ROLE_AC));
        mounts.push(mount(v(-21.0, 0.0, z), v(-1.0, 0.0, 0.0), 85.0, 10.0, 6000.0, MOUNT_TURRET, ROLE_AC));
    }
    spec(body, mounts)
}

// A ship whose main weapons are fixed bow guns, 8 deg gimbals, 7 km, beside a light turret on each flank.
fn bow_guns(body: i64) -> CapitalSpec {
    let mut mounts = vec![
        mount(v(5.0, 0.0, -201.0), v(0.0, 0.0, -1.0), 8.0, 40.0, 7000.0, MOUNT_FIXED, ROLE_AC),
        mount(v(-5.0, 0.0, -201.0), v(0.0, 0.0, -1.0), 8.0, 40.0, 7000.0, MOUNT_FIXED, ROLE_AC),
    ];
    mounts.push(mount(v(21.0, 0.0, 0.0), v(1.0, 0.0, 0.0), 85.0, 5.0, 3000.0, MOUNT_TURRET, ROLE_AF));
    mounts.push(mount(v(-21.0, 0.0, 0.0), v(-1.0, 0.0, 0.0), 85.0, 5.0, 3000.0, MOUNT_TURRET, ROLE_AF));
    spec(body, mounts)
}

fn spec(body: i64, mounts: Vec<BrainMount>) -> CapitalSpec {
    CapitalSpec {
        body,
        helm: HelmSpec::default(),
        hull_max: 30000.0,
        value: 2.0,
        doctrine: Doctrine::default(),
        carrier: false,
        bow_on: false,
        civilian: false,
        hunts_m: 0.0,
        mounts,
        points: parts(),
        solid: false,
    }
}

// The test hull's parts: an engine cluster on its stern, the reactor amidships, a bow and a stern section.
fn parts() -> Vec<BrainPoint> {
    let part = |at: Vector3, kind: u8, half: Vector3| BrainPoint {
        at,
        aim: at,
        kind,
        works: true,
        half,
    };
    vec![
        part(v(0.0, 0.0, 195.0), POINT_ENGINE, v(20.0, 10.0, 10.0)),
        part(v(0.0, 0.0, 0.0), POINT_REACTOR, v(20.0, 10.0, 40.0)),
        part(v(0.0, 0.0, -120.0), POINT_SECTION, v(20.0, 10.0, 80.0)),
        part(v(0.0, 0.0, 120.0), POINT_SECTION, v(20.0, 10.0, 80.0)),
    ]
}

fn entry(spec: CapitalSpec, ordinal: i64) -> Entry {
    Entry {
        stamp: 1,
        ordinal,
        age: 0,
        spec: Arc::new(spec),
        status: Status {
            engines_live: 1,
            engines_total: 1,
            ..Default::default()
        },
        memory: Memory::default(),
        helm: Helm::default(),
    }
}

// Factions 0 and 1 at war.
fn job(entries: Vec<Entry>) -> CapitalJob {
    CapitalJob {
        fields: Vec::new(),
        gates: Default::default(),
        points: Default::default(),
        entries,
        relations: Arc::new(Relations::new(2, &[FRIENDLY, HOSTILE, HOSTILE, FRIENDLY]).expect("two sides at war")),
        tuning: Tuning::default(),
        rest: Vector3::ZERO,
        answers: Vec::new(),
        raiders_ix: None,
        friendly_fire: true,
        guns: Vec::new(),
        struck_by: Vec::new(),
        think_ns: 0,
    }
}

fn row_of(rows: &Rows) -> impl Fn(i64) -> i64 + '_ {
    move |body| rows.body_ids.iter().position(|&b| b == body).map_or(-1, |r| r as i64)
}

// Thinks the job's capitals on their next beat (an entry with ordinal 0 thinks; one off the beat does not) and returns
// the answers.
fn think(job: &mut CapitalJob, rows: &Rows) -> Vec<Answer> {
    for e in job.entries.iter_mut() {
        e.age += 12;
    }
    think_all(job, rows, row_of(rows), [0.0; 3], &Grid::default());
    job.answers.clone()
}

// The answers' memories back into the entries, as the join does.
fn settle(job: &mut CapitalJob) {
    for a in job.answers.clone() {
        if let Some(e) = job.entries.iter_mut().find(|e| e.spec.body == a.body) {
            e.memory = a.memory.clone();
        }
    }
}

#[test]
fn a_far_hostile_capital_is_approached_bow_on() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(20000.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.memory.state, STATE_APPROACH);
    assert_eq!(a.order, 2, "its heavy weapons take the target");
    let (heading, velocity) = a.helm.map(|c| (c.heading, c.velocity)).expect("it steers");
    assert!(dot(heading, v(1.0, 0.0, 0.0)) > 0.99, "bow on toward the target");
    assert!(velocity.x > 30.0, "closing at its approach speed");
}

#[test]
fn in_range_a_turret_ship_turns_broadside() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.memory.state, STATE_ENGAGE);
    // Its flank (or the quarter beside it, where the same four turrets bear and the turn is shorter) to the target.
    let side = attitude::DIRECTIONS[usize::from(a.memory.attitude)];
    assert!(side.x.abs() > 0.5 && side.y == 0.0, "a flank's attitude (got {})", a.memory.attitude);
    let (heading, _) = a.helm.map(|c| (c.heading, c.velocity)).unwrap();
    assert!(dot(heading, v(0.0, 0.0, -1.0)) < 0.8, "the bow turned off the target: {heading:?}");
    // Already abeam, it holds there.
    let mut j = job(vec![entry(broadside(1), 0)]);
    let abeam = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    assert_eq!(think(&mut j, &abeam)[0].memory.attitude, 1, "the target abeam to starboard");
}

#[test]
fn of_a_flank_and_its_mirror_it_takes_the_nearer() {
    let mut j = job(vec![entry(broadside(1), 0)]);
    let port = rows_of(&[(1, Vector3::ZERO, 0), (2, v(-4000.0, 0.0, 0.0), 1)]);
    assert_eq!(think(&mut j, &port)[0].memory.attitude, 2, "abeam to port: no half turn to bring the other flank round");
}

#[test]
fn in_range_a_bow_gun_ship_points_its_bow() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(bow_guns(1), 0)]);
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.memory.state, STATE_ENGAGE);
    assert_eq!(a.memory.attitude, 0, "bow-on");
    let (heading, _) = a.helm.map(|c| (c.heading, c.velocity)).unwrap();
    assert!(dot(heading, v(1.0, 0.0, 0.0)) > 0.99);
}

#[test]
fn opening_out_from_one_that_comes_after_it_is_no_race() {
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(2500.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(bow_guns(1), 0)]);
    rows.velocities[1] = v(-300.0, 0.0, 0.0);
    let c = think(&mut j, &rows)[0].helm.expect("it steers");
    assert!((f64::from(c.velocity.x) + j.tuning.leave_mps).abs() < 0.01, "away at its pace to a way out: {:?}", c.velocity);
    rows.velocities[1] = v(300.0, 0.0, 0.0);
    let c = think(&mut j, &rows)[0].helm.expect("it steers");
    assert!(c.velocity.x > 200.0, "one that runs is followed: {:?}", c.velocity);
}

// The broadside ship with a pod gun locked ahead on each side of the bow, weaker than its flanks, asking to fight bow-on.
fn pods(body: i64) -> CapitalSpec {
    let mut s = broadside(body);
    for (x, y) in [(-15.0, -3.0), (15.0, 3.0)] {
        s.mounts.push(mount(v(x, y, -201.0), v(0.0, 0.0, -1.0), 0.0, 5.0, 6000.0, MOUNT_BEAM, ROLE_AC));
    }
    s.bow_on = true;
    s
}

#[test]
fn a_hull_that_asks_fights_bow_on_though_its_flanks_bear_more() {
    for at in [v(4000.0, 0.0, 0.0), v(0.0, 900.0, 4000.0), v(300.0, 0.0, -4100.0)] {
        let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, at, 1)]);
        let mut j = job(vec![entry(pods(1), 0)]);
        j.entries[0].memory.attitude = 1; // it held a flank to it
        let a = &think(&mut j, &rows)[0];
        assert_eq!(a.memory.state, STATE_ENGAGE);
        assert_eq!(a.memory.attitude, 0, "bow-on");
        let c = a.helm.expect("it steers");
        assert!(dot(c.heading, normalized(at)) > 0.999_999, "the bow straight at it: {:?}", c.heading);
        assert_eq!(c.up, Vector3::ZERO, "the roll left alone");
    }
}

#[test]
fn a_bow_on_hull_leads_a_crossing_target_by_what_its_helm_trails() {
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1)]);
    rows.velocities[1] = v(40.0, 0.0, 0.0);
    let mut s = pods(1);
    s.helm.cap.alpha_max = v(0.002, 0.002, 0.002);
    let mut j = job(vec![entry(s.clone(), 0)]);
    let c = think(&mut j, &rows)[0].helm.expect("it steers");
    let lead = libm::atan2(f64::from(c.heading.x), f64::from(-c.heading.z));
    let trail = crate::capital_helm::trails_by(&s.helm, 0.01);
    assert!((lead - trail).abs() < 1e-5 && lead > 0.04, "ahead of it, the way it goes: {lead} against {trail}");
    assert_eq!(c.heading.y, 0.0);
    rows.velocities[0] = v(40.0, 0.0, 0.0); // keeping pace with it there is nothing to lead
    let c = think(&mut j, &rows)[0].helm.expect("it steers");
    assert_eq!(c.heading, v(0.0, 0.0, -1.0));
}

// A ship whose main guns are locked ahead on pods hanging 116 and 131 m below its middle.
fn hung_low(body: i64) -> CapitalSpec {
    let mut mounts = Vec::new();
    for (x, y) in [(324.0, -131.0), (-324.0, -131.0), (324.0, -116.0), (-324.0, -116.0)] {
        mounts.push(mount(v(x, y, -73.0), v(0.0, 0.0, -1.0), 0.0, 12.0, 6000.0, MOUNT_FIXED, ROLE_AC));
    }
    spec(body, mounts)
}

// How far the line of guns `height` m over the middle of a ship at rest with its bow on `heading`, its top nearest the World's
// up, passes over a target at `at`, m.
fn passes_over(heading: Vector3, at: Vector3, height: f32) -> f32 {
    let top = normalized(v(-heading.y * heading.x, 1.0 - heading.y * heading.y, -heading.y * heading.z));
    height - dot(at, top)
}

#[test]
fn guns_locked_ahead_below_the_middle_have_the_bow_pitched_up_until_their_line_meets_the_target() {
    let mut pitches = Vec::new();
    for at in [v(0.0, 0.0, -4000.0), v(0.0, 0.0, -2000.0), v(3000.0, 0.0, -2600.0), v(0.0, 700.0, -7000.0)] {
        let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, at, 1)]);
        let a = &think(&mut job(vec![entry(hung_low(1), 0)]), &rows)[0];
        assert_eq!(a.memory.attitude, 0);
        let c = a.helm.expect("it steers");
        assert!(passes_over(c.heading, at, -123.5).abs() < 1.0, "the line meets it: {:?}", c.heading);
        pitches.push(c.heading.y);
    }
    assert!((pitches[0] - 0.0309).abs() < 1e-3 && pitches[1] > 1.9 * pitches[0], "more when nearer: {pitches:?}");
    // The two upper guns alone, seven and a half metres higher.
    let mut left = hung_low(1);
    left.mounts[0].works = false;
    left.mounts[1].works = false;
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1)]);
    let c = think(&mut job(vec![entry(left, 0)]), &rows)[0].helm.expect("it steers");
    assert!(passes_over(c.heading, v(0.0, 0.0, -4000.0), -116.0).abs() < 1.0, "the line of the guns it has left");
}

#[test]
fn guns_on_a_hinge_keep_the_bow_on_the_target_and_pitch_nothing() {
    let at = v(1500.0, 0.0, -2600.0);
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, at, 1)]);
    let mut high = hung_low(1);
    high.mounts.iter_mut().for_each(|m| m.kind = MOUNT_HINGED);
    let a = &think(&mut job(vec![entry(high.clone(), 0)]), &rows)[0];
    assert_eq!(a.memory.attitude, 0, "they bear only ahead");
    assert!((a.helm.expect("it steers").heading - normalized(at)).length() < 1e-3, "straight at it: they tilt by themselves");
    // Beside a beam locked ahead the bow is pitched for the beam alone.
    high.mounts.push(mount(v(0.0, -45.0, -200.0), v(0.0, 0.0, -1.0), 0.0, 5.0, 6000.0, MOUNT_BEAM, ROLE_AC));
    let c = think(&mut job(vec![entry(high, 0)]), &rows)[0].helm.expect("it steers");
    assert!(passes_over(c.heading, at, -45.0).abs() < 1.0, "the beam's line meets it: {:?}", c.heading);
}

#[test]
fn the_strongest_gun_locked_ahead_is_the_one_laid_on_the_target() {
    let at = v(0.0, 0.0, -4000.0);
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, at, 1)]);
    let heading = |s: CapitalSpec| think(&mut job(vec![entry(s, 0)]), &rows)[0].helm.expect("it steers").heading;
    // A beam on the back and, between them stronger, weaker guns under the belly.
    let gun = |y: f32, dps: f64, kind: u8| mount(v(0.0, y, -100.0), v(0.0, 0.0, -1.0), 0.0, dps, 6000.0, kind, ROLE_AC);
    let mut own = spec(1, vec![gun(60.0, 50.0, MOUNT_BEAM), gun(-60.0, 40.0, MOUNT_FIXED), gun(-60.0, 40.0, MOUNT_FIXED)]);
    assert!(passes_over(heading(own.clone()), at, 60.0).abs() < 1.0, "the beam's line");
    own.mounts[0].works = false;
    assert!(passes_over(heading(own), at, -60.0).abs() < 1.0, "with it gone, the others'");
    // A line further off the middle than a thick part's own half is laid on it, a nearer one meets it as it is.
    assert!(passes_over(heading(spec(1, vec![gun(25.0, 50.0, MOUNT_BEAM)])), at, 25.0).abs() < 1.0);
    assert_eq!(heading(spec(1, vec![gun(4.0, 50.0, MOUNT_BEAM), gun(-60.0, 40.0, MOUNT_FIXED), gun(-60.0, 40.0, MOUNT_FIXED)])), v(0.0, 0.0, -1.0));
}

#[test]
fn guns_that_turn_or_balance_about_the_middle_pitch_nothing() {
    let at = v(0.0, 0.0, -4000.0);
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, at, 1)]);
    let heading = |s: CapitalSpec| think(&mut job(vec![entry(s, 0)]), &rows)[0].helm.expect("it steers").heading;
    let mut gimbals = hung_low(1);
    let mut balanced = hung_low(1);
    for (k, m) in gimbals.mounts.iter_mut().enumerate() {
        m.cos_half = 3.0f32.to_radians().cos();
        balanced.mounts[k].at.y = if k < 2 { 75.0 } else { -69.0 };
    }
    assert_eq!(heading(gimbals), v(0.0, 0.0, -1.0));
    assert_eq!(heading(balanced), v(0.0, 0.0, -1.0));
    // Nor does a ship on orders get a course at all.
    let mut j = job(vec![entry(hung_low(1), 0)]);
    j.entries[0].status.mode = MODE_HELD;
    assert!(think(&mut j, &rows)[0].helm.is_none());
}

#[test]
fn with_its_last_locked_gun_gone_it_fights_as_any_other_hull() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1)]);
    let mut one_left = pods(1);
    one_left.mounts[8].works = false;
    let a = &think(&mut job(vec![entry(one_left.clone(), 0)]), &rows)[0];
    assert_eq!(a.memory.attitude, 0, "one pod still fires ahead");
    one_left.mounts[9].works = false;
    let mut unasked = one_left.clone();
    unasked.bow_on = false;
    let lost = think(&mut job(vec![entry(one_left, 0)]), &rows);
    assert_ne!(lost[0].memory.attitude, 0, "both lost: a flank again");
    assert_eq!(lost, think(&mut job(vec![entry(unasked, 0)]), &rows), "just as a hull that never asked");
}

#[test]
fn a_hull_that_does_not_ask_keeps_its_own_attitude() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1)]);
    let mut s = pods(1);
    s.bow_on = false;
    let a = &think(&mut job(vec![entry(s, 0)]), &rows)[0];
    let side = attitude::DIRECTIONS[usize::from(a.memory.attitude)];
    assert!(side.x.abs() > 0.5, "a flank to the target (got {})", a.memory.attitude);
}

#[test]
fn a_hull_built_with_nothing_locked_ahead_fights_bow_on_when_it_asks_while_it_has_a_weapon() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut turrets = broadside(1);
    turrets.bow_on = true;
    let a = &think(&mut job(vec![entry(turrets.clone(), 0)]), &rows)[0];
    assert_eq!((a.memory.state, a.memory.attitude), (STATE_ENGAGE, 0), "bow-on, though its flank is on the target already");
    assert!(dot(a.helm.expect("it steers").heading, v(1.0, 0.0, 0.0)) > 0.999_999);
    // One gun still works: the bow stays on the target. None: as a hull that never asked.
    for m in turrets.mounts.iter_mut().skip(1) {
        m.works = false;
    }
    assert!(attitude::bow_on(&turrets));
    turrets.mounts[0].works = false;
    assert!(!attitude::bow_on(&turrets));
}

#[test]
fn asking_to_fight_bow_on_changes_nothing_outside_a_fight() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1), (3, v(2500.0, 0.0, 0.0), 0)]);
    let same = |status: Status, state: u8| {
        let answers = [true, false].map(|asks| {
            let mut s = pods(1);
            s.bow_on = asks;
            s.carrier = true;
            let mut j = job(vec![entry(s, 0)]);
            j.entries[0].status = status;
            think(&mut j, &rows)
        });
        assert_eq!(answers[0][0].memory.state, state);
        assert_eq!(answers[0], answers[1], "{}", STATE_NAMES[usize::from(state)]);
    };
    let whole = Status { engines_live: 1, engines_total: 1, ..Default::default() };
    same(Status { mode: MODE_HELD, ..whole }, STATE_HOLD);
    same(Status { charge: 3, ..whole }, STATE_SCREEN);
    same(Status { reactor: 0.1, ..whole }, STATE_WITHDRAW);
    same(Status { reactor: 0.1, exit: EXIT_FOUND, exit_at: [9000.0, 0.0, 0.0], ..whole }, STATE_WITHDRAW);
}

#[test]
fn engage_holds_seven_tenths_of_the_main_weapons_range() {
    let s = broadside(1);
    assert_eq!(s.main_range_m(), 6000.0);
    let hold = 0.7 * 6000.0;
    let near = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -(hold as f32) + 1500.0), 1)]);
    let a = &think(&mut job(vec![entry(broadside(1), 0)]), &near)[0];
    assert!(a.helm.map(|c| (c.heading, c.velocity)).unwrap().1.z > 0.0, "too close: it opens the range");
    let far = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -(hold as f32) - 500.0), 1)]);
    let a = &think(&mut job(vec![entry(broadside(1), 0)]), &far)[0];
    assert!(a.helm.map(|c| (c.heading, c.velocity)).unwrap().1.z < 0.0, "a little far: it closes");
}

#[test]
fn a_held_attitude_needs_a_clear_gain_to_change() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    think(&mut j, &rows);
    settle(&mut j);
    let first = j.entries[0].memory.attitude;
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.memory.attitude, first, "the same side kept");
}

#[test]
fn friends_neutrals_and_fighters_are_no_targets() {
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(3000.0, 0.0, 0.0), 0), (3, v(-3000.0, 0.0, 0.0), 1)]);
    rows.kinds[2] = 0; // a hostile fighter
    rows.roles[2] = 0;
    let a = &think(&mut job(vec![entry(broadside(1), 0)]), &rows)[0];
    assert_eq!(a.order, 0, "no capital target: the guns pick their own (fighters too, Q77)");
    assert_eq!(a.memory.state, STATE_IDLE);
    assert!(a.helm.is_none(), "idle, the helm keeps its course");
}

#[test]
fn the_target_is_threat_times_value_over_time_to_kill() {
    // A near weak cruiser and a far dangerous one of equal worth: the near one dies sooner and wins; a much bigger threat
    // close by wins.
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1), (3, v(-25000.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0), entry(broadside(2), 1), entry(bow_guns(3), 2)]);
    j.entries[1].ordinal = 5;
    j.entries[2].ordinal = 5;
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.body, 1);
    assert_eq!(a.order, 2, "the near one");
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1), (3, v(-4000.0, 0.0, 0.0), 1)]);
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.order, 3, "equal ranges: the bigger threat (80 dps against 80, more value per second)");
}

#[test]
fn a_held_target_is_kept_against_a_near_tie() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1), (3, v(-4100.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    j.entries[0].memory.target = 3;
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.order, 3, "the held target keeps its bonus");
}

#[test]
fn outgunned_it_aims_at_the_mounts_bearing_on_it() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut weak = broadside(1);
    for m in weak.mounts.iter_mut().skip(2) {
        m.works = false;
    }
    let mut j = job(vec![entry(weak, 0), entry(broadside(2), 7)]);
    let a = &think(&mut j, &rows)[0];
    let aim = a.order_aim.expect("a subsystem aim");
    assert!(aim.x < -20.0, "a mount on the flank facing it: {aim:?}");
    // Even, it goes for the vital spot it can reach: the reactor, bared on the flank it faces.
    let mut j = job(vec![entry(broadside(1), 0), entry(broadside(2), 7)]);
    assert_eq!(think(&mut j, &rows)[0].order_aim, Some(v(0.0, 0.0, 0.0)));
}

#[test]
fn a_vital_spot_its_line_cannot_reach_gives_way_to_the_nearest_standing_part() {
    // The target end on, bow first: the line to its reactor meets the bow section first.
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1)]);
    let mut j = job(vec![entry(bow_guns(1), 0), entry(broadside(2), 7)]);
    assert_eq!(think(&mut j, &rows)[0].order_aim, Some(v(0.0, 0.0, 120.0)), "its nearest section (the stern, at -Z in rows)");
    // Abeam, the reactor shows; once it is lost, the nearest standing section.
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0), entry(broadside(2), 7)]);
    assert_eq!(think(&mut j, &rows)[0].order_aim, Some(v(0.0, 0.0, 0.0)), "the reactor");
    Arc::make_mut(&mut j.entries[1].spec).points[1].works = false;
    let aim = think(&mut j, &rows)[0].order_aim.expect("a part");
    assert!(aim.z.abs() == 120.0, "a standing section, not the lost reactor: {aim:?}");
}

#[test]
fn a_vital_spot_outside_every_heavy_weapons_arc_is_not_taken() {
    // Only its fixed bow guns are heavy, and the target lies abeam: no line in their gimbals, so the nearest part.
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 300.0), 1)]);
    let mut j = job(vec![entry(bow_guns(1), 0), entry(broadside(2), 7)]);
    let aim = think(&mut j, &rows)[0].order_aim.expect("a part");
    assert_eq!(aim, v(0.0, 0.0, -120.0), "the nearest section, not the reactor its guns cannot bear on");
}

// A target 400 m long, a thin truss amidships, its solid ends 60 m thick (aimed at off their boxes' middles), the stern's nearer
// the middle.
fn open_frame(body: i64) -> CapitalSpec {
    let mut s = broadside(body);
    let part = |z: f32, half: Vector3, aim: Vector3, kind: u8| BrainPoint { at: v(0.0, 0.0, z), aim, kind, works: true, half };
    s.points = vec![
        part(0.0, v(40.0, 4.0, 60.0), v(0.0, 0.0, 0.0), POINT_SECTION),
        part(-160.0, v(30.0, 30.0, 40.0), v(0.0, -8.0, -160.0), POINT_SECTION),
        part(160.0, v(30.0, 30.0, 40.0), v(0.0, 8.0, 150.0), POINT_SECTION),
        part(195.0, v(20.0, 10.0, 10.0), v(0.0, 3.0, 194.0), POINT_ENGINE),
    ];
    s
}

#[test]
fn a_ship_with_guns_locked_ahead_lays_its_bow_on_solid_hull_near_its_targets_middle() {
    // The bow's end is a little nearer; the stern's is nearer the middle.
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 10.0), 1)]);
    let heading = |own: CapitalSpec, part: u8, lost: &[usize]| {
        let mut j = job(vec![entry(own, 0), entry(open_frame(2), 7)]);
        for &k in lost {
            Arc::make_mut(&mut j.entries[1].spec).points[k].works = false;
        }
        j.entries[0].status.ordered = 2;
        j.entries[0].status.ordered_part = part;
        let a = &think(&mut j, &rows)[0];
        assert_eq!(a.memory.attitude, 0, "bow-on");
        a.helm.expect("it steers").heading
    };
    let onto = |heading: Vector3, x: f32, y: f32, z: f32| {
        assert!(dot(heading, normalized(v(4000.0 + x, y, 10.0 + z))) > 0.999_999, "the bow on ({x}, {y}, {z}): {heading:?}");
    };
    for asks in [true, false] {
        let own = || {
            let mut s = bow_guns(1);
            s.mounts.iter_mut().for_each(|m| m.cos_half = 1.0);
            s.bow_on = asks;
            s
        };
        onto(heading(own(), PART_NONE, &[]), 0.0, 8.0, 150.0);
        onto(heading(own(), PART_ENGINES, &[]), 0.0, 3.0, 194.0);
        onto(heading(own(), PART_NONE, &[2]), 0.0, -8.0, -160.0);
        onto(heading(own(), PART_NONE, &[1, 2]), 0.0, 0.0, 0.0);
    }
    // A target solid in the middle is one to aim the bow at there.
    let mut s = bow_guns(1);
    s.mounts.iter_mut().for_each(|m| m.cos_half = 1.0);
    let mut j = job(vec![entry(s, 0), entry(open_frame(2), 7)]);
    Arc::make_mut(&mut j.entries[1].spec).solid = true;
    onto(think(&mut j, &rows)[0].helm.expect("it steers").heading, 0.0, 0.0, 0.0);
    // Guns that turn by themselves leave the bow on the middle.
    let mut turrets = broadside(1);
    turrets.bow_on = true;
    onto(heading(turrets, PART_ENGINES, &[]), 0.0, 0.0, 0.0);
}

#[test]
fn a_cripple_doctrine_aims_at_a_withdrawing_targets_engines() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut own = broadside(1);
    own.doctrine.cripple = true;
    let mut fleeing = entry(broadside(2), 7);
    fleeing.memory.state = STATE_WITHDRAW;
    let mut j = job(vec![entry(own, 0), fleeing]);
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.order_aim, Some(v(0.0, 0.0, 195.0)), "its engine");
}

#[test]
fn it_withdraws_below_a_third_of_its_hull_and_fights_on_without_an_exit() {
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    rows.hull_fraction[0] = 0.25;
    let mut j = job(vec![entry(broadside(1), 0)]);
    let a = think(&mut j, &rows)[0].clone();
    assert_eq!(a.memory.state, STATE_WITHDRAW);
    assert_ne!(a.events & EVENT_WITHDRAW, 0, "it asks for an exit");
    settle(&mut j);
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.events & EVENT_WITHDRAW, 0, "once");
    // An exit found: it flies for it.
    j.entries[0].status.exit = EXIT_FOUND;
    j.entries[0].status.exit_at = [0.0, 0.0, 9000.0];
    let a = &think(&mut j, &rows)[0];
    assert!(dot(a.helm.map(|c| (c.heading, c.velocity)).unwrap().0, v(0.0, 0.0, 1.0)) > 0.99, "toward its exit");
    // None: it fights on.
    j.entries[0].status.exit = EXIT_NONE;
    assert_eq!(think(&mut j, &rows)[0].memory.state, STATE_ENGAGE);
}

#[test]
fn reactor_and_engines_also_send_it_home() {
    let t = Tuning::default();
    let mut s = Status {
        engines_live: 2,
        engines_total: 2,
        ..Default::default()
    };
    assert!(!retreat::withdraw_due(&s, 0.9, &t));
    s.reactor = 0.4;
    assert!(retreat::withdraw_due(&s, 0.9, &t), "reactor under half");
    s.reactor = 1.0;
    s.engines_live = 0;
    assert!(retreat::withdraw_due(&s, 0.9, &t), "every main engine lost");
}

#[test]
fn on_orders_it_holds_and_still_names_its_target() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(20000.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    j.entries[0].status.mode = MODE_HELD;
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.memory.state, STATE_HOLD);
    assert!(a.helm.is_none(), "the helm is the caller's");
    assert_eq!(a.order, 2);
}

#[test]
fn a_hulk_thinks_nothing() {
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    rows.flags[0] |= FLAG_DISABLED;
    let mut j = job(vec![entry(broadside(1), 0)]);
    j.entries[0].memory.target = 2;
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.order, 0);
    assert!(a.helm.is_none());
    assert_ne!(a.events & EVENT_ORDER, 0, "its old order is withdrawn");
}

#[test]
fn an_escort_screens_its_charge() {
    let rows = rows_of(&[(1, v(3000.0, 0.0, 0.0), 0), (2, Vector3::ZERO, 0)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    j.entries[0].status.charge = 2;
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.memory.state, STATE_SCREEN);
    assert!(a.helm.map(|c| (c.heading, c.velocity)).unwrap().1.x < 0.0, "out of the band: it closes on its charge");
}

#[test]
fn an_escort_is_free_of_a_charge_that_is_a_wreck() {
    for flag in [crate::rows::FLAG_HULK, crate::rows::FLAG_DISABLED] {
        let mut rows = rows_of(&[(1, v(3000.0, 0.0, 0.0), 0), (2, Vector3::ZERO, 0), (3, v(3000.0, 0.0, 4000.0), 1)]);
        let mut j = job(vec![entry(broadside(1), 0)]);
        j.entries[0].status.charge = 2;
        assert_eq!(think(&mut j, &rows)[0].memory.state, STATE_SCREEN);
        rows.flags[1] |= flag;
        let a = &think(&mut j, &rows)[0];
        assert!(matches!(a.memory.state, STATE_APPROACH | STATE_ENGAGE), "it fights for itself: {}", a.memory.state);
    }
}

#[test]
fn thinks_are_staggered_at_five_a_second() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0), entry(broadside(2), 3)]);
    let mut by_tick = Vec::new();
    for tick in 0..24 {
        for e in j.entries.iter_mut() {
            e.age = tick;
        }
        think_all(&mut j, &rows, row_of(&rows), [0.0; 3], &Grid::default());
        by_tick.push(j.answers.iter().map(|a| a.body).collect::<Vec<_>>());
    }
    assert_eq!(by_tick.iter().filter(|b| b.contains(&1)).count(), 2, "every 12 ticks");
    assert_eq!(by_tick[0], vec![1]);
    assert_eq!(by_tick[9], vec![2], "the other on its own beat");
}

#[test]
fn the_same_rows_give_the_same_answers() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 300.0, -800.0), 1), (3, v(-9000.0, 0.0, 0.0), 1)]);
    let mut a = job(vec![entry(broadside(1), 0), entry(bow_guns(2), 0), entry(broadside(3), 0)]);
    let mut b = a.clone();
    assert_eq!(think(&mut a, &rows), think(&mut b, &rows));
}

#[test]
fn bearings_see_the_own_hull_in_the_way() {
    // A turret on the top deck whose cone covers below the horizon: the line straight down passes through its own hull.
    let s = spec(1, vec![mount(v(0.0, 11.0, 0.0), v(0.0, 1.0, 0.0), 100.0, 10.0, 6000.0, MOUNT_TURRET, ROLE_AC)]);
    let bits = attitude::bearings(&s, Some(&hull()))[0];
    assert_ne!(bits & (1 << 4), 0, "straight up bears");
    assert_eq!(bits & (1 << 3), 0, "straight down is outside its cone");
    let low = spec(1, vec![mount(v(0.0, 11.0, -100.0), v(0.0, 1.0, 0.0), 120.0, 10.0, 6000.0, MOUNT_TURRET, ROLE_AC)]);
    let bits = attitude::bearings(&low, Some(&hull()))[0];
    assert_eq!(bits & (1 << 8), 0, "down and ahead: through its own hull");
}

#[test]
fn a_broadside_attitude_also_sets_the_ships_top() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    let c = think(&mut j, &rows)[0].helm.expect("it steers");
    assert!(length(c.up) > 0.9, "a flank's attitude holds the roll too");
    assert!(dot(c.up, c.heading).abs() < 1e-3, "the top square to the bow");
}

#[test]
fn out_of_the_fight_it_takes_up_its_course_again() {
    let mut j = job(vec![entry(broadside(1), 0)]);
    j.entries[0].helm.heading = v(1.0, 0.0, 0.0);
    j.entries[0].helm.velocity = v(5.0, 0.0, 0.0);
    let fight = rows_of(&[(1, Vector3::ZERO, 0), (2, v(0.0, 0.0, -4000.0), 1)]);
    think(&mut j, &fight);
    settle(&mut j);
    assert!(j.entries[0].memory.cruise.is_some(), "it remembered its course");
    let quiet = rows_of(&[(1, Vector3::ZERO, 0)]);
    let a = think(&mut j, &quiet)[0].clone();
    assert_eq!(a.memory.state, STATE_IDLE);
    let c = a.helm.expect("back on its course");
    assert_eq!(c.heading, v(1.0, 0.0, 0.0));
    assert_eq!(c.velocity, v(5.0, 0.0, 0.0));
    assert!(a.memory.cruise.is_none());
}

// M10-T17: a carrier counts the hostiles within its launch reach for its hangar.
#[test]
fn a_carrier_counts_hostile_fighters_and_warships_within_its_launch_reach() {
    let mut rows = rows_of(&[
        (1, Vector3::ZERO, 0),
        (2, v(5000.0, 0.0, 0.0), 1),
        (3, v(9000.0, 0.0, 0.0), 1),
        (4, v(14000.0, 0.0, 0.0), 1),
        (5, v(16000.0, 0.0, 0.0), 1),
        (6, v(2000.0, 0.0, 0.0), 0),
    ]);
    for k in [1, 2, 4, 5] {
        rows.kinds[k] = 0; // fighters: two hostile within 15 km, one beyond, one friendly
        rows.roles[k] = 0;
    }
    let mut carrier = broadside(1);
    carrier.carrier = true;
    let a = &think(&mut job(vec![entry(carrier, 0)]), &rows)[0];
    assert_eq!((a.memory.threat_fighters, a.memory.threat_warships), (2, 1), "two fighters and a warship within 15 km");
    assert_ne!(a.events & EVENT_THREAT, 0, "the hangar hears of it");
    let plain = &think(&mut job(vec![entry(broadside(1), 0)]), &rows)[0];
    assert_eq!((plain.memory.threat_fighters, plain.memory.threat_warships), (0, 0), "a hull with no bays counts nothing");
    assert_eq!(plain.events & EVENT_THREAT, 0);
}

#[test]
fn an_unchanged_threat_raises_no_event() {
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(5000.0, 0.0, 0.0), 1)]);
    rows.kinds[1] = 0;
    rows.roles[1] = 0;
    let mut carrier = broadside(1);
    carrier.carrier = true;
    let mut j = job(vec![entry(carrier, 0)]);
    assert_ne!(think(&mut j, &rows)[0].events & EVENT_THREAT, 0);
    settle(&mut j);
    assert_eq!(think(&mut j, &rows)[0].events & EVENT_THREAT, 0, "the same count again: nothing to hear");
}

#[test]
fn an_ordered_target_comes_before_its_own_pick_whatever_its_range() {
    // The near cruiser is its own pick; the player names one beyond its sensors (M10-T77).
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1), (3, v(-40000.0, 0.0, 0.0), 1), (4, v(0.0, 0.0, 3000.0), 0)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    let a = &think(&mut j, &rows)[0];
    assert_eq!((a.order, a.ordered), (2, false), "its own pick");
    j.entries[0].status.ordered = 3;
    let a = &think(&mut j, &rows)[0];
    assert_eq!((a.order, a.ordered), (3, true), "the ordered target");
    assert_eq!(a.memory.state, STATE_APPROACH);
    // A friend named, or a target gone from the rows: its own pick again.
    j.entries[0].status.ordered = 4;
    let a = &think(&mut j, &rows)[0];
    assert_eq!((a.order, a.ordered), (2, false), "a friend is no target");
    j.entries[0].status.ordered = 99;
    assert_eq!(think(&mut j, &rows)[0].order, 2, "gone: its own pick");
}

#[test]
fn an_attack_order_aims_at_the_ordered_kind_of_part() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0), entry(broadside(2), 7)]);
    j.entries[0].status.ordered = 2;
    assert_eq!(think(&mut j, &rows)[0].order_aim, Some(v(0.0, 0.0, 0.0)), "no kind: its own aim, the reactor");
    j.entries[0].status.ordered_part = PART_ENGINES;
    assert_eq!(think(&mut j, &rows)[0].order_aim, Some(v(0.0, 0.0, 195.0)), "the engines");
    j.entries[0].status.ordered_part = PART_TURRETS;
    let aim = think(&mut j, &rows)[0].order_aim.expect("a turret");
    assert!(aim.x < -20.0, "the nearest turret, on the flank facing it: {aim:?}");
    // A kind with nothing standing (no beams on this hull): the brain's own aim (Q60).
    j.entries[0].status.ordered_part = PART_BEAMS;
    assert_eq!(think(&mut j, &rows)[0].order_aim, Some(v(0.0, 0.0, 0.0)));
}

#[test]
fn an_ordered_jump_withdraws_a_whole_ship() {
    let rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    let mut j = job(vec![entry(broadside(1), 0)]);
    assert_eq!(think(&mut j, &rows)[0].memory.state, STATE_ENGAGE);
    j.entries[0].status.ordered_out = true;
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.memory.state, STATE_WITHDRAW, "the hull is whole, but the player sent it out");
    assert_ne!(a.events & EVENT_WITHDRAW, 0, "it asks for an exit");
}

#[test]
fn a_turning_piece_of_an_enemy_is_no_craft_of_its_own() {
    // The housing of a gun on warship 2, nearer than the ship's own middle.
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1), (3, v(3900.0, 0.0, 0.0), 1)]);
    rows.kinds[2] = 0;
    let surfaces = Arc::make_mut(rows.surfaces.as_mut().expect("surfaces"));
    Arc::make_mut(surfaces.get_mut(&3).expect("its housing")).named_by = 2;
    let mut j = job(vec![entry(broadside(1), 0)]);
    j.entries[0].status.ordered_attack = true;
    assert_eq!(think(&mut j, &rows)[0].order, 2, "the ship, not her gun");
    Arc::make_mut(&mut j.entries[0].spec).carrier = true;
    let m = &think(&mut j, &rows)[0].memory;
    assert_eq!((m.threat_fighters, m.threat_warships), (0, 1), "nor a fighter to launch against");
}

#[test]
fn told_to_attack_with_no_hostile_target_it_takes_the_hostile_nearest_to_itself() {
    // Q101: the player's target is followed live; with none hostile, the nearest hostile, a fighter here, over its own pick.
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1), (3, v(0.0, 0.0, 1500.0), 1), (4, v(0.0, 0.0, 500.0), 0)]);
    rows.kinds[2] = 0; // a hostile fighter
    rows.roles[2] = 0;
    let mut j = job(vec![entry(broadside(1), 0)]);
    j.entries[0].status.ordered_attack = true;
    let a = &think(&mut j, &rows)[0];
    assert_eq!(a.order, 3, "the nearest hostile, a fighter");
    assert_eq!(a.memory.state, STATE_ENGAGE);
    j.entries[0].status.ordered = 4;
    assert_eq!(think(&mut j, &rows)[0].order, 3, "a friend as the player's target: still the nearest hostile");
    j.entries[0].status.ordered = 2;
    assert_eq!(think(&mut j, &rows)[0].order, 2, "a hostile target: that one");
    j.entries[0].status.ordered = 0;
    j.entries[0].status.ordered_attack = false;
    assert_eq!(think(&mut j, &rows)[0].order, 2, "no order: its own pick, the warship");
}
