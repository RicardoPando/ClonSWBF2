class_name FirstPersonLayerFilter
extends RefCounted
## Selective head/helmet mesh filtering for the first-person camera.
## The LOCAL avatar's head meshes live on VisualInstance3D layer 2; entering
## first person clears that bit from the camera cull_mask (hiding the player's
## own helmet only) and leaving restores it. Remote avatars use layer 1.

const LOCAL_HEAD_LAYER_VALUE: int = 1 << 1


static func apply_first_person(camera: Camera3D) -> void:
	camera.cull_mask = camera.cull_mask & ~LOCAL_HEAD_LAYER_VALUE


static func apply_third_person(camera: Camera3D) -> void:
	camera.cull_mask = camera.cull_mask | LOCAL_HEAD_LAYER_VALUE
