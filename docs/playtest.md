# Play-testing (setup, controls and the checklists of milestones not yet accepted)

Everything an agent can check runs in CI. What's left needs a person: a Linux desktop with a Vulkan GPU, a
gamepad and a keyboard. This page covers setup, the controls and the checklists of milestones not yet accepted. The checklists of accepted
milestones (M1 to M9: acceptance lists, console additions, per-milestone how-tos) are in
[history/playtest-accepted.md](history/playtest-accepted.md).

## Setup (once)

Requirements: Linux x86_64, a Vulkan GPU driver, `git`, `git-lfs`, `curl`, `unzip`, `python3` with `numpy` and `pillow`. (Windows: play the release zip,
"M9 acceptance checklist" below; a Windows checkout runs the same scripts under Git Bash, `docs/agent-workflow.md`, "Windows".)

```
git lfs install                         # once per machine, before cloning or pulling (the Babylon 5 source model)
git clone https://github.com/jrssae/space-combat-sim.git
cd space-combat-sim
git checkout m1-first-flight            # until it is merged into main
scripts/setup_godot.sh                  # Godot 4.8 into .tools/godot/ (SHA-256 checked)
scripts/gen_assets.sh                   # generates the Starfury, nav buoys and sky (a few seconds)
.tools/godot/godot --path . --import    # first import of the generated assets (~10 s)
```

Re-run `scripts/gen_assets.sh` after pulling changes to `tools/procgen`.
Run `scripts/build_native.sh` after a pull, then `.tools/godot/godot --headless --path . --import` once so Godot registers the library: it rebuilds the native library when `native/` changed. The game needs the library and refuses to start without it, or with one not built from the sources in `native/` ("The native library ... is out of date"): run the script and start again; the build needs rustup, and without cargo the script says so and exits 1.

## Run

The game opens in the **combat sandbox**: wave 1's countdown starts at once (TARGET PRACTICE, then PATROL, then STRIKE and the loop).
For the old free-flight scene with only the nav buoys use `scenario free_flight` in the console (or `set settings.scenario free_flight`, then `save`).

```
.tools/godot/godot --path .             # play
.tools/godot/godot --path . -e          # open the editor instead
```

Plug the pad in before launching if you can. Hot-plug also works; trigger calibration then takes about half a
second.

## Gamepad not detected

The game says which pads it sees: a line at the top of the screen when one connects or disconnects, a notice at the bottom
left of the front end while none is connected, `joypads` in the console (each pad's name, GUID and whether its button mapping
is known, then the last connect and disconnect events) and `Joypads:` lines in the terminal at launch and on every hotplug.
The keyboard and mouse always work.

