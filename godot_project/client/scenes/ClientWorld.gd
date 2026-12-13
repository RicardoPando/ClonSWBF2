class_name ClientWorld
extends Node3D
## WebGL 2.0 (gl_compatibility) client world controller - Etapa 1.
## Deploy menu -> binary deploy handshake -> authoritative infantry prediction,
## dynamic 1st/3rd person camera with exact crosshair convergence, tactical HUD
## fed by owner-only vital deltas, remote SoldierAvatarVisual interpolation and
## F3 convergence/tracer debugging. Etapa 0 telemetry (F1/F2/F4) preserved.

const YAW_TURN_SPEED: float = 2.4
const LOCAL_EYE_MUZZLE_OFFSET: Vector3 = Vector3(0.0, 0.55, 0.0)
const TRACER_LIFETIME_MS: int = 120

@onready var _arena_collision: SharedArenaBounds = $ArenaCollision
@onready var _arena_visuals: Node3D = $ArenaVisuals
@onready var _entities_root: Node3D = $EntitiesRoot
@onready var _prediction_engine: ClientPredictionEngine = $ClientPredictionEngine
@onready var _interpolator: RemoteEntityInterpolator = $RemoteEntityInterpolator
@onready var _camera_rig: DynamicCameraController = $DynamicCameraController
@onready var _deploy_menu: DeployMenu = $DeployMenuLayer/DeployMenu
@onready var _hud: TacticalHUD = $TacticalHUD

var _host: String = "127.0.0.1"
var _port: int = 9090
var _use_tls: bool = false
var _sim_latency_ms: int = 0
var _ca_cert_path: String = ""

var _client_peer: WebSocketClientPeer = WebSocketClientPeer.new()
var _local_body: CharacterBody3D = null
var _local_avatar: SoldierAvatarVisual = null
var _connection_status: String = "Connecting..."
var _last_reject_msg: String = "None"
var _renderer_name: String = ""
var _deployed: bool = false
var _deploy_pending: bool = false
var _menu_open: bool = true
var _faction_id: int = 0
var _class_id: int = 0
var _weapon_id: int = 0
var _own_mobility_state: int = 0
var _own_prev_fire_flag: bool = false
var _own_aim_hit_pos: Vector3 = Vector3.ZERO
var _debug_traces_enabled: bool = false
var _tracers: Array[Dictionary] = []
var _tracer_mesh_inst: MeshInstance3D = null
var _aim_marker: MeshInstance3D = null


func configure(
	host: String,
	port: int,
	use_tls: bool = false,
	sim_latency_ms: int = 0,
	ca_cert_path: String = ""
) -> void:
	_host = host
	_port = port
	_use_tls = use_tls
	_sim_latency_ms = maxi(0, sim_latency_ms)
	_ca_cert_path = ca_cert_path


func _ready() -> void:
	_ensure_input_actions()
	if _arena_collision != null:
		_arena_collision.ensure_colliders_built()
	_build_arena_visuals()
	_build_debug_tracer_nodes()

	_renderer_name = RenderingServer.get_current_rendering_method()
	_interpolator.set_entities_root(_entities_root)
	_interpolator.entity_fired.connect(_on_entity_fired)

	_hud.latency_toggled.connect(_on_toggle_latency_pressed)
	_hud.tamper_requested.connect(_on_tamper_pressed)
	_deploy_menu.deploy_requested.connect(_on_deploy_requested)
	_deploy_menu.open_menu()

	_client_peer.connected.connect(_on_ws_connected)
	_client_peer.disconnected.connect(_on_ws_disconnected)
	_client_peer.binary_packet_received.connect(_on_binary_packet_received)
	_client_peer.set_simulated_rtt_ms(_sim_latency_ms)

	var ws_url: String = TlsTunnelConfig.build_ws_url(_host, _port, _use_tls)
	var tls_opts: TLSOptions = TlsTunnelConfig.create_client_tls_options(_use_tls, _ca_cert_path)
	var err: Error = _client_peer.connect_to_url(ws_url, tls_opts)
	if err == OK:
		_connection_status = "Connecting to %s" % ws_url
	else:
		_connection_status = "Connect error (%d) %s" % [err, ws_url]
	_hud.set_latency_button_label("[F1] Latencia: %d ms" % _sim_latency_ms)


