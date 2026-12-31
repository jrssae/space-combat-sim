class_name StandingTrigger
extends RefCounted
## What the player's own trigger fires, whatever ship he flies: a fighter's cannon and missiles, or the guns and beams a capital's captain
## holds. Each shot is noted as it leaves (`StandingShots`), with whom he had selected and the attack it is part of (`StandingRule`). A turret
## that fires by itself is never his. `PlayerStanding` owns it.

var services: GameServices = null
var shots: StandingShots = StandingShots.new()
## The ship it listens to.
var ship: Ship = null
## Whether that ship has any weapon, and how far its weapons reach, m.
var armed: bool = false
var reach_m: float = 0.0

var _rule: StandingRule = null
var _rack: MissileRack = null
var _guns: CapitalGuns = null


func _init(p_services: GameServices, rule: StandingRule) -> void:
	services = p_services
	_rule = rule


## Listens to the guns of the ship he flies now. Whether that is another one than before.
func watch() -> bool:
	if services.ship == ship:
		return false
	ship = services.ship
	_rack = null
	if _guns != null and is_instance_valid(_guns) and _guns.trigger_shot.is_connected(_on_trigger_shot):
		_guns.trigger_shot.disconnect(_on_trigger_shot)
	_guns = null
	if ship == null:
		Damageable.watched_id = 0
		return true
	Damageable.watched_id = ship.flown_body().get_instance_id()
	reach_m = StandingScene.reach_of(ship)
	armed = not (ship as FlownCapital).weapons.modes.is_empty() if ship is FlownCapital else not ship.get_muzzles().is_empty()
	if ship is FlownCapital:
		_guns = CapitalGuns.of(services.world)
		if _guns != null:
			_guns.trigger_shot.connect(_on_trigger_shot)
		return true
	if not services.cannon.projectile_fired.is_connected(_on_bolt):
		services.cannon.projectile_fired.connect(_on_bolt)
	_rack = ship.get_node_or_null(NodePath(MissileRack.NODE_NAME)) as MissileRack
	if _rack != null and not _rack.launched.is_connected(_on_launched):
		_rack.launched.connect(_on_launched)
	return true


## Notes the trigger as it is this tick, and the beams it holds on.
func note() -> void:
	if not is_instance_valid(ship):
		return
	var seat := ship as FlownCapital
	if seat == null:
		var command: CombatCommand = ship.get_combat_command()
		shots.trigger(command != null and command.fire)
		return
	shots.trigger(seat.weapons.held)
	if seat.weapons.held and seat.weapons.mode in [FlownWeapons.Mode.BEAMS, FlownWeapons.Mode.MAIN_GUN]:
		shots.beam(_selected(), bout(), SimClock.now())


## The number of the attack a shot fired now belongs to: one on the side of the ship selected.
func bout() -> int:
	var marker: Targetable = _marker(_selected())
	return _rule.fired_at(marker.faction, SimClock.now()) if marker != null else 0


func _selected() -> int:
	return ship.targeting.selected_id()


static func _marker(id: int) -> Targetable:
	return instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null


func _on_bolt(_muzzle: int, projectile: Projectile) -> void:
	if projectile != null and projectile.shooter_id == Damageable.watched_id:
		_left(projectile.get_instance_id())


func _on_launched(_at: Vector3, _left_aboard: int) -> void:
	if _rack != null:
		_left(_rack.latest_round)


func _on_trigger_shot(ship_id: int, bolt_id: int) -> void:
	if ship_id == Damageable.watched_id:
		_left(bolt_id)


func _left(id: int) -> void:
	note()
	shots.left(id, _selected(), bout(), SimClock.now())
