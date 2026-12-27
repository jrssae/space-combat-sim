class_name FarCapitalFire
extends RefCounted
## Far capitals fire (M10-T85): a capital beyond the low-attention tier's radius fires its guns and launchers as seeded rolls
## on its tier row (`capital_far_fire.rs`, stepped by `ScsCapitalGuns` with the near mounts). This lands each tick's far hits
## in native batches on the damage store as the beams' are landed (`BatchLanding`), as bolts. A disguised far shooter that fires on its transponder's side gives itself away, as near.

## Lands the hits; its readouts count them.
var landing := BatchLanding.new(HitInfo.CAUSE_BOLT, BatchLanding.Shooter.FOUND_OUT)
## Wall clock of the last tick's landing (a readout).
var land_us: int = 0


## The step's far fire (`ScsCapitalGuns.step`'s last three entries): reveals for the mounts that fired, then the hits landed.
func take(rows: Object, out: Array, owners: Array[CapitalShip]) -> void:
	var started: int = Time.get_ticks_usec()  # readout only
	var mounts: PackedInt32Array = out[14]
	var targets: PackedInt64Array = out[15]
	for k: int in mounts.size():
		var shooter: CapitalShip = owners[mounts[k]] if mounts[k] >= 0 and mounts[k] < owners.size() else null
		if shooter != null and is_instance_valid(shooter) and SimCore.is_disguised(shooter.get_instance_id()):
			Transponder.note_shot_at(shooter.get_instance_id(), targets[k])
	landing.land(int(out[16]), rows.land_far, _info.bind(rows))
	land_us = Time.get_ticks_usec() - started


# Hit `hit["hit"]` of the rows' last step as a `HitInfo`, on the surface volume it met.
func _info(hit: Dictionary, rows: Object) -> HitInfo:
	var far: Array = rows.far_hit(hit["hit"])  # its mount, Damageable, body, point, volume, damage and shooter
	var shooter: CapitalShip = _ship(int(far[6]))
	var info := HitInfo.new(int(far[2]), shooter.get_instance_id() if shooter != null else 0, shooter.faction if shooter != null else &"",
			float(far[5]), far[3], Vector3.ZERO, 0.0, HitInfo.CAUSE_BOLT)
	info.volume = int(far[4])
	return info


func _ship(body_id: int) -> CapitalShip:
	return instance_from_id(body_id) as CapitalShip if is_instance_id_valid(body_id) else null
