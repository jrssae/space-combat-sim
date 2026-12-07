# EA work-ship pipeline

The Panama and construction tender share tools/procgen/assets/ea_work_ships.py and the civilian build_craft pipeline. Their ship data is separate: [EA Panama](ships/ea-panama.md) and [EA construction tender](ships/ea-construction-tender.md).

## Catalogue and traffic

The Panama and construction tender are catalogue civilians of `earth_alliance` with `random_pool: false` and no docking class. `ShipCatalog.is_civilian` holds, but random traffic, encounters and station traffic do not draw them, so older scenarios keep their seeded picks. Missions place them by type. Their callsigns are `PANAMA` and `TENDER`; individual ShipSpec values are on each ship page.
