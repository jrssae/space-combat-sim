#!/usr/bin/env python3
"""Lays out the ship line-up (`data/scenarios/ship_showcase.json`) from the ships' own boxes: run it after adding a ship to its row.

A row is a faction. Its beacons and its ships stand on one line, the row's axis: the civilians' beacon, the civilians, then the military beacon and
the military ships, every ship's box centered on the axis. The gaps along the row and between the rows are the same everywhere, so a wide ship moves
its neighbors' rows aside. A group (a wing of fighters, a pair) flies side by side. No ship stands in another's shadow: the sun shines level across
the rows, so each row is a step higher than the one on its sunny side, as is each ship of a group, and a wide ship keeps the one behind it farther
off. Which ship is in which row, and the order along it, is read
from the file as it stands; a new ship needs only its row's rough x and a z after the ship it follows.

The stations and the platforms (their role in the catalogue) stand on a level of their own above Babylon 5, whatever their people: in one line along
its length, the smallest next to the beacon that names the level and each larger than the one before it. The gaps there follow the sizes of the two beside them, and the level is
as high as it takes that no shadow falls between it and the rows, or on Babylon 5. A new one may stand anywhere.

    python3 scripts/showcase_layout.py [--check]
"""

from __future__ import annotations

import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCENARIO = ROOT / "data/scenarios/ship_showcase.json"
CATALOGUE = ROOT / "data/ships/catalogue.json"
ASSETS = ROOT / "assets/generated"

STATION_ASSET = "babylon5_station_ref"  # Babylon 5, `Station.ASSET_ID`
FRONT_Z = -14984.0  # level with the docking bay's mouth: every row's first beacon
LAST_ROW_X = 11000.0  # the row nearest the station; the others stand sunward of it
AFTER_BEACON_M = 400.0  # from a beacon to the first bow behind it
BEFORE_SECOND_BEACON_M = 1300.0  # from the last civilian's stern to the military beacon: `goto` puts the player 1 000 m ahead of a beacon
ROW_GAP_M = 300.0  # between the widest ships of two neighboring rows
ABREAST_GAP_M = 30.0  # between two small craft of a group, or a tenth of a big ship's width
FIRST_ROW_Y = -1200.0  # the row nearest the sun, level with the station's axis, as the player's start is
MIN_STEP_M = 100.0  # a row stands at least this much higher than the one before it
CLEAR_M = 30.0  # between a row's shadow and the lowest ship it would touch
GROUP_CLEAR_M = 3.0  # the same between two small craft of a group
SUN_SLOPES = (0.212, 0.219)  # how far aft the sun stands per meter across the rows, over the hours the line-up is lit (the test reads the star itself)
AHEAD_M, SUNWARD_M = 2000.0, 3000.0  # the player's start, ahead of the mouth and sunward of the first row, from where all the steps are in view
GROUP = re.compile(r"^(.*?) \d+$")
LEVEL_ROLES = ("station", "platform")  # the catalogue's roles that stand on the level above Babylon 5
LEVEL_BEACON = "STATIONS"
LEVEL_CLEAR_M = 500.0  # between the level's lowest hull and the highest thing under it
LEVEL_BEACON_M = 100.0  # from the level's beacon to its first hull
LEVEL_GAP_SHARE = 0.5  # between two hulls of the level, as a share of the bigger one's size
IN_LINE = ("shadow_battlecrab", "vorlon_heavy_cruiser")  # numbered, but too wide to stand side by side
PAIRS = ({"CARGO POD", "MAINTENANCE BOT"},)  # named apart, shown side by side


def _boxes() -> tuple[dict[str, tuple[list[float], list[float]]], dict[str, str]]:
    """Each asset's and each catalogue type's box, and each type's role."""
    assets, roles = {}, {}

    def walk(node: object) -> None:
        if isinstance(node, dict):
            if "id" in node and "asset" in node:
                assets[node["id"]] = node["asset"]
                roles[node["id"]] = node.get("role", "")
            for value in node.values():
                walk(value)
        elif isinstance(node, list):
            for value in node:
                walk(value)

    walk(json.loads(CATALOGUE.read_text()))
    out = {}
    for path in ASSETS.glob("*/manifest.json"):
        manifest = json.loads(path.read_text())
        if "aabb_min" in manifest:
            out[path.parent.name] = (manifest["aabb_min"], manifest["aabb_max"])
    return {**out, **{type_id: out[asset] for type_id, asset in assets.items() if asset in out}}, roles


