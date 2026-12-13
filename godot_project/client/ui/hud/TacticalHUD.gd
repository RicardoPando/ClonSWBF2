class_name TacticalHUD
extends CanvasLayer
## Tactical infantry HUD (Etapa 1). Fed exclusively by owner-only
## VitalResourcesDeltaPacket data: HP bar, Stamina bar (with exhaustion warning),
## magazine/reserve ammo with reload indicator and the 1.5 s roll cooldown.
## Also shows faction/class identity, current perspective, mobility state and
## discrete server action-blocked notices. F4 collapses the Etapa 0 telemetry
## panel (peer_id, gl_compatibility, latency F1, anti-tamper F2).

@onready var _hp_bar: ProgressBar = $InfantryHUD/Margin/VBox/HpRow/HpBar
@onready var _stamina_bar: ProgressBar = $InfantryHUD/Margin/VBox/StaminaRow/StaminaBar
@onready var _stamina_warn: Label = $InfantryHUD/Margin/VBox/StaminaRow/StaminaWarn
@onready var _ammo_label: Label = $InfantryHUD/Margin/VBox/AmmoRow/AmmoLabel
@onready var _roll_label: Label = $InfantryHUD/Margin/VBox/RollRow/RollLabel
@onready var _identity_label: Label = $InfantryHUD/Margin/VBox/IdentityLabel
@onready var _state_label: Label = $InfantryHUD/Margin/VBox/StateLabel
@onready var _blocked_label: Label = $BlockedLabel
@onready var _reticle: Control = $CrosshairReticle
@onready var _telemetry_panel: PanelContainer = $TelemetryPanel
@onready var _telemetry_label: Label = $TelemetryPanel/Margin/VBox/TelemetryLabel
@onready var _btn_latency: Button = $TelemetryPanel/Margin/VBox/ButtonsRow/ToggleLatencyButton
@onready var _btn_tamper: Button = $TelemetryPanel/Margin/VBox/ButtonsRow/TamperButton
@onready var _infantry_hud: PanelContainer = $InfantryHUD

var _blocked_flash_rem: float = 0.0
var _reloading: bool = false
var _reload_label_text: String = ""

signal latency_toggled()
signal tamper_requested()


func _ready() -> void:
	_infantry_hud.visible = false
	_reticle.visible = false
	_btn_latency.pressed.connect(func() -> void: latency_toggled.emit())
	_btn_tamper.pressed.connect(func() -> void: tamper_requested.emit())


func _process(delta: float) -> void:
	if _blocked_flash_rem > 0.0:
		_blocked_flash_rem -= delta
		if _blocked_flash_rem <= 0.0:
			_blocked_label.visible = false


func set_deployed(deployed: bool) -> void:
	_infantry_hud.visible = deployed
	_reticle.visible = deployed


func set_identity(faction_name: String, trooper_class_name: String, weapon_name: String) -> void:
	_identity_label.text = "%s | %s | %s" % [faction_name, trooper_class_name, weapon_name]


func set_vitals(pkt: VitalResourcesDeltaPacket) -> void:
	if (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_HP) != 0 \
		or (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_MAX_HP) != 0:
		_hp_bar.max_value = maxf(1.0, pkt.max_hp)
		_hp_bar.value = pkt.hp
	if (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_STAMINA) != 0 \
		or (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_MAX_STAMINA) != 0:
		_stamina_bar.max_value = maxf(1.0, pkt.max_stamina)
		_stamina_bar.value = pkt.stamina
	if (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_AMMO_IN_MAG) != 0 \
		or (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_AMMO_RESERVE) != 0:
		_update_ammo_label(pkt.ammo_in_mag, pkt.ammo_reserve)
	if (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_ROLL_COOLDOWN) != 0:
		if pkt.roll_cooldown_rem > 0.0:
			_roll_label.text = "RODADA: %.1fs" % pkt.roll_cooldown_rem
		else:
			_roll_label.text = "RODADA: LISTA"
	if (pkt.dirty_mask & VitalResourcesDeltaPacket.MASK_FLAGS) != 0:
		_reloading = pkt.is_reloading()
		_stamina_warn.visible = pkt.is_stamina_exhausted()
		if pkt.is_action_blocked():
			flash_action_blocked()


func set_vitals_full(hp: float, max_hp: float, ammo_mag: int, ammo_res: int, stamina: float, max_stamina: float) -> void:
	_hp_bar.max_value = maxf(1.0, max_hp)
	_hp_bar.value = hp
	_stamina_bar.max_value = maxf(1.0, max_stamina)
	_stamina_bar.value = stamina
	_stamina_warn.visible = false
	_update_ammo_label(ammo_mag, ammo_res)
	_roll_label.text = "RODADA: LISTA"


func set_perspective(first_person: bool) -> void:
	_update_state_label_perspective("1RA PERSONA" if first_person else "3RA PERSONA")


var _perspective_text: String = "3RA PERSONA"
var _mobility_text: String = "WALK"


func set_mobility_state(mobility_state: int) -> void:
	match mobility_state:
		BinaryStreamCodec.MOBILITY_SPRINT:
			_mobility_text = "SPRINT"
		BinaryStreamCodec.MOBILITY_ROLL:
			_mobility_text = "ROLL"
		BinaryStreamCodec.MOBILITY_JETPACK:
			_mobility_text = "JETPACK"
		BinaryStreamCodec.MOBILITY_AIRBORNE:
			_mobility_text = "AIRBORNE"
		_:
			_mobility_text = "WALK"
	_update_state_label_perspective(_perspective_text)


func flash_action_blocked() -> void:
	_blocked_label.visible = true
	_blocked_flash_rem = 1.2


func set_telemetry_text(text: String) -> void:
	_telemetry_label.text = text


func set_latency_button_label(text: String) -> void:
	_btn_latency.text = text


func toggle_telemetry_panel() -> void:
	_telemetry_panel.visible = not _telemetry_panel.visible


func _update_ammo_label(ammo_mag: int, ammo_res: int) -> void:
	_ammo_label.text = "MUNICION: %d / %d%s" % [ammo_mag, ammo_res, "  [RECARGANDO]" if _reloading else ""]


func _update_state_label_perspective(perspective: String) -> void:
	_perspective_text = perspective
	_state_label.text = "%s | %s" % [_perspective_text, _mobility_text]
