class_name DamageNumber
extends Node3D
## Floating 3D-anchored combat damage numbers with dramatic headshot/crit styling.
##
## Usage:
##   DamageNumber.spawn(host, hit_pos, damage, {"is_headshot": true, "is_kill": true})
##   DamageNumber.spawn_hit(host, hit_pos, damage, is_headshot, is_crit, is_player_victim)

const MAX_ACTIVE: int = 48
const GROUP_NAME: StringName = &"damage_numbers"

const NORMAL_DURATION: float = 0.78
const PLAYER_DURATION: float = 0.88
const BLOCKED_DURATION: float = 0.72
const CRIT_DURATION: float = 1.38
const HEADSHOT_DURATION: float = 1.54
const KILL_BONUS_DURATION: float = 0.16

# Medieval dark-fantasy palette matching Argentum Rapture HUD/title theme
const COLOR_NORMAL: Color = Color(0.98, 0.96, 0.90, 1.0)
const COLOR_NORMAL_OUTLINE: Color = Color(0.08, 0.06, 0.06, 0.96)
const COLOR_ARMORED: Color = Color(0.84, 0.90, 0.97, 1.0)
const COLOR_ARMORED_OUTLINE: Color = Color(0.08, 0.11, 0.16, 0.96)
const COLOR_BLOCKED: Color = Color(0.72, 0.89, 1.0, 1.0)
const COLOR_BLOCKED_OUTLINE: Color = Color(0.05, 0.10, 0.18, 0.96)
const COLOR_PLAYER_HIT: Color = Color(1.0, 0.25, 0.22, 1.0)
const COLOR_PLAYER_OUTLINE: Color = Color(0.16, 0.01, 0.02, 0.98)
const COLOR_HEAL: Color = Color(0.42, 1.0, 0.56, 1.0)
const COLOR_HEAL_OUTLINE: Color = Color(0.04, 0.14, 0.06, 0.96)

const COLOR_CRIT_FLASH: Color = Color(1.38, 1.28, 0.86, 1.0)
const COLOR_CRIT_GOLD: Color = Color(1.25, 0.84, 0.16, 1.0)
const COLOR_CRIT_EMBER: Color = Color(1.16, 0.34, 0.08, 1.0)
const COLOR_CRIT_OUTLINE: Color = Color(0.16, 0.02, 0.01, 0.98)
const COLOR_PLAYER_CRIT_FLASH: Color = Color(1.35, 0.72, 0.32, 1.0)
const COLOR_PLAYER_CRIT_CORE: Color = Color(1.18, 0.14, 0.14, 1.0)

const COLOR_TAG_GOLD: Color = Color(1.26, 0.92, 0.32, 1.0)
const COLOR_TAG_OUTLINE: Color = Color(0.18, 0.03, 0.01, 0.98)

static var _self_script: GDScript = null
static var _font_normal: FontVariation = null
static var _font_crit: FontVariation = null
static var _font_tag: FontVariation = null
static var _tex_halo: ImageTexture = null
static var _tex_starburst: ImageTexture = null
static var _tex_ring: ImageTexture = null

var is_crit: bool = false
var is_headshot: bool = false
var is_kill: bool = false
var is_player_victim: bool = false
var display_text: String = ""
var tag_text: String = ""
var duration: float = NORMAL_DURATION

var _elapsed: float = 0.0
var _base_offset: Vector2 = Vector2.ZERO
var _drift_vel: Vector2 = Vector2.ZERO
var _base_scale: float = 1.0
var _shake_amp: float = 0.0
var _shake_freq: float = 52.0
var _shake_phase: float = 0.0
var _shake_duration: float = 0.22
var _star_base_rot: float = 0.0
var _main_label: Label3D = null
var _tag_label: Label3D = null
var _halo_sprite: Sprite3D = null
var _star_sprite: Sprite3D = null
var _ring_sprite: Sprite3D = null
var _style: String = "normal"
var _initialized: bool = false


