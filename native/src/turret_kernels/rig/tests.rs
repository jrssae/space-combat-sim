// The rig's unit tests: the deployment, the limits, the volleys and the charge, beside the kernels.
use std::f64::consts::{FRAC_PI_2, PI};
use std::sync::Arc;

use godot::builtin::Vector3;

use super::*;
use crate::turret_kernels::{Gun, Mounts, PickJob, direction_of, own_hull::Hulls, slew};
use crate::grid_kernels::Latch;
use crate::turret_kernels::Memory;

const DT: f64 = 1.0 / 60.0;

fn frame() -> Frame {
    Frame {
        pivot: Vector3::new(10.0, 20.0, 30.0),
        up: Vector3::new(0.0, 1.0, 0.0),
        forward: Vector3::new(0.0, 0.0, -1.0),
        side: crate::v3::cross(Vector3::new(0.0, 1.0, 0.0), Vector3::new(0.0, 0.0, -1.0)),
    }
}

fn stowing(deploy_s: f64, park_deg: f64, unpark_at: f64) -> Rig {
    let mut r = Rig::default();
    r.set_deploy(deploy_s, park_deg.to_radians(), unpark_at, false);
    r
}

fn gun() -> Gun {
    Gun {
        muzzle_speed: 1500.0,
        interval_s: 1.0,
        lifetime_s: 2.0,
        damage: 4.0,
        hit_radius: 0.3,
        range_m: 3000.0,
        spread_rad: 0.0,
        traverse_rad_s: 60_f64.to_radians(),
        elevation_rad_s: 45_f64.to_radians(),
        color: [1.0; 4],
        look: 0,
        toughness: 1,
    }
}

#[test]
fn a_plain_rig_changes_nothing() {
    let mut r = Rig::default();
    assert!(r.ready() && !r.limited());
    assert_eq!(r.deploy_tick(0.4, 0.2, 0.0, 0.1, 0.1, DT), Deploy::Ready);
    assert!(r.pull(f64::NEG_INFINITY, 0.0), "no charge: the trigger is the gun's own time");
    assert!(!r.pull(1.0, 0.5));
    assert_eq!(r.charge(0.5), 0.0);
}

#[test]
fn a_stowed_mount_comes_out_in_its_time_parked_until_the_barrels_swing_down() {
    let mut r = stowing(2.0, 90.0, 0.5);
    assert!(!r.ready());
    assert_eq!(r.deploy_tick(0.0, FRAC_PI_2, 0.0, 0.1, 0.1, DT), Deploy::Pose(0.0, FRAC_PI_2), "stowed and not wanted: it stays");
    r.want = true;
    let mut ticks = 0;
    let mut last = FRAC_PI_2;
    loop {
        match r.deploy_tick(0.0, last, 0.0, 0.1, 0.1, DT) {
            Deploy::Ready => break,
            Deploy::Pose(azimuth, elevation) => {
                assert_eq!(azimuth, 0.0);
                assert!(elevation <= last + 1e-12, "the barrels only come down");
                if r.deploy <= 0.5 {
                    assert_eq!(elevation, FRAC_PI_2, "parked until the share it leaves at");
                }
                assert!(!r.ready() || r.deploy >= 1.0);
                last = elevation;
            }
        }
        ticks += 1;
        assert!(ticks < 1000);
    }
    assert!((f64::from(ticks) * DT - 2.0).abs() < 2.0 * DT + 1e-9, "out in its two seconds, took {ticks} ticks");
    assert!(last.abs() < 1e-9 && r.ready());
}

#[test]
fn a_mount_called_in_turns_back_to_its_rest_before_it_folds_away() {
    let mut r = stowing(1.0, 90.0, 0.7);
    r.set_deploy(1.0, FRAC_PI_2, 0.7, true);
    assert!(r.ready());
    r.want = false;
    assert!(!r.ready(), "called in: it holds fire at once");
    let (mut az, mut el) = (-1.0_f64, 0.6_f64);
    let step = 60_f64.to_radians() * DT;
    let mut turning = 0;
    while r.deploy >= 1.0 {
        let Deploy::Pose(a, e) = r.deploy_tick(az, el, 0.0, step, step, DT) else {
            panic!("a mount called in is never ready");
        };
        if r.deploy < 1.0 {
            break; // at its rest: this tick began the fold
        }
        assert!(a.abs() <= az.abs() + 1e-12 && e.abs() <= el.abs() + 1e-12, "straight back toward the rest");
        (az, el) = (a, e);
        turning += 1;
        assert!(turning < 1000);
    }
    assert!(turning > 50, "it took its time to turn back, {turning} ticks");
    assert!(az.abs() < 1e-3 && el.abs() < 1e-3);
    let mut folding = 0;
    while r.deploy > 0.0 {
        let Deploy::Pose(a, e) = r.deploy_tick(az, el, 0.0, step, step, DT) else {
            panic!("a mount called in is never ready");
        };
        (az, el) = (a, e);
        folding += 1;
        assert!(folding < 1000);
    }
    assert!((f64::from(folding) * DT - 1.0).abs() < 3.0 * DT, "folded in its second, {folding} ticks");
    assert!((el - FRAC_PI_2).abs() < 1e-9, "parked again");
}

