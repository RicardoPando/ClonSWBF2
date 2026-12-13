class_name BinaryStreamCodec
extends RefCounted
## Strict little-endian binary packet codec over StreamPeerBuffer.
## Fixed 8-byte header: [magic:u16=0x5357][protocol_ver:u8=1][packet_type:u8][seq_id:u32]
## Pure binary protocol: no MultiplayerAPI, no @rpc, no JSON, no put_var objects.

const MAGIC: int = 0x5357
const PROTOCOL_VERSION: int = 1
const HEADER_SIZE: int = 8

const PKT_HANDSHAKE_ASSIGN: int = 0x01
const PKT_INPUT_FRAME: int = 0x02
const PKT_WORLD_SNAPSHOT: int = 0x03
const PKT_SERVER_REJECT: int = 0x04
const PKT_DEPLOY_REQUEST: int = 0x05
const PKT_DEPLOY_CONFIRM: int = 0x06
const PKT_VITAL_RESOURCES_DELTA: int = 0x07

const SIZE_HANDSHAKE_ASSIGN: int = 17
const SIZE_INPUT_FRAME: int = 41
const SIZE_SNAPSHOT_HEADER: int = 18
const SIZE_SNAPSHOT_ENTITY: int = 53
const SIZE_SERVER_REJECT: int = 13
const SIZE_DEPLOY_REQUEST: int = 11
const SIZE_DEPLOY_CONFIRM: int = 27
const SIZE_VITAL_DELTA_BASE: int = 9

const REJECT_INVALID_SCHEMA: int = 1
const REJECT_TEXT_PACKET: int = 2
const REJECT_REPLAY_SEQ: int = 3
const REJECT_NON_FINITE_INPUT: int = 4
const REJECT_RATE_LIMIT: int = 5
const REJECT_INVALID_DEPLOY: int = 6

## Mobility states replicated in the world snapshot (Etapa 1).
const MOBILITY_IDLE_WALK: int = 0
const MOBILITY_SPRINT: int = 1
const MOBILITY_ROLL: int = 2
const MOBILITY_JETPACK: int = 3
const MOBILITY_AIRBORNE: int = 4

## Entity state_flags bits replicated in the world snapshot.
const STATE_FLAG_JETPACK_ACTIVE: int = 1 << 0
const STATE_FLAG_COLLIDER_REDUCED: int = 1 << 1
const STATE_FLAG_RECENT_FIRE: int = 1 << 2

## Procedural animation states replicated in the world snapshot.
const ANIM_IDLE: int = 0
const ANIM_WALK: int = 1
const ANIM_SPRINT: int = 2
const ANIM_ROLL: int = 3
const ANIM_JETPACK: int = 4
const ANIM_AIRBORNE: int = 5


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
	var pitch: float = 0.0
	var faction_id: int = 0
	var class_id: int = 0
	var mobility_state: int = 0
	var state_flags: int = 0
	var anim_state_id: int = 0
	var aim_hit_pos: Vector3 = Vector3.ZERO


class WorldSnapshotData extends RefCounted:
	var seq_id: int = 0
	var server_tick: int = 0
	var ack_input_tick: int = 0
	var entities: Array[EntitySnapshotState] = []


class ServerRejectData extends RefCounted:
	var seq_id: int = 0
	var reason_code: int = 0
	var rejected_seq_id: int = 0


class DeployRequestData extends RefCounted:
	var seq_id: int = 0
	var faction_id: int = 0
	var class_id: int = 0
	var spawn_point_id: int = 0


class DeployConfirmData extends RefCounted:
	var seq_id: int = 0
	var peer_id: int = 0
	var faction_id: int = 0
	var class_id: int = 0
	var weapon_id: int = 0
	var spawn_pos: Vector3 = Vector3.ZERO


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


static func _read_checked_header(buf: StreamPeerBuffer, expected_type: int) -> bool:
	var magic: int = buf.get_u16()
	var ver: int = buf.get_u8()
	var pkt_type: int = buf.get_u8()
	return magic == MAGIC and ver == PROTOCOL_VERSION and pkt_type == expected_type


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
	if not _read_checked_header(buf, PKT_HANDSHAKE_ASSIGN):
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
	buf.put_float(frame.pitch)
	buf.put_u8(frame.buttons & 0xFF)
	buf.put_float(frame.aim_dir.x)
	buf.put_float(frame.aim_dir.y)
	buf.put_float(frame.aim_dir.z)
	return buf.data_array


