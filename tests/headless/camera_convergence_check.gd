extends SceneTree
## TEST C (Etapa 1): deterministic 1st/3rd person crosshair convergence and
## VisualInstance3D layer filtering check, executed fully headless.
## For each calibration target (10/25/45 m) the crosshair center ray is aligned
## onto the target center in BOTH perspectives; the muzzle-converged impact must
## land within 0.05 m of the same world point in 1P and 3P (zero parallax), and
## the camera cull_mask must hide the LOCAL HeadHelmetMesh (layer 2) only in 1P.

const FIRE_POS: Vector3 = Vector3(8.0, 0.9, 25.0)
const TARGETS: Array[Vector3] = [
	Vector3(2.0, 1.5, 15.1),
	Vector3(8.0, 1.5, 0.1),
	Vector3(2.0, 1.5, -19.9),
]
const TARGET_LABELS: Array[String] = ["10m", "25m", "45m"]

var _arena: SharedArenaBounds = null
var _body: CharacterBody3D = null
var _avatar: SoldierAvatarVisual = null
var _rig: DynamicCameraController = null
var _failures: Array[String] = []
var _frames: int = 0
var _built: bool = false


func _physics_process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_build_world()
		return false
	if _frames < 4:
		return false
	_run_checks()
	if _failures.is_empty():
		print("[TEST C] ALL CAMERA CONVERGENCE CHECKS PASSED")
		quit(0)
	else:
		for f: String in _failures:
			print("[TEST C][FAIL] ", f)
		quit(1)
	return true


func _build_world() -> void:
	if _built:
		return
	_built = true
	DataCatalog.ensure_loaded()
	_arena = SharedArenaBounds.new()
	root.add_child(_arena)
	_arena.ensure_colliders_built()

	_body = CharacterBody3D.new()
	SharedKinematicStepper.configure_character_body(_body)
	root.add_child(_body)
	_body.global_position = FIRE_POS

	var faction: FactionData = DataCatalog.get_faction(1)
	var class_data: ClassData = DataCatalog.get_class_data(1)
	_avatar = SoldierAvatarVisual.create_avatar(faction, class_data, true)
	_body.add_child(_avatar)

	_rig = DynamicCameraController.new()
	root.add_child(_rig)
	_rig.set_follow_target(_avatar)
	_rig.set_aim_exclusions([_body.get_rid()])


func _aim_rig_at(target: Vector3, first_person: bool) -> void:
	var arm: ThirdPersonSpringArm = _rig.get_node("PitchPivot/ThirdPersonSpringArm") as ThirdPersonSpringArm
	arm.set_first_person(first_person)
	arm.perspective_blend = 1.0 if first_person else 0.0
	arm.step_blend(1.0)
	for i: int in range(8):
		_rig.update_camera(1.0 / 30.0)
		var cam: Camera3D = _rig.get_camera()
		var to_target: Vector3 = (target - cam.global_position).normalized()
		_rig.yaw = atan2(-to_target.x, -to_target.z)
		_rig.pitch = clampf(asin(to_target.y), PlayerInputFrame.PITCH_MIN_RAD, PlayerInputFrame.PITCH_MAX_RAD)
	_rig.update_camera(1.0 / 30.0)


func _muzzle_impact(aim_point: Vector3) -> Vector3:
	var muzzle: Vector3 = _avatar.muzzle_point.global_position
	var dir: Vector3 = (aim_point - muzzle).normalized()
	var space: PhysicsDirectSpaceState3D = root.get_world_3d().direct_space_state
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(muzzle, muzzle + dir * 300.0)
	query.exclude = [_body.get_rid()]
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return muzzle + dir * 300.0
	return hit["position"]


func _run_checks() -> void:
	var viewport_size: Vector2 = root.get_visible_rect().size
	print("[TEST C] viewport=", viewport_size)

	var helmet: MeshInstance3D = _avatar.get_node("HeadHelmetMesh") as MeshInstance3D
	if helmet.layers != 2:
		_failures.append("Local HeadHelmetMesh must be on layer 2, got %d" % helmet.layers)
	var cam: Camera3D = _rig.get_camera()
	FirstPersonLayerFilter.apply_first_person(cam)
	if (cam.cull_mask & 2) != 0:
		_failures.append("First person cull_mask must clear layer 2")
	FirstPersonLayerFilter.apply_third_person(cam)
	if (cam.cull_mask & 2) == 0:
		_failures.append("Third person cull_mask must restore layer 2")
	print("[TEST C] layer filter OK (helmet layer=", helmet.layers, ", 1P cull bit2 cleared/restored)")

	for i: int in range(TARGETS.size()):
		var target: Vector3 = TARGETS[i]
		var dist_label: String = TARGET_LABELS[i]

		_aim_rig_at(target, true)
		_rig.update_aim_convergence(viewport_size, _avatar.muzzle_point.global_position)
		var aim_1p: Vector3 = _rig.world_aim_point
		var impact_1p: Vector3 = _muzzle_impact(aim_1p)

		_aim_rig_at(target, false)
		_rig.update_aim_convergence(viewport_size, _avatar.muzzle_point.global_position)
		var aim_3p: Vector3 = _rig.world_aim_point
		var impact_3p: Vector3 = _muzzle_impact(aim_3p)

		var cross_err_1p: float = aim_1p.distance_to(target)
		var cross_err_3p: float = aim_3p.distance_to(target)
		var impact_err_1p: float = impact_1p.distance_to(target)
		var impact_err_3p: float = impact_3p.distance_to(target)
		var diff: float = impact_1p.distance_to(impact_3p)

		print("[TEST C] target ", dist_label,
			" crosshair_err_1p=", snappedf(cross_err_1p, 0.0001),
			" crosshair_err_3p=", snappedf(cross_err_3p, 0.0001),
			" impact_err_1p=", snappedf(impact_err_1p, 0.0001),
			" impact_err_3p=", snappedf(impact_err_3p, 0.0001),
			" diff_1p_3p=", snappedf(diff, 0.0001))

		if cross_err_1p > 0.05 or cross_err_3p > 0.05:
			_failures.append("Crosshair failed to center target %s (1p=%.4f 3p=%.4f)" % [dist_label, cross_err_1p, cross_err_3p])
		if impact_err_1p > 0.05 or impact_err_3p > 0.05:
			_failures.append("Muzzle impact off target %s (1p=%.4f 3p=%.4f)" % [dist_label, impact_err_1p, impact_err_3p])
		if diff > 0.05:
			_failures.append("1P vs 3P impact divergence at %s: %.4f m" % [dist_label, diff])
