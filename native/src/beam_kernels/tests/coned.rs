//! Beams that look ahead from deep in their ship's hull and aim themselves in a cone, their own hull looked for along each line.

use super::*;

// A ship (body 7) with its hull, a lens `side` m to starboard and level with its stern, aiming itself 30 degrees off the bow, and a target
// (body 2) 4 km from the lens, `off_deg` off the bow to starboard (or port, below zero).
fn coned(side: f32, off_deg: f64) -> Run {
    let off = off_deg.to_radians();
    let at = v(side + (4000.0 * off.sin()) as f32, 0.0, (190.0 - 4000.0 * off.cos()) as f32);
    let mut run = Run::new(rows_of(&[(7, Vector3::ZERO, 250.0, 1, 0, LIVE), (2, at, 30.0, 1, 1, LIVE)], Some(hull())), BeamSpec { turn_rad_s: 1.0, ..sustained() });
    run.owners[0].body = 7;
    run.owners[0].bodies = vec![7];
    run.beams[0] = Beam::new(7, v(side, 0.0, 190.0), v(0.0, 0.0, -1.0), 30f64.to_radians(), run.beams[0].spec);
    run.beams[0].past_own_hull = true;
    run.beams[0].in_cone = true;
    run
}

#[test]
fn it_burns_a_target_inside_its_cone_and_leaves_one_outside() {
    for (off, burns) in [(0.0, true), (15.0, true), (29.5, true), (30.5, false), (60.0, false)] {
        assert_eq!(!coned(60.0, off).steps(180).0.is_empty(), burns, "{off} deg off the bow");
    }
}

#[test]
fn it_burns_the_middle_until_it_is_told_to_fire_on_a_part_inside_its_cone() {
    for (part, told, inside) in [(v(-300.0, 0.0, 0.0), true, true), (v(-300.0, 0.0, 0.0), false, false), (v(300.0, 0.0, 0.0), true, false)] {
        let mut run = coned(60.0, 28.0);
        run.owners[0].fire.on_part = told;
        run.owners[0].order = 2;
        run.owners[0].order_aim = Some(part);
        run.steps(180);
        let off = f64::from(dot(run.beams[0].aim, v(0.0, 0.0, -1.0))).acos().to_degrees();
        assert!(off <= 30.0, "{off} deg off the bow");
        assert_eq!((off - 28.0).abs() > 1.0, inside, "{off} deg off the bow: on the part, or on the middle");
    }
}

#[test]
fn a_target_behind_its_own_hull_is_left_though_it_lies_in_the_cone() {
    let mut run = coned(60.0, -20.0);
    let (hits, _) = run.steps(180);
    assert!(hits.is_empty());
    assert_eq!(run.beams[0].target, 0, "it does not hold it either");
}