**A wireless pad with a USB receiver** (found on the maintainer's GameSir Nova Lite, M8-T22, D88): the receiver alone is not a
pad. While the pad is switched off the receiver is a bare `3537:2106 Zikway HID zk` device with no joystick, so no program can
see a pad, Steam included.

1. Press Home on the pad and wait for its light to go solid. The receiver then drops off USB and comes back as a pad. On this
   machine that took 6 to 40 s (it first tries an Xbox 360 identity the kernel cannot read, then settles as
   `3537:1040 2.4G XBOX 360 For Windows`).
2. Check: `lsusb | grep 3537` shows `3537:1040`, and `ls /dev/input/by-id/ | grep joystick` lists it. The game shows
   `Gamepad connected: Generic X-Box pad`; no restart is needed.
3. Still `3537:2106` after a minute, or `journalctl -k | tail` keeps repeating `can't read configurations, error -110`: pull
   the receiver, plug it back in and press Home again.
4. The pad switches itself off after 10 minutes without input (flying on the keyboard, reading, waiting for a run), and the
   game says `Gamepad disconnected`. Press Home and wait again.

**Controller layout (M10-T63).** The first row of Settings, Controls, Controller mapping is the controller layout: Auto (guessed from the pad's
name and GUID, shown as `Auto (detected: Nintendo Switch)`) or Xbox 360, Xbox One/Series, Nintendo Switch, PlayStation,
Generic; `joypads` prints the layout in force. Every default binding is by position (bottom face button fires, right toggles
assist, left auto-tracks, top camera), and every button name on screen is the printed one for the layout. (H) With the Nova
Lite in Switch mode: fly with Auto, the bottom button must fire and the screen must call it `B`; the right one toggles assist
(`A`). If it is reversed, pick Xbox 360 in that row and tell the maintainer. Also check Xbox 360 mode shows `A`/`LB`, and
that menus confirm on the bottom button.

**Any pad.** `joypads` shows `mapping unknown`: Godot has no button layout for it, so buttons may be swapped; put the pad in
its XInput (Xbox) mode. Nothing listed at all: check `ls /dev/input/js*`; with no `js` node the kernel has no pad, and the
fault is the pad, its mode, its cable or its receiver, not the game.

**Not needed here:** a udev rule (the idle receiver carries no pad data, so access to it gives nothing), and launching through
Steam (Steam sees the pad only when the kernel does).

## Controls

```
RT / LT       right / left main pods (analog)        RB / LB     right / left retros
Right stick   up/down: pitch (stick back = nose up)   Left stick  strafe left/right, up/down;
              with a radial menu open (target menu, comms menu) it points at the entries instead (M7-T37)
              left/right: yaw;  the four diagonals: roll toward the side you lean (up-right or down-right = roll right)
D-pad Up      flight assist on/off                   D-pad Down  fire mode
D-pad Left    running lights on/off (key 5; the HUD says LIGHTS ON or OFF, and your wingmen follow)     D-pad Right  comms menu (M5)
B             tap: nearest enemy (again: the 2nd nearest)   hold (about 0.35 s): the target menu (see "Target menu", M5)
X (toggle)    auto-track on/off: the nose swings onto the lead reticle of the selected target and follows it as it moves
              (with none selected it takes the nearest hostile; it switches itself off when none is left); your speed and
              direction are untouched, so you can keep thrusting and strafing while you aim. AUTO-TRACK shows on the HUD
X (hold 2 s)  within 2 km of a target that offers an action (the jumpgate, a Babylon 5 bay; the HUD reads HOLD X: ..., or
              the key when you fly with keyboard and mouse): a bar fills across the top and the action runs (M7-T27); a tap is still auto-track. Farther out
              the HUD only says how close to come (JUMPGATE: 3.4 km — CLOSE TO 2.0 km TO JUMP) and the hold does nothing
R3            brake (hold): all stop; with a target selected the nose also swings onto it
L3 (hold)     free look: the right stick turns the view instead of flying (cockpit: your head turns; chase: the camera
              pans around the ship), faster the further you push it; centre the stick and the view stays where it is.
              Let go of L3 and the view returns to the nose. The ship ignores the stick meanwhile.
A             fire                                   Y  cockpit / chase camera
Back          respawn                                Start  pause
```

Keyboard and mouse (the left-hand layout of M10-T104: the left hand flies, the right hand stays on the mouse, which flies pitch
and yaw):

```
W / S         thrust forward / back (both mains / both retros)   A / D   strafe left / right
Space / Ctrl  ascend / descend (strafe up / down)                X       brake to a full stop (hold)
Q / E         roll left / right while pitching up                Z / C   roll left / right while pitching down
Tab           auto-track (toggle), as pad X                      R       flight assist on/off
T             tap: nearest enemy, hold: the target menu (as pad B and Mouse 2)
F             comms menu (F again closes it)                     G       cockpit / chase camera
V             fire mode                                          5       running lights on/off (as D-pad Left)
Mouse         pitch and yaw: how fast you move it is how fast you turn (stop the mouse and the turn stops)
Alt (hold)    frees the mouse: the cursor appears, the ship ignores it and clicks do not fire; Alt + drag moves the window
Mouse 1       fire (the only fire key: Space ascends)            Mouse 2     tap: nearest enemy, hold: the target menu
Wheel         up / down: the camera a place in / out             Middle button (hold)  free look, as L3
Mouse 4       auto-track (toggle)                                Mouse 5     fire mode (the side buttons, if your mouse has them)
Tab or Mouse 4 held 2 s   the pad's X hold (M7-T27): acts on the targeted gate or bay, the bar across the top; a tap toggles auto-track
Arrows / Enter / Backspace  point, pick and back in the target and comms menus (the mouse points and clicks too)
N or Print    screenshot (saved to user://screenshots/, path printed)
Backspace     respawn                                 Esc         pause (also frees the mouse)       F3  debug overlay
```

No flight key sits right of G and B: pitch and yaw are the mouse (or the pad). Q/E and Z/C bank: full roll with half as much pitch
(`InputAdapter.BANK_PITCH`), so the nose climbs or dives through the roll; Q and E together climb without rolling. The single-pod
keys are gone. Previous target and "nearest the nose" have no keys of their own since M5 (`bind target_prev key:J` and
`bind target_ahead key:H` give them keys). The wheel's places are the cockpit, then the chase camera nearer, normal and farther;
the one picked is kept for the next flight. F opens the comms menu, and keys 1-4 are the wing orders and 5 the running lights. Caps Lock, Shift and B
are free. Your own saved control profiles keep the keys they had (a new banked-roll key is left off where your profile already uses
it); `controls use default` in the console loads the new layout, `controls use m1_classic` the old keyboard.

In a carrier you fly, keys 1-4 and 6 order all its wings that are out: attack, form up, at will, defend the ship, recall; F, WINGS
launches them and orders one.

Wing orders (keys 1-4, or `wing order <attack|form|engage|cover>`): **1** attack my target (your selected hostile only),
**2** form on me (they keep their slots and shoot from them at a hostile in reach ahead: M8-T19), **3** engage at will (anything
they see, no leash), **4** cover me, the default:
they hold formation and engage only hostiles within 2 km of you, and a wingman more than 3 km from you breaks off and rejoins.
**7** form up, hold fire (`wing order form_hold`) and **8** hold position, hold fire (`wing order hold`: they stop where they are
and you go on alone) are M8-T19's; any other order lifts them. The acknowledgement line stays on screen 3.5 s.

The ` key opens the debug console; it frees the mouse while open. Hunting a hull "jump" under thrust: `throttle 1` holds both main
pods, then try `set settings.physics_jitter_fix 0` (no frame-time smoothing) while it happens and note whether it stops. `window max` / `window normal` / `window 1800 900` resize the window from the console. Mouse feel: Settings, Controls, Mouse sensitivity,
or `set settings.mouse_sensitivity 1.5` (higher = more sensitive, for the ship and the free look); `set settings.mouse_look_ratio 0.5`
halves the free look alone. Sizes: `set settings.debug_text_size 22` (overlay text) and `set settings.chase_bolt_scale 3` (how much larger bolts
are drawn in the chase view) and `set settings.hud_chase_opacity 0.7` (how solid the corner gauges are in the chase view; in the cockpit view the
radar, speed and bars are on the console's screens) and `set settings.cockpit_light_energy 1.0` (the cabin lamp that lights the grey cockpit a dark red, 1.0 by default since M4-T30b; takes effect on the next spawn). Hull lighting: `set settings.ambient_level 0.3` (how much light the dark side of a hull gets) changes it live. Add `save` to keep a setting.

GPU memory (M8-T20): the debug overlay (F3, or `overlay on`) has a line like `VRAM  4.08 / 15.98 GB (26 %)   GAME 0.81 GB`: what the
whole card holds (every program, the desktop too) out of its size, as the driver reports it, then the game's own share. It
updates about twice a second. Where the driver gives no total (not an AMD card on Linux, and every card on Windows) it reads `VRAM  GAME 0.81 GB   total
unknown`. The same numbers: `state render` (`vram_used_gb`, `vram_total_gb`, `vram_pct`; -1 when unknown).

Changed after the first play test: yaw and roll swapped (the right stick used to yaw and the D-pad to roll), and
target-ahead moved to a D-pad Up hold because the pad had no stick clicks. Changed after the M2 play test: X is auto-track and
R3 is the brake; L3 is free look (the debug overlay is F3 only); the keyboard moved to the layout above and the mouse flies.
Changed in M3: keyboard layout B, every flight key under the left hand (the M2.1 layout had pitch, yaw, strafe and targets on
the right side, under the hand that holds the mouse). Changed after the M3 play test: the right stick flies all three axes (pitch
up/down, yaw left/right, roll on the diagonals), B selects targets (hold for the previous one), D-pad Up is flight assist and
D-pad Left/Right were free; free look holds its view until L3 is released. A control profile you saved with the old default pad
layout is moved onto the new one when it loads (your keys and mouse buttons stay; the console says so; `controls save <name>`
keeps it). Tune the hold with `set settings.target_hold_s 0.5`. Running lights on D-pad Left and key 5 came later (M3-T27): a saved profile gets them when
it loads, and one that already uses D-pad Left keeps it, with the lights on key 5 alone.

Nav buoys can be shot: six hits (60 hull) and one blows up with an explosion and shards. A destroyed buoy is gone until you
respawn (Back / Backspace, or dying), which restores them all. Any ship's bolts hurt them.

Flight notes:
- Newtonian: letting go of the triggers does not slow you down. Use the retros or hold R3 (keyboard X) to brake.
- R3 (keyboard X) is an all stop in both assist modes: it kills drift and any spin, and ignores the sticks and triggers
  while held. With a target selected it also turns the nose onto the target (about 2.6 s from 90° off) and holds it
  there; release it to fly again.
- Pad X (keyboard Tab) auto-tracks: only the nose is taken over (pitch and yaw; roll stays yours), the thrust and the drift are not.
- Speed: thrust fades as you go faster (the ship gets heavier, like relativity without the rest), so 9 999 m/s is the most you
  can reach and the last thousand take a long time. With assist on the flight computer stops adding speed at 5 000 m/s,
  the "maximum safe speed"; switch assist off (pad D-pad Up, keyboard T) to go beyond it. Bolts leave at 1 000 m/s relative to your ship, so fired
  forward at 5 000 m/s they fly at 6 000 m/s, fired backward at 4 000 m/s.
- Assist on (default): uneven triggers turn the ship smoothly (overlay `POD YAW`). Assist off: raw physics,
  so uneven pods tank-steer and spins persist (until you hold R3).

## Debug console cheat sheet

```
help                       all commands          state                 all providers
state ship                 every ship value      watch ship.speed      live value under the FPS counter
fps                        FPS counter           god                   no damage (M2+), session only
set settings.invert_y on   change a setting      save                  persist settings to disk
timescale 0.25             slow motion           respawn / pause       same as Back / Start
camera cockpit             set camera            set weapons.mode linked
set settings.fuel_unlimited off   finite fuel    set ship.fuel_kg 0 / refuel   empty / refill the tank
set weapons.charge 0       empty the capacitor   get ship.fuel_fraction / weapons.charge   the HUD gauges
state render               renderer and frame    set targeting.selected "NAV BRAVO"
spawn raider ai 1500       an attacking raider 1.5 km ahead (idle|ai; despawn all removes)
spawn raider 40 35 20      an idle raider 40 m ahead, nose to you, yaw 35 / pitch 20
kill target                destroy the selected raider (kill all / kill player too; god on does not stop it)
damage 50 / heal           hit or restore your hull (god on blocks the damage); `damage 50 player 90` hits it from the right
running_lights off         your lights, and your wing's (on|off, alone it toggles)
spawn raider ai 3000 lights=off   a raider that comes dark and lights up with its first shot (lights=on|off on any spawn)
```

### Control profiles

Alternate layouts live in saved profiles you switch from the console or from either mapping page of Settings, Controls, which saves
every change at once as `my_controls`. Two are built in and read-only: `default` ("Standard" in the menus, the layout above) and
`m1_classic` ("Classic", the original M1 pad layout: right stick X
yaws, D-pad Left/Right rolls, D-pad Up targets, B toggles assist; keyboard and mouse as in `default`).

```
controls list                 the profiles; * marks the one in use
controls use m1_classic       switch now (session only); `save` then keeps the choice for the next start
bind fire pad:button:7        add a binding to an action (L3 fires); unbind fire pad:button:0 removes one
controls show fire            the action's bindings; `controls show` lists every action
controls save mine            write your current bindings to user://controls/mine.cfg and select it
controls use default          back to the default layout (drops unsaved bind/unbind changes)
controls delete mine          remove a saved profile (not the one in use)
```

Bindings are `pad:button:<0-14>`, `pad:axis:<0-5>+` or `-` (`pad:axis:2+` is right stick X to the right; the
triggers only have `+`), `key:<name>` (`key:K`, `key:Space`, `key:F3`: a physical key, no modifiers) or
`mouse:<1|2|3|8|9>`. `bind` adds a binding. To move a pad button, bind the new one first and then `unbind` the old one,
because every action keeps at least one pad binding. Anything that breaks the rules (a missing action, a pad
button above 14 or the Guide button, the ` console key) is refused with the reason and changes nothing. `bind` and
`unbind` last until you quit unless you `controls save <name>`. Profiles are plain text (one list of bindings per
action), so `user://controls/<name>.cfg` can also be edited by hand; a broken file is reported by `controls use`,
and a start-up with a broken or missing selected profile falls back to `default` with a warning.

