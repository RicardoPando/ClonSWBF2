class_name TacticalMobilityFSM
extends Node
## Server-authoritative tactical mobility state machine. Coordinates exclusive
## transitions between GROUND_LOCOMOTION (walk/sprint), StateRoll and the
## JetpackThrusterState, resolving all resource gates against VitalResources.

enum FsmState { GROUND_LOCOMOTION = 0, ROLL = 1 }

var _body: CharacterBody3D = null
var _vitals: VitalResources = null
var _class_data: ClassData = null

var _state: int = FsmState.GROUND_LOCOMOTION
var _roll_elapsed: float = 0.0
var _roll_direction: Vector3 = Vector3.ZERO
var _prev_roll_held: bool = false
var _capsule_reduced: bool = false


func configure(body: CharacterBody3D, vitals: VitalResources, class_data: ClassData) -> void:
	_body = body
	_vitals = vitals
	_class_data = class_data
	_state = FsmState.GROUND_LOCOMOTION
	_roll_elapsed = 0.0
	_roll_direction = Vector3.ZERO
	_prev_roll_held = false
	_capsule_reduced = false


func is_capsule_reduced() -> bool:
	return _capsule_reduced


func is_rolling() -> bool:
	return _state == FsmState.ROLL


## Resolves the authoritative MovementParams for this physics tick.
func resolve_movement_params(
	frame: PlayerInputFrame,
	dt: float,
	walk_speed: float,
	sprint_speed: float
) -> SharedKinematicStepper.MovementParams:
	var params: SharedKinematicStepper.MovementParams = SharedKinematicStepper.MovementParams.new()
	params.walk_speed = walk_speed
	params.sprint_speed = sprint_speed
	params.jetpack_max_horizontal_speed = sprint_speed * 1.2

	if _state == FsmState.ROLL:
		_roll_elapsed += dt
		var progress: float = _roll_elapsed / maxf(0.01, _class_data.roll_duration_sec)
		if progress >= 1.0:
			_end_roll()
		else:
			params.roll_active = true
			params.roll_direction = _roll_direction
			params.roll_speed = StateRoll.speed_at_progress(progress, _class_data.roll_impulse_speed)
			return params

	# Roll trigger (edge-detected; held button cannot chain rolls).
	var roll_held: bool = frame.is_roll_pressed()
	if roll_held and not _prev_roll_held:
		_try_start_roll(frame)
	_prev_roll_held = roll_held

	if _state == FsmState.ROLL:
		params.roll_active = true
		params.roll_direction = _roll_direction
		params.roll_speed = StateRoll.speed_at_progress(0.0, _class_data.roll_impulse_speed)
		return params

	var grounded: bool = _body.is_on_floor()
	var moving: bool = Vector2(frame.move_x, frame.move_z).length_squared() > 0.01

	if not grounded and frame.is_jump_pressed():
		if _class_data.has_jetpack:
			if _vitals.try_consume_stamina_continuous(_class_data.jetpack_stamina_cost_per_sec, dt):
				params.jetpack_active = true
				params.jetpack_thrust_accel = _class_data.jetpack_thrust_accel
				params.jetpack_horizontal_accel = _class_data.jetpack_horizontal_accel
				params.jetpack_max_rise_speed = _class_data.jetpack_max_rise_speed
			else:
				_vitals.mark_action_blocked()
		else:
			_vitals.mark_action_blocked()

	if grounded and moving and frame.is_sprint_pressed() and not params.jetpack_active:
		if _vitals.try_consume_stamina_continuous(_class_data.sprint_stamina_cost_per_sec, dt):
			params.sprint_active = true
		elif _vitals.stamina <= 0.0:
			_vitals.mark_action_blocked()

	return params


func _try_start_roll(frame: PlayerInputFrame) -> void:
	if not _body.is_on_floor():
		return
	if _vitals.roll_cooldown_rem > 0.0:
		_vitals.mark_action_blocked()
		return
	if not _vitals.try_consume_stamina_instant(_class_data.roll_stamina_cost):
		_vitals.mark_action_blocked()
		return
	_state = FsmState.ROLL
	_roll_elapsed = 0.0
	_roll_direction = StateRoll.resolve_roll_direction(frame.yaw, frame.move_x, frame.move_z)
	_vitals.roll_cooldown_rem = _class_data.roll_cooldown_sec
	SharedKinematicStepper.set_capsule_height(
		_body, _class_data.capsule_height_standing, _class_data.capsule_height_rolling
	)
	_capsule_reduced = true


func _end_roll() -> void:
	_state = FsmState.GROUND_LOCOMOTION
	_roll_elapsed = 0.0
	_try_restore_capsule()


## Restores the standing capsule only when there is headroom clearance;
## retries happen every tick while the player remains under a low obstacle.
func _try_restore_capsule() -> void:
	if not _capsule_reduced:
		return
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	var standing_shape: CapsuleShape3D = CapsuleShape3D.new()
	standing_shape.radius = SharedKinematicStepper.CAPSULE_RADIUS
	standing_shape.height = _class_data.capsule_height_standing
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = standing_shape
	query.transform = _body.global_transform
	query.collision_mask = _body.collision_mask
	query.exclude = [_body.get_rid()]
	var hits: Array[Dictionary] = space.intersect_shape(query, 1)
	if hits.is_empty():
		SharedKinematicStepper.set_capsule_height(
			_body, _class_data.capsule_height_standing, _class_data.capsule_height_standing
		)
		_capsule_reduced = false


func step_tick(_dt: float) -> void:
	if _capsule_reduced and _state != FsmState.ROLL:
		_try_restore_capsule()
