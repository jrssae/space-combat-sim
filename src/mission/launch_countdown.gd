class_name LaunchCountdown
extends RefCounted
## When a launch gives the player the controls, by the launch's own plan run ahead (`LaunchForecast`): the player's own launch, or the
## squadron's and then the player's own. Works it out again when the drum's rate, the launch, or a skip changes.

# When the fighter goes (or the squadron's doors are shut), the player's own launch after a squadron's, and what they were made from.
var _forecast: LaunchForecast = null
var _after: LaunchForecast = null
var _made_from: Array = []


## Seconds until `director`'s launch gives the player the controls; 0 when it does not have them. INF when the plan does not say, and
## until it is worked out: each call works on it a little, so ask every tick until it is there.
func left_s(director: LaunchDirector, skip_asked: bool) -> float:
	var own: Dictionary = director.player_launch()
	if own.is_empty():
		var squadron: SquadronLaunch = director.squadron
		return _squadron_left_s(director) if squadron != null and squadron.stage == SquadronLaunch.Stage.WINGS else 0.0
	var seq: LaunchSequence = own["seq"]
	var skipping: bool = skip_asked or bool(seq.fighter(own["player"])["skip"])
	if _is_new([seq.get_instance_id(), snappedf(seq.spin_rate_rad_s, 1e-4), skipping]) or seq.time_s > _forecast.at_s:
		_forecast = LaunchForecast.of(seq, own["player"])
	return _forecast.at_s - seq.time_s + (0.0 if skipping else director.profile.burn_s) if _forecast.work() else INF


# The same while the squadron launches ahead of the player: until its doors are shut, then the player's own launch, made as
# `LaunchDirector.launch_player` will make it.
func _squadron_left_s(director: LaunchDirector) -> float:
	var squadron: SquadronLaunch = director.squadron
	var ahead: LaunchSequence = squadron.launch["seq"]
	var player: String = director.services.combatant.display_name
	if _is_new([ahead.get_instance_id(), snappedf(ahead.spin_rate_rad_s, 1e-4)]):
		_forecast = LaunchForecast.of(ahead)
		_after = null
	if not _forecast.work() or not is_finite(_forecast.at_s) or director.station() == null:
		return INF
	if _after == null:
		var angle: float = ahead.drum_angle + ahead.spin_rate_rad_s * (_forecast.at_s - ahead.time_s)
		_after = LaunchForecast.of(LaunchSequence.create(director.station().hardpoints, squadron.wing, PackedStringArray([player]),
				director.profile, squadron.door, angle, ahead.spin_rate_rad_s, director.player_seed(squadron.wing, squadron.door)), player)
	return maxf(_forecast.at_s + _after.at_s - ahead.time_s, 0.0) + director.profile.burn_s if _after.work() else INF


# Whether what a forecast is made from (the launch, the drum's rate, a skip) has changed since the last one.
func _is_new(made_from: Array) -> bool:
	var changed: bool = made_from != _made_from
	_made_from = made_from
	return changed