To keep a custom layout across restarts: `controls save mine`, then `save` (the console's, which persists
`settings.control_profile`). `m1_classic` changes only the bindings: its stick yaws in proportion and rolls on its
diagonals, as the default's does, and its D-pad rolls at full rate on top.

## Play-testing the raider strike carrier (M12-T19, now M10-T19: the early delivery, merged into M8 by M8-T07)

Flown in M8's play-test; M10-T19 stays open until the maintainer has flown it.

The first real capital ship: 112 m, no weapons, eighteen cradles for Delta-Vs, its own jump points. Built ahead of the rest of
M10 (`docs/architecture.md` §19.18, `docs/assets-capital.md`). Its look sheet is
`references/screenshots/M12-T19 raider strike carrier/look_sheet.png`. Console: `carrier`, `transit docked`, `state carriers`
(all in `info.md`). Free flight's raids now come behind it with their fighters docked (`data/encounters/free_flight.json`).

- [x] **The hull (H):** `sheet raider_strike_carrier 50 lit - three_quarter` (also `top`, `side`, `front`; 500 and 5000 m): the
      show green surface, the lit slats pale but not blown out, the decks readable under a square-on sun, a Delta-V docked on
      the top outer cradle reaching out to the clamp pins. Try `set settings.texture_detail low`.