static func decode_input_frame(bytes: PackedByteArray) -> PlayerInputFrame:
	if bytes.size() != SIZE_INPUT_FRAME:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	if not _read_checked_header(buf, PKT_INPUT_FRAME):
		return null
	var seq_id: int = buf.get_u32()
	var tick_id: int = buf.get_u32()
	var move_x: float = buf.get_float()
	var move_z: float = buf.get_float()
	var yaw: float = buf.get_float()
	var pitch: float = buf.get_float()
	var buttons: int = buf.get_u8()
	var aim: Vector3 = Vector3(buf.get_float(), buf.get_float(), buf.get_float())
	return PlayerInputFrame.new(tick_id, seq_id, move_x, move_z, yaw, buttons, pitch, aim)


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
		buf.put_float(ent.pitch)
		buf.put_u8(ent.faction_id & 0xFF)
		buf.put_u8(ent.class_id & 0xFF)
		buf.put_u8(ent.mobility_state & 0xFF)
		buf.put_u8(ent.state_flags & 0xFF)
		buf.put_u8(ent.anim_state_id & 0xFF)
		buf.put_float(ent.aim_hit_pos.x)
		buf.put_float(ent.aim_hit_pos.y)
		buf.put_float(ent.aim_hit_pos.z)
	return buf.data_array


static func decode_world_snapshot(bytes: PackedByteArray) -> WorldSnapshotData:
	if bytes.size() < SIZE_SNAPSHOT_HEADER:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	if not _read_checked_header(buf, PKT_WORLD_SNAPSHOT):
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
		var ent: EntitySnapshotState = EntitySnapshotState.new()
		ent.entity_id = buf.get_u32()
		ent.position = Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		ent.velocity = Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		ent.yaw = buf.get_float()
		ent.pitch = buf.get_float()
		ent.faction_id = buf.get_u8()
		ent.class_id = buf.get_u8()
		ent.mobility_state = buf.get_u8()
		ent.state_flags = buf.get_u8()
		ent.anim_state_id = buf.get_u8()
		ent.aim_hit_pos = Vector3(buf.get_float(), buf.get_float(), buf.get_float())
		if (
			not _is_finite_vec3(ent.position) or not _is_finite_vec3(ent.velocity)
			or is_nan(ent.yaw) or is_inf(ent.yaw) or is_nan(ent.pitch) or is_inf(ent.pitch)
			or not _is_finite_vec3(ent.aim_hit_pos)
		):
			return null
		snap.entities.append(ent)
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
	if not _read_checked_header(buf, PKT_SERVER_REJECT):
		return null
	var data: ServerRejectData = ServerRejectData.new()
	data.seq_id = buf.get_u32()
	data.reason_code = buf.get_u8()
	data.rejected_seq_id = buf.get_u32()
	return data


static func encode_deploy_request(seq_id: int, faction_id: int, class_id: int, spawn_point_id: int) -> PackedByteArray:
	var buf: StreamPeerBuffer = _new_buffer()
	_write_header(buf, PKT_DEPLOY_REQUEST, seq_id)
	buf.put_u8(faction_id & 0xFF)
	buf.put_u8(class_id & 0xFF)
	buf.put_u8(spawn_point_id & 0xFF)
	return buf.data_array


static func decode_deploy_request(bytes: PackedByteArray) -> DeployRequestData:
	if bytes.size() != SIZE_DEPLOY_REQUEST:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	if not _read_checked_header(buf, PKT_DEPLOY_REQUEST):
		return null
	var data: DeployRequestData = DeployRequestData.new()
	data.seq_id = buf.get_u32()
	data.faction_id = buf.get_u8()
	data.class_id = buf.get_u8()
	data.spawn_point_id = buf.get_u8()
	return data


static func encode_deploy_confirm(
	seq_id: int,
	peer_id: int,
	faction_id: int,
	class_id: int,
	weapon_id: int,
	spawn_pos: Vector3
) -> PackedByteArray:
	var buf: StreamPeerBuffer = _new_buffer()
	_write_header(buf, PKT_DEPLOY_CONFIRM, seq_id)
	buf.put_u32(peer_id)
	buf.put_u8(faction_id & 0xFF)
	buf.put_u8(class_id & 0xFF)
	buf.put_u8(weapon_id & 0xFF)
	buf.put_float(spawn_pos.x)
	buf.put_float(spawn_pos.y)
	buf.put_float(spawn_pos.z)
	return buf.data_array


