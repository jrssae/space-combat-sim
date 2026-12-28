// The instances of the tier's far hulls (`tier_draw.rs`): the swap to a far mesh, what turns, what is held, what each batch holds.
use super::*;
use crate::rotors::Rotor;
use crate::tier::{KIND_CAPITAL, TierRows};

const NONE: Pose = (Basis::IDENTITY, Vector3::ZERO);

fn part(batch: usize) -> Part {
    Part { batch, section: None, held: None, at: NONE, middle: Vector3::ZERO, reach: 10.0, end_m: 0.0, custom: [0.0; 4], tinted: false }
}

fn ship(t: &mut TierRows, id: i64, distance: f32) -> usize {
    let at = Vector3::new(0.0, 0.0, -distance);
    let i = t.add(KIND_CAPITAL, id, 0, -id, 0, at, Vector3::ZERO, Basis::IDENTITY, Vector3::ZERO, 0).unwrap();
    t.proxy[i] = 0;
    i
}

// Batch 0 the full hull, 1 the far mesh and 2 to 9 its faded copies.
fn swapping() -> Look {
    let swap = Swap { section: None, near: vec![part(0)], levels: vec![level(11_000.0, 12_000.0, 1)] };
    Look { swaps: vec![swap], ..Look::default() }
}

fn level(from_m: f64, to_m: f64, batch: usize) -> Level {
    Level { middle: Vector3::ZERO, from_m, to_m, parts: vec![part(batch)] }
}

fn drawn(t: &TierRows, looks: &[Look]) -> (usize, Batches) {
    turning(t, &Rotors::default(), looks)
}

fn turning(t: &TierRows, rotors: &Rotors, looks: &[Look]) -> (usize, Batches) {
    let mut out = Batches::default();
    let shown = fill(t, rotors, looks, &view(1.0, 1.0), &mut out);
    (shown, out)
}

fn view(zoom: f64, swap_scale: f64) -> View {
    View { eye: Vector3::ZERO, zoom, swap_scale, offset: Vector3::ZERO }
}

fn counts(out: &Batches) -> Vec<usize> {
    out.data.iter().map(|d| d.len() / STRIDE).collect()
}

#[test]
fn the_far_mesh_fades_in_over_the_full_hull_which_goes_only_once_it_is_opaque() {
    let mut t = TierRows::default();
    ship(&mut t, 1, 10_500.0);
    let mut last = 0;
    for metres in (10_500..12_500).step_by(20) {
        t.positions[0] = Vector3::new(0.0, 0.0, -(metres as f32));
        let (shown, out) = drawn(&t, &[swapping()]);
        assert_eq!(shown, 1);
        let c = counts(&out);
        let full = c.first() == Some(&1);
        let far: Vec<usize> = (1..c.len()).filter(|&k| c[k] == 1).collect();
        assert!(far.len() <= 1 && (full || !far.is_empty()), "{metres} m: never nothing, never its far mesh twice");
        assert_eq!(full, metres < 12_000, "{metres} m: the full hull stays under the fade");
        let step = match far.first() {
            None => 0,
            Some(1) => FADE_STEPS + 1,
            Some(k) => k - 1,
        };
        assert!(step == last || step == last + 1, "{metres} m: its opacity climbs a step at a time");
        last = step;
    }
    assert_eq!(last, FADE_STEPS + 1);
}

#[test]
fn the_fade_follows_the_engine_and_an_instant_swap_has_none() {
    assert_eq!(far_alpha(11_500.0, 11_000.0, 12_000.0), 0.5);
    assert!((far_alpha(11_250.0, 11_000.0, 12_000.0) - 0.15625).abs() < 1e-12);
    assert_eq!((fade_batch(0.01), fade_batch(0.5), fade_batch(0.99)), (1, 1 + FADE_STEPS / 2, FADE_STEPS));
    assert_eq!(far_alpha(3.0, 0.0, 0.0), 1.0, "always the far mesh");
    assert_eq!(far_alpha(3.0e7, 1.0e9, 1.0e9), 0.0, "never");
}