- [x] **Docked arrival and launch (H):** `transit docked follow`: the carrier comes out of its own point with six Delta-Vs on
      its cradles, and once clear of the mouth pushes them off one after another. Say if the launch reads well (2 s, 30 m).
- [x] **Beside arrival:** `transit carrier point follow`: two fighters come out of its point beside it, as before.
- [x] **Fly up to it (H):** fly round and through the rings and up to a cradle: the rings' openings are open, the arms and pads
      stop you, nothing invisible does. Shoot it: bolts land on the hull (a ring is hit as its sectors' boxes).
- [x] **Recall and jump out (H):** with a carrier standing off (`state carriers.state` says `standoff`), `carrier recall`: its
      fighters fly back, are drawn in onto free cradles, and it opens a point ahead of its bow and leaves with them. Say if the
      last 60 m (the cradle drawing the fighter in over 4 s) looks right or too much like a tractor beam.
- [x] **Hurt, it runs (M8-T08):** `carrier hurt`: at half its hull it calls its fighters home and flees. `carrier status`
      shows its drive (`recharging N s` for 240 s after its jump in) and what it does: with the drive ready it waits for its
      fighters and jumps; while it recharges it runs for the jumpgate at 60 m/s (in free flight the gate is 50 km off, so
      the drive is ready first), or with no gate away from you. `carrier charge` readies the drive at once. A fighter not
      aboard 90 s after it began to flee is left behind and fights on.
- [x] **Its fighters go home (H, M8-T08):** shoot a raid down to three: the rest fly back and dock, and the carrier flees
      once they are aboard. Shoot one raider to under a fifth of its hull: it goes home alone. Say if 3 left, 20 % hull, 50 %
      carrier damage, the 90 s limit, the 240 s recharge and the 60 m/s run feel right (`data/capitals/capitals.json`).
- The escort with the carriers moved to the M8 acceptance checklist ("The civilian escort in Gamma Leporis").
- [ ] **Far from you it still launches them all (H, 2026-11-20):** `encounters force raid` with the raid 10 km or more away
      (or fly off first): every docked raider is launched and stays out; before, the low-attention tier parked the launched
      ones and the carrier took them for lost. `state carriers.launched` matches `carriers.fighters`.
- [ ] **Cornered, it scrambles (H, 2026-11-20):** shoot a carrier in the four minutes after its jump in (`carrier status`
      says `drive recharging`): every docked raider leaves its cradle at once, and none is called home while you keep
      hitting it (15 s without a hit ends that). With `carrier charge` first it launches them in turn as before.
- [ ] **It keeps clear and never sits still (H, 2026-11-20):** a carrier standing off weaves slowly (12 m/s, a turn in about
      90 s), stays 2 km outside the reach of Babylon 5's guns (about 10 km from the station's centre) and 4 km from any group
      of two or more Starfuries, and runs from whoever hits it at 60 m/s with its stern to them. Say if the weave reads as
      evasive or as drifting, and if the distances are right (`data/capitals/capitals.json`).
