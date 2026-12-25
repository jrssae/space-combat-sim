// Real capital ships before the grid's guns: a hull with a surface of its own, as the station has, and a turning section that
// goes by its name, in play and as a far row of the low-attention tier.
use super::*;
use crate::rows::FarPart;

const OMEGA: i64 = 7;
const DRUM: i64 = 8;

// A box of half extents `half` about `centre`, packed as `set_surface` takes it.
fn boxed(centre: [f64; 3], half: [f64; 3]) -> Vec<f64> {
    [
        &[0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0][..],
        &centre[..],
        &half[..],
    ]
    .concat()
}

// Adds a surface of `packed` volumes to body `body`, part of `named_by` (0: a ship of its own).
fn surfaced(rows: &mut Rows, body: i64, packed: &[f64], named_by: i64) {
    let mut made = surface::from_packed(packed, 0.0);
    made.named_by = named_by;
    let mut all = rows
        .surfaces
        .as_ref()
        .map_or_else(HashMap::new, |a| (**a).clone());
    all.insert(body, Arc::new(made));
    rows.surfaces = Some(Arc::new(all));
    if let Some(r) = rows.body_ids.iter().position(|&b| b == body) {
        rows.roles[r] = ROLE_SURFACE;
    }
    rows.hull_ids = rows.body_ids.clone();
}

// The station and an Omega of `faction` at `at` (row 1), 400 m long down z, with a drum about its middle (row 2, no rigid body).
fn omega_rows(faction: u32, at: Vector3) -> Rows {
    omega_rows_and(faction, at, &[])
}

// The same with `others` after it.
fn omega_rows_and(faction: u32, at: Vector3, others: &[(i64, u32, Vector3, bool)]) -> Rows {
    let mut rows = rows_with(
        &[
            &[(OMEGA, faction, at, true), (DRUM, faction, at, true)],
            others,
        ]
        .concat(),
        0.0,
    );
    rows.rigid[2] = false;
    rows.flags[2] = FLAG_HULL_ACTIVE;
    surfaced(
        &mut rows,
        OMEGA,
        &[
            boxed([0.0, 0.0, -130.0], [20.0, 20.0, 70.0]),
            boxed([0.0, 0.0, 120.0], [20.0, 20.0, 80.0]),
        ]
        .concat(),
        0,
    );
    surfaced(
        &mut rows,
        DRUM,
        &boxed([0.0, 0.0, 0.0], [50.0, 50.0, 40.0]),
        OMEGA,
    );
    rows
}

// The same Omega far from the player: its row a tier row, its drum no row but a part the tier keeps.
fn far_omega_rows(faction: u32, at: Vector3) -> Rows {
    let near = omega_rows(faction, at);
    let mut rows = rows_with(&[(OMEGA, faction, at, true)], 0.0);
    rows.surfaces = near.surfaces;
    rows.hull_ids = rows.body_ids.clone();
    rows.roles[1] = ROLE_SURFACE;
    rows.flags[1] = FLAG_TIER;
    rows.far_parts.push(FarPart {
        body: DRUM,
        hull: OMEGA,
        basis: Basis::IDENTITY,
        origin: at,
        velocity: Vector3::ZERO,
    });
    rows
}

fn surface_rows(rows: &Rows) -> Vec<usize> {
    let mut out = Vec::new();
    surface_rows_of(rows, &finder(rows), &[STATION, OMEGA, DRUM], &mut out);
    out
}

fn picked(rows: &Rows, m: &PickMount, latch: &Latch) -> i64 {
    let grid = grid_of(rows);
    let (mut query, mut found, relations) = (Query::default(), Vec::new(), table());
    let surface_rows = surface_rows(rows);
    let mut ctx = PickCtx {
        relations: &relations,
        stride: STRIDE,
        latch,
        surface_rows: &surface_rows,
        grid: &grid,
        query: &mut query,
        found: &mut found,
    };
    pick(rows, &finder(rows), m, &mut ctx)
}

