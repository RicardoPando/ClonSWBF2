class_name BinarySchemaValidator
extends RefCounted
## Perimeter validator for raw binary packets: verifies header magic,
## protocol version, packet type, and exact payload byte length.
## Etapa 1: deploy contracts and variable-length vital resource deltas.

const MAX_SNAPSHOT_ENTITIES: int = 256


class ValidationResult extends RefCounted:
	var ok: bool = false
	var packet_type: int = 0
	var seq_id: int = 0
	var reason: String = ""

	static func pass_result(p_type: int, p_seq: int) -> ValidationResult:
		var r: ValidationResult = ValidationResult.new()
		r.ok = true
		r.packet_type = p_type
		r.seq_id = p_seq
		return r

	static func fail_result(p_reason: String, p_seq: int = 0, p_type: int = 0) -> ValidationResult:
		var r: ValidationResult = ValidationResult.new()
		r.ok = false
		r.reason = p_reason
		r.seq_id = p_seq
		r.packet_type = p_type
		return r


static func validate(bytes: PackedByteArray) -> ValidationResult:
	if bytes.size() < BinaryStreamCodec.HEADER_SIZE:
		return ValidationResult.fail_result("TRUNCATED_HEADER (size=%d)" % bytes.size())

	var header: BinaryStreamCodec.PacketHeader = BinaryStreamCodec.decode_header(bytes)
	if header == null:
		return ValidationResult.fail_result("DECODE_HEADER_FAILED")

	if header.magic != BinaryStreamCodec.MAGIC:
		return ValidationResult.fail_result(
			"INVALID_MAGIC (0x%04X)" % header.magic,
			header.seq_id,
			header.packet_type
		)

	if header.protocol_ver != BinaryStreamCodec.PROTOCOL_VERSION:
		return ValidationResult.fail_result(
			"INVALID_PROTOCOL_VER (%d)" % header.protocol_ver,
			header.seq_id,
			header.packet_type
		)

	match header.packet_type:
		BinaryStreamCodec.PKT_HANDSHAKE_ASSIGN:
			return _validate_exact_size(
				bytes, BinaryStreamCodec.SIZE_HANDSHAKE_ASSIGN, "HANDSHAKE", header
			)

		BinaryStreamCodec.PKT_INPUT_FRAME:
			return _validate_exact_size(
				bytes, BinaryStreamCodec.SIZE_INPUT_FRAME, "INPUT_FRAME", header
			)

		BinaryStreamCodec.PKT_WORLD_SNAPSHOT:
			if bytes.size() < BinaryStreamCodec.SIZE_SNAPSHOT_HEADER:
				return ValidationResult.fail_result(
					"TRUNCATED_SNAPSHOT_HEADER (%d)" % bytes.size(),
					header.seq_id,
					header.packet_type
				)
			var buf: StreamPeerBuffer = StreamPeerBuffer.new()
			buf.big_endian = false
			buf.data_array = bytes
			buf.seek(16)
			var entity_count: int = buf.get_u16()
			if entity_count > MAX_SNAPSHOT_ENTITIES:
				return ValidationResult.fail_result(
					"SNAPSHOT_ENTITY_LIMIT_EXCEEDED (%d)" % entity_count,
					header.seq_id,
					header.packet_type
				)
			var expected_size: int = (
				BinaryStreamCodec.SIZE_SNAPSHOT_HEADER
				+ entity_count * BinaryStreamCodec.SIZE_SNAPSHOT_ENTITY
			)
			if bytes.size() != expected_size:
				return ValidationResult.fail_result(
					"INVALID_LENGTH_SNAPSHOT (%d != %d)" % [bytes.size(), expected_size],
					header.seq_id,
					header.packet_type
				)
			return ValidationResult.pass_result(header.packet_type, header.seq_id)

		BinaryStreamCodec.PKT_SERVER_REJECT:
			return _validate_exact_size(
				bytes, BinaryStreamCodec.SIZE_SERVER_REJECT, "SERVER_REJECT", header
			)

		BinaryStreamCodec.PKT_DEPLOY_REQUEST:
			return _validate_exact_size(
				bytes, BinaryStreamCodec.SIZE_DEPLOY_REQUEST, "DEPLOY_REQUEST", header
			)

		BinaryStreamCodec.PKT_DEPLOY_CONFIRM:
			return _validate_exact_size(
				bytes, BinaryStreamCodec.SIZE_DEPLOY_CONFIRM, "DEPLOY_CONFIRM", header
			)

		BinaryStreamCodec.PKT_VITAL_RESOURCES_DELTA:
			if bytes.size() < BinaryStreamCodec.SIZE_VITAL_DELTA_BASE:
				return ValidationResult.fail_result(
					"TRUNCATED_VITAL_DELTA (%d)" % bytes.size(),
					header.seq_id,
					header.packet_type
				)
			var mask: int = bytes[BinaryStreamCodec.HEADER_SIZE]
			var expected_delta: int = BinaryStreamCodec.SIZE_VITAL_DELTA_BASE - 1 \
				+ VitalResourcesDeltaPacket.payload_size_for_mask(mask)
			if bytes.size() != expected_delta:
				return ValidationResult.fail_result(
					"INVALID_LENGTH_VITAL_DELTA (%d != %d)" % [bytes.size(), expected_delta],
					header.seq_id,
					header.packet_type
				)
			return ValidationResult.pass_result(header.packet_type, header.seq_id)

		_:
			return ValidationResult.fail_result(
				"UNKNOWN_PACKET_TYPE (0x%02X)" % header.packet_type,
				header.seq_id,
				header.packet_type
			)


static func _validate_exact_size(
	bytes: PackedByteArray,
	expected: int,
	label: String,
	header: BinaryStreamCodec.PacketHeader
) -> ValidationResult:
	if bytes.size() != expected:
		return ValidationResult.fail_result(
			"INVALID_LENGTH_%s (%d != %d)" % [label, bytes.size(), expected],
			header.seq_id,
			header.packet_type
		)
	return ValidationResult.pass_result(header.packet_type, header.seq_id)
