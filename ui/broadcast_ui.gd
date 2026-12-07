class_name BroadcastUI
extends RefCounted

const FONT := preload("res://assets/fonts/VT323-Regular.ttf")

# Unified 1987 civil-defense CRT / helmet-visor palette (single color source).
const INK := Color("#0c1422")
const PAPER := Color("#e8e9d5")
const CYAN := Color("#66dfda")
const PINK := Color("#ff5689")
const AMBER := Color("#ffbf68")
const ACID := Color("#b8e56d")
const MUTED := Color("#aabac7")
const PANEL := Color("#14232d")
const OVERLAY := Color(0.025, 0.045, 0.075, 0.94)
const T_META := 16
const T_BODY := 22
const T_NUM := 34
const HELMET_GLASS := Color(0.025, 0.055, 0.068, 0.34)
const HELMET_RIM := Color("#070b0f")
const HELMET_BEZEL := Color("#1c2b33")
const HELMET_AMBER := Color("#ffb347")
const HELMET_AMBER_DIM := Color("#8a5c22")
const HELMET_CYAN := Color("#5ce1e6")
const HELMET_CYAN_DIM := Color("#235e66")
const HELMET_ACID := Color("#9cf048")
const HELMET_RED := Color("#ff424e")
const HELMET_PAPER := Color("#f2e8cf")
const FRONT_AMBER := HELMET_AMBER
const FRONT_AMBER_BRIGHT := Color("#ffd98e")
const FRONT_AMBER_DIM := Color("#8a5d22")
const FRONT_CYAN := HELMET_CYAN
const FRONT_ACID := Color("#9be04a")
const FRONT_DANGER := Color("#ff4757")
const FRONT_PAPER := Color("#eae2cc")
const FRONT_MUTED := Color("#899aa6")
const FRONT_GLASS := Color(0.032, 0.048, 0.064, 0.84)
const FRONT_GLASS_DEEP := Color(0.018, 0.028, 0.040, 0.92)
const FRONT_BAKELITE := Color("#16191f")
const FRONT_STEEL := Color("#262d36")
const FRONT_INK := Color("#070b10")

const _RF_PROP := &"reduced_flash"
const _BTN_STATES: PackedStringArray = ["normal", "hover", "pressed", "disabled", "focus"]
const _PAD_HINTS: Dictionary[String, String] = {
	"interact": "Y", "use_item": "LB", "ready_up": "BACK", "drop_item": "R3", "fire": "RT",
	"reload": "X", "ping": "D-PAD", "pause": "START", "cancel": "B", "vote_1": "LEFT",
	"vote_2": "RIGHT", "throw_grenade": "D-L", "throw_dome": "D-R", "inventory": "HOLD START",
}
const _KB_HINTS: Dictionary[String, String] = {
	"interact": "E", "use_item": "T", "ready_up": "H", "drop_item": "G", "fire": "LMB",
	"reload": "R", "ping": "Z", "pause": "ESC", "cancel": "ESC", "vote_1": "1",
	"vote_2": "2", "throw_grenade": "Q", "throw_dome": "F", "inventory": "TAB / I",
}
const _FRONT_PAD: Dictionary[String, String] = {"confirm": "A", "cancel": "B", "nav": "D-PAD", "lr": "LB/RB", "tab": "X", "ready": "Y"}
const _FRONT_KB: Dictionary[String, String] = {"confirm": "ENTER", "cancel": "ESC", "nav": "↑↓", "lr": "←→", "tab": "TAB", "ready": "R"}
const _FRONT_WEB: Dictionary[String, String] = {"confirm": "ENTER", "cancel": "ESC", "nav": "UP/DN", "lr": "L/R", "tab": "TAB", "ready": "R"}

static func box(bg: Color, border: Color, left_w := 1, pad_x := 0, pad_y := 0, border_all := 1, bottom_w := -1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_all)
	s.border_width_left = left_w
	if bottom_w >= 0:
		s.border_width_bottom = bottom_w
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s

static func panel(color := INK, accent := CYAN) -> StyleBoxFlat:
	return box(color, accent, 3, 18, 18, 0)

static func front_bezel(bg := FRONT_GLASS, border := FRONT_AMBER_DIM, left_bar := 2, pad_x := 12, pad_y := 8) -> StyleBoxFlat:
	return box(bg, border, left_bar, pad_x, pad_y, 1)

