class_name BinaryStreamCodec
extends RefCounted
## Strict little-endian binary packet codec over StreamPeerBuffer.
## Fixed 8-byte header: [magic:u16=0x5357][protocol_ver:u8=1][packet_type:u8][seq_id:u32]

const MAGIC: int = 0x5357
const PROTOCOL_VERSION: int = 1
const HEADER_SIZE: int = 8

const PKT_HANDSHAKE_ASSIGN: int = 0x01
const PKT_INPUT_FRAME: int = 0x02
const PKT_WORLD_SNAPSHOT: int = 0x03
const PKT_SERVER_REJECT: int = 0x04

const SIZE_HANDSHAKE_ASSIGN: int = 17
const SIZE_INPUT_FRAME: int = 25
const SIZE_SNAPSHOT_HEADER: int = 18
const SIZE_SNAPSHOT_ENTITY: int = 32
const SIZE_SERVER_REJECT: int = 13

const REJECT_INVALID_SCHEMA: int = 1
const REJECT_TEXT_PACKET: int = 2
const REJECT_REPLAY_SEQ: int = 3
const REJECT_NON_FINITE_INPUT: int = 4
const REJECT_RATE_LIMIT: int = 5


class PacketHeader extends RefCounted:
	var magic: int = 0
	var protocol_ver: int = 0
	var packet_type: int = 0
	var seq_id: int = 0


class HandshakeAssignData extends RefCounted:
	var seq_id: int = 0
	var assigned_peer_id: int = 0
	var server_tick: int = 0
	var tick_rate_hz: int = 30


class EntitySnapshotState extends RefCounted:
	var entity_id: int = 0
	var position: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO
	var yaw: float = 0.0

	func _init(
		p_entity_id: int = 0,
		p_position: Vector3 = Vector3.ZERO,
		p_velocity: Vector3 = Vector3.ZERO,
		p_yaw: float = 0.0
	) -> void:
		entity_id = p_entity_id
		position = p_position
		velocity = p_velocity
		yaw = p_yaw


class WorldSnapshotData extends RefCounted:
	var seq_id: int = 0
	var server_tick: int = 0
	var ack_input_tick: int = 0
	var entities: Array[EntitySnapshotState] = []


class ServerRejectData extends RefCounted:
	var seq_id: int = 0
	var reason_code: int = 0
	var rejected_seq_id: int = 0


static func _new_buffer(data: PackedByteArray = PackedByteArray()) -> StreamPeerBuffer:
	var buf: StreamPeerBuffer = StreamPeerBuffer.new()
	buf.big_endian = false
	if not data.is_empty():
		buf.data_array = data
	return buf


static func _write_header(buf: StreamPeerBuffer, packet_type: int, seq_id: int) -> void:
	buf.put_u16(MAGIC)
	buf.put_u8(PROTOCOL_VERSION)
	buf.put_u8(packet_type & 0xFF)
	buf.put_u32(seq_id)


static func decode_header(bytes: PackedByteArray) -> PacketHeader:
	if bytes.size() < HEADER_SIZE:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	var header: PacketHeader = PacketHeader.new()
	header.magic = buf.get_u16()
	header.protocol_ver = buf.get_u8()
	header.packet_type = buf.get_u8()
	header.seq_id = buf.get_u32()
	return header


static func encode_handshake_assign(
	seq_id: int,
	assigned_peer_id: int,
	server_tick: int,
	tick_rate_hz: int
) -> PackedByteArray:
	var buf: StreamPeerBuffer = _new_buffer()
	_write_header(buf, PKT_HANDSHAKE_ASSIGN, seq_id)
	buf.put_u32(assigned_peer_id)
	buf.put_u32(server_tick)
	buf.put_u8(tick_rate_hz & 0xFF)
	return buf.data_array


static func decode_handshake_assign(bytes: PackedByteArray) -> HandshakeAssignData:
	if bytes.size() != SIZE_HANDSHAKE_ASSIGN:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	var magic: int = buf.get_u16()
	var ver: int = buf.get_u8()
	var pkt_type: int = buf.get_u8()
	if magic != MAGIC or ver != PROTOCOL_VERSION or pkt_type != PKT_HANDSHAKE_ASSIGN:
		return null
	var data: HandshakeAssignData = HandshakeAssignData.new()
	data.seq_id = buf.get_u32()
	data.assigned_peer_id = buf.get_u32()
	data.server_tick = buf.get_u32()
	data.tick_rate_hz = buf.get_u8()
	return data