- [ ] **Its run for the gate goes round the guns (H, 2026-11-20):** with the station between a fleeing carrier and the
      gate, it flies round the grid's reach instead of through it; with no safe way it goes all the same.
- [x] **It hangs back:** fly at a carrier that is standing off: inside 2.5 km it turns its stern to you and backs away at up to
      30 m/s. Say if the stand-off, the speed and the turn rate (4 degrees a second) feel right.
- [x] **Its death (H):** `carrier kill` with fighters docked: the capital explosion, and each docked fighter blows up on its
      cradle. Its hull points (10 000) are a first figure: say how long it should take a Starfury to kill it.
- [x] **A raid in free flight (H):** `encounters force raid`: the carrier arrives 6 to 12 km out, launches, stands off while its
      fighters attack, and leaves when they are all gone or after five minutes.
- [ ] **No capital marker in shipped scenarios (H, 2026-11-21):** `encounters force raid`: the carrier and its raiders render
      as they are, with no red hexagon, label or edge arrow on the carrier (the maintainer: unneeded here). `get
      hud.capital_marks` says `off`. The marker stays in the code for a later fleet mission: a scenario turns it on with
      `"hud": {"capital_markers": true}` (rules in `data/hud/capital_markers.json`, `enabled` false by default).

## Making a release (M9-T17)