static func apply_btn_boxes(btn: Button, boxes: Array[StyleBoxFlat], fs: int) -> void:
	for i: int in mini(boxes.size(), _BTN_STATES.size()):
		btn.add_theme_stylebox_override(_BTN_STATES[i], boxes[i])
	btn.add_theme_font_size_override("font_size", fs)

static func apply_edit_scroll(t: Theme, edits: Array[StyleBoxFlat], fs: int, ph: Color, caret: Color, sb: Color, grabs: Array[Color]) -> void:
	for i: int in 3:
		t.set_stylebox(["normal", "focus", "read_only"][i], "LineEdit", edits[i])
		t.set_stylebox(["grabber", "grabber_highlight", "grabber_pressed"][i], "VScrollBar", box(grabs[i], Color.TRANSPARENT, 0, 3, 0, 0))
	t.set_font_size("font_size", "LineEdit", fs)
	t.set_color("font_color", "LineEdit", PAPER)
	t.set_color("font_placeholder_color", "LineEdit", ph)
	t.set_color("caret_color", "LineEdit", caret)
	var track := box(sb, Color.TRANSPARENT, 0, 3, 0, 0)
	t.set_stylebox("scroll", "VScrollBar", track)
	t.set_stylebox("scroll_focus", "VScrollBar", track)

static func theme() -> Theme:
	var r := Theme.new()
	r.default_font = FONT
	r.default_font_size = 22
	r.set_color("font_color", "Label", PAPER)
	var focus := box(Color.TRANSPARENT, CYAN, 2, 0, 0, 2)
	for type: String in ["Button", "CheckButton"]:
		var c := type == "CheckButton"
		var lw := 3 if c else 2
		var px := 12 if c else 14
		var py := 5 if c else 7
		r.set_stylebox("normal", type, box(PANEL, CYAN if c else MUTED.darkened(0.2), lw, px, py))
		r.set_stylebox("hover", type, box(Color("#24424f"), CYAN, lw, px, py))
		r.set_stylebox("hover_pressed", type, box(Color("#24424f"), CYAN, lw, px, py))
		r.set_stylebox("pressed", type, box(Color("#1d3844"), CYAN, lw, px, py))
		r.set_stylebox("disabled", type, box(INK, MUTED.darkened(0.45), lw, px, py))
		r.set_stylebox("focus", type, focus)
		for k: String in ["font_color", "font_focus_color"]:
			r.set_color(k, type, PAPER)
		for k: String in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			r.set_color(k, type, CYAN)
		r.set_color("font_disabled_color", type, MUTED.darkened(0.25))
		r.set_font_size("font_size", type, 22 if c else 24)
	apply_edit_scroll(r, [box(Color("#0e1a26"), MUTED.darkened(0.15), 3, 10, 6), box(Color("#132331"), CYAN, 3, 10, 6, 2),
		box(INK, MUTED.darkened(0.4), 3, 10, 6)], 22, MUTED.darkened(0.15), CYAN, Color(PANEL, 0.6), [MUTED.darkened(0.35), CYAN, PAPER])
	r.set_font("normal_font", "RichTextLabel", FONT)
	r.set_font("bold_font", "RichTextLabel", FONT)
	r.set_font_size("normal_font_size", "RichTextLabel", 20)
	r.set_color("default_color", "RichTextLabel", PAPER)
	r.set_stylebox("focus", "HSlider", focus)
	r.set_stylebox("panel", "PanelContainer", panel())
	for i: int in 3:
		var col: Color = [PANEL, CYAN, PAPER][i]
		r.set_stylebox(["slider", "grabber_area", "grabber_area_highlight"][i], "HSlider", box(col, col, 3, 3, 3, 0))
	return r

static func hbox(parent: Control, sep := 6, align := BoxContainer.ALIGNMENT_BEGIN, ign := false) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	b.alignment = align
	if ign:
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent:
		parent.add_child(b)
	return b

static func vbox(parent: Control, sep := 6, align := BoxContainer.ALIGNMENT_BEGIN, ign := false) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	b.alignment = align
	if ign:
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent:
		parent.add_child(b)
	return b

static func lbl(parent: Control, txt: String, fs := 20, col := PAPER, outline := 0, align := HORIZONTAL_ALIGNMENT_LEFT, clip := false) -> Label:
	var l := Label.new()
	l.text = txt
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if clip:
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text(l, fs, col, outline)
	if parent:
		parent.add_child(l)
	return l

