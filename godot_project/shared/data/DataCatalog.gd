class_name DataCatalog
extends RefCounted
## Deterministic central registry for data-driven .tres definitions.
## Resolves factions/classes/weapons in O(1) by their 8-bit network IDs so only
## u8 integers ever travel over the wire. Loaded lazily and identically on both
## server and client (WebGL 2.0 safe: explicit resource paths, no DirAccess).

const FACTION_PATHS: Dictionary = {
	1: "res://shared/data/factions/guerra_de_las_maquinas.tres",
	2: "res://shared/data/factions/guerra_de_liberacion.tres",
}

const CLASS_PATHS: Dictionary = {
	1: "res://shared/data/classes/standard_trooper.tres",
	2: "res://shared/data/classes/heavy_antitank.tres",
	3: "res://shared/data/classes/recon_sniper.tres",
	4: "res://shared/data/classes/engineer.tres",
}

const WEAPON_PATHS: Dictionary = {
	1: "res://shared/data/weapons/plasma_rifle.tres",
	2: "res://shared/data/weapons/rocket_launcher.tres",
	3: "res://shared/data/weapons/incendiary_grenade.tres",
	4: "res://shared/data/weapons/proximity_mine.tres",
	5: "res://shared/data/weapons/fusion_torch.tres",
	6: "res://shared/data/weapons/recon_drone_tool.tres",
}

static var _factions: Dictionary = {}
static var _classes: Dictionary = {}
static var _weapons: Dictionary = {}
static var _loaded: bool = false


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	for faction_id_variant: Variant in FACTION_PATHS.keys():
		var faction_id: int = int(faction_id_variant)
		var res: Resource = load(FACTION_PATHS[faction_id])
		if res is FactionData:
			_factions[faction_id] = res
		else:
			push_error("[DataCatalog] Invalid FactionData at %s" % str(FACTION_PATHS[faction_id]))
	for class_id_variant: Variant in CLASS_PATHS.keys():
		var class_id: int = int(class_id_variant)
		var res: Resource = load(CLASS_PATHS[class_id])
		if res is ClassData:
			_classes[class_id] = res
		else:
			push_error("[DataCatalog] Invalid ClassData at %s" % str(CLASS_PATHS[class_id]))
	for weapon_id_variant: Variant in WEAPON_PATHS.keys():
		var weapon_id: int = int(weapon_id_variant)
		var res: Resource = load(WEAPON_PATHS[weapon_id])
		if res is WeaponData:
			_weapons[weapon_id] = res
		else:
			push_error("[DataCatalog] Invalid WeaponData at %s" % str(WEAPON_PATHS[weapon_id]))


static func get_faction(faction_id: int) -> FactionData:
	ensure_loaded()
	if _factions.has(faction_id):
		return _factions[faction_id]
	return null


static func get_class_data(class_id: int) -> ClassData:
	ensure_loaded()
	if _classes.has(class_id):
		return _classes[class_id]
	return null


static func get_weapon(weapon_id: int) -> WeaponData:
	ensure_loaded()
	if _weapons.has(weapon_id):
		return _weapons[weapon_id]
	return null


static func is_valid_faction_id(faction_id: int) -> bool:
	return get_faction(faction_id) != null


static func is_valid_class_id(class_id: int) -> bool:
	return get_class_data(class_id) != null


static func get_all_factions() -> Array[FactionData]:
	ensure_loaded()
	var result: Array[FactionData] = []
	var ids: Array = _factions.keys()
	ids.sort()
	for id_variant: Variant in ids:
		result.append(_factions[int(id_variant)])
	return result


static func get_all_classes() -> Array[ClassData]:
	ensure_loaded()
	var result: Array[ClassData] = []
	var ids: Array = _classes.keys()
	ids.sort()
	for id_variant: Variant in ids:
		result.append(_classes[int(id_variant)])
	return result
