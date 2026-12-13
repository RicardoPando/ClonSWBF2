class_name ClientWorld
extends Node3D
## WebGL 2.0 (gl_compatibility) client world controller.
## Connects to the authoritative WebSocket server, drives 30 Hz prediction and
## reconciliation, interpolates remote entities, and renders live telemetry HUD.

const YAW_TURN_SPEED: float = 2.4
const MOUSE_YAW_SENSITIVITY: float = 0.006
const CAMERA_OFFSET: Vector3 = Vector3(0.0, 5.2, 8.5)

@onready var _arena_collision: SharedArenaBounds = $ArenaCollision
@onready var _arena_visuals: Node3D = $ArenaVisuals
@onready var _entities_root: Node3D = $EntitiesRoot
@onready var _prediction_engine: ClientPredictionEngine = $ClientPredictionEngine
@onready var _interpolator: RemoteEntityInterpolator = $RemoteEntityInterpolator
@onready var _camera: Camera3D = $Camera3D

@onready var _hud_label: Label = $HudLayer/HudPanel/Margin/VBox/TelemetryLabel
@onready var _btn_latency: Button = $HudLayer/HudPanel/Margin/VBox/ButtonsRow/ToggleLatencyButton
@onready var _btn_tamper: Button = $HudLayer/HudPanel/Margin/VBox/ButtonsRow/TamperButton

var _host: String = "127.0.0.1"
var _port: int = 9090
var _use_tls: bool = false
var _sim_latency_ms: int = 0
var _ca_cert_path: String = ""

var _client_peer: WebSocketClientPeer = WebSocketClientPeer.new()
var _local_body: CharacterBody3D = null
var _local_visual_pivot: Node3D = null
var _connection_status: String = "Connecting..."
var _current_yaw: float = 0.0
var _dragging_look: bool = false
var _last_reject_msg: String = "None"
var _renderer_name: String = ""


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
	if _arena_collision != null:
		_arena_collision.ensure_colliders_built()
	_build_arena_visuals()

	_renderer_name = RenderingServer.get_current_rendering_method()
	_interpolator.set_entities_root(_entities_root)

	_btn_latency.pressed.connect(_on_toggle_latency_pressed)
	_btn_tamper.pressed.connect(_on_tamper_pressed)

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
	_update_button_labels()
	_update_hud_text()


func _exit_tree() -> void:
	_client_peer.close_connection()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_toggle_latency"):
		_on_toggle_latency_pressed()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("debug_tamper_position"):
		_on_tamper_pressed()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_look = mb.pressed
	elif event is InputEventMouseMotion and _dragging_look:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_current_yaw = wrapf(_current_yaw - mm.relative.x * MOUSE_YAW_SENSITIVITY, -PI, PI)


func _physics_process(delta: float) -> void:
	_client_peer.poll()

	if Input.is_key_pressed(KEY_LEFT):
		_current_yaw = wrapf(_current_yaw + YAW_TURN_SPEED * delta, -PI, PI)
	if Input.is_key_pressed(KEY_RIGHT):
		_current_yaw = wrapf(_current_yaw - YAW_TURN_SPEED * delta, -PI, PI)

	if _prediction_engine.local_peer_id > 0 and _client_peer.is_socket_open():
		var move_vec: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var buttons: int = PlayerInputFrame.BTN_JUMP if Input.is_action_pressed("jump") else 0
		var frame: PlayerInputFrame = PlayerInputFrame.new(
			0,
			0,
			move_vec.x,
			move_vec.y,
			_current_yaw,
			buttons
		)
		_prediction_engine.step_local_tick(frame, _client_peer)


func _process(_delta: float) -> void:
	_update_camera()
	_update_hud_text()


func _update_camera() -> void:
	if _camera == null:
		return
	var target_pos: Vector3 = Vector3(0.0, 1.0, 0.0)
	if _local_visual_pivot != null and is_instance_valid(_local_visual_pivot):
		target_pos = _local_visual_pivot.global_position
	elif _local_body != null and is_instance_valid(_local_body):
		target_pos = _local_body.global_position

	var rotated_offset: Vector3 = CAMERA_OFFSET.rotated(Vector3.UP, _current_yaw)
	_camera.global_position = target_pos + rotated_offset
	_camera.look_at(target_pos + Vector3(0.0, 0.7, 0.0), Vector3.UP)


