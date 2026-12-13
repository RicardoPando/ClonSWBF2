class_name AuthoritativeSimulationLoop
extends Node
## Authoritative 30 Hz server simulation loop.
## Processes binary WebSocket packets through perimeter validators, steps
## deterministic CharacterBody3D physics, and broadcasts binary world snapshots.

const TICK_RATE_HZ: int = 30
const MAX_INPUT_QUEUE: int = 8


class PlayerSimState extends RefCounted:
	var peer_id: int = 0
	var body: CharacterBody3D = null
	var input_queue: Array[PlayerInputFrame] = []
	var last_processed_input_tick: int = 0
	var last_yaw: float = 0.0


var _server_peer: WebSocketServerPeer = WebSocketServerPeer.new()
var _seq_guard: MonotonicSequenceGuard = MonotonicSequenceGuard.new()
var _players: Dictionary = {}
var _entities_root: Node3D = null
var _server_tick: int = 0
var _running: bool = false


func _ready() -> void:
	_server_peer.peer_connected.connect(_on_peer_connected)
	_server_peer.peer_disconnected.connect(_on_peer_disconnected)
	_server_peer.binary_packet_received.connect(_on_binary_packet_received)
	_server_peer.text_packet_rejected.connect(_on_text_packet_rejected)


func start_server(
	bind_host: String,
	port: int,
	entities_root: Node3D,
	tls_options: TLSOptions = null
) -> Error:
	_entities_root = entities_root
	var effective_bind: String = bind_host
	if effective_bind.is_empty():
		effective_bind = "0.0.0.0"

	var err: Error = _server_peer.listen(port, effective_bind, tls_options)
	if err != OK:
		push_error("[SERVER] Failed to listen on %s:%d (err=%d)" % [effective_bind, port, err])
		return err

	_running = true
	print("[SERVER] AuthoritativeSimulationLoop listening on %s:%d at %d Hz (tls=%s)" % [
		effective_bind,
		port,
		TICK_RATE_HZ,
		str(tls_options != null),
	])
	return OK


func stop_server() -> void:
	_running = false
	_server_peer.stop()
	for peer_id_variant: Variant in _players.keys():
		var peer_id: int = int(peer_id_variant)
		var state: PlayerSimState = _players[peer_id]
		if state.body != null and is_instance_valid(state.body):
			state.body.queue_free()
	_players.clear()


func _exit_tree() -> void:
	stop_server()


func _physics_process(_delta: float) -> void:
	if not _running:
		return

	_server_peer.poll()
	_server_tick += 1

	var peer_ids: Array = _players.keys()
	for peer_id_variant: Variant in peer_ids:
		var peer_id: int = int(peer_id_variant)
		var state: PlayerSimState = _players[peer_id]
		if state.body == null:
			continue

		var frame: PlayerInputFrame = null
		if not state.input_queue.is_empty():
			frame = state.input_queue.pop_front()
			state.last_processed_input_tick = frame.tick_id
			state.last_yaw = frame.yaw
		else:
			frame = PlayerInputFrame.new(0, 0, 0.0, 0.0, state.last_yaw, 0)

		SharedKinematicStepper.step_body(state.body, frame, SharedKinematicStepper.FIXED_DT)

	_broadcast_world_snapshots()


func _broadcast_world_snapshots() -> void:
	if _players.is_empty():
		return

	var entity_states: Array[BinaryStreamCodec.EntitySnapshotState] = []
	for peer_id_variant: Variant in _players.keys():
		var peer_id: int = int(peer_id_variant)
		var state: PlayerSimState = _players[peer_id]
		if state.body == null:
			continue
		entity_states.append(
			BinaryStreamCodec.EntitySnapshotState.new(
				peer_id,
				state.body.global_position,
				state.body.velocity,
				state.last_yaw
			)
		)

	for peer_id_variant: Variant in _players.keys():
		var peer_id: int = int(peer_id_variant)
		var state: PlayerSimState = _players[peer_id]
		var pkt_bytes: PackedByteArray = BinaryStreamCodec.encode_world_snapshot(
			_server_peer.next_server_seq(peer_id),
			_server_tick,
			state.last_processed_input_tick,
			entity_states
		)
		_server_peer.send_binary(peer_id, pkt_bytes)