func _exit_tree() -> void:
	_client_peer.close_connection()


static func _ensure_input_actions() -> void:
	_add_key_action("sprint", [KEY_SHIFT])
	_add_key_action("roll", [KEY_CTRL, KEY_ALT])
	_add_key_action("reload", [KEY_R])
	_add_key_action("toggle_camera", [KEY_V])
	_add_key_action("deploy_menu", [KEY_M])
	_add_key_action("debug_aim_trace", [KEY_F3])
	_add_key_action("toggle_telemetry", [KEY_F4])
	if not InputMap.has_action("fire"):
		InputMap.add_action("fire")
		var ev: InputEventMouseButton = InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("fire", ev)


static func _add_key_action(action: String, physical_keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for key_variant: Variant in physical_keys:
		var key: int = int(key_variant)
		var exists: bool = false
		for ev: InputEvent in InputMap.action_get_events(action):
			if ev is InputEventKey and (ev as InputEventKey).physical_keycode == key:
				exists = true
				break
		if not exists:
			var ev: InputEventKey = InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_toggle_latency"):
		_on_toggle_latency_pressed()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("debug_tamper_position"):
		_on_tamper_pressed()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("debug_aim_trace"):
		_debug_traces_enabled = not _debug_traces_enabled
		_aim_marker.visible = _debug_traces_enabled
		_tracer_mesh_inst.visible = _debug_traces_enabled
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_telemetry"):
		_hud.toggle_telemetry_panel()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("deploy_menu"):
		_toggle_deploy_menu()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_camera") and _deployed and not _menu_open:
		_camera_rig.toggle_perspective()
		_hud.set_perspective(_camera_rig.is_first_person())
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		if not _menu_open:
			_open_deploy_menu()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion and _deployed and not _menu_open \
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_camera_rig.handle_mouse_motion((event as InputEventMouseMotion).relative)


func _physics_process(delta: float) -> void:
	_client_peer.poll()

	if Input.is_key_pressed(KEY_LEFT):
		_camera_rig.yaw = wrapf(_camera_rig.yaw + YAW_TURN_SPEED * delta, -PI, PI)
	if Input.is_key_pressed(KEY_RIGHT):
		_camera_rig.yaw = wrapf(_camera_rig.yaw - YAW_TURN_SPEED * delta, -PI, PI)

	if not _deployed or _prediction_engine.local_peer_id <= 0 or not _client_peer.is_socket_open():
		return

	var move_vec: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var buttons: int = 0
	if not _menu_open:
		if Input.is_action_pressed("jump"):
			buttons |= PlayerInputFrame.BTN_JUMP
		if Input.is_action_pressed("sprint"):
			buttons |= PlayerInputFrame.BTN_SPRINT
		if Input.is_action_pressed("roll"):
			buttons |= PlayerInputFrame.BTN_ROLL
		if Input.is_action_pressed("fire") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			buttons |= PlayerInputFrame.BTN_FIRE
		if Input.is_action_pressed("reload"):
			buttons |= PlayerInputFrame.BTN_RELOAD

	var frame: PlayerInputFrame = PlayerInputFrame.new(
		0,
		0,
		move_vec.x,
		move_vec.y,
		_camera_rig.yaw,
		buttons,
		_camera_rig.pitch,
		_camera_rig.aim_dir
	)
	_prediction_engine.step_local_tick(frame, _client_peer)


func _process(delta: float) -> void:
	_camera_rig.update_camera(delta)
	if _deployed and _local_avatar != null and is_instance_valid(_local_avatar):
		_camera_rig.update_aim_convergence(
			get_viewport().get_visible_rect().size,
			_local_avatar.muzzle_point.global_position
		)
	_update_debug_traces()
	_update_telemetry_text()


func _toggle_deploy_menu() -> void:
	if _menu_open:
		if _deployed:
			_menu_open = false
			_deploy_menu.visible = false
			_camera_rig.capture_mouse()
	else:
		_open_deploy_menu()


func _open_deploy_menu() -> void:
	_menu_open = true
	_deploy_pending = false
	_camera_rig.release_mouse()
	_deploy_menu.open_menu()


func _on_deploy_requested(faction_id: int, class_id: int, spawn_point_id: int) -> void:
	if _prediction_engine.local_peer_id <= 0 or not _client_peer.is_socket_open():
		return
	_deploy_pending = true
	_deploy_menu.set_deploy_pending()
	_prediction_engine.seq_id += 1
	var bytes: PackedByteArray = BinaryStreamCodec.encode_deploy_request(
		_prediction_engine.seq_id, faction_id, class_id, spawn_point_id
	)
	_client_peer.send_binary(bytes)


func _on_ws_connected() -> void:
	_connection_status = "Handshake pending (%s)" % _client_peer.get_last_url()


func _on_ws_disconnected(code: int, reason: String) -> void:
	_connection_status = "Disconnected (%d: %s)" % [code, reason]
	_deployed = false
	_deploy_pending = false
	_prediction_engine.local_peer_id = 0
	_prediction_engine.seq_id = 0
	_interpolator.clear_all()
	if _local_body != null and is_instance_valid(_local_body):
		_local_body.queue_free()
		_local_body = null
		_local_avatar = null
	_camera_rig.set_follow_target(null)
	_camera_rig.release_mouse()
	_hud.set_deployed(false)
	_open_deploy_menu()


func _on_binary_packet_received(bytes: PackedByteArray) -> void:
	var val: BinarySchemaValidator.ValidationResult = BinarySchemaValidator.validate(bytes)
	if not val.ok:
		push_warning("[ClientWorld] Dropped invalid server packet: %s" % val.reason)
		return

	match val.packet_type:
		BinaryStreamCodec.PKT_HANDSHAKE_ASSIGN:
			var hs: BinaryStreamCodec.HandshakeAssignData = BinaryStreamCodec.decode_handshake_assign(bytes)
			if hs == null:
				return
			_prediction_engine.local_peer_id = hs.assigned_peer_id
			_connection_status = "Connected (%s)" % _client_peer.get_last_url()
			print("[CLIENT] Handshake assigned peer_id=%d server_tick=%d hz=%d" % [
				hs.assigned_peer_id,
				hs.server_tick,
				hs.tick_rate_hz,
			])

		BinaryStreamCodec.PKT_DEPLOY_CONFIRM:
			var conf: BinaryStreamCodec.DeployConfirmData = BinaryStreamCodec.decode_deploy_confirm(bytes)
			if conf == null or conf.peer_id != _prediction_engine.local_peer_id:
				return
			_on_deploy_confirmed(conf)

		BinaryStreamCodec.PKT_WORLD_SNAPSHOT:
			var snap: BinaryStreamCodec.WorldSnapshotData = BinaryStreamCodec.decode_world_snapshot(bytes)
			if snap == null:
				return
			_prediction_engine.on_world_snapshot(snap)
			_interpolator.push_snapshot(snap.server_tick, snap.entities, _prediction_engine.local_peer_id)
			_track_own_snapshot_state(snap)

		BinaryStreamCodec.PKT_VITAL_RESOURCES_DELTA:
			var vitals: VitalResourcesDeltaPacket = BinaryStreamCodec.decode_vital_resources_delta(bytes)
			if vitals == null:
				return
			_prediction_engine.apply_vital_delta(vitals)
			_hud.set_vitals(vitals)

		BinaryStreamCodec.PKT_SERVER_REJECT:
			var rej: BinaryStreamCodec.ServerRejectData = BinaryStreamCodec.decode_server_reject(bytes)
			if rej != null:
				_last_reject_msg = "code=%d seq=%d" % [rej.reason_code, rej.rejected_seq_id]
				if rej.reason_code == BinaryStreamCodec.REJECT_INVALID_DEPLOY and _deploy_pending:
					_deploy_pending = false
					_deploy_menu.set_deploy_rejected()


func _on_deploy_confirmed(conf: BinaryStreamCodec.DeployConfirmData) -> void:
	_deploy_pending = false
	_faction_id = conf.faction_id
	_class_id = conf.class_id
	_weapon_id = conf.weapon_id

	var faction: FactionData = DataCatalog.get_faction(_faction_id)
	var class_data: ClassData = DataCatalog.get_class_data(_class_id)
	var weapon: WeaponData = DataCatalog.get_weapon(_weapon_id)

	if _local_body != null and is_instance_valid(_local_body):
		_local_body.queue_free()

	var body: CharacterBody3D = CharacterBody3D.new()
	body.name = "LocalAvatar_%d" % conf.peer_id
	SharedKinematicStepper.configure_character_body(body)

	_local_avatar = SoldierAvatarVisual.create_avatar(faction, class_data, true)
	_local_avatar.name = "VisualPivot"
	body.add_child(_local_avatar)

	_entities_root.add_child(body)
	_local_body = body
	_prediction_engine.setup(conf.peer_id, body, _local_avatar, conf.spawn_pos)
	_prediction_engine.configure_loadout(class_data, faction)

	_deployed = true
	_menu_open = false
	_deploy_menu.visible = false
	_camera_rig.set_follow_target(_local_avatar)
	_camera_rig.set_aim_exclusions([body.get_rid()])
	_camera_rig.capture_mouse()
	_hud.set_deployed(true)
	_hud.set_identity(
		faction.display_name if faction != null else "?",
		class_data.display_name if class_data != null else "?",
		weapon.display_name if weapon != null else "?"
	)
	if class_data != null and faction != null and weapon != null:
		_hud.set_vitals_full(
			class_data.max_hp * faction.hp_modifier,
			class_data.max_hp * faction.hp_modifier,
			weapon.magazine_size,
			weapon.reserve_ammo_max,
			class_data.max_stamina * faction.stamina_modifier,
			class_data.max_stamina * faction.stamina_modifier
		)
	_hud.set_perspective(_camera_rig.is_first_person())
	print("[CLIENT][DEPLOY_CONFIRM] faction=%d class=%d weapon=%d spawn=%s" % [
		conf.faction_id, conf.class_id, conf.weapon_id, str(conf.spawn_pos),
	])


func _track_own_snapshot_state(snap: BinaryStreamCodec.WorldSnapshotData) -> void:
	for ent: BinaryStreamCodec.EntitySnapshotState in snap.entities:
		if ent.entity_id != _prediction_engine.local_peer_id:
			continue
		_own_mobility_state = ent.mobility_state
		_hud.set_mobility_state(ent.mobility_state)
		_own_aim_hit_pos = ent.aim_hit_pos
		var fire_flag: bool = (ent.state_flags & BinaryStreamCodec.STATE_FLAG_RECENT_FIRE) != 0
		if fire_flag and not _own_prev_fire_flag and _local_avatar != null:
			_spawn_tracer(_local_avatar.muzzle_point.global_position, ent.aim_hit_pos)
		_own_prev_fire_flag = fire_flag
		if _local_avatar != null and is_instance_valid(_local_avatar):
			_local_avatar.set_anim_state(ent.anim_state_id)
			_local_avatar.set_jetpack_active(
				(ent.state_flags & BinaryStreamCodec.STATE_FLAG_JETPACK_ACTIVE) != 0
			)


func _on_entity_fired(entity_id: int, muzzle_pos: Vector3, hit_pos: Vector3) -> void:
	if entity_id == _prediction_engine.local_peer_id:
		return
	_spawn_tracer(muzzle_pos, hit_pos)


func _spawn_tracer(from_pos: Vector3, to_pos: Vector3) -> void:
	_tracers.append({
		"from": from_pos,
		"to": to_pos,
		"expire_ms": Time.get_ticks_msec() + TRACER_LIFETIME_MS,
	})


func _build_debug_tracer_nodes() -> void:
	_tracer_mesh_inst = MeshInstance3D.new()
	_tracer_mesh_inst.name = "DebugTracerLines"
	var im: ImmediateMesh = ImmediateMesh.new()
	_tracer_mesh_inst.mesh = im
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.4, 0.95, 1.0, 1.0)
	mat.no_depth_test = false
	_tracer_mesh_inst.material_override = mat
	_tracer_mesh_inst.visible = false
	add_child(_tracer_mesh_inst)

	_aim_marker = MeshInstance3D.new()
	_aim_marker.name = "AimConvergenceMarker"
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.09
	sphere.height = 0.18
	_aim_marker.mesh = sphere
	var marker_mat: StandardMaterial3D = StandardMaterial3D.new()
	marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker_mat.albedo_color = Color(1.0, 0.25, 0.25, 1.0)
	_aim_marker.material_override = marker_mat
	_aim_marker.visible = false
	add_child(_aim_marker)


