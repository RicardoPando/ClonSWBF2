class_name SharedArenaBounds
extends Node3D
## Deterministic shared arena bounds, spawn points, and static box colliders
## shared identically between authoritative server and client prediction.
## Etapa 1: jetpack-only platforms (4.5 m), roll gate (1.2 m clearance),
## calibration targets at 10/25/45 m and 3 fixed spawn points per faction.

const ARENA_SIZE: float = 60.0
const ARENA_HALF_EXTENT: float = 30.0
const WALL_HEIGHT: float = 6.0
const WALL_THICKNESS: float = 1.0
const SPAWN_HEIGHT_Y: float = 0.9

const FACTION_MACHINES: int = 1
const FACTION_LIBERATION: int = 2
const SPAWN_POINTS_PER_FACTION: int = 3
const SPAWN_POINT_NAMES: Array[String] = ["Spawn Alpha", "Spawn Bravo", "Spawn Plataforma"]


class ObstacleSpec extends RefCounted:
	var name_id: String = ""
	var center: Vector3 = Vector3.ZERO
	var size: Vector3 = Vector3.ONE
	var color: Color = Color(0.45, 0.50, 0.58, 1.0)

	func _init(p_name: String, p_center: Vector3, p_size: Vector3, p_color: Color) -> void:
		name_id = p_name
		center = p_center
		size = p_size
		color = p_color


static func get_obstacles() -> Array[ObstacleSpec]:
	return [
		ObstacleSpec.new("CentralMonolith", Vector3(0.0, 1.0, 0.0), Vector3(4.0, 2.0, 4.0), Color(0.32, 0.44, 0.58, 1.0)),
		ObstacleSpec.new("BlockNW", Vector3(-12.0, 1.5, -12.0), Vector3(4.0, 3.0, 4.0), Color(0.48, 0.42, 0.36, 1.0)),
		ObstacleSpec.new("BlockNE", Vector3(12.0, 1.5, -12.0), Vector3(6.0, 3.0, 3.0), Color(0.38, 0.48, 0.44, 1.0)),
		ObstacleSpec.new("PlatformSW", Vector3(-12.0, 0.75, 12.0), Vector3(5.0, 1.5, 5.0), Color(0.46, 0.46, 0.52, 1.0)),
		ObstacleSpec.new("TowerSE", Vector3(12.0, 2.0, 12.0), Vector3(4.0, 4.0, 4.0), Color(0.50, 0.38, 0.40, 1.0)),
		ObstacleSpec.new("CoverWallNorth", Vector3(0.0, 0.6, -10.0), Vector3(8.0, 1.2, 1.5), Color(0.42, 0.47, 0.52, 1.0)),
		ObstacleSpec.new("JetpackPlatformW", Vector3(-18.0, 2.25, -18.0), Vector3(6.0, 4.5, 6.0), Color(0.36, 0.44, 0.52, 1.0)),
		ObstacleSpec.new("JetpackPlatformE", Vector3(19.0, 2.25, -18.0), Vector3(6.0, 4.5, 6.0), Color(0.52, 0.40, 0.30, 1.0)),
		ObstacleSpec.new("RollGatePostL", Vector3(-2.2, 0.6, 18.0), Vector3(0.6, 1.2, 1.2), Color(0.55, 0.50, 0.42, 1.0)),
		ObstacleSpec.new("RollGatePostR", Vector3(2.2, 0.6, 18.0), Vector3(0.6, 1.2, 1.2), Color(0.55, 0.50, 0.42, 1.0)),
		ObstacleSpec.new("RollGateLintel", Vector3(0.0, 1.45, 18.0), Vector3(5.6, 0.5, 1.2), Color(0.60, 0.52, 0.40, 1.0)),
		ObstacleSpec.new("Target10m", Vector3(2.0, 1.5, 15.0), Vector3(1.6, 1.6, 0.2), Color(0.75, 0.75, 0.78, 1.0)),
		ObstacleSpec.new("Target25m", Vector3(8.0, 1.5, 0.0), Vector3(1.6, 1.6, 0.2), Color(0.75, 0.75, 0.78, 1.0)),
		ObstacleSpec.new("Target45m", Vector3(2.0, 1.5, -20.0), Vector3(1.6, 1.6, 0.2), Color(0.75, 0.75, 0.78, 1.0)),
	]


