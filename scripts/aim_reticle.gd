extends Control
## Center-screen precision target reticle with closing-circle power indicator for Bow and Magic.

var _active: bool = false
var _mode: String = "bow"
var _charge: float = 0.0
var _pulse_time: float = 0.0
var _hit_marker_timer: float = 0.0
var _hit_marker_duration: float = 0.0
var _hit_marker_is_crit: bool = false
var _hit_marker_is_kill: bool = false


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var player := get_node_or_null("../../Player")
	if player != null:
		if player.has_signal("aim_state_changed"):
			player.aim_state_changed.connect(_on_aim_state_changed)
		if player.has_signal("hit_landed"):
			player.hit_landed.connect(_on_hit_landed)


func _process(delta: float) -> void:
	var needs_redraw := false
	if _active and _charge >= 0.98:
		_pulse_time += delta
		needs_redraw = true
	if _hit_marker_timer > 0.0:
		_hit_marker_timer = maxf(0.0, _hit_marker_timer - delta)
		needs_redraw = true
		if _hit_marker_timer <= 0.0 and not _active:
			visible = false
	if needs_redraw and visible:
		queue_redraw()


func _on_aim_state_changed(active: bool, mode: String, charge: float) -> void:
	var clamped_charge := clampf(charge, 0.0, 1.0)
	var changed := (_active != active) or (_mode != mode) or (absf(_charge - clamped_charge) > 0.005)
	_active = active
	_mode = mode
	_charge = clamped_charge
	if not _active or _charge < 0.98:
		_pulse_time = 0.0
	visible = _active or _hit_marker_timer > 0.0
	if changed and visible:
		queue_redraw()


func _on_hit_landed(is_headshot: bool, is_kill: bool, _attack_type: String) -> void:
	_hit_marker_is_crit = is_headshot
	_hit_marker_is_kill = is_kill
	_hit_marker_duration = (0.56 if is_kill else 0.42) if is_headshot else 0.16
	_hit_marker_timer = _hit_marker_duration
	visible = true
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	if _active:
		var lock_r := 12.0
		var close_r := lerpf(46.0, lock_r, _charge)
		var max_pulse := (0.5 + 0.5 * sin(_pulse_time * 9.0)) if _charge >= 0.98 else 0.0

		if _mode == "magic":
			var ring_col := Color(0.32, 0.78, 1.0, 0.50).lerp(Color(0.48, 0.95, 1.0, 0.92), minf(1.0, _charge * 1.15))
			if _charge >= 0.96:
				ring_col = ring_col.lerp(Color(0.90, 1.0, 1.0, 1.0), 0.5 + 0.5 * max_pulse)
			draw_arc(center, lock_r, 0.0, TAU, 36, Color(0.45, 0.90, 1.0, 0.28 + max_pulse * 0.35), 1.4, true)
			draw_arc(center, close_r, 0.0, TAU, 48, ring_col, lerpf(1.8, 3.2, _charge) + max_pulse * 0.8, true)
			for ang in [PI * 0.25, PI * 0.75, PI * 1.25, PI * 1.75]:
				var dir := Vector2(cos(ang), sin(ang))
				draw_line(center + dir * (close_r + 3.0), center + dir * (close_r + 8.5), ring_col, 1.8, true)
			draw_circle(center, 2.8, Color(0.84, 0.98, 1.0, 1.0))
		else:
			var ring_col := Color(0.92, 0.94, 0.90, 0.48).lerp(Color(1.0, 0.82, 0.25, 0.92), minf(1.0, _charge * 1.15))
			if _charge >= 0.96:
				ring_col = ring_col.lerp(Color(1.0, 0.95, 0.52, 1.0), 0.5 + 0.5 * max_pulse)
			draw_arc(center, lock_r, 0.0, TAU, 36, Color(1.0, 0.88, 0.42, 0.26 + max_pulse * 0.35), 1.4, true)
			draw_arc(center, close_r, 0.0, TAU, 48, ring_col, lerpf(1.7, 3.0, _charge) + max_pulse * 0.8, true)
			var spread := lerpf(16.0, 5.0, _charge)
			var tick_len := 6.5
			draw_line(center + Vector2(-spread - tick_len, 0.0), center + Vector2(-spread, 0.0), ring_col, 2.0, true)
			draw_line(center + Vector2(spread, 0.0), center + Vector2(spread + tick_len, 0.0), ring_col, 2.0, true)
			draw_line(center + Vector2(0.0, -spread - tick_len), center + Vector2(0.0, -spread), ring_col, 2.0, true)
			draw_line(center + Vector2(0.0, spread), center + Vector2(0.0, spread + tick_len), ring_col, 2.0, true)
			draw_circle(center, 2.4, ring_col)

	if _hit_marker_timer > 0.0 and _hit_marker_duration > 0.0:
		var t := clampf(_hit_marker_timer / _hit_marker_duration, 0.0, 1.0)
		var progress := 1.0 - t
		var alpha := minf(1.0, t * 2.2)
		if _hit_marker_is_crit:
			var crit_gold := Color(1.0, 0.86, 0.26, alpha)
			var crit_red := Color(1.0, 0.24, 0.14, alpha * 0.92)
			var inner_r := lerpf(6.0, 11.0, progress)
			var outer_r := inner_r + (13.0 if _hit_marker_is_kill else 10.0)
			var ring_r := lerpf(14.0, 34.0 if _hit_marker_is_kill else 28.0, progress)
			draw_arc(center, ring_r, 0.0, TAU, 36, Color(1.0, 0.42, 0.16, alpha * 0.72), 2.4 * t + 1.0, true)
			for ang in [PI * 0.25, PI * 0.75, PI * 1.25, PI * 1.75]:
				var dir := Vector2(cos(ang), sin(ang))
				draw_line(center + dir * inner_r, center + dir * outer_r, crit_red, 4.4, true)
				draw_line(center + dir * (inner_r + 0.5), center + dir * (outer_r - 0.5), crit_gold, 2.2, true)
		else:
			var hit_col := Color(0.96, 0.97, 0.95, alpha * 0.85)
			var inner_r := lerpf(5.0, 8.0, progress)
			var outer_r := inner_r + 6.5
			for ang in [PI * 0.25, PI * 0.75, PI * 1.25, PI * 1.75]:
				var dir := Vector2(cos(ang), sin(ang))
				draw_line(center + dir * inner_r, center + dir * outer_r, hit_col, 1.9, true)
