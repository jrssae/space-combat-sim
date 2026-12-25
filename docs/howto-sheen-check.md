# The sheen check

A required step of both ship recipes (`docs/howto-faction-fighter.md`, step 5; `docs/howto-capital-ship.md`, section 6), and of any
repaint. **No look sheet goes to the maintainer without it.** Why: the Explorer's shape and paint matched its show frame, but
nobody compared its shine: the show has blotchy bare metal with hard white highlights, ours was flat matte paint. Two more
ships' reports noted "lacks the show's sheen" and left it so. **A miss is fixed, not noted.**

## 1. Read the show

Look at every still and clip of this ship (`references/show/`, `references/ship references/<id>/`) and write one line for each part
that differs (hull plates, accent paint, bare metal, canopy, engine housings):

- **Kind:** matte, satin, gloss, bare metal, or a color that shifts with the angle.
- **Highlight:** how bright, how broad, hard or soft edges, even or broken up by plates, blotches or cells; its color.
- **Shade:** how dark the sides away from the light go.
- **Evidence:** the files, and how sure. A highlight that moves in a clip is proof. One that stays put as the ship turns is a lamp or
  paint. A blast, an engine or a fan's render is weak evidence.

No usable still of this ship: ask the maintainer for one before choosing. If there is none, say so on the sheet and propose a finish
from the same faction's ships, labeled as a guess. Never write "no sheen" because nothing was found to compare.

## 2. Photograph ours the same way

In the real renderer with `scripts/model_sheet.sh`, texture detail high, engines off (`+noglow`):

- **Beside each still:** the still's angle (view `turn:<yaw>:<pitch>`) and its light (`sun:<right>:<up>`, degrees seen from the
  ship; `sun:0:0` is behind the camera). Fit the sun by where the still's highlight and shade lie.
- **Turned:** the same view 15 degrees further each way, with the sun fixed. A sheen moves over the hull; painted light does not.
- **Against the light:** a low sun from ahead (`sun:150:10`). White flares or bloom that no still shows are a miss too.
- **Every part of step 1 in a close-up** large enough to judge its highlight.

## 3. Compare and fix

| Part | The show | Ours | Verdict |
|---|---|---|---|
| (one row a part) | kind, highlight, shade | the same three | match, too dull, too shiny, wrong size, wrong color |

Every row that is not "match" is fixed and photographed again before the sheet goes out. What sets the shine:

- **Roughness and metal** per paint, in the style's materials: rougher spreads and dims the highlight, metal colors it.
- **Variation** in the roughness map: plates or blotches with a finish of their own break one round glint up as the show does.
- **Clear coat:** the share of `settings.hull_sheen` the skin takes (`coat`, `docs/assets-capital/shared.md`, "Sheen layer").
- **The sheen layer** (same section) for cells inside the highlight, liquid gloss, or a color that shifts with the angle.
- Never paint a highlight into the color map, and never darken approved paint to make a highlight stand out.

Three rounds without a match: show the maintainer the best two strengths side by side and say what is still off.

## 4. Hand it over

- **A page of the look sheet called "sheen":** each still beside ours at the same angle and light, the two turned views, the table.
- **A "Sheen" section in the report**, with the table and the numbers used (roughness, metal, coat, layer).
- **The reviewer** makes the table again from the pictures alone, before reading the builder's.
- **The maintainer's OK on the sheen** is recorded with the look's OK. A yes to shape and paint is not a yes to the sheen.