static func decode_deploy_confirm(bytes: PackedByteArray) -> DeployConfirmData:
	if bytes.size() != SIZE_DEPLOY_CONFIRM:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	if not _read_checked_header(buf, PKT_DEPLOY_CONFIRM):
		return null
	var data: DeployConfirmData = DeployConfirmData.new()
	data.seq_id = buf.get_u32()
	data.peer_id = buf.get_u32()
	data.faction_id = buf.get_u8()
	data.class_id = buf.get_u8()
	data.weapon_id = buf.get_u8()
	data.spawn_pos = Vector3(buf.get_float(), buf.get_float(), buf.get_float())
	if not _is_finite_vec3(data.spawn_pos):
		return null
	return data


static func encode_vital_resources_delta(seq_id: int, vitals: VitalResourcesDeltaPacket) -> PackedByteArray:
	var buf: StreamPeerBuffer = _new_buffer()
	_write_header(buf, PKT_VITAL_RESOURCES_DELTA, seq_id)
	var mask: int = vitals.dirty_mask & 0xFF
	buf.put_u8(mask)
	if (mask & VitalResourcesDeltaPacket.MASK_HP) != 0:
		buf.put_float(vitals.hp)
	if (mask & VitalResourcesDeltaPacket.MASK_MAX_HP) != 0:
		buf.put_float(vitals.max_hp)
	if (mask & VitalResourcesDeltaPacket.MASK_AMMO_IN_MAG) != 0:
		buf.put_u16(mini(vitals.ammo_in_mag, 65535))
	if (mask & VitalResourcesDeltaPacket.MASK_AMMO_RESERVE) != 0:
		buf.put_u16(mini(vitals.ammo_reserve, 65535))
	if (mask & VitalResourcesDeltaPacket.MASK_STAMINA) != 0:
		buf.put_float(vitals.stamina)
	if (mask & VitalResourcesDeltaPacket.MASK_MAX_STAMINA) != 0:
		buf.put_float(vitals.max_stamina)
	if (mask & VitalResourcesDeltaPacket.MASK_ROLL_COOLDOWN) != 0:
		buf.put_float(vitals.roll_cooldown_rem)
	if (mask & VitalResourcesDeltaPacket.MASK_FLAGS) != 0:
		buf.put_u8(vitals.resource_flags & 0xFF)
	return buf.data_array


static func decode_vital_resources_delta(bytes: PackedByteArray) -> VitalResourcesDeltaPacket:
	if bytes.size() < SIZE_VITAL_DELTA_BASE:
		return null
	var buf: StreamPeerBuffer = _new_buffer(bytes)
	if not _read_checked_header(buf, PKT_VITAL_RESOURCES_DELTA):
		return null
	var pkt: VitalResourcesDeltaPacket = VitalResourcesDeltaPacket.new()
	pkt.dirty_mask = buf.get_u8()
	var expected: int = SIZE_VITAL_DELTA_BASE \
		+ (VitalResourcesDeltaPacket.payload_size_for_mask(pkt.dirty_mask) - 1)
	if bytes.size() != expected:
		return null
	var mask: int = pkt.dirty_mask
	if (mask & VitalResourcesDeltaPacket.MASK_HP) != 0:
		pkt.hp = buf.get_float()
	if (mask & VitalResourcesDeltaPacket.MASK_MAX_HP) != 0:
		pkt.max_hp = buf.get_float()
	if (mask & VitalResourcesDeltaPacket.MASK_AMMO_IN_MAG) != 0:
		pkt.ammo_in_mag = buf.get_u16()
	if (mask & VitalResourcesDeltaPacket.MASK_AMMO_RESERVE) != 0:
		pkt.ammo_reserve = buf.get_u16()
	if (mask & VitalResourcesDeltaPacket.MASK_STAMINA) != 0:
		pkt.stamina = buf.get_float()
	if (mask & VitalResourcesDeltaPacket.MASK_MAX_STAMINA) != 0:
		pkt.max_stamina = buf.get_float()
	if (mask & VitalResourcesDeltaPacket.MASK_ROLL_COOLDOWN) != 0:
		pkt.roll_cooldown_rem = buf.get_float()
	if (mask & VitalResourcesDeltaPacket.MASK_FLAGS) != 0:
		pkt.resource_flags = buf.get_u8()
	return pkt


static func _is_finite_vec3(v: Vector3) -> bool:
	return not (
		is_nan(v.x) or is_inf(v.x) or is_nan(v.y) or is_inf(v.y) or is_nan(v.z) or is_inf(v.z)
	)
