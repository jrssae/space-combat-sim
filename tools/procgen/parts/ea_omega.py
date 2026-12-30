"""The Omega-class destroyer's shared frame, numbers and helpers (M10-T21; rebuilt spec-first in M10-T68).

Authored frame: x to starboard, y up from the spine's axis, z aft from the tip of the bulbed barrel under the bow; 1 714.3 m
long (docs/assets-capital.md, "M10 lengths (T01)"). It is the build spec's frame (``references/screenshots/M10-T68 Omega
review/spec``: the Agamemnon measured into stations and pieces), so every number here is a measured one.

The hull is built one region per file, bow to stern, each from its measured shells and fittings (``ea_omega_loft.py`` turns
the tables in ``ea_omega_data`` into meshes; :func:`shell_modules` and :func:`fitting_modules` wrap them):

* ``ea_omega_bow.py``: the bulbed barrel, the bow block round the launch bay and its hall, the shields, the face's fittings;
* ``ea_omega_command.py``: the command block behind the shields, the yard and the masts;
* ``ea_omega_spine.py``: the fore and aft spines with their flank relief and the red pod grids;
* ``ea_omega_collars.py``: the two collars either side of the rotating section;
* ``ea_omega_hub.py`` and ``ea_omega_arms.py``: the rotating section's hub and its two arms (at rest up and down);
* ``ea_omega_housing.py``: the reactor housing;
* ``ea_omega_engines.py``: the four engines, the cowls between them, the stern and the tail;
* ``ea_omega_pods.py``: the beam pods on the shields;
* ``ea_omega_guns.py``: the gun houses' platforms and the gun house the pulse turrets wear.

The helpers above the Omega's own (the hull roles, :func:`around_hole`, :func:`retro_nozzle`...) are shared with the Nova.
"""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core import collision as col
from ..core.geometry import Mesh, tangent_basis
from ..styles import Style
from . import capital as cp
from . import capital_solids as cs
from . import ea_omega_loft as loft
from .capital_hull import HullRoles

LENGTH_M = 1714.3
SPINE_CUT = (29.25, 11.6)  # the octagon's shallow corner cut (across, up): the Nova's spine shares it
DECKED = HullRoles()
PLAIN = HullRoles(deck="hull", keel="hull")  # a part with no deck: its top and bottom wear the side's paint
DARK = HullRoles(side="hull_dark", deck="hull_dark", keel="hull_dark")
PANEL = HullRoles(side="hull_panel", deck="hull_panel", keel="hull_panel")


def _octagon(w: float, h: float, cut: tuple[float, float] = SPINE_CUT) -> list[tuple[float, float]]:
    cx, cy = cut
    return [(w, -h + cy), (w, h - cy), (w - cx, h), (-w + cx, h), (-w, h - cy), (-w, -h + cy), (-w + cx, -h), (w - cx, -h)]


def _ring(outline: list[tuple[float, float]], z: float) -> list[tuple[float, float, float]]:
    return [(x, y, z) for x, y in outline]


def _flip_y(m: cp.Module, name: str) -> cp.Module:
    """A part's mirror image below the axis, under a new name."""
    turned = m.transformed(np.diag([1.0, -1.0, 1.0]))
    return dataclasses.replace(turned, part=turned.part.renamed(name), shapes=tuple(q.renamed(f"{name}_{k}" if len(turned.shapes) > 1 else name) for k, q in enumerate(turned.shapes)))


def _put(section: str, m: cp.Module, side: str = cp.CENTRE) -> cp.Module:
    return m.in_section(section).on_side(side)


def _clip(outline: list[tuple[float, float]], keep) -> list[tuple[float, float]]:
    """The part of a convex outline where ``keep(p)`` is not negative (``keep`` linear in p)."""
    out: list[tuple[float, float]] = []
    for a, b in zip(outline, outline[1:] + outline[:1], strict=True):
        fa, fb = keep(a), keep(b)
        if fa >= 0.0:
            out.append(a)
        if (fa >= 0.0) != (fb >= 0.0):
            t = fa / (fa - fb)
            out.append((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])))
    return out


