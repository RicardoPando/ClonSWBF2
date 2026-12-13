class_name VitalResources
extends Node
## Authoritative vital resources component (server-only child of
## AuthoritativeInfantryBody): hp, ammo, stamina, reload and roll cooldown.
## Emits a dirty_mask so ServerWorld dispatches VitalResourcesDeltaPacket only
## when a field changes beyond epsilon (0.01) or a discrete flag flips.

const EPSILON: float = 0.01

var hp: float = 100.0
var max_hp: float = 100.0
var ammo_in_mag: int = 0
var ammo_reserve: int = 0
var stamina: float = 100.0
var max_stamina: float = 100.0
var stamina_regen_per_sec: float = 18.0
var stamina_regen_delay_sec: float = 1.2
var roll_cooldown_rem: float = 0.0
var reloading: bool = false
var stamina_exhausted: bool = false
var action_blocked_by_server: bool = false

var _weapon: WeaponData = null
var _reload_time_rem: float = 0.0
var _stamina_regen_delay_rem: float = 0.0

var _c_hp: float = -1.0
var _c_max_hp: float = -1.0
var _c_ammo_in_mag: int = -1
var _c_ammo_reserve: int = -1
var _c_stamina: float = -1.0
var _c_max_stamina: float = -1.0
var _c_roll_cooldown: float = -1.0
var _c_flags: int = -1


func configure(class_data: ClassData, faction_data: FactionData, weapon: WeaponData) -> void:
	_weapon = weapon
	max_hp = class_data.max_hp * faction_data.hp_modifier
	hp = max_hp
	max_stamina = class_data.max_stamina * faction_data.stamina_modifier
	stamina = max_stamina
	stamina_regen_per_sec = class_data.stamina_regen_per_sec
	stamina_regen_delay_sec = class_data.stamina_regen_delay_sec
	ammo_in_mag = weapon.magazine_size
	ammo_reserve = weapon.reserve_ammo_max
	roll_cooldown_rem = 0.0
	reloading = false
	stamina_exhausted = false
	action_blocked_by_server = false
	_reload_time_rem = 0.0
	_stamina_regen_delay_rem = 0.0


func step_tick(dt: float) -> void:
	if reloading:
		_reload_time_rem -= dt
		if _reload_time_rem <= 0.0:
			_complete_reload()

	if roll_cooldown_rem > 0.0:
		roll_cooldown_rem = maxf(0.0, roll_cooldown_rem - dt)

	if _stamina_regen_delay_rem > 0.0:
		_stamina_regen_delay_rem = maxf(0.0, _stamina_regen_delay_rem - dt)
	elif stamina < max_stamina:
		stamina = minf(max_stamina, stamina + stamina_regen_per_sec * dt)
		if stamina >= max_stamina * 0.25:
			stamina_exhausted = false


func try_consume_stamina_instant(amount: float) -> bool:
	if stamina < amount:
		return false
	stamina = maxf(0.0, stamina - amount)
	_stamina_regen_delay_rem = stamina_regen_delay_sec
	if stamina <= 0.0:
		stamina_exhausted = true
	return true


func try_consume_stamina_continuous(rate_per_sec: float, dt: float) -> bool:
	if stamina <= 0.0:
		stamina_exhausted = true
		_stamina_regen_delay_rem = stamina_regen_delay_sec
		return false
	stamina -= rate_per_sec * dt
	_stamina_regen_delay_rem = stamina_regen_delay_sec
	if stamina <= 0.0:
		stamina = 0.0
		stamina_exhausted = true
		return false
	return true


func try_consume_ammo(count: int = 1) -> bool:
	if reloading or ammo_in_mag < count:
		return false
	ammo_in_mag -= count
	return true


func start_reload() -> bool:
	if _weapon == null:
		return false
	if reloading or ammo_in_mag >= _weapon.magazine_size or ammo_reserve <= 0:
		return false
	reloading = true
	_reload_time_rem = _weapon.reload_time_sec
	return true


func is_reloading() -> bool:
	return reloading


func get_reload_progress01() -> float:
	if not reloading or _weapon == null or _weapon.reload_time_sec <= 0.0:
		return 1.0
	return clampf(1.0 - _reload_time_rem / _weapon.reload_time_sec, 0.0, 1.0)


func mark_action_blocked() -> void:
	action_blocked_by_server = true


func clear_action_blocked() -> void:
	action_blocked_by_server = false


func build_flags() -> int:
	var flags: int = 0
	if reloading:
		flags |= VitalResourcesDeltaPacket.FLAG_RELOADING
	if stamina_exhausted:
		flags |= VitalResourcesDeltaPacket.FLAG_STAMINA_EXHAUSTED
	if action_blocked_by_server:
		flags |= VitalResourcesDeltaPacket.FLAG_ACTION_BLOCKED
	return flags


func _complete_reload() -> void:
	reloading = false
	_reload_time_rem = 0.0
	if _weapon == null:
		return
	var needed: int = _weapon.magazine_size - ammo_in_mag
	var taken: int = mini(needed, ammo_reserve)
	ammo_in_mag += taken
	ammo_reserve -= taken


## Computes and returns the dirty mask for fields changed since last commit,
## then commits current values. Returns 0 when nothing relevant changed.
func consume_dirty_mask() -> int:
	var mask: int = 0
	var flags: int = build_flags()
	if absf(hp - _c_hp) > EPSILON:
		mask |= VitalResourcesDeltaPacket.MASK_HP
	if absf(max_hp - _c_max_hp) > EPSILON:
		mask |= VitalResourcesDeltaPacket.MASK_MAX_HP
	if ammo_in_mag != _c_ammo_in_mag:
		mask |= VitalResourcesDeltaPacket.MASK_AMMO_IN_MAG
	if ammo_reserve != _c_ammo_reserve:
		mask |= VitalResourcesDeltaPacket.MASK_AMMO_RESERVE
	if absf(stamina - _c_stamina) > EPSILON:
		mask |= VitalResourcesDeltaPacket.MASK_STAMINA
	if absf(max_stamina - _c_max_stamina) > EPSILON:
		mask |= VitalResourcesDeltaPacket.MASK_MAX_STAMINA
	if absf(roll_cooldown_rem - _c_roll_cooldown) > EPSILON:
		mask |= VitalResourcesDeltaPacket.MASK_ROLL_COOLDOWN
	if flags != _c_flags:
		mask |= VitalResourcesDeltaPacket.MASK_FLAGS

	if mask != 0:
		_c_hp = hp
		_c_max_hp = max_hp
		_c_ammo_in_mag = ammo_in_mag
		_c_ammo_reserve = ammo_reserve
		_c_stamina = stamina
		_c_max_stamina = max_stamina
		_c_roll_cooldown = roll_cooldown_rem
		_c_flags = flags
	return mask
