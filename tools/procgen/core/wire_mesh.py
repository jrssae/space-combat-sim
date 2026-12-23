"""A hull's own wire mesh: what the HUD's green wireframe finds its lines on, for a hull whose far mesh gives a tangle.

The wireframe draws the creases of a capital's far mesh (``core/far_mesh.py``). On a wide hull seen from above, with plates, pipes and
pads all over it, those creases fill the picture at the HUD's size. Such a hull's generator hands over a mesh of its large shapes alone
(:func:`add_wire`), closed solids that may stand in one another, in the ship's frame. The mesh entry gains ``wire``: the file
(``<asset>_wire.glb``, in the frame of the piece's own mesh), its triangles and vertices. The game draws the piece's wireframe from it
(``RenderPiece.wire_mesh``), and the outline an unknown contact shows is made from it (``core/outline_mesh.py``).
"""

from __future__ import annotations

from pathlib import Path
from typing import Any

import numpy as np

from . import outline_mesh as om
from .glb import GlbPrimitive, write_glb

WIRE_SUFFIX = "wire"


def add_wire(out_dir: Path, manifest: dict[str, Any], piece: str, vertices: np.ndarray, faces: np.ndarray) -> list[Path]:
    """Writes ``piece``'s wire mesh beside its own and records it in ``manifest`` (changed in place); the files written."""
    entry = manifest["pieces"][piece]["mesh"]
    name = f"{Path(entry['file']).stem}_{WIRE_SUFFIX}.glb"
    v = np.asarray(vertices, dtype=float) - np.asarray(manifest["centroid_offset"], dtype=float)
    path = Path(out_dir) / name
    write_glb(path, [GlbPrimitive(v, om.normals(v, faces), np.zeros((len(v), 2)), faces.reshape(-1), WIRE_SUFFIX)], Path(name).stem)
    sidecar = path.with_name(name + ".import")
    sidecar.write_text(om.IMPORT_SIDECAR, encoding="utf-8", newline="\n")
    wire = {"file": name, "triangles": len(faces), "vertices": len(v)}
    for same in om.mesh_entries(manifest):
        if same["file"] == entry["file"]:
            same["wire"] = dict(wire)
    return [path, sidecar]


__all__ = ["WIRE_SUFFIX", "add_wire"]