static func full_rect(c: Control, parent: Node = null, stop := false) -> Control:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP if stop else Control.MOUSE_FILTER_IGNORE
	if parent:
		parent.add_child(c)
	return c

static func text(label: Label, font_size: int, color := PAPER, outline := 0) -> void:
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", INK)
	label.add_theme_constant_override("outline_size", outline)

static func hud_text(label: Label, font_size: int, color := PAPER) -> void:
	text(label, font_size, color, 3)
	label.add_theme_color_override("font_outline_color", Color(INK, 0.9))

static func bar(control: ProgressBar, color: Color) -> void:
	control.add_theme_stylebox_override("background", box(Color("#142331"), Color("#314655"), 0, 0, 0, 0))
	control.add_theme_stylebox_override("fill", box(color, Color("#314655"), 0, 0, 0, 0))

static func animate_button(button: BaseButton, click_cue := "ui_click", duration := 0.10) -> void:
	button.resized.connect(func() -> void: button.pivot_offset = button.size * 0.5)
	var active: Array[Tween] = [null]
	var animate := func() -> void:
		if active[0] != null and active[0].is_valid():
			active[0].kill()
		var hi := not button.disabled and (button.is_hovered() or button.has_focus())
		var down := not button.disabled and button.is_pressed() and not button.toggle_mode
		var b := 0.90 if down else (1.08 if hi else 1.0)
		var sc := 1.0 if reduced_flash() else (0.985 if down else (1.015 if hi else 1.0))
		var tw := button.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
		active[0] = tw
		tw.tween_property(button, "modulate", Color(b, b, b), duration)
		tw.tween_property(button, "scale", Vector2.ONE * sc, duration)
	var hi_fn := func() -> void:
		if not button.disabled:
			Sound.ui_focus()
		animate.call()
	for s: Signal in [button.mouse_entered, button.focus_entered]:
		s.connect(hi_fn)
	for s: Signal in [button.mouse_exited, button.focus_exited, button.button_down, button.button_up]:
		s.connect(animate)
	button.pressed.connect(func() -> void: Sound.play(click_cue))

static func focus_sound(control: Control) -> void:
	control.focus_entered.connect(Sound.ui_focus)

static func button_role(button: Button, primary := false, quiet := false) -> void:
	var py := 5 if quiet else 7
	var px := 11 if quiet else 14
	var lw := 4 if primary else (2 if quiet else 3)
	apply_btn_boxes(button, [
		box(Color("#244d57") if primary else (Color(PANEL, 0.55) if quiet else PANEL), CYAN if primary else MUTED.darkened(0.35 if quiet else 0.2), lw, px, py),
		box(Color("#2f626e") if primary else Color("#24424f", 0.95 if quiet else 1.0), CYAN, lw, px, py),
		box(Color("#1c3e47") if primary else Color("#1d3844"), CYAN, lw, px, py),
		box(Color(INK, 0.65 if quiet else 1.0), MUTED.darkened(0.45), lw, px, py),
	], 20 if quiet else 24)

static func button_accent(button: Button, accent: Color, quiet := false) -> void:
	var py := 5 if quiet else 7
	var px := 11 if quiet else 14
	apply_btn_boxes(button, [box(accent.darkened(0.76), accent, 3, px, py), box(accent.darkened(0.66), accent, 3, px, py),
		box(accent.darkened(0.82), accent, 3, px, py), box(INK, MUTED.darkened(0.45), 3, px, py)], 20 if quiet else 24)
	button.add_theme_color_override("font_hover_color", accent)

static func input_hint(action: String) -> String:
	var tbl: Dictionary[String, String] = _PAD_HINTS if Settings.using_gamepad else _KB_HINTS
	return tbl[action] if tbl.has(action) else ("A" if Settings.using_gamepad else "ENTER")

static func front_input_glyph(action: String) -> String:
	var tbl: Dictionary[String, String] = _FRONT_PAD if Settings.using_gamepad else (_FRONT_WEB if OS.has_feature("web") else _FRONT_KB)
	return tbl[action] if tbl.has(action) else ("A" if Settings.using_gamepad else "ENTER")

static func reveal(control: Control) -> void:
	control.modulate.a = 0.0
	control.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(control, "modulate:a", 1.0, 0.2)

