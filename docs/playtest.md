# Play-testing (M1 First Flight, then each milestone's section and the M4 return checklist)

Everything an agent can check runs in CI. What's left needs a person: a Linux desktop with a Vulkan GPU, a
gamepad and a keyboard. This page covers setup, the controls, and the checklist that closes M1.

## Setup (once)

Requirements: Linux x86_64, a Vulkan GPU driver, `git`, `curl`, `unzip`, `python3` with `numpy`. (Windows: play the release zip,
"M9 acceptance checklist" below; a Windows checkout runs the same scripts under Git Bash, `CLAUDE.md`, "Commands".)

```
git clone https://github.com/jrssae/space-combat-sim.git
cd space-combat-sim
git checkout m1-first-flight            # until it is merged into main
scripts/setup_godot.sh                  # Godot 4.7.2 into .tools/godot/ (SHA-256 checked)
scripts/gen_assets.sh                   # generates the Starfury, nav buoys and sky (a few seconds)
.tools/godot/godot --path . --import    # first import of the generated assets (~10 s)
```

Re-run `scripts/gen_assets.sh` after pulling changes to `tools/procgen`.
Run `scripts/build_native.sh` after a pull, then `.tools/godot/godot --headless --path . --import` once so Godot registers the library: it rebuilds the native library when `native/` changed. The game needs the library and refuses to start without it; the build needs rustup, and without cargo the script says so and exits 1.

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

