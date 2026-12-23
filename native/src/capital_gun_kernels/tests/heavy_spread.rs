//! Heavy guns that spread their fire: each finds its own capital, whatever the ship's brain orders.

use super::*;

#[test]
fn spreading_heavy_guns_take_a_capital_each_before_any_fighter_whatever_their_brain_orders() {
    let bodies = [
        (1, v(0.0, 0.0, 0.0), 60.0, 1, 0, LIVE),
        (2, v(0.0, 500.0, -1000.0), 8.0, 0, 1, LIVE), // a fighter, nearest
        (3, v(0.0, 500.0, -2000.0), 300.0, 1, 1, LIVE),
        (4, v(0.0, 500.0, -3000.0), 300.0, 1, 1, LIVE),
    ];
    let mut run = turrets(&bodies, gun(ROLE_AC), 4, true);
    run.owners[0].order = 4;
    run.tick();
    assert_eq!(targets(&run), vec![3, 4, 3, 4], "each capital its share, none waiting for the order");
    // The usual heavy guns all take the order.
    let mut usual = turrets(&bodies, gun(ROLE_AC), 4, false);
    usual.owners[0].order = 4;
    usual.tick();
    assert_eq!(targets(&usual), vec![4; 4]);
    // The pilot's own order, on my target, gathers them on it.
    run.owners[0].fire.on_target = true;
    for _ in 0..PICK_EVERY {
        run.tick();
    }
    assert_eq!(targets(&run), vec![4; 4]);
    run.owners[0].fire.on_target = false;
    // The player's order on a fighter is every gun's still.
    run.owners[0].order = 2;
    for _ in 0..PICK_EVERY {
        run.tick();
    }
    assert_eq!(targets(&run), vec![2; 4]);
    // No capital in reach: a fighter each.
    let mut alone = turrets(&[bodies[0], bodies[1], (3, v(0.0, 500.0, -1500.0), 8.0, 0, 1, LIVE)], gun(ROLE_AC), 2, true);
    alone.tick();
    assert_eq!(targets(&alone), vec![2, 3]);
}
