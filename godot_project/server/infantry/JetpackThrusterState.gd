class_name JetpackThrusterState
extends RefCounted
## Individual jetpack thrusters: pure deterministic integration helpers shared
## by the server FSM and the client predictor. Energy drain and the has_jetpack
## gate are resolved by the caller against authoritative/predicted VitalResources.


## Counteracts gravity with vertical thrust, capped at max_rise_speed.
static func integrate_rise_velocity(
	current_vy: float,
	thrust_accel: float,
	gravity: float,
	max_rise_speed: float,
	dt: float
) -> float:
	var vy: float = current_vy + (thrust_accel - gravity) * dt
	return minf(vy, max_rise_speed)


## Horizontal directional control while airborne, capped at max_horizontal_speed.
static func integrate_horizontal_velocity(
	current_h: Vector2,
	wish_dir_h: Vector2,
	horizontal_accel: float,
	max_horizontal_speed: float,
	dt: float
) -> Vector2:
	var h: Vector2 = current_h + wish_dir_h * horizontal_accel * dt
	var len_sq: float = h.length_squared()
	var cap_sq: float = max_horizontal_speed * max_horizontal_speed
	if len_sq > cap_sq:
		h = h / sqrt(len_sq) * max_horizontal_speed
	return h
