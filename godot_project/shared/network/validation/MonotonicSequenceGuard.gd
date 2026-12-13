class_name MonotonicSequenceGuard
extends RefCounted
## Anti-replay guard tracking the last accepted seq_id per peer_id.
## Rejects duplicate or out-of-order packets (seq_id <= last_seq_id).

var _last_seq_by_peer: Dictionary = {}


func register_peer(peer_id: int) -> void:
	_last_seq_by_peer[peer_id] = -1


func unregister_peer(peer_id: int) -> void:
	_last_seq_by_peer.erase(peer_id)


func validate_and_advance(peer_id: int, seq_id: int) -> bool:
	if not _last_seq_by_peer.has(peer_id):
		return false
	var last_seq: int = int(_last_seq_by_peer[peer_id])
	if seq_id <= last_seq:
		return false
	_last_seq_by_peer[peer_id] = seq_id
	return true


func get_last_seq(peer_id: int) -> int:
	if not _last_seq_by_peer.has(peer_id):
		return -1
	return int(_last_seq_by_peer[peer_id])