func _on_ws_connected() -> void:
	_connection_status = "Handshake pending (%s)" % _client_peer.get_last_url()


func _on_ws_disconnected(code: int, reason: String) -> void:
	_connection_status = "Disconnected (%d: %s)" % [code, reason]
	_prediction_engine.local_peer_id = 0
	_interpolator.clear_all()
	if _local_body != null and is_instance_valid(_local_body):
		_local_body.queue_free()
		_local_body = null
		_local_visual_pivot = null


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
			_spawn_local_avatar(hs.assigned_peer_id)
			_connection_status = "Connected (%s)" % _client_peer.get_last_url()
			print("[CLIENT] Handshake assigned peer_id=%d server_tick=%d hz=%d" % [
				hs.assigned_peer_id,
				hs.server_tick,
				hs.tick_rate_hz,
			])

		BinaryStreamCodec.PKT_WORLD_SNAPSHOT:
			var snap: BinaryStreamCodec.WorldSnapshotData = BinaryStreamCodec.decode_world_snapshot(bytes)
			if snap == null:
				return
			_prediction_engine.on_world_snapshot(snap)
			_interpolator.push_snapshot(snap.server_tick, snap.entities, _prediction_engine.local_peer_id)

		BinaryStreamCodec.PKT_SERVER_REJECT:
			var rej: BinaryStreamCodec.ServerRejectData = BinaryStreamCodec.decode_server_reject(bytes)
			if rej != null:
				_last_reject_msg = "code=%d seq=%d" % [rej.reason_code, rej.rejected_seq_id]


func _spawn_local_avatar(peer_id: int) -> void:
	if _local_body != null and is_instance_valid(_local_body):
		_local_body.queue_free()

	var body: CharacterBody3D = CharacterBody3D.new()
	body.name = "LocalAvatar_%d" % peer_id
	SharedKinematicStepper.configure_character_body(body)

	var pivot: Node3D = Node3D.new()
	pivot.name = "VisualPivot"
	var avatar_color: Color = RemoteEntityInterpolator.color_for_peer_id(peer_id)
	pivot.add_child(RemoteEntityInterpolator.build_avatar_mesh(avatar_color))
	body.add_child(pivot)

	_entities_root.add_child(body)
	var spawn_pos: Vector3 = SharedArenaBounds.get_spawn_position(peer_id)
	_local_body = body
	_local_visual_pivot = pivot
	_prediction_engine.setup(peer_id, body, pivot, spawn_pos)


func _on_toggle_latency_pressed() -> void:
	_sim_latency_ms = 120 if _sim_latency_ms == 0 else 0
	_client_peer.set_simulated_rtt_ms(_sim_latency_ms)
	_update_button_labels()


func _on_tamper_pressed() -> void:
	if _local_body == null or not is_instance_valid(_local_body):
		return
	_local_body.global_position += Vector3(10.0, 0.0, 0.0)
	_prediction_engine.last_event_message = "TAMPERED +10m locally -> awaiting server"
	print("[CLIENT][TAMPER] Forced local_avatar.global_position += (10, 0, 0)")


func _update_button_labels() -> void:
	if _btn_latency != null:
		_btn_latency.text = "[F1] Latencia: %d ms" % _sim_latency_ms


func _update_hud_text() -> void:
	if _hud_label == null:
		return
	var local_pos: Vector3 = _local_body.global_position if _local_body != null else Vector3.ZERO
	_hud_label.text = (
		"ETAPA 0 | %s | peer_id=%d\n"
		+ "Renderer: %s | FPS: %d\n"
		+ "Ticks: client=%d | server=%d | ack=%d\n"
		+ "Sim RTT: %d ms (F1) | Ring Unacked: %d / %d\n"
		+ "Reconciliations: %d | Last Error: %.3f m\n"
		+ "Status: %s | Last Reject: %s\n"
		+ "Local Pos: (%.2f, %.2f, %.2f)\n"
		+ "Controls: WASD Move | Space Jump | Arrows/Drag Yaw"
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
	]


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
