class_name RunTheme
extends RefCounted
## Shared 1987 civil-defense helmet-visor and physical instrument kit for in-run menus.

const FONT := BroadcastUI.FONT
const AMBER := BroadcastUI.FRONT_AMBER
const AMBER_DIM := BroadcastUI.FRONT_AMBER_DIM
const CYAN := BroadcastUI.FRONT_CYAN
const ACID := BroadcastUI.FRONT_ACID
const DANGER := BroadcastUI.FRONT_DANGER
const PAPER := BroadcastUI.FRONT_PAPER
const MUTED := BroadcastUI.FRONT_MUTED
const GLASS := Color(0.028, 0.046, 0.060, 0.78)
const GLASS_DEEP := BroadcastUI.FRONT_GLASS_DEEP
const GLASS_ACTIVE := Color(0.055, 0.088, 0.105, 0.86)
const VISOR_SCRIM := Color(0.012, 0.022, 0.032, 0.54)
const BAKELITE := Color(0.085, 0.095, 0.105, 0.96)
const BAKELITE_DARK := Color(0.048, 0.055, 0.062, 0.98)
const METAL := Color(0.18, 0.21, 0.23, 1.0)
const METAL_HI := Color(0.36, 0.42, 0.46, 1.0)
const INK := BroadcastUI.FRONT_INK
const PAD_HINTS: PackedStringArray = ["◀", "▲", "▶"]

const _KEY_CMDS: Dictionary[int, Vector2i] = {
	KEY_1: Vector2i(1, 0), KEY_2: Vector2i(1, 1), KEY_3: Vector2i(1, 2),
	KEY_KP_1: Vector2i(1, 0), KEY_KP_2: Vector2i(1, 1), KEY_KP_3: Vector2i(1, 2),
	KEY_A: Vector2i(2, -1), KEY_LEFT: Vector2i(2, -1), KEY_D: Vector2i(2, 1), KEY_RIGHT: Vector2i(2, 1),
	KEY_ENTER: Vector2i(3, 0), KEY_KP_ENTER: Vector2i(3, 0), KEY_SPACE: Vector2i(3, 0),
}
const _PAD_DIRECT: Dictionary[int, Vector2i] = {
	JOY_BUTTON_DPAD_LEFT: Vector2i(1, 0), JOY_BUTTON_DPAD_UP: Vector2i(1, 1),
	JOY_BUTTON_DPAD_RIGHT: Vector2i(1, 2), JOY_BUTTON_A: Vector2i(3, 0),
}
const _PAD_BROWSE: Dictionary[int, Vector2i] = {
	JOY_BUTTON_DPAD_LEFT: Vector2i(2, -1), JOY_BUTTON_DPAD_UP: Vector2i(4, 1),
	JOY_BUTTON_DPAD_RIGHT: Vector2i(2, 1), JOY_BUTTON_A: Vector2i(3, 0),
}

static func hud_scale() -> float:
	return clampf(Settings.hud_scale if Settings else 1.0, 1.0, 1.15)

static func is_server_only() -> bool:
	return Net.dedicated or DisplayServer.get_name() == "headless"

static func card_scale_for(view_w: float, cap := 1.04) -> float:
	return minf(hud_scale(), cap) if (view_w > 0.0 and view_w < 1060.0) else hud_scale()

static func kill_tween(t: Tween) -> void:
	if t != null and t.is_valid():
		t.kill()

static func restore_pointer(tree: SceneTree, skip_inventory := false) -> void:
	if is_server_only() or not MenuState.stack.is_empty() or tree.paused or GameManager.finished or GameManager.awaiting_tape_choice:
		return
	if skip_inventory and InventoryMenu.is_open():
		return
	if GameManager.run_active:
		TouchInput.capture_pointer()

static func decode_card_input(event: InputEvent, stick_state: PackedInt32Array, dpad_direct: bool) -> Vector2i:
	stick_state[1] = 0
	if event is InputEventJoypadMotion:
		return _decode_stick(event as InputEventJoypadMotion, stick_state)
	if not event.is_pressed() or event.is_echo() or event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
		return Vector2i.ZERO
	if event is InputEventKey:
		return _decode_key(event as InputEventKey, stick_state)
	if event is InputEventJoypadButton:
		var tbl: Dictionary[int, Vector2i] = _PAD_DIRECT if dpad_direct else _PAD_BROWSE
		var btn := (event as InputEventJoypadButton).button_index
		stick_state[1] = 1
		return tbl[btn] if tbl.has(btn) else (Vector2i(3, 0) if event.is_action_pressed("ui_accept") else Vector2i.ZERO)
	return Vector2i.ZERO

