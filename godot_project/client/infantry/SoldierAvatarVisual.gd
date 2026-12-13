class_name SoldierAvatarVisual
extends Node3D
## Modular client-side soldier visual built from styled primitive meshes only
## (no external assets, WebGL 2.0 / gl_compatibility safe).
## Hierarchy: BodyMesh (faction/class tinted torso+legs), HeadHelmetMesh
## (layer 2 for the LOCAL avatar so the first-person camera can cull it),
## WeaponRig (active weapon silhouette + MuzzlePoint) and JetpackRig
## (CPUParticles3D + procedural AudioStreamGenerator driven by the replicated
## jetpack_active flag). Reacts procedurally to the replicated anim_state_id.

const LOCAL_HEAD_LAYER: int = 1 << 1

var muzzle_point: Node3D = null

var _body_mesh: MeshInstance3D = null
var _head_helmet_mesh: MeshInstance3D = null
var _weapon_rig: Node3D = null
var _jetpack_particles: CPUParticles3D = null
var _jetpack_audio: AudioStreamPlayer3D = null
var _jetpack_generator: AudioStreamGenerator = null
var _audio_phase: float = 0.0
var _jetpack_active: bool = false
var _roll_spin: float = 0.0
var _anim_state: int = 0


static func create_avatar(faction: FactionData, class_data: ClassData, is_local: bool) -> SoldierAvatarVisual:
	var avatar: SoldierAvatarVisual = SoldierAvatarVisual.new()
	avatar.name = "SoldierAvatar"
	avatar._build(faction, class_data, is_local)
	return avatar


func _build(faction: FactionData, class_data: ClassData, is_local: bool) -> void:
	var primary_col: Color = faction.primary_color if faction != null else Color(0.5, 0.5, 0.5, 1.0)
	var secondary_col: Color = faction.secondary_color if faction != null else Color(0.3, 0.3, 0.3, 1.0)
	var accent_col: Color = class_data.armor_accent_color if class_data != null else Color(0.8, 0.8, 0.8, 1.0)

	_body_mesh = MeshInstance3D.new()
	_body_mesh.name = "BodyMesh"
	var torso: BoxMesh = BoxMesh.new()
	torso.size = Vector3(0.58, 0.72, 0.36)
	_body_mesh.mesh = torso
	_body_mesh.material_override = _make_mat(primary_col)
	_body_mesh.position = Vector3(0.0, 0.30, 0.0)
	add_child(_body_mesh)

	var legs: MeshInstance3D = MeshInstance3D.new()
	legs.name = "LegsMesh"
	var legs_box: BoxMesh = BoxMesh.new()
	legs_box.size = Vector3(0.44, 0.62, 0.30)
	legs.mesh = legs_box
	legs.material_override = _make_mat(secondary_col)
	legs.position = Vector3(0.0, -0.45, 0.0)
	add_child(legs)

	var chest_plate: MeshInstance3D = MeshInstance3D.new()
	chest_plate.name = "ArmorAccentMesh"
	var plate: BoxMesh = BoxMesh.new()
	plate.size = Vector3(0.62, 0.20, 0.40)
	chest_plate.mesh = plate
	chest_plate.material_override = _make_mat(accent_col)
	chest_plate.position = Vector3(0.0, 0.42, 0.0)
	add_child(chest_plate)

	_head_helmet_mesh = MeshInstance3D.new()
	_head_helmet_mesh.name = "HeadHelmetMesh"
	var helmet: SphereMesh = SphereMesh.new()
	helmet.radius = 0.24
	helmet.height = 0.48
	helmet.radial_segments = 16
	helmet.rings = 8
	_head_helmet_mesh.mesh = helmet
	_head_helmet_mesh.material_override = _make_mat(primary_col.darkened(0.25))
	_head_helmet_mesh.position = Vector3(0.0, 0.86, 0.0)
	if is_local:
		_head_helmet_mesh.layers = LOCAL_HEAD_LAYER
	add_child(_head_helmet_mesh)

	var visor: MeshInstance3D = MeshInstance3D.new()
	visor.name = "VisorMesh"
	var visor_box: BoxMesh = BoxMesh.new()
	visor_box.size = Vector3(0.34, 0.10, 0.12)
	visor.mesh = visor_box
	visor.material_override = _make_mat(accent_col.lightened(0.3))
	visor.position = Vector3(0.0, 0.02, -0.20)
	if is_local:
		visor.layers = LOCAL_HEAD_LAYER
	_head_helmet_mesh.add_child(visor)

	_weapon_rig = Node3D.new()
	_weapon_rig.name = "WeaponRig"
	_weapon_rig.position = Vector3(0.34, 0.28, -0.15)
	add_child(_weapon_rig)

	var weapon_mesh: MeshInstance3D = MeshInstance3D.new()
	weapon_mesh.name = "WeaponSilhouette"
	var barrel: BoxMesh = BoxMesh.new()
	var tracer: Color = Color(0.2, 0.2, 0.25, 1.0)
	if class_data != null and class_data.primary_weapon != null:
		tracer = class_data.primary_weapon.tracer_color
	var len_scale: float = 0.85
	if class_data != null and class_data.primary_weapon != null:
		len_scale = clampf(class_data.primary_weapon.max_range_m / 120.0, 0.25, 1.4)
	barrel.size = Vector3(0.10, 0.14, 0.75 * len_scale)
	weapon_mesh.mesh = barrel
	var weapon_mat: StandardMaterial3D = _make_mat(Color(0.12, 0.13, 0.16, 1.0))
	weapon_mat.emission_enabled = true
	weapon_mat.emission = tracer
	weapon_mat.emission_energy_multiplier = 0.6
	weapon_mesh.material_override = weapon_mat
	weapon_mesh.position = Vector3(0.0, 0.0, -0.25)
	_weapon_rig.add_child(weapon_mesh)

	muzzle_point = Node3D.new()
	muzzle_point.name = "MuzzlePoint"
	muzzle_point.position = Vector3(0.0, 0.0, -0.65 * len_scale)
	_weapon_rig.add_child(muzzle_point)

	var jetpack_rig: Node3D = Node3D.new()
	jetpack_rig.name = "JetpackRig"
	jetpack_rig.position = Vector3(0.0, 0.34, 0.26)
	add_child(jetpack_rig)

	var pack_mesh: MeshInstance3D = MeshInstance3D.new()
	pack_mesh.name = "JetpackMesh"
	var pack_box: BoxMesh = BoxMesh.new()
	pack_box.size = Vector3(0.42, 0.46, 0.18)
	pack_mesh.mesh = pack_box
	pack_mesh.material_override = _make_mat(secondary_col.darkened(0.2))
	jetpack_rig.add_child(pack_mesh)
	jetpack_rig.visible = class_data != null and class_data.has_jetpack

	_jetpack_particles = CPUParticles3D.new()
	_jetpack_particles.name = "JetpackParticles"
	_jetpack_particles.emitting = false
	_jetpack_particles.amount = 24
	_jetpack_particles.lifetime = 0.35
	_jetpack_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_jetpack_particles.emission_sphere_radius = 0.08
	_jetpack_particles.direction = Vector3(0.0, -1.0, 0.0)
	_jetpack_particles.spread = 12.0
	_jetpack_particles.initial_velocity_min = 3.5
	_jetpack_particles.initial_velocity_max = 5.5
	_jetpack_particles.gravity = Vector3(0.0, -2.0, 0.0)
	_jetpack_particles.scale_amount_min = 0.06
	_jetpack_particles.scale_amount_max = 0.14
	var flame_mat: StandardMaterial3D = _make_mat(Color(1.0, 0.62, 0.18, 1.0))
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(1.0, 0.55, 0.15, 1.0)
	flame_mat.emission_energy_multiplier = 2.2
	_jetpack_particles.material_override = flame_mat
	_jetpack_particles.position = Vector3(0.0, -0.28, 0.0)
	jetpack_rig.add_child(_jetpack_particles)

	_jetpack_generator = AudioStreamGenerator.new()
	_jetpack_generator.mix_rate = 22050.0
	_jetpack_generator.buffer_length = 0.25
	_jetpack_audio = AudioStreamPlayer3D.new()
	_jetpack_audio.name = "JetpackAudio"
	_jetpack_audio.stream = _jetpack_generator
	_jetpack_audio.volume_db = -14.0
	_jetpack_audio.unit_size = 2.0
	jetpack_rig.add_child(_jetpack_audio)