static func encode_input_frame(frame: PlayerInputFrame) -> PackedByteArray:
	var buf: StreamPeerBuffer = _new_buffer()
	_write_header(buf, PKT_INPUT_FRAME, frame.seq_id)
	buf.put_u32(frame.tick_id)
	buf.put_float(frame.move_x)
	buf.put_float(frame.move_z)
	buf.put_float(frame.yaw)
	buf.put_u8(frame.buttons & 0xFF)
	return buf.data_array


static func decode_input_frame(bytes: PackedByteArray) -> PlayerInputFrame:
	if bytes.size() != SIZE_INPUT_FRAME:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	var magic: int = buf.get_u16()
	var ver: int = buf.get_u8()
	var pkt_type: int = buf.get_u8()
	if magic != MAGIC or ver != PROTOCOL_VERSION or pkt_type != PKT_INPUT_FRAME:
		return null
	var seq_id: int = buf.get_u32()
	var tick_id: int = buf.get_u32()
	var move_x: float = buf.get_float()
	var move_z: float = buf.get_float()
	var yaw: float = buf.get_float()
	var buttons: int = buf.get_u8()
	return PlayerInputFrame.new(tick_id, seq_id, move_x, move_z, yaw, buttons)


static func encode_world_snapshot(
	seq_id: int,
	server_tick: int,
	ack_input_tick: int,
	entities: Array[EntitySnapshotState]
) -> PackedByteArray:
	var buf: StreamPeerBuffer = _new_buffer()
	_write_header(buf, PKT_WORLD_SNAPSHOT, seq_id)
	buf.put_u32(server_tick)
	buf.put_u32(ack_input_tick)
	var count: int = mini(entities.size(), 65535)
	buf.put_u16(count)
	for i: int in range(count):
		var ent: EntitySnapshotState = entities[i]
		buf.put_u32(ent.entity_id)
		buf.put_float(ent.position.x)
		buf.put_float(ent.position.y)
		buf.put_float(ent.position.z)
		buf.put_float(ent.velocity.x)
		buf.put_float(ent.velocity.y)
		buf.put_float(ent.velocity.z)
		buf.put_float(ent.yaw)
	return buf.data_array


static func decode_world_snapshot(bytes: PackedByteArray) -> WorldSnapshotData:
	if bytes.size() < SIZE_SNAPSHOT_HEADER:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	var magic: int = buf.get_u16()
	var ver: int = buf.get_u8()
	var pkt_type: int = buf.get_u8()
	if magic != MAGIC or ver != PROTOCOL_VERSION or pkt_type != PKT_WORLD_SNAPSHOT:
		return null
	var snap: WorldSnapshotData = WorldSnapshotData.new()
	snap.seq_id = buf.get_u32()
	snap.server_tick = buf.get_u32()
	snap.ack_input_tick = buf.get_u32()
	var count: int = buf.get_u16()
	var expected_size: int = SIZE_SNAPSHOT_HEADER + count * SIZE_SNAPSHOT_ENTITY
	if bytes.size() != expected_size:
		return null
	for i: int in range(count):
		var ent_id: int = buf.get_u32()
		var px: float = buf.get_float()
		var py: float = buf.get_float()
		var pz: float = buf.get_float()
		var vx: float = buf.get_float()
		var vy: float = buf.get_float()
		var vz: float = buf.get_float()
		var yaw: float = buf.get_float()
		if (
			is_nan(px) or is_inf(px) or is_nan(py) or is_inf(py) or is_nan(pz) or is_inf(pz)
			or is_nan(vx) or is_inf(vx) or is_nan(vy) or is_inf(vy) or is_nan(vz) or is_inf(vz)
			or is_nan(yaw) or is_inf(yaw)
		):
			return null
		snap.entities.append(
			EntitySnapshotState.new(ent_id, Vector3(px, py, pz), Vector3(vx, vy, vz), yaw)
		)
	return snap


static func encode_server_reject(seq_id: int, reason_code: int, rejected_seq_id: int) -> PackedByteArray:
	var buf: StreamPeerBuffer = _new_buffer()
	_write_header(buf, PKT_SERVER_REJECT, seq_id)
	buf.put_u8(reason_code & 0xFF)
	buf.put_u32(rejected_seq_id)
	return buf.data_array


static func decode_server_reject(bytes: PackedByteArray) -> ServerRejectData:
	if bytes.size() != SIZE_SERVER_REJECT:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	var magic: int = buf.get_u16()
	var ver: int = buf.get_u8()
	var pkt_type: int = buf.get_u8()
	if magic != MAGIC or ver != PROTOCOL_VERSION or pkt_type != PKT_SERVER_REJECT:
		return null
	var data: ServerRejectData = ServerRejectData.new()
	data.seq_id = buf.get_u32()
	data.reason_code = buf.get_u8()
	data.rejected_seq_id = buf.get_u32()
	return data
