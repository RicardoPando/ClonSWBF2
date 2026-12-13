class_name ClientPredictionEngine
extends Node
## Client-side 30 Hz input prediction, ring-buffer reconciliation,
## exponential visual smoothing for latency drift, and instant authoritative snap
## on severe divergence or memory tampering.

const RECONCILE_THRESHOLD_M: float = 0.02
const HARD_SNAP_THRESHOLD_M: float = 1.5
const SMOOTH_DECAY_RATE: float = 18.0

var ring_buffer: InputFrameRingBuffer = InputFrameRingBuffer.new()
var local_peer_id: int = 0
var client_tick: int = 0
var seq_id: int = 0
var last_server_tick: int = 0
var last_ack_tick: int = 0
var reconciliation_count: int = 0
var tamper_correction_count: int = 0
var last_error_meters: float = 0.0
var last_event_message: String = "Synced"

var _local_body: CharacterBody3D = null
var _visual_pivot: Node3D = null
var _visual_offset: Vector3 = Vector3.ZERO
var _last_expected_pos: Vector3 = Vector3.ZERO
var _has_expected_pos: bool = false
var _pending_tamper_flag: bool = false


func setup(p_peer_id: int, p_body: CharacterBody3D, p_visual_pivot: Node3D, spawn_pos: Vector3) -> void:
	local_peer_id = p_peer_id
	_local_body = p_body
	_visual_pivot = p_visual_pivot
	client_tick = 0
	seq_id = 0
	last_server_tick = 0
	last_ack_tick = 0
	reconciliation_count = 0
	tamper_correction_count = 0
	last_error_meters = 0.0
	last_event_message = "Connected (peer=%d)" % p_peer_id
	ring_buffer.clear()

	_local_body.global_position = spawn_pos
	_local_body.velocity = Vector3.ZERO
	_visual_offset = Vector3.ZERO
	if _visual_pivot != null:
		_visual_pivot.global_position = spawn_pos
	_last_expected_pos = spawn_pos
	_has_expected_pos = true
	_pending_tamper_flag = false


func step_local_tick(raw_input: PlayerInputFrame, client_peer: WebSocketClientPeer) -> void:
	if local_peer_id <= 0 or _local_body == null or not client_peer.is_socket_open():
		return

	if _has_expected_pos and _local_body.global_position.distance_to(_last_expected_pos) > RECONCILE_THRESHOLD_M:
		_pending_tamper_flag = true

	client_tick += 1
	seq_id += 1
	raw_input.tick_id = client_tick
	raw_input.seq_id = seq_id
	PhysicsInputSanitizer.sanitize(raw_input)

	var encoded: PackedByteArray = BinaryStreamCodec.encode_input_frame(raw_input)
	client_peer.send_binary(encoded)

	SharedKinematicStepper.step_body(_local_body, raw_input, SharedKinematicStepper.FIXED_DT)
	ring_buffer.push(raw_input, _local_body.global_position, _local_body.velocity)

	_last_expected_pos = _local_body.global_position
	_has_expected_pos = true


func on_world_snapshot(snapshot: BinaryStreamCodec.WorldSnapshotData) -> void:
	last_server_tick = snapshot.server_tick
	last_ack_tick = snapshot.ack_input_tick

	if local_peer_id <= 0 or _local_body == null:
		return

	var auth_ent: BinaryStreamCodec.EntitySnapshotState = null
	for ent: BinaryStreamCodec.EntitySnapshotState in snapshot.entities:
		if ent.entity_id == local_peer_id:
			auth_ent = ent
			break

	if auth_ent == null:
		return

	var memory_tampered: bool = _pending_tamper_flag or (
		_has_expected_pos and _local_body.global_position.distance_to(_last_expected_pos) > RECONCILE_THRESHOLD_M
	)

	var ack_entry: InputFrameRingBuffer.RingEntry = ring_buffer.get_entry(snapshot.ack_input_tick)

	if ack_entry == null:
		var pos_diff: float = _local_body.global_position.distance_to(auth_ent.position)
		if memory_tampered or (client_tick == 0 and pos_diff > RECONCILE_THRESHOLD_M):
			var pre_pos: Vector3 = _local_body.global_position
			_local_body.global_position = auth_ent.position
			_local_body.velocity = auth_ent.velocity
			_resimulate_pending(snapshot.ack_input_tick)
			_record_reconciliation(pre_pos, pos_diff, memory_tampered, snapshot.server_tick)
		ring_buffer.discard_up_to(snapshot.ack_input_tick)
		return

	var ack_err: float = ack_entry.predicted_pos.distance_to(auth_ent.position)
	if ack_err > RECONCILE_THRESHOLD_M or memory_tampered:
		var pre_reconcile_pos: Vector3 = _local_body.global_position
		_local_body.global_position = auth_ent.position
		_local_body.velocity = auth_ent.velocity
		_resimulate_pending(snapshot.ack_input_tick)
		_record_reconciliation(pre_reconcile_pos, ack_err, memory_tampered, snapshot.server_tick)

	ring_buffer.discard_up_to(snapshot.ack_input_tick)


func _resimulate_pending(ack_tick_id: int) -> void:
	var pending: Array[InputFrameRingBuffer.RingEntry] = ring_buffer.get_entries_range(ack_tick_id, client_tick)
	for entry: InputFrameRingBuffer.RingEntry in pending:
		SharedKinematicStepper.step_body(_local_body, entry.input_frame, SharedKinematicStepper.FIXED_DT)
		entry.predicted_pos = _local_body.global_position
		entry.predicted_vel = _local_body.velocity


func _record_reconciliation(
	pre_reconcile_pos: Vector3,
	ack_err: float,
	memory_tampered: bool,
	server_tick: int
) -> void:
	var correction_dist: float = pre_reconcile_pos.distance_to(_local_body.global_position)
	var reported_err: float = maxf(ack_err, correction_dist)
	reconciliation_count += 1
	last_error_meters = reported_err

	if reported_err >= HARD_SNAP_THRESHOLD_M or (memory_tampered and correction_dist >= HARD_SNAP_THRESHOLD_M):
		_visual_offset = Vector3.ZERO
		if _visual_pivot != null:
			_visual_pivot.global_position = _local_body.global_position
		tamper_correction_count += 1
		last_event_message = "AUTH SNAP (%.2f m @ tick %d)" % [reported_err, server_tick]
		print("[CLIENT][RECONCILE][SNAP] correction=%.3fm server_tick=%d" % [reported_err, server_tick])
	else:
		_visual_offset += (pre_reconcile_pos - _local_body.global_position)
		last_event_message = "Smooth reconcile (%.3f m)" % reported_err

	_pending_tamper_flag = false
	_last_expected_pos = _local_body.global_position
	_has_expected_pos = true


func _process(delta: float) -> void:
	if _local_body == null or _visual_pivot == null:
		return
	var blend: float = 1.0 - exp(-SMOOTH_DECAY_RATE * maxf(0.0, delta))
	_visual_offset = _visual_offset.lerp(Vector3.ZERO, blend)
	if _visual_offset.length_squared() < 0.000001:
		_visual_offset = Vector3.ZERO
	_visual_pivot.global_position = _local_body.global_position + _visual_offset
