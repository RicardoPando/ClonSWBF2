class_name ClassData
extends Resource
## Data-driven infantry archetype resolved over the network by its 8-bit class_id.
## Edit .tres instances only; the authoritative server reads every stat from here.

@export var class_id: int = 0
@export var display_name: String = ""
@export var archetype_key: String = ""
@export var max_hp: float = 100.0
@export var max_stamina: float = 100.0
@export var stamina_regen_per_sec: float = 18.0
@export var stamina_regen_delay_sec: float = 1.2
@export var walk_speed: float = 6.0
@export var sprint_speed: float = 9.5
@export var sprint_stamina_cost_per_sec: float = 25.0
@export var roll_impulse_speed: float = 10.0
@export var roll_duration_sec: float = 0.5
@export var roll_stamina_cost: float = 20.0
@export var roll_cooldown_sec: float = 1.5
@export var has_jetpack: bool = false
@export var jetpack_thrust_accel: float = 30.0
@export var jetpack_horizontal_accel: float = 14.0
@export var jetpack_max_rise_speed: float = 6.0
@export var jetpack_stamina_cost_per_sec: float = 22.0
@export var primary_weapon: WeaponData = null
@export var secondary_weapon: WeaponData = null
@export var armor_accent_color: Color = Color(0.25, 0.55, 0.95, 1.0)
@export var capsule_height_standing: float = 1.8
@export var capsule_height_rolling: float = 0.9