func _update_debug_traces() -> void:
	if not _debug_traces_enabled:
		return
	var now_ms: int = Time.get_ticks_msec()
	while not _tracers.is_empty() and int(_tracers[0]["expire_ms"]) < now_ms:
		_tracers.pop_front()

	_aim_marker.global_position = _camera_rig.world_aim_point

	var im: ImmediateMesh = _tracer_mesh_inst.mesh as ImmediateMesh
	im.clear_surfaces()
	if _tracers.is_empty():
		return
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for tracer: Dictionary in _tracers:
		im.surface_add_vertex(tracer["from"])
		im.surface_add_vertex(tracer["to"])
	im.surface_end()


func _on_toggle_latency_pressed() -> void:
	_sim_latency_ms = 120 if _sim_latency_ms == 0 else 0
	_client_peer.set_simulated_rtt_ms(_sim_latency_ms)
	_hud.set_latency_button_label("[F1] Latencia: %d ms" % _sim_latency_ms)


func _on_tamper_pressed() -> void:
	if _local_body == null or not is_instance_valid(_local_body):
		return
	_local_body.global_position += Vector3(10.0, 0.0, 0.0)
	_prediction_engine.last_event_message = "TAMPERED +10m locally -> awaiting server"
	print("[CLIENT][TAMPER] Forced local_avatar.global_position += (10, 0, 0)")


