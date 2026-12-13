class_name PlayerInputFrame
extends RefCounted
## Strictly typed upstream player input frame contract (one frame per 30 Hz tick).
## Etapa 1: pitch, expanded button mask and normalized aim direction added.

const BTN_JUMP: int = 1 << 0
const BTN_SPRINT: int = 1 << 1
const BTN_ROLL: int = 1 << 2
const BTN_FIRE: int = 1 << 3
const BTN_RELOAD: int = 1 << 4
const BTN_MASK_ALL: int = 0x1F

const PITCH_MIN_RAD: float = -1.48
const PITCH_MAX_RAD: float = 1.48

var tick_id: int = 0
var seq_id: int = 0
var move_x: float = 0.0
var move_z: float = 0.0
var yaw: float = 0.0
var pitch: float = 0.0
var buttons: int = 0
var aim_dir: Vector3 = Vector3(0.0, 0.0, -1.0)


func _init(
	p_tick_id: int = 0,
	p_seq_id: int = 0,
	p_move_x: float = 0.0,
	p_move_z: float = 0.0,
	p_yaw: float = 0.0,
	p_buttons: int = 0,
	p_pitch: float = 0.0,
	p_aim_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
) -> void:
	tick_id = p_tick_id
	seq_id = p_seq_id
	move_x = p_move_x
	move_z = p_move_z
	yaw = p_yaw
	pitch = p_pitch
	buttons = p_buttons
	aim_dir = p_aim_dir


func is_jump_pressed() -> bool:
	return (buttons & BTN_JUMP) != 0


func is_sprint_pressed() -> bool:
	return (buttons & BTN_SPRINT) != 0


func is_roll_pressed() -> bool:
	return (buttons & BTN_ROLL) != 0


func is_fire_pressed() -> bool:
	return (buttons & BTN_FIRE) != 0


func is_reload_pressed() -> bool:
	return (buttons & BTN_RELOAD) != 0


func duplicate_frame() -> PlayerInputFrame:
	return PlayerInputFrame.new(tick_id, seq_id, move_x, move_z, yaw, buttons, pitch, aim_dir)


## Canonical forward vector derived from yaw/pitch (pitch > 0 looks up).
## Used by the server to validate the client-supplied aim_dir (anti aim-spoofing).
static func forward_from_yaw_pitch(yaw: float, pitch: float) -> Vector3:
	var dir: Vector3 = Vector3(0.0, 0.0, -1.0).rotated(Vector3.RIGHT, pitch)
	return dir.rotated(Vector3.UP, yaw).normalized()
