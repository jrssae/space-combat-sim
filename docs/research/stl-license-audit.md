# The reference STLs' license audit

Milestone task: [T148](../milestones/m10/T148.md), its license-audit bullet. Written 2026-12-17. Question: which of the STLs in
`references/` may be redistributed as models (committed under Git LFS in `assets/source/`, credited in `docs/third-party.md`).
Rule applied: CC0, CC BY, CC BY-SA, CC BY-NC and CC BY-NC-SA allow it, with credit (the project is non-commercial); ND, a
"standard digital file" license, all rights reserved or no license found do not. Where no license could be read the cell says
`unknown`, and an unknown counts as no.

## Method

- `references/` holds 67 STL files (T148 said 62). Source pages come from `docs/third-party.md` ("Reference-derived data",
  "Reference models"), README's "Reference Sources" and the file names in `tools/procgen/` and `docs/`.
- Thingiverse answers automated requests with HTTP 403 and its license field is not in the page's HTML, so the live pages were not
  read. Two other sources were: **[W]** the Internet Archive's snapshot of the thing's page (only the 2016 and the 2025 snapshots
  carry the license; the rest show title and author only), and **[R]** the license `docs/third-party.md` already records (from the
  maintainer; not re-checked here). Search engines found no Thingiverse page by file name.
- "Author" is the uploader on the page's archived title; `unconfirmed` means no archive of the page exists. Every archived page
  is by Badhaircut55 but four (thing:917326, 12730, 6499749, 40536); thing:4262544 is his by T148's word.
- "Size" is the class of the hull the file serves. Hull ids are from `docs/assets-capital/shared.md` and the task pages.

## The table

Counts (2026-12-27): 69 files yes, 0 no, 2 unknown; the two are old comparison files, never drawn in the game.


