class_name AuthoritativeInfantryBody
extends CharacterBody3D
## Server-only authoritative infantry CharacterBody3D simulated at 30 Hz.
## Governs hp/ammo/stamina (VitalResources), tactical mobility (TacticalMobilityFSM),
## authoritative fire validation (fire rate, ammo, anti aim-spoof raycast) and
## the replicated mobility/animation state flags.

const MUZZLE_LOCAL_OFFSET: Vector3 = Vector3(0.0, 0.55, 0.0)
const MUZZLE_FORWARD_OFFSET: float = 0.45
const MAX_AIM_DEVIATION_RAD: float = 0.70
const RECENT_FIRE_TICKS: int = 3

var faction_data: FactionData = null
var class_data: ClassData = null
var weapon: WeaponData = null
var effective_walk_speed: float = 6.0
var effective_sprint_speed: float = 9.5

var current_pitch: float = 0.0
var mobility_state: int = BinaryStreamCodec.MOBILITY_IDLE_WALK
var state_flags: int = 0
var anim_state_id: int = BinaryStreamCodec.ANIM_IDLE
var last_aim_hit_pos: Vector3 = Vector3.ZERO

var _fire_cooldown_rem: float = 0.0
var _recent_fire_rem: int = 0

@onready var vitals: VitalResources = $VitalResources
@onready var mobility_fsm: TacticalMobilityFSM = $TacticalMobilityFSM


func _ready() -> void:
	SharedKinematicStepper.apply_motion_params(self)


func configure_loadout(p_faction: FactionData, p_class: ClassData) -> void:
	faction_data = p_faction
	class_data = p_class
	weapon = p_class.primary_weapon
	effective_walk_speed = p_class.walk_speed * p_faction.speed_modifier
	effective_sprint_speed = p_class.sprint_speed * p_faction.speed_modifier
	vitals.configure(p_class, p_faction, weapon)
	mobility_fsm.configure(self, vitals, p_class)
	SharedKinematicStepper.set_capsule_height(self, p_class.capsule_height_standing, p_class.capsule_height_standing)


func step_authoritative(frame: PlayerInputFrame, dt: float) -> void:
	if class_data == null:
		return
	vitals.clear_action_blocked()
	current_pitch = frame.pitch

	var params: SharedKinematicStepper.MovementParams = mobility_fsm.resolve_movement_params(
		frame, dt, effective_walk_speed, effective_sprint_speed
	)
	SharedKinematicStepper.step_body_ex(self, frame, dt, params)
	mobility_fsm.step_tick(dt)
	_handle_fire(frame, dt)
	vitals.step_tick(dt)
	_update_replicated_state(frame, params)


func _handle_fire(frame: PlayerInputFrame, dt: float) -> void:
	_fire_cooldown_rem = maxf(0.0, _fire_cooldown_rem - dt)

	if frame.is_reload_pressed():
		vitals.start_reload()

	if _recent_fire_rem > 0:
		_recent_fire_rem -= 1

	if not frame.is_fire_pressed():
		return
	if weapon == null:
		return
	if _fire_cooldown_rem > 0.0:
		return
	if vitals.is_reloading():
		vitals.mark_action_blocked()
		return
	if not vitals.try_consume_ammo(1):
		vitals.mark_action_blocked()
		return

	_fire_cooldown_rem = 1.0 / maxf(0.05, weapon.fire_rate_rps)

	# Anti aim-spoofing: the client-supplied aim direction must stay within a
	# plausible cone around the (yaw, pitch) forward vector of the active camera.
	var forward: Vector3 = PlayerInputFrame.forward_from_yaw_pitch(frame.yaw, frame.pitch)
	var aim: Vector3 = frame.aim_dir
	if aim.length_squared() < 0.0001 or forward.angle_to(aim) > MAX_AIM_DEVIATION_RAD:
		aim = forward

	var origin: Vector3 = global_position + MUZZLE_LOCAL_OFFSET + Vector3(
		-sin(frame.yaw), 0.0, -cos(frame.yaw)
	) * MUZZLE_FORWARD_OFFSET
	var ray_end: Vector3 = origin + aim * weapon.max_range_m
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, ray_end)
	query.exclude = [get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		last_aim_hit_pos = ray_end
	else:
		last_aim_hit_pos = hit["position"]
	_recent_fire_rem = RECENT_FIRE_TICKS


func _update_replicated_state(
	frame: PlayerInputFrame,
	params: SharedKinematicStepper.MovementParams
) -> void:
	state_flags = 0
	if params.jetpack_active:
		state_flags |= BinaryStreamCodec.STATE_FLAG_JETPACK_ACTIVE
	if mobility_fsm.is_capsule_reduced():
		state_flags |= BinaryStreamCodec.STATE_FLAG_COLLIDER_REDUCED
	if _recent_fire_rem > 0:
		state_flags |= BinaryStreamCodec.STATE_FLAG_RECENT_FIRE

	var moving: bool = Vector2(frame.move_x, frame.move_z).length_squared() > 0.01
	if mobility_fsm.is_rolling():
		mobility_state = BinaryStreamCodec.MOBILITY_ROLL
		anim_state_id = BinaryStreamCodec.ANIM_ROLL
	elif params.jetpack_active:
		mobility_state = BinaryStreamCodec.MOBILITY_JETPACK
		anim_state_id = BinaryStreamCodec.ANIM_JETPACK
	elif params.sprint_active and moving:
		mobility_state = BinaryStreamCodec.MOBILITY_SPRINT
		anim_state_id = BinaryStreamCodec.ANIM_SPRINT
	elif not is_on_floor():
		mobility_state = BinaryStreamCodec.MOBILITY_AIRBORNE
		anim_state_id = BinaryStreamCodec.ANIM_AIRBORNE
	else:
		mobility_state = BinaryStreamCodec.MOBILITY_IDLE_WALK
		anim_state_id = BinaryStreamCodec.ANIM_WALK if moving else BinaryStreamCodec.ANIM_IDLE