def _gap(length_a: float, length_b: float) -> float:
    """The clear space between two ships nose to tail: a quarter of the longer one, from 60 m to 400 m, in tens."""
    return round(min(max(0.25 * max(length_a, length_b), 60.0), 400.0), -1)


def _shades(sunny: tuple, other: tuple) -> bool:
    """Whether `sunny`'s shadow falls along `other`, both seen from above as (low x, low z, high x, high z)."""
    near, far = max(0.0, other[0] - sunny[2]), other[2] - sunny[0]
    return far > 0.0 and other[1] + SUN_SLOPES[0] * near < sunny[3] and other[3] + SUN_SLOPES[1] * far > sunny[1]


def _step_up(rows: list[list[dict]], boxes: dict, place) -> None:  # noqa: ANN001
    """Raises each row over the shadows of the rows before it; an entry's `_y` is its height over its row's line."""
    stood: list[tuple[tuple, float]] = []  # each placed ship from above, and its top
    y = FIRST_ROW_Y
    for index, row in enumerate(rows):
        spans = []
        for entry in row:
            (low, high), at, rise = boxes[entry.get("asset", entry["type"])], place(entry), entry.pop("_y", 0.0)
            spans.append((entry, rise, low[1], high[1], (at[0] + low[0], at[2] + low[2], at[0] + high[0], at[2] + high[2])))
        if index:
            y += MIN_STEP_M
            for _, rise, low_y, _, span in spans:
                y = max([y, *(top + CLEAR_M - rise - low_y for other, top in stood if _shades(other, span))])
            y = 10.0 * math.ceil(y / 10.0)
        for entry, rise, _, high_y, span in spans:
            place(entry)[1] = round(y + rise)
            stood.append((span, y + rise + high_y))


def _lay_level(level: list[dict], under: list[dict], station: list[float], boxes: dict, place) -> None:  # noqa: ANN001
    """The stations over Babylon 5 (its middle at `station`), in one line along its axis behind their beacon, above all of `under`."""
    beacon = next(e for e in level if e["type"] == "nav_buoy")
    sides = lambda e: sorted((high - low for low, high in zip(*boxes[e["type"]])), reverse=True)  # noqa: E731
    size = lambda e: sides(e)[0]  # noqa: E731
    hulls = sorted((e for e in level if e is not beacon), key=lambda e: [round(side) for side in sides(e)])
    top = station[1] + boxes[STATION_ASSET][1][1]
    for entry in under:
        top = max(top, place(entry)[1] + (boxes[entry.get("asset", entry["type"])][1][1] if entry["type"] != "nav_buoy" else 0.0))
    # The hulls hang level by their middles, the lowest of them clear of what is under the level.
    middle = top + LEVEL_CLEAR_M + max(0.5 * (boxes[e["type"]][1][1] - boxes[e["type"]][0][1]) for e in hulls)
    middle = 10.0 * math.ceil(middle / 10.0)
    z = FRONT_Z
    place(beacon)[:], beacon["forward"] = [station[0], middle, z], [0, 0, 1]
    for index, entry in enumerate(hulls):
        low, high = boxes[entry["type"]]
        z += LEVEL_BEACON_M if index == 0 else LEVEL_GAP_SHARE * max(size(entry), size(hulls[index - 1]))
        place(entry)[:] = [station[0] - 0.5 * (low[0] + high[0]), middle - 0.5 * (low[1] + high[1]), z - low[2]]
        z += high[2] - low[2]


def _group_of(entry: dict) -> str:
    name = entry.get("name", entry.get("type"))
    for pair in PAIRS:
        if name in pair:
            return "/".join(sorted(pair))
    found = GROUP.match(name)
    return f"{found[1]}/{entry['type']}" if found and entry["type"] not in IN_LINE else name


