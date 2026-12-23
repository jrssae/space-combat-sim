//! Heavy guns that spread their fire: each finds its own capital, whatever the ship's brain picks, until the ship is ordered onto
//! one.

use super::*;

#[test]
fn spreading_heavy_guns_take_a_capital_each_before_any_fighter_whatever_their_brain_picks() {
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

#[test]
fn a_ship_ordered_onto_a_capital_turns_every_spreading_heavy_gun_on_it_and_no_anti_fighter_gun() {
    let bodies = [
        (1, v(0.0, 0.0, 0.0), 60.0, 1, 0, LIVE),
        (2, v(0.0, 500.0, -1000.0), 8.0, 0, 1, LIVE), // a fighter, nearest
        (3, v(0.0, 500.0, -2000.0), 300.0, 1, 1, LIVE),
        (4, v(0.0, 500.0, -3000.0), 300.0, 1, 1, LIVE),
        (5, v(0.0, 500.0, -90000.0), 300.0, 1, 1, LIVE), // beyond any gun's reach
    ];
    let picks = |run: &mut Run| {
        for _ in 0..PICK_EVERY {
            run.tick();
        }
        targets(run)
    };
    let mut run = turrets(&bodies, gun(ROLE_AC), 4, true);
    run.tick();
    assert_eq!(targets(&run), vec![3, 4, 3, 4], "no order: they spread");
    take_order(&mut run.owners[0], &mut run.mounts, 4, None, true);
    assert_eq!(picks(&mut run), vec![4; 4], "ordered: all of them");
    take_order(&mut run.owners[0], &mut run.mounts, 5, None, true);
    assert!(!picks(&mut run).contains(&5), "out of reach: they fight on with what they have");
    // The order over, its brain picks the same one: they spread again at once.
    take_order(&mut run.owners[0], &mut run.mounts, 4, None, true);
    picks(&mut run);
    take_order(&mut run.owners[0], &mut run.mounts, 4, None, false);
    run.tick();
    assert_eq!(targets(&run), vec![3, 4, 3, 4], "the order over");
    // The anti-fighter guns keep to the fighter.
    let mut small = turrets(&bodies, gun(ROLE_AF), 2, true);
    (small.owners[0].order, small.owners[0].ordered) = (4, true);
    assert_eq!(picks(&mut small), vec![2; 2]);
}

#[test]
fn an_order_that_ends_lets_the_small_guns_go_with_the_heavy_ones() {
    let bodies = [
        (1, v(0.0, 0.0, 0.0), 60.0, 1, 0, LIVE),
        (3, v(0.0, 500.0, -2000.0), 300.0, 1, 1, LIVE),
        (4, v(0.0, 500.0, -3000.0), 300.0, 1, 1, LIVE),
    ];
    let mut run = turrets(&bodies, gun(ROLE_AC), 8, true);
    for m in &mut run.mounts[4..] {
        m.spec.role = ROLE_AF;
    }
    // On my target with no fighter about: the small ones come too.
    run.owners[0].fire.on_target = true;
    take_order(&mut run.owners[0], &mut run.mounts, 4, None, true);
    for _ in 0..PICK_EVERY {
        run.tick();
    }
    assert_eq!(targets(&run), vec![4; 8]);
    run.owners[0].fire.on_target = false;
    take_order(&mut run.owners[0], &mut run.mounts, 3, None, false);
    run.tick();
    assert_eq!(targets(&run), vec![3, 4, 3, 4, 3, 4, 3, 4]);
}
