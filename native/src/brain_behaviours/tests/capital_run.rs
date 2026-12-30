// A fighter's run on a warship: it aims at one mount, and fires whenever the shot would strike the ship.
use super::*;
use crate::capital_brain::{BrainMount, CapitalSpec, ROLE_DUAL, ROLE_PD};
use crate::v3::{normalized, sub};

const MOUNT: Vector3 = Vector3::new(0.0, 52.0, 0.0);

// Whether a raider 1000 m over a warship `wide_m` across pulls the trigger with its nose `off_deg` off the mount it runs at.
fn fires(off_deg: f64, wide_m: f64) -> bool {
    let packed = [0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.5 * wide_m, 50.0, 500.0];
    let at = Vector3::new(0.0, 1052.0, 0.0);
    let mut rows = rows_with(&[(RAIDER, 1, at)], 500.0, 0.0);
    rows.kinds[0] = 1;
    let mut names = crate::rows::NameTable::default();
    rows.name_ids[0] = names.intern("warship");
    rows.names = Some(Arc::new(names));
    rows.surfaces = Some(Arc::new(HashMap::from([(STATION, Arc::new(surface::from_packed(&packed, 0.0)))])));
    let turned = off_deg.to_radians();
    let to_mount = normalized(sub(MOUNT, at));
    let (sin, cos) = (libm::sin(turned) as f32, libm::cos(turned) as f32);
    let nose = Vector3::new(to_mount.x * cos - to_mount.y * sin, to_mount.x * sin + to_mount.y * cos, 0.0);
    let right = Vector3::new(-nose.y, nose.x, 0.0);
    rows.bases[1] = Basis::from_cols(right, Vector3::new(0.0, 0.0, 1.0), Vector3::new(-nose.x, -nose.y, 0.0));
    let mut bench = Bench::new(rows);
    // Its guns cover every way in but the one from above, where an interceptor sits.
    let mount = BrainMount { at: MOUNT, aim: MOUNT, axis: Vector3::new(0.0, 1.0, 0.0), cos_half: 0.0, dps: 10.0, range_m: 3000.0, kind: 0, role: ROLE_PD, works: true, dry: false };
    let guns = BrainMount { at: Vector3::ZERO, aim: Vector3::ZERO, axis: Vector3::new(0.0, -1.0, 0.0), cos_half: -0.9, role: ROLE_DUAL, ..mount };
    let spec = CapitalSpec { body: STATION, mounts: vec![mount, guns], ..CapitalSpec::default() };
    bench.field.capitals = vec![(STATION, Arc::new(spec))];
    let mut brain = raider_brain(&[KIND_ATTACK, KIND_IDLE]);
    // Raiders leave warships alone unless they are sent at one.
    brain.ctx.objective_key = "warship".to_string();
    let mut fired = false;
    for k in 0..3 {
        fired = bench.think(&mut brain, 10.0 + 0.1 * f64::from(k), 0, NEVER, 12).fire;
    }
    fired
}

#[test]
fn a_shot_that_would_strike_the_ship_is_not_held_for_the_mount() {
    assert!(fires(0.0, 400.0), "straight at the mount");
    assert!(fires(1.5, 400.0), "26 m beside it, on the same deck");
}

#[test]
fn a_shot_past_the_ship_or_far_off_the_mount_is_held() {
    assert!(!fires(1.5, 30.0), "26 m beside it, past a narrow hull");
    assert!(!fires(6.0, 400.0), "on the hull, but far off the mount it runs at");
}
