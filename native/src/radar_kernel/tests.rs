// The radar kernel's unit tests (M5-T25), beside the kernel and outside its engine-free guard (test builds only): which
// contacts the plot flags as unidentified, each contact's category and shape, and the mark buffers.
use super::*;

const POSITIONS: [Vector3; 3] = [
    Vector3::new(0.0, 0.0, -4000.0),
    Vector3::new(0.0, 0.0, -6000.0),
    Vector3::new(0.0, 0.0, -9000.0),
];
// Faction 0 friendly, 1 a neutral of no people, 2 hostile.
const RELATIONS: [u8; 3] = [FRIENDLY, 1, HOSTILE];

fn plot_with(reach: &[f64], known_id: i64, faction_ix: &[i32], marks: &[u8]) -> Plot {
    let ids = [1_i64, 2, 3];
    let contacts = Contacts {
        ids: &ids,
        positions: &POSITIONS,
        reach,
        faction_ix,
        marks,
        extents: &[0.0; 3],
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
    assert_eq!(category(false, MARK_SHIP, FRIENDLY), CATEGORY_ALLY);
    assert_eq!(category(false, MARK_SHIP, HOSTILE), CATEGORY_ENEMY);
    assert_eq!(category(false, MARK_SHIP, 1), CATEGORY_CIVILIAN, "a neutral of no people");
    assert_eq!(category(false, MARK_CIVILIAN, FRIENDLY), CATEGORY_CIVILIAN, "own people's freighter");
    assert_eq!(category(false, MARK_CIVILIAN, HOSTILE), CATEGORY_ENEMY, "a hostile civilian is an enemy");
    assert_eq!(category(false, MARK_NAVIGATION, HOSTILE), CATEGORY_NAVIGATION, "a gate is a place");
    assert_eq!(category(true, MARK_NAVIGATION, FRIENDLY), CATEGORY_UNKNOWN);
    assert_eq!(category(false, MARK_STATION, FRIENDLY), CATEGORY_ALLY, "a station by its relation");
    assert_eq!(shape(CATEGORY_ALLY, MARK_SHIP), SHAPE_CIRCLE);
    assert_eq!(shape(CATEGORY_ENEMY, MARK_SHIP), SHAPE_DIAMOND);
    assert_eq!(shape(CATEGORY_CIVILIAN, MARK_CIVILIAN), SHAPE_TRIANGLE);
    assert_eq!(shape(CATEGORY_MILITARY, MARK_SHIP), SHAPE_TRIANGLE, "neither friend nor foe");
    assert_eq!(shape(CATEGORY_NAVIGATION, MARK_NAVIGATION), SHAPE_PLUS);
    assert_eq!(shape(CATEGORY_UNKNOWN, MARK_SHIP), SHAPE_CROSS);
    for c in [CATEGORY_ALLY, CATEGORY_ENEMY, CATEGORY_CIVILIAN, CATEGORY_MILITARY] {
        assert_eq!(shape(c, MARK_STATION), SHAPE_STATION, "a station is a rectangle in every relation");
    }
}

// A neutral people's ships are its military unless they are civilians; its stations and buoys are not.
#[test]
fn a_neutral_peoples_warship_is_military() {
    assert_eq!(category(false, MARK_SHIP, RELATION_PEOPLE), CATEGORY_MILITARY);
    assert_eq!(category(false, MARK_CIVILIAN, RELATION_PEOPLE), CATEGORY_CIVILIAN, "its freighter");
    assert_eq!(category(false, MARK_STATION, RELATION_PEOPLE), CATEGORY_CIVILIAN, "its station");
    assert_eq!(category(false, MARK_NAVIGATION, RELATION_PEOPLE), CATEGORY_NAVIGATION);
    assert_eq!(category(true, MARK_SHIP, RELATION_PEOPLE), CATEGORY_UNKNOWN);
    assert!(usize::from(CATEGORY_MILITARY) < CATEGORIES, "the palette holds its color");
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
        &[],
        selected,
        Vector2::new(100.0, 50.0),
        10.0,
        (5.5, 3.0, 2.0),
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
        extents: &[0.0; 3],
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
        extents: &[0.0; 3],
        faction_relations: &RELATIONS,
    };
    let capacity = again.scratch_keys.capacity();
    assert!(plot(&contacts, Vector3::ZERO, &Basis::IDENTITY, 0, 5000.0, 0, &mut again));
    assert_eq!(again.order, vec![2, 1, 0]);
    assert_eq!(again.unknown, vec![1, 1, 0]);
    assert!(capacity >= 3 && again.scratch_keys.capacity() == capacity, "no new key buffer");
}


// The maintainer's review (M10-T128): Babylon 5 stayed a small rectangle however close the player came. A station's
// rectangle now takes its real size on the display as the range falls, today's mark as the floor and a cap.
const B5_EXTENT_M: f64 = 4000.0;
const STATION_HALF_WIDTH: f32 = 6.5 / 3.0;
const RADAR_PX: f32 = 78.0;
const DOT_PX: f32 = 3.0;

#[test]
fn a_stations_extent_on_the_display_grows_as_the_range_falls() {
    let ranges = [40000.0, 25000.0, 18000.0, 12000.0, 9000.0, 6000.0, 4500.0, 2000.0, 0.0];
    let extents: Vec<f64> = ranges.iter().map(|&r| extent_on_radar(r, B5_EXTENT_M)).collect();
    for pair in extents.windows(2) {
        assert!(pair[1] >= pair[0] - 1e-12, "never smaller nearer: {extents:?}");
    }
    assert!(extents[3] > 2.0 * extents[1], "it grows between the display's edge and 12 km: {extents:?}");
    // Inside the linear 5 km the display is to scale: 0.6 of the radius for 5 km.
    let to_scale = B5_EXTENT_M * LINEAR_RADIUS / LINEAR_RANGE_M;
    assert!((extents[8] - to_scale).abs() < 1e-12, "true scale on top of the station");
    assert!((extent_on_radar(1000.0, 500.0) - 500.0 * LINEAR_RADIUS / LINEAR_RANGE_M).abs() < 1e-12);
    assert_eq!(extent_on_radar(8000.0, 0.0), 0.0, "no extent, no size");
}

