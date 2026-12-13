class_name EntrypointDispatcher
extends Node
## Dual-mode runtime dispatcher.
## Dynamically loads ServerWorld.tscn in headless/dedicated-server mode or
## ClientWorld.tscn in graphical desktop/WebGL 2.0 mode without cross-preloading.

const SERVER_SCENE_PATH: String = "res://server/core/ServerWorld.tscn"
const CLIENT_SCENE_PATH: String = "res://client/scenes/ClientWorld.tscn"


func _ready() -> void:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	var is_server: bool = (
		OS.has_feature("dedicated_server")
		or DisplayServer.get_name() == "headless"
		or "--server" in user_args
	)

	var host: String = "0.0.0.0" if is_server else "127.0.0.1"
	var port: int = 9090
	var sim_latency_ms: int = 0
	var use_tls: bool = false
	var cert_path: String = ""
	var key_path: String = ""
	var ca_path: String = ""
	var host_explicit: bool = false
	var tls_explicit: bool = false

	var combined_args: PackedStringArray = PackedStringArray()
	combined_args.append_array(OS.get_cmdline_args())
	combined_args.append_array(user_args)

	for arg: String in combined_args:
		if arg.begins_with("--host="):
			host = arg.substr(7).strip_edges()
			host_explicit = true
		elif arg.begins_with("--port="):
			var parsed_port: int = int(arg.substr(7))
			if parsed_port > 0 and parsed_port <= 65535:
				port = parsed_port
		elif arg.begins_with("--sim-latency-ms="):
			sim_latency_ms = maxi(0, int(arg.substr(17)))
		elif arg.begins_with("--tls="):
			var raw_tls: String = arg.substr(6).strip_edges().to_lower()
			use_tls = (raw_tls == "1" or raw_tls == "true" or raw_tls == "yes")
			tls_explicit = true
		elif arg.begins_with("--tls-cert="):
			cert_path = arg.substr(11).strip_edges()
		elif arg.begins_with("--tls-key="):
			key_path = arg.substr(10).strip_edges()
		elif arg.begins_with("--tls-ca="):
			ca_path = arg.substr(9).strip_edges()

	if OS.has_feature("web") and not is_server:
		var web_params: Dictionary = _read_web_url_params()
		if web_params.has("host") and not str(web_params["host"]).is_empty():
			host = str(web_params["host"])
		elif not host_explicit and web_params.has("location_host") and not str(web_params["location_host"]).is_empty():
			host = str(web_params["location_host"])
		if web_params.has("port"):
			var web_port: int = int(web_params["port"])
			if web_port > 0 and web_port <= 65535:
				port = web_port
		if web_params.has("tls"):
			var raw_web_tls: String = str(web_params["tls"]).to_lower()
			use_tls = (raw_web_tls == "1" or raw_web_tls == "true" or raw_web_tls == "yes")
		elif not tls_explicit and web_params.has("location_https"):
			use_tls = bool(web_params["location_https"])
		if web_params.has("sim_latency_ms"):
			sim_latency_ms = maxi(0, int(web_params["sim_latency_ms"]))

	if is_server:
		var server_packed: Resource = load(SERVER_SCENE_PATH)
		if server_packed is PackedScene:
			var server_instance: Node = (server_packed as PackedScene).instantiate()
			var tls_opts: TLSOptions = TlsTunnelConfig.create_server_tls_options(cert_path, key_path) if use_tls else null
			if server_instance.has_method("configure"):
				server_instance.call("configure", host, port, tls_opts)
			add_child(server_instance)
			print("[ENTRYPOINT] Booted SERVER mode (host=%s port=%d)" % [host, port])
		else:
			push_error("[ENTRYPOINT] Failed to load ServerWorld.tscn")
	else:
		var client_packed: Resource = load(CLIENT_SCENE_PATH)
		if client_packed is PackedScene:
			var client_instance: Node = (client_packed as PackedScene).instantiate()
			if client_instance.has_method("configure"):
				client_instance.call("configure", host, port, use_tls, sim_latency_ms, ca_path)
			add_child(client_instance)
			print("[ENTRYPOINT] Booted CLIENT mode (host=%s port=%d tls=%s sim_latency_ms=%d)" % [
				host,
				port,
				str(use_tls),
				sim_latency_ms,
			])
		else:
			push_error("[ENTRYPOINT] Failed to load ClientWorld.tscn")


func _read_web_url_params() -> Dictionary:
	var result: Dictionary = {}
	if not OS.has_feature("web"):
		return result

	var raw_json: Variant = JavaScriptBridge.eval("""
		(function() {
			var params = new URLSearchParams(window.location.search || "");
			return JSON.stringify({
				host: params.get("host") || "",
				port: params.get("port") || "",
				tls: params.get("tls") || "",
				sim_latency_ms: params.get("sim_latency_ms") || "",
				location_host: window.location.hostname || "",
				location_https: window.location.protocol === "https:"
			});
		})();
	""", true)
	if raw_json is String and not (raw_json as String).is_empty():
		var parsed: Variant = JSON.parse_string(raw_json as String)
		if parsed is Dictionary:
			result = parsed as Dictionary
	return result
