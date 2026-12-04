extends Control
## Curved 1987 visor heading arc hugging the top brow of the helmet glass.
## North is -Z, east is +X. Positions are sampled separately from camera yaw.

const ARC := 90.0
const RANGE_METERS := 45.0
const SCAN_INTERVAL := 0.10
const WARNING_TIME := 2.5
const INFECTED := BroadcastUI.HELMET_RED
const OBJECTIVE := BroadcastUI.HELMET_AMBER
const CARDINALS := ["N", "E", "S", "W"]

enum Marker { INFECTED, ELITE, BOSS, TEAMMATE }

var _markers := PackedVector4Array()
var _objectives: Array[Node] = []
var _live := false
var _scan_left := 0.0
var _warning_left := 0.0
var _warning_at := Vector3.ZERO
var _camera_at := Vector3.ZERO
var _heading := 0.0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	offset_left = -190
	offset_right = 190
	offset_top = 12
	offset_bottom = 44
	pivot_offset.x = 190
	scale = Vector2.ONE * Settings.hud_scale
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		hide()
		set_process(false)
		return
	var spawner := get_tree().get_first_node_in_group("enemy_spawner")
	if spawner:
		spawner.group_incoming.connect(warn)
	_live = true


func warn(at: Vector3) -> void:
	_warning_at = at
	_warning_left = WARNING_TIME
	Sound.play("incoming_group", -12.0)


func _process(delta: float) -> void:
	_warning_left = maxf(0.0, _warning_left - delta)
	var player := get_tree().get_first_node_in_group("local_player") as Player
	var camera := get_viewport().get_camera_3d()
	visible = player != null and player.state in ["ok", "turned"] and camera != null
	if not visible:
		_scan_left = 0.0
		return
	_camera_at = camera.global_position
	var right := camera.global_basis.x
	_heading = fposmod(rad_to_deg(atan2(right.z, right.x)), 360.0)
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = SCAN_INTERVAL
		_scan(player)
	var busy := _warning_left > 0.0 or not _markers.is_empty()
	modulate.a = move_toward(modulate.a, 1.0 if busy else 0.72, delta * 3.0)
	queue_redraw()


func _scan(player: Player) -> void:
	_markers.clear()
	_objectives = get_tree().get_nodes_in_group("compass_marker")
	for node in get_tree().get_nodes_in_group("players"):
		var teammate := node as Player
		if teammate and teammate != player and teammate.state in ["ok", "downed"]:
			_add_marker(teammate.global_position, Marker.TEAMMATE)
	for node in get_tree().get_nodes_in_group("enemies"):
		var infected := node as EnemyBase
		if infected and infected.health > 0.0 and not infected.is_queued_for_deletion():
			var elite := infected.is_elite or infected.miniboss_wave > 0
			_add_marker(infected.global_position, Marker.ELITE if elite else Marker.INFECTED)
	for node in get_tree().get_nodes_in_group("boss"):
		var boss := node as Node3D
		if boss and not bool(boss.get("dead")):
			_add_marker(boss.global_position, Marker.BOSS)


func _add_marker(at: Vector3, kind: Marker) -> void:
	if _camera_at.distance_squared_to(at) <= RANGE_METERS * RANGE_METERS:
		_markers.append(Vector4(at.x, at.y, at.z, kind))


func _offset(at: Vector3) -> float:
	var displacement := at - _camera_at
	var world_bearing := rad_to_deg(atan2(displacement.x, -displacement.z))
	return wrapf(world_bearing - _heading, -180.0, 180.0)


func _tape_x(angle: float) -> float:
	return size.x * 0.5 + clampf(angle / ARC, -1.0, 1.0) * (size.x * 0.5 - 12.0)


func _arc_y(x: float, base_y := 20.0) -> float:
	var u := (x - size.x * 0.5) / maxf(size.x * 0.5, 1.0)
	return base_y + BroadcastUI.helmet_curve_y(u, 5.5)


func _draw() -> void:
	if not _live:
		return
	# Curved visor baseline arc.
	var base_pts := PackedVector2Array()
	for i in range(17):
		var tx := size.x * (float(i) / 16.0)
		base_pts.append(Vector2(tx, _arc_y(tx, 21.0)))
	draw_polyline(base_pts, Color(BroadcastUI.HELMET_CYAN, 0.28), 1.0, true)

	var first := floori((_heading - ARC) / 15.0)
	for i in range(first, first + 14):
		var bearing := i * 15
		var offset := float(bearing) - _heading
		if absf(offset) > ARC:
			continue
		var x := _tape_x(offset)
		var y_base := _arc_y(x, 21.0)
		var major := bearing % 45 == 0
		var degrees := posmod(bearing, 360)
		var fade := 1.0 - absf(offset) / ARC * 0.72
		var tick_col := BroadcastUI.HELMET_AMBER if degrees % 90 == 0 else BroadcastUI.HELMET_CYAN
		draw_line(Vector2(x, y_base - (6.0 if major else 3.0)), Vector2(x, y_base), Color(tick_col, 0.72 * fade), 1.0, true)
		if degrees % 90 == 0:
			var cx := clampf(x, 14.0, size.x - 14.0)
			_caption(CARDINALS[degrees / 90], Vector2(cx, y_base - 8.0), 17, Color(BroadcastUI.HELMET_AMBER, fade))

	if _warning_left > 0.0:
		_draw_warning()
	for marker in _markers:
		_draw_marker(marker)
	_draw_objectives()

	# Center visor heading caret + subtle notch.
	var center := size.x * 0.5
	var cy := _arc_y(center, 21.0)
	draw_colored_polygon(PackedVector2Array([
		Vector2(center - 4.0, cy + 7.0),
		Vector2(center, cy + 2.0),
		Vector2(center + 4.0, cy + 7.0),
	]), BroadcastUI.HELMET_CYAN)