func set_jetpack_active(active: bool) -> void:
	_jetpack_active = active
	if _jetpack_particles != null:
		_jetpack_particles.emitting = active
	if active and _jetpack_audio != null and not _jetpack_audio.playing:
		_jetpack_audio.play()
	elif not active and _jetpack_audio != null and _jetpack_audio.playing:
		_jetpack_audio.stop()


func set_anim_state(anim_state_id: int) -> void:
	_anim_state = anim_state_id


func _process(delta: float) -> void:
	match _anim_state:
		BinaryStreamCodec.ANIM_SPRINT:
			rotation.x = lerpf(rotation.x, 0.16, clampf(10.0 * delta, 0.0, 1.0))
			scale.y = lerpf(scale.y, 1.0, clampf(12.0 * delta, 0.0, 1.0))
		BinaryStreamCodec.ANIM_ROLL:
			_roll_spin += delta * 12.0
			rotation.x = -_roll_spin
			scale.y = 0.5
		BinaryStreamCodec.ANIM_JETPACK, BinaryStreamCodec.ANIM_AIRBORNE:
			rotation.x = lerpf(rotation.x, -0.12, clampf(8.0 * delta, 0.0, 1.0))
			scale.y = lerpf(scale.y, 1.0, clampf(12.0 * delta, 0.0, 1.0))
		_:
			rotation.x = lerpf(rotation.x, 0.0, clampf(10.0 * delta, 0.0, 1.0))
			scale.y = lerpf(scale.y, 1.0, clampf(12.0 * delta, 0.0, 1.0))
	if _anim_state != BinaryStreamCodec.ANIM_ROLL:
		_roll_spin = 0.0
	if _jetpack_active:
		_feed_jetpack_audio()


func _feed_jetpack_audio() -> void:
	if _jetpack_audio == null or not _jetpack_audio.playing:
		return
	var playback: AudioStreamGeneratorPlayback = _jetpack_audio.get_stream_playback() as AudioStreamGeneratorPlayback
	if playback == null:
		return
	var frames_available: int = mini(playback.get_frames_available(), 256)
	for i: int in range(frames_available):
		_audio_phase += 0.035
		var tone: float = sin(_audio_phase * TAU * 2.2) * 0.22
		var noise: float = (randf() - 0.5) * 0.30
		var sample: float = (tone + noise) * 0.5
		playback.push_frame(Vector2(sample, sample))


static func _make_mat(col: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.55
	return mat
