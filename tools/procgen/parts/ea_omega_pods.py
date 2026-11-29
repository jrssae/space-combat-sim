"""The Omega's beam pods (M10-T68, the spec's ``beam_pods`` region): one pod on each shield (|x| 66 to 97, z 180 to 250), the port
pod the starboard one turned half round the spine, not mirrored (the Agamemnon's). Their emitter rings carry the fore beams and
the bow's interceptors (``assets/ea_omega.py``). Frame and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

from ..styles import Style
from . import capital as cp
from . import ea_omega as om

REGION = "beam_pods"


def modules(s: Style) -> list[cp.Module]:
    """Both pods' fittings, in the bow section."""
    return om.fitting_modules(REGION, s, "beam_pods", section_of=lambda _: "bow", roles=om.DARK)


__all__ = ["modules"]