def around_hole(name: str, outline: list[tuple[float, float]], half_w: float, ys: tuple[float, float], z: tuple[float, float], s: Style,
                roles: HullRoles, section: str) -> list[cp.Module]:
    """A convex block from ``z[0]`` to ``z[1]`` with a rectangular hole through it (``half_w`` either side of the axis, from
    ``ys[0]`` to ``ys[1]``) for a bay's housing: the part above the hole, below it and the starboard part beside it (each
    only where the block reaches past the hole)."""
    y0, y1 = ys
    top = _clip(outline, lambda p: p[1] - y1)
    low = _clip(outline, lambda p: y0 - p[1])
    side = _clip(_clip(_clip(outline, lambda p: p[0] - half_w), lambda p: y1 - p[1]), lambda p: p[1] - y0)

    def area(pts: list[tuple[float, float]]) -> float:
        return 0.5 * abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1], strict=True))) if len(pts) > 2 else 0.0

    pieces = ((f"{name}_top", top, cp.CENTRE), (f"{name}_low", low, cp.CENTRE), (f"{name}_side_r", side, cp.RIGHT))
    return [_put(section, cs.prism(n, pts, *z, s, roles), side_of) for n, pts, side_of in pieces if area(pts) > 0.01]


def retro_nozzle(name: str, x: float, y: float, z: tuple[float, float], half: tuple[float, float], wall: float, s: Style, narrow: float = 0.0) -> cp.Module:
    """An oval retro thruster's nozzle (the reference's): a racetrack wall open at its mouth (``z[0]``), its opening
    ``narrow`` metres shorter at each end by the throat, and a dark throat plate closing it at ``z[1]``. ``half`` is the
    outline's half width and half height."""
    half_w, half_h = half

    def outline(r: float, inset: float = 0.0) -> list[tuple[float, float]]:
        arc = np.linspace(0.0, np.pi, 13)
        top, low = y + half_h - half_w - inset, y - half_h + half_w + inset  # the end arcs' centres
        return [(x + r * np.cos(a), top + r * np.sin(a)) for a in arc] + [(x - r * np.cos(a), low - r * np.sin(a)) for a in arc]

    def outside(r: float, inset: float = 0.0, k: int = 6) -> list[tuple[float, float]]:
        """The outline held in ``k`` straight edges per end arc, each touching it (the first and last run on along the sides):
        few enough corners for one collision hull (the drawn outline's 52 are not), at most ``r * (1 / cos(90 / k deg) - 1)``
        outside it."""
        top, low = y + half_h - half_w - inset, y - half_h + half_w + inset
        step = np.pi / k
        arc = [(r / np.cos(0.5 * step), (i + 0.5) * step) for i in range(k)]
        return [(x + d * np.cos(a), top + d * np.sin(a)) for d, a in arc] + [(x - d * np.cos(a), low - d * np.sin(a)) for d, a in arc]

    outer, mouth, throat = outline(half_w), outline(half_w - wall), outline(half_w - wall, narrow)
    n = len(outer)
    ring = [cs.convex(f"{name}_{k}", [(*p, zz) for zz in z for p in (outer[k], outer[(k + 1) % n])]
                      + [(*mouth[k], z[0]), (*mouth[(k + 1) % n], z[0]), (*throat[k], z[1]), (*throat[(k + 1) % n], z[1])], s, PANEL) for k in range(n)]
    plate = cs.prism(f"{name}_throat", throat, z[1] - 2.0, z[1], s, HullRoles(side="nozzle", deck="nozzle", keel="nozzle", cap="nozzle"),
                     skin=cp.SKIN_FITTING, collision_outline=outside(half_w - wall, narrow))
    return cs.compound(name, [*ring, plate])


def paired_hulls(m: cp.Module, group: int = 3) -> cp.Module:
    """``m`` (a ring of hull pieces with one closing part last, as :func:`retro_nozzle`) with each ``group`` neighbouring pieces
    joined in one hull: the ring in fewer shapes, its hole still open."""
    *ring, last = m.shapes
    joined = [col.hull(f"{m.name}_{k}", np.concatenate([q.points for q in ring[i:i + group]]), strict=False)  # a join, as a merge's
              for k, i in enumerate(range(0, len(ring), group))]
    return dataclasses.replace(m, shapes=(*joined, last.renamed(f"{m.name}_plate")))


