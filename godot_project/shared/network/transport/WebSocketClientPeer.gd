class_name WebSocketClientPeer
extends RefCounted
## Pure WebSocketPeer client transport with strict binary-only enforcement
## and an integrated FIFO RTT latency simulator (half RTT outbound, half RTT inbound).

signal connected()
signal disconnected(code: int, reason: String)
signal binary_packet_received(data: PackedByteArray)


class DelayedPacket extends RefCounted:
	var deliver_at_ms: int = 0
	var bytes: PackedByteArray = PackedByteArray()

	func _init(p_deliver_at_ms: int, p_bytes: PackedByteArray) -> void:
		deliver_at_ms = p_deliver_at_ms
		bytes = p_bytes


var simulated_rtt_ms: int = 0

var _ws: WebSocketPeer = WebSocketPeer.new()
var _outbound_queue: Array[DelayedPacket] = []
var _inbound_queue: Array[DelayedPacket] = []
var _was_open: bool = false
var _connecting: bool = false
var _last_url: String = ""


func connect_to_url(url: String, tls_options: TLSOptions = null) -> Error:
	close_connection()
	_ws = WebSocketPeer.new()
	_last_url = url
	var err: Error = _ws.connect_to_url(url, tls_options)
	if err == OK:
		_connecting = true
	return err


func close_connection() -> void:
	_outbound_queue.clear()
	_inbound_queue.clear()
	if _ws != null and _ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_ws.close(1000, "Client closing")
	_was_open = false
	_connecting = false


func is_socket_open() -> bool:
	return _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func get_ready_state() -> WebSocketPeer.State:
	if _ws == null:
		return WebSocketPeer.STATE_CLOSED
	return _ws.get_ready_state()


func get_last_url() -> String:
	return _last_url


func set_simulated_rtt_ms(rtt_ms: int) -> void:
	var clamped_rtt: int = maxi(0, rtt_ms)
	if clamped_rtt == 0 and simulated_rtt_ms > 0:
		var now_ms: int = Time.get_ticks_msec()
		for pkt: DelayedPacket in _outbound_queue:
			pkt.deliver_at_ms = mini(pkt.deliver_at_ms, now_ms)
		for pkt: DelayedPacket in _inbound_queue:
			pkt.deliver_at_ms = mini(pkt.deliver_at_ms, now_ms)
	simulated_rtt_ms = clamped_rtt


func send_binary(bytes: PackedByteArray) -> Error:
	if not is_socket_open():
		return ERR_CONNECTION_ERROR
	var half_rtt_ms: int = simulated_rtt_ms / 2
	if half_rtt_ms <= 0 and _outbound_queue.is_empty():
		return _ws.send(bytes, WebSocketPeer.WRITE_MODE_BINARY)
	var deliver_at: int = Time.get_ticks_msec() + half_rtt_ms
	_outbound_queue.append(DelayedPacket.new(deliver_at, bytes))
	return OK


func poll() -> void:
	if _ws == null:
		return

	_ws.poll()
	var state: WebSocketPeer.State = _ws.get_ready_state()
	var now_ms: int = Time.get_ticks_msec()

	if state == WebSocketPeer.STATE_OPEN:
		if not _was_open:
			_was_open = true
			_connecting = false
			connected.emit()

		while not _outbound_queue.is_empty():
			var next_out: DelayedPacket = _outbound_queue[0]
			if next_out.deliver_at_ms > now_ms:
				break
			_outbound_queue.pop_front()
			_ws.send(next_out.bytes, WebSocketPeer.WRITE_MODE_BINARY)

		var inbound_delay_ms: int = simulated_rtt_ms - (simulated_rtt_ms / 2)
		while _ws.get_available_packet_count() > 0:
			var pkt: PackedByteArray = _ws.get_packet()
			if _ws.was_string_packet():
				continue
			if inbound_delay_ms <= 0 and _inbound_queue.is_empty():
				binary_packet_received.emit(pkt)
			else:
				_inbound_queue.append(DelayedPacket.new(now_ms + inbound_delay_ms, pkt))

		while not _inbound_queue.is_empty():
			var next_in: DelayedPacket = _inbound_queue[0]
			if next_in.deliver_at_ms > now_ms:
				break
			_inbound_queue.pop_front()
			binary_packet_received.emit(next_in.bytes)

	elif state == WebSocketPeer.STATE_CLOSED:
		if _was_open or _connecting:
			_was_open = false
			_connecting = false
			_outbound_queue.clear()
			_inbound_queue.clear()
			disconnected.emit(_ws.get_close_code(), _ws.get_close_reason())