#[test]
fn the_heavy_cannon_picks_a_capital_with_a_hull_of_its_own_near_and_far() {
    let at = Vector3::new(0.0, 4000.0, 0.0);
    for (name, rows) in [
        ("in play", omega_rows(1, at)),
        ("a far row", far_omega_rows(1, at)),
    ] {
        let heavy = gun(MOUNT_HEAVY, 6000.0);
        assert_eq!(
            picked(&rows, &heavy, &Latch::default()),
            0,
            "{name}: never first"
        );
        assert_eq!(
            picked(&rows, &heavy, &free_against(&[1])),
            OMEGA,
            "{name}: the ship, not its drum"
        );
        for kind in [MOUNT_LIGHT, MOUNT_RAPID] {
            assert_eq!(
                picked(&rows, &gun(kind, 4000.0), &free_against(&[1])),
                OMEGA,
                "{name}: kind {kind}, no fighter near"
            );
        }
    }
}

#[test]
fn an_allied_or_neutral_capital_is_never_picked_and_hides_what_is_behind_it() {
    let at = Vector3::new(0.0, 2000.0, 0.0);
    for faction in [0, 3] {
        for rows in [omega_rows(faction, at), far_omega_rows(faction, at)] {
            for kind in [MOUNT_LIGHT, MOUNT_HEAVY, MOUNT_RAPID] {
                assert_eq!(
                    picked(&rows, &gun(kind, 6000.0), &free_against(&[0, 1, 2, 3])),
                    0,
                    "faction {faction}, kind {kind}"
                );
            }
        }
        // A raider straight behind it: the grid never fires through a friend or a neutral.
        let rows = omega_rows_and(
            faction,
            at,
            &[(1, 1, Vector3::new(0.0, 3500.0, 0.0), false)],
        );
        assert_eq!(
            picked(&rows, &gun(MOUNT_HEAVY, 6000.0), &free_against(&[1])),
            0,
            "faction {faction} in the line"
        );
    }
}

#[test]
fn a_far_fighter_is_still_left_alone() {
    let mut rows = rows_with(&[(1, 1, Vector3::new(0.0, 900.0, 0.0), false)], 0.0);
    rows.flags[1] = FLAG_TIER;
    assert_eq!(
        picked(&rows, &gun(MOUNT_LIGHT, 3000.0), &free_against(&[1])),
        0
    );
}

#[test]
fn a_hulk_waits_until_nothing_live_is_in_reach() {
    let mut rows = rows_with(
        &[
            (1, 1, Vector3::new(0.0, 900.0, 0.0), true),
            (2, 1, Vector3::new(0.0, 5000.0, 0.0), true),
        ],
        0.0,
    );
    rows.flags[1] |= FLAG_DISABLED | FLAG_HULK;
    let heavy = gun(MOUNT_HEAVY, 6000.0);
    assert_eq!(
        picked(&rows, &heavy, &free_against(&[1])),
        2,
        "the live capital, though further"
    );
    rows.positions[2] = Vector3::new(0.0, 9000.0, 0.0);
    assert_eq!(
        picked(&rows, &heavy, &free_against(&[1])),
        1,
        "the hulk when it is all there is"
    );
}

