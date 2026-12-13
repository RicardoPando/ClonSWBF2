class_name ClientPredictionEngine
extends Node
## Client-side 30 Hz input prediction, ring-buffer reconciliation,
## exponential visual smoothing for latency drift, and instant authoritative snap
## on severe divergence or memory tampering.
## Etapa 1: optimistic mirror of the tactical mobility FSM (sprint/roll/jetpack)
## and vital resources, using DataCatalog class/faction stats. The server remains
## the sole authority; any divergence triggers reconciliation.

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

var class_data: ClassData = null
var faction_data: FactionData = null

var pred_stamina: float = 100.0
var pred_max_stamina: float = 100.0
var pred_roll_cooldown: float = 0.0
var pred_regen_delay: float = 0.0
var pred_roll_active: bool = false
var pred_roll_elapsed: float = 0.0
var pred_roll_dir: Vector3 = Vector3.ZERO
var pred_capsule_reduced: bool = false
var pred_jetpack_active: bool = false
var pred_sprint_active: bool = false
var _prev_roll_held: bool = false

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


func configure_loadout(p_class: ClassData, p_faction: FactionData) -> void:
	class_data = p_class
	faction_data = p_faction
	pred_max_stamina = p_class.max_stamina * p_faction.stamina_modifier
	pred_stamina = pred_max_stamina
	pred_roll_cooldown = 0.0
	pred_regen_delay = 0.0
	pred_roll_active = false
	pred_roll_elapsed = 0.0
	pred_capsule_reduced = false
	pred_jetpack_active = false
	pred_sprint_active = false
	_prev_roll_held = false


func apply_vital_delta(pkt: VitalResourcesDeltaPacket) -> void:
	if (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_STAMINA) != 0:
		pred_stamina = pkt.stamina
	if (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_MAX_STAMINA) != 0:
		pred_max_stamina = pkt.max_stamina
	if (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_ROLL_COOLDOWN) != 0:
		pred_roll_cooldown = pkt.roll_cooldown_rem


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

	_predict_step(raw_input, SharedKinematicStepper.FIXED_DT)
	ring_buffer.push(raw_input, _local_body.global_position, _local_body.velocity, _mobility_snapshot())

	_last_expected_pos = _local_body.global_position
	_has_expected_pos = true


