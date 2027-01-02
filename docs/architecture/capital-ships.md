# Architecture: Factions and capital ships

## 22. Factions and capital ships (M10)

M10 as it is built (tasks in `docs/milestones/m10-factions-and-capital-ships.md`). The design (D12.4 to D12.11) is on its own page,
D12.1 and D12.2 are in [the asset pipeline](assets.md), D12.3 in [AI and wingmen](ai.md).

In short: a capital is one body whose hull is made of damage sections, and each section holds its guns, bays, engines or reactor.
Native rows fly it, aim and fire its weapons and choose its moves; GDScript builds it, shows it and handles single events. Far from
the player it goes on as a row of the low-attention tier. It ends as a drifting hulk or in a staged break-up. The player can fly one,
or give an allied one orders.

| To change | Data |
|---|---|
| Weapons, hull points, strength per ship | `data/capitals/loadouts.json` |
| Damage, blasts, hulks, break-up, broadcast reach, jump drive | `data/capitals/capitals.json` |
| How a ship turns, slides and pulls ahead | `data/capitals/handling.json`, then `scripts/capital_handling.py` (§22.10) <!-- place: T242 --> |
| How its captain fights, by faction | `capital_brain` in `data/capitals/capitals.json` (§22.10) |
| Mines | `data/capitals/mines.json` |

### Pages

- [Framework, hulls and damage](capital-ships/framework-hulls-damage.md): §22.1 to §22.5, §22.13.
- [Weapons](capital-ships/weapons.md): §22.6 to §22.9, §22.14.
- [Guns that turn through an arc](capital-ships/turning-guns.md): §22.17.
- [Brain and helm](capital-ships/brain.md): §22.10.
- [Carriers launch and recover](capital-ships/carrier-launch.md): §22.11.
- [Docking at a ship](capital-ships/ship-docking.md): §22.12.
- [Far meshes](capital-ships/far-meshes.md): §22.15.
- [Orders for an allied capital](capital-ships/capital-orders.md): §22.16.
- [A capital the player flies](capital-ships/flown-capital.md): §22.18.
- [A carrier's wings](capital-ships/carrier-wings.md): §22.19 its orders, §22.20 leaving a fight with them, §22.21 their carrier's guns hold for them.
- [Rocks](capital-ships/rocks.md): §22.22.
- [A clear shot](capital-ships/clear-shot.md): §22.23.
- [Stealth](capital-ships/stealth.md): §22.24, who has the lock on a Minbari ship, and its silent broadcast.
- [Stations and wrecks](capital-ships/stations.md): §22.25.
- [Healing](capital-ships/healing.md): §22.26, the hulls that heal, how far, and how a ship that withdrew comes back.
- [Fading in and out](capital-ships/phase-transit.md): §22.27, how a Shadow ship comes and goes.
- [Keeping apart](capital-ships/apart.md): §22.28.
- [Civilians in a fight](capital-ships/bystanders.md): §22.34.
- [Retreat and the jump run](capital-ships/retreat.md): §22.29.
- [Where capitals aim](capital-ships/aim-points.md): §22.30.
- [Parts with two poses, emitters whose beams meet](capital-ships/posed-parts.md): §22.31.
- [A fighter's missiles](capital-ships/fighter-missiles.md): §22.32.
- [The big gun, beams in turn and turrets that fold](capital-ships/big-gun-and-folding-turrets.md): §22.33.
- [Stations built as capitals](capital-ships/moored-stations.md): §22.35, a hull tied to the anchor, its guns and berths.
- [The mass driver](capital-ships/mass-driver.md): §22.37, a Primus throws rocks at planets.
- [Platforms](capital-ships/platforms.md): §22.36, an armed hull that keeps its place in space, and laying a group of them.
- [Design](capital-ships/design.md): D12.4 to D12.11, the plan the sections above build.
