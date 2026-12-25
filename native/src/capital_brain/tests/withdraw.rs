// A withdrawal that holds (D12.11): a hull that heals back over the limit keeps leaving, and only a repair ends that.
use super::*;

const HURT: f64 = 0.29;
const HEALED: f64 = 0.31;

fn fight(hull: f64) -> (Rows, CapitalJob) {
    let mut rows = rows_of(&[(1, Vector3::ZERO, 0), (2, v(4000.0, 0.0, 0.0), 1)]);
    rows.hull_fraction[0] = hull;
    (rows, job(vec![entry(broadside(1), 0)]))
}

fn state(j: &mut CapitalJob, rows: &Rows) -> u8 {
    let state = think(j, rows)[0].memory.state;
    settle(j);
    state
}

#[test]
fn a_ship_that_heals_back_over_the_limit_keeps_withdrawing() {
    let (mut rows, mut j) = fight(HEALED);
    assert_eq!(state(&mut j, &rows), STATE_ENGAGE, "31 % is no reason to leave");
    rows.hull_fraction[0] = HURT;
    assert_eq!(state(&mut j, &rows), STATE_WITHDRAW);
    for hull in [HEALED, 0.5, 1.0] {
        rows.hull_fraction[0] = hull;
        assert_eq!(state(&mut j, &rows), STATE_WITHDRAW, "at {hull}");
    }
    j.entries[0].memory.leaving = false; // what `capital_repaired` does
    assert_eq!(state(&mut j, &rows), STATE_ENGAGE, "repaired, it fights again");
}

#[test]
fn a_reactor_that_heals_keeps_it_withdrawing_too() {
    let (rows, mut j) = fight(0.98);
    j.entries[0].status.reactor = 0.45;
    assert_eq!(state(&mut j, &rows), STATE_WITHDRAW);
    j.entries[0].status.reactor = 1.0;
    assert_eq!(state(&mut j, &rows), STATE_WITHDRAW);
}

#[test]
fn an_order_to_leave_can_be_taken_back() {
    let (rows, mut j) = fight(1.0);
    j.entries[0].status.ordered_out = true;
    assert_eq!(state(&mut j, &rows), STATE_WITHDRAW);
    j.entries[0].status.ordered_out = false;
    assert_eq!(state(&mut j, &rows), STATE_ENGAGE);
}

// As in play: the exit is unknown until the search for one has answered, and is asked for again when the drive is ready.
#[test]
fn a_ship_that_found_no_way_out_stays_once_it_has_healed() {
    let (mut rows, mut j) = fight(HURT);
    assert_eq!(state(&mut j, &rows), STATE_WITHDRAW, "it asks for a way out");
    j.entries[0].status.exit = EXIT_NONE;
    assert_eq!(state(&mut j, &rows), STATE_ENGAGE, "none: it fights on");
    rows.hull_fraction[0] = 0.45;
    j.entries[0].status.exit = EXIT_UNKNOWN;
    assert_eq!(state(&mut j, &rows), STATE_ENGAGE, "healed since, it stays");
    rows.hull_fraction[0] = HURT;
    assert_eq!(state(&mut j, &rows), STATE_WITHDRAW, "hurt again, it leaves");
}

#[test]
fn hurt_with_no_way_out_or_on_orders_it_never_began_to_leave() {
    let (mut rows, mut j) = fight(HURT);
    j.entries[0].status.exit = EXIT_NONE;
    assert_eq!(state(&mut j, &rows), STATE_ENGAGE);
    j.entries[0].status.exit = EXIT_UNKNOWN;
    j.entries[0].status.mode = MODE_HELD;
    assert_eq!(state(&mut j, &rows), STATE_HOLD);
    j.entries[0].status.mode = MODE_AUTO;
    rows.hull_fraction[0] = HEALED;
    assert_eq!(state(&mut j, &rows), STATE_ENGAGE);
}
