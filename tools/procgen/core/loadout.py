"""A hull's built mounts against its loadout (M10-T03's ``data/capitals/loadouts.json``): each hull task checks that
its manifest carries the weapons, interceptors and launch bays its loadout row names, on mounts of the right kind (a fixed
gun's mount kept within its row's arc).

Pure: it reads the two JSON documents as dicts, so a hull's Python test and any later tool share one rule.
"""

from __future__ import annotations

import json
from collections import Counter
from collections.abc import Mapping
from pathlib import Path
from typing import Any

LOADOUTS = Path(__file__).resolve().parents[3] / "data" / "capitals" / "loadouts.json"
# Which hardpoint kind (parts/capital.py; ``gun`` a faction fighter's) carries each weapon kind of the loadout file.
MOUNT_FOR_KIND = {
    "bolt_light": "turret", "bolt_medium": "turret", "bolt_heavy": "turret", "bolt_fixed": "turret",
    "beam_pulsed": "beam", "beam_sustained": "beam",
    "missile": "missile", "torpedo": "missile",
    "interceptor": "interceptor",
    "mine_energy": "mine", "mine_guided": "mine",
    "fighter_gun": "gun",  # a fighter's forward guns, one mount naming its muzzles (M10-T38 on)
}  # fmt: skip


def read(path: Path = LOADOUTS) -> dict[str, Any]:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def problems(hardpoints: Mapping[str, Any], loadouts: Mapping[str, Any], hull_id: str) -> list[str]:
    """What differs between a built hull's ``hardpoints.json`` and its loadout row; empty when they agree."""
    out: list[str] = []
    entry = loadouts["hulls"].get(hull_id)
    if entry is None:
        return [f"{hull_id}: no loadout row"]
    weapons = loadouts["weapons"]
    wanted = Counter({**entry["weapons"], **entry["interceptors"]})
    built: Counter[str] = Counter()
    for mount in hardpoints.get("weapons", []):
        wid = mount.get("weapon")
        if wid is None:
            out.append(f"mount {mount['name']!r} names no weapon")
            continue
        built[wid] += 1
        if wid not in weapons:
            out.append(f"mount {mount['name']!r}: unknown weapon {wid!r}")
        elif MOUNT_FOR_KIND.get(weapons[wid]["kind"]) != mount["kind"]:
            out.append(f"mount {mount['name']!r} is a {mount['kind']}, {wid!r} needs a {MOUNT_FOR_KIND.get(weapons[wid]['kind'])}")
        elif weapons[wid]["kind"] == "bolt_fixed" and float(mount.get("traverse_deg", 0.0)) > 0.5 * float(weapons[wid].get("arc_deg", 0.0)):
            # A fixed gun is aimed by the hull: its mount turns no further than the row's arc allows (Q71).
            out.append(f"mount {mount['name']!r} traverses {mount['traverse_deg']} deg, the fixed {wid!r} allows {0.5 * float(weapons[wid].get('arc_deg', 0.0))}")
    if built != wanted:
        out.append(f"weapons built {dict(sorted(built.items()))}, the loadout has {dict(sorted(wanted.items()))}")
    launched: Counter[str] = Counter()
    for bay in hardpoints.get("bays", []):
        if bay.get("visitors_only"):  # a bay that holds no craft of the hull's own (the strike carrier's)
            continue
        berths = [craft for craft in bay.get("berth_craft") or [] if craft]  # a berth for any visitor names no craft (the Asimov's third)
        if berths and bay.get("craft", berths[0]) in berths and int(bay.get("capacity", 0)) <= len(berths):  # each berth its own craft (the Asimov's)
            launched.update(berths)
        else:  # its own fighters, through one lane or more (the G'Quan's); a craft only its berths name is a visitor (the Sharlin's Flyers), unless the loadout has it (the Victory's Kestrels)
            launched[bay.get("craft", "?")] += int(bay.get("capacity", 0))
            for craft in sorted(set(berths) - {bay.get("craft")}):
                launched[craft] += min(int(bay.get("berths", 0)), int(entry["launches"].get(craft, 0)))
    pads = Counter(str(cradle.get("craft", "?")) for cradle in hardpoints.get("cradles", []))
    for craft, count in pads.items():  # a hull may carry fewer craft than it has pads for them
        launched[craft] += min(count, int(entry["launches"].get(craft, 0)))
    if launched != Counter(entry["launches"]):
        out.append(f"bays launch {dict(sorted(launched.items()))}, the loadout has {dict(sorted(entry['launches'].items()))}")
    return out


__all__ = ["LOADOUTS", "MOUNT_FOR_KIND", "problems", "read"]