#[test]
fn a_mount_with_its_own_rest_comes_out_to_it_and_turns_back_to_it() {
    let mut m = Mounts::default();
    let level = m.add(1, 1, 7, 0, Vector3::ZERO, Vector3::new(0.0, 1.0, 0.0), 180.0, 3.0, gun());
    let up = m.add(2, 2, 7, 0, Vector3::ZERO, Vector3::new(0.0, 1.0, 0.0), 180.0, 3.0, gun());
    let narrow = m.add(3, 3, 7, 0, Vector3::ZERO, Vector3::new(0.0, 1.0, 0.0), 60.0, 3.0, gun());
    m.rig_mut(level).set_deploy(1.0, FRAC_PI_2, 0.5, false);
    m.rig_mut(up).rest_elevation = 70_f64.to_radians();
    m.rig_mut(up).set_deploy(1.0, FRAC_PI_2, 0.5, false);
    m.rig_mut(narrow).rest_elevation = 10_f64.to_radians();
    assert_eq!(m.rest_elevation(level), 0.0, "no rest of its own: level");
    assert!((m.rest_elevation(up) - 70_f64.to_radians()).abs() < 1e-12);
    assert!((m.rest_elevation(narrow) - 60_f64.to_radians()).abs() < 1e-12, "never below the arc's floor");
    m.rig_mut(level).want = true;
    m.rig_mut(up).want = true;
    for _ in 0..70 {
        m.deploy_tick(level, DT);
        m.deploy_tick(up, DT);
    }
    assert!(m.ready(level) && m.ready(up));
    assert!(m.elevation[level].abs() < 1e-9, "out level");
    assert!((m.elevation[up] - 70_f64.to_radians()).abs() < 1e-9, "out at its own rest");
    // Called in from a target low and off to the side: straight back to its own rest before it folds.
    m.azimuth[up] = 1.0;
    m.elevation[up] = 0.1;
    m.rig_mut(up).want = false;
    let mut ticks = 0;
    let mut last = (m.azimuth[up], m.elevation[up]);
    while m.rig[up].is_some_and(|r| r.deploy >= 1.0) {
        last = (m.azimuth[up], m.elevation[up]);
        m.deploy_tick(up, DT);
        ticks += 1;
        assert!(ticks < 1000);
    }
    assert!(ticks > 30, "it took its time to turn back, {ticks} ticks");
    assert!(last.0.abs() < 1e-3 && (last.1 - 70_f64.to_radians()).abs() < 1e-3, "at its rest as it began to fold");
}

#[test]
fn a_mount_not_out_holds_no_target_and_is_not_picked_for() {
    let mut m = Mounts::default();
    let plain = m.add(1, 1, 7, 0, Vector3::ZERO, Vector3::new(0.0, 1.0, 0.0), 200.0, 3.0, gun());
    let stowed = m.add(2, 2, 7, 0, Vector3::ZERO, Vector3::new(0.0, 1.0, 0.0), 180.0, 3.0, gun());
    m.rig_mut(stowed).set_deploy(1.0, FRAC_PI_2, 0.5, false);
    m.target[stowed] = 99;
    m.burst_fired[stowed] = 2;
    assert!(m.deploy_tick(plain, DT) && m.ready(plain));
    assert!(!m.deploy_tick(stowed, DT) && !m.ready(stowed));
    assert_eq!((m.target[stowed], m.burst_fired[stowed]), (0, 0));
    assert_eq!(m.elevation[stowed], FRAC_PI_2, "it shows its parked pose");
    let mut job = PickJob::default();
    job.take_from(&m, &Memory::default(), &Arc::default(), &Hulls::default(), &Latch::default(), &[]);
    assert_eq!(job.mounts.iter().map(|p| p.slot).collect::<Vec<_>>(), vec![plain as u32], "only the mount that is out picks");
    assert_eq!(job.points.len(), 0, "ship turrets are no aim points");
    m.rig_mut(stowed).want = true;
    for _ in 0..70 {
        m.deploy_tick(stowed, DT);
    }
    assert!(m.ready(stowed));
    job.take_from(&m, &Memory::default(), &Arc::default(), &Hulls::default(), &Latch::default(), &[]);
    assert_eq!(job.mounts.len(), 2);
    assert!(job.mounts.iter().all(|p| p.limits.is_none()), "a mount that only stows has no limits");
}