static func get_wall_specs() -> Array[ObstacleSpec]:
	var half: float = ARENA_HALF_EXTENT + (WALL_THICKNESS * 0.5)
	var span: float = ARENA_SIZE + (WALL_THICKNESS * 2.0)
	var half_h: float = WALL_HEIGHT * 0.5
	var wall_col: Color = Color(0.24, 0.28, 0.34, 1.0)
	return [
		ObstacleSpec.new("WallNorth", Vector3(0.0, half_h, -half), Vector3(span, WALL_HEIGHT, WALL_THICKNESS), wall_col),
		ObstacleSpec.new("WallSouth", Vector3(0.0, half_h, half), Vector3(span, WALL_HEIGHT, WALL_THICKNESS), wall_col),
		ObstacleSpec.new("WallWest", Vector3(-half, half_h, 0.0), Vector3(WALL_THICKNESS, WALL_HEIGHT, ARENA_SIZE), wall_col),
		ObstacleSpec.new("WallEast", Vector3(half, half_h, 0.0), Vector3(WALL_THICKNESS, WALL_HEIGHT, ARENA_SIZE), wall_col),
	]


## Legacy round-robin spawn (Etapa 0 compatibility fallback).
static func get_spawn_position(peer_id: int) -> Vector3:
	var spawns: Array[Vector3] = [
		Vector3(-6.0, SPAWN_HEIGHT_Y, 6.0),
		Vector3(6.0, SPAWN_HEIGHT_Y, 6.0),
		Vector3(-6.0, SPAWN_HEIGHT_Y, -6.0),
		Vector3(6.0, SPAWN_HEIGHT_Y, -6.0),
		Vector3(0.0, SPAWN_HEIGHT_Y, 10.0),
		Vector3(-10.0, SPAWN_HEIGHT_Y, 0.0),
		Vector3(10.0, SPAWN_HEIGHT_Y, 0.0),
		Vector3(0.0, SPAWN_HEIGHT_Y, 16.0),
	]
	var idx: int = absi(peer_id - 1) % spawns.size()
	return spawns[idx]


## Etapa 1 fixed spawn points per faction (ids 1..3: Alpha, Bravo, Plataforma).
static func get_spawn_points(faction_id: int) -> Array[Vector3]:
	if faction_id == FACTION_MACHINES:
		return [
			Vector3(-24.0, SPAWN_HEIGHT_Y, 0.0),
			Vector3(-24.0, SPAWN_HEIGHT_Y, -12.0),
			Vector3(-18.0, 5.4, -18.0),
		]
	return [
		Vector3(24.0, SPAWN_HEIGHT_Y, 0.0),
		Vector3(24.0, SPAWN_HEIGHT_Y, 12.0),
		Vector3(19.0, 5.4, -18.0),
	]


static func is_valid_spawn_point(faction_id: int, spawn_point_id: int) -> bool:
	if faction_id != FACTION_MACHINES and faction_id != FACTION_LIBERATION:
		return false
	return spawn_point_id >= 1 and spawn_point_id <= SPAWN_POINTS_PER_FACTION


static func get_spawn_point(faction_id: int, spawn_point_id: int) -> Vector3:
	if not is_valid_spawn_point(faction_id, spawn_point_id):
		return Vector3.ZERO
	return get_spawn_points(faction_id)[spawn_point_id - 1]


static func get_spawn_point_names() -> Array[String]:
	return SPAWN_POINT_NAMES.duplicate()


var _built: bool = false


func _ready() -> void:
	ensure_colliders_built()


func ensure_colliders_built() -> void:
	if _built:
		return
	_built = true

	var static_body: StaticBody3D = StaticBody3D.new()
	static_body.name = "ArenaStaticBody"
	add_child(static_body)

	_add_box_collider(static_body, "FloorCollider", Vector3(0.0, -0.5, 0.0), Vector3(ARENA_SIZE, 1.0, ARENA_SIZE))

	for wall: ObstacleSpec in get_wall_specs():
		_add_box_collider(static_body, wall.name_id + "Collider", wall.center, wall.size)

	for obs: ObstacleSpec in get_obstacles():
		_add_box_collider(static_body, obs.name_id + "Collider", obs.center, obs.size)


static func _add_box_collider(parent: StaticBody3D, col_name: String, center: Vector3, size: Vector3) -> void:
	var shape_node: CollisionShape3D = CollisionShape3D.new()
	shape_node.name = col_name
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape_node.shape = box
	shape_node.position = center
	parent.add_child(shape_node)
