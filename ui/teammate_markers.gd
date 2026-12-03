extends CanvasLayer
## Visor-projected teammate beacons and supply-drop trackers (visible through walls).
## On-screen: compact etched diamond/bracket + callsign (when close or centered) or
## distance + thin vital sliver. Off-screen: tactical edge chevron + glyph + meters.
## Supply drops: parachute glyph + meters (no verbose "INBOUND" / "SUPPLY" sentences).

const EDGE := 36.0
const FONT := preload("res://assets/fonts/VT323-Regular.ttf")

var _canvas: Control
var _clock := 0.0


func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		set_process(false)
		return
	layer = 5
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_markers)
	add_child(_canvas)


func _process(delta: float) -> void:
	_clock += delta
	_canvas.queue_redraw()


func _draw_markers() -> void:
	var camera := get_viewport().get_camera_3d()
	var me := get_tree().get_first_node_in_group("local_player") as Node3D
	if camera == null or not camera.is_inside_tree() or me == null or DisplayServer.get_name() == "headless":
		return
	var view := _canvas.get_viewport_rect().size
	if view.x <= EDGE * 2.0 or view.y <= EDGE * 2.0:
		return
	for node in get_tree().get_nodes_in_group("players"):
		var p := node as Node3D
		if p == null or p == me or not p.is_inside_tree():
			continue
		var state := str(p.get("state"))
		if state == "out":
			continue
		var color: Color = p.get("suit_color") if p.get("suit_color") != null else BroadcastUI.HELMET_CYAN
		var head := p.global_position + Vector3.UP * 2.15
		var dist := me.global_position.distance_to(p.global_position)
		var behind := camera.is_position_behind(head)
		var screen := Vector2.ZERO
		if behind:
			var local := camera.to_local(head)
			screen = view * 0.5 + Vector2(local.x, -local.y) * 20.0
		else:
			screen = camera.unproject_position(head)
			if not screen.is_finite():
				continue
		var on_screen := not behind and Rect2(Vector2.ZERO, view).grow(-EDGE).has_point(screen)
		var callsign := str(p.get("display_name")) if p.get("display_name") != null else "ALLY"
		var accent := color
		var glyph := ""
		if state == "downed":
			glyph = "revive"
			accent = BroadcastUI.HELMET_RED
			if not Settings.reduced_flash:
				accent = accent.lerp(BroadcastUI.HELMET_AMBER, 0.25 + 0.25 * sin(_clock * 8.0))
		elif state == "turned":
			glyph = "skull"
			accent = BroadcastUI.HELMET_ACID
		var near_center := on_screen and screen.distance_to(view * 0.5) < view.x * 0.12
		var label := callsign.to_upper() if (dist < 20.0 or near_center) and state == "ok" else ""
		if on_screen:
			_plate(screen, label, dist, accent, p, glyph)
		else:
			_edge_arrow(screen, behind, view, dist, accent, glyph)
	_draw_supply_drops(camera, me, view)


func _draw_supply_drops(camera: Camera3D, me: Node3D, view: Vector2) -> void:
	for node in get_tree().get_nodes_in_group("crates"):
		var drop := node as SupplyStation
		if drop == null or not drop.is_drop or drop.opened or not drop.is_inside_tree() or drop.is_queued_for_deletion():
			continue
		var airborne := drop.descent_left > 0.0
		var target := drop.global_position + Vector3.UP * (2.2 + minf(drop.descent_left * 2.5, 5.0))
		var dist := me.global_position.distance_to(drop.global_position)
		var behind := camera.is_position_behind(target)
		var screen := Vector2.ZERO
		if behind:
			var local := camera.to_local(target)
			screen = view * 0.5 + Vector2(local.x, -local.y) * 20.0
		else:
			screen = camera.unproject_position(target)
			if not screen.is_finite():
				continue
		var accent := BroadcastUI.HELMET_AMBER
		if not Settings.reduced_flash:
			var pulse := 0.22 + 0.22 * sin(_clock * (7.5 if airborne else 4.0))
			accent = accent.lerp(BroadcastUI.HELMET_PAPER, pulse)
		var on_screen := not behind and Rect2(Vector2.ZERO, view).grow(-EDGE).has_point(screen)
		if on_screen:
			_drop_plate(screen, dist, accent)
		else:
			_edge_arrow(screen, behind, view, dist, accent, "drop")