#[test]
fn a_limited_mount_never_turns_across_its_dead_side() {
    let mut r = Rig::default();
    r.traverse = 100_f64.to_radians();
    r.max_elevation = 60_f64.to_radians();
    assert!(r.limited());
    let step = 2_f64.to_radians();
    let (mut az, mut el) = (80_f64.to_radians(), 0.0);
    let mut last = az;
    // The target is behind and to the other side: the short way round crosses the dead side.
    for _ in 0..200 {
        (az, el) = slew_limited(az, el, -170_f64.to_radians(), 80_f64.to_radians(), -0.1, &r, step, step);
        assert!(az <= last + 1e-12, "always the long way, through the rest");
        assert!(az.abs() <= r.traverse + 1e-12 && el <= r.max_elevation + 1e-12);
        last = az;
    }
    assert!((az + r.traverse).abs() < 1e-9, "it stops at its limit, {az}");
    assert!((el - r.max_elevation).abs() < 1e-9);
    assert!(!within(&r, -0.1, -170_f64.to_radians(), 0.2), "outside the traverse");
    assert!(!within(&r, -0.1, 0.3, 80_f64.to_radians()), "above its lift");
    assert!(!within(&r, -0.1, 0.3, -0.2), "below the arc");
    assert!(within(&r, -0.1, -1.7, 0.5));
}

#[test]
fn an_unlimited_rig_slews_as_a_plain_turret() {
    let r = Rig::default();
    let cases = [(3.0, 0.2, -3.0, 0.9), (0.1, 0.0, 2.5, -0.4), (-3.1, 1.2, 3.1, 1.5), (0.0, 0.0, PI, 0.0)];
    for (az, el, want_az, want_el) in cases {
        let plain = slew(az, el, want_az, want_el, -0.17, 0.02, 0.015);
        let rigged = slew_limited(az, el, want_az, want_el, -0.17, &r, 0.02, 0.015);
        assert!((plain.0 - rigged.0).abs() < 1e-12 && (plain.1 - rigged.1).abs() < 1e-12, "{plain:?} against {rigged:?}");
    }
}

#[test]
fn the_barrels_fire_in_volleys_in_turn() {
    let mut twin = Rig::default();
    twin.volley = 2;
    let m = [Vector3::new(1.0, 0.8, -7.0), Vector3::new(1.0, -0.8, -7.0), Vector3::new(-1.0, 0.8, -7.0), Vector3::new(-1.0, -0.8, -7.0)];
    twin.set_barrels(&[Vector3::new(-5.5, 2.7, 0.0), Vector3::new(5.5, 2.7, 0.0)], Vector3::new(0.0, 3.7, 0.0), &m);
    assert_eq!((twin.head_count, twin.muzzle_count, twin.volley), (2, 4, 2));
    let pairs: Vec<Vec<usize>> = (0..3).map(|_| { let (b, n) = twin.take_volley(); b[..n].to_vec() }).collect();
    assert_eq!(pairs, vec![vec![0, 1], vec![2, 3], vec![0, 1]], "one side's pair, then the other's");
    let mut rapid = Rig::default();
    rapid.set_barrels(&[], Vector3::ZERO, &m);
    assert_eq!(rapid.head_count, 1, "no head given: one at the pivot");
    let turn: Vec<usize> = (0..5).map(|_| rapid.take_volley().0[0]).collect();
    assert_eq!(turn, vec![0, 1, 2, 3, 0], "one barrel at a time, round the block");
    let mut wide = Rig::default();
    wide.volley = 9;
    wide.set_barrels(&[], Vector3::ZERO, &m[..2]);
    assert_eq!(wide.volley, 2, "a volley is never more than the barrels there are");
}

