# Architecture: repairs alongside Babylon 5

Part of [Babylon 5 station](../station.md): what the docking bay does for small ships, for a capital ship, which is too big for it.

```
src/world/station_repairs.gd       StationRepairs (Main's child): the request, the state (coming, working), why it ends, the HUD's line, Control's
                                   lines; provider `station_repairs`, `stationcmd repairs`
src/world/repair_berth.gd          RepairBerth (pure): the place alongside for a hull of any size
src/world/repair_helm.gd           RepairHelm: brings an allied capital there, holds her, gives the helm back
src/capital/capital_repair.gd      CapitalRepair: what is wrong with a ship as weighted jobs, mended bit by bit; her rounds and fighters
src/world/repair_crew.gd           RepairCrew: 4 to 10 tenders and maintenance bots, out of the cargo bay, from place to place, and home
src/world/repair_spots.gd          RepairSpots: places on a hull a craft can weld at, and ways between them that keep off the hull
src/props/repair_craft.gd          RepairCraft: one of them, its model, its flight along a route, its arc (`WeldArc`)
data/station/repairs.json          the place, what counts as stopped and as leaving, the threat's reach, the times
```

- **Who asks where.** The player in a capital: REPAIRS on Babylon 5's comms page. For an allied capital: REPAIRS on her own page (`capcmd repairs`), offered
  while she is within `call_km` of the station and has something to mend. One repair at a time; the entry calls a running one off.
- **The place** lies beside the docking bay's mouth, out by the ship's own reach plus `side_m`, and forward enough that her whole turning circle stays clear of the docking and
  cargo lanes and the Cobra bays' ways out. The player gets the side the big ships start on, or the other when something big lies there; an ally only her own side, so
  that she never crosses the docking lane. Coming from beside or behind the station she flies out to the side first.
- **No engine left.** The crews come to where the ship lies, within `crews_km`.
- **The work.** Jobs are weighted by what is missing; the pace is set so that the whole takes `least_s` to `most_s` by how badly she is off, and work is done only while a craft is at a job.
  A lost section stands again empty and gets its parts one by one. Rounds and fighters come back with the share done; at the end
  `Damageable.restore` makes her whole.
- **The craft** ride in the station's frame until they reach the ship and in hers from then on, so they keep off a hull that drifts or turns. Ways go round the
  station by `DockKeepOut` and round the hull over its boxes. Turning sections are worked on from the fixed hull beside them (`RepairSpots.Turn`). Seeded per craft. From far
  off an arc still shows as a spark (`WeldArc.far_share`).
- **Their plumes** show the thrust their motion would take, so a craft that coasts or welds is dark. A tender has a flying tender's (`ThrusterVisuals`, fed by
  `RepairCraft._burn`); a bot's small nozzles blow `MotionPlumes`, as do those of the station's own bots (`MotionDriveLight.on`).
- **The end.** Done; a hostile within `threat_km` of the station or a hit by one (`repairs_aborted`, and no new request while the threat lasts); more than `leave_m` off,
  faster than `leave_mps` or turning faster than `leave_deg_s` for `leave_s`; called off; for an ally also any other order. What is done stays, and the craft fly home.
- **Tests:** `test_repair_berth`, `test_repair_spots` (ten hulls), `test_station_repairs` (a whole repair, no craft touching ship or station), `_ends`, `_small`, `_friend`.