func _update_telemetry_text() -> void:
	var local_pos: Vector3 = _local_body.global_position if _local_body != null else Vector3.ZERO
	_hud.set_telemetry_text((
		"ETAPA 1 | %s | peer_id=%d\n"
		+ "Renderer: %s | FPS: %d\n"
		+ "Ticks: client=%d | server=%d | ack=%d\n"
		+ "Sim RTT: %d ms (F1) | Ring Unacked: %d / %d\n"
		+ "Reconciliations: %d | Last Error: %.3f m\n"
		+ "Status: %s | Last Reject: %s\n"
		+ "Local Pos: (%.2f, %.2f, %.2f)\n"
		+ "WASD mover | Shift sprint | Ctrl rodada | Space salto/jetpack\n"
		+ "V camara 1P/3P | R recarga | M menu | F3 trazas | F4 panel"
	) % [
		_connection_status,
		_prediction_engine.local_peer_id,
		_renderer_name,
		Engine.get_frames_per_second(),
		_prediction_engine.client_tick,
		_prediction_engine.last_server_tick,
		_prediction_engine.last_ack_tick,
		_sim_latency_ms,
		_prediction_engine.ring_buffer.get_unacked_count(),
		InputFrameRingBuffer.CAPACITY,
		_prediction_engine.reconciliation_count,
		_prediction_engine.last_error_meters,
		_prediction_engine.last_event_message,
		_last_reject_msg,
		local_pos.x,
		local_pos.y,
		local_pos.z,
	])


