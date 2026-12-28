#!/usr/bin/env python3
"""Writes the capitals' handling from its one table, data/capitals/handling.json, into their specs, assets/ships/<id>.tres.

The table says how fast a hull turns, how quickly it gets there, and what its thrusters and mains give it, in degrees and meters
a second; a spec holds newtons and newton meters, which follow from its mass and inertia. A longer hull takes longer to its full turn
rate, and to lose it: the raider carrier's time by the root of their lengths. How a hull brakes is its own: a reaction hull keeps its
retros' share of the mains, a gravitic one its `gravitic_fraction`, unless its row names its `brake`. A row whose ship has no spec yet
is passed over.

Usage: scripts/capital_handling.py           write the specs
       scripts/capital_handling.py --check   exit 1 and name every value that differs from the table

Python 3.11, stdlib only.
"""
from __future__ import annotations

import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TABLE = "data/capitals/handling.json"
SPECS = "assets/ships"
TOLERANCE = 1e-3


def handling(table: dict, ship: str) -> dict:
    """`ship`'s handling as plain numbers: its own row's, its share of the baseline's, or its rate built up as its length asks."""
    row, base = table["ships"][ship], table["baseline"]
    share = float(row.get("share", 1.0))
    rate = row.get("rate_dps", [r * share for r in base["rate_dps"]])
    turn = row.get("turn_dps2", [t * share for t in base["turn_dps2"]])
    if "length_m" in row:
        slower = math.sqrt(row["length_m"] / base["length_m"])
        rate = [float(row["rate_dps"])] * 3
        turn = [t * (r / b) / slower for t, r, b in zip(base["turn_dps2"], rate, base["rate_dps"])]
    return {
        "rate_dps": rate,
        "turn_dps2": turn,
        "side_mps2": row.get("side_mps2", base["side_mps2"] * share),
        "ahead_mps2": float(row["ahead_mps2"]),
        "nozzles": row.get("nozzles"),
        "brake": row.get("brake"),
    }


def _read(text: str, key: str) -> list[float] | None:
    found = re.search(rf"^{key} = (?:Vector3\((.*)\)|(.*))$", text, re.M)
    return [float(x) for x in (found[1] or found[2]).split(",")] if found else None


def wanted(text: str, h: dict) -> dict[str, list[float]]:
    """The spec's values for handling `h`, from the mass, inertia and braking share it has."""
    mass, inertia = _read(text, "mass")[0], _read(text, "inertia")
    main = mass * h["ahead_mps2"] / h["nozzles"]
    side = mass * h["side_mps2"]
    out = {
        "pod_main_thrust": [main],
        "rcs_force_max": [side, side, 0.0],
        "rcs_torque_max": [i * math.radians(t) for i, t in zip(inertia, h["turn_dps2"])],
        "rate_max": h["rate_dps"],
    }
    if 'propulsion = &"gravitic"' in text:
        brake = h["brake"] if h["brake"] is not None else _read(text, "gravitic_fraction")[0]
        out["gravitic_fraction"] = [brake]
        out["pod_retro_thrust"] = [main * brake]
        out["gravitic_side_fraction"] = [h["side_mps2"] / h["ahead_mps2"]]
    else:
        share = h["brake"]
        if share is None:
            share = round(_read(text, "pod_retro_thrust")[0] / _read(text, "pod_main_thrust")[0], 3)
        out["pod_retro_thrust"] = [main * share]
    return out


def _line(key: str, values: list[float]) -> str:
    said = [f"{v:.4g}" for v in values]
    return f"{key} = Vector3({', '.join(said)})" if len(said) > 1 else f"{key} = {float(said[0]) if 'e' not in said[0] else said[0]}"


def apply(text: str, h: dict) -> str:
    """The spec's text with handling `h`; a value it does not have yet goes in before the resource's end."""
    for key, values in wanted(text, h).items():
        line = _line(key, values)
        text, found = re.subn(rf"^{key} = .*$", lambda _m: line, text, flags=re.M)
        if not found:
            text = f"{text.rstrip()}\n{line}\n"
    return text


def differences(text: str, h: dict) -> list[str]:
    """Each value of the spec that is not the table's, said in words."""
    out = []
    for key, values in wanted(text, h).items():
        have = _read(text, key)
        if have is None or any(abs(a - b) > TOLERANCE * max(abs(b), 1e-9) for a, b in zip(have, values)):
            out.append(f"{key} is {have}, the table gives {[float(f'{v:.4g}') for v in values]}")
    return out


def main(argv: list[str], root: Path = ROOT) -> int:
    table = json.loads((root / TABLE).read_text(encoding="utf-8"))
    problems: list[str] = []
    for ship in table["ships"]:
        path = root / SPECS / f"{ship}.tres"
        if not path.exists():
            continue
        h = handling(table, ship)
        if h["nozzles"] is None:
            problems.append(f"{ship}: it has a spec, so its row needs its main nozzles")
            continue
        text = path.read_text(encoding="utf-8")
        if "--check" in argv:
            problems += [f"{ship}: {said}" for said in differences(text, h)]
        else:
            path.write_text(apply(text, h), encoding="utf-8", newline="\n")
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems and "--check" in argv:
        print("run scripts/capital_handling.py", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
