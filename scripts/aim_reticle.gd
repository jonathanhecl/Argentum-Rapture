extends Control
## Center-screen precision target reticle with closing-circle power indicator for Bow and Magic.

var _active: bool = false
var _mode: String = "bow"
var _charge: float = 0.0
var _pulse_time: float = 0.0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var player := get_node_or_null("../../Player")
	if player != null and player.has_signal("aim_state_changed"):
		player.aim_state_changed.connect(_on_aim_state_changed)


func _process(delta: float) -> void:
	if _active and _charge >= 0.98:
		_pulse_time += delta
		queue_redraw()


func _on_aim_state_changed(active: bool, mode: String, charge: float) -> void:
	var clamped_charge := clampf(charge, 0.0, 1.0)
	var changed := (_active != active) or (_mode != mode) or (absf(_charge - clamped_charge) > 0.005)
	_active = active
	_mode = mode
	_charge = clamped_charge
	if not _active or _charge < 0.98:
		_pulse_time = 0.0
	visible = active
	if changed and visible:
		queue_redraw()


func _draw() -> void:
	if not _active:
		return
	var center := size * 0.5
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
