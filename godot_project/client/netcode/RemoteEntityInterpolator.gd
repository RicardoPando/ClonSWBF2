class_name RemoteEntityInterpolator
extends Node
## Buffers timestamped server snapshots for remote entities and smoothly
## interpolates position and yaw at a 100 ms (3 ticks) interpolation delay.

const INTERP_DELAY_MS: int = 100
const MAX_HISTORY_PER_ENTITY: int = 32


class SnapshotSample extends RefCounted:
	var recv_ms: int = 0
	var server_tick: int = 0
	var pos: Vector3 = Vector3.ZERO
	var yaw: float = 0.0

	func _init(p_recv_ms: int, p_tick: int, p_pos: Vector3, p_yaw: float) -> void:
		recv_ms = p_recv_ms
		server_tick = p_tick
		pos = p_pos
		yaw = p_yaw


class RemoteEntityTrack extends RefCounted:
	var entity_id: int = 0
	var visual_node: Node3D = null
	var samples: Array[SnapshotSample] = []


var _tracks: Dictionary = {}
var _entities_root: Node3D = null


func set_entities_root(root: Node3D) -> void:
	_entities_root = root


func clear_all() -> void:
	for id_variant: Variant in _tracks.keys():
		var track: RemoteEntityTrack = _tracks[int(id_variant)]
		if track.visual_node != null and is_instance_valid(track.visual_node):
			track.visual_node.queue_free()
	_tracks.clear()


func push_snapshot(
	server_tick: int,
	entities: Array[BinaryStreamCodec.EntitySnapshotState],
	local_peer_id: int
) -> void:
	var now_ms: int = Time.get_ticks_msec()
	var seen_ids: Dictionary = {}

	for ent: BinaryStreamCodec.EntitySnapshotState in entities:
		if ent.entity_id == local_peer_id:
			continue
		seen_ids[ent.entity_id] = true

		var track: RemoteEntityTrack = null
		if _tracks.has(ent.entity_id):
			track = _tracks[ent.entity_id]
		else:
			track = RemoteEntityTrack.new()
			track.entity_id = ent.entity_id
			track.visual_node = _create_remote_avatar(ent.entity_id, ent.position, ent.yaw)
			_tracks[ent.entity_id] = track

		if not track.samples.is_empty():
			var last_sample: SnapshotSample = track.samples[track.samples.size() - 1]
			if server_tick <= last_sample.server_tick:
				continue

		track.samples.append(SnapshotSample.new(now_ms, server_tick, ent.position, ent.yaw))
		while track.samples.size() > MAX_HISTORY_PER_ENTITY:
			track.samples.pop_front()

	var to_remove: Array[int] = []
	for id_variant: Variant in _tracks.keys():
		var eid: int = int(id_variant)
		if not seen_ids.has(eid):
			to_remove.append(eid)

	for eid: int in to_remove:
		var track: RemoteEntityTrack = _tracks[eid]
		if track.visual_node != null and is_instance_valid(track.visual_node):
			track.visual_node.queue_free()
		_tracks.erase(eid)


func _process(_delta: float) -> void:
	if _tracks.is_empty():
		return

	var render_time_ms: int = Time.get_ticks_msec() - INTERP_DELAY_MS
	for id_variant: Variant in _tracks.keys():
		var track: RemoteEntityTrack = _tracks[int(id_variant)]
		var node: Node3D = track.visual_node
		if node == null or track.samples.is_empty():
			continue

		var count: int = track.samples.size()
		if count == 1 or render_time_ms <= track.samples[0].recv_ms:
			node.global_position = track.samples[0].pos
			node.rotation.y = track.samples[0].yaw
			continue

		var newest: SnapshotSample = track.samples[count - 1]
		if render_time_ms >= newest.recv_ms:
			node.global_position = newest.pos
			node.rotation.y = newest.yaw
			continue

		for i: int in range(count - 1):
			var s0: SnapshotSample = track.samples[i]
			var s1: SnapshotSample = track.samples[i + 1]
			if s0.recv_ms <= render_time_ms and render_time_ms <= s1.recv_ms:
				var span: float = maxf(1.0, float(s1.recv_ms - s0.recv_ms))
				var t: float = clampf(float(render_time_ms - s0.recv_ms) / span, 0.0, 1.0)
				node.global_position = s0.pos.lerp(s1.pos, t)
				node.rotation.y = lerp_angle(s0.yaw, s1.yaw, t)
				break


func _create_remote_avatar(entity_id: int, initial_pos: Vector3, initial_yaw: float) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "RemoteAvatar_%d" % entity_id

	var body_color: Color = color_for_peer_id(entity_id)
	var mesh_inst: MeshInstance3D = build_avatar_mesh(body_color)
	root.add_child(mesh_inst)

	if _entities_root != null:
		_entities_root.add_child(root)
	root.global_position = initial_pos
	root.rotation.y = initial_yaw
	return root


static func color_for_peer_id(peer_id: int) -> Color:
	var palette: Array[Color] = [
		Color(0.20, 0.72, 0.98, 1.0),
		Color(0.96, 0.42, 0.28, 1.0),
		Color(0.32, 0.88, 0.48, 1.0),
		Color(0.96, 0.78, 0.24, 1.0),
		Color(0.76, 0.44, 0.96, 1.0),
		Color(0.26, 0.86, 0.82, 1.0),
	]
	return palette[absi(peer_id - 1) % palette.size()]


static func build_avatar_mesh(body_color: Color) -> MeshInstance3D:
	var capsule_mesh: CapsuleMesh = CapsuleMesh.new()
	capsule_mesh.radius = SharedKinematicStepper.CAPSULE_RADIUS
	capsule_mesh.height = SharedKinematicStepper.CAPSULE_HEIGHT
	capsule_mesh.radial_segments = 16
	capsule_mesh.rings = 4

	var body_mat: StandardMaterial3D = StandardMaterial3D.new()
	body_mat.albedo_color = body_color
	body_mat.roughness = 0.45

	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = "BodyMesh"
	mesh_inst.mesh = capsule_mesh
	mesh_inst.material_override = body_mat

	var visor: MeshInstance3D = MeshInstance3D.new()
	visor.name = "VisorMesh"
	var visor_box: BoxMesh = BoxMesh.new()
	visor_box.size = Vector3(0.46, 0.18, 0.24)
	var visor_mat: StandardMaterial3D = StandardMaterial3D.new()
	visor_mat.albedo_color = Color(0.08, 0.10, 0.14, 1.0)
	visor_mat.roughness = 0.2
	visor.mesh = visor_box
	visor.material_override = visor_mat
	visor.position = Vector3(0.0, 0.42, -0.32)
	mesh_inst.add_child(visor)

	return mesh_inst