static func _decode_stick(jm: InputEventJoypadMotion, st: PackedInt32Array) -> Vector2i:
	if jm.axis != JOY_AXIS_LEFT_X:
		return Vector2i.ZERO
	var dir := 0 if absf(jm.axis_value) < 0.30 else (-1 if jm.axis_value < -0.55 else (1 if jm.axis_value > 0.55 else st[0]))
	if dir == st[0]:
		return Vector2i.ZERO
	st[0] = dir
	if dir == 0:
		return Vector2i.ZERO
	st[1] = 1
	return Vector2i(2, dir)

static func _decode_key(ek: InputEventKey, st: PackedInt32Array) -> Vector2i:
	if ek.keycode in [KEY_ESCAPE, KEY_F10] or ek.physical_keycode in [KEY_ESCAPE, KEY_F10]:
		return Vector2i.ZERO
	st[1] = -1
	if _KEY_CMDS.has(ek.physical_keycode):
		return _KEY_CMDS[ek.physical_keycode]
	if _KEY_CMDS.has(ek.keycode):
		return _KEY_CMDS[ek.keycode]
	return Vector2i(3, 0) if ek.is_action_pressed("ui_accept") else Vector2i.ZERO

static func draw_visor_glass(canvas: CanvasItem, rect: Rect2, accent: Color,
		highlighted := false, bg_override := Color.TRANSPARENT, corner_len := 12.0) -> void:
	if rect.size.x < 4.0 or rect.size.y < 4.0:
		return
	canvas.draw_rect(rect, bg_override if bg_override.a > 0.0 else (GLASS_ACTIVE if highlighted else GLASS))
	canvas.draw_rect(Rect2(rect.position + Vector2(1, 1), Vector2(rect.size.x - 2.0, minf(22.0, rect.size.y * 0.22))), Color(accent, 0.075 if highlighted else 0.03))
	for sy: int in range(int(rect.position.y) + 3, int(rect.end.y) - 2, 4):
		canvas.draw_line(Vector2(rect.position.x + 2.0, float(sy)), Vector2(rect.end.x - 2.0, float(sy)), Color(0, 0, 0, 0.13), 1.0)
	canvas.draw_rect(Rect2(rect.position + Vector2(0.5, 0.5), rect.size - Vector2.ONE), Color(accent, 0.72 if highlighted else 0.28), false, 1.0)
	BroadcastUI.helmet_draw_brackets(canvas, rect, accent if highlighted else Color(accent, 0.78), minf(corner_len, minf(rect.size.x, rect.size.y) * 0.28), 2.0 if highlighted else 1.5)

static func draw_instrument_chassis(canvas: CanvasItem, rect: Rect2, accent: Color, screws := true) -> void:
	if rect.size.x < 8.0 or rect.size.y < 8.0:
		return
	canvas.draw_rect(Rect2(rect.position + Vector2(4, 5), rect.size), Color(0, 0, 0, 0.42))
	canvas.draw_rect(rect, BAKELITE)
	for sy: int in range(int(rect.position.y) + 4, int(rect.end.y) - 3, 3):
		canvas.draw_line(Vector2(rect.position.x + 3.0, float(sy)), Vector2(rect.end.x - 3.0, float(sy)), Color(1, 1, 1, 0.018), 1.0)
	canvas.draw_line(rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1), METAL_HI, 1.5)
	canvas.draw_line(Vector2(rect.position.x + 1, rect.end.y - 1), rect.end - Vector2(1, 1), Color(0, 0, 0, 0.65), 2.0)
	canvas.draw_rect(Rect2(rect.position + Vector2(0.5, 0.5), rect.size - Vector2.ONE), METAL, false, 1.5)
	var inner := rect.grow(-6.0)
	canvas.draw_rect(inner, GLASS_DEEP)
	canvas.draw_rect(inner, Color(accent, 0.42), false, 1.0)
	canvas.draw_rect(Rect2(inner.position, Vector2(inner.size.x, 2.0)), Color(accent, 0.85))
	if screws:
		for pt: Vector2 in [rect.position + Vector2(12, 12), Vector2(rect.end.x - 12, rect.position.y + 12), Vector2(rect.position.x + 12, rect.end.y - 12), rect.end - Vector2(12, 12)]:
			draw_screw(canvas, pt, 3.5)

