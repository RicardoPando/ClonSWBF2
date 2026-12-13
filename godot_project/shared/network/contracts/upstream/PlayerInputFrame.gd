class_name PlayerInputFrame
extends RefCounted
## Strictly typed upstream player input frame contract (one frame per 30 Hz tick).

const BTN_JUMP: int = 1 << 0

var tick_id: int = 0
var seq_id: int = 0
var move_x: float = 0.0
var move_z: float = 0.0
var yaw: float = 0.0
var buttons: int = 0


func _init(
	p_tick_id: int = 0,
	p_seq_id: int = 0,
	p_move_x: float = 0.0,
	p_move_z: float = 0.0,
	p_yaw: float = 0.0,
	p_buttons: int = 0
) -> void:
	tick_id = p_tick_id
	seq_id = p_seq_id
	move_x = p_move_x
	move_z = p_move_z
	yaw = p_yaw
	buttons = p_buttons


func is_jump_pressed() -> bool:
	return (buttons & BTN_JUMP) != 0


func duplicate_frame() -> PlayerInputFrame:
	return PlayerInputFrame.new(tick_id, seq_id, move_x, move_z, yaw, buttons)
