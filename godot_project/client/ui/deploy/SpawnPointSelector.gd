class_name SpawnPointSelector
extends HBoxContainer
## Lets the player pick one of the 3 fixed spawn points defined in the arena
## (Spawn Alpha, Spawn Bravo, Spawn Plataforma) for the selected faction.

signal spawn_point_selected(spawn_point_id: int)

var selected_spawn_point_id: int = 1


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	rebuild()


func rebuild() -> void:
	for child: Node in get_children():
		child.queue_free()
	var names: Array[String] = SharedArenaBounds.get_spawn_point_names()
	for i: int in range(names.size()):
		var btn: Button = Button.new()
		btn.toggle_mode = true
		btn.text = names[i]
		var spawn_id: int = i + 1
		btn.pressed.connect(func() -> void: _on_spawn_selected(spawn_id))
		add_child(btn)
		if spawn_id == selected_spawn_point_id:
			btn.button_pressed = true


func _on_spawn_selected(spawn_id: int) -> void:
	selected_spawn_point_id = spawn_id
	for i: int in range(get_child_count()):
		var btn: Button = get_child(i) as Button
		if btn != null:
			btn.button_pressed = (i + 1) == spawn_id
	spawn_point_selected.emit(spawn_id)