#[test]
fn the_swap_goes_out_with_the_scale_and_its_fade_with_it() {
    let mut t = TierRows::default();
    ship(&mut t, 1, 23_000.0);
    let mut out = Batches::default();
    let mut drawn_at = |metres: f32, scale: f64| {
        t.positions[0] = Vector3::new(0.0, 0.0, -metres);
        assert_eq!(fill(&t, &Rotors::default(), &[swapping()], &view(1.0, scale), &mut out), 1);
        (0..out.data.len()).filter(|&k| !out.data[k].is_empty()).collect::<Vec<_>>()
    };
    assert_eq!(drawn_at(23_000.0, 1.0), [1], "past the swap: the far mesh alone");
    assert_eq!(drawn_at(21_900.0, 2.0), [0], "twice as far out: not begun");
    assert_eq!(drawn_at(23_000.0, 2.0), [0, 1 + fade_batch(0.5)], "half way at twice its middle");
    assert_eq!(drawn_at(24_100.0, 2.0), [1]);
    assert_eq!(drawn_at(49_000.0, 13.45), [0], "a 6 degree lens: the full hull as far as anything is drawn");
}

#[test]
fn three_levels_fade_one_over_the_other_and_never_leave_a_gap() {
    let mut t = TierRows::default();
    ship(&mut t, 1, 1_000.0);
    t.own[0].marks = vec![(Some(0), part(30))];
    let levels = vec![level(4_000.0, 5_000.0, 1), level(8_000.0, 9_000.0, 10), level(13_000.0, 14_000.0, 20)];
    let looks = [Look { swaps: vec![Swap { section: None, near: vec![part(0)], levels }], ..Look::default() }];
    let mut out = Batches::default();
    for scale in [1.0, 2.0] {
        for metres in (3_000..15_000).step_by(50) {
            t.positions[0] = Vector3::new(0.0, 0.0, -(metres as f32 * scale as f32));
            assert_eq!(fill(&t, &Rotors::default(), &looks, &view(1.0, scale), &mut out), 1);
            let drawn: Vec<usize> = (0..out.data.len()).filter(|&k| !out.data[k].is_empty()).collect();
            let whole: Vec<usize> = drawn.iter().copied().filter(|k| [0, 1, 10, 20].contains(k)).collect();
            let want = [(5_000, 0), (9_000, 1), (14_000, 10)].iter().find(|(to, _)| metres < *to).map_or(20, |&(_, k)| k);
            assert_eq!(whole, [want], "{metres} m: one level whole, whatever fades in over it");
            assert_eq!(drawn.contains(&30), metres < 5_000, "{metres} m: the marks go with the full hull");
            assert!(drawn.len() - whole.len() - usize::from(drawn.contains(&30)) <= 1, "{metres} m: one fade at a time");
        }
    }
}

#[test]
fn a_section_stands_as_the_ships_drum_is_turned_and_carries_its_swap_with_it() {
    let mut t = TierRows::default();
    ship(&mut t, 1, 20_000.0);
    t.bases[0] = Basis::from_axis_angle(Vector3::new(0.0, 1.0, 0.0), 0.7);
    let axis = Vector3::new(0.0, 0.0, 1.0);
    let pivot = Vector3::new(0.0, 5.0, 100.0);
    let mut look = swapping();
    look.sections.push(1);
    let piece = Rotor { body: 11, hull: -11, pivot, axis, spin: 0.25, reach_m: 50.0, turn: 1.0, near: false, folded: false, stand: None, axle: None, swing: None };
    let mut rotors = Rotors::default();
    rotors.set(1, vec![Rotor { turn: 0.3, ..piece.clone() }, piece]);
    rotors.turn_on(1, 2.0);
    look.swaps[0].section = Some(0);
    look.swaps[0].levels[0].parts[0].section = Some(0);
    let (_, out) = turning(&t, &rotors, &[look]);
    let want = t.bases[0] * Basis::from_axis_angle(axis, 1.5);
    let at = t.positions[0] + t.bases[0] * pivot;
    let got = &out.data[1];
    for (k, row) in want.rows.iter().enumerate() {
        for (j, w) in [row.x, row.y, row.z].into_iter().enumerate() {
            assert!((got[k * 4 + j] - w).abs() < 1e-5, "row {k} column {j}");
        }
    }
    assert!((got[3] - at.x).abs() < 1e-2 && (got[7] - at.y).abs() < 1e-2 && (got[11] - at.z).abs() < 1e-2);
}