static func draw_screw(canvas: CanvasItem, center: Vector2, radius := 3.5) -> void:
	BroadcastUI.helmet_draw_screw(canvas, center, radius, METAL, 0.6)

static func draw_led(canvas: CanvasItem, center: Vector2, radius: float, color: Color, lit := true) -> void:
	canvas.draw_circle(center, radius + 1.8, Color(0.02, 0.03, 0.04, 0.9))
	canvas.draw_arc(center, radius + 1.4, 0.0, TAU, 14, METAL, 1.2)
	if lit:
		canvas.draw_circle(center, radius + 3.0, Color(color, 0.22))
		canvas.draw_circle(center, radius, color)
		canvas.draw_circle(center - Vector2(radius * 0.28, radius * 0.28), radius * 0.36, color.lightened(0.65))
	else:
		canvas.draw_circle(center, radius, color.darkened(0.75))

static func draw_segmented_bar(canvas: CanvasItem, rect: Rect2, ratio: float, color: Color, segments := 12, gap := 2.0) -> void:
	if rect.size.x < 6.0 or rect.size.y < 2.0 or segments <= 0:
		return
	var r := clampf(ratio, 0.0, 1.0)
	canvas.draw_rect(rect, Color(0.015, 0.025, 0.035, 0.78))
	var inner := rect.grow(-1.0)
	var sw := (inner.size.x - gap * float(segments - 1)) / float(segments)
	if sw < 1.5:
		canvas.draw_rect(Rect2(inner.position, Vector2(inner.size.x * r, inner.size.y)), color)
		return
	var exact := r * float(segments)
	var full := int(floor(exact))
	var partial := exact - float(full)
	for i: int in segments:
		var sr := Rect2(inner.position.x + float(i) * (sw + gap), inner.position.y, sw, inner.size.y)
		if i < full:
			canvas.draw_rect(sr, color)
			canvas.draw_line(sr.position, Vector2(sr.end.x, sr.position.y), color.lightened(0.35), 1.0)
		elif i == full and partial > 0.12:
			canvas.draw_rect(sr, Color(color, 0.16))
			canvas.draw_rect(Rect2(sr.position, Vector2(sr.size.x * partial, sr.size.y)), color)
		else:
			canvas.draw_rect(sr, Color(color, 0.13))

static func draw_hazard_stripe(canvas: CanvasItem, rect: Rect2, color_a: Color, color_b := Color(0.03, 0.04, 0.05, 0.85), period := 12.0) -> void:
	if rect.size.x < 4.0 or rect.size.y < 2.0:
		return
	canvas.draw_rect(rect, color_b)
	var h := rect.size.y
	var x := rect.position.x - h
	while x < rect.end.x + h:
		var x0 := clampf(x, rect.position.x, rect.end.x)
		var x1 := clampf(x + period * 0.45, rect.position.x, rect.end.x)
		var bx0 := clampf(x + h * 0.65, rect.position.x, rect.end.x)
		var bx1 := clampf(x + h * 0.65 + period * 0.45, rect.position.x, rect.end.x)
		if x1 > x0 or bx1 > bx0:
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(x0, rect.position.y), Vector2(x1, rect.position.y), Vector2(bx1, rect.end.y), Vector2(bx0, rect.end.y)]), color_a)
		x += period

static func draw_keycap(canvas: CanvasItem, at: Vector2, glyph: String, accent := AMBER, font_size := 16, active := false) -> float:
	var w := maxf(FONT.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 12.0, float(font_size) + 6.0)
	var h := float(font_size) + 6.0
	var rect := Rect2(at, Vector2(w, h))
	canvas.draw_rect(Rect2(at + Vector2(0, 2.0), Vector2(w, h)), Color(0, 0, 0, 0.65))
	canvas.draw_rect(rect, accent if active else Color(0.08, 0.11, 0.14, 0.94))
	canvas.draw_line(rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1), Color(1, 1, 1, 0.25 if active else 0.12), 1.0)
	canvas.draw_rect(Rect2(rect.position + Vector2(0.5, 0.5), rect.size - Vector2.ONE), accent if active else Color(accent, 0.72), false, 1.2)
	canvas.draw_string(FONT, at + Vector2(0.0, float(font_size) + 1.0), glyph, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, INK if active else accent)
	return w