func _build_arena_visuals() -> void:
	var floor_mesh_inst: MeshInstance3D = MeshInstance3D.new()
	floor_mesh_inst.name = "ArenaFloorMesh"
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(SharedArenaBounds.ARENA_SIZE, SharedArenaBounds.ARENA_SIZE)
	floor_mesh_inst.mesh = plane

	var grid_shader: Shader = Shader.new()
	grid_shader.code = """
shader_type spatial;
varying vec3 world_pos;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 uv1 = abs(fract(world_pos.xz - 0.5) - 0.5) / fwidth(world_pos.xz);
	float line1 = 1.0 - min(min(uv1.x, uv1.y), 1.0);
	vec2 uv5 = abs(fract(world_pos.xz * 0.2 - 0.5) - 0.5) / fwidth(world_pos.xz * 0.2);
	float line5 = 1.0 - min(min(uv5.x, uv5.y), 1.0);
	vec3 base_col = vec3(0.11, 0.14, 0.18);
	vec3 minor_col = vec3(0.18, 0.23, 0.30);
	vec3 major_col = vec3(0.28, 0.42, 0.58);
	vec3 col = mix(base_col, minor_col, clamp(line1, 0.0, 1.0) * 0.55);
	col = mix(col, major_col, clamp(line5, 0.0, 1.0) * 0.85);
	ALBEDO = col;
	ROUGHNESS = 0.85;
}
"""
	var grid_mat: ShaderMaterial = ShaderMaterial.new()
	grid_mat.shader = grid_shader
	floor_mesh_inst.material_override = grid_mat
	_arena_visuals.add_child(floor_mesh_inst)

	for wall: SharedArenaBounds.ObstacleSpec in SharedArenaBounds.get_wall_specs():
		_add_visual_box(wall)
	for obs: SharedArenaBounds.ObstacleSpec in SharedArenaBounds.get_obstacles():
		_add_visual_box(obs)
		if obs.name_id.begins_with("Target"):
			_add_target_rings(obs)

	var marker: MeshInstance3D = MeshInstance3D.new()
	marker.name = "FiringLineMarker"
	var marker_box: BoxMesh = BoxMesh.new()
	marker_box.size = Vector3(2.0, 0.04, 0.4)
	marker.mesh = marker_box
	var marker_mat: StandardMaterial3D = StandardMaterial3D.new()
	marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker_mat.albedo_color = Color(0.9, 0.8, 0.2, 1.0)
	marker.material_override = marker_mat
	marker.position = Vector3(8.0, 0.03, 25.0)
	_arena_visuals.add_child(marker)