#[test]
fn a_gun_stands_as_its_own_ship_holds_it_until_its_range_ends() {
    let mut t = TierRows::default();
    ship(&mut t, 1, 15_000.0);
    ship(&mut t, 2, 15_000.0);
    t.own[0].held = vec![(Basis::from_axis_angle(Vector3::new(0.0, 1.0, 0.0), std::f32::consts::FRAC_PI_2), Vector3::new(7.0, 0.0, 0.0))];
    let mut gun = part(0);
    gun.held = Some(0);
    gun.at = (Basis::IDENTITY, Vector3::new(0.0, 0.0, 2.0));
    gun.end_m = 20_000.0;
    let looks = [Look { loose: vec![gun], ..Look::default() }];
    let (shown, out) = drawn(&t, &looks);
    assert_eq!((shown, counts(&out)), (2, vec![1]), "a ship with no pose for it draws none");
    assert!((out.data[0][3] - 9.0).abs() < 1e-4, "its own place, then the way it points");
    t.positions[0].z = -20_100.0;
    assert_eq!(counts(&drawn(&t, &looks).1).iter().sum::<usize>(), 0, "past its range");
}

#[test]
fn a_light_too_faint_for_the_view_is_left_out_and_a_longer_lens_shows_it_again() {
    let mut t = TierRows::default();
    ship(&mut t, 1, 15_000.0);
    let mut light = part(0);
    light.end_m = -10_000.0;
    let looks = [Look { loose: vec![light], ..Look::default() }];
    let mut out = Batches::default();
    for (zoom, seen) in [(1.0, 0), (1.4, 0), (1.6, 1), (7.0, 1)] {
        assert_eq!(fill(&t, &Rotors::default(), &looks, &view(zoom, 1.0), &mut out), 1);
        assert_eq!(counts(&out).iter().sum::<usize>(), seen, "zoom {zoom}");
    }
}

#[test]
fn a_ships_marks_go_with_the_full_hull_and_its_coloring_is_its_own() {
    let mut t = TierRows::default();
    ship(&mut t, 1, 10_500.0);
    ship(&mut t, 2, 14_000.0);
    let mut letter = part(10);
    letter.custom = [0.25, 0.5, 0.1, 0.1];
    for own in &mut t.own {
        own.tint = 9.0;
        own.marks = vec![(Some(0), letter.clone())];
    }
    let mut look = swapping();
    look.swaps[0].near[0].tinted = true;
    let looks = [look];
    let (_, out) = drawn(&t, &looks);
    assert_eq!(counts(&out)[10], 1, "the far one's letters went with its full hull");
    assert_eq!(out.data[10][12..], letter.custom);
    assert_eq!(out.data[0][12..], [9.0, 0.0, 0.0, 0.0]);
    t.own[1].marks[0].0 = None;
    assert_eq!(counts(&drawn(&t, &looks).1)[10], 2, "a hull with no far mesh keeps its letters");
}

#[test]
fn a_batch_has_a_box_round_all_its_instances_and_nothing_of_the_frame_before() {
    let mut t = TierRows::default();
    ship(&mut t, 1, 13_000.0);
    ship(&mut t, 2, 15_000.0);
    let mut out = Batches::default();
    let moved = View { offset: Vector3::new(100.0, 0.0, 0.0), ..view(1.0, 1.0) };
    assert_eq!(fill(&t, &Rotors::default(), &[swapping()], &moved, &mut out), 2);
    assert_eq!(counts(&out)[1], 2, "one batch for both");
    assert_eq!(out.boxes[1], (Vector3::new(90.0, -10.0, -15_010.0), Vector3::new(110.0, 10.0, -12_990.0)));
    t.dotted[0] = true;
    assert_eq!(fill(&t, &Rotors::default(), &[swapping()], &view(1.0, 1.0), &mut out), 1);
    assert_eq!(counts(&out)[1], 1, "a dot has no hull");
    assert_eq!(out.boxes[1].0.z, -15_010.0);
    t.own[1].tint = 4.0;
    t.remove(1);
    assert_eq!(t.own[0].tint, 4.0, "the last row brings its own into the gap");
}
