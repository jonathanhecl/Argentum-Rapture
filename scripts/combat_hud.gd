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
	if wm != null and wm.has_signal("wave_updated"):
		wm.wave_updated.connect(_on_wave_updated)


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
