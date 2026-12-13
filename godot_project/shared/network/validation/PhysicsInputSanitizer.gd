class_name PhysicsInputSanitizer
extends RefCounted
## Validates finite floats on PlayerInputFrame and normalizes/clamps movement
## vectors, yaw/pitch radians and the aim direction before authoritative physics.
## Anti speedhack / anti aim-spoofing perimeter filter (Etapa 1).


static func sanitize(frame: PlayerInputFrame) -> bool:
	if frame == null:
		return false
	if (
		is_nan(frame.move_x) or is_inf(frame.move_x)
		or is_nan(frame.move_z) or is_inf(frame.move_z)
		or is_nan(frame.yaw) or is_inf(frame.yaw)
		or is_nan(frame.pitch) or is_inf(frame.pitch)
		or is_nan(frame.aim_dir.x) or is_inf(frame.aim_dir.x)
		or is_nan(frame.aim_dir.y) or is_inf(frame.aim_dir.y)
		or is_nan(frame.aim_dir.z) or is_inf(frame.aim_dir.z)
	):
		return false

	var move_vec: Vector2 = Vector2(frame.move_x, frame.move_z)
	var len_sq: float = move_vec.length_squared()
	if len_sq > 1.0:
		move_vec = move_vec / sqrt(len_sq)
	frame.move_x = clampf(move_vec.x, -1.0, 1.0)
	frame.move_z = clampf(move_vec.y, -1.0, 1.0)
	frame.yaw = wrapf(frame.yaw, -PI, PI)
	frame.pitch = clampf(frame.pitch, PlayerInputFrame.PITCH_MIN_RAD, PlayerInputFrame.PITCH_MAX_RAD)
	frame.buttons = frame.buttons & PlayerInputFrame.BTN_MASK_ALL

	var aim_len_sq: float = frame.aim_dir.length_squared()
	if aim_len_sq < 0.0001:
		frame.aim_dir = PlayerInputFrame.forward_from_yaw_pitch(frame.yaw, frame.pitch)
	else:
		frame.aim_dir = frame.aim_dir / sqrt(aim_len_sq)
	return true