A pushed tag `v<version>` runs `.github/workflows/release.yml`: it builds and smokes the Linux tarball, the Linux AppImage and the
Windows zip and installer and attaches them with `SHA256SUMS` to a **draft** release on GitHub. Nothing is public until you publish the draft.

1. **Bump the version:** set `config/version="X.Y.Z"` in `project.godot` (it names the files and the Windows `.exe`) and commit.
2. **Push** the commit (on `main`) and wait for CI to pass.
3. **Dry run (optional, no tag needed):** on GitHub, Actions, "Release", "Run workflow" with "Dry run" ticked, or
   `gh workflow run release.yml --ref main`. The packages and `SHA256SUMS` are the run's artifacts; no release is made. GitHub
   offers this only once `release.yml` is on `main`.
4. **Tag and push the tag:** `git tag vX.Y.Z` then `git push origin vX.Y.Z`. A tag that is not `v` plus the version fails
   the run before anything is built.
5. **Wait for the workflow** (`gh run watch`, or the Actions tab).
6. **Add the macOS DMG** on the M1 (M9-T29; CI cannot sign): check out the tag, then `scripts/release_macos.sh vX.Y.Z` builds,
   signs, notarizes and smokes the DMG (about an hour; answer the keychain prompt), checks it with Gatekeeper, uploads it to
   the draft and adds its line to `SHA256SUMS`. With `--reuse` it uploads the DMG already in `build/macos/` (one you built
   from the tag's code) after the same checks. Run it after the workflow: a re-run of `release.yml` rewrites `SHA256SUMS`
   without the DMG's line, so run this again after one.
7. **Review the draft** under Releases: the tarball, the AppImage, the zip, the installer, the DMG and `SHA256SUMS` are attached;
   download them, run `sha256sum --check SHA256SUMS`, start each game once, and edit the notes.
8. **Publish** the release.

If a run fails for a passing reason, delete the draft if one was made and use "Re-run failed jobs". If the code needs a fix,
delete the draft and the tag (`git push origin --delete vX.Y.Z`, `git tag --delete vX.Y.Z`), fix, and tag again.

The same Linux tarball can be made locally (`build/linux/`): `scripts/build_release.sh`, then `scripts/pack_linux_release.sh`.
A local export packs everything in `assets/generated/`, including assets another branch left there, so build release files
from a clean checkout; the workflow always does.

The AppImage (M9-T18) is made from the same export: `scripts/build_appimage.sh` after `build_release.sh` writes
`build/linux/B5-Space-Combat-Sim-<version>-x86_64.AppImage`. It needs no `libfuse2`, but mounting it needs `fusermount3` (the
`fuse3` package: Mint, Ubuntu and Fedora carry it, a bare Arch does not). Without it, run it with
`APPIMAGE_EXTRACT_AND_RUN=1 ./B5-Space-Combat-Sim-<version>-x86_64.AppImage`, which unpacks a 2.7 GB copy under `$TMPDIR` (or
`/tmp`) once and reuses it; delete that `appimage_extracted_*` folder afterwards. `scripts/distro_smoke.sh <box|host> --appimage`
runs it in the distroboxes and on the host (results in `docs/research-notes.md`).

The Windows installer (`…-windows-x86_64-setup.exe`) is made from the zip's export by `scripts/build_windows_installer.sh`, in
the release workflow only, which also installs it, smokes the installed game, installs over it and removes it
(`scripts/installer_smoke.sh`). To check by hand on a Windows machine: run it (unsigned, so SmartScreen warns: "More info",
"Run anyway"), pick the folder and the shortcuts, start the game from the Start menu, run a newer installer over it, then remove it under Settings, Apps,
Installed apps. Saves and settings in `%APPDATA%\Godot\app_userdata\space-combat-sim` stay. Bumping Inno Setup:
`scripts/setup_innosetup.sh`.

## M10 acceptance checklist (M10-T48)

**Use the [ten test flights](milestones/m10/test-flights.md) instead.** The list below is older.

Seven sittings, about two and a half hours. Say what looks or feels wrong; what you do not mention counts as right. The older M10 sections below go
deeper; you need one only when a check here looks wrong. Set `set settings.texture_detail high` once. A line marked *later* waits for
work that is not merged yet.

**1. Past every ship (Test scenarios, Ship line-up; 25 minutes)**

1. Fly along each row, close. Each ship stands at its beacon. <!-- place: T240 -->
2. Fly off to 15 km and come back, looking at the Omega, the Asimov liner and the Drakh carrier: no jump in shape, no sparkle or white light at the
   seams.
3. Omega, Nova, Warlock from their dark side: the lamps light the names.
4. The ships whose last look you have not seen in play: the Hyperion in shade, the worn mining transport, the raider fighter's softer patches,
   the Thunderbolt, the Vorlon transport and heavy cruiser, the Shadow scout.

**2. Babylon 5 and the gate (Free flight, Starfury; 25 minutes)**

5. Launch, then look back: the bay doors do not flicker. No notice over the filmed shots; after them it says you have control.
6. The radar: friends blue circles, enemies red diamonds, others amber, the station a rectangle that grows as you come near.
7. Hold the target button and step through the menus with the stick and with the wheel. The stick goes round at the ends, the wheel stops there, and nothing sticks.
8. Jump through the gate and back. You go through the middle, come out fast and slow down by yourself; the pictures of the jump look right.
   *Later: the middle and the speed.* <!-- place: T241 -->
9. Dock and launch again. Traffic waits its turn, nobody rams, shuttles come and go.
10. Test scenarios, Liner docking: a shuttle docks with the liner.

**3. A big battle from a fighter (Fleet sandbox, 8 km; 25 minutes)**

11. EarthForce line against the renegades, you in a Thunderbolt: beams, interceptors and turrets read well near and far. Fire the six missiles.
12. Pick a warship, hold the target button, pick its engines, then its reactor. The marker sits on them and your shots tell.
13. Stay until one breaks up: stages, blasts, pieces with thick torn edges. Keep out of the last fireball: it kills a fighter, and hurts a fifth past its edge. Another drifts dark instead.
14. EarthForce picket as the enemy: the minefield is announced, and it hurts.
15. Watch a beaten Omega on either side: it turns away, runs, calls its fighters home, opens its own jump point and leaves with them.

**4. The old and the strange (Fleet sandbox; 20 minutes)**

16. Against the Minbari guard: `NO LOCK` until you are close or a friend has the lock.
17. Against the Shadow vessel: its beam cuts; it drifts for 8 seconds when it loses a part; left alone it heals; beaten it runs and fades away;
    destroyed it leaves no wreck.
18. `encounters force capital black_ship` in free flight: White Stars fight it, and the fight reads well.

**5. Flying the big ones (Free flight, Ship; 40 minutes)** <!-- place: T242 -->

19. Omega: turn, stop, fire each weapon mode. Comms menu, Your ship: turret orders, launch and recall a wing, open your own jump point, fly through.
    *Later: turning by size.*
20. Victory: the big gun, then a minute without power. White Star: hold its beam on a target.
21. G'Quan: lay mines; they drop astern. The Vorchan has guns only.
22. Battlecrab: hold and swing the beam; shoot into an enemy's jump point with the collapser mode.
23. Vorlon heavy cruiser: a tap fires, a hold shields.
24. The camera sits right on each. Every ship fills about the same share of the screen.

**6. Free flight, just playing (20 minutes)**

25. Leave everything on. A warship comes by after 4 to 6 minutes, by itself, and leaves by itself. `encounters force capital <id>` starts one of the
    six new ones: `limping_in`, `narn_centauri`, `drazi_check`, `liner_escort`, `vorlon_passage`, `false_distress`.
26. Watch a raid on a freighter: raiders shoot at those who shoot at them, then at the engines, and steal instead of destroying. *Later.* <!-- place: T237 -->

**7. Sounds and balance, when they are ready**

27. *Later:* the big ships' sounds: beams, missiles, launch, bay doors, break-up, engines (M10-T44, M10-T156).
28. *Later:* the fights of your table of ship strengths, watched in the Fleet sandbox (M10-T90).

## Play-testing capital subsystems on the HUD (M10-T18)

- [ ] **(H) Subsystems in the target menu:** `capital spawn ea_omega 800`, hold the target button, open its ring and pick the Omega:
      a ring of WHOLE SHIP, BRIDGE, REACTOR, ENGINES, LAUNCH BAYS, TURRETS and BEAM EMITTERS opens (A picks, B backs out a ring);
      TURRETS opens a ring of its nearest eight with their state and points. The pick sets the target and the subsystem.
- [ ] **(H) The box and the lead:** the target box shows `NAME  STATE %` under the hull bar and a square marker on the hull where the
      subsystem is; the lead circle and auto-track aim at it. `capital damage <mount> 200` changes its state; a long press of X (hold ~0.5 s; Tab or Mouse 4 on
      the keyboard) steps to the next subsystem, keeps stepping every 0.5 s while held, and goes back to the whole ship after the
      last; key 9 steps once. A quick tap of X still auto-tracks (now on the release), and a long hold with no capital targeted does
      nothing. During a gate jump or docking run the hold of X is still the 1 s abort and never steps. L3 is free look only. `set targeting.subsystem next|whole|<key>` does the same from the console.

## Play-testing the free-flight ship choice (M10-T98)

- [ ] **(H) The Free flight page:** its first row reads `Ship: Starfury`; A (or Enter, or a click) steps to `Ship: EA crew shuttle`
      and back. The right panel shows the chosen ship's green wireframe turning at the target menu's pace, its name above and the
      free-flight text below, and changes at once on each press. Leave and come back: the page remembers the ship.
- [ ] **(H) Flying it:** Start with the shuttle chosen: you launch in the crew shuttle (camera, HUD and cockpit sit right, it handles
      as a shuttle, no guns). Die (`kill player`) or press Back: you respawn in the shuttle. With the Starfury chosen, everything is
      as before.
- [ ] **(H) Change ship in the pause menu:** in free flight only (not in a mission or the sandbox) the pause menu has Change ship
      after Restart. Its page has the same Ship row and turning wireframe, Confirm and Back. Confirm while flying fast and turning:
      the menu closes onto the new ship at the same place, heading, speed and spin, with a full hull; the camera, HUD, target and
      radar follow it, your wing keeps forming on you, traffic and encounters carry on, and raiders that were after you turn on the
      new ship. Later respawns and Restart fly the new ship. `state ship_choice` shows it.

## Play-testing capital encounters and fleets' minefields (M10-T46)

- [ ] **(H) Warships in free flight:** fly from the Free flight page with all three switches on. After 4 to 6 minutes Control calls out a
      warship 12 to 26 km off, and another about ten minutes after that one is gone. To see one at once: `encounters status capital`
      lists them, `encounters force capital picket_attacked` (or any other) starts it. Good: they come out of a jump point, fight or pass,
      and leave by themselves; the ordinary raids and traffic keep coming as before.
- [ ] **(H) A minefield you can see and one you cannot:** Test scenarios, Fleet sandbox, EarthForce picket as your fleet: a blue
      `MINES` mark lies ahead of the cruisers. Take it as the enemy's: no mark, but `MINEFIELD 640 m` at the top once a mine is on
      the radar. The Mines row leaves them out.

## Play-testing the livery choice (M10-T107)

- [ ] **(H) The list:** Free flight, Ship, Starfury: the right panel shows the painted fighter from above beside the turning
      wireframe, `Alpha wing` under it, and Change livery. Left and right (arrow keys, D-pad, left stick, or a click on the two
      arrows) go through Alpha, Beta, Delta, and Zeta. The Thunderbolt has the same wings, both have Unaffiliated (gray, no number, no wingmen), and the Thunderbolt remembers its
      own; the EA crew shuttle has Standard, Babylon 5, Asimov, and Hyperion; the Omega shows no such line. Back drops a pick, A keeps it.
- [ ] **(H) Flying it:** start as Beta: you leave from Beta's Cobra bay, your wingmen are `BETA 2` to `BETA 4` in Beta's paint, and third
      person shows your ship in it with number 01. Change ship in the pause menu to the Starfury in Zeta: the same ship is repainted
      where it flies and the wing answers as Zeta. A respawn and Restart keep it. Missions still fly Alpha.

## Play-testing the Thunderbolt's missiles (M10-T190)

- [ ] **(H) Firing them:** Free flight, Ship, Thunderbolt. The charge line on the HUD ends in `MSL 6`, and in third person six finned missiles hang
      under the lower wings. The fire mode button (D-pad Down, Mouse 5) goes from the linked guns to the missiles: the line reads `MISSILES 6`. Select an enemy one to
      three kilometers off and press the trigger: one missile leaves, turns after the target and one is gone from under the wing. Good: one press, one
      missile, two seconds between them, no gun shot with it.
- [ ] **(H) Empty and full again:** after the sixth the trigger is the guns' again and the fire mode button passes the missiles by. Dock at Babylon 5: all
      six hang there again.
- [ ] **(H) Theirs:** fight a flight of Thunderbolts. Good: a missile now and then, not a volley from each; you can outfly one or shoot on.

## Play-testing the mining transport (M10-T56)

- [ ] **(H) Opening it:** Free flight, Ship, Mining transport, come to a stop, then in the console `capital parts open`. Good: the bow slides
      away in about 40 s, the gears start to turn, the hold lights up, and the ship does not answer the throttle. `capital parts close`: 40 s
      later it goes dark and still, and flies again.
