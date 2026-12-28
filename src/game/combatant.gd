class_name Combatant
extends RefCounted
## One fighting ship and the components `ShipAssembly` built for it (architecture §15.2): the handle the player's
## `Main`, the AI drivers, the pool and the destruction code pass around. Plain references, no logic beyond
## `apply_commands`.
##
## The components are created together, but the ones that need the ship's hardpoints (thruster layout, muzzles) are wired
## when the ship enters the tree and is ready, so spawn `ship` through `World.spawn` before relying on them.

var ship: Ship = null
var cannon: PulseCannon = null
var thrusters: ThrusterVisuals = null
var targetable: Targetable = null
var damageable: Damageable = null
## The AI's `AiPilotDriver` (M2-T07); null for the player.
var driver: AiPilotDriver = null
## The defensive turrets (M5-T21), one per `turrets[]` entry of the hull's hardpoints, built when the ship is ready.
var turrets: Array[TurretMount] = []
## A civilian craft's drive and turrets as parts of their own, or null for any other ship.
var parts: CraftParts = null
## Its cargo pods with guns inside, or null for any other ship.
var gun_pods: GunPods = null
## The missiles under its wings, or null for a hull that carries none.
var missiles: MissileRack = null
## A civilian ship (M5-T21): other civilians' turrets defend it too.
var civilian: bool = false
## The hull's removable cargo pods (M5-T16: the Bokmai), or null for a hull without pod mounts.
var cargo_pods: CargoPods = null

var faction: StringName = Factions.NEUTRAL
var display_name: String = ""
var is_player: bool = false
## The dock this fighter belongs to (M8-T06): a station's id (`babylon5`) or its parent capital ship's name; &"" for none. It
## goes home for repair and nowhere else; with no home, or its home gone or out of range, it stays and fights. Set by the
## scenario (`home` on a spawn, a wing or the player), by a launch from a station's Cobra bay, or with the wing's on a
## replenish. `home_assigned`: the scenario said so itself (even "none"), so no wing or launch changes it. The pool clears both.
var home: StringName = &""
var home_assigned: bool = false


## One tick of pilot input, for the player (from `InputAdapter`) and for an AI ship (from its brain) alike: the flight
## command and the combat command go to the ship, the combat command also to the cannon. While it waits inside a jump point no trigger works.
func apply_commands(flight: FlightCommand, combat: CombatCommand) -> void:
	if VortexCover.hides(ship):
		combat = CombatCommand.new()
	ship.set_flight_command(flight)
	ship.set_combat_command(combat)
	cannon.set_combat_command(missiles.take(combat, cannon) if missiles != null else combat)


## Its guns charged and ready. As a new ship (a respawn, one out of the pool) it has every missile and torpedo it was built for too; what a
## dock brings is `MissileRack.docked`'s.
func rearm(new_ship: bool = true) -> void:
	if cannon != null:
		cannon.reset_gate()
	if not new_ship:
		return
	if missiles != null:
		missiles.refill()
	var flown := ship as FlownCapital
	var guns: CapitalGuns = CapitalGuns.of(flown.capital.get_parent()) if flown != null else null
	if guns != null:
		guns.tubes.refill(flown.capital)
