// The radar kernel's unit tests (M5-T25), beside the kernel and outside its engine-free guard (test builds only): which
// contacts the plot flags as unidentified, each contact's category and shape, and the mark buffers.
use super::*;

// A plain ship's mark (`Targetable.RadarMark.SHIP`).
const MARK_SHIP: u8 = 0;

const POSITIONS: [Vector3; 3] = [
    Vector3::new(0.0, 0.0, -4000.0),
    Vector3::new(0.0, 0.0, -6000.0),
    Vector3::new(0.0, 0.0, -9000.0),
];
// Faction 0 friendly, 1 neutral, 2 hostile.
const RELATIONS: [u8; 3] = [RELATION_FRIENDLY, 1, RELATION_HOSTILE];

fn plot_with(reach: &[f64], known_id: i64, faction_ix: &[i32], marks: &[u8]) -> Plot {
    let ids = [1_i64, 2, 3];
    let contacts = Contacts {
        ids: &ids,
        positions: &POSITIONS,
        reach,
        faction_ix,
        marks,
        faction_relations: &RELATIONS,
    };
    let mut out = Plot::default();
    plot(&contacts, Vector3::ZERO, &Basis::IDENTITY, 0, 5000.0, known_id, &mut out);
    out
}

fn plot_of(reach: &[f64], known_id: i64) -> Plot {
    plot_with(reach, known_id, &[0, 0, 0], &[MARK_SHIP; 3])
}

// Drawn far to near: ids 3, 2, 1.
#[test]
fn a_silent_contact_beyond_the_identification_range_is_unknown() {
    let p = plot_of(&[0.0, 0.0, 0.0], 0);
    assert_eq!(p.order, vec![2, 1, 0]);
    assert_eq!(p.unknown, vec![1, 1, 0]);
}

#[test]
fn a_broadcast_or_an_identified_selection_is_known_at_any_range() {
    let p = plot_of(&[0.0, 15000.0, 0.0], 3);
    assert_eq!(p.unknown, vec![0, 0, 0]);
    let p = plot_of(&[0.0, 0.0, 0.0], 2);
    assert_eq!(p.unknown, vec![1, 0, 0]);
}

// The category follows the target menu's order of tests, and the shape follows the category, a station's
// rectangle aside.
#[test]
fn each_contact_takes_its_categorys_shape() {
    assert_eq!(category(false, MARK_SHIP, RELATION_FRIENDLY), CATEGORY_ALLY);
    assert_eq!(category(false, MARK_SHIP, RELATION_HOSTILE), CATEGORY_ENEMY);
    assert_eq!(category(false, MARK_SHIP, 1), CATEGORY_CIVILIAN, "another people's warship is civilian");
    assert_eq!(category(false, MARK_CIVILIAN, RELATION_FRIENDLY), CATEGORY_CIVILIAN, "own people's freighter");
    assert_eq!(category(false, MARK_CIVILIAN, RELATION_HOSTILE), CATEGORY_ENEMY, "a hostile civilian is an enemy");
    assert_eq!(category(false, MARK_NAVIGATION, RELATION_HOSTILE), CATEGORY_NAVIGATION, "a gate is a place");
    assert_eq!(category(true, MARK_NAVIGATION, RELATION_FRIENDLY), CATEGORY_UNKNOWN);
    assert_eq!(category(false, MARK_STATION, RELATION_FRIENDLY), CATEGORY_ALLY, "a station by its relation");
    assert_eq!(shape(CATEGORY_ALLY, MARK_SHIP), SHAPE_CIRCLE);
    assert_eq!(shape(CATEGORY_ENEMY, MARK_SHIP), SHAPE_DIAMOND);
    assert_eq!(shape(CATEGORY_CIVILIAN, MARK_CIVILIAN), SHAPE_TRIANGLE);
    assert_eq!(shape(CATEGORY_NAVIGATION, MARK_NAVIGATION), SHAPE_PLUS);
    assert_eq!(shape(CATEGORY_UNKNOWN, MARK_SHIP), SHAPE_CROSS);
    for c in [CATEGORY_ALLY, CATEGORY_ENEMY, CATEGORY_CIVILIAN] {
        assert_eq!(shape(c, MARK_STATION), SHAPE_STATION, "a station is a rectangle in every relation");
    }
}

