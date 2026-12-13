class_name DeployMenu
extends Control
## Initial deploy overlay (and respawn/loadout menu, reopen with M).
## Sends the binary PKT_DEPLOY_REQUEST selection and is hidden only after the
## server answers with PKT_DEPLOY_CONFIRM.

signal deploy_requested(faction_id: int, class_id: int, spawn_point_id: int)

var _selector: FactionClassSelector = null
var _spawn_selector: SpawnPointSelector = null
var _deploy_button: Button = null
var _status_label: Label = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.03, 0.05, 0.08, 0.88)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.13, 0.97)
	style.border_color = Color(0.30, 0.55, 0.80, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var title: Label = Label.new()
	title.text = "DESPLIEGUE DE INFANTERIA - ETAPA 1"
	title.add_theme_font_size_override("font_size", 20)
	vbox.add_child(title)

	_selector = FactionClassSelector.new()
	vbox.add_child(_selector)

	var spawn_title: Label = Label.new()
	spawn_title.text = "PUNTO DE APARICION"
	vbox.add_child(spawn_title)

	_spawn_selector = SpawnPointSelector.new()
	vbox.add_child(_spawn_selector)

	_deploy_button = Button.new()
	_deploy_button.text = "DESPLEGAR"
	_deploy_button.custom_minimum_size = Vector2(0.0, 44.0)
	_deploy_button.add_theme_font_size_override("font_size", 18)
	_deploy_button.pressed.connect(_on_deploy_pressed)
	vbox.add_child(_deploy_button)

	_status_label = Label.new()
	_status_label.text = "Selecciona faccion, clase y punto de aparicion."
	_status_label.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_status_label)


func open_menu() -> void:
	visible = true
	_deploy_button.disabled = false
	_status_label.text = "Selecciona faccion, clase y punto de aparicion."


func set_deploy_pending() -> void:
	_deploy_button.disabled = true
	_status_label.text = "Solicitud enviada. Esperando confirmacion del servidor..."


func set_deploy_rejected() -> void:
	_deploy_button.disabled = false
	_status_label.text = "Despliegue RECHAZADO por el servidor (IDs invalidos)."


func get_selected_faction_id() -> int:
	return _selector.selected_faction_id


func get_selected_class_id() -> int:
	return _selector.selected_class_id


func get_selected_spawn_point_id() -> int:
	return _spawn_selector.selected_spawn_point_id


func _on_deploy_pressed() -> void:
	deploy_requested.emit(
		_selector.selected_faction_id,
		_selector.selected_class_id,
		_spawn_selector.selected_spawn_point_id
	)