#[test]
fn a_stations_mark_is_floored_at_todays_size_and_capped() {
    let scale = |range_m: f64| mark_scale(extent_on_radar(range_m, B5_EXTENT_M) as f32, RADAR_PX, DOT_PX, STATION_HALF_WIDTH);
    assert_eq!(scale(24000.0), DOT_PX, "far out it is today's rectangle");
    assert_eq!(mark_scale(0.0, RADAR_PX, DOT_PX, STATION_HALF_WIDTH), DOT_PX, "every other mark keeps its size");
    let cap = STATION_CAP * RADAR_PX / STATION_HALF_WIDTH;
    assert_eq!(scale(0.0), cap, "alongside, the cap");
    let mut last = DOT_PX;
    let mut grew = false;
    for k in 0..=50 {
        let s = scale(25000.0 - 500.0 * f64::from(k));
        assert!(s >= last && (DOT_PX..=cap).contains(&s), "between the floor and the cap, never shrinking: {s} after {last}");
        grew |= s > DOT_PX && s < cap;
        last = s;
    }
    assert!(grew, "it passes through sizes between the two");
}

#[test]
fn the_plot_sizes_only_an_identified_station_inside_the_sensors() {
    let ids = [1_i64, 2, 3];
    let positions = [
        Vector3::new(0.0, 0.0, -3000.0),
        Vector3::new(0.0, 0.0, -6000.0),
        Vector3::new(0.0, 0.0, -30000.0),
    ];
    let contacts = Contacts {
        ids: &ids,
        positions: &positions,
        reach: &[0.0, 1.0e6, 1.0e6],
        faction_ix: &[0, 0, 0],
        marks: &[MARK_SHIP, MARK_STATION, MARK_STATION],
        extents: &[B5_EXTENT_M, B5_EXTENT_M, B5_EXTENT_M],
        faction_relations: &RELATIONS,
    };
    let mut p = Plot::default();
    assert!(plot(&contacts, Vector3::ZERO, &Basis::IDENTITY, 0, 5000.0, 0, &mut p));
    // Far to near: the station on the rim, the near station, the ship.
    assert_eq!(p.order, vec![2, 1, 0]);
    assert_eq!(p.extents[0], 0.0, "on the rim a station is a hollow mark");
    assert!((p.extents[1] - extent_on_radar(6000.0, B5_EXTENT_M) as f32).abs() < 1e-6);
    assert_eq!(p.extents[2], 0.0, "a ship never grows");
}

#[test]
fn the_buffers_draw_a_station_at_its_scale() {
    let units = [Vector2::new(0.1, 0.0), Vector2::new(0.2, 0.0)];
    let colours = [Color::from_rgba(1.0, 1.0, 1.0, 1.0); 2];
    let shapes = [SHAPE_STATION, SHAPE_CIRCLE];
    let rims = [0_u8, 0];
    let extents = [0.3_f32, 0.0];
    let counts = dot_counts(&shapes, &rims, -1, false);
    let mut plain: Vec<Vec<f32>> = (0..SHAPES).map(|s| vec![0.0; counts.plain[s] * DOT_STRIDE]).collect();
    let mut rim: Vec<Vec<f32>> = (0..SHAPES).map(|_| Vec::new()).collect();
    let mut backing = Vec::new();
    let mut buffers = DotBuffers {
        plain: plain.iter_mut().map(|b| b.as_mut_slice()).collect(),
        rim: rim.iter_mut().map(|b| b.as_mut_slice()).collect(),
        backing: &mut backing,
    };
    let sizes = (6.0, DOT_PX, STATION_HALF_WIDTH);
    fill_dots(&units, &colours, &shapes, &rims, &extents, -1, Vector2::ZERO, RADAR_PX, sizes, Color::BLACK, &mut buffers);
    let station = mark_scale(0.3, RADAR_PX, DOT_PX, STATION_HALF_WIDTH);
    assert!(station > DOT_PX);
    assert_eq!((plain[SHAPE_STATION as usize][0], plain[SHAPE_STATION as usize][5]), (station, station));
    assert_eq!(plain[SHAPE_CIRCLE as usize][0], DOT_PX, "the ship keeps its size");
}

#[test]
fn a_station_drawn_by_its_hull_has_a_ships_mark_on_its_nearest_point() {
    assert_eq!(mark_scale(BY_HULL as f32, RADAR_PX, DOT_PX, STATION_HALF_WIDTH) * STATION_HALF_WIDTH, DOT_PX);
    let contacts = Contacts {
        ids: &[1, 2],
        positions: &[Vector3::new(0.0, 0.0, -30_000.0), Vector3::new(0.0, 0.0, -500.0)],
        reach: &[1.0e6; 2],
        faction_ix: &[0; 2],
        marks: &[MARK_STATION; 2],
        extents: &[BY_HULL; 2],
        faction_relations: &RELATIONS,
    };
    let mut p = Plot::default();
    assert!(plot(&contacts, Vector3::ZERO, &Basis::IDENTITY, 0, 5000.0, 0, &mut p));
    assert_eq!(p.extents, [0.0, BY_HULL as f32], "on the rim it stays a station's mark");
}
