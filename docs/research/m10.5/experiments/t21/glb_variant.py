"""M10.5-T21: rewrite a hull glb with its vertices welded at a tolerance (m), to see what Godot 4.8's LOD chain makes of it."""
import sys
from pathlib import Path
import numpy as np
from tools.procgen.core.glb import read_glb, write_glb

src, out, tol = Path(sys.argv[1]), Path(sys.argv[2]), float(sys.argv[3])
smooth = len(sys.argv) > 4 and sys.argv[4] == 'smooth'  # diagnostic: one normal per position
m = read_glb(src)
for p in m.primitives:
    if tol > 0:
        key = np.round(p.positions / tol).astype(np.int64)
        _, inv = np.unique(key, axis=0, return_inverse=True); inv = inv.ravel()
        mean = np.zeros((inv.max() + 1, 3)); np.add.at(mean, inv, p.positions); mean /= np.bincount(inv)[:, None]
        p.positions = mean[inv].astype(np.float32)
    if smooth:
        key = np.round(p.positions / 1e-5).astype(np.int64)
        _, inv = np.unique(key, axis=0, return_inverse=True); inv = inv.ravel()
        acc = np.zeros((inv.max() + 1, 3)); np.add.at(acc, inv, p.normals)
        acc /= np.maximum(np.linalg.norm(acc, axis=1), 1e-9)[:, None]; p.normals = acc[inv].astype(np.float32)
write_glb(out, m.primitives, m.doc["meshes"][0]["name"])
print(out.name, "written")
