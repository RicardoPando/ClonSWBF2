class_name WeaponData
extends Resource
## Data-driven weapon definition resolved over the network by its 8-bit weapon_id.
## Edit .tres instances only; gameplay code must never hardcode these stats.

enum WeaponCategory { ENERGY = 0, BALLISTIC = 1, UTILITY = 2 }

@export var weapon_id: int = 0
@export var display_name: String = ""
@export var weapon_category: int = WeaponCategory.ENERGY
@export var magazine_size: int = 30
@export var reserve_ammo_max: int = 180
@export var fire_rate_rps: float = 8.0
@export var reload_time_sec: float = 2.0
@export var max_range_m: float = 120.0
@export var base_damage: float = 12.0
@export var tracer_color: Color = Color(0.2, 0.85, 1.0, 1.0)
