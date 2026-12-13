class_name ServerWorld
extends Node3D
## Headless authoritative server root scene controller.
## Contains only physics collision geometry and simulation loop (zero client visuals/UI).

@onready var _arena_collision: SharedArenaBounds = $ArenaCollision
@onready var _entities_root: Node3D = $EntitiesRoot
@onready var _sim_loop: AuthoritativeSimulationLoop = $AuthoritativeSimulationLoop

var _bind_host: String = "0.0.0.0"
var _port: int = 9090
var _tls_options: TLSOptions = null
var _configured: bool = false


func configure(bind_host: String, port: int, tls_options: TLSOptions = null) -> void:
	_bind_host = bind_host
	_port = port
	_tls_options = tls_options
	_configured = true


func _ready() -> void:
	if _arena_collision != null:
		_arena_collision.ensure_colliders_built()
	if not _configured:
		_bind_host = "0.0.0.0"
		_port = 9090
	var err: Error = _sim_loop.start_server(_bind_host, _port, _entities_root, _tls_options)
	if err != OK:
		push_error("[ServerWorld] Server startup failed with error %d" % err)
