class_name ThirdPersonSpringArm
extends SpringArm3D
## Third-person over-the-right-shoulder spring arm with static-geometry
## collision and smoothly interpolated length/offset when alternating
## between first and third person.

const TP_LENGTH: float = 3.4
const TP_SHOULDER_OFFSET: Vector3 = Vector3(0.45, 0.28, 0.0)
const FP_LENGTH: float = 0.0
const FP_HEAD_OFFSET: Vector3 = Vector3(0.0, 0.05, 0.0)
const BLEND_SPEED: float = 10.0

## 0.0 = fully third person, 1.0 = fully first person.
var perspective_blend: float = 0.0
var _target_blend: float = 0.0


func _ready() -> void:
	collision_mask = 1
	spring_length = TP_LENGTH
	position = TP_SHOULDER_OFFSET
	margin = 0.25


func set_first_person(enabled: bool) -> void:
	_target_blend = 1.0 if enabled else 0.0


func is_first_person() -> bool:
	return _target_blend > 0.5


func step_blend(dt: float) -> void:
	var t: float = clampf(BLEND_SPEED * dt, 0.0, 1.0)
	perspective_blend = lerpf(perspective_blend, _target_blend, t)
	if absf(perspective_blend - _target_blend) < 0.001:
		perspective_blend = _target_blend
	spring_length = lerpf(TP_LENGTH, FP_LENGTH, perspective_blend)
	position = TP_SHOULDER_OFFSET.lerp(FP_HEAD_OFFSET, perspective_blend)