## Shared horizontal keycap + label strip (align_mode: 0=left, 1=right, 2=center).
static func draw_glyph_strip(canvas: Control, glyphs: PackedStringArray, labels: PackedStringArray,
		colors: PackedColorArray, font_size: int, align_mode: int) -> void:
	if glyphs.is_empty():
		return
	var total_w := 18.0 * float(maxi(0, glyphs.size() - 1))
	for i: int in glyphs.size():
		total_w += maxf(FONT.get_string_size(glyphs[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 12.0, float(font_size) + 6.0)
		if not labels[i].is_empty():
			total_w += 6.0 + FONT.get_string_size(labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var x := 0.0 if align_mode == 0 else ((canvas.size.x - total_w) if align_mode == 1 else (canvas.size.x - total_w) * 0.5)
	var y := (canvas.size.y - (float(font_size) + 6.0)) * 0.5
	for i: int in glyphs.size():
		var col := colors[i] if i < colors.size() else BroadcastUI.FRONT_AMBER_BRIGHT
		x += draw_keycap(canvas, Vector2(x, y), glyphs[i], col, font_size, false)
		if not labels[i].is_empty():
			x += 6.0
			canvas.draw_string(FONT, Vector2(x, y + float(font_size) + 1.0), labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, MUTED)
			x += FONT.get_string_size(labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		x += 18.0

static func draw_odometer(canvas: CanvasItem, rect: Rect2, text: String, color := AMBER, font_size := 34) -> void:
	if rect.size.x < 10.0 or rect.size.y < 10.0 or text.is_empty():
		return
	canvas.draw_rect(rect, BAKELITE_DARK)
	canvas.draw_rect(Rect2(rect.position + Vector2(0.5, 0.5), rect.size - Vector2.ONE), METAL, false, 1.5)
	var inner := rect.grow(-3.0)
	var cw := inner.size.x / float(text.length())
	for i: int in text.length():
		var ch := text.substr(i, 1)
		var cr := Rect2(inner.position.x + float(i) * cw + 1.0, inner.position.y, maxf(cw - 2.0, 4.0), inner.size.y)
		if ch == ":" or ch == "/":
			canvas.draw_string(FONT, Vector2(cr.position.x, cr.position.y + cr.size.y * 0.74), ch, HORIZONTAL_ALIGNMENT_CENTER, cr.size.x, font_size, Color(color, 0.65))
			continue
		canvas.draw_rect(cr, Color(0.02, 0.03, 0.04, 0.98))
		canvas.draw_rect(Rect2(cr.position, Vector2(cr.size.x, cr.size.y * 0.18)), Color(0, 0, 0, 0.45))
		canvas.draw_rect(Rect2(Vector2(cr.position.x, cr.end.y - cr.size.y * 0.18), Vector2(cr.size.x, cr.size.y * 0.18)), Color(0, 0, 0, 0.45))
		canvas.draw_line(Vector2(cr.position.x, cr.get_center().y), Vector2(cr.end.x, cr.get_center().y), Color(0, 0, 0, 0.55), 1.0)
		canvas.draw_rect(cr, Color(METAL, 0.55), false, 1.0)
		canvas.draw_string(FONT, Vector2(cr.position.x, cr.position.y + cr.size.y * 0.76), ch, HORIZONTAL_ALIGNMENT_CENTER, cr.size.x, font_size, color)

static func draw_cassette_reel(canvas: CanvasItem, center: Vector2, radius: float, angle: float, accent := AMBER, tape_fill := 0.72) -> void:
	canvas.draw_circle(center, radius + 3.0, Color(0.015, 0.02, 0.028, 0.96))
	var pack_r := lerpf(radius * 0.48, radius * 0.96, clampf(tape_fill, 0.1, 1.0))
	canvas.draw_circle(center, pack_r, Color(0.06, 0.055, 0.05, 1.0))
	canvas.draw_arc(center, pack_r, 0.0, TAU, 28, Color(0.16, 0.14, 0.12, 0.8), 1.2)
	var hub_r := radius * 0.46
	canvas.draw_circle(center, hub_r, PAPER.darkened(0.12))
	canvas.draw_circle(center, hub_r * 0.55, BAKELITE_DARK)
	for i: int in 6:
		var d := Vector2.from_angle(angle + float(i) * TAU / 6.0)
		canvas.draw_line(center + d * (hub_r * 0.45), center + d * (hub_r * 0.94), BAKELITE_DARK, 2.2)
	canvas.draw_circle(center + Vector2.from_angle(angle) * (hub_r * 0.74), maxf(1.8, radius * 0.07), accent)
	canvas.draw_arc(center, radius + 2.5, 0.0, TAU, 28, Color(accent, 0.45), 1.2)

static func draw_visor_rails(canvas: CanvasItem, rect: Rect2, accent := AMBER, margin_x := 28.0, top_y := 18.0, bottom_y := 18.0) -> void:
	var w := rect.size.x
	if w < 120.0 or rect.size.y < 120.0:
		return
	var mid := rect.get_center().x
	for r: Vector3 in [Vector3(rect.position.y + top_y, 160.0, 10.0), Vector3(rect.end.y - bottom_y, 140.0, -10.0)]:
		canvas.draw_line(Vector2(margin_x, r.x), Vector2(mid - r.y, r.x), Color(accent, 0.24), 1.0)
		canvas.draw_line(Vector2(mid + r.y, r.x), Vector2(w - margin_x, r.x), Color(accent, 0.24), 1.0)
		for x: float in [margin_x, w - margin_x]:
			canvas.draw_line(Vector2(x, r.x), Vector2(x, r.x + r.z), Color(accent, 0.45), 1.5)

static func style_key_button(button: Button, accent := AMBER, primary := false, quiet := false) -> void:
	var py := 6 if quiet else 9
	var px := 12 if quiet else 16
	var lw := 5 if primary else (2 if quiet else 4)
	var bg_n := Color(accent * 0.22, 0.92) if primary else (Color(0.06, 0.08, 0.10, 0.78) if quiet else Color(0.08, 0.10, 0.12, 0.94))
	BroadcastUI.apply_btn_boxes(button, [
		BroadcastUI.box(bg_n, accent if primary else Color(accent, 0.38 if quiet else 0.52), lw, px, py, 1, 2),
		BroadcastUI.box(Color(accent * (0.34 if primary else 0.20), 0.96), accent, lw + 1, px, py, 1, 2),
		BroadcastUI.box(Color(accent * 0.14, 0.98), accent.lightened(0.2), lw, px, py + 1, 1, 2),
		BroadcastUI.box(Color(0.04, 0.05, 0.06, 0.72), Color(MUTED, 0.22), lw, px, py, 1, 2),
		BroadcastUI.box(Color.TRANSPARENT, accent, 2, 0, 0, 2),
	], 20 if quiet else 24)
	button.add_theme_font_override("font", FONT)
	button.add_theme_color_override("font_color", accent.lightened(0.35) if primary else PAPER)
	button.add_theme_color_override("font_focus_color", accent.lightened(0.2))
	button.add_theme_color_override("font_hover_color", accent.lightened(0.25))
	button.add_theme_color_override("font_pressed_color", PAPER)
	button.add_theme_color_override("font_disabled_color", Color(MUTED, 0.45))

class VisorBackdrop extends Control:
	var accent := RunTheme.AMBER
	var margin_x := 34.0
	var margin_y := 26.0

	func _init(col := RunTheme.AMBER, mx := 34.0, my := 26.0) -> void:
		accent = col
		margin_x = mx
		margin_y = my
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), RunTheme.VISOR_SCRIM)
		RunTheme.draw_visor_rails(self, Rect2(Vector2.ZERO, size), accent, margin_x, margin_y, margin_y)

class SegmentedBar extends Control:
	var value := 0.0:
		set(v):
			if not is_equal_approx(value, v):
				value = v
				queue_redraw()
	var max_value := 1.0:
		set(v):
			if not is_equal_approx(max_value, v):
				max_value = maxf(v, 0.001)
				queue_redraw()
	var color := RunTheme.AMBER:
		set(v):
			if color != v:
				color = v
				queue_redraw()
	var segments := 12:
		set(v):
			if segments != v:
				segments = maxi(1, v)
				queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		RunTheme.draw_segmented_bar(self, Rect2(Vector2.ZERO, size), value / maxf(max_value, 0.001), color, segments)

class KeyGlyphBar extends Control:
	var items: Array = []:
		set(v):
			items = v
			queue_redraw()
	var font_size := 16

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(0, 26)

	func _draw() -> void:
		var glyphs: PackedStringArray = []
		var labels: PackedStringArray = []
		var cols: PackedColorArray = []
		for entry: Variant in items:
			glyphs.append(str(entry[0]))
			labels.append(str(entry[1]))
			cols.append(entry[2] if (entry as Array).size() > 2 else RunTheme.AMBER)
		RunTheme.draw_glyph_strip(self, glyphs, labels, cols, font_size, 2)