func _on_peer_connected(peer_id: int) -> void:
	_seq_guard.register_peer(peer_id)

	var body: CharacterBody3D = CharacterBody3D.new()
	body.name = "AuthPlayer_%d" % peer_id
	SharedKinematicStepper.configure_character_body(body)
	var spawn_pos: Vector3 = SharedArenaBounds.get_spawn_position(peer_id)
	if _entities_root != null:
		_entities_root.add_child(body)
	body.global_position = spawn_pos

	var state: PlayerSimState = PlayerSimState.new()
	state.peer_id = peer_id
	state.body = body
	_players[peer_id] = state

	var handshake_bytes: PackedByteArray = BinaryStreamCodec.encode_handshake_assign(
		_server_peer.next_server_seq(peer_id),
		peer_id,
		_server_tick,
		TICK_RATE_HZ
	)
	_server_peer.send_binary(peer_id, handshake_bytes)
	print("[SERVER][CONNECT] peer_id=%d spawn=%s tick=%d" % [peer_id, str(spawn_pos), _server_tick])


func _on_peer_disconnected(peer_id: int) -> void:
	_seq_guard.unregister_peer(peer_id)
	if _players.has(peer_id):
		var state: PlayerSimState = _players[peer_id]
		if state.body != null and is_instance_valid(state.body):
			state.body.queue_free()
		_players.erase(peer_id)
	print("[SERVER][DISCONNECT] peer_id=%d tick=%d" % [peer_id, _server_tick])


func _on_text_packet_rejected(peer_id: int) -> void:
	print("[SERVER][REJECT] peer_id=%d reason=TEXT_PACKET_FORBIDDEN" % peer_id)


func _on_binary_packet_received(peer_id: int, bytes: PackedByteArray) -> void:
	if not _players.has(peer_id):
		return

	var val_res: BinarySchemaValidator.ValidationResult = BinarySchemaValidator.validate(bytes)
	if not val_res.ok:
		print("[SERVER][REJECT] peer_id=%d reason=%s seq=%d" % [peer_id, val_res.reason, val_res.seq_id])
		_send_reject(peer_id, BinaryStreamCodec.REJECT_INVALID_SCHEMA, val_res.seq_id)
		return

	if val_res.packet_type != BinaryStreamCodec.PKT_INPUT_FRAME:
		print("[SERVER][REJECT] peer_id=%d reason=UNEXPECTED_CLIENT_PACKET_TYPE type=0x%02X" % [
			peer_id,
			val_res.packet_type,
		])
		_send_reject(peer_id, BinaryStreamCodec.REJECT_INVALID_SCHEMA, val_res.seq_id)
		return

	if not _seq_guard.validate_and_advance(peer_id, val_res.seq_id):
		print("[SERVER][REJECT] peer_id=%d reason=REPLAY_OR_STALE_SEQ seq=%d last=%d" % [
			peer_id,
			val_res.seq_id,
			_seq_guard.get_last_seq(peer_id),
		])
		_send_reject(peer_id, BinaryStreamCodec.REJECT_REPLAY_SEQ, val_res.seq_id)
		return

	var frame: PlayerInputFrame = BinaryStreamCodec.decode_input_frame(bytes)
	if frame == null or not PhysicsInputSanitizer.sanitize(frame):
		print("[SERVER][REJECT] peer_id=%d reason=NON_FINITE_FLOAT seq=%d" % [peer_id, val_res.seq_id])
		_send_reject(peer_id, BinaryStreamCodec.REJECT_NON_FINITE_INPUT, val_res.seq_id)
		return

	var state: PlayerSimState = _players[peer_id]
	if state.input_queue.size() >= MAX_INPUT_QUEUE:
		print("[SERVER][REJECT] peer_id=%d reason=RATE_LIMIT_INPUT_QUEUE seq=%d" % [peer_id, frame.seq_id])
		_send_reject(peer_id, BinaryStreamCodec.REJECT_RATE_LIMIT, frame.seq_id)
		return

	state.input_queue.append(frame)


func _send_reject(peer_id: int, reason_code: int, rejected_seq_id: int) -> void:
	var reject_bytes: PackedByteArray = BinaryStreamCodec.encode_server_reject(
		_server_peer.next_server_seq(peer_id),
		reason_code,
		rejected_seq_id
	)
	_server_peer.send_binary(peer_id, reject_bytes)
