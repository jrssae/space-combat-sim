# Milestone 10: acceptance criteria

Milestone index: [m10-factions-and-capital-ships.md](../m10-factions-and-capital-ships.md).

| # | Criterion | Kind | Done |
|---|---|---|---|
| AC1 | References: every hull and fighter identified, its length approved by the maintainer (Q4), its proportions, colors, and weapons described in `docs/design-references.md`; nothing from the references in git | A | |
| AC2 | Weapons and balance concept (T03): D12.9's kinds per faction and hull, the blast sizes (Q18), the `capital` brain's behavior (Q16) and the balance fights, approved by the maintainer | A | |
| AC3 | Special mechanics concept (T04): D12.11 written and approved by the maintainer | A | |
| AC4 | Factions: the relation table and styles as data (D12.3), renegades with their marking on EA hulls, tests on the relations | A | |
| AC5 | Framework: the capital parts library, the section model, collision per section and the organic parts and sheen have Python tests (budgets, coverage, determinism, sections cover the hull); the class budgets are approved (Q38) | A | |
| AC6 | Every hull, fighter and small craft in the tables (T19 to T42, T50 to T60) meets the output contract, has Python tests (budgets, frames, hardpoints, sections, determinism), passes the 90 % compare (Q10), stays within its class budget (Q38), has low and high texture sets and its VRAM recorded; the maintainer has seen its look sheet | A | |
| AC7 | Capitals in the game (tests): native flight with zero damping, compound collision, hits by section, targetable and broadcast, in the tier, opening jump points | A | |
| AC8 | Damage: a section lost takes its subsystems; every explosion is a falloff blast (tests); disabled hulks drift and stay in the tier; a capital breaks up in stages, with blasts that hurt what is near (tests) | A | |
| AC9 | Weapons: beams, interceptors, capital turrets, missiles and mines in the native core, identical with 1 and 6 threads and between `sim_step` threaded and `delayed`; parity recordings green; the stand-ins and their counters are gone | A | |
| AC10 | AI: capitals fight by their profile, carriers launch their fighters, fighters attack capitals and subsystems; T03's balance fights hold in seeded headless runs | A | |
| AC11 | The special mechanics work as D12.11 says (tests per mechanic) | A | |
| AC12 | HUD: a capital's subsystems in the target menu's second level and on the target box (M5's menu tests pass) | A | |
| AC13 | Helm: flown in free flight (T168); docking to take it is M52's | - | moved to M52 |
| AC14 | Cost: the bench on real hulls (Q21) with M4's bars measured again; on the maintainer's GPU a fleet action of capitals of several factions in view: `renderer = forward_plus`, FPS, draw calls and VRAM recorded | A | |
| AC15 | Docs and the suite: the architecture section, `docs/assets-capital.md`, a `docs/playtest.md` M10 section, the roadmap row, `info.md`; `scripts/run_tests.sh` green once, at the end | A | |
| AC16 | (H) The maintainer flies it: each hull's look near and far, the beams and interceptors, a capital's break-up and blast, disabled hulks, the ancients' mechanics, the fleet sandbox | H | |