# --- the Omega's own numbers --------------------------------------------------------------------------------------------
RENEGADE_RED = (0.78, 0.09, 0.07)
X_HEIGHT_M = 34.0
HULL_GRAY = (0.31, 0.335, 0.37)  # the shields' paint as their maps have it: the name's board and the letter wear it
MARK_HEIGHT_M = 36.0  # the name letter on the lower shield panel (the Agamemnon's plate is 36 m tall)
ROOF_TOP = 72.0  # the command block's roof deck
COMMAND_Z = (260.0, 372.0)  # the command block behind the shields (the spec's region)
FORE_SPINE_Z, AFT_SPINE_Z = (372.0, 540.0), (896.0, 1240.0)
MAGAZINE_END_Z = 1085.0  # the magazine (the aft spine's forward part) ends here
DRUM_Z = (546.0, 872.0)
DRUM_PIVOT = (0.0, 0.0, 709.0)
HOUSING_Z = (1240.0, 1425.0)
ENGINE_XY = (49.3, 45.2)  # the four engines' axes (the spec's)
ENGINE_MOUTH_Z = 1673.0  # the lip's aft face
# The forward thrusters' slots (the tank tables' holes): each one's middle, the way it faces, its width and height.
THRUSTER_MOUTHS = tuple(((side * 17.99, -93.9, 165.4), (0.0, 0.0, -1.0), 8.7, 53.7) for side in (1.0, -1.0))
# The one launch bay, facing the bow above the retro thrusters (the maintainer, 2026-11-21): the spec's 66 x 32 m octagonal
# mouth at z 191, the hall reaching back through the bow block with room for its 32 Starfuries (11 m across, 7 m tall).
BAY_MOUTH, BAY_DEPTH, BAY_WALL = (66.0, 32.0), 220.0, 2.0  # its back wall at z 413, the Agamemnon's
BAY_MOUTH_Z, BAY_Y = 191.0, 0.0
BAY_BACK_Z = BAY_MOUTH_Z + BAY_DEPTH + BAY_WALL
BAY_CORNER = 7.0  # the fillets in the hall's corners that make its mouth an octagon
STARFURIES = 32
CRAFT = "starfury_ally"  # the catalogue's pooled Starfury (data/capitals/loadouts.json, launches)
MIRRORS = {"": np.eye(3), "x": np.diag([-1.0, 1.0, 1.0]), "y": np.diag([1.0, -1.0, 1.0]), "xy": np.diag([-1.0, -1.0, 1.0])}


def section_at(p: np.ndarray) -> str:
    """The damage section a point of the fixed hull belongs to, by where it stands (the rotating section's are its own)."""
    x, y, z = (float(v) for v in p)
    if z < COMMAND_Z[0] - 39.0:
        return "bow"
    if z < COMMAND_Z[1]:
        return "fuel" if y < -64.0 else "bridge"
    if z < DRUM_Z[0]:
        return "spine_fore"
    if z < MAGAZINE_END_Z:  # the aft collar with it
        return "magazine"
    if z < AFT_SPINE_Z[1]:
        return "spine_aft"
    if z < HOUSING_Z[1] or abs(x) < 15.0:
        return "reactor"
    return "engine_r" if x > 0.0 else "engine_l"


