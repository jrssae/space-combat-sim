# Milestone 10: handoff of the reference Babylon 5 work (2026-12-16)

Milestone index: [m10-factions-and-capital-ships.md](../m10-factions-and-capital-ships.md). For the session that takes over
the main thread's work. Paused by the maintainer to save tokens; no agent, build or CI wait is running. `m10` at `d92de51b`
plus this handoff; CI green on `d92de51b`. Each task's own state is in its page's **Handoff** line.

## Waiting on the maintainer (ask first)

1. [T140](T140.md) (docking and bays on the reference station): their look at the docking doors v4 (`reports/M10-T140/docking_doors.jpg`).
2. [T142](T142.md) (floods and lamps on it): their look at the docking face's recess lights (`reports/M10-T142/sheet_5_close.jpg`).
3. [T145](T145.md) (agent waits that cannot hang) and [T147](T147.md) (one GPU lock per card): OK to mark done.

## Then, in order

1. T140's Cobra launch mechanism: render the old arm, an annotated spec sheet for the maintainer's OK, then a fresh agent
   builds it (the page's "Next"). Its first two attempts failed because briefs paraphrased the maintainer and pointed at the
   old model's clamp notes: quote the maintainer's words, attach the stills, check the sheet against the spec before showing.
2. [T146](T146.md) (cargo bay doors), then T143 (colors from the T24 references), T141 (the reference station becomes the
   default, the old stations removed), T144 (far meshes and video memory: confirm its scope with the maintainer first).

## How the work has been run

- At most two agents at once; a resumed thread counts as one. Fresh agents for each new phase (approved). Agents push to `m10`
  after tests pass, but do not wait on CI themselves (leftover waits woke them as extra agents): the main thread checks CI
  with `scripts/ci_wait.sh <commit>` (CI takes 1.75 to 2.75 h; a macOS job with no runner needs `gh run rerun --failed`).
- Commits from the shared checkout go through a private index built right before the commit (`docs/agent-workflow.md`).
- Building the reference station's asset takes about 31 min on oscar; give it no short timeout.
- `reports/` and `references/` are gitignored: the sheets and stills named here exist on oscar only.
