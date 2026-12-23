# Architecture: A carrier's wings

Part of [Factions and capital ships](../capital-ships.md). The hangar that launches and recovers them is §22.11
([Brain, carriers, docking and orders](brain-carriers-orders.md)); the player's own capital is §22.18
([A capital the player flies](flown-capital.md)).

## 22.19 A carrier's fighters fly as wings that take orders

```
src/capital/carrier_wings.gd   CarrierWings (`CapitalHangar.wings`): every wing, the orders, what the pilots are told
src/capital/carrier_wing.gd    CarrierWing: one wing's callsign, order, strength and the fighters it has out, over a `Wing`
src/capital/carrier_places.gd  CarrierPlaces, pure: each wing's place beside the hull
native/src/brain_behaviours/   the pilots' side: `Context.carrier_wing` in think.rs, steer.rs, tick.rs, formation.rs
```

- **What a wing is.** The fighters a carrier launches as one group (12 of a Nova, 8 of an Omega, 6 of a Hyperion) under the
  callsign they always had. The first out leads, the rest take the slots of a finger-four (`Formation`). A loss closes the wing
  up and the lowest slot takes a lost lead. A fighter under 20 % of its hull leaves the formation and goes home by itself.
  Craft the console launches by type belong to no wing and stay lone pilots.
- **Orders** (`CarrierWings.give(index or -1, order, target)`, which returns `{ok, line}`). A new one replaces the last at once.

  | Order | Pilots fly | Ends |
  |---|---|---|
  | ATTACK | at the target, from any range, and at nothing else | never: it follows its target, and defends the ship while there is none |
  | FORM_UP | in their places beside the ship; they attack nothing | with the next order |
  | AT_WILL | at whatever each sees, in formation on their own lead otherwise | with the next order |
  | DEFEND | at hostiles within 2 km of the hull, back at 3 km from it; in their places otherwise | with the next order |
  | RECALL | home to a bay | aboard |

  ATTACK, AT_WILL and DEFEND also launch the wing's fighters that are aboard; FORM_UP and RECALL are refused with none out. A
  recall calls off its wing's launches still waiting. A new order turns a wing on its way home back, but for a craft that
  traffic control has cleared in: that one docks, and goes out again if the order launches.
- **Who decides.** An AI carrier's hangar launches and recalls as §22.11 says and an ally's orders work through it; its wings
  fight at will until told otherwise. A carrier that flies `by_order` (`fly_by_order(source)`, the player's) launches and recalls
  nothing by itself; its wings defend it until told otherwise, and ATTACK follows `source`, the player's selected hostile. A hurt
  fighter that came home rests aboard until its whole wing is back. A lost wing takes no more orders. A respawn fills the hangar
  again; a change of ship takes the fighters out of play with it.
- **Places** (`CarrierPlaces`). Level with the hull, 150 m clear of its widest point, starboard and port in turn, behind the
  guns locked ahead at its bow; a second pair of wings stands further along. A place is taken only clear of a box round every
  bay's way out (600 m ahead of the mouth, 200 m to each side, 250 m up), so the Hyperion's wing stands ahead of its side bays.
  Guns that turn can still fire past a wing: nowhere beside a hull is out of their arcs.
- **Distances count from the hull.** The brain measures the 2 km and the 3 km of a defended ship to the carrier's surface
  (`Tick.within_hull`), not to its center. A place beside it turns with the hull (the carrier's own spin, not the bend of its
  way), and a pilot goes round the hull to it (`detour`), never along the ship's own track.
- **Any range.** A pilot of a carrier's wing finds its leader and its ordered target on the rows beyond its 5 km sensors
  (`Tick.far_row`); it flies to such a target as to an objective and fights it by its own sensors once near.
- **Room for each other.** With up to 24 out together, a pilot of a carrier's wing keeps off its friends in every behavior the way
  any wingman does in formation (`avoid_keeping_off`): in a fight too it never closes on one it could not stop short of.
- **In full play.** A carrier with a wing beside it (forming up, defending, ordered home) never parks in the low-attention tier,
  wherever the player is (`CapitalBody.tier_held`): parked, it could neither lead the wing nor take it in. While its wings fight
  at will, as an AI carrier's do unless ordered, it parks as any capital, and an order it gets there waits until it is back in play.
- **Not the player's wing.** The wings are the hangar's, never in `WingDirector.wings`, and their `Wing.of_carrier` mark keeps
  `player_wing()` off them: the wing keys, the roster, FORM ON ME and the gate jump do not reach them.
- **Calls for the menus and a jump.** `give`, `launch(index or -1)`, `state(index)` (callsign, order, target, left, aboard,
  launching, out, lost, resting) and `formed_up(within_m)` (fighters in their places, of those out).
- **Cost.** The pilots are told only when an order, a target or the wing itself changes, looked at 10 times a second while
  somebody is out. The flying is the native brain's, which these fighters had before.
- **Console.** `hangar order <wing|all> <attack|form|will|defend|recall|launch> [target]`; provider `hangars`, keys `orders`
  and `formed_up`.
- **Tests.** Rust `brain_behaviours/tests/carrier_wing.rs`; GUT `test_carrier_wing`, `test_carrier_places` (unit),
  `test_carrier_wings` (three hulls, orders over and over, no ram), `test_flown_carrier_wings` (the player's own),
  `test_carrier_wings_threads` (1 and 6 threads, threaded and delayed).