#[test]
fn a_gun_aims_at_a_capitals_skin_and_at_a_fighters_middle() {
    let at = Vector3::new(0.0, 4000.0, 0.0);
    let from = Vector3::new(0.0, 60.0, 0.0);
    for rows in [omega_rows(1, at), far_omega_rows(1, at)] {
        let (aim, allowance) = aim_on(&rows, &surface_rows(&rows), 1, from);
        assert!(
            (aim - Vector3::new(0.0, 3950.0, 0.0)).length() < 0.01,
            "the drum's near side on the way to its middle: {aim}"
        );
        assert!(
            allowance < 0.2 * rows.radii[1],
            "no wider than the hull is thin: {allowance}"
        );
    }
    let mut open = omega_rows(1, at);
    let hull = boxed([0.0, 0.0, 120.0], [20.0, 20.0, 80.0]);
    surfaced(&mut open, OMEGA, &hull, 0);
    let (aim, _) = aim_on(&open, &[0, 1], 1, from);
    assert!(
        (aim - Vector3::new(0.0, 4000.0, 120.0)).length() < 0.01,
        "its largest part when its middle is open: {aim}"
    );
    let fighter = rows_with(&[(1, 1, at, false)], 0.0);
    assert_eq!(aim_on(&fighter, &[0], 1, from), (at, 8.0));
}

#[test]
fn the_targets_own_hull_and_drum_do_not_block_the_line_to_it() {
    let rows = omega_rows(1, Vector3::new(0.0, 4000.0, 0.0));
    let all = surface_rows(&rows);
    let (from, middle) = (Vector3::new(0.0, 60.0, 0.0), rows.positions[1]);
    assert_eq!(all.len(), 3);
    assert!(
        line_blocked(&rows, &all, 0, from, middle),
        "it blocks a shot at anything else"
    );
    assert!(!line_blocked(&rows, &all, OMEGA, from, middle));
}

#[test]
fn a_hostile_capitals_shots_past_its_own_hull_are_not_shots_at_the_station() {
    // It fires away from the station, its bolt starting within its own hull's boxes.
    let rows = omega_rows(1, Vector3::new(0.0, 1000.0, 0.0));
    let bolts = bolts_of(&[
        (
            KIND_BOLT,
            1,
            Vector3::new(0.0, 1010.0, -100.0),
            Vector3::new(0.0, 900.0, 0.0),
        ),
        (
            KIND_BOLT,
            1,
            Vector3::new(0.0, 1010.0, -100.0),
            Vector3::new(0.0, -900.0, 100.0),
        ),
    ]);
    let mut guarded = Vec::new();
    guarded_rows(
        &rows,
        &surface_rows(&rows),
        0,
        &table(),
        STRIDE,
        &mut guarded,
    );
    assert_eq!(
        guarded,
        vec![0],
        "the station alone, not the hostile Omega or its drum"
    );
    let (mut times, mut out) = (vec![NOT_SWEPT; bolts.ids.len()], Vec::new());
    incoming(
        &rows,
        &guarded,
        &bolts,
        0,
        &table(),
        STRIDE,
        Vector3::new(0.0, 52.0, 0.0),
        1500.0,
        0.0,
        &mut times,
        &mut out,
    );
    assert_eq!(
        out.iter().map(|c| c.bolt).collect::<Vec<_>>(),
        vec![1],
        "only the one that comes at the station"
    );
    let neutral = omega_rows(3, Vector3::new(0.0, 1000.0, 0.0));
    guarded_rows(
        &neutral,
        &surface_rows(&neutral),
        0,
        &table(),
        STRIDE,
        &mut guarded,
    );
    assert_eq!(guarded.len(), 3, "a neutral's hull is guarded as before");
}

#[test]
fn a_stealthy_capital_is_taken_only_with_the_lock() {
    let mut rows = omega_rows(1, Vector3::new(0.0, 6500.0, 0.0));
    rows.stealth.levels = vec![0, crate::stealth::SHARED, 0];
    rows.stealth.ranges_m = [[6000.0, 3000.0], [3000.0, 1200.0]];
    let heavy = gun(MOUNT_HEAVY, 6000.0);
    assert_eq!(
        picked(&rows, &heavy, &free_against(&[1])),
        0,
        "the station sees it from 6 km"
    );
    rows.positions[1] = Vector3::new(0.0, 5500.0, 0.0);
    rows.positions[2] = rows.positions[1];
    assert_eq!(picked(&rows, &heavy, &free_against(&[1])), OMEGA);
}