func _add_visual_box(spec: SharedArenaBounds.ObstacleSpec) -> void:
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.name = spec.name_id + "Mesh"
	var box: BoxMesh = BoxMesh.new()
	box.size = spec.size
	inst.mesh = box
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = spec.color
	mat.roughness = 0.65
	inst.material_override = mat
	inst.position = spec.center
	_arena_visuals.add_child(inst)


func _add_target_rings(spec: SharedArenaBounds.ObstacleSpec) -> void:
	var ring_radii: Array[float] = [0.55, 0.30]
	var ring_colors: Array[Color] = [Color(0.9, 0.2, 0.2, 1.0), Color(0.95, 0.95, 0.95, 1.0)]
	for i: int in range(ring_radii.size()):
		var ring: MeshInstance3D = MeshInstance3D.new()
		ring.name = spec.name_id + "Ring%d" % i
		var torus: TorusMesh = TorusMesh.new()
		torus.inner_radius = ring_radii[i] - 0.045
		torus.outer_radius = ring_radii[i] + 0.045
		torus.rings = 24
		torus.ring_segments = 8
		ring.mesh = torus
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = ring_colors[i]
		ring.material_override = mat
		ring.position = spec.center + Vector3(0.0, 0.0, 0.14)
		_arena_visuals.add_child(ring)