func _caption(text: String, at: Vector2, font_size: int, color: Color) -> void:
	var font := BroadcastUI.FONT
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	BroadcastUI.helmet_draw_text(self, at - Vector2(width * 0.5, 0.0), text, font_size, color, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.22)


func _draw_marker(marker: Vector4) -> void:
	var at := Vector3(marker.x, marker.y, marker.z)
	var angle := _offset(at)
	var proximity := 1.0 - clampf(_camera_at.distance_to(at) / RANGE_METERS, 0.0, 1.0)
	var kind := int(marker.w)
	var color := INFECTED
	if kind == Marker.ELITE or kind == Marker.BOSS:
		color = BroadcastUI.HELMET_RED
	elif kind == Marker.TEAMMATE:
		color = BroadcastUI.HELMET_CYAN
	color.a = lerpf(0.55, 1.0, proximity)
	var x := _tape_x(angle)
	var point := Vector2(x, _arc_y(x, 23.0))
	if absf(angle) > ARC:
		_edge_marker(point, angle, color)
		return
	var radius := lerpf(2.3, 4.2, proximity)
	match kind:
		Marker.TEAMMATE: draw_circle(point, radius * 0.68, color, true, -1.0, true)
		Marker.INFECTED: draw_circle(point, radius, color, true, -1.0, true)
		Marker.ELITE: _diamond(point, radius + 1.5, color)
		Marker.BOSS:
			_diamond(point, radius + 3.8, BroadcastUI.HELMET_ACID)
			draw_circle(point, 1.8, BroadcastUI.HELMET_PAPER)


func _draw_objectives() -> void:
	var nearest: Node3D
	var best_angle := 10.0
	for node in _objectives:
		if not is_instance_valid(node) or not node is Node3D or node.is_queued_for_deletion():
			continue
		var objective := node as Node3D
		var angle := _offset(objective.global_position)
		var x := _tape_x(angle)
		var point := Vector2(x, _arc_y(x, 22.0))
		var color := _objective_color(objective)
		var pulse := bool(objective.get_meta("compass_pulse", false))
		if pulse:
			color.a *= _pulse_alpha()
		if absf(angle) > ARC:
			_edge_marker(point, angle, color)
			if pulse:
				_edge_marker(point + Vector2(-signf(angle) * 5.0, 0.0), angle, color)
		else:
			if pulse:
				_pulse_ring(point, color)
			_objective_icon(point, str(objective.get_meta("compass_icon", "")), color)
		# A training blip owns the distance readout while it is up.
		var rank := absf(angle) - (360.0 if pulse else 0.0)
		if rank <= best_angle:
			best_angle = rank
			nearest = objective
	if nearest:
		var distance := roundi(_camera_at.distance_to(nearest.global_position))
		var x := clampf(_tape_x(_offset(nearest.global_position)), 18.0, size.x - 18.0)
		_caption("%dm" % distance, Vector2(x, _arc_y(x, 38.0)), 15, _objective_color(nearest))


func _objective_color(node: Node3D) -> Color:
	var color: Variant = node.get_meta("compass_color", OBJECTIVE)
	return color if color is Color else OBJECTIVE


func _objective_icon(point: Vector2, icon: String, color: Color) -> void:
	match icon:
		"drop":
			GameIcon.helmet_draw_glyph(self, point, "drop", color, 12.0)
		"station":
			GameIcon.helmet_draw_glyph(self, point, "supply", color, 11.0)
		"shelter", "shower":
			GameIcon.helmet_draw_glyph(self, point, icon, color, 13.0)
		_:
			_diamond(point, 4.5, color)


## Training blips (game/onboarding.gd) breathe so they read as "go here now".
func _pulse_alpha() -> float:
	if Settings.reduced_flash:
		return 1.0
	return 0.62 + 0.38 * (0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU * 1.6))


func _pulse_ring(at: Vector2, color: Color) -> void:
	if Settings.reduced_flash:
		draw_arc(at, 9.0, 0.0, TAU, 20, Color(color, 0.55 * color.a), 1.2, true)
		return
	var t := fmod(Time.get_ticks_msec() / 1000.0 * 1.25, 1.0)
	draw_arc(at, lerpf(6.0, 16.0, t), 0.0, TAU, 24, Color(color, (1.0 - t) * 0.9), 1.5, true)


func _edge_marker(at: Vector2, angle: float, color: Color) -> void:
	var inward := -signf(angle)
	draw_polyline(PackedVector2Array([at + Vector2(inward * 4.0, -3.0), at,
		at + Vector2(inward * 4.0, 3.0)]), color, 1.5, true)


func _diamond(at: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([at + Vector2.UP * radius, at + Vector2.RIGHT * radius,
		at + Vector2.DOWN * radius, at + Vector2.LEFT * radius]), color)


func _draw_warning() -> void:
	var x := _tape_x(_offset(_warning_at))
	var y := _arc_y(x, 19.0)
	var pulse := 0.78 if Settings.reduced_flash else 0.56 + 0.34 * sin(_warning_left * TAU * 2.5)
	var color := Color(INFECTED, pulse * minf(1.0, _warning_left * 3.0))
	draw_colored_polygon(PackedVector2Array([
		Vector2(maxf(2.0, x - 10.0), y - 14.0),
		Vector2(minf(size.x - 2.0, x + 10.0), y - 14.0),
		Vector2(x, y - 2.0),
	]), color)