def layout(data: dict) -> dict:
    boxes, roles = _boxes()
    place = lambda e: e["position"] if "position" in e else e["offset"]  # noqa: E731
    everything = [*data["props"], *data["capitals"], *data["spawns"]]
    level = [e for e in everything if roles.get(e["type"]) in LEVEL_ROLES or e.get("name") == LEVEL_BEACON]
    entries = [e for e in everything if e not in level]
    beacons = [e for e in entries if e["type"] == "nav_buoy"]
    # A row is known by its first beacon; every other entry belongs to the nearest one.
    heads = sorted((e for e in beacons if abs(place(e)[2] - FRONT_Z) < 1.0), key=lambda e: place(e)[0])
    rows: list[list[dict]] = [[] for _ in heads]
    for entry in entries:
        faction = next((i for i, h in enumerate(heads) if entry["type"] == "nav_buoy" and entry["name"].rsplit(" ", 1)[0] == h["name"].rsplit(" ", 1)[0]), None)
        rows[faction if faction is not None else min(range(len(heads)), key=lambda i: abs(place(heads[i])[0] - place(entry)[0]))].append(entry)

    half_widths = []
    for row in rows:
        row.sort(key=lambda e: place(e)[2])
        groups: list[list[dict]] = []
        for entry in row:
            if groups and entry["type"] != "nav_buoy" and groups[-1][0]["type"] != "nav_buoy" and _group_of(groups[-1][0]) == _group_of(entry):
                groups[-1].append(entry)
            else:
                groups.append([entry])
        z, widest, before, half_before = FRONT_Z, 0.0, 0.0, 0.0  # z: the last stern, or the beacon
        for index, group in enumerate(groups):
            if group[0]["type"] == "nav_buoy":
                z += BEFORE_SECOND_BEACON_M if index else 0.0
                place(group[0])[2], group[0]["forward"], before = z, [0, 0, 1], 0.0
                group[0]["_x"] = 0.0
                continue
            group.sort(key=lambda e: e.get("name", ""))
            spans = [boxes[e.get("asset", e["type"])] for e in group]
            length = max(high[2] - low[2] for low, high in spans)
            widths = [high[0] - low[0] for low, high in spans]
            gap = max(ABREAST_GAP_M, 0.1 * max(widths))
            left = -0.5 * (sum(widths) + gap * (len(group) - 1))
            widest = max(widest, -left)
            z += max(_gap(before, length), math.ceil(SUN_SLOPES[1] * (half_before - left))) if before else AFTER_BEACON_M
            # Side by side, the first nearest the sun: each next one a step up, the group's middle on the row's line.
            rises = [0.0]
            for (_, high), (low, _) in zip(spans, spans[1:]):
                rises.append(rises[-1] + high[1] - low[1] + GROUP_CLEAR_M)
            for entry, (low, high), width, rise in zip(group, spans, widths, rises, strict=True):
                entry["_x"], entry["_y"] = left - low[0], rise - 0.5 * rises[-1]
                place(entry)[2] = z + 0.5 * length - 0.5 * (low[2] + high[2])  # the group's middles level
                left += width + gap
            z, before, half_before = z + length, length, 0.5 * (sum(widths) + gap * (len(group) - 1))
        half_widths.append(widest)

    x = LAST_ROW_X
    for index in reversed(range(len(rows))):
        if index < len(rows) - 1:
            x = round(x - half_widths[index + 1] - ROW_GAP_M - half_widths[index], -1)
        for entry in rows[index]:
            place(entry)[0] = x + entry.pop("_x")
    _step_up(rows, boxes, place)
    _lay_level(level, entries, data["anchor"]["at"], boxes, place)
    for entry in everything:
        place(entry)[:] = [round(v) for v in place(entry)]
    start = [round(x - SUNWARD_M), round(FIRST_ROW_Y), round(FRONT_Z - AHEAD_M)]
    data["player"]["position"] = start
    ships = [place(e) for e in entries if e["type"] not in ("nav_buoy", "display_model")]  # the rows'
    ways = [_unit([at[axis] - start[axis] for axis in range(3)]) for at in ships]
    # Facing halfway between the two ships farthest apart in the view: every one is in it.
    edges = min(((a, b) for a in ways for b in ways), key=lambda pair: sum(p * q for p, q in zip(*pair)))
    data["player"]["forward"] = [round(v, 2) for v in _unit([p + q for p, q in zip(*edges)])]
    return data


def _unit(way: list[float]) -> list[float]:
    return [v / math.hypot(*way) for v in way]


def write(data: dict) -> str:
    """The scenario as it is kept: one entry a line in the lists."""
    parts = []
    for key, value in data.items():
        if isinstance(value, list) and value and isinstance(value[0], dict):
            parts.append(f' {json.dumps(key)}: [\n  ' + ",\n  ".join(json.dumps(v, ensure_ascii=False) for v in value) + "]")
        else:
            parts.append(f" {json.dumps(key)}: {json.dumps(value, ensure_ascii=False)}")
    return "{" + ",\n".join(parts).lstrip() + "}\n"


def main() -> int:
    before = json.loads(SCENARIO.read_text())
    after = write(layout(json.loads(SCENARIO.read_text())))
    if "--check" in sys.argv[1:]:
        same = json.loads(after) == before
        print("the line-up is laid out" if same else "the line-up is out of line: run scripts/showcase_layout.py")
        return 0 if same else 1
    SCENARIO.write_text(after)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
