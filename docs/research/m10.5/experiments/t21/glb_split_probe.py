"""M10.5-T21: which vertex split stops Godot 4.8's LOD chain on a hull glb. Writes variants with one attribute unified:
uv (all UVs equal), color (all colours equal), crease<deg> (normals averaged over faces within <deg> of each other)."""
import sys
from pathlib import Path
import numpy as np
from tools.procgen.core.glb import read_glb, write_glb

src, out_dir = Path(sys.argv[1]), Path(sys.argv[2])
for variant in sys.argv[3:]:
    m = read_glb(src)
    p = m.primitives[0]
    if variant == "uv":
        p.uv = np.zeros_like(p.uv)
    elif variant == "color":
        p.colors = np.zeros_like(p.colors)
    elif variant.startswith("crease"):
        cos_t = np.cos(np.radians(float(variant[6:])))
        tri = p.indices.reshape(-1, 3); a, b, c = (p.positions[tri[:, k]] for k in range(3))
        fn = np.cross(b - a, c - a); area2 = np.linalg.norm(fn, axis=1); fn = fn / np.maximum(area2, 1e-12)[:, None]
        key = np.round(p.positions / 1e-5).astype(np.int64); _, pid = np.unique(key, axis=0, return_inverse=True); pid = pid.ravel()
        corner_face = np.repeat(np.arange(len(tri)), 3); corner_v = tri.ravel()
        new = p.normals.astype(np.float64).copy()
        order = np.argsort(pid[corner_v], kind="stable"); groups = np.split(order, np.flatnonzero(np.diff(pid[corner_v][order])) + 1)
        for g in groups:  # each position: average the faces whose normal is within the crease of this corner's face
            f = corner_face[g]; n = fn[f]; w = area2[f][:, None] * n
            near = (n @ n.T) >= cos_t
            acc = near.astype(float) @ w
            acc /= np.maximum(np.linalg.norm(acc, axis=1), 1e-12)[:, None]
            new[corner_v[g]] = acc
        p.normals = new.astype(np.float32)
    write_glb(out_dir / f"v_{variant}.glb", m.primitives, m.doc["meshes"][0]["name"])
    print("written", variant)
