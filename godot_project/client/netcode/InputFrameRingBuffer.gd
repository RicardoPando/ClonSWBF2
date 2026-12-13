class_name InputFrameRingBuffer
extends RefCounted
## Fixed-capacity (128-slot) ring buffer storing predicted input frames,
## post-step physical states and predicted mobility snapshots for O(1) lookup
## by tick_id % CAPACITY (Etapa 1: roll/jetpack/stamina state restore on resim).

const CAPACITY: int = 128


class RingEntry extends RefCounted:
	var valid: bool = false
	var tick_id: int = 0
	var input_frame: PlayerInputFrame = null
	var predicted_pos: Vector3 = Vector3.ZERO
	var predicted_vel: Vector3 = Vector3.ZERO
	var mobility_snapshot: Dictionary = {}


var _entries: Array[RingEntry] = []


func _init() -> void:
	_entries.resize(CAPACITY)
	for i: int in range(CAPACITY):
		_entries[i] = RingEntry.new()


func push(
	frame: PlayerInputFrame,
	predicted_pos: Vector3,
	predicted_vel: Vector3,
	mobility_snapshot: Dictionary = {}
) -> void:
	var slot: int = posmod(frame.tick_id, CAPACITY)
	var entry: RingEntry = _entries[slot]
	entry.valid = true
	entry.tick_id = frame.tick_id
	entry.input_frame = frame.duplicate_frame()
	entry.predicted_pos = predicted_pos
	entry.predicted_vel = predicted_vel
	entry.mobility_snapshot = mobility_snapshot.duplicate()


func get_entry(tick_id: int) -> RingEntry:
	if tick_id <= 0:
		return null
	var slot: int = posmod(tick_id, CAPACITY)
	var entry: RingEntry = _entries[slot]
	if entry.valid and entry.tick_id == tick_id:
		return entry
	return null


func discard_up_to(ack_tick_id: int) -> void:
	for i: int in range(CAPACITY):
		var entry: RingEntry = _entries[i]
		if entry.valid and entry.tick_id <= ack_tick_id:
			entry.valid = false
			entry.input_frame = null


func get_entries_range(after_tick_id: int, up_to_tick_id: int) -> Array[RingEntry]:
	var result: Array[RingEntry] = []
	if up_to_tick_id <= after_tick_id:
		return result
	var start_tick: int = maxi(after_tick_id + 1, up_to_tick_id - CAPACITY + 1)
	for t: int in range(start_tick, up_to_tick_id + 1):
		var entry: RingEntry = get_entry(t)
		if entry != null and entry.input_frame != null:
			result.append(entry)
	return result


func get_unacked_count() -> int:
	var count: int = 0
	for i: int in range(CAPACITY):
		if _entries[i].valid:
			count += 1
	return count


func clear() -> void:
	for i: int in range(CAPACITY):
		_entries[i].valid = false
		_entries[i].input_frame = null