#[test]
fn the_plot_carries_each_drawn_contacts_category_and_shape() {
    // Far to near: contact 2 (hostile station, 9 km broadcasting), 1 (neutral warship, unknown at 6 km), 0 (friendly freighter).
    let p = plot_with(&[0.0, 0.0, 1.0e5], 0, &[0, 1, 2], &[MARK_CIVILIAN, MARK_SHIP, MARK_STATION]);
    assert_eq!(p.order, vec![2, 1, 0]);
    assert_eq!(p.categories, vec![CATEGORY_ENEMY, CATEGORY_UNKNOWN, CATEGORY_CIVILIAN]);
    assert_eq!(p.shapes, vec![SHAPE_STATION, SHAPE_CROSS, SHAPE_TRIANGLE]);
}

#[test]
fn a_faction_index_outside_the_relations_plots_nothing() {
    let p = plot_with(&[0.0, 0.0, 0.0], 0, &[0, 3, 0], &[MARK_SHIP; 3]);
    assert!(p.order.is_empty());
    let p = plot_with(&[0.0, 0.0, 0.0], 0, &[0, 0, 0], &[MARK_SHIP; 2]);
    assert!(p.order.is_empty(), "a short mark column too");
}

// The mark buffers (M5-T34): a backing under every contact, plain and hollow marks by shape without the selection,
// in the plot's order.
// The counts, the plain buffers by shape, the rim ones by shape and the backings.
type Dots = (DotCounts, Vec<Vec<f32>>, Vec<Vec<f32>>, Vec<f32>);

fn dots_of(shapes: &[u8], rims: &[u8], selected: i32, backings: bool) -> Dots {
    let units: Vec<Vector2> = (0..rims.len()).map(|i| Vector2::new(i as f32, -(i as f32))).collect();
    let colours: Vec<Color> = (0..rims.len()).map(|i| Color::from_rgba(i as f32, 0.5, 0.25, 1.0)).collect();
    let counts = dot_counts(shapes, rims, selected, backings);
    let mut plain: Vec<Vec<f32>> = (0..SHAPES).map(|s| vec![0.0; counts.plain[s] * DOT_STRIDE]).collect();
    let mut rim: Vec<Vec<f32>> = (0..SHAPES).map(|s| vec![0.0; counts.rim[s] * DOT_STRIDE]).collect();
    let mut backing = vec![0.0; counts.backing * DOT_STRIDE];
    let mut buffers = DotBuffers {
        plain: plain.iter_mut().map(|b| b.as_mut_slice()).collect(),
        rim: rim.iter_mut().map(|b| b.as_mut_slice()).collect(),
        backing: &mut backing,
    };
    fill_dots(
        &units,
        &colours,
        shapes,
        rims,
        selected,
        Vector2::new(100.0, 50.0),
        10.0,
        (5.5, 3.0),
        Color::from_rgba(0.0, 0.0, 0.0, 0.8),
        &mut buffers,
    );
    (counts, plain, rim, backing)
}

const C: u8 = SHAPE_CIRCLE;
const D: u8 = SHAPE_DIAMOND;

#[test]
fn the_counts_leave_out_the_selection_and_the_backings_cover_all() {
    let shapes = [C, D, C, C, D];
    let rims = [0_u8, 1, 0, 1, 0];
    let counts = dot_counts(&shapes, &rims, -1, true);
    assert_eq!((counts.plain[C as usize], counts.plain[D as usize]), (2, 1));
    assert_eq!((counts.rim[C as usize], counts.rim[D as usize]), (1, 1));
    assert_eq!(counts.backing, 5);
    let counts = dot_counts(&shapes, &rims, 1, false);
    assert_eq!((counts.rim[D as usize], counts.backing), (0, 0));
    let counts = dot_counts(&shapes, &rims, 4, true);
    assert_eq!(counts.plain[D as usize], 0);
    assert_eq!(dot_counts(&shapes, &rims, 9, true).plain.iter().sum::<usize>(), 3);
    assert_eq!(dot_counts(&[], &[], -1, true), DotCounts::default());
    assert_eq!(dot_counts(&[SHAPES as u8], &[0], -1, false), DotCounts::default(), "no shape, no mark");
}