static func helmet_draw_text(canvas: CanvasItem, at: Vector2, text_str: String, font_size := T_BODY,
		color := HELMET_AMBER, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, glow := 0.28) -> void:
	if text_str.is_empty():
		return
	var a := color.a
	if not reduced_flash():
		var tick := floori(Time.get_ticks_msec() / 33.0)
		var sv := int(at.y * 0.37) * 7919
		var n := float((tick * 131 + sv) % 997) / 997.0
		a *= 0.86 + 0.14 * n
		if (tick + sv) % 173 == 0:
			at.x += 2.0 if n > 0.5 else -2.0
	if glow > 0.0:
		for o: Vector2 in [Vector2(1.5, 0), Vector2(-1.5, 0), Vector2(0, 1), Vector2(0, -1)]:
			canvas.draw_string(FONT, at + o, text_str, align, width, font_size, Color(color, a * glow))
	canvas.draw_string_outline(FONT, at, text_str, align, width, font_size, 2, Color(HELMET_RIM, 0.88 * a))
	canvas.draw_string(FONT, at + Vector2(-1, 0), text_str, align, width, font_size, Color(1.0, 0.25, 0.3, 0.32 * a))
	canvas.draw_string(FONT, at + Vector2(1, 0), text_str, align, width, font_size, Color(0.2, 0.9, 1.0, 0.26 * a))
	canvas.draw_string(FONT, at, text_str, align, width, font_size, Color(color, a))

static func helmet_draw_key_cap(canvas: CanvasItem, at: Vector2, glyph: String, font_size := T_META, color := HELMET_AMBER) -> float:
	var h := float(font_size) + 3.0
	var w := maxf(FONT.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 9.0, h)
	var e := at + Vector2(w, h)
	var pts := PackedVector2Array([Vector2(at.x + 3, at.y), Vector2(e.x - 3, at.y), Vector2(e.x, at.y + 3),
		Vector2(e.x, e.y - 3), Vector2(e.x - 3, e.y), Vector2(at.x + 3, e.y), Vector2(at.x, e.y - 3), Vector2(at.x, at.y + 3)])
	canvas.draw_colored_polygon(pts, Color(HELMET_RIM, 0.56 * color.a))
	var loop := pts.duplicate()
	loop.append(pts[0])
	canvas.draw_polyline(loop, Color(color, 0.9 * color.a), 1.0, true)
	canvas.draw_string(FONT, at + Vector2(0.0, float(font_size) - 1.0), glyph, HORIZONTAL_ALIGNMENT_CENTER, w, font_size, color)
	return w

static func helmet_draw_brackets(canvas: CanvasItem, rect: Rect2, color: Color, arm := 7.0, thickness := 1.0) -> void:
	var p := rect.position
	var e := rect.end
	for seg: PackedVector2Array in [
		PackedVector2Array([Vector2(p.x, p.y + arm), p, Vector2(p.x + arm, p.y)]),
		PackedVector2Array([Vector2(e.x - arm, p.y), Vector2(e.x, p.y), Vector2(e.x, p.y + arm)]),
		PackedVector2Array([Vector2(p.x, e.y - arm), Vector2(p.x, e.y), Vector2(p.x + arm, e.y)]),
		PackedVector2Array([Vector2(e.x - arm, e.y), e, Vector2(e.x, e.y - arm)]),
	]:
		canvas.draw_polyline(seg, color, thickness, true)

static func helmet_draw_screw(canvas: CanvasItem, center: Vector2, radius := 4.0, color := HELMET_BEZEL, angle := 0.55) -> void:
	canvas.draw_circle(center, radius + 1.0, Color(HELMET_RIM, 0.85))
	canvas.draw_circle(center, radius, color)
	canvas.draw_arc(center, radius, 0.0, TAU, 14, Color(color.lightened(0.28), 0.75), 1.0, true)
	var dir := Vector2.from_angle(angle) * (radius * 0.72)
	canvas.draw_line(center - dir, center + dir, Color(HELMET_RIM, 0.95), 1.4, true)

static func helmet_curve_y(x_norm: float, strength := 10.0) -> float:
	return strength * x_norm * x_norm

static func reduced_flash() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var settings := tree.root.get_node_or_null("Settings") if tree else null
	return settings != null and bool(settings.get(_RF_PROP))