**Controller layout (M10-T63).** The first row of Settings, Controls is the controller layout: Auto (guessed from the pad's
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
X (hold 2 s)  within 2 km of a target that offers an action (the jumpgate, a Babylon 5 bay; the HUD reads HOLD X / SHIFT /
              MOUSE 4: ...): a bar fills across the top and the action runs (M7-T27); a tap is still auto-track. Farther out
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
Wheel         previous / next target                             Middle button (hold)  free look, as L3
Mouse 4       auto-track (toggle)                                Mouse 5     fire mode (the side buttons, if your mouse has them)
Tab or Mouse 4 held 2 s   the pad's X hold (M7-T27): acts on the targeted gate or bay, the bar across the top; a tap toggles auto-track
Arrows / Enter / Backspace  point, pick and back in the target and comms menus (the mouse points and clicks too)
N or Print    screenshot (saved to user://screenshots/, path printed)
Backspace     respawn                                 Esc         pause (also frees the mouse)       F3  debug overlay
```

No flight key sits right of G and B: pitch and yaw are the mouse (or the pad). Q/E and Z/C bank: full roll with half as much pitch
(`InputAdapter.BANK_PITCH`), so the nose climbs or dives through the roll; Q and E together climb without rolling. The single-pod
keys are gone. Previous target and "nearest the nose" have no keys of their own since M5 (the wheel cycles; `bind target_ahead key:H`
gives the second one back). F opens the comms menu, and keys 1-4 are the wing orders and 5 the running lights. Caps Lock, Shift and B
are free. Your own saved control profiles keep the keys they had (a new banked-roll key is left off where your profile already uses
it); `controls use default` in the console loads the new layout, `controls use m1_classic` the old keyboard.

Wing orders (keys 1-4, or `wing order <attack|form|engage|cover>`): **1** attack my target (your selected hostile only),
**2** form on me (they keep their slots and shoot from them at a hostile in reach ahead: M8-T19), **3** engage at will (anything
they see, no leash), **4** cover me, the default:
they hold formation and engage only hostiles within 2 km of you, and a wingman more than 3 km from you breaks off and rejoins.
**7** form up, hold fire (`wing order form_hold`) and **8** hold position, hold fire (`wing order hold`: they stop where they are
and you go on alone) are M8-T19's; any other order lifts them. The acknowledgement line stays on screen 3.5 s.

The ` key opens the debug console; it frees the mouse while open. Hunting a hull "jump" under thrust: `throttle 1` holds both main
pods, then try `set settings.physics_jitter_fix 0` (no frame-time smoothing) while it happens and note whether it stops. `window max` / `window normal` / `window 1800 900` resize the window from the console. Mouse feel: `set settings.mouse_full_rate_px_s 1200`
(the mouse speed that commands the full turn rate; lower = more sensitive) and `set settings.mouse_look_deg_per_px 0.12`
(free look). Sizes: `set settings.debug_text_size 22` (overlay text) and `set settings.chase_bolt_scale 3` (how much larger bolts
are drawn in the chase view) and `set settings.hud_chase_opacity 0.7` (how solid the HUD is in the chase view; in the cockpit view the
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
spawn raider attack 1500   an attacking raider 1.5 km ahead (idle|patrol|attack|aggro; despawn all removes)
spawn raider 40 35 20      an idle raider 40 m ahead, nose to you, yaw 35 / pitch 20
kill target                destroy the selected raider (kill all / kill player too; god on does not stop it)
damage 50 / heal           hit or restore your hull (god on blocks the damage)
running_lights off         your lights, and your wing's (on|off, alone it toggles)
spawn raider aggro 3000    a raider that patrols dark and lights up when it attacks you (lights=on|off on any spawn)
```

### Control profiles

Alternate layouts live in saved profiles you switch from the console or from Settings, Controls (M5). Two are
built in and read-only: `default` (the layout above) and `m1_classic` (the original M1 pad layout: right stick X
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

## Acceptance checklist (the (H) criteria)

The full wording is in `docs/milestones/m1-first-flight.md`. Tick each one, or note what you saw.

- [ ] **AC12 Ship hull.** The Starfury renders as its textured hull in both cameras (since M4-T31 the only hull; M1 accepted
      an earlier renderer's hull, which M4 replaced).
- [ ] **AC13 Sky.** Stars and nebula visible; no parallax while flying; no popping between the sky and the hull;
      in the cockpit the frame hides the hull behind it.
- [ ] **AC14 Controls.** Equal triggers fly straight. With assist off, RT alone yaws left and LT alone yaws right.
      Bumpers retro per side. With assist on, one trigger turns at about 30 °/s and stops on release. Right stick
      pitches (up/down), yaws (left/right) and rolls (diagonals). Triggers reach full and rest at zero (overlay
      `PAD … axes`). No stick drift. Holding R3 brings you to an all stop (drift and spin) in both modes, and with a
      target selected swings the nose onto it. D-pad Up (assist) and Y work.
- [ ] **AC15 Performance.** 60 fps at 1080p (overlay FPS), no hitch when firing.
- [ ] **AC16 Glow and guns.** Pod plumes come out of the nozzles along their axes and follow each side's thrust,
      retros and trim; RCS plumes respond to strafe and rotation; bolts and muzzle flash visible from both cameras;
      the two fire modes look different.
- [ ] **AC16b Chase camera and hull occlusion.** The chase camera stays a fixed distance behind the ship while you
      yaw, roll and hold both bumpers (the ship never moves in frame, the stars do); `set settings.camera_chase_smoothing_s 0.2`
      lets the view swing softly, `0` is rigid again. In chase view the muzzle flash, bolts leaving the guns and the
      plumes behind the hull are hidden by the hull, not drawn through it; the hull has no black patches or dark
      outline. The hull does not judder against the plumes at speed.
- [ ] **AC17 Targeting.** Tapping B cycles buoys; holding it steps back one, once, without also cycling forward;
      holding keyboard B or Mouse 2 picks the one nearest the nose; bracket and readout look right; buoys are textured and spin; NAV DELTA
      (drifting) shows a non-zero closing speed.
- [ ] **AC18 Renderer.** Overlay shows `RENDER FORWARD_PLUS`. If not, note your GPU and driver.
- [ ] **AC22 Console.** ` opens and closes it without typing a character. Typing never moves the ship, and the pad
      still flies while it's open. Esc closes it. History and Tab work. `fps` and `watch ship.speed` work.
      `set` + `save` survives a restart; `set` alone does not.

Record your GPU, driver and FPS in the acceptance record at the end of the milestone doc. A screenshot plus the overlay text
is the most useful bug report.

# Play-testing M2 (Combat Sandbox)

M2 adds a wave sandbox on top of free flight: raiders (the Delta-V flying wing) that idle, patrol and attack, hit detection and
hull damage, explosions and debris, a combat HUD, sound and a respawn. Setup is the M1 setup above (`scripts/gen_assets.sh`
now also writes the raider, its chunks and the sounds). Run `.tools/godot/godot --path .`: the game opens in the sandbox and
wave 1's countdown starts at once. `scenario free_flight` (console) is the old M1 scene.

`scripts/capture_m2.sh` (or `CAPTURE_REAL_GPU=1 scripts/capture_m2.sh 1920x1080` on your desktop) writes the P1-P4 screenshots to
`reports/m2/`; attach them when you report back.

## The waves

1. **TARGET PRACTICE** (5 s delay): three raiders drifting 1.3-2 km out; they do not shoot.
2. **PATROL** (8 s): three raiders on triangular patrol loops 2-3 km out; they attack when you come within 1.5 km or shoot them.
3. **STRIKE** (8 s): four raiders arrive from 4 km, two seconds apart, and make gun runs. Then it loops: each pass adds one more
   attacker, up to six.

Each wave clears when every raider is gone; a short pause, then the next countdown. If you die, you respawn at the start after
3 s with a full hull; the wave carries on and the raiders left come for you again. The status line (top centre) shows wave,
state, raiders alive and three counts (the AI waves get harder: PATROL's raiders are rookies, the first STRIKE's are easy,
and every pass round the loop raises the floor until all are aces; aggression varies from raider to raider): `KILLS` (every raider destroyed, by anyone), `YOURS` (your bolt or ram made the kill)
and `ASSISTS` (you fired at it while it was your selected target, and someone else killed it).

## HUD legend (green line style; sizes scale with the window height)

```
+ (cross)           where your nose points (1 km ahead)
circle with wings   where you are going (prograde); circle with an X = where you are coming from (retrograde, shown when
                    prograde is behind the camera)
corner brackets     the selected target: red hostile, blue friendly, yellow neutral; name, range, closing speed (m/s,
                    + closing), and a hull bar (none on buoys)
arrow on the edge   the selected target is off screen or behind you
diamond             the lead point: put it on the target and fire. It hides when the bolt cannot reach (too far, or the
                    target outruns it)
bottom left         HULL bar (green, amber under 50 %, red under 25 %; GOD when `god` is on) and a FUEL bar (only when the
                    tank is finite: `set settings.fuel_unlimited off`). Above it, your ship's outline (front view: cabin and the
                    four arms): a part turns yellow, orange, then red as it takes damage
beside the radar    the target's outline in the same colours (Raiders: the two wings and the centre), while a ship is selected
bottom right        CHARGE: the weapon capacitor and the fire mode; above it LIGHTS ON, or LIGHTS OFF in amber (D-pad Left, key 5)
drift sphere        a small sphere left of the speed readout, always drawn: your ship at its centre, nose up the screen, and an arrow
                    along your direction of travel (straight up the sphere = flying where you point; sideways = drifting; down =
                    backing up; a short stalk to the equator tells above from below; the small circle is where you came from).
                    `set settings.hud_velocity_marker on` also draws the old in-world prograde / retrograde marker
bottom centre       three lines: speed (m/s); H and V, the horizontal and vertical angle of your direction of travel against
                    your nose in degrees (H + is to the right, V + is up; 0 / 0 = flying straight ahead, H 180 = backward);
                    REF, the distance to the launch point and how fast you are closing on it (+) or opening (-). The radar
                    sphere sits above them: the nose is up the screen, a dot per contact within 25 km (linear
                    to 5 km, logarithmic beyond), coloured by faction, the selected one ringed; the stalk shows above or below.
                    A hollow dot on the rim is a broadcast beyond 25 km, in its true direction: nav buoys are heard to
                    1 000 km and allied Starfuries to 100 km, and you can cycle to and select them (range in the target box)
cockpit grid        in the cockpit (or `set settings.hud_targeting_grid on`): an 8 x 8 grid with a circle; the square marker
                    is the target's offset from the nose (+-30 degrees)
```

`set settings.show_hud off` hides it all. The debug overlay (F3) hides its own target bracket while the HUD shows.

## Console additions (M2)

```
spawn raider [idle|patrol|attack|aggro] [distance_m] [yaw_deg] [pitch_deg]    a raider ahead of you, nose to you
despawn [target|all]       return raiders to the pool       kill [target|all|player]   destroy now (bypasses god)
damage <n> [player|target] hit with no shooter              heal [player|target|all]   restore hulls
wave start [1-3] | next | stop | restart     drive the waves          state waves     index, name, state, alive, kills, player_kills, player_assists, losses
scenario [combat_sandbox|free_flight|instructor_route|dogfight]    reload into a scenario (the startup script carries on)
controls ... / bind / unbind                 control profiles (above)
sfx <name>                 play a sound at you              set audio.volume 0.5    SFX gain (settings.sfx_volume)
state combat / hull / raiders / debris / hud / audio       the new providers
```

## Acceptance checklist (M2 (H) criteria, the full wording is in `docs/milestones/m2-combat-sandbox.md`)

- [ ] **AC15 Raider look.** Reads as the Delta-V of your references from front, side, top and three-quarter views; its textured
      hull in both cameras. (Proportions follow the sheet: 7.2 m x 17 m; see
      `docs/assets-raider.md`. If it is wrong, say what, and T13 is the look pass.)
- [ ] **AC16 Effects.** Impact flashes sit on the hull they hit; explosions and debris read well, hide behind hulls in front of
      them and show the raider breaking into its parts; no hitch when waves spawn or ships die.
- [ ] **AC17 HUD.** Readable at 1080p in both cameras: everything in the legend above. Holding the lead diamond on a crossing raider
      and firing scores hits.
- [ ] **AC18 Waves.** Target practice raiders drift, patrol raiders react when approached or shot, strike raiders make attack
      runs and sometimes hit; both fire modes kill raiders in a sensible time (a raider has 60 hull, a bolt does 10);
      death and respawn work; `god` works.
- [ ] **AC19 Performance.** 60 fps at 1080p with six raiders, bolts, an explosion and debris on screen.
- [ ] **AC20 Control profile.** `controls save mine`, `controls use mine`, `save`, restart: it is still selected.
- [ ] **AC21 Sound.** Weapons, hits, explosions and engines are positional, readable and not fatiguing; `set audio.volume` works.
- [ ] **Renderer** shows `RENDER FORWARD_PLUS` in the overlay (note GPU and driver if not).

Acceptance record: copy the block at the end of `docs/milestones/m2-combat-sandbox.md`, fill it in and send it back.

# Play-testing M3 (AI Pilots and Wingmen)

M3 adds other pilots to the sandbox: three wingmen who fly on you and take orders, raiders on the same AI, an instructor who leads a
route and shows manoeuvres, ram damage, kill credit, and a visual pass (relit hulls, ship lights, sparks and debris, running lights, a
sharper hull for your own ship, lens flare, motion blur). The Starfury has a new cockpit whose console screens carry the instruments.
This section is the guide for the (H) checks; the numbers an agent measured are in the milestone's acceptance record.

## Run it

The generators changed a lot, so build the assets again and import them once. The first import takes a few minutes (the texture maps are compressed then). If the cockpit shows no screens, or a ship warns about missing `nav_lights`, the assets are stale.

```
git checkout m3
scripts/gen_assets.sh
.tools/godot/godot --headless --path . --import
.tools/godot/godot --path .
```

The game opens in `combat_sandbox`: your three wingmen beside you and wave 1's countdown running. The console's `scenario` command
switches to the others, and any further commands in the same line still run:

```
scenario combat_sandbox      the waves, with your wing                  scenario instructor_route   the instructor's route
scenario dogfight            four allies against six raiders, 3 km ahead of where you start; you are not in it
scenario free_flight         only the nav buoys
```

## Controls

The tables in "Controls" at the top of this page are current. In short, the left-hand keyboard (M10-T104) puts every flight key under your left hand and
the mouse flies pitch and yaw:

```
W / S            thrust forward / back                     A / D         strafe left / right
Space / Ctrl     ascend / descend                          X             brake (hold)
Q / E            roll left / right, pitching up            Z / C         roll left / right, pitching down
Mouse 1          fire                                      V             fire mode
T or Mouse 2     tap: nearest enemy, hold: target menu     Wheel         previous / next target
Tab or Mouse 4   auto-track                                R             flight assist
G                cockpit / chase camera                    Middle mouse  free look (hold)
F                comms menu                                1 2 3 4 / 5   wing orders / running lights
```

On the pad the triggers are the mains and the bumpers the retros. The right stick pitches straight up or down, yaws straight left or
right, and rolls on the diagonals. The left stick strafes. A fires, B taps to the next target and holds for the previous one, X is
auto-track, Y the camera. D-pad Up is flight assist, Down the fire mode, Left the running lights, and Right is free. R3 is the brake and L3 held is
free look. D-pad Right opens the comms menu (see Wing orders).

## Wing orders

Keys 1 to 4, or `wing order <attack|form|engage|cover>` in the console. The HUD names the order for 3.5 s, for example
`ALPHA 2: COPY, FORMING UP`. Key 6 (M8-T06) sends the damaged wingmen to the main docking bay for repair (`dock wing`); on the
comms menu it is DOCK, the fifth entry, after the four orders (left out while no home dock is in range). Keys 7 and 8 (M8-T19) are
form up and hold fire (`wing order form_hold`) and hold position and hold fire (`wing order hold`), on the ring as FORM UP and HOLD
POSITION after DOCK. The ring has one slice per entry (M8-T24).

The comms menu (D-pad Right, or F) is a radial menu like the target menu: the same ring at the left, the game paused and the view
blurred behind it. Point the left stick (M7-T37; or the arrow keys, or the mouse) at WING ORDERS' slices, from the top going clockwise: ATTACK
(my target), FORM ON ME, ENGAGE (at will), COVER ME, then DOCK, FORM UP, HOLD POSITION. A sends the order and the game resumes. The
number keys send the entry in that place at once: 1 to however many the ring has, a key past the last does nothing (M8-T24). The
D-pad does nothing while the menu is open. B closes the menu (from a sub-page it goes back a page); F again also closes it; Start hands over to the pause menu. There is no timeout. Nothing held (fire, the
left stick, a D-pad press) acts when it closes; the left stick strafes again only once it has been back near centre. The right
stick is not read by the menu and flies as soon as it closes. Console: `commsmenu open`, `commsmenu pick "form on me"`, `state comms_menu`.

- **1, attack my target:** every wingman goes for your selected hostile, and only that one. With no hostile selected it is refused
  (`ALPHA 2: UNABLE, NO HOSTILE SELECTED`) and the old order stands. In a console script under `--console-strict`, a refusal stops the
  script, as any failed command does.
- **2, form on me:** they hold formation and never attack.
- **3, engage at will:** they attack anything they see, with no leash.
- **4, cover me (the default):** they hold formation, engage only hostiles within 2 km of you, and a wingman more than 3 km from you
  breaks off and rejoins.

A wingman that goes down is replaced when the next wave starts, entering 1 500 m behind you. While you are dead they engage at will, and
they go back to their order when you respawn. `wing` prints the wing, `wing formation <finger_four|wedge|line_abreast>` changes its shape,
and `wing replenish` fills empty slots at once.

## Running lights

Every ship shows red on its left, green on its right and white on top. Key 5, D-pad Left or `running_lights [on|off]` switches yours; the HUD
says LIGHTS ON or LIGHTS OFF, and your wingmen follow within a second. Radar and AI detection do not change: it is how you look, not
whether you are seen. Raiders on patrol fly dark and light up with their first shot.

## The instructor

`scenario instructor_route` puts the instructor 200 m ahead of you. Follow it. The HUD marks it, marks its next waypoint with a diamond, and
says on the status line what comes next: `FOLLOW INSTRUCTOR`, `CLOSE UP ON INSTRUCTOR` when you have fallen behind (it stops within 1 600 m
and goes on when you close to 800 m), and `WATCH INSTRUCTOR` during a demo. It cannot be hurt and never fires. The six waypoints show a roll, a
strafe box, a pod turn, a flip and burn, and an all stop, in that order. `state route` and `ai INSTRUCTOR` show where it is up to.

## New console commands

```
wing [order|formation|replenish] [value]     orders, shape, replacements (above)
spawn <raider|ally> [behaviour] [distance_m] [yaw_deg] [pitch_deg] [skill=<rank|0-1>] [aggression=<level|0-1>] [lights=on|off]
                                             behaviours: raider idle|patrol|attack|aggro|ai, ally idle|ai. The ship is placed straight
                                             ahead of you; yaw and pitch turn the ship, not where it is
ai <name>                                    a pilot's behaviour, state and every score
ai <name> skill <rookie|regular|veteran|ace|0-1>    ai <name> aggression <passive|cautious|balanced|aggressive|reckless|0-1>
ai <name> objective <target|none>            send a pilot to a target (a broadcast is enough to find it)
relation <a> [b] [friendly|neutral|hostile]  show or change (this session) how two factions see each other; relation reset reloads the file
kill allies                                  destroy every allied ship
rebase <dx> <dy> <dz>                        shift the local origin (see "Far from the launch point")
flare [on|off]   blur [on|off]               the visual pass's switches
running_lights [on|off]                      your lights, and your wing's
look <yaw> [pitch]   look off                hold the view off the nose (free look from the console; in chase the camera orbits the ship)
fxburst [hit|ram|explosion_sparks|explosion_fragments|explosion_gas|debris]    one burst 40 m in front of the camera
scenario <name>                              as above
state wing|ai|factions|ram|route|lights|post|screens|world     the new providers
```

## New settings and their defaults

Set one with `set settings.<name> <value>`; add `save` to keep it. Every one is listed by `state settings`.

```
friendly_fire true             bolts hit anything but their shooter when on (on by default since M7-T47)
ram_damage true                collisions hurt
ambient_level 0.3              how much light the dark side of a hull gets (M4-T30a)
texture_detail high            the ships' texture set: high (seams, hatches, ribs, toned plating) or low (major seams only); only the civilian hulls have both sets for now; live (M5-T40)
particle_density 1.0           how much of each spark and debris burst is thrown; 0 costs nothing per frame
lens_flare true                the star's flare (flare on|off)
motion_blur true               blur on fast turns (blur on|off; on by default since M7-T47)
motion_blur_strength 0.5       how strong the blur is
cabin_glow_level 0.3           how much red the cockpit glow adds in the canopy, seen from outside
cabin_glow_view_m 150          how far off the glow can be seen
running_light_min_px 1         a running light is never smaller than this on screen; farther out it dims instead
cockpit_light_energy 1.0       the cabin lamp that lights the cockpit frame a dark red (takes effect on the next spawn; 1.6 before M4-T30b)
target_hold_s 0.35             how long a press on B is a hold
hud_targeting_grid false       the targeting grid in the chase view too (in the cockpit it is on the octagon)
hud_velocity_marker false      the prograde marker in the world
```

## Captures and measurements

`scripts/capture_m3.sh` takes the screenshots P5 to P13 into `reports/m3/`, and `scripts/capture_m3.sh p7 p9` takes only those.
`scripts/measure_m3.sh` measures the fight and the 100 ships at 1080p into `reports/m3/measure.log`, with `ac19`, `vsync`, `costs` or
`hundred` for one group. Both open short windows that close by themselves, and they take the mouse while they run. `F3` hides the debug text.

## Far from the launch point

The World keeps its origin within 5 km of you (`world.auto_rebase_distance_m`), re-centring as you fly ("a rebase"), so float32 positions
stay fine however far you go. `watch world.rebases` counts the rebases and `get world.rebase_us` gives the last one's cost. `rebase -900000 0 0`,
the console line that showed the jumping before, is now undone in the same tick: `world.rebases` goes up by two and `world.origin` lands back on
you. To be truly far away, fly: a few minutes of both mains with assist on (up to its 5 000 m/s) cover 900 km, and the HUD's `REF` range shows how far you are.

## Acceptance checklist (M3 (H) criteria; the full wording is in `docs/milestones/m3-ai-pilots-and-wingmen.md`)

Tick each one, or say what you saw. A screenshot with the debug text (`F3`) is the most useful report. Screenshots are in `reports/m3/` if you
ran the capture, and the milestone's as-built notes say what each one shows.

- [ ] **AC14 Keyboard layout B.** With your right hand on the mouse, every flight key is easy to reach without looking. Caps Lock rolls left while
      it is held and stops when released (press and release both register; if your desktop treats it as a toggle, say so: the fallback is Ctrl).
- [ ] **AC15 Wingmen and raiders.** In the sandbox the wing holds a believable finger-four on you (look back with L3, the middle mouse button or
      `look 165 15`), keeps it through turns, breaks to engage, and rejoins. Try orders 1 to 4. They are useful in a fight. Raiders fly in groups of
      two or three, evade when chased, and still make attack runs. Some pilots make slashing passes. The balance itself is yours to judge:
      `scenario dogfight` and the sandbox's wave 2, where rookies on slashing passes shoot down the wing.
- [ ] **AC16 Rams.** A bump under about 5 m/s does nothing, a hit around 30 m/s closing hurts badly, a head-on at speed kills both, and nothing passes
      through anything without a collision. `god on` protects you, and you still bounce.
- [ ] **AC17 Instructor.** On `scenario instructor_route` the route is easy to follow, the waypoint diamond reads, and every demo is clearly visible from
      behind.
- [ ] **AC18 Allied Starfuries.** At combat ranges (`spawn ally idle 150 35 20`) they look right; they use the lighter LOD1 hull. Close up they go soft: judge whether
      that matters. A Starfury's break-up shows its cabin and four arms tumbling apart (`set targeting.selected "ALPHA 2"`, `kill target`).
- [ ] **AC19 Frame rate.** Hold 60 fps at 1080p in a real fight (`god on; wing order engage; wave start 3`, overlay or `fps`). An agent measured the worst
      case on this GPU (136-182 fps with vsync off); see the acceptance record. With vsync on it read about one repeated frame a second, and half of those were there with no ships
      at all, so say if you feel stutter, in the fight or in empty space, and whether fullscreen changes it.
- [ ] **AC22 Far from the launch point.** After `rebase -900000 0 0`, and again after a long flight (`REF` several hundred km), thrust in every direction
      (both mains, retros, strafe, while pitching and yawing): the ship shows no jumping. Then fly at full speed through
      rebases (one every 5 km: every second at 5 000 m/s) in both cameras: no hitch at each one (the picture holds still for one tick at a rebase, everything
      together: at most one repeated frame; watch a buoy, a ship or your own bolts passing), and an explosion or debris flying when it happens stays where it is
      and looks as in M2 (AC16).
- [ ] **AC27 Play-test tweaks.** B selects targets (a tap goes to the next, a hold to the previous) and D-pad Up toggles assist. The right stick pitches, yaws and rolls
      (diagonals roll). L3 free look stays where you left it until you let go of L3. Gun and impact sounds sit two octaves lower than they did. Reverse and side thrust
      feel strong. The KILLS, YOURS and ASSISTS numbers read at a glance. Buoys and wingmen far out show on the radar's rim. Some AI ships make slashing passes and turn
      to chase.
- [ ] **AC35 Visual pass.** No visible pop as a ship changes level at combat ranges. Plumes light the pods, muzzle flashes light the nose, explosions light nearby hulls,
      and the star gives each hull a lit and a dark side as it rolls. Hits throw sparks and debris vents. Your own hull is sharp close up in the chase view. The flare follows the star and hides behind hulls. Motion blur (`blur on`) smears the stars on fast turns, not the
      HUD. Raiders read almost black from their unlit side at 80-150 m, gas puffs may read as flat discs, and a debris chunk can read as a flat black shape: say if any of that bothers you. If the flare is too strong or too yellow, its
      numbers are in `space_environment.tscn`.
- [ ] **AC39 Running lights and break-up.** Every ship shows red on its left, green on its right and white on top: read them at combat range and as points from several km
      (`spawn raider idle 3000`). Fly over a Starfury (`spawn ally idle 26 0 -80` turns its top toward you in the cockpit camera): its cabin top is lit, and it goes darker
      with `running_lights off`. The cockpit glow is soft, inside and in the canopy from outside within about 150 m. A dark raider is hard to spot and its lights coming on
      reads as a threat: `spawn raider aggro 3000` patrols dark and lights up when it attacks you (the sandbox's PATROL wave starts dark too, but it spawns inside your
      sensor range and attacks at once). D-pad Left or key 5 switches yours, the HUD says so, and your wingmen follow. Buoys keep a steady light and breathe slowly. A Starfury's
      death starts where it was hit and tears apart in stages: the first fireball hides much of that at 60 m or closer, so also watch one from a few hundred metres, and your own hull turns soft as it breaks up, because the chunks are the lighter LOD1. Knobs:
      `settings.top_lamp_energy`, `cabin_glow_level`, `cabin_glow_view_m`, `running_light_min_px`, `cockpit_light_energy`; positions are `nav_lights` in the generators.
- [ ] **AC41 Cockpit and screens.** The cockpit reads like the reference in your slimmer proportions: slim red-lit V struts with space and ships visible past them, and a console that looks
      built in. The screens are legible at a glance at 1080p without free look. The hull bar (left screen) and charge bar (right screen) read in a fight from the screens alone. Nothing
      important is hidden by the struts. Look too at what T29 left open: the strut on the star's side reads bright and the other dark (no shadows in the cabin), the shell behind you is
      plain facets (free look), and the four lamps have no labels (assist, guns, lights, track).

Record your GPU, driver, FPS and VRAM in the acceptance record at the end of the milestone doc.

## M4 return checklist

**Accepted by the maintainer 2026-11-17** (every item below passed; the last fixes were in M7-T54 to M7-T56 and M7-T59).

Look and feel items from M4 not yet seen by the maintainer (Q54), for one session on return. Each names the task that changed it.

- [x] **M4-T36 The radar's dots.** The radar's contacts are drawn in batches now: every stalk first, then every dot over them (before,
      each contact's stalk and dot were drawn in turn, so a nearer contact's stalk could cross a farther dot), and the dots are 16-sided
      polygons. Check the chase radar and the cockpit octagon at `battle 300` and in the sandbox: dots read as round, colours as before,
      the selected contact ringed and on top, broadcast contacts hollow on the rim.
- [x] **M4-T36 Hit sparks.** A bolt hit shows the flash and the particle sparks only; the 6 to 10 mesh spark streaks that flew off each
      hit are gone. Shoot a raider at 100 to 300 m: say if hits read too thin.
- [x] **M4-T36 Plumes.** A ship holding one command stops updating its plumes once they reach their levels (within a ten-thousandth).
      Watch AI plumes at combat range: nothing should freeze or step.
- [x] **M4-T36 The 3D at full resolution.** `RenderScale` no longer lowers a large window's 3D. Since M4-T41 the game opens through
      Wayland at the panel's own 3840x2160 (before, X11 under GNOME's 1.25 scale made it 6144x3456). Maximize the game: the 3D is
      at the window's size (`settings.upscaler native`); check the frame rate holds in the sandbox and at `typical` (GPU time was
      0.8 ms a frame at 1 080 lines in M4-T25's fullscreen check; full 4K is four times the pixels).
- [x] **M4-T36 Motion blur on turns.** `settings.motion_blur on`, then a hard turn: the stars and the nebula smear by the turn, hulls by
      their own motion, and no hull paint is dragged across the stars. The pair `reports/perf/M4-T36_motion_blur/turn_blur_{false,true}.png`
      (a one-frame 40 degree look swing) shows what the agent saw.
- [x] **M4-T36 The debug overlay** refreshes ten times a second instead of every frame: it should still read as live.
- [x] **M4-T24 The AI one tick behind.** The AI step (every native brain's think, the hosted drivers' think rate, the commands into
      the rows) runs on a worker thread and its commands reach the ships one tick (16.7 ms) after the rows they were decided on
      (Q53). Fly the sandbox and `battle 300`: AI ships should turn, fire and dodge as before, with no visible hesitation or
      overshoot; a raider on your tail should still track you. M4-T37 removed the same-tick `inline` step, so there is no
      switch back to compare with; `set settings.sim_step delayed` runs the same one-tick handover on the main thread (the
      threaded step's bit-for-bit reference) if a difference between the two is suspected.
- [x] **M4-T24 Input feel.** Your own stick is never behind (the player's command is sampled and applied in the same tick on
      every schedule), but the frame no longer carries the AI step: at `battle 300` and `500` the stick should feel more
      immediate than before. Check pitch, yaw and the trigger with vsync on and off; `state core` shows `step_misses` (should
      stay 0) and `step_wait_us`.
- [x] **M4-T24 The catch-up cap.** `physics_max_steps_per_frame` is 3 (Godot's default was 8): when the tick cannot keep up
      (battle 500) the simulation slows instead of the frame stuttering through catch-up ticks. Judge whether the slow-motion
      at 500 reads better than the stutter did; `2` is the other candidate (`set settings.physics_max_steps_per_frame 2`).
- [x] **M4-T35 Bolts as rows.** the AI ships' bolts are drawn by one multimesh per look (`core.bolt_draws`), interpolated between ticks as the nodes were. Check in a `battle` run: bolts leave the muzzles, fly straight and smoothly (no stutter against the hulls), hit flashes still appear where bolts land, the chase camera's larger bolts (`Projectile.visual_scale`) still apply, and nothing is drawn where a bolt was spent. (M4-T37 removed `perf_native_bolt_rows`, so there is no bolt-node run to compare with: the recorded battle in `test_bolt_rows` holds the rows to the nodes' hits.)
- [x] **M4-T35 The AI ships' muzzle flashes.** the lean ships' flashes come from one pool (a multimesh of billboard quads and pooled lights), not a node per muzzle. Check in a `battle` run: a flash pops at the muzzle of every AI shot for about 50 ms, grows and fades as the player's own flashes do, rides with the ship, and lights the nose; no flash lingers on a parked or dead ship.
- [x] **M4-T35 The AI ships' shot sounds.** `AudioDirector.watch_ship` listens to `shot_fired`, which both bolt paths emit (fix round 1). Confirm every AI shot in a `battle` run makes its pulse or raider sound at the muzzle (the AI ships' bolts are always rows since M4-T37 removed `perf_native_bolt_rows`).
- [x] **M4-T21 The low-attention tier.** On by default since T23 (`settings.tier_radius_m` 10 000). AI fighters and capitals more than 10 km from you (`settings.tier_radius_m`) leave
      Jolt and fly as native core rows integrated at 20 Hz from their held command; within 10 km they are promoted back onto
      their bodies with their motion carried over exactly. In a `battle 300` or `500` run (`state tier` shows the rows and the
      handovers): fly toward a far fight: its ships are drawn from their rows beyond 10 km (T23: dots for fighters, the class's
      mesh for capitals) and should come onto their bodies at 10 km with no pop, jump, flicker or stutter, and keep flying as they
      flew; fly away from a fight: the same at 11 km the other way. Ships past 11 km stay on the radar and keep your lock (T23).
      A ship that crosses the line while
      shooting should fire again at once when it is back. Compare with the tier off (`set settings.tier_radius_m 0`).
- [x] **M4-T22 The battle beyond the radius fights.** With the tier on (the default since T23, `settings.tier_radius_m` 10 000), tier fighters think
      three times a second (`settings.tier_brain_hz`) and their shots and the far capitals' guns, beams and missiles are rolled,
      not flown as bolts. In a `battle 500` run, fly into a far fight: the ships you meet at 10 km should be in the middle of a
      fight that went on without you (hurt hulls, ships missing that died out there, wingmen still in their slots), with no
      jump in a hull or a position at the moment they appear; your own bolts fired at a ship just beyond 11 km hit it. Say
      whether a fight met this way feels like the same fight you would have watched up close (a 3 Hz brain flies its attack
      runs a little looser). Far ships also think lean: they ignore rocks, mines, incoming fire and avoidance (they collide with
      nothing out there), so watch for a ship promoted inside or right against a rock at 10 km (a jolt, a hit or an explosion);
      `state tier` should show `brain_period_ticks` 20 (a settings file saved before T22's fix round 2 may hold 4 Hz). Since T23 a
      ship promoted inside a rock is moved clear first (`state tier` counts it as `cleared`), tier ships are drawn and on the
      radar, and a far death flashes. A known limit (fix round 1): a far fight that settles into a steady tail chase scores fewer hits than
      the same chase up close (a Starfury sitting behind a raider at 450 m lands about 73 % of its shots up close, about 30 %
      in the tier); say whether you notice far chases ending slower than near ones. Far missiles can now be shot down by the
      target side's interceptors, and committed rammers ram out of view too.
- [x] **M4-T23 Far ships as dots.** In a `battle 500` or `1000` run (the tier on by default), the fighters beyond 11 km are
      dots from their rows (`state tier`: `proxy_dots`), in their hull's paint, a pixel at least, dimming with distance as the
      near far dots do. Say whether a far fight reads as a fight (moving specks) and whether the dots are too bright, too dim or
      too many next to the stars. Screenshot: `reports/perf/M4-T23_battle_1000_view.png`, `reports/perf/M4-T23_far_fight.png`.
- [x] **M4-T23 Far capitals.** A capital beyond 11 km is drawn as its class's mesh from its row (`proxy_hulls`): at 11 to 20 km
      a carrier is still a hundred pixels or more. Fly toward and away from one through 10 and 11 km: no pop, no flicker and no
      jump at the handover; it should look exactly the same just before and just after (the bench's capitals use the plain box
      look; the station scene's the textured hull). Screenshot: `reports/perf/M4-T23_far_fight.png` (the grey hull ahead).
- [x] **M4-T23 Far deaths.** The level follows the fireball's size on the 3D picture (fix round 1): the full explosion while its
      radius is 8 px or more, a reduced one (no light, a gas puff, no debris) down to 2 px, then a point flash with no node
      (`state tier`: `flashes`) that starts as big and as bright as the fireball it replaces and then fades out with distance. At
      1 080 lines (the default 3D at 0.5 on the 4K panel): a fighter's death is full to about 1.1 km, reduced to 4.3 km, and its
      flash reads to about 17 km; a destroyer's 36 km, 142 km and 570 km; a carrier's 71 km, 284 km and 1 140 km (twice as far at
      2 160 lines). After a battle run's `[bench]` line fly toward a fight and watch fighters die beyond 4 km (a bright point that flares and fades in about half a second)
      and kill a capital (`set targeting.selected "CRUISER 1"` then `kill`, typed after the run's `[bench]` line, M7-T59): within
      tens of km it is still the full explosion.
      Say whether the switches pop (a full or reduced blast handing over to the point) and how bright and how long the point
      should be. Screenshots: `reports/perf/M4-T23_far_fighter_death.png` and `M4-T23_far_capital_flash.png` (a raider at 7.5 km
      and a cruiser at 116 km, each past its switch, with an 8x crop around the flash, `*_crop8x.png`; distances in
      `M4-T23_far_flash_shots.txt`), and `M4-T23_far_capital_death.png` (a carrier at 16 km: the full explosion).
- [x] **M4-T23 Capitals can die.** In `battle` runs capitals can now be destroyed (before T23 a capital at zero hull stayed in
      play): it explodes by the rule above and vanishes, its turrets with it. The bench's capitals are invulnerable during the
      measured window only; once the run has ended (the `[bench]` line) they are mortal (M7-T59), so shoot one down (or
      `set targeting.selected "CRUISER 1"; kill`); say whether a capital simply vanishing after its blast is acceptable until M12's
      break-up.
- [x] **M7-T64 Mines go off.** After a `battle` run's `[bench]` line (`bench battle 300 30`), `state mines` names the nearest
      mine in play (`nearest_m`, its side, whether it is hostile to you; the belt nearest the start is usually your own side's).
      Fly to it (a small dark red sphere, 3 m; it is not in the target list) and shoot it: it goes off whoever's it is
      (`by_shot`). Fly into another (your hull touching it): it goes off, yours or the enemy's (`by_touch`; `god on` first, a
      blast takes 200 of your 300 hull). Hover 30 m from one of your own side's without touching it: it stays; an enemy one goes
      off on you within 50 m as before (`by_trigger`). A blast sets off the mines it reaches (`by_blast`). Say whether the mines
      are easy enough to see and hit.
- [x] **M4-T23 A capital promoted near a rock.** A ship coming back from the tier inside a rock or a mine is moved out by the
      shortest way (a capital by its hull box): watch a carrier promoted at 10 km next to a rock field for a visible jump.
- [x] **M4-T23 The radar with the tier.** At `battle 1000` the radar holds about a thousand contacts again (the tier's ships
      within 25 km and its broadcasting allies); check it stays readable and that selecting a far ship by `target_next` works
      and holds while it is promoted and demoted.
- [x] **M4-T38 Anti-aliasing, the default.** `settings.anti_aliasing` is `smaa` now (it was no anti-aliasing). Compare the sheets in
      `reports/perf/m4-t38_compare/pairs/` (each the same frozen `battle` 300 frame in all six modes): `edges_2160.png` and
      `edges_1080.png` (a wing and a rock edge), `hull_detail_2160.png` and `hull_detail_1080.png` (struts, panel lines, the small
      parts), `stars_2160.png` and `far_dots_2160.png` (stars and small far objects must stay crisp single points), and
      `edges_native.png`, `hull_detail_native.png`, `stars_native.png` with the 3D at the 6K window's own size (taken through X11 before M4-T41; the game's window is now the 4K panel). Then fly the
      sandbox with `aa smaa`, `aa fxaa`, `aa msaa_4x` and `aa off`: say which you want as the default.
- [x] **M4-T38 TAA in motion.** `aa taa`, then fly a `battle 300` run with hard turns: the stars and the nebula must stay steady and
      bright through a turn (no dimming, no trails; a measured softening: a star's brightest pixel fell from 0.59 to 0.45 of white
      on a turn under TAA, the light kept but spread, so say if the stars read soft), hull edges smooth, and a fast fighter crossing the view must leave no ghost.
      Bolts: under TAA they draw opaque (so they carry their own motion) and soften a little; check they read as bolts at 100 to 1 000
      m, and that no bolt flashes from somewhere else when it appears. Running lights of far ships may soften; far dots carry only the
      camera's turn, not their own motion, so a fast far dot may dim. Beams, missiles and hit flashes stay transparent (not measured). The sheet
      `reports/perf/m4-t38_compare/pairs/moving_2160.png` (no AA, SMAA, TAA, the live fight) shows what the agent saw.
- [x] **M4-T38 TAA with motion blur.** `aa taa` and `blur on`: a hard turn smears the stars once (the blur), not twice; a still
      camera leaves the sky sharp.
- [x] **M4-T41 The Wayland window.** The game now opens through Godot's Wayland display driver (it falls back to X11 when there
      is no Wayland session). Fullscreen should fill the panel at its own 3840x2160 (`get render.window`, `get render.display`)
      and look as sharp as before. Windowed, GNOME gives Godot no server-side title bar, so check that the window still has a
      usable title bar and can be moved and resized (libdecor draws it if installed). Say if anything about the window, the
      mouse, the pad or alt-tab behaves differently from before.
- [x] **M4-T40 Upscaling, the default.** `settings.upscaler` is `native` (the 3D at the window's own size, as since T36), because
      FSR 2.2 measured dearer than native on this card. Compare the sheets in `reports/perf/m4-t40_compare/pairs/` (each the same
      frozen `battle` 300 frame in the 6K X11 window before M4-T41, twelve upscaler and preset turns): `edges.png`, `hull_detail.png`, `stars.png`,
      `far_dots.png` and `hud_text.png` (the HUD must be equally sharp in every turn). Then fly the sandbox with `upscale fsr1 quality`
      and `upscale native`: FSR 1.0 Quality costs about 1.4 ms less GPU at 6K, but the FPS gain is a few percent (+3 to +5 % in
      the agent's live round; the frame is CPU-bound); say if it looks as good as native, in which case it could be the default for
      a large window.
- [x] **M4-T40 FSR 2.2 in motion.** `upscale fsr2 quality`, then a `battle 300` run with hard turns and fighters crossing close: no
      ghost behind a fast fighter, the stars steady through a turn, bolts still crisp at a distance (a sub-pixel point moving fast
      at half scale kept its light in a GPU measure but spread it, its brightest pixel 0.25 to 0.39 of white, so far bolts may read
      soft at `performance` and below). `aa` must say
      the anti-aliasing is held off, and `upscale native` must bring it back. If the ghosting is unacceptable, say so: FSR 3.1's
      upscaler in the native library is the fallback (Q60). The live sheets `moving_hull.png`, `moving_rocks.png` and
      `moving_left.png` (native, bilinear and FSR 1.0 Quality, FSR 2.2 Quality, Performance and Ultra Performance, each a different
      moment of the live fight) show what the agent saw: no ghosting, stars soft at Ultra Performance.
- [x] **M4-T40 Low presets.** `upscale fsr1 ultra_performance` and `upscale fsr2 ultra_performance` (a third of the lines, for weaker
      GPUs): the stars and far dots enlarge into soft blobs; say whether that is acceptable for a low setting.
- [x] **M4-T25 The 60 FPS bar at the screen (Q52).** The bar is yours to judge: 60 FPS at the screen with vsync on, fullscreen at the
      panel's 3840x2160. Fly `bench typical 58`, `bench battle 300`, `bench battle 500` and `bench battle 1000` (each with a long
      window, e.g. `bench battle 500 300`) and say where the picture stops being smooth. The agent measured with vsync off: the
      average over 60 FPS at every count (66 to 71 at 1 000), the 1 % low about 60 to 600 ships and 40 to 51 from 800. Through
      Wayland Godot keeps vsync on whatever the setting says and paces frames to at most about 145 FPS; say if anything feels
      different from X11 (`--display-driver x11` runs the old path).
- [x] **M4-T30d Every other hull textured (AC7, Q44).** T30d merged on the agent's judgement; the sheets wait for your eye. Open
      `reports/perf/m4-t30d_sheets/`: the raider fighter (8 to 600 m), the nav buoy, the raider and Starfury break-up chunks, the
      cruiser, destroyer and carrier (300 m to 8 km), the B5 station (3, 8 and 20 km), and the Starfury's fine against coarse LOD
      sheets (Q45: the agent picked one; you may reverse it). Say which need a fix round.

# Play-testing M5 (Missions and Front End)

How to start and what is new come first; everything for you to judge is in one list at the end, "M5 acceptance checklist".

## Start and the menus

```
.tools/godot/godot --path .                                  # the start screen
.tools/godot/godot --path . -- --scenario=ship_showcase   # straight into a scene, as scripts and tests start
```

- **Start screen:** New game (Civilian escort, then the sandbox scenes), Load game (greyed out), Free flight (encounters on
  or off), Settings, Quit. A loading screen shows while the scene builds its pools.
- **Menus on the pad:** D-pad or left stick moves, A accepts, B goes back a page. Arrow keys, Enter, Esc and the mouse work too.
- **Settings:** Gameplay, Controls, Camera & HUD, Video, Audio. A changed row shows `*` until Apply; Revert and Defaults undo.
  Controls picks a profile and rebinds: choose an action, then press the button, stick direction, key or mouse button for it
  (B, Esc or 6 s cancels); a refused binding says why. Audio has four volumes: master, effects, menus, radio.
- **In flight, Start** pauses and opens Resume, Restart, Settings, Quit to menu, with the pad's bindings bottom left and the
  mission's objectives on the right. Behind it the camera circles your ship (`settings.pause_backdrop`).
- **Debrief:** after a mission, the result with why, the objectives, time, kills and assists, wing losses, shots and hits.
  Retry flies the same mission and seed again; Front end goes back to the start screen.

## Civilian escort (M5-T30; replaced Buoy defense)

Start the game windowed (`.tools/godot/godot --path .`), choose **New game**, then **Civilian escort**. The briefing shows under
the list while it is focused. Each start from the menu draws a new seed, and with it a different civilian ship (any of the nine hulls;
**Retry** on the debrief keeps the ship). From the console, `play civilian_escort <seed>` picks the seed (seed 5 is the Skylark).

- **The intro.** The mission opens on the civilian beside NAV ALPHA with the belt somewhere ahead, then cuts to you, ALPHA 2 and ALPHA 3
  coasting past the camera. The civilian's master hails over the fly-past; Control briefs once the camera is back (the cargo is sensitive and
  must get through, the escort is a show of force, then the tasking; M8-T26), with your
  controls held until "the flight is yours". **A** or **Start** skips one shot; holding **X** (keyboard Tab or Mouse 4) for 2 s
  skips the whole opening, intro and briefing, to the hand-over (M7-T54; `HOLD X / SHIFT / MOUSE 4: SKIP` and its bar show while
  it can).
- **The crossing (H, changed 2026-11-21).** The civilian flies to NAV BETA, 60 km out (45 and 30 before), at up to 120 m/s,
  through four fields of rock: a pocket after the 25 % mark, the belt across the middle (24 km across, 12 km deep), a pocket
  at the 75 % mark and one on the last leg, each with a clear lane along the route. Its route ends 2 km past the 75 % mark,
  in the third field: it waits there if need be and flies the last 12 km only once the third wave has jumped in, so it
  cannot be at NAV BETA before that wave is fought. In a scripted fought run it arrives about 100 s after the third wave is
  beaten and the run takes about 17.5 minutes. Say if the wait in the rocks (when you are slow with the second wave) and
  the last leg feel right; the distances are data (`data/scenarios/civilian_escort.json`, the marks in the mission script).
  The second wave waits 60 s after the first is down, the third 30 s. The waypoint marks the civilian. Three raider waves jump in 6 to 12 km off it as it passes
  25 % (6 raiders, before the belt), 50 % (8, inside it) and 75 % (10, past it; M8-T08); a later wave also waits until the one
  before is down and 30 s have passed (M7-T54). A fought run now takes about 12 minutes (it was 6 to 8 with waves of 3, 4
  and 6), and the civilian is often at NAV BETA before the last wave comes. Each wave rides in docked on a raider strike
  carrier (`RAIDER CARRIER 1` to `3`, M8-T08): its jump point opens, it comes out with its raiders on its cradles, launches
  them once clear and hangs back; raiders that go home to it (3 left of a wave, or one under 20 % hull) count as down, and
  it then flees (its drive needs 240 s after the jump in, and there is no gate here, so it runs until then: it can be
  caught). Attacked, the civilian runs (an Earth Alliance ship towards
  you or a wingman, others straight away) and turns back onto its route a few seconds after the raiders are gone or dead.
- **Objectives.** The objectives list of the target menu shows NAV BETA for the escort (pick it for a waypoint), and a
  civilian chased off after it has arrived flies back to its route's end (M8-T08, from the play-test of 2026-11-19).
  Escort the civilian to NAV BETA (done when it has flown its route to the end, 1 km short of the buoy, and
  every raider is down or gone home; failed if it is destroyed) and, optional, bring ALPHA 2 and ALPHA 3 home (two wingmen
  since M8-T08) and destroy a raider carrier. Losing yourself also ends it. A last line, then the debrief. From the
  hand-over the civilian's name and hull show top right under the objectives, as a bar that turns amber then red as it drops and
  reads `LOST` when it is destroyed (M7-T54; `get mission.hull_bars`).
- **Console shortcuts.** `mission goto wave_one` (or `wave_two`, `wave_three`) skips ahead: the civilian is placed at the step's
  point and skipped waves leave no raider; `kill all` destroys every raider in play; `kill player` loses you; `mission skip`
  fast-forwards the step; `mission journal` lists what happened. `ai "<civilian name>"` shows whether it flies its route
  (`follow_path`) or runs (`retreat`).

## Target menu (M5-T25)

Fly the dogfight (`play dogfight`, or **New game**, **Dogfight**) and a big battle (`bench battle 300 120` in the console).

```
B / Mouse 2 (tap)    the nearest enemy; tap again for the 2nd nearest; again for the nearest
B / Mouse 2 (hold)   the game pauses and the target menu opens at the left; it stays open when you let go
Left stick           points at a slice (centred, the highlight stays; M7-T37); arrow keys and moving the mouse do the same
A / Enter / Mouse 1  open the category, or pick the entry
B / Backspace / Mouse 2   back to the categories; from the categories, close and resume
Start / Esc          close it and open the pause menu
Wheel                cycles through every target, as before
```

The categories, clockwise from the top: **Enemies**, **Allies**, **Civilian**, **Unknown**, **Navigation**, **Objectives**. Each
opens a ring of its nearest eight with **NONE** straight down (keys 1-9 pick by place). A ship you pick becomes the target and the game resumes.
- [ ] **(H) Launch base in Allies (2026-11-20):** in free flight with encounters on (you launch from Babylon 5) spawn a crowd of
      allies (`spawn ally` a dozen times; the pool is the encounters'): ALLIES still lists BABYLON 5, first at the top, and holds eight ships and NONE; the labels of a full ring
      still read. In the civilian escort (no launch base) nothing is pinned. A beacon
or an objective becomes the waypoint (the diamond in the view, and a diamond round its dot on the radar); your target stays as it
was. NONE clears the target or the waypoint. A mission that sets its waypoint after your pick takes it back.

A contact more than 5 km away with no transponder is **unknown**: a grey dot on the radar, listed under Unknown with no name, and
`UNKNOWN` in grey if you target it. Inside 5 km it gets its colour and name. Allies, civilians and buoys broadcast and are always
known.

**The preview panel (M5-T43).** On a category's ring, the highlighted entry shows at the right: its hull as a slowly turning
green wireframe (only the near side's lines), its name in the IFF colour, class and faction, a hull bar, range and closing
speed (`+` closing). A Bokmai adds its cargo pods, a buoy and an objective have no hull bar, an unknown contact shows `NO ID`
and nothing about what it is, and a ship attacking you is flagged `ATTACKING YOU`. `play ship_showcase` has every civilian
hull parked (the line-up, M10-T64); `targetmenu highlight "saturn 8 tanker"` points at an entry without picking it and `state target_preview` shows the panel.

From the console: `targetmenu open`, `targetmenu pick enemies`, `targetmenu pick 1` (an entry in page order, 0 at the top, clockwise) or
`targetmenu pick "raider 2"`, `targetmenu back`, `targetmenu close`; `state target_menu` shows it.

## Comms menu (M5-T46)

D-pad Right (or F) opens a ring like the target menu's: the game pauses and the view blurs behind it. WING ORDERS lists ATTACK
(my target), FORM ON ME, ENGAGE (at will), COVER ME, DOCK (M8-T06, only while a home dock is in range), FORM UP and HOLD POSITION
(M8-T19), one equal slice each, clockwise from the top (M8-T24). The left stick (arrow keys, mouse) points and A sends; keys 1 to N
send the entry in that place at once; the D-pad does nothing; B or F closes it, Start hands over to the pause menu. There
is no timeout. Closed, keys 1 to 4 still give the orders directly. Console: `commsmenu open`, `commsmenu pick "form on me"`,
`state comms_menu`.

**Babylon 5's commands (M8-T34).** `play station_dock`, select BABYLON 5 (the wheel, or the target menu's ALLIES ring) and open the comms
menu: its first ring is BABYLON 5 with LAUNCH WING (a second ring: Alpha, Beta, Delta, Zeta, All), RECALL, DEFENSE GRID, FIRE
SUPPORT, SHELTER and SITREP; keys 1-6 pick. Control answers each on the comms panel.
See the M8 acceptance checklist ("Radial menus and Babylon 5's commands") for what to judge.
Console: `stationcmd <launch|recall|grid|support|shelter|sitrep>`, `state station_cmd`.

## Free-flight encounters (M5-T17)

**Free flight** with **Encounters: on**. About every one to three minutes one of three things happens: a raid (2 to 6 raiders
jump in 6 to 12 km out and attack you, or a civilian if one is near), an Earth Alliance patrol (2, 4 or 6 Starfuries passing
0.5 to 5 km off) or civilian traffic (1 to 3 hulls passing 2 to 10 km off). Patrols and traffic come in from 26 to 30 km and
leave past 40 km. To see one now: `encounters force raid` (or `patrol`, `traffic`); `encounters next` takes the next scheduled
one; `state encounters` shows the schedule; `encounters clear` sends every encounter ship home.

## Civilian ships, turrets and the belt

- `play ship_showcase` (or **New game**, **Ship line-up**): every finalized hull parked and held still beside Babylon 5, a row
  per faction in alphabetical order, each with its civilians nearest you and its military behind (the two Bokmai, one with three pods
  and one with none, in the Brakiri row). `goto "EARTH ALLIANCE MILITARY"` (nav buoys
  name each row's head and its civilian/military seam) and fly down the rows. `set settings.texture_detail low` and `high` switch every ship's surface detail live (Settings, Video, "Ship
  texture detail"); `set settings.hull_sheen 0` shows the old flat paint.
- Civilians carry no guns of their own but have light turrets, which fire only at ships that attacked them or a civilian or
  ally within 2 km. The showcase starts with no raiders (its hulls sit 1.8 km ahead: fly up to them); `spawn raider ai
  1500` sends one in and every hull runs (M7-T55), to Babylon 5 or, for the Earth Alliance ones, behind you. In free flight a
  raid drawn for a civilian goes for one on the station's run (`encounters force raid` until one does, or fly the escort).
  Babylon 5 is a neutral port: any civilian (Earth Alliance, Narn, Centauri, Brakiri) within 20 km of it runs round to its
  far side; an Earth Alliance civilian also runs towards the nearest Earth Alliance ship (behind it when that is a fighter)
  when that is nearer. Under the station's guns (within 1 km of it) a civilian keeps to its lane; others run together, and a
  fleeing civilian sets its people within 5 km running. Its turrets keep firing while it runs.
- `play belt_showcase`: the asteroid belt by itself. The rocks stop bolts and ships; a scrape costs little, a head-on hit a lot.

## Sounds (M5-T18, T19, T37)

`sfx pulse_fire`, `sfx raider_fire`, `sfx hit_hull`, `sfx main_burst`, `sfx rcs_burst` play one sound at your ship. In flight
each main pod and each cluster of RCS jets sounds where it sits on the hull while it fires; other ships' pods are heard within
1.5 km (`settings.engine_voice_cap` limits how many at once). Gun flashes beyond 2.5 km and shots beyond 3 km are not played.

## New settings and commands (M5)

| Setting | Default | What |
|---|---|---|
| `skip_front_end` | false | launch straight into the scenario setting's scene |
| `encounters`, `encounter_interval_s`, `encounter_max_ships` | true, 120, 24 | free-flight encounters |
| `master_volume`, `sfx_volume`, `ui_volume`, `comms_volume` | | the four audio buses |
| `engine_voice_cap` | 24 | engine sounds playing at once |
| `target_hold_s` | 0.35 | how long B is held for the target menu |
| `target_menu_blur` | 0.35 | the focus pull behind the radial menus (0 is off) |
| `pause_backdrop`, `pause_backdrop_loop_s` | true, 30 | the camera behind the pause menu |
| `texture_detail` | high | ship surface detail |
| `hull_sheen`, `ambient_level` | 0.25, 0.1 | the hulls' clear coat; light on shadow sides |

Commands: `menu`, `play <scenario> [seed]`, `retry`, `mission [status|skip|goto <step>|objectives|journal]`, `encounters ...`,
`targetmenu ...`, `commsmenu ...`, `pausemenu [on|off]`. Providers: `game`, `mission`, `dialog`, `debrief`, `encounters`,
`belts`, `pause_menu`, `target_menu`, `comms_menu`, `target_preview`. `info.md` lists every command and provider.

## M5 acceptance checklist (AC18, the (H) criteria)

**Accepted by the maintainer 2026-11-17** (every item below passed; the last fixes were in M7-T54 to M7-T56 and M7-T59).

Everything automated is recorded in the acceptance table of `docs/milestones/m5-mission-framework-and-front-end.md`. These need
you, a pad and your ears. The agent's screenshots are under `references/screenshots/` (the folder is named with each item);
T20's own, taken at the end on the RX 6950 XT, are in `references/screenshots/T20 acceptance/`.

**Start screen, menus and settings**

- [x] **T45 Start screen** (`T45 start screen/`): only New game, Load game (greyed out, the D-pad skips it; is the greyed look
      clear?), Free flight, Settings and Quit, with no pad diagram and no side panel. New game lists Civilian escort, then
      Combat sandbox, Dogfight, Instructor route and Civilian ships; the highlighted one's text under the list reads well.
- [x] **T45 Settings groups:** Gameplay, Controls, Camera & HUD, Video, Audio, the same from the start screen and from the
      pause menu. Controls holds the profiles and rebinding (with the pad diagram) and ends with "Sensitivity and
      deadzones..." for invert pitch, deadzones and mouse speeds: is that row where you would look for them?
- [x] **T02 to T04 On the pad alone:** every screen can be reached and left with the D-pad, A and B; a rebind takes the next
      press and nothing else happens; the pad diagram's legend follows the rebind; the four volumes each change what they say.
- [x] **T01 Loading and T09 debrief:** the loading screen shows and goes; the debrief comes about 3 s after the mission ends
      (not too soon, not too late); A held from the fight does not pick Retry by accident.
- [x] **T42 Pause backdrop** (`T42 pause backdrop/`; `pausemenu on`): behind the pause menu the camera drifts in a slow
      figure 8 around your ship (about 30 s a loop, `settings.pause_backdrop_loop_s`) and the flight HUD steps aside;
      Settings keeps it going; Resume puts the view back as you left it, in chase and in cockpit;
      `settings.pause_backdrop off` gives the frozen frame. Does the ship read on the right, or do the panels hide too much?
      Keep the figure 8, or try a plain orbit or fixed beauty angles?

**Civilian escort** (`T30 civilian escort/`)

- [x] **The intro** reads well: the civilian at the buoy, the wing passing close, the lines readable in their time on screen;
      A or Start skips a shot; holding X (Tab, Mouse 4) skips the whole opening to the hand-over, with the prompt and its bar
      readable over the letterbox (M7-T54).
- [x] **The pacing:** the whole mission takes about 6 to 8 minutes when you fight each wave (Q40, M7-T54: about 7 min with seed
      3 in the test); the last wave no longer comes too soon, and no wave comes too late.
- [x] **The civilian's hull bar** (M7-T54) reads top right under the objectives in the chase view and the cockpit, its name and
      hull %, amber and red as it drops, `LOST` when destroyed.
- [x] **The civilian** runs when attacked and comes back to its route; a Saturn 8 gets through the belt without hitting rocks;
      a fragile hull (the Skylark, `play civilian_escort 5`) can survive three waves with a fair escort.
- [x] **The lines** read as people, with the civilian's name filled in; the last line before the debrief is heard out.
- [x] **The endings:** losing the civilian, losing yourself and winning each end where you expect, with the right debrief.

**Target menu, preview and focus pull**

- [x] **T25 The ring** (`T25 target menu/`) reads at 1080 lines and at 4K: the category names, the ship names and ranges,
      the highlight.
- [x] **T25 Pause and resume** mid-fight feel right, and nothing fires, turns or retargets as the game comes back.
- [x] **T25 The hold:** 0.35 s is right (`set settings.target_hold_s 0.5` to try another).
- [x] **T25 The tap:** nearest, 2nd nearest, nearest. With no identified enemy it takes the nearest unknown contact: wanted?
- [x] **T25 Unknown contacts:** the grey reads against the radar; a contact turning unknown again when it opens past 5 km is
      acceptable (the selected target keeps its name).
- [x] **T25 Navigation and Objectives:** the waypoint diamond and its radar mark are easy to find; the ship keeps facing its target.
- [x] **T25 Keyboard and mouse:** arrows (left or right alone take the upper slice), the mouse's direction, Enter, Backspace.
- [x] **T43 The preview panel** (`T43 target preview/`): the wireframes read as the ships (a raider, a Starfury, a Saturn 8,
      a Bokmai with its pods), with no far-side lines and no flat-panel diagonals; the dense spots are acceptable or want
      fewer lines; the turn's speed and angle; a long hull end-on is not too small; it reads at 1080 lines and at 4K; the
      class names; `NO ID` for an unknown contact; `ATTACKING YOU` on the raider that is on you. The first time a hull is
      highlighted its outline shows at once and its inner lines a moment later (up to 0.2 s for a Saturn 8).
- [x] **T44 The focus pull** (`T44 focus pull/`): the view and HUD ease out of focus in 0.2 s and back in 0.2 s; the ring and
      the preview are the only sharp things; the strength at 0.35 (`set settings.target_menu_blur 0.6` for more, 0 is off).

**Comms menu** (`T46 radial comms/`)

- [x] **T46 The ring with a real stick:** pointing and A feel right; the pause while it is open suits giving orders in a
      dogfight; the labels' wording (ATTACK / my target, FORM ON ME, ENGAGE / at will, COVER ME).
- [x] **T06 Subtitles:** the callsign and line at the bottom read in cockpit and chase views and during the cinematic; the
      radio squelch before and after a line is at the right level.

**Civilian ships and turrets** (`ship_showcase`; `T40 seams/`, `Civilian colours and hull sheen/`, `M5 civilian ships review/`)

- [x] **T12 to T15, T22, T27 The nine hulls** look like their ships: the Saturn 3 (its added engine section and raised pod
      stack, Q20, Q23), the Saturn 4 and 8 transports and tankers, the Skylark (sand), the Narn transport (dark green; which
      way is up), the Centauri Brezebel (dark violet), the Brakiri Bokmai (pale pods on the olive frame, 0 to 3 pods).
- [x] **T39 Colours and sheen:** approved 2026-11-08; look once more in play. A saved `ambient_level` overrides the new 0.1.
- [x] **T40 Surfaces at `high` and `low`:** each hull's seams, hatches and plating match its references at `high`; `low`
      keeps the major lines and is acceptable for a low setting.
- [x] **T21 Turrets:** the turret model on every hull, its turn and lift, the Saturns' flank turrets on their posts at the
      disc rim; at high elevation the barrels' roots may show through the dome; `turret_fire`'s level and feel.
- [x] **T16 Civilians in a fight:** how the fleeing reads (to shelter, in groups, the panic spreading); the Saturn 8s' slow
      turns (about 1 degree a second in pitch); the balance (a lone fleeing Saturn rarely beats two raiders and never three;
      it survives by reaching shelter, accepted 2026-11-16 in M7-T55; hulls of 380 to 715, since M7-T16); the engine glows.
- [x] **Q33 The blind spot:** only a narrow cone straight behind each Saturn is hidden from its turrets. Keep it, or widen it?

**Encounters** (free flight, encounters on)

- [x] **T17 Pacing and mix:** an event every 1 to 3 minutes; raids, patrols and traffic in a mix that feels alive, not busy.
- [x] **T17 Arrivals:** raids read when they jump in at 6 to 12 km; patrols and traffic come over the radar's edge naturally;
      the civilians' 15 km transponder shows nothing odd on the radar rim.

**The belt** (`T29 asteroid belt/`, `T29 asteroid shapes/`; `play belt_showcase`)

- [x] **T29 The rocks** from 2 km and 10 km and close up: shapes (the peanut changed after your approval), sizes, how sparse.
- [x] **T41 Scrapes:** grazing a rock costs a little hull, a head-on hit a lot; neither feels unfair.

**Sounds, by ear**

- [x] **T18 Guns and impacts:** the Starfury's and the raider's guns (character, level, the slight pitch change shot to shot)
      and the hull hit, against the written reference in `docs/design-references.md` ("Combat sounds").
- [x] **T19 Engines:** each pod and RCS cluster heard from its place on the ship; levels (four pods about as loud as a held
      shot); other ships' engines within 1.5 km.
- [x] **T37 At scale** (`bench battle 300 120`): near you shots, flashes and engines are as before; distant fights no longer
      thin out the near sounds.
- [x] **T02 Menu sounds:** move, accept and back are audible and not tiring.


# Play-testing M6 (Epsilon Space at True Scale)

How to get to each new thing comes first; everything for you to judge is in the list at the end, "M6 acceptance checklist". The
design is `docs/architecture.md` §19. Screenshots the agents took are under `references/screenshots/` in folders named for each
task (`M6-T09 start/`, `M6-T10 scaled space/`, `M6-T11 planet/`, `M6-T12 sun/`, `M6-T15 far/`, `M6-T19 vortex/`).

## Start

```
.tools/godot/godot --path .                                   # start screen; Free flight or New game
.tools/godot/godot --path . -- --scenario=free_flight          # straight into free flight at a seeded epoch
```

Every scenario now starts beside the Babylon 5 stand-in on its real orbit round Epsilon III, 6 to 12 km from it, with the planet in
view and a start epoch (free flight picks a lit one from the run's seed; `play free_flight 7` repeats seed 7). The station is
a look-only stand-in with no collision until M7. The jumpgate stands 50 km from the station on the same orbit.

## What is new to fly

- **The HUD's reference.** `REF <name>  <range>  <closing>` in the corner names what your speed is read against: the station or the
  gate near them, else the planet. Near the planet (or within one radius of its surface) `ALT <km>` shows under it. Your speed,
  the velocity marker and the drift sphere are all against the reference, so the number jumps when it changes; the name says why.
- **Assist and brake under gravity.** Gravity is felt only inside Epsilon III's zone (about 18 300 km from its centre; the station
  at 27 500 km is outside it). Against a place, the brake stops you against it. Against the planet, holding the brake settles you
  into the circular orbit at your altitude (an orbit, not a stop against the planet); thrust prograde to climb, retrograde to fall.
  Hit the planet or drop below the top of its atmosphere (100 km) and the ship is destroyed, `god` or not.
- **Speed.** The velocity rebase is on: past 2 000 m/s against the frame the world is re-based under you with no visible change;
  `state world` shows `boosts`, `origin_velocity` and `riding`.
- **The gate.** Fly within 10 km of it, target it (`gate target`), and within 2 km the HUD offers `HOLD X / SHIFT / MOUSE 4: JUMP`; holding it for 2 s flies the jump (M7-T27; a short
  cinematic out through the orange vortex and back through the blue one).

## Console for M6 (all in `info.md`)

```
frame orbit 400            anchor the world on a free-falling 400 km circular orbit of Epsilon III (frame orbit 400 epsilon_iii)
frame orbit 400 dusk       the same, on the terminator heading into night (day, the default; night; dawn; or degrees from noon)
frame rail babylon5        back onto the station's rail (no pull); frame status shows the anchor
state reference            what you are reading speed against; reference auto | babylon5 | jumpgate | epsilon_iii sets it
boost 2500 0 0 / ride      a velocity rebase by hand / back onto the anchor (nothing should move on screen)
scaled epoch 6             look at the system 6 hours later (the sun and the planet's phase move; the key light follows)
scaled hide | show         the far bodies off or on, to compare; state scaled shows sizes and the key light's factor
far station                take the stand-in away or put it back; far view gate 500 / far view station 500 hold the camera 500 km out
far off                    end a far view; state far shows each prop's draw path and size on screen
gate view reference        the pose of the reference still; gate view front|three_quarter|close|tip|run_in|side|behind|off
gate open arrival 20       the gate's blue vortex for 20 s; gate open departure 1 the orange one for 1 s; gate close
vortex open arrival 300    a stand-alone point 300 m in radius ahead of you; vortex view holds the camera on it; vortex close
state system               the bodies, the places, the epoch and where the scenario put you
```

## M6 acceptance checklist (AC12, the (H) criteria)

**Accepted by the maintainer 2026-11-17** (every item below passed; the last fixes were in M7-T59, T66-T68, T71-T73 and T75).

Everything automated is recorded in the acceptance table of `docs/milestones/m6-epsilon-space-at-true-scale.md`. These need you.
GPU numbers are the agents' (RX 6950 XT); a hidden window stops being drawn on this desktop, so the frame rates marked (visible)
want a window you can see.

**The start**

- [x] **Free flight, T09 Start view** (`M6-T09 start/`): the planet is ahead over the ship and the station's stand-in is front
      right, REF reads BABYLON 5 at about 8 km. For a few seeds (`play free_flight 1`, `2`, `3`) the planet is at least half lit and
      in view; for the fixed epochs (sandbox, dogfight, instructor's route, escort) the start suits each scene.
- [x] **Station and gate in place:** the stand-in sits where the scenario's `at` puts it and is not odd to see without collision;
      the gate is 50 km off, facing the station, and seen as a faint point from the start.

**The planet and the sun** (`M6-T11 planet/`, `M6-T12 sun/`, `M6-T10 scaled space/`)

- [x] **Epsilon III's look:** rust and tan, strong relief, no oceans, faint wisps, a hard terminator, a faint warm limb (not
      blue). The agent's note: a little pink and pale beside the description; the surface's brightness in full sun (1.5) and the
      haze strength (0.012) are look choices.
- [x] **Against the still:** `references/Epsilon III planet.png` is **not on the agent's machine**, so the side-by-side panel
      (`compare_with_still.png`) is a placeholder. Put the still back and check the planet against it (the generator's `look_sheet`
      does the panel).
- [x] **The limb and terminator from orbit** (`frame orbit 400`, then `scaled epoch 0|6|12`): the limb is round, the lit limb glows,
      the night limb does not, the night side is near black with no lights.
- [x] **From 1 000 km up** (`frame orbit 1000`) the planet fills the view and the map reads; from 400 km straight down it is soft
      (4 096 texels round). Acceptable?
- [x] **The sun:** a white core with the orange in the limb and corona (brightness 2.4, corona 0.25 of the disc, limb darkening
      0.7), the lens flare on it. The add-on's large flat halo (about 185 px) round the star: keep or remove?
- [x] **Going behind the planet** (`scaled epoch` until the star meets the limb): the key light and the flare fade smoothly, the
      eclipse is dark, nothing pops.
- [x] **After a rebase** (`rebase 4000 0 0`, `boost 2500 0 0`): the planet and sun do not move or flicker.

**Flying under gravity**

- [x] **Hold an orbit:** `frame orbit 400`, assist on, hold the brake: the speed reads about 0, REF is EPSILON III with `ALT` near
      400 km, and the ship stays in a circular orbit.
- [x] **Assist and brake feel:** prograde and retrograde burns, climbing, falling and the brake settling you into the circle feel
      right; the speed jump when REF changes (station to planet) is understood from the name.
- [x] **HUD layout:** the long `REF` line and the `ALT` line in the chase view's corner and the cockpit view are readable and do not
      cover anything (the REF line wraps onto a second line, name above distance and speed, clear of the DRIFT sphere).
- [x] **The station's reference range:** 1 000 km (`settings.reference_place_range_km`) is right for REF to stay on the station.
- [x] **Falling bolts:** a bolt fired near the planet visibly curves (fire horizontally from 400 km up); debris falls too.
- [x] **Planet impact:** diving into the atmosphere destroys the ship even with `god on`; the death reads as intended.
- [x] **A dogfight across several velocity rebases** (`play dogfight`, then `boost 2500 0 0` or fly past 2 000 m/s): nothing is seen to
      jump, bolts stay beside the ship, the HUD marks stay on their targets.

**Far things**

- [x] **Far dots** (`far view gate 100|250|500|1000`, `far view station 500|1000`): the gate and the station keep their look to the
      hand-off (about 248 km and 709 km), the cross-fade into a dot shows no pop, and the dot's brightness is acceptable
      (the gate at 1 000 km is a faint point by M4's rule; keep it, or add a floor?). The station's far frames were not captured by
      the agent. Check from the planet's far side too (the planet is a dot past about 841 000 km).
- [x] **Station range:** the stand-in broadcasting to 1 000 km is right, or wants more.

**The jumpgate and its vortex** (`M6-T19 vortex/`, `gate view reference`)

- [x] **The side-by-side with the reference still** (`acceptance_jumpgate_png.png`): you accepted round 6 on 2026-11-12; look once
      more in play from the reference pose, arrival and departure.
- [x] **The sequence:** lamps flash along the arms, the centre flash, the funnel unfolds, open, folds back, the white closing flash
      (`gate open departure 1`, then `gate open arrival 1`); the swirl turns clockwise and inward for a departure, counter-clockwise
      and outward for an arrival.
- [x] **From the side and the tip:** the base glows white from behind and the side; from the tip the near wall covers the dark base.
- [x] **The player's jump:** `HOLD X / SHIFT / MOUSE 4: JUMP` within 2 km of the gate (M7-T28; it was 10 km in M6); the autopilot, the shots, the flash and fade, back out
      through the blue vortex with control returned after 3 s or 500 m.
- [x] **Raiders and open points:** an encounter raid (`encounters force raid`) comes out of a vortex sized to the ship, not a flash.
- [x] **Frame rates** (visible window): the vortex open from close up and from the reference pose at the display's rate; free flight
      with the planet, sun and gate in view; `state render` shows `forward_plus`, fps, draw calls and VRAM.
- [x] **T20, detail by distance:** `vortex open arrival 300`, then `vortex lod 0` to `vortex lod 6` (and `auto`): each level looks right
      and the blends between them show no pop as you back away (hairs first, then patches and wisps, then cloud, down to a soft
      disc under 4 px); the centre flash keeps its timing at every level.
- [x] **T20, mass arrivals (AC13):** `bench battle 1000` (a window, `vortex view` to follow): every ship comes out of a jump point,
      groups within 600 m share one, 100 points to a wave, waves about 10 s apart (a point's life plus 1.5 s), the player's fight
      first. Capitals open their own point sized by cross-section (a carrier's mouth is not 2.5 km). `arrive=placed` is the
      comparison. Frame rate with 100 points forming on your GPU in a visible window (the agents' numbers are in the milestone file).
- [x] **T20, far points:** a stand-alone point beyond the 50 km far plane is not drawn at all (no far stand-in yet); say if that matters.

**Ships in the vortex (T22) and who may open a point (T23)** (`M6-T22 ship transit/`, `M6-T23 jump capability/`)

- [x] **T22, shrink and grow:** `transit depart gate fighter follow`, then `transit arrive gate capital follow` (and `point` for
      ship-made points): the ship flies down the funnel shrinking into the black ring and vanishes in a white flash; an arrival comes
      out of the ring in a flash, small, and grows to full size by the mouth. A capital shrinks more than a fighter. It stays
      targetable and can be hit while scaled.
- [x] **T22, the player's jump:** `HOLD X / SHIFT / MOUSE 4: JUMP` from any view (chase, cockpit): the camera cuts to an outside shot that follows
      the ship down the funnel to the ring's flash, fades, and on the way back shows it come out and grow before handing control
      back. Say if the flash is too bright close up.
- [x] **T23, a fighter cannot open a point:** `transit arrive point fighter` is a debug point held by nothing; in play no fighter
      opens one. A raid (`encounters force raid`) arrives through a capital's point or the gate, as its data says.
- [x] **T23, a capital's point collapses:** paste `transit carrier point fighter follow; wait 120; vortex collapse; wait 30; state
      vortex` (the destroyed opener; or fly a carrier away beyond twice its length from its mouth): the point collapses at once
      with a flash and `state vortex` shows `collapses = 1`, `collapse_kills = 1` (the carrier, still in its own funnel), `last_collapse =
      opener_destroyed` (`out_of_range` when flown away).
      The fighters of the carrier are too small on screen at 2.5 km to fly the funnel, so they are placed at once.
- [x] **T23, ships caught inside die:** paste `transit arrive point capital; wait 5; vortex collapse; wait 30; state vortex`: the
      capital is still in its own funnel when the point collapses, so it dies by the collapse (no kill credit): `collapse_kills
      = 1`, `last_collapse = opener_destroyed` (M7-T59: the collapse now runs before the opener's death, so it counts).
- [x] **T23, the battle:** checked in code and a test (M7-T59, see its Done note): in `bench battle 1000` only capitals open
      points and fighters ride their side's capital points or come through the battle's own gate. Nothing to do by hand.

**Not for you yet:** Babylon 5 itself (M7), time warp (M9), other planets to fly to (M9).

# Play-testing M7 (Babylon 5 Station)

How to get to each new thing comes first; everything for you to judge is in the list at the end, "M7 acceptance checklist". The
design is `docs/architecture.md` §20. Screenshots the agents took are under `references/screenshots/` in folders named for each
task (`M7-T04 station/`, `M7-T08 launch/`, `M7-T09 interior/`, `T24 station surfaces/`, `M7-T25 docking bay/`, `M7-T76 avoidance/`, ...).

## Start

```
.tools/godot/godot --path .                                   # the start screen over the Cobra-bay hangar
.tools/godot/godot --path . -- --scenario=station_launch       # launch from Alpha 3 with three wingmen
.tools/godot/godot --path . -- --scenario=station_showcase     # the same launch, then free flight with bots and a freighter
```

Free flight starts about 8 km from Babylon 5, the gate 50 km off; with encounters on (the menu's choice, or `encounters on`)
the station's traffic runs too.

## What is new to fly

- **The station.** An 8 km generated station: a fixed frame, a turning drum (touching it is fatal), four Cobra arms. It is a
  target, broadcasts to 1 000 km and takes damage by section; it is never destroyed.
- **The launch.** The clamp turns your fighter nose out, the doors ripple open along the arm, you drop out nose first; the camera
  cuts between shots. A or Start skips to the hand-off.
- **The grid.** Light turrets, heavy cannons in the bow and interceptor batteries. It fires only once someone hostile has fired
  on the station or its friends.
- **Traffic.** Civilians run between the gate and the docking bay, Saturns hold at the cargo bay while cargo pods carry their
  cargo, maintenance bots patrol and repair.
- **Navigation targets.** The bays and the gate sit in the target menu's NAVIGATION ring; within 2 km hold X (Tab, Mouse 4).

## Console for M7 (all in `info.md`)

```
goto                       list the nav points; goto babylon 5 / goto babylon 5 docking bay / goto jumpgate / goto epsilon iii
station goto <tour point>  stand at a tour point; station info; station spin off|on; station section <name> damage 2000; station heal
launch alpha 3             launch the player from a bay; launch wing <wing|all>; launch skip; launch cut
grid info                  the grid's mounts, shots and pulses; grid free raiders; grid hold; grid repair all
traffic status             the station's traffic; traffic dock [near]; traffic undock; traffic freighter <type> show; traffic raid 12
tour                       the exterior tour (eight stops); tour heavy_cannons plays one
bots info / pods info      the maintenance crew and the cargo pods
frame orbit 400 dusk       a 400 km orbit on the terminator; frame drop 500; frame rail babylon5
far view station 1000      the station from 1 000 km; far off
station_lights off|on      the station's exterior lights, for A/B looks
```

## M7 acceptance checklist (AC12, the (H) criteria)

**Accepted by the maintainer 2026-11-18** (every item below passed in the play-tests of 2026-11-16 to 11-18).

Everything automated is recorded in the acceptance table of `docs/milestones/m7-babylon-5-station.md`. GPU numbers are the agents'
(RX 6950 XT).

**The station's look, from the bays to 1 000 km**

- [x] **From a bay** (`play station_launch`, then look round after the hand-off): the Cobra arm, its six doors and the drum read
      from close up; plating, seams and colours as the show has them; no visible tiling or blotches (T04, T05, T21, T24).
- [x] **Both texture sets** (`set settings.texture_detail low`, then `high`): low keeps the major seams, high the plating; both sharp.
- [x] **The main docking bay** (`goto babylon 5 docking bay`): the stepped cross mouth, the red-lit tunnel, the inner doors (T25).
- [x] **The cargo bay** (`station goto cargo_bay`): grey metal lit red, roofed (T21, T32).
- [x] **The spine, command section and bow** (`tour`, or `goto babylon 5`): shaped as the STL (T22); the heavy cannons in their
      recesses beside the rook tower (T43).
- [x] **Lights** (night side and close up): beacons blink, navigation lights, bay lamps, flood pools on the hull (T18); they fade
      with distance and none shows from 100 km on (`far view station 100`, `1000`, `10000`; T69).
- [x] **From 10 km and 1 000 km** (`far view station 10`, `far view station 1000`): it reads as the station, then as a point; one
      sun at every distance (T72).
- [x] **Ships at range** keep a low-polygon model, not a grey sphere, until a few pixels across (T26).

**The drum's turn**

- [x] The drum turns smoothly against the still frame (about 62 m/s at its skin); `station spin off` holds it, `on` restarts it.
- [x] Scraping the turning drum kills a Starfury (Q9); the frame is a plain ram.

**The launch and its camera**

- [x] **Launch** (`play station_launch`): the clamp turns the fighter nose out while the doors open, the ripple along the arm, the
      drop nose first, no fighter let go under the spine; the thrusters cold until the drop (T08).
- [x] **The camera**: each shot holds at least 1 s, a wave's row shot shows three fighters leave; cuts differ from launch to launch.
- [x] **Skip** (A or Start): lands in the same state as a played launch.
- [x] **Wing launches** (`launch wing all`): every arm launches its twelve; a launched Alpha joins your wing and takes FORM ON ME
      (key 1), the comms menu and `wing order` (T58); its V balanced, an odd ship centred behind (T74).

**The grid's fire and the interceptors**

- [x] **A raid** (`traffic raid 12`): the grid opens up only after the raiders fire; the light turrets hit fighters with orange
      bolts, the heavy cannons fire three-shot green bursts that leave the barrel and strike (T43, T51).
- [x] **Interceptors**: four barrels in turn, blue-white pulses that fly out and can miss, a small flash and sparks where one meets
      a missile or bolt (T41, T42).
- [x] **Knocked-out mounts** go dark and stop firing; the repair bots bring them back (`grid info`, `bots info`; T35).
- [x] **Wingmen and allies near the station** never fly into it when they could avoid it (T38).

**The interior behind the menu**

- [x] The start screen over Alpha's Cobra-bay hall: six fighters racked over the doors, the second row behind, the slow camera; the
      menus work with the pad alone (T09, T20).

**The traffic and the bots**

- [x] **Docking** (`traffic dock`, `traffic dock near`): a civilian flies the lane, matches the drum's roll, the inner doors open,
      it goes into the void and they shut; `traffic dock` says it waits for the gate, then counts the ship (T25, T70).
- [x] **Undocking** (`traffic undock`, several times): every tunnel hull, the Narn transport too, comes out lying square, no ram (T61).
- [x] **Inside the station**: a ship in the void is off the radar and not targetable, and comes back once out (T62).
- [x] **Freighters** (`traffic freighter saturn_3_freighter show`): the Saturn backs in, the cargo pods carry its cargo into the
      cargo bay one by one, and away (T30, T34).
- [x] **The run** (free flight, encounters on): civilians between the gate and the station, arrivals and departures on their own
      sides; an event every 1 to 3 minutes (T56); attacked civilians flee to Babylon 5 (T55).
- [x] **Maintenance bots** (`bots info`): three to six patrol the spine, vanes, drum and gate; in a raid they go home, then one per
      damaged area comes out to repair (T35, T36).

**The tour and the console moves**

- [x] **The tour** (`tour`): eight stops with captions; "Defense"; the grid stops show the turrets, batteries and cannons from the
      front, lit (T57).
- [x] **Moves** (`goto`, `station goto main_docking_bay` during a launch, `frame orbit 400 dusk`, `frame drop 500` then `station
      goto main_docking_bay`): placed clear and at rest, no ram; the orbit on the asked side, never inside the atmosphere; after a
      drop the station's rail and REF BABYLON 5 come back and the planet is drawn (T63, T66 to T68, T71).

**Wingmen forming up (M7-T76)**

- [x] **The turnaround:** `play station_launch`, `launch wing alpha`, FORM ON ME (key 1), fly past 200 m/s, turn sharply and burn
      back: the wing comes round over and under you and re-forms without ramming you or each other.
- [x] **The station:** `god on`, fly into Babylon 5's drum with the wing following: no wingman rams the station or another wingman.

# Play-testing M8 (Tutorial vertical slice)

How to reach each new thing comes first; everything for you to judge is in the list after it, "M8 acceptance checklist". The
design is `docs/architecture.md` §21 (its introduction points to every part). Screenshots and review strips the agents took are
under `references/screenshots/` in folders named for each task (`M8-T02 sawtooth doors/`, `M8-T24 radial fit/`,
`M8-T29 gate shots/review/`, `M8-T30 launch shots/review/`, `M8-T31 docking shots/review/`, ...).

## Start

```
.tools/godot/godot --path .                                   # New game, then "Tutorial: qualification flight" (first in the list)
.tools/godot/godot --path . -- --scenario=station_dock        # 1.2 km off the main docking bay with two wingmen
.tools/godot/godot --path . -- --scenario=station_launch      # a Cobra-bay launch, then free flight at the station
.tools/godot/godot --path . -- --scenario=civilian_escort     # the escort, now in Gamma Leporis
```

Free flight's encounters are three switches now (M8-T28): civilian traffic, allied patrols and enemy encounters, on the Free
flight page or `set settings.encounters_civilian|_allied|_enemy false`.

## Console for M8 (all in `info.md`)

```
play tutorial              the tutorial; mission goto <step> (launch, flight_checks, camera_lights, x_button, course,
                           combat, wing_orders, tour, jumpgate, raid, defense, debrief); retry checkpoint from a lost debrief
checks status|list|pass    the control checks; checks start roll shows a hint in any mission
career                     the saved rank and best course rating; career set <rank>
launch squadron [wing]     the squadron launch; launch force <variant> / launch cut for the launch shots
dock                       dock status; dock wing; dock cancel; state dock (homes, shots)
gate approach 10           10 km off the gate; gate shots <approach>,<mouth> | arrive:<id> | auto; state gate.shots
wing order form_hold|hold  the two hold-fire orders (keys 7 and 8)
stationcmd <launch|recall|grid|support|shelter|sitrep>   Babylon 5's commands; state station_cmd
commsmenu open / pick <n>  the comms ring; targetmenu pick <n>
carrier status|hurt|charge|recall|kill   the strike carrier; transit docked follow
joypads                    the pads the game sees, their mapping and the last connect events
overlay on                 the debug overlay with the VRAM line; state render
```

## M8 acceptance checklist (AC13, the (H) criteria)

Everything automated is recorded in the acceptance table of `docs/milestones/m8-tutorial-vertical-slice.md`. GPU numbers are the
agents' (RX 6950 XT, AC11). Already approved on 2026-11-19 (ticked at the end of this list): the fonts and the HUD, the audio rework,
the cargo-bay flicker fix and the raider strike carrier.

### The tutorial (M8-T05, T33)

New game, then **Tutorial: qualification flight** (first in the list). Console: `play tutorial`, `mission goto <step>` (steps:
launch, flight_checks, camera_lights, x_button, course, combat, wing_orders, tour, jumpgate, raid, defense, debrief),
`checks pass`, `career`, `retry checkpoint` from a lost debrief. Nothing below can be judged headless.

- [ ] **(H) The launch:** two ships (M8-T33): the instructor launches, then you, filmed from outside; holding X skips it.
      Nobody else flies until the alarm.
- [ ] **(H) The start in space (play-test of 2026-11-21):** the launch cuts to you at rest 8 km off the station, the
      instructor (callsign SEXTANT, ship `INSTRUCTOR`) ahead of your nose. Say if the cut jars, and if the spot is clear.
- [ ] **(H) The lesson order:** pitch, yaw, roll, then main pods, retros, the four strafes, assist off and on, the brake,
      all before anything is flown behind the instructor. Each hint reads right; a missed check repeats after 20 s, then
      the instructor flies the roll, the strafe box or the stop where it is.
- [ ] **(H) Auto-track before the turns:** target the instructor and tap X before the pitch lesson: the instructor has you
      switch auto-track off, the hint naming the button and key, and waits. With it off, nothing is said.
- [ ] **(H) The views:** start the view lesson in chase: it asks for the cockpit, then chase. Start in the cockpit: the
      other way round.
- [ ] **(H) The buoy course:** five buoys (8.8 km of legs), a pass inside 200 m each, the clock from NAV 1. Fly it and
      report your time: `instructor_time_s` in `data/missions/tutorial_rules.json` is 93.75 s since the play-test (25 %
      slower), so exemplary is up to 103 s and par up to 131 s.
      The four remarks: fast, on par, slow, and one with a buoy shot or rammed.
- [ ] **(H) The drones:** three unarmed raider hulls on a slow track 1.7 km beyond the last buoy. Nobody but you shoots them.
- [ ] **(H) Wing orders on the instructor:** the instructor says it is your wingman for the drill; FORM ON ME brings it to
      your wing, ATTACK MY TARGET sends it at the drone you selected (two more drones come for this). The beat goes on
      when that drone is down; the instructor says the other is yours to practise on, and it is gone when the tour's
      first shot starts. COVER ME ends the drill and it says it instructs again.
- [ ] **(H) Skip training:** the pause menu's second entry during the training steps goes straight to the tour. A skipped
      course counts as a par time: the instructor gives the par remark as the tour step begins, and the debrief assigns
      you to the squadron (never squadron leader at once).
- [ ] **(H) The tour:** all stop first (the brake check), then five stops with a line each: Cobra bays, docking bay, command
      section, grid, heavy cannons. A or Start cuts a stop. No caption in the lower bar: only the spoken line reads.
- [ ] **(H) The gate:** the instructor tells you to target the jumpgate and waits until you have; then 50 km out behind
      it, the approach cue calling the brake. "Hold X" is said only when the gate's own prompt is on the status line.
- [ ] **(H) One label:** with the jumpgate (or a course buoy) both the objective and your target, one mark with one name
      and one range shows, the target's. Select something else and the objective's marker is back.
- [ ] **(H) Controls named as bound:** rebind auto-track or the target button in the controls menu, then fly the X-button
      lesson: the instructor's line shows your binding. On the pad it shows the pad's button, on the keyboard the key and
      the mouse button, and it changes on a line that is still up when you move from one to the other.
- [ ] **(H) The closing lines:** the instructor's remarks at the end of each block and the debrief read naturally, none
      saying a thing twice.
- [ ] **(H) The wing at the alarm:** ALPHA 2 and ALPHA 3 call their launch and nine more follow (all eleven together), with
      no camera cut: you keep flying. Nothing more launches when the raiders start shooting. They launch at the station, 50 km away; say how long you fight with only the
      instructor (who shoots now) before they reach you, and whether that is too long.
- [ ] **(H) The raid:** the alarm as you come out; six raiders out of the vortex; the
      carrier jumps in 12 km off the station 45 s later and launches eight. Say if the 50 km back to the station is too far,
      and whether the traffic's lines for the two bays show.
- [ ] **(H) Docking:** below half hull Control offers the bay as a comms line; after the repair Control says so.
- [ ] **(H) The debrief:** the instructor talks the raid through, then the screen shows the course, the losses, the carrier
      and the assignment. `career` reads the rank after a restart of the game.
- [ ] **(H) Lost after the alarm:** the debrief offers **Restart from the raid's start** and **Restart whole mission**;
      the first puts you and your flight back at the gate with the alarm sounding and the course result kept.

### Launches: the doors, the squadron launch and the launch shots (M8-T02, T03, T30)

`play station_launch` (or `launch alpha 3` in any scenario with the station), then `launch wing all` for every arm. The look sheets
the choice was made from: `references/screenshots/M8-T02 sawtooth doors/`.

- [ ] **(H) The doors:** shut, each launch door shows a seam of three big flat-tipped teeth down its middle; for a launch its two
      leaves slide apart sideways under the deck (nothing swings outward) and the fighter drops through; open, no leaf shows in the
      well; they slide shut again with the teeth meshing. Along an arm the doors still open in a quick ripple.
- [ ] **(H) The hangar behind the menu:** the doors in the hall's floor have the same toothed seam, with rails across each leaf.
- [ ] **(H) The squadron launch (M8-T03):** `launch squadron` at the station: the doors ripple open, the squadron drops out,
      flips, lights its engines and forms up 650 m off the drum, filmed from outside; then you launch alone and get the controls.
      A or Start skips to the same end state.
- [ ] **(H) Launch shots (M8-T30):** launch five times (`launch alpha 3`, or the tutorial's opening): the shots change every time,
      no launch repeats the last one's set, no angle lasts more than about 3 s (5 s for a feature shot), and the controls come
      back as soon as the launch thrusters cut. Say if any shot clips, loses the ship or is too dark (`launch cut` names them).

### Docking, repair and relaunch (M8-T06, T31)

`play station_dock` puts you 1.2 km off the main docking bay with two wingmen (or fly there in free flight). Only fighters whose
home is Babylon 5 dock here (the scenario's `home`, or a launch from its Cobra bays; `state dock` lists each ship's home), and only
within 60 km of the bay. Hurt yourself first
with `damage 50` (hull points; `state ship` shows the hull) so the repair has something to do.

`play station_dock`, target `BABYLON 5 DOCKING BAY`, hold X. The docking is now cut into short shots, and 300 m short of the mouth
the Fury stops, rolls to the bay's turn and goes in rolling with it. `state dock.shots` lists the shots; the review strips are in
`references/screenshots/M8-T31 docking shots/review/`.

- [ ] **(H) Docking:** target `BABYLON 5 DOCKING BAY` (target menu, NAVIGATION), hold X (Tab, Mouse 4) for 2 s inside 2 km. The
      controls lock, the ship turns for the bay and flies in down the middle of the mouth; the inner doors open ahead of it and shut
      behind it. Say if the approach looks sensible from beside the drum and from above the spine (it should go round, never
      through), and if the speeds feel right (140 m/s out, 40 m/s to the mouth, 20 m/s inside).
- [ ] **(H) From speed:** start the hold at several hundred m/s across the bow: the ship brakes first, then comes back and docks.
- [ ] **(H) The cinematic:** the two docking shots (behind the ship, beside the mouth) run straight into the launch's own shots:
      you do not wait for the repair. A or Start skips a stage each press: through the bay onto the launch, then to the hand-off.
      Say if the cut from the doors shutting to the Cobra bay reads well.
- [ ] **(H) Relaunch:** you come out of Cobra bay Alpha 1 with a whole hull and the controls back.
- [ ] **(H) Wingmen:** select ALPHA 2 and `damage 30 target`, then key 6 (or the comms menu's DOCK): `ALPHA 2: COPY, DOCKING FOR
      REPAIRS`, it flies off to the bay (its roster row reads DOCKING), is gone a while (DOCKED), comes out of a Cobra bay and forms up
      again (its usual readout). Hurt one below 25 % and it goes by itself (`HULL CRITICAL, DOCKING FOR REPAIRS`). Two at once go in one after the other.
- [ ] **(H) The wing breaks off while you dock:** dock with wingmen in formation. As the autopilot takes your ship they leave the
      formation and do not follow you toward the bay. Under FORM UP, HOLD FIRE or HOLD POSITION they go to a stand-off 1.5 km
      to the side of the lane and below it, hold there and do not fire (roster `HOLD`); under any other order they fight what
      comes on their own and stand by there otherwise (roster `ATK ...` or `STAND BY`). A wingman docking itself keeps doing
      that (`DOCKING`, `DOCKED`). When you come out of the Cobra bay they rejoin you under the order they had; abort the dock
      (hold X) and they rejoin at once. Say if the stand-off is too far or too near, and if they rejoin quickly enough.
- [ ] **(H) Fighters first at the bay:** with civilians about (`traffic dock`, `traffic auto on`), dock, launch and dock again. A
      transport on its way down the lane moves a few hundred metres aside and waits; you fly in past it. You wait only for a
      ship already on the lane's last 700 m, in the tunnel, or coming out, and then beside the lane (150 m below it), not on
      it, standing still (the ship used to circle its waiting point as if jockeying). The transport goes round to the start of the lane and
      docks after you (`state traffic.yielded` counts the ones that stood aside). Try it in free flight after two raids, as
      in the play-test of 2026-11-19 where the second dock never finished.
- [ ] **(H) The comms ring:** eight slices now, the four orders still up, right, down and left; say if the blank diagonals and
      DOCK between ENGAGE and COVER ME read well.
- [ ] **(H) AI wingmen wait 30 s:** a docked wingman's roster row reads DOCKED for about 30 s before it comes out of a Cobra bay.
      Babylon 5's own flights (`launch wing beta`) dock the same way when one of them falls below 25 %; a flight's lead hands
      the flight to its wingman first.
- [ ] **(H) The leash:** under FORM ON ME, a wingman chased more than 2.5 km from you jinks back toward you instead of running
      on away, bringing its chaser with it.
- [ ] **(H) No dock, no order:** in a scenario far from the station, or with wingmen that have no home (`combat_sandbox`), the comms
      ring has a blank slice where DOCK was and key 6 does nothing; a wingman below 25 % keeps fighting.
- [ ] **(H) Control's offer:** below half hull the HUD's line offers the bay once (`BABYLON CONTROL: YOU ARE CLEARED TO DOCK ...`).
- [ ] **(H) The roll match reads:** you see the Fury roll into step with the drum before the mouth, in a shot with the bay's face
      behind it. Say if it is too slow, too quick, or hard to see.
- [ ] **(H) Variety:** dock three times. Say if the shots feel varied enough, and if any is too dark, too far or clipping.

### Approach cues and the gate jump (M8-T18, T29)

A navigation target that offers an action (the jumpgate, the docking and cargo bays) now carries an approach cue: under its
diamond (and on the cockpit's right screen) the closing speed and one of `ON COURSE`, `BRAKE` (amber), `OVERSHOOT` (red) or
`ADJUST COURSE` (amber), with a bar whose fill is your stopping distance and whose tick is the room left to the target's reach;
braking is due when the fill meets the tick. The HUD's line under the status says the same (`— +450 m/s  BRAKE: HOLD` and the brake's
live keys). `state interact` shows the numbers (`cue`, `cue_stop_m`, `cue_room_m`, `cue_closest_m`). The gate offers the jump
farther out the faster you close (`state gate.reach_m`: 2 km at rest, about 9 km at 500 m/s, at most 10 km).

The jump is now cut into short shots from pools, so no two jumps look alike. It is quicker, too: the ship is swallowed about a
second after it crosses the mouth, a white flash, a moment of black, then straight back to the gate as its pylons glow, and the ship
bursts out of the blue vortex in about a second. `state gate.shots` lists the last jump's shots. `gate shots <approach>,<mouth>`
or `gate shots arrive:<id>` repeats one opening (`auto` picks again). The review strips are in
`references/screenshots/M8-T29 gate shots/review/`.

- [ ] **(H) The cue reads in time to brake:** `goto jumpgate`, target it, fly at it at 300 to 500 m/s and brake when the cue says
      BRAKE: you should stop inside the reach without guessing. Do the same at both bays (`goto` a bay, back off 8 km, come in).
      Say if BRAKE comes too early or too late, and if the bar and its tick read at a glance in both views (chase and cockpit).
- [ ] **(H) Overshoot and adjust:** come in too fast (1 km/s and more): the cue reads OVERSHOOT. Fly past the target's side: it reads
      ADJUST COURSE. A bay approached from round the station's side reads ADJUST COURSE until you are in front of its lane.
- [ ] **(H) A fast jump looks right:** ask for the jump at 200 m/s, 1 km/s and 3 km/s (`gate approach 10`, then full mains on
      the gate). Slow: the ship carries its speed straight down the axis into the run-in. Fast: it flies past the gate, turns, comes
      back round the arms and lines up. Every time the departure shot closes in behind the ship just before the mouth; say if any
      run-in looks odd or the shot misses the moment.
- [ ] **(H) Variety:** jump five times (`gate approach 1.9`, target the gate, hold X). Say if the sequences feel different
      enough, and if any shot looks wrong (clipping, the ship out of frame, too dark).
- [ ] **(H) Pace:** say if the swallow, the black (0.75 s) and the burst out read clearly and are not too quick or too slow
      (`data/jump/player_jump.json`).
- [ ] **(H) Readable ship:** coming back out, the ship should read against the vortex: the core glows behind it, its lights are
      on and a soft key light follows it during the shots. Say if it is too bright or still lost.

### Hold X to abort an autopilot (M8-T32)

During the gate jump's line-up and run-in, and docking's approach and lane, hold X (Tab, Mouse 4) for 1 s: the bar fills under
`HOLD X / SHIFT / MOUSE 4: ABORT`, the cinematic cuts, and you fly on from where you were. Once the ship is in the gate's funnel, or
through the docking bay's inner doors, the prompt goes away and X does nothing.

- [ ] **(H) Abort:** abort a jump while it lines up and a docking on its approach. Say if 1 s feels right
      (`data/controls/autopilot_abort.json`) and if the cut back to flying is clean.
- [ ] **(H) Point of no return:** the prompt should vanish as the ship enters the vortex and as it passes the inner doors.

### Flights of three, the hold-fire orders and closing up (M8-T19, T13)

The tutorial gives you a flight of two wingmen; any scenario shows the rest. `play station_showcase`, or
free flight near the station, then `launch wing zeta` and `state wing`.

`play station_launch`, `launch wing alpha`, FORM ON ME, then shoot wingmen down by selecting one and `kill target` (or let raiders
do it: `spawn raider ai 1500`).

- [ ] **(H) A wing in flights:** `launch wing zeta` sends twelve Starfuries that fly as four vics of three (ZETA 1, 4, 7 and 10
      lead), the three later leads spread behind ZETA 1 while there is nothing to fight. Say if the spacing between the flights
      (160 m steps) looks right. `traffic raid 6` then: each flight goes in together and its ships stay near their lead.
- [ ] **(H) Shooting from the slot:** key 2 (form on me) with your wingmen on their slots and a raider near you (`spawn raider idle
      700`), on any side: they turn their guns on it and fire while staying in formation (M8-T13, maintainer 2026-11-21: weapons
      free within 1.5 km of you; a slot may slip up to 400 m for up to 6 s, then they fly back to it; data/wings/flights.json).
      A raider farther than that is not chased. Not during a long catch-up or while following you through a gate. Say if that
      reads as a formation fighting, and if the noses turning toward the target while the ships hold their places looks right.
- [ ] **(H) Form up, hold fire:** key 7 (or FORM UP on the comms ring, `wing order form_hold`): `ALPHA 2: COPY, FORMING UP,
      HOLDING FIRE`; they keep their slots and do not fire at the same raider, on any side, not one shot.
- [ ] **(H) Hold position, hold fire:** key 8 (HOLD POSITION, `wing order hold`): `COPY, HOLDING POSITION, HOLDING FIRE`; they
      brake to a stop where they are and stay while you fly off; their roster rows read HOLD. Any other order (key 2) brings
      them back.
- [ ] **(H) The comms ring:** FORM UP sits between ATTACK and FORM ON ME, HOLD POSITION between FORM ON ME and ENGAGE. Say if
      the two labels with `hold fire` under them are clear enough to tell apart at a glance.
- [ ] **(H) Closing up:** when a wingman goes down, the ones behind it on its arm each move up one place, and the V has no hole;
      nobody rams anybody on the way. With one arm two ships longer than the other, the long arm's last ship crosses behind you
      to the short one. Say if the centre ship (ALPHA 12) moving out to an arm that has room looks right, or if it should stay.
- [ ] **(H) The roster:** the wingmen keep their callsigns when they move up; the roster follows the formation's places, so
      their rows move up too and the DOWN row, under the downed wingman's callsign, is the place at the back; `wing replenish`
      brings a replacement under that callsign, at the back of the formation.

### Radial menus and Babylon 5's commands (M8-T24, T34)

Every radial ring has one equal slice per entry (M8-T24): three are 120 degrees, five are 72; entries that are not available
(DOCK with no home dock in range) leave the ring. The stick points and A picks; keys 1 to N pick by place; the D-pad does nothing
while a ring is open; B (F or Escape on the keyboard) closes it.

**Babylon 5's commands (M8-T34).** `play station_dock`, select BABYLON 5 (the wheel, or the target menu's ALLIES ring) and open the comms
menu: its first ring is BABYLON 5 with LAUNCH WING (a second ring: Alpha, Beta, Delta, Zeta, All), RECALL, DEFENSE GRID, FIRE
SUPPORT, SHELTER and SITREP; keys 1-6 pick. Control answers each on the comms panel.
Console: `stationcmd <launch|recall|grid|support|shelter|sitrep>`, `state station_cmd`.

- [ ] **(H) The rings fit:** open the comms menu with and without DOCK (`play station_dock`, then `play combat_sandbox`) and the
      target menu's rings with one, three and five entries: no empty slices, the first entry at the top, the labels readable.
- [ ] **(H) Launch and recall:** key 1 then 2 launches Beta from its arm; RECALL sends every fighter home, your wingmen too, and
      they stay inside.
- [ ] **(H) Grid and covering fire:** with raiders about (`traffic raid 4`), DEFENSE GRID off silences every gun and
      interceptor; on again, FIRE SUPPORT has the guns that reach take the raiders within 2 km of you first.
- [ ] **(H) Shelter:** with traffic running (`traffic auto on`), SHELTER holds it: docking ships go in, freighters and leaving
      ships wait 3 km behind the station; again, they leave. SITREP reads the sections, wings, raiders and grid.

### The civilian escort in Gamma Leporis (M8-T08, T23, T26)

New game, then **Civilian escort** (or `play civilian_escort`). The escort moved to its own star system, Gamma Leporis (M8-T23):
a yellow-white F6 star, the ice world Gamma Leporis II, no Babylon 5 and no nebula, so the wingmen have no home dock and fight on.
The route is 45 km with a bigger belt, the second wave waits 60 s, and Control briefs at the start (M8-T26). Every wave rides a
raider strike carrier (M8-T08; the Battle Wagon is gone, M8-T27). Shortcuts are in "Civilian escort" in M5's chapter.

- [ ] **(H) The new system:** the sky has no nebula, the sun is whiter than Epsilon's and the ice world sits behind the
      civilian in the opening shot. Say if it reads as a different place.
- [ ] **(H) The re-flight (M8-T26):** fly it through: Control's opening brief, the longer crossing and the belt, the 60 s before
      wave two. Say if the pacing and length (about 12 to 15 minutes) feel right.
- [ ] **The escort with the carriers (H, M8-T08, AC7):** fly the civilian escort: each wave's carrier arrives, launches and
      hangs back; Control offers the optional objective; destroy one carrier (`Destroy a raider carrier` goes done, Control
      says so at the end) and let another get away. The waves are 6, 8 and 10 raiders: each fights until 3 are left, and
      those fly home, which can take a minute and a half when the fight has moved 15 km from their carrier. Say if it can
      be won with ALPHA 2 and ALPHA 3 and how long it should take (the AI-flown check is in the M8 plan, T08).

### The grid's interceptors (M8-T10)

- [ ] **(H) Pulses from the barrel tips (M8-T10):** `play station_showcase`, `grid free all`, `traffic raid 6`, and watch an
      interceptor battery up close (`station goto` a grid stop): each pulse leaves a drawn barrel's tip. A battery firing at shots
      from nearly overhead turns far between its left and right barrels (it did before too); say if that looks wrong.

### Gamepad notices and the pad diagram (M8-T22)

"Gamepad not detected" near the top of this page has the cause and what to try.

- [ ] **(H) Seen:** with the pad on, `joypads` lists it (`Generic X-Box pad`, `mapping known`).
- [ ] **(H) Toasts:** switching the pad off, then on, shows `Gamepad disconnected` and `Gamepad connected` at the top of the
      screen, in flight, in the pause menu and on the front end.
- [ ] **(H) The notice:** with the pad off, the front end says no gamepad is detected (bottom left); it goes when the pad is back.
- [ ] **(H) The diagram:** in the pause menu and on Settings > Controls, each button lights white while held, each stick while
      off centre and each trigger while pulled; the action in focus on the Controls page stays amber.

### The release build (M8-T15)

On Linux, `scripts/build_release.sh` builds `build/release/B5-Space-Combat-Sim.x86_64` (about 15 minutes, nearly all of it the assets; under Git Bash on Windows it builds `build/windows/` and its zip instead);
`scripts/release_smoke.sh` runs it headless for 600 ticks (the tutorial's opening; `SMOKE_SCENARIO` plays another scenario).

- [ ] **(H) The release build:** run `build/release/B5-Space-Combat-Sim.x86_64` from a file manager or a shell outside the
      repository: the start screen over the hangar, the tutorial's opening plays, the settings save, and Quit closes it cleanly.

### Approved 2026-11-19

- [x] **(H) The fonts and the HUD (M8-T21):** Babylon5 for titles, Babylon5Credits for the rest and the HUD, readable in both views.
- [x] **(H) The audio rework (M8-T12):** the listening checklist below.
- [x] **(H) The cargo bay's walls (M8-T11):** no flicker beside the cargo bay.
- [x] **(H) The raider strike carrier (M10-T19, merged by M8-T07):** the checklist below, except the escort, which is above.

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

## Listening checklist: the sound mix and the engines' steady level (M8-T12)

Every sound is now written at one loudness (-20 LUFS, `tools/procgen/core/loudness.py`) and the mix lives in one table,
`src/audio/sound_mix.gd`: change a row there to make an effect louder or quieter. Master ends in a limiter (-0.5 dBFS);
`state audio` shows the bus peaks now (`master_peak_db`, `sfx_peak_db`: above 0 on SFX means the limiter is catching a pile-up).
Use headphones and the default volumes; `sfx <name>` plays any combat sound at your ship. Say for each line what is too loud,
too quiet or right, against the engines (the bed the rest sits on).

- [x] **(H) Engines, steady thrust:** free flight, hold full mains for 5 s, then turn hard left and right and pitch while
      holding them. The roar should stay at one level while you manoeuvre (it moves about the ship as pods trade load); before
      this change it jumped. Half throttle sits clearly lower; letting go dies away in about a quarter second.
- [x] **(H) Engines, RCS:** strafe (sway) and yaw at once, on and off: the jets' hiss stays at one level when more jets join in,
      and sits under the mains. Short taps fade fast, a long burn fades slower.
- [x] **(H) Engines, other ships:** `launch wing zeta`, fly beside them: their pods are heard, nobody's engine level pumps.
- [x] **(H) Your guns:** hold fire for 3 s: `pulse_fire` clearly over the engines, not harsh.
- [x] **(H) Enemy guns and hits:** `spawn raider attack 600` with `god on`: their `raider_fire` a touch under yours; `hit_hull`
      when they hit you, as loud as their guns.
- [x] **(H) Explosions:** `kill target` on a raider 200 to 500 m away, `kill all` with several around: the loudest thing in a
      fight, without the rest dropping out (the limiter) or crackling.
- [x] **(H) Mines:** `bench battle 50`, then `mines view 400` and `mines set_off`: a chain of blasts, a little deeper (pitched
      down), as loud as a ship's.
- [x] **(H) Station and grid:** `play station_showcase`, `grid free all`, `traffic raid 6`: light guns like a turret, the
      heavy guns deeper and louder, the interceptors quieter. `turret_fire` from the Saturns the same family.
- [x] **(H) Jump vortex:** `gate open arrival` and `transit arrive point fighter follow`: the opening swell is heard from far off,
      louder than a shot, under an explosion.
- [x] **(H) Cockpit sounds:** select a target (`target_blip`); `damage 80` with `god off` until the hull warning beeps: the beep
      cuts through a fight without startling.
- [x] **(H) Menus and radio:** move, accept and back in the menus: the move tick quieter than accept and back; the radio squelches
      around a wingman's line (key 2, form on me, with a wing out) under the menu sounds. Comms and UI have their own volume sliders.
- [x] **(H) Busy fight, no clipping:** `traffic raid 6` near the station with your wing out, fight for a minute, then
      `state audio`: `master_peak_db` never above -0.5. Listen for crackle or the whole mix ducking when several explosions hit at
      once.

# Play-testing jump points that kill and brisk civilian jumps (M8-T17, maintainer 2026-11-19)

- [ ] **(H) Jump points kill:** `gate approach 3`, `gate trap raider`, `gate open arrival`: the raider sitting in the funnel is
      destroyed as the blue vortex forms. Fly into the gate's funnel yourself and `gate open arrival`: the HUD warns
      `JUMP POINT OPENING — CLEAR THE MOUTH` during the arms' lead-in, and you die if you stay. Raiders that came out of the gate
      and are still in its funnel when you jump out die as the orange vortex forms.
- [ ] **(H) Civilians jump briskly:** watch a civilian leave through the gate: in front of it the gate lines it up on the axis and
      runs it in at the run-in's speed (as fast as its own engines allow), and it is swallowed quickly past the mouth.
- [ ] **(H) Wingmen follow you through the gate:** with your wing beside you, `wing order form` (or `form_hold`), `gate approach 1.9`,
      hold X on the gate. After your ring's flash the camera stays outside on the gate (no black) while your wingmen fly in
      after you, cutting between a few angles where you can see them go in; the orange vortex folds behind the last of them,
      then the usual moment of black and you all come back out of the blue one side by side. Under `wing order engage` they
      break off, stay clear of the vortex and rejoin you after. A wingman more than 3 km from the mouth is not waited for.
- [ ] **(H) Back-to-back jumps and a clear mouth:** `launch wing alpha`, `wing order form`, fly to the gate and jump three or four
      times in a row: every jump takes the wing through and back out with you, nobody dies. Park a wingman in the mouth
      (`wing order hold` with the gate behind you) and `gate open arrival`: the arms keep glowing until it has flown out, then
      the vortex forms.
- [ ] **(H) A jump at speed and a busy gate:** fly at the gate fast from the side and hold X just inside 10 km: the autopilot
      takes you round and through, never into an arm. Die in a run-in (`god off`, `damage 200`) and respawn: your wing flies
      back to you from the gate (about 1 minute 40 s from 50 km: fast while far off, braking into its slots) and re-forms;
      nobody is placed and nobody overshoots. Jump while civilians come and go: none flies in as you come out; they wait clear of the
      mouth and go after.

## Making a release (M9-T17)

A pushed tag `v<version>` runs `.github/workflows/release.yml`: it builds and smokes the Linux tarball, the Linux AppImage and the
Windows zip and attaches them with `SHA256SUMS` to a **draft** release on GitHub. Nothing is public until you publish the draft.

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
7. **Review the draft** under Releases: the tarball, the AppImage, the zip, the DMG and `SHA256SUMS` are attached; download them,
   run `sha256sum --check SHA256SUMS`, start each game once, and edit the notes.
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

## M9 acceptance checklist (the (H) criteria)

The Windows build (AC9) and the Linux release on other distributions (AC12). Everything else in M9 is proven by CI and by the
scripts (`docs/milestones/m9-windows-build.md`). **Linux only:** `scripts/distrobox_setup.sh`, `scripts/distro_smoke.sh`,
`scripts/proton_smoke.sh`, `scripts/godot_lock.sh`, the benches and capture and sheet scripts (`bench*.sh`, `capture*.sh`,
`*_sheet.sh`, `measure_*`, `flicker_probe.sh`: they read `/proc`, `/sys` or `/tmp`, or need `xvfb`) and the whole-card VRAM numbers
do not run on Windows.

### Windows (M9-T12, AC9)

On the RTX 3060 PC, from the release zip of a green CI run (`windows (quick tier, release zip)`, artifact `windows-release`, or
`scripts/build_release.sh` under Git Bash, which writes the same zip into `build/windows/`).

1. Unzip it anywhere (four files: `B5-Space-Combat-Sim.exe`, `B5-Space-Combat-Sim.console.exe`, `B5-Space-Combat-Sim.pck`,
   `scs_native.dll`; no VC++ runtime or other install needed) and start `B5-Space-Combat-Sim.exe`. Windows may warn about an unknown
   publisher (the build is unsigned): More info, Run anyway.
2. Switch the gamepad on first. Play the tutorial from its start to the end with the gamepad, then again with the keyboard and
   mouse. A pad that Godot has no button mapping for needs an SDL mapping line in `user://gamecontrollerdb.txt`
   (`%APPDATA%\Godot\app_userdata\space-combat-sim\gamecontrollerdb.txt`); a line copied from a Linux machine ends
   `platform:Linux` and does nothing here, so it must end `platform:Windows`.
3. Open the console (the ` key): `state render` shows `renderer = forward_plus` and `driver = vulkan` (`d3d12` means the fallback
   ran, and the log says so); note the fps. The whole-card VRAM fields read -1 on Windows. `screenshot` with no path saves under
   `user://screenshots/`, which is `%APPDATA%\Godot\app_userdata\space-combat-sim\screenshots\`; give a `user://` path, never
   `/tmp/...`, which Windows reads as `\tmp` on the current drive.
4. Change a setting (Settings, any row), `save`, quit, start again: it is kept in
   `%APPDATA%\Godot\app_userdata\space-combat-sim\settings.cfg`.
5. The log (`%APPDATA%\Godot\app_userdata\space-combat-sim\logs\`, or run `B5-Space-Combat-Sim.console.exe` in a terminal) has no
   `ERROR:` line.

- [ ] **(H) Tutorial with the gamepad**, start to finish, on the RTX 3060 PC.
- [ ] **(H) Tutorial with the keyboard and mouse**, start to finish.
- [ ] **(H) Vulkan in use** (`state render`), fps noted: ______ fps.
- [ ] **(H) A changed setting survives a restart** (`settings.cfg` under `%APPDATA%`).
- [ ] **(H) No `ERROR:` in the log.**

Record the results in the milestone file's "Play-test results", labelled "RTX 3060 PC".

### Linux distributions (M9-T15, AC12)

Linux only, on the maintainer's machine (the boxes are distroboxes made by `scripts/distrobox_setup.sh create`; `status` lists them). Switch the gamepad on and unlock the screen. `scripts/distro_smoke.sh all` leaves the release in `reports/distro/release/`
(rebuild with `scripts/build_release.sh` and rerun it after a change). From the repository's root, once per box (`arch`,
`cachyos`, `mint`):

```
SCS_LOCK_LABEL=M9-T15 scripts/godot_lock.sh read --gpu -- distrobox enter scs-arch -- "$PWD/reports/distro/release/B5-Space-Combat-Sim.x86_64"
```

The game opens under Wayland. If you try X11, add `--display-driver x11 --disable-vsync` after the executable (a vsynced
XWayland window runs at about 1 fps, on the host too). Each box has its own home, so its settings are apart from the host's.
In each box: play the tutorial's opening with the gamepad, hear the sound, change a setting, quit, start again and check the
setting was kept.

- [ ] **(H) Arch** (`scs-arch`): gamepad, sound, setting kept.
- [ ] **(H) CachyOS** (`scs-cachyos`): gamepad, sound, setting kept.
- [ ] **(H) Linux Mint** (`scs-mint`): gamepad, sound, setting kept.

## Play-testing capital subsystems on the HUD (M10-T18)

- [ ] **(H) Subsystems in the target menu:** `capital spawn ea_omega 800`, hold the target button, open its ring and pick the Omega:
      a ring of WHOLE SHIP, BRIDGE, REACTOR, ENGINES, LAUNCH BAYS, TURRETS and BEAM EMITTERS opens (A picks, B backs out a ring);
      TURRETS opens a ring of its nearest eight with their state and points. The pick sets the target and the subsystem.
- [ ] **(H) The box and the lead:** the target box shows `NAME  STATE %` under the hull bar and a square marker on the hull where the
      subsystem is; the lead diamond and auto-track aim at it. `capital damage <mount> 200` changes its state; a long press of X (hold ~0.5 s; Tab or Mouse 4 on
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