func _drop_plate(at: Vector2, dist: float, color: Color) -> void:
	# Etched diamond frame around parachute glyph + compact meters only.
	var c := at + Vector2(0.0, -24.0)
	var dia := PackedVector2Array([c + Vector2(0, -14), c + Vector2(14, 0), c + Vector2(0, 14), c + Vector2(-14, 0)])
	_canvas.draw_colored_polygon(dia, Color(BroadcastUI.HELMET_RIM, 0.52))
	dia.append(dia[0])
	_canvas.draw_polyline(dia, color, 1.2, true)
	GameIcon.helmet_draw_glyph(_canvas, c, "drop", color, 16.0)
	var tag := "%dm" % roundi(dist)
	BroadcastUI.helmet_draw_text(_canvas, at + Vector2(-30.0, 2.0), tag, 16, color, HORIZONTAL_ALIGNMENT_CENTER, 60.0, 0.22)
	var tip := at + Vector2(0.0, 14.0)
	_canvas.draw_polyline(PackedVector2Array([tip + Vector2(-5.0, -5.0), tip, tip + Vector2(5.0, -5.0)]), color, 1.6, true)


func _plate(at: Vector2, label: String, dist: float, color: Color, p: Node, glyph: String) -> void:
	var text := label if not label.is_empty() else "%dm" % roundi(dist)
	BroadcastUI.helmet_draw_text(_canvas, at + Vector2(-42.0, -7.0), text, 16, color, HORIZONTAL_ALIGNMENT_CENTER, 84.0, 0.22)
	if not glyph.is_empty():
		var gc := at + Vector2(0.0, -29.0)
		_canvas.draw_circle(gc, 11.0, Color(BroadcastUI.HELMET_RIM, 0.55))
		_canvas.draw_arc(gc, 11.0, 0.0, TAU, 20, Color(color, 0.8), 1.2, true)
		GameIcon.helmet_draw_glyph(_canvas, gc, glyph, color, 14.0)
	# Thin etched health sliver.
	var hp := float(p.get("health")) if p.get("health") != null else 100.0
	var max_hp := float(p.get("max_health")) if p.get("max_health") != null else 100.0
	var bar := Rect2(at + Vector2(-24.0, 0.0), Vector2(48.0, 3.0))
	_canvas.draw_rect(bar, Color(BroadcastUI.HELMET_RIM, 0.65))
	_canvas.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0), bar.size.y)), color)
	# Tactical down chevron.
	var tip := at + Vector2(0.0, 12.0)
	_canvas.draw_polyline(PackedVector2Array([tip + Vector2(-4.5, -5.0), tip, tip + Vector2(4.5, -5.0)]), color, 1.5, true)


func _edge_arrow(screen: Vector2, behind: bool, view: Vector2, dist: float, color: Color, glyph: String) -> void:
	var center := view * 0.5
	var dir := screen - center
	if behind:
		dir.y = absf(dir.y) + 16.0
	if dir.length_squared() < 1.0:
		dir = Vector2.DOWN
	dir = dir.normalized()
	var half := center - Vector2(EDGE, EDGE)
	var sc := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	var at := center + dir * sc
	var side := dir.orthogonal()
	var tip := at + dir * 11.0
	_canvas.draw_colored_polygon(PackedVector2Array([tip, at - dir * 5.0 + side * 8.0, at - dir * 5.0 - side * 8.0]), Color(BroadcastUI.HELMET_RIM, 0.72))
	_canvas.draw_colored_polygon(PackedVector2Array([tip - dir * 1.5, at - dir * 3.5 + side * 6.0, at - dir * 3.5 - side * 6.0]), color)
	if not glyph.is_empty():
		var gc := at - dir * 24.0 + Vector2(0.0, -14.0)
		_canvas.draw_circle(gc, 9.0, Color(BroadcastUI.HELMET_RIM, 0.55))
		GameIcon.helmet_draw_glyph(_canvas, gc, glyph, color, 13.0)
	var text := "%dm" % roundi(dist)
	var width := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var text_at := (at - dir * 24.0) + Vector2(-width * 0.5, 5.0)
	text_at.x = clampf(text_at.x, 8.0, view.x - width - 8.0)
	text_at.y = clampf(text_at.y, 18.0, view.y - 8.0)
	BroadcastUI.helmet_draw_text(_canvas, text_at, text, 15, color, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.2)
