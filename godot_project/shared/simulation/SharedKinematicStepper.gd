class_name SharedKinematicStepper
extends RefCounted
## Pure deterministic 30 Hz CharacterBody3D kinematic simulation step shared
## identically between the authoritative server and client prediction/re-simulation.
## Etapa 1: extended infantry step with sprint/roll/jetpack MovementParams resolved
## authoritatively on the server and optimistically mirrored by client prediction.

const FIXED_DT: float = 1.0 / 30.0
const MOVE_SPEED: float = 8.0
const JUMP_VELOCITY: float = 7.5
const GRAVITY: float = 20.0
const CAPSULE_RADIUS: float = 0.4
const CAPSULE_HEIGHT: float = 1.8
const BODY_COLLIDER_NAME: String = "BodyCapsuleCollider"


class MovementParams extends RefCounted:
	var walk_speed: float = SharedKinematicStepper.MOVE_SPEED
	var sprint_speed: float = 12.0
	var sprint_active: bool = false
	var roll_active: bool = false
	var roll_direction: Vector3 = Vector3.ZERO
	var roll_speed: float = 0.0
	var jetpack_active: bool = false
	var jetpack_thrust_accel: float = 0.0
	var jetpack_horizontal_accel: float = 0.0
	var jetpack_max_rise_speed: float = 0.0
	var jetpack_max_horizontal_speed: float = 7.0
	var jump_velocity: float = SharedKinematicStepper.JUMP_VELOCITY
	var gravity: float = SharedKinematicStepper.GRAVITY


static func apply_motion_params(body: CharacterBody3D) -> void:
	body.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	body.up_direction = Vector3.UP
	body.floor_stop_on_slope = true
	body.floor_max_angle = deg_to_rad(46.0)
	body.floor_snap_length = 0.1


static func configure_character_body(body: CharacterBody3D) -> void:
	apply_motion_params(body)
	var col_shape: CollisionShape3D = CollisionShape3D.new()
	col_shape.name = BODY_COLLIDER_NAME
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = CAPSULE_RADIUS
	capsule.height = CAPSULE_HEIGHT
	col_shape.shape = capsule
	body.add_child(col_shape)


## Legacy Etapa 0 step retained for backwards compatibility (plain walk/jump).
static func step_body(body: CharacterBody3D, input: PlayerInputFrame, dt: float = FIXED_DT) -> void:
	var params: MovementParams = MovementParams.new()
	params.walk_speed = MOVE_SPEED
	step_body_ex(body, input, dt, params)


## Extended infantry step. All resource gating is resolved by the caller
## (server TacticalMobilityFSM authoritatively, client predictor optimistically).
static func step_body_ex(
	body: CharacterBody3D,
	input: PlayerInputFrame,
	dt: float,
	params: MovementParams
) -> void:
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

	if params.roll_active:
		if grounded:
			if body.velocity.y < 0.0:
				body.velocity.y = 0.0
		else:
			body.velocity.y -= params.gravity * dt
		body.velocity.x = params.roll_direction.x * params.roll_speed
		body.velocity.z = params.roll_direction.z * params.roll_speed
	elif params.jetpack_active and not grounded:
		body.velocity.y = JetpackThrusterState.integrate_rise_velocity(
			body.velocity.y, params.jetpack_thrust_accel, params.gravity, params.jetpack_max_rise_speed, dt
		)
		var h_vel: Vector2 = JetpackThrusterState.integrate_horizontal_velocity(
			Vector2(body.velocity.x, body.velocity.z),
			Vector2(wish_dir.x, wish_dir.z),
			params.jetpack_horizontal_accel,
			params.jetpack_max_horizontal_speed,
			dt
		)
		body.velocity.x = h_vel.x
		body.velocity.z = h_vel.y
	else:
		if grounded:
			if body.velocity.y < 0.0:
				body.velocity.y = 0.0
			if input.is_jump_pressed():
				body.velocity.y = params.jump_velocity
		else:
			body.velocity.y -= params.gravity * dt
		var speed: float = params.sprint_speed if params.sprint_active else params.walk_speed
		body.velocity.x = wish_dir.x * speed
		body.velocity.z = wish_dir.z * speed

	body.rotation.y = yaw
	body.move_and_slide()


## Adjusts the capsule height keeping the feet planted on the ground.
## standing=true restores full height; standing=false shrinks to rolling height.
static func set_capsule_height(
	body: CharacterBody3D,
	standing_height: float,
	target_height: float
) -> void:
	var col: CollisionShape3D = body.get_node_or_null(BODY_COLLIDER_NAME) as CollisionShape3D
	if col == null or not (col.shape is CapsuleShape3D):
		return
	var capsule: CapsuleShape3D = col.shape as CapsuleShape3D
	capsule.height = target_height
	col.position.y = (target_height - standing_height) * 0.5


static func get_capsule_height(body: CharacterBody3D) -> float:
	var col: CollisionShape3D = body.get_node_or_null(BODY_COLLIDER_NAME) as CollisionShape3D
	if col == null or not (col.shape is CapsuleShape3D):
		return 0.0
	return (col.shape as CapsuleShape3D).height