#[test]
fn the_buffers_hold_each_mark_where_the_screen_puts_it() {
    let (counts, plain, rim, backing) = dots_of(&[C, D, C, C, D], &[0, 1, 0, 1, 0], 2, true);
    assert_eq!((counts.plain[C as usize], counts.plain[D as usize], counts.backing), (1, 1, 5));
    // Contact 4 is the plain diamond: unit (4, -4) at centre (100, 50), radius 10 px, mark radius 3.
    assert_eq!(&plain[D as usize][..DOT_STRIDE], &[3.0, 0.0, 0.0, 140.0, 0.0, 3.0, 0.0, 10.0, 4.0, 0.5, 0.25, 1.0]);
    assert_eq!(plain[C as usize][3], 100.0, "contact 0 the plain circle");
    // The rim ones: contact 1 a diamond, contact 3 a circle.
    assert_eq!(rim[D as usize][3], 110.0);
    assert_eq!(rim[C as usize][3], 130.0);
    // The backings: all five, the selection's among them, in the shadow colour and its radius.
    assert_eq!(backing[2 * DOT_STRIDE], 5.5);
    assert_eq!(backing[2 * DOT_STRIDE + 3], 120.0);
    assert_eq!(backing[2 * DOT_STRIDE + 11], 0.8);
}

#[test]
fn a_multimesh_grows_only_when_it_must() {
    assert_eq!(grown_capacity(0, 0), 0);
    assert_eq!(grown_capacity(64, 0), 0);
    assert_eq!(grown_capacity(64, 40), 64);
    assert_eq!(grown_capacity(64, 65), 128);
    assert_eq!(grown_capacity(8, 100), 100);
    assert_eq!(grown_capacity(0, 7), 7);
}

// Code review (M5-T47): a short column refuses the whole plot instead of dropping the contacts past its end.
#[test]
fn columns_of_different_lengths_plot_nothing() {
    let ids = [1_i64, 2, 3];
    let positions = [Vector3::new(0.0, 0.0, -100.0), Vector3::new(0.0, 0.0, -200.0)];
    let contacts = Contacts {
        ids: &ids,
        positions: &positions,
        reach: &[0.0, 0.0, 0.0],
        faction_ix: &[0, 0, 0],
        marks: &[0, 0, 0],
        faction_relations: &RELATIONS,
    };
    let mut out = Plot::default();
    out.order.push(7);
    let ok = plot(&contacts, Vector3::ZERO, &Basis::IDENTITY, 0, 5000.0, 0, &mut out);
    assert!(!ok);
    assert!(out.order.is_empty());
    assert_eq!(out.selected, -1);
}

// Code review (M5-T47): a second plot reuses the first one's buffers and gives the same answer.
#[test]
fn a_second_plot_reuses_its_buffers_and_matches_the_first() {
    let first = plot_of(&[0.0, 0.0, 0.0], 0);
    let mut again = first;
    let ids = [1_i64, 2, 3];
    let contacts = Contacts {
        ids: &ids,
        positions: &POSITIONS,
        reach: &[0.0, 0.0, 0.0],
        faction_ix: &[0, 0, 0],
        marks: &[0, 0, 0],
        faction_relations: &RELATIONS,
    };
    let capacity = again.scratch_keys.capacity();
    assert!(plot(&contacts, Vector3::ZERO, &Basis::IDENTITY, 0, 5000.0, 0, &mut again));
    assert_eq!(again.order, vec![2, 1, 0]);
    assert_eq!(again.unknown, vec![1, 1, 0]);
    assert!(capacity >= 3 && again.scratch_keys.capacity() == capacity, "no new key buffer");
}

