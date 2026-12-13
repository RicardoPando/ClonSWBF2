class_name WebSocketServerPeer
extends RefCounted
## Pure TCPServer + WebSocketPeer server transport with strict binary enforcement.
## Rejects and closes any peer that sends a WebSocket text frame (JSON/plain text).

signal peer_connected(peer_id: int)
signal peer_disconnected(peer_id: int)
signal binary_packet_received(peer_id: int, data: PackedByteArray)
signal text_packet_rejected(peer_id: int)


class ClientSession extends RefCounted:
	var peer_id: int = 0
	var tcp: StreamPeerTCP = null
	var tls: StreamPeerTLS = null
	var ws: WebSocketPeer = null
	var ws_accepted: bool = false
	var open_notified: bool = false
	var server_seq: int = 0


var _tcp_server: TCPServer = TCPServer.new()
var _tls_options: TLSOptions = null
var _sessions: Dictionary = {}
var _next_peer_id: int = 1
var _listening: bool = false


func listen(port: int, bind_host: String = "0.0.0.0", tls_options: TLSOptions = null) -> Error:
	stop()
	_tls_options = tls_options
	var err: Error = _tcp_server.listen(port, bind_host)
	if err == OK:
		_listening = true
	return err


func is_listening() -> bool:
	return _listening


func stop() -> void:
	for peer_id_variant: Variant in _sessions.keys():
		var peer_id: int = int(peer_id_variant)
		var session: ClientSession = _sessions[peer_id]
		if session.ws != null:
			session.ws.close(1001, "Server shutting down")
	_sessions.clear()
	if _tcp_server.is_listening():
		_tcp_server.stop()
	_listening = false


func poll() -> void:
	if not _listening:
		return

	while _tcp_server.is_connection_available():
		var tcp: StreamPeerTCP = _tcp_server.take_connection()
		if tcp == null:
			continue
		tcp.set_no_delay(true)
		var session: ClientSession = ClientSession.new()
		session.peer_id = _next_peer_id
		_next_peer_id += 1
		session.tcp = tcp
		session.ws = WebSocketPeer.new()

		if _tls_options != null:
			var tls: StreamPeerTLS = StreamPeerTLS.new()
			var tls_err: Error = tls.accept_stream(tcp, _tls_options)
			if tls_err != OK:
				continue
			session.tls = tls
		else:
			var ws_err: Error = session.ws.accept_stream(tcp)
			if ws_err != OK:
				continue
			session.ws_accepted = true

		_sessions[session.peer_id] = session

	var to_remove: Array[int] = []
	for peer_id_variant: Variant in _sessions.keys():
		var peer_id: int = int(peer_id_variant)
		var session: ClientSession = _sessions[peer_id]

		if not session.ws_accepted and session.tls != null:
			session.tls.poll()
			var tls_status: StreamPeerTLS.Status = session.tls.get_status()
			if tls_status == StreamPeerTLS.STATUS_CONNECTED:
				var err: Error = session.ws.accept_stream(session.tls)
				if err != OK:
					to_remove.append(peer_id)
					continue
				session.ws_accepted = true
			elif (
				tls_status == StreamPeerTLS.STATUS_ERROR
				or tls_status == StreamPeerTLS.STATUS_ERROR_HOSTNAME_MISMATCH
				or tls_status == StreamPeerTLS.STATUS_DISCONNECTED
			):
				to_remove.append(peer_id)
				continue
			else:
				continue

		session.ws.poll()
		var state: WebSocketPeer.State = session.ws.get_ready_state()

		if state == WebSocketPeer.STATE_OPEN:
			if not session.open_notified:
				session.open_notified = true
				peer_connected.emit(peer_id)

			while session.ws.get_available_packet_count() > 0:
				var pkt: PackedByteArray = session.ws.get_packet()
				if session.ws.was_string_packet():
					text_packet_rejected.emit(peer_id)
					var reject_bytes: PackedByteArray = BinaryStreamCodec.encode_server_reject(
						next_server_seq(peer_id),
						BinaryStreamCodec.REJECT_TEXT_PACKET,
						0
					)
					session.ws.send(reject_bytes, WebSocketPeer.WRITE_MODE_BINARY)
					session.ws.close(1003, "Binary frames only")
					break
				binary_packet_received.emit(peer_id, pkt)

		elif state == WebSocketPeer.STATE_CLOSED:
			to_remove.append(peer_id)

	for peer_id: int in to_remove:
		var removed_session: ClientSession = _sessions[peer_id]
		_sessions.erase(peer_id)
		if removed_session.open_notified:
			peer_disconnected.emit(peer_id)


func send_binary(peer_id: int, bytes: PackedByteArray) -> Error:
	if not _sessions.has(peer_id):
		return ERR_DOES_NOT_EXIST
	var session: ClientSession = _sessions[peer_id]
	if session.ws == null or session.ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_CONNECTION_ERROR
	return session.ws.send(bytes, WebSocketPeer.WRITE_MODE_BINARY)


func next_server_seq(peer_id: int) -> int:
	if not _sessions.has(peer_id):
		return 0
	var session: ClientSession = _sessions[peer_id]
	session.server_seq += 1
	return session.server_seq


func disconnect_peer(peer_id: int, code: int = 1000, reason: String = "Disconnected") -> void:
	if not _sessions.has(peer_id):
		return
	var session: ClientSession = _sessions[peer_id]
	if session.ws != null:
		session.ws.close(code, reason)


func get_connected_peer_ids() -> Array[int]:
	var ids: Array[int] = []
	for peer_id_variant: Variant in _sessions.keys():
		var peer_id: int = int(peer_id_variant)
		var session: ClientSession = _sessions[peer_id]
		if session.open_notified and session.ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			ids.append(peer_id)
	return ids
