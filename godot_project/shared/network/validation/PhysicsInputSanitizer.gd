class_name PhysicsInputSanitizer
extends RefCounted
## Validates finite floats on PlayerInputFrame and normalizes/clamps movement
## vectors and yaw radians before feeding authoritative physics.


static func sanitize(frame: PlayerInputFrame) -> bool:
	if frame == null:
		return false
	if (
		is_nan(frame.move_x) or is_inf(frame.move_x)
		or is_nan(frame.move_z) or is_inf(frame.move_z)
		or is_nan(frame.yaw) or is_inf(frame.yaw)
	):
		return false

	var move_vec: Vector2 = Vector2(frame.move_x, frame.move_z)
	var len_sq: float = move_vec.length_squared()
	if len_sq > 1.0:
		move_vec = move_vec / sqrt(len_sq)
	frame.move_x = clampf(move_vec.x, -1.0, 1.0)
	frame.move_z = clampf(move_vec.y, -1.0, 1.0)
	frame.yaw = wrapf(frame.yaw, -PI, PI)
	frame.buttons = frame.buttons & PlayerInputFrame.BTN_JUMP
	return true
