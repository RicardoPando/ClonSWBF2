class_name DynamicCameraController
extends Node3D
## Dynamic first/third person camera controller (WebGL 2.0 compatible).
## Owns mouse capture, yaw/pitch rotation, smooth perspective transitions and
## the exact crosshair convergence math: the world aim point under the exact
## viewport center is raycast from the active camera, and the fire direction is
## then computed from the weapon muzzle towards that point (zero parallax error
## between 1st and 3rd person).

const EYE_HEIGHT: float = 1.55
const MOUSE_SENSITIVITY: float = 0.0028
const AIM_RAY_LENGTH: float = 300.0
const MIN_CONVERGE_DISTANCE: float = 0.5

var yaw: float = 0.0
var pitch: float = 0.0
var world_aim_point: Vector3 = Vector3.ZERO
var aim_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var deployed: bool = false

var _follow_target: Node3D = null
var _pitch_pivot: Node3D = null
var _spring_arm: ThirdPersonSpringArm = null
var _camera: Camera3D = null
var _pre_deploy_pos: Vector3 = Vector3(0.0, 9.0, 16.0)
var _aim_exclusions: Array[RID] = []


func _ready() -> void:
	_pitch_pivot = Node3D.new()
	_pitch_pivot.name = "PitchPivot"
	add_child(_pitch_pivot)

	_spring_arm = ThirdPersonSpringArm.new()
	_spring_arm.name = "ThirdPersonSpringArm"
	_pitch_pivot.add_child(_spring_arm)

	_camera = Camera3D.new()
	_camera.name = "PlayerCamera"
	_camera.fov = 70.0
	_camera.current = true
	_spring_arm.add_child(_camera)

	global_position = _pre_deploy_pos
	look_at(Vector3.ZERO, Vector3.UP)


func get_camera() -> Camera3D:
	return _camera


func is_first_person() -> bool:
	return _spring_arm.is_first_person()


func set_follow_target(target: Node3D) -> void:
	_follow_target = target
	deployed = target != null


func set_aim_exclusions(rids: Array[RID]) -> void:
	_aim_exclusions = rids


func toggle_perspective() -> void:
	_spring_arm.set_first_person(not _spring_arm.is_first_person())


func capture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func release_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func handle_mouse_motion(relative: Vector2) -> void:
	yaw = wrapf(yaw - relative.x * MOUSE_SENSITIVITY, -PI, PI)
	pitch = clampf(
		pitch - relative.y * MOUSE_SENSITIVITY,
		PlayerInputFrame.PITCH_MIN_RAD,
		PlayerInputFrame.PITCH_MAX_RAD
	)


func update_camera(dt: float) -> void:
	_spring_arm.step_blend(dt)
	if deployed and _follow_target != null and is_instance_valid(_follow_target):
		global_position = _follow_target.global_position + Vector3(0.0, EYE_HEIGHT, 0.0)
		rotation = Vector3(0.0, yaw, 0.0)
		_pitch_pivot.rotation = Vector3(pitch, 0.0, 0.0)
		if _spring_arm.perspective_blend > 0.9:
			FirstPersonLayerFilter.apply_first_person(_camera)
		elif _spring_arm.perspective_blend < 0.1:
			FirstPersonLayerFilter.apply_third_person(_camera)


## Exact crosshair convergence: ray from the viewport center of the ACTIVE
## camera against the physical world; aim direction from muzzle to that point.
func update_aim_convergence(viewport_size: Vector2, muzzle_global_pos: Vector3) -> void:
	if _camera == null:
		return
	var center: Vector2 = viewport_size * 0.5
	var ray_from: Vector3 = _camera.project_ray_origin(center)
	var ray_normal: Vector3 = _camera.project_ray_normal(center)
	var ray_to: Vector3 = ray_from + ray_normal * AIM_RAY_LENGTH

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_from, ray_to)
	query.exclude = _aim_exclusions
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		world_aim_point = ray_to
	else:
		world_aim_point = hit["position"]

	var to_aim: Vector3 = world_aim_point - muzzle_global_pos
	if to_aim.length() < MIN_CONVERGE_DISTANCE:
		world_aim_point = muzzle_global_pos + ray_normal * MIN_CONVERGE_DISTANCE
		to_aim = world_aim_point - muzzle_global_pos
	if to_aim.length_squared() > 0.000001:
		aim_dir = to_aim.normalized()