## Optimistic mirror of TacticalMobilityFSM.resolve_movement_params +
## VitalResources.step_tick using predicted resources.
func _predict_step(frame: PlayerInputFrame, dt: float) -> void:
	if class_data == null:
		SharedKinematicStepper.step_body(_local_body, frame, dt)
		return

	var walk_speed: float = class_data.walk_speed * faction_data.speed_modifier
	var sprint_speed: float = class_data.sprint_speed * faction_data.speed_modifier
	var params: SharedKinematicStepper.MovementParams = SharedKinematicStepper.MovementParams.new()
	params.walk_speed = walk_speed
	params.sprint_speed = sprint_speed
	params.jetpack_max_horizontal_speed = sprint_speed * 1.2

	pred_jetpack_active = false
	pred_sprint_active = false

	if pred_roll_active:
		pred_roll_elapsed += dt
		var progress: float = pred_roll_elapsed / maxf(0.01, class_data.roll_duration_sec)
		if progress >= 1.0:
			pred_roll_active = false
			pred_roll_elapsed = 0.0
			if pred_capsule_reduced:
				SharedKinematicStepper.set_capsule_height(
					_local_body, class_data.capsule_height_standing, class_data.capsule_height_standing
				)
				pred_capsule_reduced = false
		else:
			params.roll_active = true
			params.roll_direction = pred_roll_dir
			params.roll_speed = StateRoll.speed_at_progress(progress, class_data.roll_impulse_speed)

	if not params.roll_active:
		var roll_held: bool = frame.is_roll_pressed()
		if (
			roll_held and not _prev_roll_held
			and _local_body.is_on_floor()
			and pred_roll_cooldown <= 0.0
			and pred_stamina >= class_data.roll_stamina_cost
		):
			pred_stamina -= class_data.roll_stamina_cost
			pred_regen_delay = class_data.stamina_regen_delay_sec
			pred_roll_cooldown = class_data.roll_cooldown_sec
			pred_roll_active = true
			pred_roll_elapsed = 0.0
			pred_roll_dir = StateRoll.resolve_roll_direction(frame.yaw, frame.move_x, frame.move_z)
			params.roll_active = true
			params.roll_direction = pred_roll_dir
			params.roll_speed = StateRoll.speed_at_progress(0.0, class_data.roll_impulse_speed)
			SharedKinematicStepper.set_capsule_height(
				_local_body, class_data.capsule_height_standing, class_data.capsule_height_rolling
			)
			pred_capsule_reduced = true
		_prev_roll_held = roll_held

	if not params.roll_active:
		var grounded: bool = _local_body.is_on_floor()
		var moving: bool = Vector2(frame.move_x, frame.move_z).length_squared() > 0.01
		if not grounded and frame.is_jump_pressed() and class_data.has_jetpack and pred_stamina > 0.0:
			pred_stamina = maxf(0.0, pred_stamina - class_data.jetpack_stamina_cost_per_sec * dt)
			pred_regen_delay = class_data.stamina_regen_delay_sec
			params.jetpack_active = true
			params.jetpack_thrust_accel = class_data.jetpack_thrust_accel
			params.jetpack_horizontal_accel = class_data.jetpack_horizontal_accel
			params.jetpack_max_rise_speed = class_data.jetpack_max_rise_speed
			pred_jetpack_active = true
		elif grounded and moving and frame.is_sprint_pressed() and pred_stamina > 0.0:
			pred_stamina = maxf(0.0, pred_stamina - class_data.sprint_stamina_cost_per_sec * dt)
			pred_regen_delay = class_data.stamina_regen_delay_sec
			params.sprint_active = true
			pred_sprint_active = true

	SharedKinematicStepper.step_body_ex(_local_body, frame, dt, params)

	if pred_roll_cooldown > 0.0:
		pred_roll_cooldown = maxf(0.0, pred_roll_cooldown - dt)
	if pred_regen_delay > 0.0:
		pred_regen_delay = maxf(0.0, pred_regen_delay - dt)
	elif pred_stamina < pred_max_stamina:
		pred_stamina = minf(pred_max_stamina, pred_stamina + class_data.stamina_regen_per_sec * dt)


func _mobility_snapshot() -> Dictionary:
	return {
		"stamina": pred_stamina,
		"regen_delay": pred_regen_delay,
		"roll_cd": pred_roll_cooldown,
		"roll_active": pred_roll_active,
		"roll_elapsed": pred_roll_elapsed,
		"roll_dir": pred_roll_dir,
		"capsule_reduced": pred_capsule_reduced,
	}


func _restore_mobility(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	pred_stamina = float(snap.get("stamina", pred_stamina))
	pred_regen_delay = float(snap.get("regen_delay", 0.0))
	pred_roll_cooldown = float(snap.get("roll_cd", 0.0))
	pred_roll_active = bool(snap.get("roll_active", false))
	pred_roll_elapsed = float(snap.get("roll_elapsed", 0.0))
	pred_roll_dir = snap.get("roll_dir", Vector3.ZERO)
	var reduced: bool = bool(snap.get("capsule_reduced", false))
	if reduced != pred_capsule_reduced and class_data != null and _local_body != null:
		var target_h: float = class_data.capsule_height_rolling if reduced else class_data.capsule_height_standing
		SharedKinematicStepper.set_capsule_height(_local_body, class_data.capsule_height_standing, target_h)
	pred_capsule_reduced = reduced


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
		_restore_mobility(ack_entry.mobility_snapshot)
		_resimulate_pending(snapshot.ack_input_tick)
		_record_reconciliation(pre_reconcile_pos, ack_err, memory_tampered, snapshot.server_tick)

	ring_buffer.discard_up_to(snapshot.ack_input_tick)


func _resimulate_pending(ack_tick_id: int) -> void:
	var pending: Array[InputFrameRingBuffer.RingEntry] = ring_buffer.get_entries_range(ack_tick_id, client_tick)
	for entry: InputFrameRingBuffer.RingEntry in pending:
		_predict_step(entry.input_frame, SharedKinematicStepper.FIXED_DT)
		entry.predicted_pos = _local_body.global_position
		entry.predicted_vel = _local_body.velocity
		entry.mobility_snapshot = _mobility_snapshot()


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
