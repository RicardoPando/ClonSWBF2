class_name TlsTunnelConfig
extends RefCounted
## Encapsulates WebSocket URL construction and TLSOptions provisioning
## so local ws:// and production wss:// share the same transport pipeline.


static func build_ws_url(host: String, port: int, use_tls: bool, path: String = "") -> String:
	var scheme: String = "wss" if use_tls else "ws"
	var clean_host: String = host.strip_edges()
	if clean_host.is_empty():
		clean_host = "127.0.0.1"
	var normalized_path: String = path
	if not normalized_path.is_empty() and not normalized_path.begins_with("/"):
		normalized_path = "/" + normalized_path
	return "%s://%s:%d%s" % [scheme, clean_host, port, normalized_path]


static func create_client_tls_options(
	use_tls: bool,
	ca_cert_path: String = "",
	verify_hostname: bool = true
) -> TLSOptions:
	if not use_tls:
		return null

	var trusted_ca: X509Certificate = null
	if not ca_cert_path.is_empty() and FileAccess.file_exists(ca_cert_path):
		var cert: X509Certificate = X509Certificate.new()
		var err: Error = cert.load(ca_cert_path)
		if err == OK:
			trusted_ca = cert
		else:
			push_warning("[TlsTunnelConfig] Failed to load CA certificate at %s (err=%d)" % [ca_cert_path, err])

	if verify_hostname:
		return TLSOptions.client(trusted_ca)
	return TLSOptions.client_unsafe(trusted_ca)


static func create_server_tls_options(cert_path: String, key_path: String) -> TLSOptions:
	if cert_path.is_empty() or key_path.is_empty():
		return null
	if not FileAccess.file_exists(cert_path) or not FileAccess.file_exists(key_path):
		push_warning("[TlsTunnelConfig] TLS cert or key file not found (%s, %s)" % [cert_path, key_path])
		return null

	var cert: X509Certificate = X509Certificate.new()
	var cert_err: Error = cert.load(cert_path)
	if cert_err != OK:
		push_error("[TlsTunnelConfig] Failed to load server certificate: %d" % cert_err)
		return null

	var key: CryptoKey = CryptoKey.new()
	var key_err: Error = key.load(key_path)
	if key_err != OK:
		push_error("[TlsTunnelConfig] Failed to load server private key: %d" % key_err)
		return null

	return TLSOptions.server(key, cert)
