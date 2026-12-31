class_name StationDive
extends StationFlyby
## The main menu's flight along Babylon 5 after the fourth season's title sequence (`StationDivePath`): the station, its lights and
## the true sky are `StationFlyby`'s; the flight, and where the planet and the star stand, are its own. The planet hangs to
## starboard and below, aft, with the nebula beside it behind the stern, and the star shines from port and above, onto the
## spine's top and the drum's port flank.

const DIVE_TO_PLANET := Vector3(0.608, -0.355, 0.71)
const DIVE_TO_STAR := Vector3(-0.91, 0.36, -0.19)
const DIVE_EPOCH_S: float = 5434039.0


func to_planet() -> Vector3:
	return DIVE_TO_PLANET


func to_star() -> Vector3:
	return DIVE_TO_STAR


func epoch_s() -> float:
	return DIVE_EPOCH_S


func fov_deg() -> float:
	return StationDivePath.FOV_DEG


func period() -> float:
	return StationDivePath.period()


func shot() -> int:
	return StationDivePath.flight(_elapsed_s)


func leg_name() -> String:
	return StationDivePath.leg(_elapsed_s)


func path_pose(time_s: float) -> Transform3D:
	return StationDivePath.pose(time_s)
