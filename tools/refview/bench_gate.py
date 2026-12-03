"""The bench gate for a new hull (M10-T99, Q123; docs/howto-capital-ship.md, section 8): 100 of the hull against the usual mix.

Run both benches in the same layout, then compare their summaries:

    bench typical 100                                  -> reports/perf/<label>/.../summary.json  (the usual mix)
    bench typical 100 capitals=1 hull=<id>             -> the hull's run
    python3 -m tools.refview.bench_gate <mix summary.json> <hull summary.json> --asset assets/generated/<id>

The hull is worse when its fps is at least 15 % lower or its frame time at least 2 ms longer (a standing rule, Q123). Then
measure the top causes (sim tick, draw calls, the far-mesh swap, collision, shadows) and propose fixes with their gains and
costs, changing nothing without the maintainer's OK. Every reading comes from the run's measured window (``render.window``):
the Omega's builder once quoted the window's 20 fps beside the opening's 45 for the same run.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

FPS_DROP = 0.15  # the hull is worse at this share of fps lost
FRAME_MS_MORE = 2.0  # or at this much more frame time
PHASE = "window"  # the measured window of a bench run (``render``'s ``forming``, ``open`` and ``window``)


def readings(summary: dict) -> dict[str, float]:
    """One run's numbers from its measured window: fps, frame and GPU time, draw calls, the sim tick's median."""
    render = summary["render"][PHASE]
    return {"fps": round(float(render["fps"]), 1), "frame_ms": round(float(render["frame_ms_median"]), 2),
            "gpu_ms": round(float(render["gpu_ms_median"]), 2), "draw_calls": float(render["draw_calls_median"]),
            "tick_ms": round(float(summary["stages"]["tick"]["median_us"]) / 1000.0, 2)}


def collision_shapes(manifest: dict) -> int:
    """The hull's collision shapes, every section's (the Omega's 383 made the ram check cost 10.6 ms a tick at 100 hulls)."""
    return sum(int(s.get("shapes", 0)) for s in manifest.get("sections", []))


def verdict(mix: dict, hull: dict) -> tuple[bool, list[str]]:
    """Whether the hull's run is worse than the mix's, with the reasons."""
    a, b = readings(mix), readings(hull)
    why = []
    if b["fps"] <= (1.0 - FPS_DROP) * a["fps"]:
        why.append(f"fps {b['fps']} against {a['fps']}: {100.0 * (1.0 - b['fps'] / a['fps']):.0f} % lower (bar {100 * FPS_DROP:.0f} %)")
    if b["frame_ms"] >= a["frame_ms"] + FRAME_MS_MORE:
        why.append(f"frame {b['frame_ms']} ms against {a['frame_ms']}: +{b['frame_ms'] - a['frame_ms']:.2f} ms (bar +{FRAME_MS_MORE} ms)")
    return bool(why), why


def report(mix: dict, hull: dict, shapes: int | None = None) -> str:
    """The gate's lines: both runs' readings, the collision shape count, the verdict."""
    a, b = readings(mix), readings(hull)
    worse, why = verdict(mix, hull)
    lines = [f"{'':5s} {'fps':>7s} {'frame ms':>9s} {'GPU ms':>7s} {'draws':>6s} {'tick ms':>8s}"]
    for name, r in (("mix", a), ("hull", b)):
        lines.append(f"{name:5s} {r['fps']:7.1f} {r['frame_ms']:9.2f} {r['gpu_ms']:7.2f} {r['draw_calls']:6.0f} {r['tick_ms']:8.2f}")
    if shapes is not None:
        lines.append(f"collision shapes a hull: {shapes}")
    lines.append("WORSE: measure the causes and propose fixes, change nothing" if worse else "OK: within the bench rule")
    lines += [f"  {w}" for w in why]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("mix", help="the usual mix's summary.json")
    ap.add_argument("hull", help="the hull run's summary.json")
    ap.add_argument("--asset", default="", help="the built asset's folder, for its collision shape count")
    args = ap.parse_args(argv)
    mix, hull = (json.loads(Path(p).read_text()) for p in (args.mix, args.hull))
    shapes = collision_shapes(json.loads((Path(args.asset) / "manifest.json").read_text())) if args.asset else None
    print(report(mix, hull, shapes))
    return 1 if verdict(mix, hull)[0] else 0


if __name__ == "__main__":
    raise SystemExit(main())
