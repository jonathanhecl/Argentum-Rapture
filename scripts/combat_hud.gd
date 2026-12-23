extends PanelContainer
## Displays current Wave, enemies remaining, Player HP bar, armor set, Power/Focus bar, and hit vignette.

@onready var _wave_label: Label = $VBoxContainer/WaveLabel
@onready var _class_label: Label = get_node_or_null("VBoxContainer/ClassLabel") as Label
@onready var _health_label: Label = $VBoxContainer/HealthLabel
@onready var _health_bar: ProgressBar = $VBoxContainer/HealthBar
@onready var _armor_label: Label = $VBoxContainer/ArmorLabel
@onready var _weapon_label: Label = get_node_or_null("VBoxContainer/WeaponLabel") as Label
@onready var _power_label: Label = $VBoxContainer/PowerLabel
@onready var _focus_bar: ProgressBar = $VBoxContainer/FocusBar
@onready var _damage_flash: ColorRect = get_node_or_null("../DamageFlash") as ColorRect

var _flash_tween: Tween = null
var _countdown_banner: PanelContainer = null
var _countdown_label: Label = null
var _countdown_tween: Tween = null
var _power_level: int = 1
var _meditating: bool = false
var _blocking: bool = false
var _player: Node = null


func _ready() -> void:
	_player = get_node_or_null("../../Player")
	if _player != null:
		if _player.has_signal("health_changed"):
			_player.health_changed.connect(_on_health_changed)
		if _player.has_signal("armor_changed"):
			_player.armor_changed.connect(_on_armor_changed)
		if _player.has_signal("class_changed"):
			_player.class_changed.connect(_on_class_changed)
		if _player.has_signal("weapon_changed"):
			_player.weapon_changed.connect(_on_weapon_changed)
		if _player.has_signal("power_changed"):
			_player.power_changed.connect(_on_power_changed)
		if _player.has_signal("meditation_changed"):
			_player.meditation_changed.connect(_on_meditation_changed)
		if _player.has_signal("block_changed"):
			_player.block_changed.connect(_on_block_changed)
		if _player.has_signal("blocked"):
			_player.blocked.connect(_on_player_blocked)
		if _player.has_signal("damaged"):
			_player.damaged.connect(_on_player_damaged)
		_on_health_changed(_player.get("health"), _player.get("max_health"))
		_on_power_changed(int(_player.get("power_level")), float(_player.get("focus")), 100.0)

	var wm := get_node_or_null("../../WaveManager")
	if wm != null:
		if wm.has_signal("wave_updated"):
			wm.wave_updated.connect(_on_wave_updated)
		if wm.has_signal("countdown_updated"):
			wm.countdown_updated.connect(_on_countdown_updated)
	_build_countdown_banner()


func _build_countdown_banner() -> void:
	var hud_layer := get_parent()
	if hud_layer == null:
		return
	var panel := PanelContainer.new()
	panel.name = "WaveCountdownBanner"
	panel.visible = false
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.offset_left = -150.0
	panel.offset_right = 150.0
	panel.offset_top = 68.0
	panel.offset_bottom = 116.0

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.08, 0.07, 0.82)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(0.86, 0.72, 0.32, 0.90)
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)

	var label := Label.new()
	label.name = "CountdownLabel"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", Color(0.96, 0.90, 0.56, 1.0))
	label.text = "WAVE 1 IN 10s"
	panel.add_child(label)

	hud_layer.call_deferred("add_child", panel)
	_countdown_banner = panel
	_countdown_label = label


func _on_countdown_updated(wave_num: int, seconds_left: int, active: bool) -> void:
	if _countdown_banner == null or _countdown_label == null:
		return
	_countdown_banner.visible = active
	if not active:
		if _countdown_tween != null and _countdown_tween.is_valid():
			_countdown_tween.kill()
		_countdown_banner.scale = Vector2.ONE
		return

	_countdown_label.text = "WAVE %d IN %ds" % [wave_num, seconds_left]
	if seconds_left <= 3:
		_countdown_label.add_theme_color_override("font_color", Color(1.0, 0.68, 0.24, 1.0))
		_countdown_banner.pivot_offset = _countdown_banner.size * 0.5
		if _countdown_tween != null and _countdown_tween.is_valid():
			_countdown_tween.kill()
		_countdown_banner.scale = Vector2(1.08, 1.08)
		_countdown_tween = create_tween()
		_countdown_tween.tween_property(_countdown_banner, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		_countdown_label.add_theme_color_override("font_color", Color(0.96, 0.90, 0.56, 1.0))
		_countdown_banner.scale = Vector2.ONE


func _on_wave_updated(wave_num: int, enemies_remaining: int, status_text: String) -> void:
	if _wave_label == null:
		return
	if status_text != "":
		_wave_label.text = status_text
	else:
		_wave_label.text = "Wave %d   |   Enemies: %d" % [wave_num, enemies_remaining]


func _on_health_changed(current: int, maximum: int) -> void:
	if _health_label != null:
		_health_label.text = "HP: %d / %d" % [current, maximum]
	if _health_bar != null:
		_health_bar.max_value = maximum
		_health_bar.value = current


func _on_armor_label_text(display_name: String) -> void:
	if _armor_label != null:
		_armor_label.text = "Armor: " + display_name


func _on_armor_changed(display_name: String) -> void:
	_on_armor_label_text(display_name)


func _on_weapon_changed(display_name: String) -> void:
	if _weapon_label != null:
		_weapon_label.text = "Weapon: " + display_name


func _on_class_changed(_class_id: String, display_name: String) -> void:
	if _class_label != null:
		_class_label.text = "Class: " + display_name


func _on_power_changed(level: int, current_focus: float, max_focus: float) -> void:
	_power_level = level
	if _focus_bar != null:
		_focus_bar.max_value = max_focus
		_focus_bar.value = current_focus
	_refresh_power_label()


func _on_meditation_changed(active: bool) -> void:
	_meditating = active
	_refresh_power_label()


func _on_block_changed(active: bool) -> void:
	_blocking = active
	_refresh_power_label()


func _refresh_power_label() -> void:
	if _power_label == null:
		return
	var dmg: int = int(_player.get("attack_damage")) if _player != null else 34
	var prefix: String = "Power MAX" if _power_level >= 5 else ("Power Lv. %d" % _power_level)
	if _blocking:
		_power_label.text = "%s  |  Blocking" % prefix
	elif _meditating:
		_power_label.text = "%s  |  Meditating" % prefix
	else:
		_power_label.text = "%s  |  DMG %d" % [prefix, dmg]


func _on_player_blocked() -> void:
	if _damage_flash == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_damage_flash.color = Color(0.55, 0.78, 1.0, 0.22)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_damage_flash, "color:a", 0.0, 0.22)


func _on_player_damaged() -> void:
	if _damage_flash == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_damage_flash.color = Color(0.85, 0.06, 0.08, 0.36)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_damage_flash, "color:a", 0.0, 0.32)
