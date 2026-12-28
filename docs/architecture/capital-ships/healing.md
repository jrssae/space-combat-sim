# Architecture: Factions and capital ships, healing

Part of [Factions and capital ships](../capital-ships.md): the hulls that heal, how far, and how a ship that withdrew comes back. The rule as settled is in
[the design](design.md) (D12.11, Healing); shock is in [§22.2](framework-hulls-damage.md).

### §22.26 Healing and coming back (Q297, Q307, Q308, Q313)

```
native/src/damage_store/healing.rs   the healing itself, engine-free: every quiet wound of every ship whose step is due, in one call
native/src/fights.rs                 where a side still fights: an ally and its nearest enemy, from the rows
src/capital/capital_recovery.gd      CapitalRecovery (World child, priority 212): which ships and fighters heal, the steps, the shock
src/capital/capital_comeback.gd      CapitalComeback: which ships that withdrew come back, when and where
src/capital/carrier_return.gd        CarrierReturn: the fighters a carrier brings back
src/capital/recovery_console.gd      the `recovery` provider and command
data/capitals/capitals.json          `healing`: hulls and their rates, quiet time, limit
```

- **Who.** `healing.hulls` names each hull and the share of its full hull it heals a second: the Shadow and Vorlon ships and their fighters 0.1 %; the White
  Star, the Victory and the Drakh carrier and raider 0.05 %. No other hull heals. Ids of hulls still to be built are in the table already.
- **The step.** `CapitalRecovery` has each ship heal twice a second, on the ledgers near and far ships share, so the tier changes nothing. Each has its own
  beat, one of `TURNS` (30) given in the order they join, so a fleet's cost is spread over the ticks; those whose step is due share one native call
  (`capital_heal_tick`). A step covers the time since the ship's last one.
- **Sections.** A step's points are split evenly among the sections that are damaged, not lost, and quiet for more than `quiet_s` (10 s) when it ends, so
  a wound starts to close 10 to 10.5 s after its last hit; what one does not need goes to the others. The hull's total rises with the sections, by half
  for a bridge or a reactor, as their hits lower it. A lost section, a mount, an engine and a bay never heal.
- **One-piece hulls** (`CapitalRecovery.join_craft`, `Hull::set_healing`): a fighter's hull is its one wound: quiet for 10 s after its last hit, it closes at the
  hull's rate. The rule stays with the hull through its pool.
- **The limit.** The store keeps the lowest hull a ship has ever had. It heals to `limit_share` (30 %) of the full hull above that, never above full: hit down to
  40 % it heals to 70 %; hit down to 50 % after that, still to 70 %; down to 20 %, from then on to 50 %. Time never lifts it, nor does leaving play and
  coming back: only a repair does (`restore`: a respawn, the console's `heal`; `mend`: a tender's welder, [§15.18](../combat/tender-welder.md)). `CapitalDamage.healable()` and `HullHealth.healable()` are what the hull
  can still get back: the open wounds of the sections that live, within the limit.
- **Writes** come back as damage's do (`DamageStore.take_writes`, code `HEALED`), and `CapitalSection.healing_until` marks a section that is closing.
  `CapitalRecovery.pause(ship, on)` stops a ship's healing while something holds it (a Vorlon shield), also when told before the ship joins; only another
  call lifts it.
- **A withdrawal holds.** A brain that began to withdraw for its damage keeps withdrawing whatever the hull says later (`Memory.leaving`), until the ship is
  repaired (`Damageable.restored`, `capital_repaired`) or fit to come back. One that found no way out never left: healed over the limit, it stays.
- **Coming back** (`CapitalComeback`, asked twice a second). Fit: the hull above half, the reactor above the withdrawal's limit, an engine left, a weapon against capitals left if it had any,
  and nothing it cannot lose at 35 % or below ([§22.29](retreat.md)).
  - A healing ship on its way out turns round once it is fit and an ally still fights (`CapitalBrains.stay`), unless its own point is open or it is in a
    funnel: then it goes, and comes back.
  - A ship that is gone heals on out of play. Fit while an ally fights, or repaired, it comes out of its own point, once its drive is charged: 6 km
    and its own length behind the ally, its bow to the enemy, clear of every big hull. Repaired with no fight left, it comes out where it went.
  - An ally fights while an enemy is within 20 km of it (`ally_and_foe`, the first in the rows' order).
  - A ship that left on orders stays away, and so does one that neither opens its own point nor fades ([§22.27](phase-transit.md)): one that went by a gate or on a friend's.
    The exception: an ally that answered the player's jump call by its own point comes out behind the player's ship.
  - A carrier has the fighters that got away with it, no others (`CarrierReturn`): each is aboard as it crosses after its ship. They come out in its bays or on
    its cradles, and it launches as in any fight once it is clear of its funnel. Those lost or left behind stay gone.
- **Try it** on any hull: `recovery on`, `recovery heal 60`.
- **On the HUD.** The hull bars of the pilot's ship and of the target (its box and the cockpit's panel) have a pale part past the fill: what will heal by itself
(`ShipLife.healable`). Both wireframes, the target's and the pilot's own, pulse in each section that heals now (`CapitalSection.healing_until`), between its damage
color and an unhurt one's, over 1.5 s in eight steps (`WireDamage.pulsed`): each step draws the wireframe once, and only while something heals. An unknown contact shows neither.

**Tests.** Rust `damage_store::tests::healing`, `fights::tests`, `capital_brain::tests::withdraw`; GUT `test_capital_healing` (the rule on the store and its
  copies, the data), `test_capital_recovery` (in the world: near and far, the limit, a retreat that holds, a fighter, the shock, the console),
  `test_capital_comeback` (turning round, coming back, orders, a gate), `test_carrier_comeback` (whose fighters), `test_healing_threads` (1 and 6 threads and `delayed` alike).
