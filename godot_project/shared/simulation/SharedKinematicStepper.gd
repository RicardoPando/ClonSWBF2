class_name SharedKinematicStepper
extends RefCounted
## Pure deterministic 30 Hz CharacterBody3D kinematic simulation step shared
## identically between the authoritative server and client prediction/re-simulation.

const FIXED_DT: float = 1.0 / 30.0
const MOVE_SPEED: float = 8.0
const JUMP_VELOCITY: float = 7.5
const GRAVITY: float = 20.0
const CAPSULE_RADIUS: float = 0.4
const CAPSULE_HEIGHT: float = 1.8


static func configure_character_body(body: CharacterBody3D) -> void:
	body.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	body.up_direction = Vector3.UP
	body.floor_stop_on_slope = true
	body.floor_max_angle = deg_to_rad(46.0)
	body.floor_snap_length = 0.1

	var col_shape: CollisionShape3D = CollisionShape3D.new()
	col_shape.name = "BodyCapsuleCollider"
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = CAPSULE_RADIUS
	capsule.height = CAPSULE_HEIGHT
	col_shape.shape = capsule
	body.add_child(col_shape)


static func step_body(body: CharacterBody3D, input: PlayerInputFrame, dt: float = FIXED_DT) -> void:
	var move_vec: Vector2 = Vector2(input.move_x, input.move_z)
	var len_sq: float = move_vec.length_squared()
	if len_sq > 1.0:
		move_vec = move_vec / sqrt(len_sq)

	var yaw: float = wrapf(input.yaw, -PI, PI)
	var wish_dir: Vector3 = Vector3(move_vec.x, 0.0, move_vec.y).rotated(Vector3.UP, yaw)

	var grounded: bool = body.is_on_floor() or (
		body.velocity.y <= 0.0
		and body.test_move(body.global_transform, Vector3(0.0, -0.04, 0.0))
	)

	if grounded:
		if body.velocity.y < 0.0:
			body.velocity.y = 0.0
		if input.is_jump_pressed():
			body.velocity.y = JUMP_VELOCITY
	else:
		body.velocity.y -= GRAVITY * dt

	body.velocity.x = wish_dir.x * MOVE_SPEED
	body.velocity.z = wish_dir.z * MOVE_SPEED
	body.rotation.y = yaw

	body.move_and_slide()
