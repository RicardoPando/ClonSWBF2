class_name FactionData
extends Resource
## Data-driven faction definition resolved over the network by its 8-bit faction_id.
## Modifiers are multiplied against ClassData base stats by the authoritative server.

@export var faction_id: int = 0
@export var display_name: String = ""
@export var conflict_era: String = ""
@export var primary_color: Color = Color(0.5, 0.5, 0.5, 1.0)
@export var secondary_color: Color = Color(0.25, 0.25, 0.25, 1.0)
@export var emblem_code: String = ""
@export var hp_modifier: float = 1.0
@export var speed_modifier: float = 1.0
@export var stamina_modifier: float = 1.0
@export var available_classes: Array[ClassData] = []
@export var default_spawn_zone: String = ""
