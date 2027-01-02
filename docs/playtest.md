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

## Milestone 10

Its checks are the [ten test flights](milestones/m10/test-flights.md), all flown and passed by the maintainer.
