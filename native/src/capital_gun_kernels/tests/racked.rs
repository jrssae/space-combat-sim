//! A fighter's missile racks: the trigger empties them one round at a time, and a brain's ship launches by its seeded draws.

use super::*;
use crate::capital_gun_kernels::racks::{Beat, FARTHEST_M, NEAREST_M, RELOAD_S, Rack, WEIGH_EVERY, step as step_racks};

const STATIONS: [f32; 6] = [3.0, -3.0, 2.0, -2.0, 1.0, -1.0];

fn rack(ordinal: i64, by_itself: bool) -> Rack {
    let stations: Vec<Vector3> = STATIONS.iter().map(|&x| v(x, -1.8, 0.0)).collect();
    Rack::new(1, ordinal, &stations, launcher(ROLE_DUAL), by_itself)
}

// One tick of the racks of a fighter at the origin (row 0) that has row 1 in mind.
fn tick(racks: &mut [Rack], rows: &Rows, bolts: &Bolts, tick: i64, friendly_fire: bool) -> Vec<Shot> {
    let hull_rows: Vec<u32> = (0..rows.body_ids.len() as u32).collect();
    let relations = table();
    let world = GunWorld {
        rows,
        hull_rows: &hull_rows,
        owner_rows: &[],
        relations: &relations,
        row_of: |id: i64| rows.body_ids.iter().position(|&b| b == id),
        rest: Vector3::ZERO,
        tier_targets: true,
    };
    let (ships, wanted) = (vec![Some(0); racks.len()], vec![Some(1); racks.len()]);
    let mut lane = FriendLane::default();
    lane.begin(friendly_fire);
    let mut shots = Vec::new();
    let beat = Beat { now_s: tick as f64 * DT, tick, seed: 7 };
    step_racks(racks, &ships, &wanted, &world, bolts, beat, &mut shots, &mut lane);
    shots
}

fn ahead(range_m: f64) -> Rows {
    rows_of(&[(1, Vector3::ZERO, 8.0, 0, 0, LIVE), (2, v(0.0, 0.0, -range_m as f32), 8.0, 0, 1, LIVE)], None)
}

// The ticks a brain's ship launches on in `ticks`, its rounds spent at once.
fn launches(ordinal: i64, rows: &Rows, ticks: i64, friendly_fire: bool) -> Vec<i64> {
    let mut racks = [rack(ordinal, true)];
    (0..ticks).filter(|&t| !tick(&mut racks, rows, &Bolts::default(), t, friendly_fire).is_empty()).collect()
}

#[test]
fn the_trigger_empties_the_stations_in_order_and_then_nothing_leaves() {
    let rows = ahead(2000.0);
    let mut racks = [rack(0, false)];
    let mut from = Vec::new();
    for t in 0..(8 * 121) {
        racks[0].pulled = Some(2);
        for s in tick(&mut racks, &rows, &Bolts::default(), t, false) {
            assert_eq!((s.mount, s.target), (0, 2));
            from.push((t, s.start.x));
        }
    }
    assert_eq!(from.iter().map(|f| f.1.round()).collect::<Vec<f32>>(), STATIONS, "outer first, side by side");
    assert!(from.windows(2).all(|w| (w[1].0 - w[0].0) as f64 * DT >= RELOAD_S - 1e-6));
    assert_eq!(racks[0].left, 0);
    racks[0].refill();
    racks[0].pulled = Some(0);
    let shots = tick(&mut racks, &rows, &Bolts::default(), 5000, false);
    assert_eq!((shots.len(), shots[0].target, racks[0].left), (1, 0, 5), "full again, and off with nothing selected");
}

#[test]
fn a_pilots_racks_never_launch_by_themselves_and_a_pull_before_the_next_is_ready_is_lost() {
    let rows = ahead(2000.0);
    let mut racks = [rack(0, false)];
    assert!((0..5000).all(|t| tick(&mut racks, &rows, &Bolts::default(), t, false).is_empty()));
    for t in [6000, 6001] {
        racks[0].pulled = Some(2);
        tick(&mut racks, &rows, &Bolts::default(), t, false);
    }
    assert!((6002..6400).all(|t| tick(&mut racks, &rows, &Bolts::default(), t, false).is_empty()));
    assert_eq!(racks[0].left, 5);
}

#[test]
fn a_brains_ship_launches_sparingly_each_by_its_own_draws_and_alike_on_two_runs() {
    let rows = ahead(2000.0);
    let minutes = 60 * 60 * 3;
    let ships: Vec<Vec<i64>> = (0..12).map(|k| launches(k, &rows, minutes, false)).collect();
    assert_eq!(ships, (0..12).map(|k| launches(k, &rows, minutes, false)).collect::<Vec<_>>());
    assert!(ships.iter().any(|a| a != &ships[0]), "they differ");
    let first: Vec<i64> = ships.iter().filter_map(|s| s.first().copied()).collect();
    assert_eq!(first.len(), 12, "each launches in time");
    assert!(first.iter().sum::<i64>() / 12 > 2 * WEIGH_EVERY, "not at the first chance as a rule: {first:?}");
}

#[test]
fn a_brains_ship_holds_when_the_target_is_near_far_behind_no_enemy_or_past_a_friend() {
    let minutes = 60 * 60 * 3;
    for range_m in [NEAREST_M - 50.0, FARTHEST_M + 50.0, -2000.0] {
        assert!(launches(3, &ahead(range_m), minutes, false).is_empty(), "{range_m} m");
    }
    let mut friend = ahead(2000.0);
    friend.faction_ix[1] = 2;
    assert!(launches(3, &friend, minutes, false).is_empty(), "no enemy");
    let between = rows_of(
        &[(1, Vector3::ZERO, 8.0, 0, 0, LIVE), (2, v(0.0, 0.0, -2000.0), 8.0, 0, 1, LIVE), (3, v(0.0, 0.0, -800.0), 40.0, 0, 0, LIVE)],
        None,
    );
    assert!(launches(3, &between, minutes, true).is_empty(), "a friend in the line");
    assert!(!launches(3, &between, minutes, false).is_empty(), "who is safe with friendly fire off");
}

#[test]
fn whom_its_missiles_fly_at_is_its_pilots_business() {
    // A freighter without a gun: the pilot was sent at it, or the player pulled the trigger with it selected.
    let mut rows = ahead(2000.0);
    rows.prey.harmless = Arc::new([2].into());
    assert!(!launches(3, &rows, 60 * 60 * 3, false).is_empty());
    let mut racks = [rack(0, false)];
    racks[0].pulled = Some(2);
    assert_eq!(tick(&mut racks, &rows, &Bolts::default(), 0, false)[0].target, 2);
}

#[test]
fn a_brains_ship_waits_until_its_last_round_is_gone() {
    let rows = ahead(2000.0);
    let mut racks = [rack(3, true)];
    let mut bolts = Bolts::default();
    bolts.insert_owned(-1, Vector3::ZERO, v(0.0, 0.0, -350.0), 0, 1, 3, 2.0, 40.0, [1.0; 4], 0, 1e9, 0);
    racks[0].latest = -1;
    let minutes = 60 * 60 * 3;
    assert!((0..minutes).all(|t| tick(&mut racks, &rows, &bolts, t, false).is_empty()));
    bolts.spent[0] = true;
    assert!((0..minutes).any(|t| !tick(&mut racks, &rows, &bolts, t, false).is_empty()));
}
