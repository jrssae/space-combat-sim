"""M10.5-T21: how much of a hull glb's first surface is open border (what Godot 4.8's LOD importer locks)."""
import sys
from pathlib import Path
import numpy as np
from tools.procgen.core.glb import read_glb

for path in sys.argv[1:]:
    m = read_glb(Path(path)); p = m.primitives[0]
    pos = np.round(p.positions / 1e-5).astype(np.int64)
    _, vid = np.unique(pos, axis=0, return_inverse=True)
    tri = vid.ravel()[p.indices.reshape(-1, 3)] if vid.ndim > 1 else vid[p.indices.reshape(-1, 3)]
    e = np.sort(np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]), axis=1)
    ue, cnt = np.unique(e, axis=0, return_counts=True)
    border = ue[cnt == 1]; bv = np.unique(border)
    touch = np.isin(tri, bv).any(axis=1).sum()
    print(f"{Path(path).name}: prims {len(m.primitives)} tris {len(tri)} verts {len(p.positions)} welded {vid.max()+1} "
          f"border edges {len(border)} non-manifold {int((cnt > 2).sum())} tris touching border {touch}")