#[test]
fn every_barrels_bolt_meets_at_the_lead() {
    let f = frame();
    let axis = direction_of(&f, 0.3, 0.2);
    let lead_range = 900.0;
    let meet = add(f.pivot, scale(axis, lead_range as f32));
    for head in [Vector3::new(-5.5, 2.7, 0.0), Vector3::new(5.5, 2.7, 0.0)] {
        let hf = head_frame(&f, head);
        assert!((f64::from(crate::v3::dist_sq(hf.pivot, f.pivot)).sqrt() - f64::from(crate::v3::length(head))).abs() < 1e-4);
        let muzzle = crate::intercept_kernels::muzzle_point(&hf, 0.3, 0.2, Vector3::new(0.0, 3.7, 0.0), Vector3::new(1.0, 0.8, -7.0));
        let line = converged(f.pivot, axis, lead_range, muzzle);
        let reach = f64::from(crate::v3::dist_sq(meet, muzzle)).sqrt();
        let end = add(muzzle, scale(line, reach as f32));
        assert!(f64::from(crate::v3::dist_sq(end, meet)).sqrt() < 0.05, "the bolt runs through the meeting point");
        assert!(f64::from(dot(line, axis)) > 0.999, "nearly down the axis");
        assert_eq!(converged(f.pivot, axis, 5.0, muzzle), axis, "too near to turn onto: parallel");
    }
    // A head to the mount's right in its Godot frame (+x) lies opposite the frame's side axis.
    let right = head_frame(&f, Vector3::new(2.0, 0.0, 0.0));
    assert!(f64::from(dot(sub(right.pivot, f.pivot), f.side)) < -1.9);
}

#[test]
fn a_gun_that_charges_begins_early_and_keeps_its_cadence() {
    let mut r = Rig::default();
    r.charge_s = 0.3;
    // The first shot: ready long ago, so the charge alone delays it.
    let mut t = 10.0;
    assert!(!r.pull(f64::NEG_INFINITY, t), "the charge begins");
    assert!((r.charge(t + 0.15) - 0.5).abs() < 1e-9);
    let mut fired_at = f64::NAN;
    for _ in 0..40 {
        t += DT;
        if r.pull(f64::NEG_INFINITY, t) {
            fired_at = t;
            break;
        }
    }
    assert!((fired_at - 10.3).abs() < DT + 1e-9, "fired a charge after the gate opened, at {fired_at}");
    assert_eq!(r.charge(t), 0.0, "spent");
    // The next: ready 0.35 s later, the charge begins a charge before that, the shot goes on time.
    let ready_at = fired_at + 0.35;
    let mut began = f64::NAN;
    let mut next = f64::NAN;
    for _ in 0..60 {
        t += DT;
        let going = r.pull(ready_at, t);
        if began.is_nan() && !r.charge_from.is_nan() {
            began = t;
        }
        if going {
            next = t;
            break;
        }
    }
    assert!((began - (ready_at - 0.3)).abs() < DT + 1e-9, "the charge began at {began}");
    assert!(next >= ready_at - 1e-6 && next - ready_at < 2.0 * DT, "the burst keeps its spacing: fired at {next}, ready at {ready_at}");
    // A gate that shuts drops the charge.
    assert!(!r.pull(f64::NEG_INFINITY, t));
    r.hold();
    assert_eq!(r.charge(t + 0.2), 0.0);
    assert!(!r.pull(f64::NEG_INFINITY, t + 0.4), "it starts again from nothing");
}

#[test]
fn the_picks_limits_tell_what_the_barrels_can_be_laid_on() {
    let l = Limits {
        forward: Vector3::new(0.0, 0.0, -1.0),
        traverse: 100_f64.to_radians(),
        max_elevation: 60_f64.to_radians(),
    };
    let (up, forward) = (Vector3::new(0.0, 1.0, 0.0), Vector3::new(0.0, 0.0, -1.0));
    assert!(l.holds(up, forward, normalized(Vector3::new(0.3, 0.2, -1.0))));
    assert!(l.holds(up, forward, normalized(Vector3::new(1.0, 0.0, 0.1))), "a little behind abeam is still inside 100 degrees");
    assert!(!l.holds(up, forward, normalized(Vector3::new(0.2, 0.0, 1.0))), "behind");
    assert!(!l.holds(up, forward, normalized(Vector3::new(0.0, 1.0, -0.2))), "too high");
}

#[test]
fn a_gun_in_sustained_fire_keeps_its_interval_across_the_ticks() {
    // An eighth of a second is seven and a half ticks: eight shots a second, not one every eighth tick.
    let (interval, delta) = (0.125, 1.0 / 60.0);
    let mut ready_at = f64::NEG_INFINITY;
    let mut shots = 0;
    for tick in 0..600 {
        let now = f64::from(tick) * delta;
        if now >= ready_at {
            ready_at = on_cadence(now + interval, ready_at, now, delta);
            shots += 1;
        }
    }
    assert_eq!(shots, 80, "ten seconds of fire");
    assert_eq!(on_cadence(5.125, 1.0, 5.0, delta), 5.125, "a gun that waited for its target counts from the shot");
}