def _unfolded(tris: np.ndarray, owner: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Each owner's faces (one fitting's) as one chart: its faces grouped by the way they look, each group laid flat beside the
    last (metres), so a box is one chart, not six (the atlas's chart count)."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    uv = np.zeros((len(tris), 3, 2))
    for o in np.unique(owner):
        faces = np.flatnonzero(owner == o)
        keys = np.round(n[faces], 3)
        u0 = 0.0
        for key in np.unique(keys, axis=0):
            group = faces[np.all(keys == key, axis=1)]
            e1, e2 = tangent_basis(key / (np.linalg.norm(key) + 1e-12))
            p = tris[group]
            flat = np.stack([p @ e1, p @ e2], axis=-1)
            flat -= flat.reshape(-1, 2).min(axis=0)
            flat[..., 0] += u0
            uv[group] = flat
            u0 = float(flat[..., 0].max()) + 0.5
    return owner.astype(np.int64), uv


def _mesh(tris: np.ndarray, roles: HullRoles, s: Style, special: dict[int, str] | None = None, tags: np.ndarray | None = None,
          charts: np.ndarray | None = None) -> Mesh:
    """A triangle soup as a flat-shaded mesh, each face in its role's paint by which way it looks (a tagged face in ``special``'s)."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    role = np.where(n[:, 1] > 0.7, roles.deck, np.where(n[:, 1] < -0.7, roles.keel, roles.side)).astype(object)
    if special and tags is not None:
        for tag, r in special.items():
            role[tags == tag] = r
    names = sorted(set(role))
    index = {r: k for k, r in enumerate(names)}
    # Corners shared between faces are one vertex, so neighbouring faces unwrap into one chart (the atlas's chart count).
    vertices, faces = np.unique(np.round(tris.reshape(-1, 3), 4), axis=0, return_inverse=True)
    chart, uv = _unfolded(tris, charts) if charts is not None else (None, None)
    return Mesh(vertices, faces.reshape(-1, 3), np.array([index[r] for r in role]), tuple(s.material(r) for r in names), chart, uv)


def mirrored(tris: np.ndarray, mirror: str) -> np.ndarray:
    """Triangles mirrored (or turned half round, ``xy``) with their faces kept outward."""
    out = tris @ MIRRORS[mirror]
    return out[:, ::-1] if mirror in ("x", "y") else out


def _solid(points: np.ndarray) -> bool:
    """Whether points span a volume (a flat collision group, a pinched end, stands for nothing)."""
    p = np.asarray(points, dtype=float)
    return len(p) >= 4 and np.linalg.matrix_rank(p[1:] - p[0], tol=1e-3) == 3


def shell_modules(region: str, s: Style, names: dict[str, list[tuple[str, str, str]]], roles: HullRoles = HullRoles(),
                  special: dict[int, str] | None = None, hole_elsewhere: tuple[str, ...] = (), hidden: dict[str, tuple[int, ...]] | None = None,
                  adopt: dict[str, tuple[tuple[str, int], ...]] | None = None, more: dict[str, tuple[np.ndarray, int]] | None = None,
                  hall: tuple[str, ...] = (), within: dict[str, tuple[np.ndarray, np.ndarray]] | None = None) -> list[cp.Module]:
    """A region's measured shells as modules. ``names`` gives, for each shell table, its copies: the module's name, the mirror
    that makes it (``""`` the table as measured, ``x``, ``y`` or ``xy``) and its section. A covered shell's collision is its
    measured hull groups, a greeble's none. A table in ``hole_elsewhere`` leaves out its hole's faces (another part lines it:
    the bow block's hole is the launch bay's hall); ``hidden`` names, per table, the kinds of face another part's face hides (an
    arm's end frame's back against the arm's end face); ``adopt`` gives a table faces of another's, by kind, so its collision covers
    them (the arm's end frames' recess floors, which lie on the arm's own end); ``more`` adds faces of one kind built elsewhere
    (the command block's front, a ring round the bow block); a table in ``hall`` has the launch bay's hall cut out of its
    collision (:func:`around_hall`); ``within`` names the hall's box for a table whose faces reach into it: those inside are left out."""
    out = []
    tables = {t["name"]: t for t in loft.region(region)["shells"]}
    for table_name, copies in names.items():
        table = tables[table_name]
        tris, tags = loft.shell_parts(table)
        drop = (loft.HOLE, loft.HOLE_END) if table_name in hole_elsewhere else ()
        drop += (hidden or {}).get(table_name, ())
        if drop:
            keep = ~np.isin(tags, drop)
            tris, tags = tris[keep], tags[keep]
        if table_name in (within or {}):
            lo, hi = within[table_name]
            inside = np.all((tris >= lo) & (tris <= hi), axis=2)
            # A face that only reaches into the box ends in its side wall.
            wall = np.sign(tris[..., 0]) * (hi[0] + 0.5 * BAY_WALL)
            tris[..., 0] = np.where(inside & ~inside.all(axis=1)[:, None], wall, tris[..., 0])
            tris, tags = tris[~inside.all(axis=1)], tags[~inside.all(axis=1)]
        for other, kind in (adopt or {}).get(table_name, ()):
            theirs, their_tags = loft.shell_parts(tables[other])
            tris, tags = np.concatenate([tris, theirs[their_tags == kind]]), np.concatenate([tags, their_tags[their_tags == kind]])
        if table_name in (more or {}):
            extra, kind = more[table_name]
            tris, tags = np.concatenate([tris, extra]), np.concatenate([tags, np.full(len(extra), kind, dtype=tags.dtype)])
        groups = loft.hull_groups(table) if table.get("covered", True) else []
        if table_name in hall:
            groups = around_hall(groups)
        for name, mirror, section in copies:
            mesh = _mesh(mirrored(tris, mirror), roles, s, special, tags)
            if not groups:
                part = cp.Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
                out.append(cp.Module(part, (), (), None, cp.LONE, 1.0, section, cp.SKIN_FITTING, False))
                continue
            # Each group's hull approximates the loft's mesh, so it is not strict (DECIDE_DIGITS keeps the pick the same on every
            # machine and the coverage check measures it).
            shapes = [col.hull(f"{name}_{k}", g @ MIRRORS[mirror], strict=False) for k, g in enumerate(groups) if _solid(g)]
            out.append(cp.module(name, mesh, shapes).in_section(section).on_side(cp.LONE))
    return out


def fitting_modules(region: str, s: Style, prefix: str, section_of=section_at, roles: HullRoles = PANEL, special=None) -> list[cp.Module]:
    """A region's measured fittings (the spec's MODEL pieces: boxes, and the shaped ones lofted in their own frame) as greebles,
    one module a section (:func:`fitting_list`)."""
    return fitting_list(prefix, loft.region(region)["pieces"], s, section_of, roles, special, shaped_fittings(region))


def shaped_fittings(region: str) -> list[dict]:
    """A region's fittings measured in their own shape rather than as boxes: the shaped pieces (``piece_<id>``: frames, rings,
    open blocks) and the box-like ones trimmed to their panels or outline (``trim_<id>``)."""
    return [t for t in loft.region(region)["shells"] if t["name"].startswith(("piece_", "trim_")) and not t.get("covered", False)]


def bay_clear(lo: np.ndarray, hi: np.ndarray) -> bool:
    """A fitting standing in the launch bay's hall or its way out is left out (the bay stays open for its 32 Starfuries)."""
    w, h = 0.5 * BAY_MOUTH[0] + BAY_WALL, 0.5 * BAY_MOUTH[1] + BAY_WALL
    box_lo, box_hi = np.array([-w, BAY_Y - h, -1.0]), np.array([w, BAY_Y + h, BAY_BACK_Z])
    return not bool(np.all(lo < box_hi - 0.5) and np.all(hi > box_lo + 0.5))


def _cut(points: np.ndarray, axis: int, at: float, above: bool) -> np.ndarray:
    """A convex hull's corners cut by the plane ``axis = at``, keeping the side above or below it (empty if nothing is left)."""
    if len(points) < 4:
        return points[:0]
    p = col.convex_points(points, len(points))[0]
    s = (p[:, axis] - at) * (1.0 if above else -1.0)
    i, j = np.triu_indices(len(p), 1)
    cross = (s[i] < 0.0) != (s[j] < 0.0)
    i, j = i[cross], j[cross]
    out = np.concatenate([p[s >= 0.0], p[i] + (s[i] / (s[i] - s[j]))[:, None] * (p[j] - p[i])])
    return out if len(out) >= 4 and float(np.ptp(out, 0).min()) >= 0.05 else out[:0]


def around_hall(groups: list[np.ndarray]) -> list[np.ndarray]:
    """Collision groups with the launch bay's hall cut out, so shots fly down the open hall to its back wall: a group reaching
    into the hall's box becomes its parts above, below and beside it (and behind the back wall); parts inside another are dropped."""
    w, h = 0.5 * BAY_MOUTH[0] + BAY_WALL, BAY_Y + 0.5 * BAY_MOUTH[1] + BAY_WALL
    lo_y = BAY_Y - 0.5 * BAY_MOUTH[1] - BAY_WALL
    parts = []
    for g in (np.asarray(g, dtype=float) for g in groups):
        lo, hi = g.min(0), g.max(0)
        if hi[0] <= -w or lo[0] >= w or hi[1] <= lo_y or lo[1] >= h or lo[2] >= BAY_BACK_Z:
            parts.append(g)
            continue
        fore = g
        if hi[2] > BAY_BACK_Z:
            parts.append(_cut(g, 2, BAY_BACK_Z, True))
            fore = _cut(g, 2, BAY_BACK_Z, False)
        level = _cut(_cut(fore, 1, h, False), 1, lo_y, True)
        parts += [_cut(fore, 1, h, True), _cut(fore, 1, lo_y, False), _cut(level, 0, w, True), _cut(level, 0, -w, False)]
    parts = [q for q in parts if len(q) >= 4 and _solid(q)]
    hulls = [col.hull("cut", q, strict=False) for q in parts]  # pieces of an approximating hull: not strict either
    keep: list[int] = []
    for i in range(len(parts)):
        others = [j for j in range(len(parts)) if j != i and (j > i or j in keep)]
        if not any(float(hulls[j].distance(hulls[i].points).max()) < 1e-3 for j in others):
            keep.append(i)
    return [parts[i] for i in keep]


def fitting_list(prefix: str, pieces: list, s: Style, section_of=section_at, roles: HullRoles = PANEL, special=None,
                 shaped: list | None = None) -> list[cp.Module]:
    """Fittings (``[x0, y0, z0, x1, y1, z1, round]`` each, and ``shaped`` loft tables or triangles) as greebles, one module a section named
    ``<prefix>_<section>``: drawn and painted as the rest, shots pass through them; none stands in the launch bay's hall.
    ``special(lo, hi)`` may name a paint role for one (the red pods)."""
    by: dict[str, list[np.ndarray]] = {}
    paint: dict[str, list[str]] = {}
    items = [(np.asarray(p[0:3], dtype=float), np.asarray(p[3:6], dtype=float), loft.piece_triangles(p[0:3], p[3:6], int(p[6]))) for p in pieces]
    for t in shaped or []:
        tris = t if isinstance(t, np.ndarray) else loft.shell_triangles(t)
        items.append((tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0), tris))
    for lo, hi, tris in items:
        if not bay_clear(lo, hi):
            continue
        section = section_of(0.5 * (lo + hi))
        by.setdefault(section, []).append(tris)
        paint.setdefault(section, []).append(special(lo, hi) if special else "")
    out = []
    for section, parts in by.items():
        tris = np.concatenate(parts)
        tags = np.concatenate([np.full(len(t), k) for k, t in enumerate(parts)])
        mesh = _mesh(tris, roles, s, {k: r for k, r in enumerate(paint[section]) if r}, tags, charts=tags)
        name = f"{prefix}_{section}"
        part = cp.Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
        out.append(cp.Module(part, (), (), None, cp.LONE, 1.0, section, cp.SKIN_FITTING, False))
    return out


__all__ = ["AFT_SPINE_Z", "BAY_BACK_Z", "BAY_CORNER", "BAY_DEPTH", "BAY_MOUTH", "BAY_MOUTH_Z", "BAY_WALL", "BAY_Y", "COMMAND_Z", "CRAFT", "DARK",
           "DECKED", "DRUM_PIVOT", "DRUM_Z", "ENGINE_MOUTH_Z", "ENGINE_XY", "FORE_SPINE_Z", "HOUSING_Z", "LENGTH_M", "MAGAZINE_END_Z",
           "HULL_GRAY", "MARK_HEIGHT_M", "MIRRORS", "PANEL", "PLAIN", "RENEGADE_RED", "ROOF_TOP", "STARFURIES", "X_HEIGHT_M", "around_hole",
           "around_hall", "bay_clear", "fitting_list", "fitting_modules", "mirrored", "paired_hulls", "retro_nozzle", "section_at", "shaped_fittings", "shell_modules"]