static func spawn(tree_or_parent: Variant, world_pos: Vector3, amount: Variant, opts: Dictionary = {}) -> Node3D:
	var host: Node = _resolve_host(tree_or_parent)
	if host == null:
		return null

	_ensure_assets()
	_evict_overflow(host)

	if _self_script == null:
		_self_script = load("res://scripts/damage_number.gd") as GDScript
	var instance: Node3D = _self_script.new() as Node3D
	instance.name = "DamageNumber"
	instance.add_to_group(GROUP_NAME)
	instance.call("_configure", amount, opts)
	host.add_child(instance)
	if instance.is_inside_tree():
		instance.global_position = world_pos
	else:
		instance.position = world_pos
	return instance


static func spawn_hit(
	host: Variant,
	world_pos: Vector3,
	amount: Variant,
	headshot: bool = false,
	crit: bool = false,
	player_victim: bool = false
) -> Node3D:
	return spawn(host, world_pos, amount, {
		"is_headshot": headshot,
		"is_crit": crit or headshot,
		"is_player_victim": player_victim,
	})


static func spawn_crit(
	host: Variant,
	world_pos: Vector3,
	amount: Variant,
	tag: String = "HEADSHOT",
	kill: bool = false
) -> Node3D:
	return spawn(host, world_pos, amount, {
		"is_crit": true,
		"is_headshot": tag.to_upper().contains("HEAD"),
		"is_kill": kill,
		"tag": tag,
	})


static func clear_all(tree: SceneTree) -> void:
	if tree == null:
		return
	var nodes: Array[Node] = tree.get_nodes_in_group(GROUP_NAME)
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()


static func _resolve_host(tree_or_parent: Variant) -> Node:
	if tree_or_parent == null:
		return null
	if tree_or_parent is SceneTree:
		var st := tree_or_parent as SceneTree
		return st.current_scene if st.current_scene != null else st.root
	if not (tree_or_parent is Node) or not is_instance_valid(tree_or_parent):
		return null
	var node := tree_or_parent as Node
	# Avoid parenting floating numbers to a dying character body that may scale/rotate/free
	if node is CharacterBody3D and node.get_parent() != null:
		return node.get_parent()
	return node


static func _evict_overflow(host: Node) -> void:
	var tree: SceneTree = host.get_tree()
	if tree == null:
		return
	var existing: Array[Node] = tree.get_nodes_in_group(GROUP_NAME)
	var overflow: int = existing.size() - (MAX_ACTIVE - 1)
	for i in range(maxi(0, overflow)):
		if is_instance_valid(existing[i]):
			existing[i].queue_free()


static func _ensure_assets() -> void:
	if _font_normal == null:
		var base_font: Font = ThemeDB.fallback_font
		_font_normal = FontVariation.new()
		_font_normal.base_font = base_font
		_font_normal.variation_embolden = 0.65
		_font_normal.spacing_glyph = 1

		_font_crit = FontVariation.new()
		_font_crit.base_font = base_font
		_font_crit.variation_embolden = 1.05
		_font_crit.spacing_glyph = 2

		_font_tag = FontVariation.new()
		_font_tag.base_font = base_font
		_font_tag.variation_embolden = 0.90
		_font_tag.spacing_glyph = 5

	if _tex_halo == null:
		_tex_halo = _build_halo_texture(128)
	if _tex_starburst == null:
		_tex_starburst = _build_starburst_texture(128)
	if _tex_ring == null:
		_tex_ring = _build_ring_texture(128)


