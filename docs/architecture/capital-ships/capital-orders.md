# Architecture: Factions and capital ships, orders for an allied capital

Part of [Factions and capital ships](../capital-ships.md): what the player tells an allied capital, and what it answers (§22.16).

### §22.16 Orders for an allied capital (T77, Q74, Q100, Q101)

```
src/capital/capital_orders.gd      CapitalOrders (Main's child): the page, the orders, the captain's answers, `capcmd`, `capital_orders`
src/capital/capital_order_rule.gd  CapitalOrderRule, pure: who takes the player's orders (Q100)
src/capital/capital_order_set.gd   CapitalOrderSet, pure: which orders a ship can carry out, from its hull (Q171)
src/hud/comms_orders.gd            CommsOrders: the base it shares with StationCommands (the comms panel, data lines, `_say`)
data/capitals/orders.json          the captain's lines and the sitrep's reach
```

- **The menu.** With a capital that takes the player's orders selected, `CommsMenuDirector` opens its page under its name instead
  of the wing orders (as Babylon 5's, §18.22, M8-T34): ATTACK, LAUNCH WING (a ring of its wings by callsign, and ALL) and RECALL
  for carriers, ESCORT, HOLD POSITION, JUMP OUT for hulls that open their own point (Q22, `can_open_jump_point`) or fade (`CapitalData.fades`), SITREP,
  and REPAIRS while it is near Babylon 5 with something to mend ([repairs](../station/repairs-alongside.md)).
  The ring shows how many of a recalled wing are home. A carrier of warships lists those on its racks (`WarshipRacks`); a ship made of several
  (`JoinedPieces`) has the orders to part and to join (`WingPage.PART`, `JOIN`) in place of LAUNCH WING and RECALL.
  Each only when its hull can carry it out (Q171, `CapitalOrderSet`); the captain refuses any other.
- **The rule** (Q100, `CapitalOrderRule`). Civilians and platforms take none. Renegades (a faction broadcasting another's transponder) never take orders; Earth
  Alliance capitals always do; any other faction by the mission's word (`MissionApi.set_capital_orders`), else the scenario's
  (`capital_orders: {faction: bool}`), else its relation to the player (friendly yes, neutral or hostile no). The menu asks it of
  the faction the player sees, the deed of the true faction (Q101): a disguised renegade's captain answers as an ally would and
  does nothing; once revealed it shows no menu.
- **Attack my target** (Q101). The player's current target, followed live: on each change of the player's hostile target or its
  subsystem kind (Q60) `CapitalOrders` pushes it to every capital told to attack, `ScsSimCore.capital_set_orders(body, target,
  part, attack, out)`, into the entry's `Status`. At each think `targets::ordered` takes it before the brain's own pick (any
  range or kind, while it is in the rows, alive and hostile as the ship sees it), aimed at the kind's nearest reachable part
  (`aim::aim_at_kind`); with no hostile target, the hostile ship or warship nearest the capital. One tick behind, on the frozen
  rows, like every brain answer.
- **Guns on a fighter order** (Q101). The brain hands its target on as its guns' order. An order on a fighter (only the player's
  can be one) is every gun's that bears on it, anti-fighter guns too; a gun it does not bear on takes the nearest hostile,
  class aside (`capital_gun_kernels::choose`). A warship order works as before.
- **The rest.** Launch and recall through `CapitalHangar` (`launch_wing(index)`, its wing's own callsign). After the player's
  recall (`recall_and_hold`) the hangar launches nothing of its own until a **new threat**: more hostile fighters or warships
  within its launch reach (15 km) than the fewest there have been since the recall, so a hostile not counted then has come in
  (`HangarRules.new_threat`); a launch order lifts the hold too. A ship about to jump refuses a launch. Escort is the brain's charge (the player's ship, followed across
  a respawn). Hold is `set_course` at the World's rest. Jump out sets the order's `out`: the brain withdraws as when hurt
  (`EVENT_WITHDRAW`, `CapitalBrains.withdraw`, a carrier recovering first; a battlecrab fades, [phase-transit.md](phase-transit.md)); refused while its jump drive charges. A hulk answers
  "no power" to all but the sitrep (hull and systems lost, wings out, hostile fighters and warships within 15 km).
- **The captain** speaks on the comms panel (the mission's when one runs) as a speaker made for the ship: its name as the
  callsign, its faction's color.
- **Console.** `capcmd <attack|launch|recall|escort|hold|jump|sitrep|repairs|allow>`; provider `capital_orders` (`info.md`).