| file | hull | size | source page | author | license | redistributable | notes |
|---|---|---|---|---|---|---|---|
| `Brakiri_Avioki_cruiser.stl` | brakiri_avioki | capital | thing:4266853 "Brakiri Avioki v3" (title match) | Badhaircut55 | CC BY-NC-SA 4.0 [W 2025-11-06] | yes | Matched by title. Built from the model itself since M10-T31 |
| `Varn_exile_RuHarus_Full.STL` | varn_exile | capital | thing:4359903 | Badhaircut55 | CC BY-NC-SA 4.0 | yes | Built from the model itself since M10-T293 |
| `Brakiri_Bokmai_transport_80m.STL` | brakiri_bokmai | civilian | thing:4289918 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes | Measured table already credited |
| `Brakiri_Falkosi_fighter.STL` | brakiri_falkosi | fighter | thing:4289955 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Centari_Sentri_Fighter.stl` | centauri_sentri | fighter | thing:4163809 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | Built from the model itself since M10-T38 |
| `Centauri_Brezebel_Transport.stl` | centauri_brezebel | civilian | thing:4264727 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `Centauri_Primus_1586m.stl` | centauri_primus | capital | thing:4300519 | Badhaircut55 | CC BY-NC-SA | yes | Settled; row in `docs/third-party.md` |
| `Centauri_Primus_w_mass_driver.stl` | (the Primus with a mass driver, a later mission) | capital | thing:4300519, the Primus's own page | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-25) | yes | NC and SA |
| `Centauri_Shuttle.stl` | centauri_shuttle | civilian | thing:4262685 | Badhaircut55 | CC BY (the maintainer, 2026-12-25) | yes |  |
| `Centauri_Station.stl` | (centauri_station, planned M43) | station | thing:4305185 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-25) | yes | NC and SA |
| `Centauri Vorchan Cruiser 304m.stl` | centauri_vorchan | capital | thing:4285571 "Centauri Vorchan" | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-19) | yes | Built from the model itself since M10-T26 |
| `Drakh carrier 7km.STL` | drakh_carrier | capital | thing:4322810 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Drakh_Fighter_215m.stl` | drakh_raider | fighter | thing:4322578 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Drazi_Firehawk_350m.stl` | drazi_warbird | capital | thing:4287588 "Drazi Warbird" | Badhaircut55 | CC BY (the maintainer, 2026-12-23) | yes | Credit only. The file and its task called it Firehawk; the ship is the Drazi Warbird (Q259) |
| `Drazi_Sky_serpant_fighter_19m.stl` | drazi_sky_serpent | fighter | thing:4238788 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `Drazi_Stormfalcon_cruiser_820m.stl` | drazi_stormfalcon | capital | thing:4287601 | badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Drazi_Sunhawk_crusier_350m.stl` | drazi_sunhawk | capital | thing:4287565 | badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `EA Asimov liner 600m.stl` | ea_asimov | civilian | thing:4295670 | Badhaircut55 | CC BY-NC-SA 4.0 (the maintainer, 2026-12-24) | yes |  |
| `EA_Asteroid_Base.stl` | (EA asteroid base, planned M31) | station | thing:6528463 | JH1984 | CC BY-SA (the maintainer, 2026-12-23) | yes | SA; on the mining transport's page |
| `EA_Atmospheric_Shuttle.stl` | ea_atmo_shuttle | civilian | thing:4387168 "EA - Kestrel Shuttle" | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `EA Babylon 5 Station.stl` | (old procedural station, removed) | station | none found |  | unknown | unknown | The game's Babylon 5 is the CC0 model by Chris Kuhn, a different file |
| `EA_cargo_pod.stl` | cargo_pod_craft | civilian | thing:4269354 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `EA_construction_tender.stl` | ea_construction_tender | civilian | thing:6507311 | JH1984 | CC BY-SA (the maintainer, 2026-12-23) | yes | SA |
| `EA Explorer class 6103m.stl` | ea_explorer | capital | thing:4343445 | badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `EA Hyperion Class Heavy Cruiser.stl` | ea_hyperion | capital | thing:917326 "Earth Force Hyperion class starship" | Mike1701 | CC BY-NC-SA 4.0 (maintainer, Q146; the 2016 archive's CC BY-SA 3.0 is an earlier edit) | yes | An ASCII STL |
| `EA_Jump_Gate.stl` | jumpgate | station | thing:6499749 "Babylon 5 Jump Gate" | JH1984 | CC BY-SA 4.0 [W]; third-party.md says CC BY-SA | yes | A prop |
| `EA_Mining_Transport_600m.stl` | ea_mining_transport | civilian | thing:6528463 | JH1984 | CC BY-SA (the maintainer, 2026-12-23) | yes | SA; the page also has the asteroid base |
| `EA_Mining_Transport_doors_open.stl` | ea_mining_transport | civilian | thing:6528463 | JH1984 | CC BY-SA (the maintainer, 2026-12-23) | yes | SA |
| `EA Nova class destroyer.STL` | ea_nova (the model it is built from, no guns) | capital | thing:4439655 | Badhaircut55 | CC BY-NC-SA 4.0 (the maintainer, 2026-12-22) | yes | In git under LFS; this table had the two Nova pages swapped |
| `EA_Nova_Dreadnought_(with_guns).stl` | ea_nova (no longer used) | capital | thing:6820713 | JH1984 | CC BY-NC (the maintainer, 2026-12-22) | yes | NC without SA |
| `EA Omega head_x1.stl` | ea_omega | capital | thing:4267322 "EA - Omega Class Destroyer V2" | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes | One of the four kit parts |
| `EA Omega middle_x1.stl` | ea_omega | capital | thing:4267322 "EA - Omega Class Destroyer V2" | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes | One of the four kit parts |
| `EA Omega outerrotate_x2.stl` | ea_omega | capital | thing:4267322 "EA - Omega Class Destroyer V2" | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes | One of the four kit parts |
| `EA Omega rear_x1.stl` | ea_omega | capital | thing:4267322 "EA - Omega Class Destroyer V2" | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes | One of the four kit parts |
| `EA Omega kit assembled.stl` | ea_omega | capital | made locally from the four parts by tools/refview/kit.py | (as the parts) | as the parts | yes | Not a download; a derived file |
| `EA Omega (lacking detail).stl` | ea_omega (comparison only) | capital | none found |  | unknown | unknown |  |
| `EA Panama class.STL` | ea_panama | civilian | thing:4393829 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `EA_Saturn_3_Freighter.stl` | saturn_3_freighter | civilian | thing:4312048 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `EA_Saturn_4_transport.stl` | saturn_4_transport, the Saturn lead | civilian | thing:4312194 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-25) | yes |  |
| `EA_Saturn_8_transport.stl` | saturn_8_transport | civilian | thing:4312226 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `EA_Saturn_Fuel_tanker.stl` | saturn_4_tanker, saturn_8_tanker | civilian | thing:4312414 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `EA Shuttle.stl` | ea_shuttle | civilian | thing:4232565 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `EA_Skylark_transport.stl` | skylark_transport | civilian | thing:4269275 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `EA_STARFURY_fighter.stl` | starfury_aurora | fighter | thing:12730 "Babylon 5 - Starfury" | SevensThree | CC BY-SA [R] | yes | Author from the archived page title |
| `EA_Thunderbolt_fighter.stl` | ea_thunderbolt | fighter | thing:3727755 | alpokemon (the maintainer, 2026-12-23) | CC BY-NC-SA 4.0 [R] | yes |  |
| `EA-Warlock_destroyer_1992m.stl` | ea_warlock | capital | thing:417538 | Mike1701 | CC BY-SA | yes | Settled; row in `docs/third-party.md` |
| `ISA Destroyer  2990m.stl` | isa_victory | capital | thing:4297684 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA; the separate gun files (`ISA_Victory_High_poly_gun*.stl`) are from the same page |
| `ISA Whitestar 266m.stl` | isa_whitestar | capital | possibly thing:4966198 "ISA White Star" | michellej2018 | CC BY (the maintainer, 2026-12-25) | yes | Compared only; the game's White Star is the CC0 model by Chris Kuhn (`docs/third-party.md`) |
| `Minbari_Flyer_diplomat_transport_40m.stl` | minbari_flyer | civilian | thing:4238760 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `Minbari_Nial_22m.stl` | minbari_nial | fighter | thing:4354480 | unconfirmed | CC BY [R] | yes | Replaced as the Nial's reference by the file below |
| `Minbari_Nial_support2.stl` | minbari_nial | fighter | thing:4220670 | Badhaircut55 (the maintainer, 2026-12-23) | CC BY-NC-SA 4.0 (maintainer, Q139) | yes | The hull is this model since M10-T114; in Git LFS |
| `Minbari_Sharlin_cruiser_1600m.stl` | minbari_sharlin | capital | thing:3784126 | Canison | CC BY | yes | Settled; row in `docs/third-party.md` |
| `Narn_Fighter 16.8m.stl` | narn_frazi | fighter | thing:4238801 "Narn Frazi V2" | Badhaircut55 | CC BY-NC-SA 4.0 [R] (maintainer, Q146) | yes | The page credits upstream models (B5 X3 mod, a Celestia model, Hard Light); see Caveats |
| `Narn Gquon battlecruiser 1400m.stl` | narn_gquan | capital | thing:4364092 | Badhaircut55 | CC BY-NC-SA | yes | Settled; row in `docs/third-party.md` |
| `Io_Transfer_Point.stl` | io_transfer_station | station | thing:6750609 | JH1984 | CC BY-NC (the maintainer, 2026-12-27) | yes | Settled; row in `docs/third-party.md`; in Git LFS |
| `Narn_Jadul_station.stl` | narn_jadul | station | thing:4333199 | Badhaircut55 | CC BY (the maintainer, 2026-12-25) | yes | Settled; row in `docs/third-party.md`; in Git LFS |
| `Narn_jastat_station.stl` | narn_jastat | station | thing:4376111 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-25) | yes | NC and SA. Settled; row in `docs/third-party.md`; in Git LFS |
| `Narn_Transport.stl` | narn_transport | civilian | thing:4238805 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `Rader_strike_carrier.stl` | raider_strike_carrier | capital | thing:4262544 | Badhaircut55 (T148) | CC BY-NC-SA 4.0 [R] | yes | Already in git under LFS |
| `Raider_Fighter_16m.stl` | raider_fighter | fighter | thing:4134929 | Badhaircut55 | CC BY-NC-SA 4.0 [R] | yes |  |
| `Shadow_Fighter.stl` (Q280; replaces `Shadow_advanced_fighter_15.3m.stl`, thing:4265283) | shadow_fighter | fighter | thing:4220664 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Shadow_Battlecrab_3_sizes.stl` | shadow_battlecrab | capital | thing:40536 "Shadow Battlecrab - Babylon 5" | VGer | CC BY-SA | yes | Settled; row in `docs/third-party.md` |
| `Shadow_Scout_fighter_356m.stl` | shadow_scout | fighter | thing:4232581 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Vorlon_Destroyer-Closed_petal_position.stl` | vorlon_destroyer | capital | thing:4394171 | badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Vorlon_Destroyer (missing pedals) - 131m.stl` | vorlon_destroyer | capital | thing:4394171 | badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Vorlon_Destroyer-Open_petal_position.stl` | vorlon_destroyer | capital | thing:4394171 | badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Vorlon Dreadnought - 1528m.stl` | vorlon_heavy_cruiser | capital | thing:4394203 | badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Vorlon_Light_Fighter (pedals open).stl` | vorlon_fighter | fighter | thing:4238775 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Vree_Xill_cruiser_500m.stl` | vree_xill | capital | thing:4287694 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-23) | yes | NC and SA |
| `Varn_exile_RuHarus_Full.STL` | (Varn exile ship, a later mission) | capital | thing:4359903 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-25) | yes | NC and SA |
| `EA_Earth_force_one.stl` | ea_earthforce_one | capital | thing:4341517 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-25) | yes | NC and SA |
| `EA_Sky_dancer_shuttle.stl` | ea_survey_shuttle | civilian | thing:4381122 | Badhaircut55 | CC BY-NC-SA (the maintainer, 2026-12-25) | yes | NC and SA |

## Hulls that could move to the STL path

Redistributable and serving a game hull, by size class. Triangle counts and budget fits are in
[stl-as-the-model.md](stl-as-the-model.md); this list adds what the audit found.

- **Fighter:** `raider_fighter`, `narn_frazi`, `centauri_sentri`, `minbari_nial` (two files), `drazi_sky_serpent`, `ea_thunderbolt`, `starfury_aurora`.
- **Civilian:** `cargo_pod_craft`, `saturn_3_freighter`, `saturn_4_transport`, `saturn_8_transport`, `saturn_4_tanker` and
  `saturn_8_tanker`, `skylark_transport`, `narn_transport`, `minbari_flyer`, `centauri_shuttle`, `ea_shuttle`, `ea_atmo_shuttle`,
  `centauri_brezebel`, `brakiri_bokmai`, `ea_panama`.
- **Capital:** `ea_hyperion`, `ea_nova` (both files), `ea_omega` (four kit parts); `raider_strike_carrier`, `centauri_vorchan`,
  `brakiri_avioki`, `ea_asimov`, and `ea_earthforce_one` are already on it.
- **Station and prop:** `jumpgate`.

## Hulls that must stay procedural

**Settled since (the maintainer, 2026-12-23):** every hull of M10 below now has its page and a license that allows it, except as its row in the table says;
the rows above win over this list of the first audit.

No license could be read at the first audit, so the rebuild path stayed (32 files):

- **Fighter:** `brakiri_falkosi`, `drakh_raider` (page possible), `shadow_fighter`, `shadow_scout`, `vorlon_fighter`.
- **Civilian:** `ea_construction_tender`, `ea_mining_transport` (two files).
- **Capital:** `centauri_primus` (two files), `drakh_carrier`, `drazi_warbird`,
  `drazi_stormfalcon`, `drazi_sunhawk`, `ea_explorer`, `ea_warlock`, `isa_victory` and `isa_whitestar` (page possible), `minbari_sharlin`,
  `narn_gquan`, `shadow_battlecrab` (page possible; that page is BY-SA 4.0), `vorlon_destroyer` (three files; page possible),
  `vorlon_heavy_cruiser`, `vree_xill`.
- **Station:** `centauri_station`, the EA asteroid base, the Narn Jadul and Jastat stations (none built yet), `io_transfer_station`, the old
  `EA Babylon 5 Station.stl` (comparison only; the game's station is the CC0 model).

The maintainer can settle the seven files with a candidate page by reading its license on the live Thingiverse page: the
White Star and the Victory destroyer (thing:4297684), the Drakh raider (thing:4322578), the Battlecrab (thing:40536) and the
Vorlon destroyer (thing:4394171).

## Caveats

- A Thingiverse license binds the uploader's own work only. The Narn Frazi page says its mesh comes from the Babylon 5 X3 mod, a
  Celestia model and the Hard Light community. Fan meshes made from game-mod models may carry no right to relicense; the other
  models were not checked for it. The maintainer takes the page's CC BY-NC-SA 4.0 as the Frazi's license (Q146).
- `docs/third-party.md` records Hyperion (thing:917326) as BY-NC-SA 4.0, a 2016 archive shows BY-SA 3.0. The maintainer: BY-NC-SA 4.0
  holds, the archive is an earlier edit (Q146).
- The license versions come from the maintainer (Q118: "all CC BY-NC-SA 4.0"; the Omega kit row says "4.0 assumed"), not from pages.
- Mesh edits (thinning, patching) make a derivative; BY-SA and BY-NC-SA derivatives keep that license, so the committed mesh and its
  built asset carry it too, as the strike carrier's do.
