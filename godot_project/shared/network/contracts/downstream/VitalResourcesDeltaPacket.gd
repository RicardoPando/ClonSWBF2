class_name VitalResourcesDeltaPacket
extends RefCounted
## Downstream owner-only delta contract for vital resources (Etapa 1).
## Only fields whose bit is set in dirty_mask are serialized, in fixed order.

const MASK_HP: int = 1 << 0
const MASK_MAX_HP: int = 1 << 1
const MASK_AMMO_IN_MAG: int = 1 << 2
const MASK_AMMO_RESERVE: int = 1 << 3
const MASK_STAMINA: int = 1 << 4
const MASK_MAX_STAMINA: int = 1 << 5
const MASK_ROLL_COOLDOWN: int = 1 << 6
const MASK_FLAGS: int = 1 << 7

const FLAG_RELOADING: int = 1 << 0
const FLAG_STAMINA_EXHAUSTED: int = 1 << 1
const FLAG_ACTION_BLOCKED: int = 1 << 2

var dirty_mask: int = 0
var hp: float = 0.0
var max_hp: float = 0.0
var ammo_in_mag: int = 0
var ammo_reserve: int = 0
var stamina: float = 0.0
var max_stamina: float = 0.0
var roll_cooldown_rem: float = 0.0
var resource_flags: int = 0


func is_reloading() -> bool:
	return (resource_flags & FLAG_RELOADING) != 0


func is_stamina_exhausted() -> bool:
	return (resource_flags & FLAG_STAMINA_EXHAUSTED) != 0


func is_action_blocked() -> bool:
	return (resource_flags & FLAG_ACTION_BLOCKED) != 0


## Returns the payload byte size (excluding the 8-byte header) for a given mask.
static func payload_size_for_mask(mask: int) -> int:
	var size: int = 1
	if (mask & MASK_HP) != 0:
		size += 4
	if (mask & MASK_MAX_HP) != 0:
		size += 4
	if (mask & MASK_AMMO_IN_MAG) != 0:
		size += 2
	if (mask & MASK_AMMO_RESERVE) != 0:
		size += 2
	if (mask & MASK_STAMINA) != 0:
		size += 4
	if (mask & MASK_MAX_STAMINA) != 0:
		size += 4
	if (mask & MASK_ROLL_COOLDOWN) != 0:
		size += 4
	if (mask & MASK_FLAGS) != 0:
		size += 1
	return size
