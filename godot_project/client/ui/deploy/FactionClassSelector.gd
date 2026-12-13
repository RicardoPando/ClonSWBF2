class_name FactionClassSelector
extends VBoxContainer
## Dynamically builds faction and class cards straight from DataCatalog (.tres),
## showing real stats (HP, Stamina, Speed, Jetpack, Primary Weapon). Editing any
## .tres updates this UI and the authoritative server without touching code.

signal selection_changed(faction_id: int, class_id: int)

var selected_faction_id: int = 1
var selected_class_id: int = 1

var _faction_row: HBoxContainer = null
var _class_grid: GridContainer = null
var _class_cards: Dictionary = {}


func _ready() -> void:
	add_theme_constant_override("separation", 10)

	var faction_title: Label = Label.new()
	faction_title.text = "FACCION"
	add_child(faction_title)

	_faction_row = HBoxContainer.new()
	_faction_row.add_theme_constant_override("separation", 10)
	add_child(_faction_row)

	var class_title: Label = Label.new()
	class_title.text = "CLASE"
	add_child(class_title)

	_class_grid = GridContainer.new()
	_class_grid.columns = 2
	_class_grid.add_theme_constant_override("h_separation", 8)
	_class_grid.add_theme_constant_override("v_separation", 8)
	add_child(_class_grid)

	rebuild_from_catalog()


func rebuild_from_catalog() -> void:
	DataCatalog.ensure_loaded()
	for child: Node in _faction_row.get_children():
		child.queue_free()
	for child: Node in _class_grid.get_children():
		child.queue_free()
	_class_cards.clear()

	for faction: FactionData in DataCatalog.get_all_factions():
		var btn: Button = Button.new()
		btn.toggle_mode = true
		btn.custom_minimum_size = Vector2(280.0, 0.0)
		btn.text = "%s\n[%s] HP x%.2f | VEL x%.2f | STA x%.2f" % [
			faction.display_name,
			faction.emblem_code,
			faction.hp_modifier,
			faction.speed_modifier,
			faction.stamina_modifier,
		]
		var fid: int = faction.faction_id
		btn.pressed.connect(func() -> void: _on_faction_selected(fid))
		_faction_row.add_child(btn)
		if fid == selected_faction_id:
			btn.button_pressed = true

	_rebuild_class_cards()


func _rebuild_class_cards() -> void:
	for child: Node in _class_grid.get_children():
		child.queue_free()
	_class_cards.clear()

	var faction: FactionData = DataCatalog.get_faction(selected_faction_id)
	if faction == null:
		return
	var first_valid: int = 0
	for class_data: ClassData in faction.available_classes:
		if class_data == null:
			continue
		if first_valid == 0:
			first_valid = class_data.class_id
		var card: Button = Button.new()
		card.toggle_mode = true
		card.custom_minimum_size = Vector2(280.0, 96.0)
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var weapon_name: String = "-"
		if class_data.primary_weapon != null:
			weapon_name = class_data.primary_weapon.display_name
		card.text = "%s\nHP %.0f | STA %.0f | VEL %.1f/%.1f\nJetpack: %s | Arma: %s" % [
			class_data.display_name,
			class_data.max_hp * faction.hp_modifier,
			class_data.max_stamina * faction.stamina_modifier,
			class_data.walk_speed * faction.speed_modifier,
			class_data.sprint_speed * faction.speed_modifier,
			"SI" if class_data.has_jetpack else "NO",
			weapon_name,
		]
		var cid: int = class_data.class_id
		card.pressed.connect(func() -> void: _on_class_selected(cid))
		_class_grid.add_child(card)
		_class_cards[cid] = card

	if not _class_cards.has(selected_class_id):
		selected_class_id = first_valid
	if _class_cards.has(selected_class_id):
		(_class_cards[selected_class_id] as Button).button_pressed = true


func _on_faction_selected(faction_id: int) -> void:
	selected_faction_id = faction_id
	for child: Node in _faction_row.get_children():
		if child is Button:
			(child as Button).button_pressed = false
	for i: int in range(DataCatalog.get_all_factions().size()):
		var f: FactionData = DataCatalog.get_all_factions()[i]
		if f.faction_id == faction_id and i < _faction_row.get_child_count():
			(_faction_row.get_child(i) as Button).button_pressed = true
	_rebuild_class_cards()
	selection_changed.emit(selected_faction_id, selected_class_id)


func _on_class_selected(class_id: int) -> void:
	selected_class_id = class_id
	for cid_variant: Variant in _class_cards.keys():
		(_class_cards[int(cid_variant)] as Button).button_pressed = int(cid_variant) == class_id
	selection_changed.emit(selected_faction_id, selected_class_id)
