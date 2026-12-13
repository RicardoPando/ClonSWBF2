class_name StateRoll
extends RefCounted
## Tactical evasion roll: pure deterministic helpers shared by the server FSM
## and the client predictor. Gating (cooldown 1.5 s, stamina cost, ground check)
## is resolved by the caller against authoritative/predicted VitalResources.


## Explosive start with smooth deceleration towards the end of the roll.
static func speed_at_progress(progress01: float, impulse_speed: float) -> float:
	var t: float = clampf(progress01, 0.0, 1.0)
	return impulse_speed * (1.0 - 0.75 * t * t)


## Roll follows the current movement input, or the character facing if idle.
static func resolve_roll_direction(yaw: float, move_x: float, move_z: float) -> Vector3:
	var wish: Vector3 = Vector3(move_x, 0.0, move_z)
	if wish.length_squared() > 0.0001:
		return wish.normalized().rotated(Vector3.UP, yaw)
	return Vector3(0.0, 0.0, -1.0).rotated(Vector3.UP, yaw)