static func _build_halo_texture(size: int) -> ImageTexture:
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half: float = float(size) * 0.5
	for y in range(size):
		var dy: float = (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx: float = (float(x) + 0.5 - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			if r >= 1.0:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var angle: float = atan2(dy, dx)
			var rays: float = 0.78 + 0.22 * pow(absf(cos(angle * 4.0)), 3.0)
			var core: float = exp(-r * r * 7.5)
			var outer: float = pow(1.0 - r, 2.2) * rays
			var alpha: float = clampf(core * 0.95 + outer * 0.55, 0.0, 1.0)
			var g: float = lerpf(0.28, 1.0, clampf(core * 1.15 + (1.0 - r) * 0.35, 0.0, 1.0))
			var b: float = lerpf(0.06, 0.85, clampf(core * 1.35, 0.0, 1.0))
			img.set_pixel(x, y, Color(1.0, g, b, alpha))
	return ImageTexture.create_from_image(img)


static func _build_starburst_texture(size: int) -> ImageTexture:
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half: float = float(size) * 0.5
	for y in range(size):
		var dy: float = (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx: float = (float(x) + 0.5 - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			if r >= 1.0:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var angle: float = atan2(dy, dx)
			var spike_major: float = pow(maxf(0.0, absf(cos(angle * 2.0))), 10.0)
			var spike_minor: float = pow(maxf(0.0, absf(cos((angle + PI * 0.25) * 2.0))), 12.0) * 0.65
			var flare: float = maxf(spike_major, spike_minor) * pow(1.0 - r, 1.55)
			var center_dot: float = exp(-r * r * 24.0)
			var alpha: float = clampf(flare * 0.95 + center_dot * 0.90, 0.0, 1.0)
			var g: float = lerpf(0.45, 1.0, center_dot)
			var b: float = lerpf(0.10, 0.92, center_dot)
			img.set_pixel(x, y, Color(1.0, g, b, alpha))
	return ImageTexture.create_from_image(img)


static func _build_ring_texture(size: int) -> ImageTexture:
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half: float = float(size) * 0.5
	for y in range(size):
		var dy: float = (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx: float = (float(x) + 0.5 - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			if r >= 1.0:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var ring_dist: float = absf(r - 0.80)
			var band: float = exp(-(ring_dist * ring_dist) / (0.055 * 0.055))
			var inner_glow: float = exp(-(ring_dist * ring_dist) / (0.14 * 0.14)) * 0.35
			var alpha: float = clampf(band + inner_glow, 0.0, 1.0)
			var g: float = lerpf(0.42, 0.96, band)
			var b: float = lerpf(0.12, 0.72, band * band)
			img.set_pixel(x, y, Color(1.0, g, b, alpha))
	return ImageTexture.create_from_image(img)


func _configure(amount: Variant, opts: Dictionary) -> void:
	is_headshot = bool(opts.get("is_headshot", false))
	is_crit = bool(opts.get("is_crit", false)) or is_headshot
	is_kill = bool(opts.get("is_kill", false))
	is_player_victim = bool(opts.get("is_player_victim", opts.get("victim_is_player", false)))
	var is_armored: bool = bool(opts.get("is_armored", false))
	var is_blocked: bool = bool(opts.get("is_blocked", false))
	var is_heal: bool = bool(opts.get("is_heal", false))
	var duration_scale: float = maxf(0.25, float(opts.get("duration_scale", 1.0)))
	var scale_mult: float = maxf(0.25, float(opts.get("scale_mult", 1.0)))

	# Determine visual style
	if is_blocked:
		_style = "blocked"
	elif is_heal:
		_style = "heal"
	elif is_crit:
		_style = "player_crit" if is_player_victim else "crit"
	elif is_player_victim:
		_style = "player_hit"
	elif is_armored:
		_style = "armored"
	else:
		_style = "normal"

	# Format primary text
	var custom_text: String = str(opts.get("text", ""))
	if custom_text != "":
		display_text = custom_text
	elif amount is String:
		display_text = amount
	else:
		var num: int = int(round(float(amount)))
		if _style == "blocked" and num <= 0:
			display_text = "BLOCK"
		elif _style == "heal":
			display_text = "+%d" % absi(num)
		elif _style == "player_hit" or _style == "player_crit":
			display_text = "-%d%s" % [absi(num), "!" if is_crit else ""]
		elif is_crit:
			display_text = "%d!" % num
		else:
			display_text = str(num)

	# Format optional secondary tag
	var custom_tag: String = str(opts.get("tag", ""))
	if custom_tag != "":
		tag_text = custom_tag
	elif is_headshot:
		tag_text = "HEADSHOT"
	elif is_crit:
		tag_text = "CRIT"
	elif is_blocked and display_text != "BLOCK":
		tag_text = "BLOCKED"
	else:
		tag_text = ""

	# Lifetime and motion parameters
	match _style:
		"crit", "player_crit":
			duration = (HEADSHOT_DURATION if is_headshot else CRIT_DURATION)
			if is_kill:
				duration += KILL_BONUS_DURATION
			_base_scale = (1.14 if is_headshot else 1.05) * (1.12 if is_kill else 1.0) * scale_mult
			_base_offset = Vector2(0.0, 4.0)
			_drift_vel = Vector2(0.0, 56.0 if is_headshot else 48.0)
			_shake_amp = 15.0 if is_headshot else 11.0
			if is_kill:
				_shake_amp += 3.0
			_shake_duration = 0.24 if is_headshot else 0.18
			_shake_freq = 58.0
		"player_hit":
			duration = PLAYER_DURATION
			_base_scale = 1.04 * scale_mult
			_base_offset = Vector2(randf_range(-10.0, 10.0), 4.0)
			_drift_vel = Vector2(randf_range(-14.0, 14.0), 38.0)
			_shake_amp = 7.0
			_shake_duration = 0.14
			_shake_freq = 64.0
		"blocked":
			duration = BLOCKED_DURATION
			_base_scale = 0.94 * scale_mult
			_base_offset = Vector2(randf_range(-12.0, 12.0), 6.0)
			_drift_vel = Vector2(randf_range(-18.0, 18.0), 42.0)
			_shake_amp = 3.5
			_shake_duration = 0.08
		"heal":
			duration = NORMAL_DURATION * 1.1
			_base_scale = 0.98 * scale_mult
			_base_offset = Vector2(randf_range(-10.0, 10.0), 6.0)
			_drift_vel = Vector2(0.0, 46.0)
			_shake_amp = 0.0
		_:
			duration = NORMAL_DURATION
			_base_scale = (1.06 if is_kill else 1.0) * scale_mult
			var lat_bias: float = 0.0
			var raw_hit_dir: Variant = opts.get("hit_dir", Vector3.ZERO)
			if raw_hit_dir is Vector3 and (raw_hit_dir as Vector3).length_squared() > 0.001:
				lat_bias = signf((raw_hit_dir as Vector3).x) * 8.0
			_base_offset = Vector2(randf_range(-14.0, 14.0) + lat_bias * 0.4, randf_range(2.0, 10.0))
			_drift_vel = Vector2(randf_range(-24.0, 24.0) + lat_bias, randf_range(52.0, 68.0))
			_shake_amp = 0.0

	duration *= duration_scale
	_shake_phase = randf() * TAU
	_build_nodes()
	_initialized = true
	_apply_animation(0.0)


func _build_nodes() -> void:
	var is_big_crit: bool = (_style == "crit" or _style == "player_crit")

	if is_big_crit:
		_halo_sprite = _make_fx_sprite(_tex_halo, 0.00265 if is_headshot else 0.00220, 40)
		add_child(_halo_sprite)

		_star_sprite = _make_fx_sprite(_tex_starburst, 0.00310 if is_headshot else 0.00250, 41)
		_star_base_rot = randf() * TAU
		_star_sprite.rotation.z = _star_base_rot
		add_child(_star_sprite)

		if is_headshot or is_kill:
			_ring_sprite = _make_fx_sprite(_tex_ring, 0.00295, 42)
			add_child(_ring_sprite)

	_main_label = Label3D.new()
	_main_label.name = "NumberLabel"
	_main_label.text = display_text
	_main_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_main_label.no_depth_test = true
	_main_label.fixed_size = true
	_main_label.shaded = false
	_main_label.double_sided = true
	_main_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_main_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_main_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	match _style:
		"crit", "player_crit":
			_main_label.font = _font_crit
			_main_label.font_size = (72 if is_headshot else 66) + (6 if is_kill else 0)
			_main_label.pixel_size = 0.00162 if is_headshot else 0.00150
			_main_label.outline_size = 20 if is_headshot else 18
			_main_label.outline_modulate = COLOR_CRIT_OUTLINE
			_main_label.modulate = COLOR_PLAYER_CRIT_FLASH if _style == "player_crit" else COLOR_CRIT_FLASH
			_main_label.render_priority = 50
		"player_hit":
			_main_label.font = _font_normal
			_main_label.font_size = 46
			_main_label.pixel_size = 0.00130
			_main_label.outline_size = 13
			_main_label.outline_modulate = COLOR_PLAYER_OUTLINE
			_main_label.modulate = COLOR_PLAYER_HIT
			_main_label.render_priority = 24
		"armored":
			_main_label.font = _font_normal
			_main_label.font_size = 40
			_main_label.pixel_size = 0.00122
			_main_label.outline_size = 11
			_main_label.outline_modulate = COLOR_ARMORED_OUTLINE
			_main_label.modulate = COLOR_ARMORED
			_main_label.render_priority = 20
		"blocked":
			_main_label.font = _font_normal
			_main_label.font_size = 38
			_main_label.pixel_size = 0.00122
			_main_label.outline_size = 11
			_main_label.outline_modulate = COLOR_BLOCKED_OUTLINE
			_main_label.modulate = COLOR_BLOCKED
			_main_label.render_priority = 22
		"heal":
			_main_label.font = _font_normal
			_main_label.font_size = 42
			_main_label.pixel_size = 0.00125
			_main_label.outline_size = 11
			_main_label.outline_modulate = COLOR_HEAL_OUTLINE
			_main_label.modulate = COLOR_HEAL
			_main_label.render_priority = 22
		_:
			_main_label.font = _font_normal
			_main_label.font_size = 42
			_main_label.pixel_size = 0.00125
			_main_label.outline_size = 11
			_main_label.outline_modulate = COLOR_NORMAL_OUTLINE
			_main_label.modulate = COLOR_NORMAL
			_main_label.render_priority = 20

	add_child(_main_label)

	if tag_text != "":
		_tag_label = Label3D.new()
		_tag_label.name = "TagLabel"
		_tag_label.text = tag_text
		_tag_label.font = _font_tag
		_tag_label.font_size = 24 if is_big_crit else 19
		_tag_label.pixel_size = 0.00142 if is_big_crit else 0.00118
		_tag_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_tag_label.no_depth_test = true
		_tag_label.fixed_size = true
		_tag_label.shaded = false
		_tag_label.double_sided = true
		_tag_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tag_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_tag_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_tag_label.outline_size = 10 if is_big_crit else 7
		_tag_label.outline_modulate = COLOR_TAG_OUTLINE if is_big_crit else COLOR_BLOCKED_OUTLINE
		_tag_label.modulate = (COLOR_PLAYER_CRIT_CORE if _style == "player_crit" else COLOR_TAG_GOLD) if is_big_crit else COLOR_BLOCKED
		_tag_label.render_priority = 51 if is_big_crit else 23
		add_child(_tag_label)


func _make_fx_sprite(tex: Texture2D, px_size: float, prio: int) -> Sprite3D:
	var spr := Sprite3D.new()
	spr.texture = tex
	spr.pixel_size = px_size
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.no_depth_test = true
	spr.fixed_size = true
	spr.shaded = false
	spr.double_sided = true
	spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spr.render_priority = prio
	spr.modulate = Color(1.0, 1.0, 1.0, 0.0)
	return spr


func _process(delta: float) -> void:
	step_animation(delta)


func step_animation(delta: float) -> void:
	if not _initialized:
		return
	_elapsed += maxf(0.0, delta)
	if _elapsed >= duration:
		queue_free()
		return
	_apply_animation(_elapsed)


func _apply_animation(t: float) -> void:
	var p: float = clampf(t / maxf(0.001, duration), 0.0, 1.0)
	var shake_vec: Vector2 = Vector2.ZERO
	if _shake_amp > 0.0 and t < _shake_duration:
		var decay: float = 1.0 - (t / _shake_duration)
		decay *= decay
		shake_vec.x = sin(t * _shake_freq + _shake_phase) * _shake_amp * decay
		shake_vec.y = cos(t * _shake_freq * 1.37 + _shake_phase) * _shake_amp * 0.72 * decay

	if _style == "crit" or _style == "player_crit":
		_apply_crit_animation(t, p, shake_vec)
	else:
		_apply_standard_animation(t, p, shake_vec)


func _apply_crit_animation(t: float, p: float, shake_vec: Vector2) -> void:
	# Scale slam: oversized arrival -> hard crunch -> punchy overshoot -> long savoring hang
	var sc: float = 1.0
	if t < 0.065:
		var k: float = t / 0.065
		sc = lerpf(2.35, 0.94, k * k)
	elif t < 0.145:
		var k: float = (t - 0.065) / 0.080
		sc = lerpf(0.94, 1.24, _ease_out_back(k))
	elif t < 0.28:
		var k: float = (t - 0.145) / 0.135
		sc = lerpf(1.24, 1.06, _ease_out_quad(k))
	elif p > 0.76:
		var k: float = (p - 0.76) / 0.24
		sc = lerpf(1.06, 0.88, k * k)
	else:
		# Subtle breathing glow pulse during hang time
		sc = 1.06 + sin((t - 0.28) * 9.0) * 0.025

	# Float curve: punchy rise early, gentle hover mid, graceful drift at tail
	var float_y: float = _drift_vel.y * _ease_out_cubic(minf(1.0, p * 1.15)) + maxf(0.0, p - 0.55) * 42.0
	var cur_offset: Vector2 = _base_offset + Vector2(0.0, float_y) + shake_vec

	# Color ramp: blinding white-gold flash -> molten gold -> blazing crimson ember
	var col: Color
	if _style == "player_crit":
		if t < 0.07:
			col = COLOR_PLAYER_CRIT_FLASH.lerp(COLOR_PLAYER_CRIT_CORE, t / 0.07)
		else:
			col = COLOR_PLAYER_CRIT_CORE
	else:
		if t < 0.06:
			col = COLOR_CRIT_FLASH.lerp(COLOR_CRIT_GOLD, t / 0.06)
		elif t < 0.48:
			col = COLOR_CRIT_GOLD
		else:
			var ember_t: float = clampf((t - 0.48) / 0.52, 0.0, 1.0)
			col = COLOR_CRIT_GOLD.lerp(COLOR_CRIT_EMBER, ember_t)

	var alpha: float = 1.0
	if p > 0.72:
		alpha = 1.0 - _ease_in_quad((p - 0.72) / 0.28)
	col.a = alpha

	var outline_col: Color = COLOR_CRIT_OUTLINE
	outline_col.a = COLOR_CRIT_OUTLINE.a * alpha

	if _main_label != null:
		_main_label.offset = cur_offset
		_main_label.scale = Vector3.ONE * (_base_scale * sc)
		_main_label.modulate = col
		_main_label.outline_modulate = outline_col

	if _tag_label != null:
		var main_px: float = _main_label.pixel_size if _main_label != null else 0.00162
		var tag_ratio: float = main_px / maxf(0.0001, _tag_label.pixel_size)
		var tag_pop: float = _ease_out_back(clampf(t / 0.14, 0.0, 1.0))
		var tag_y_lift: float = (58.0 if is_headshot else 52.0) * _base_scale + (1.0 - tag_pop) * -14.0
		_tag_label.offset = cur_offset * tag_ratio + Vector2(0.0, tag_y_lift)
		_tag_label.scale = Vector3.ONE * (_base_scale * lerpf(0.65, 1.02, tag_pop))
		var tag_col: Color = COLOR_PLAYER_CRIT_CORE if _style == "player_crit" else COLOR_TAG_GOLD
		if t < 0.08:
			tag_col = COLOR_CRIT_FLASH.lerp(tag_col, t / 0.08)
		tag_col.a = alpha
		var tag_out: Color = COLOR_TAG_OUTLINE
		tag_out.a = COLOR_TAG_OUTLINE.a * alpha
		_tag_label.modulate = tag_col
		_tag_label.outline_modulate = tag_out

	if _halo_sprite != null:
		var hp: float = clampf(t / 0.68, 0.0, 1.0)
		var h_alpha: float = (1.0 - _ease_in_quad(hp)) * (0.92 if is_headshot else 0.76)
		var h_col: Color = (Color(1.30, 0.22, 0.12) if _style == "player_crit" else Color(1.36, 0.84, 0.22).lerp(Color(1.18, 0.24, 0.06), hp))
		h_col.a = h_alpha
		_halo_sprite.offset = cur_offset * (0.00162 / 0.00265 if is_headshot else 0.00150 / 0.00220)
		_halo_sprite.scale = Vector3.ONE * (_base_scale * lerpf(0.38, 1.48, _ease_out_cubic(hp)))
		_halo_sprite.modulate = h_col
		_halo_sprite.visible = h_alpha > 0.01

	if _star_sprite != null:
		var sp: float = clampf(t / 0.30, 0.0, 1.0)
		var s_alpha: float = (1.0 - sp * sp) * (1.0 if is_headshot else 0.82)
		var s_col: Color = Color(1.42, 1.18, 0.64).lerp(Color(1.22, 0.36, 0.08), sp)
		s_col.a = s_alpha
		_star_sprite.offset = cur_offset * (0.00162 / 0.00310 if is_headshot else 0.00150 / 0.00250)
		_star_sprite.scale = Vector3.ONE * (_base_scale * lerpf(0.32, 1.88, _ease_out_quad(sp)))
		_star_sprite.rotation.z = _star_base_rot + t * 2.8
		_star_sprite.modulate = s_col
		_star_sprite.visible = s_alpha > 0.01

	if _ring_sprite != null:
		var rp: float = clampf(t / 0.36, 0.0, 1.0)
		var r_alpha: float = (1.0 - _ease_in_quad(rp)) * (0.90 if is_kill else 0.78)
		var r_col: Color = (Color(1.28, 0.28, 0.16) if _style == "player_crit" else Color(1.35, 0.90, 0.30).lerp(Color(1.15, 0.28, 0.08), rp))
		r_col.a = r_alpha
		_ring_sprite.offset = cur_offset * (0.00162 / 0.00295 if is_headshot else 0.00150 / 0.00295)
		_ring_sprite.scale = Vector3.ONE * (_base_scale * lerpf(0.24, 2.08, _ease_out_cubic(rp)))
		_ring_sprite.modulate = r_col
		_ring_sprite.visible = r_alpha > 0.01


func _apply_standard_animation(t: float, p: float, shake_vec: Vector2) -> void:
	var sc: float = 1.0
	if t < 0.085:
		sc = lerpf(0.42, 1.20, _ease_out_back(t / 0.085))
	elif t < 0.18:
		sc = lerpf(1.20, 1.0, (t - 0.085) / 0.095)
	elif p > 0.68:
		var tail: float = (p - 0.68) / 0.32
		sc = lerpf(1.0, 0.84, tail * tail)

	# Slight parabolic arc for crisp readable separation on consecutive hits
	var arc_y: float = _drift_vel.y * _ease_out_cubic(p) - (p * p * 14.0 if _style != "heal" else 0.0)
	var cur_offset: Vector2 = _base_offset + Vector2(_drift_vel.x * p, arc_y) + shake_vec

	var alpha: float = 1.0
	if p > 0.58:
		alpha = 1.0 - _ease_in_quad((p - 0.58) / 0.42)

	var base_col: Color = COLOR_NORMAL
	var base_out: Color = COLOR_NORMAL_OUTLINE
	match _style:
		"player_hit":
			base_col = COLOR_PLAYER_HIT
			base_out = COLOR_PLAYER_OUTLINE
		"armored":
			base_col = COLOR_ARMORED
			base_out = COLOR_ARMORED_OUTLINE
		"blocked":
			base_col = COLOR_BLOCKED
			base_out = COLOR_BLOCKED_OUTLINE
		"heal":
			base_col = COLOR_HEAL
			base_out = COLOR_HEAL_OUTLINE

	base_col.a = alpha
	base_out.a *= alpha

	if _main_label != null:
		_main_label.offset = cur_offset
		_main_label.scale = Vector3.ONE * (_base_scale * sc)
		_main_label.modulate = base_col
		_main_label.outline_modulate = base_out

	if _tag_label != null:
		var main_px: float = _main_label.pixel_size if _main_label != null else 0.00125
		var tag_ratio: float = main_px / maxf(0.0001, _tag_label.pixel_size)
		_tag_label.offset = cur_offset * tag_ratio + Vector2(0.0, 32.0 * _base_scale)
		_tag_label.scale = Vector3.ONE * _base_scale
		var t_col: Color = base_col
		var t_out: Color = base_out
		_tag_label.modulate = t_col
		_tag_label.outline_modulate = t_out


static func _ease_out_quad(x: float) -> float:
	return 1.0 - (1.0 - x) * (1.0 - x)


static func _ease_in_quad(x: float) -> float:
	return x * x


static func _ease_out_cubic(x: float) -> float:
	var inv: float = 1.0 - x
	return 1.0 - inv * inv * inv


static func _ease_out_back(x: float) -> float:
	var c1: float = 1.70158
	var c3: float = c1 + 1.0
	var xm: float = x - 1.0
	return 1.0 + c3 * xm * xm * xm + c1 * xm * xm
