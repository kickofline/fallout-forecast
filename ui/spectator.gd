class_name SpectatorView
extends Node3D
## Spectator helmet-cam link: while the local player is OUT, follow a teammate
## over the shoulder and display a minimal visor cam-link strip (icon + callsign
## + cycle key-cap).

const DISTANCE := 3.6
const HEIGHT := 2.3


class CamLinkStrip extends Control:
	var callsign := ""
	var suit_color := BroadcastUI.HELMET_CYAN
	var can_cycle := false
	var cycle_key := "LMB"

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		hide()

	func _draw() -> void:
		if callsign.is_empty():
			return
		var font := BroadcastUI.FONT
		var fsize := roundi(22.0 * Settings.hud_scale)
		var cap_size := roundi(14.0 * Settings.hud_scale)
		var name_w := font.get_string_size(callsign, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		var cycle_w := (font.get_string_size(cycle_key, HORIZONTAL_ALIGNMENT_LEFT, -1, cap_size).x + 26.0) if can_cycle else 0.0
		var total_w := 26.0 + name_w + (16.0 + cycle_w if can_cycle else 0.0)
		var cx := size.x * 0.5
		var x := cx - total_w * 0.5
		var cy := size.y * 0.5
		var line_w := maxf(total_w + 28.0, 140.0)
		draw_line(Vector2(cx - line_w * 0.5, 2.0), Vector2(cx + line_w * 0.5, 2.0), Color(suit_color, 0.5), 1.0)
		draw_line(Vector2(cx - line_w * 0.5, size.y - 2.0), Vector2(cx + line_w * 0.5, size.y - 2.0), Color(suit_color, 0.5), 1.0)
		GameIcon.helmet_draw_glyph(self, Vector2(x + 10.0, cy), "cam", BroadcastUI.HELMET_AMBER, 16.0)
		x += 26.0
		BroadcastUI.helmet_draw_text(self, Vector2(x, cy + float(fsize) * 0.32), callsign, fsize, suit_color, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.25)
		if can_cycle:
			x += name_w + 14.0
			var kw := BroadcastUI.helmet_draw_key_cap(self, Vector2(x, cy - float(cap_size) * 0.5 - 1.5), cycle_key, cap_size, BroadcastUI.HELMET_CYAN)
			GameIcon.helmet_draw_glyph(self, Vector2(x + kw + 10.0, cy), "ready", BroadcastUI.HELMET_CYAN, 11.0)


var _camera: Camera3D
var _strip: CamLinkStrip
var _layer: CanvasLayer
var _index := 0
var _active := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		set_process(false)
		return
	_camera = Camera3D.new()
	_strip = CamLinkStrip.new()
	_layer = CanvasLayer.new()
	_camera.fov = 70.0
	_camera.cull_mask = 0xFFFFF
	add_child(_camera)
	_layer.layer = 7
	add_child(_layer)
	_strip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_strip.offset_left = -200.0
	_strip.offset_right = 200.0
	_strip.offset_top = -178.0
	_strip.offset_bottom = -144.0
	_layer.add_child(_strip)


static func targets(tree: SceneTree, me: Node) -> Array[Node]:
	return tree.get_nodes_in_group("players").filter(func(p: Node):
		return p != me and p is Node3D and str(p.get("state")) in ["ok", "downed"])


static func has_target(tree: SceneTree, me: Node) -> bool:
	return not targets(tree, me).is_empty()


func _unhandled_input(event: InputEvent) -> void:
	if not _active or not FrontEndTheme.touch_glyphs():
		return
	if event is InputEventScreenTouch and event.pressed:
		var me := get_tree().get_first_node_in_group("local_player")
		if targets(get_tree(), me).size() > 1:
			_index += 1
			Sound.play("ui_click")
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	var me := get_tree().get_first_node_in_group("local_player")
	var spectating := me != null and str(me.get("state")) == "out"
	var available: Array[Node] = []
	if spectating:
		available = targets(get_tree(), me)
	if not spectating or available.is_empty():
		if _active:
			_active = false
			_strip.visible = false
			var own := me.get_node_or_null("Head/Camera3D") as Camera3D if me else null
			if own:
				own.current = true
		return
	if available.size() > 1 and (Input.is_action_just_pressed("fire") or Input.is_action_just_pressed("weapon_next")):
		_index += 1
		Sound.play("ui_click")
	_index = posmod(_index, available.size())
	var target := available[_index] as Node3D
	if not _active:
		_active = true
		_camera.current = true
		_camera.global_position = target.global_position + Vector3.UP * HEIGHT
	var behind := target.global_basis.z
	behind.y = 0.0
	behind = behind.normalized() if behind.length_squared() > 0.01 else Vector3.BACK
	var want := target.global_position + behind * DISTANCE + Vector3.UP * HEIGHT
	var head := target.global_position + Vector3.UP * 1.6
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(head, want, 1))
	if not hit.is_empty():
		want = hit.position + (head - want).normalized() * 0.3
	_camera.global_position = _camera.global_position.lerp(want, 1.0 - exp(-8.0 * delta))
	_camera.look_at(head, Vector3.UP)
	var callsign := str(target.get("display_name")) if target.get("display_name") != null else "ALLY"
	var suit: Variant = target.get("suit_color")
	_strip.callsign = callsign.to_upper()
	_strip.suit_color = suit if suit is Color else BroadcastUI.HELMET_CYAN
	_strip.can_cycle = available.size() > 1
	_strip.cycle_key = "TAP" if FrontEndTheme.touch_glyphs() else BroadcastUI.input_hint("fire")
	_strip.visible = true
	_strip.queue_redraw()
