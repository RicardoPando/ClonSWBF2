class_name SharedArenaBounds
extends Node3D
## Deterministic shared arena bounds, spawn points, and static box colliders
## shared identically between authoritative server and client prediction.

const ARENA_SIZE: float = 60.0
const ARENA_HALF_EXTENT: float = 30.0
const WALL_HEIGHT: float = 6.0
const WALL_THICKNESS: float = 1.0
const SPAWN_HEIGHT_Y: float = 0.9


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
