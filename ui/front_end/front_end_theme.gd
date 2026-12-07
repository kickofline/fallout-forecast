class_name FrontEndTheme
extends RefCounted
## Shared 1987 Civil Defense / CRT Hardware visual language for the front end.

const FONT := BroadcastUI.FONT
const AMBER := BroadcastUI.FRONT_AMBER
const AMBER_BRIGHT := BroadcastUI.FRONT_AMBER_BRIGHT
const AMBER_DIM := BroadcastUI.FRONT_AMBER_DIM
const CYAN := BroadcastUI.FRONT_CYAN
const ACID := BroadcastUI.FRONT_ACID
const DANGER := BroadcastUI.FRONT_DANGER
const PAPER := BroadcastUI.FRONT_PAPER
const MUTED := BroadcastUI.FRONT_MUTED
const GLASS := BroadcastUI.FRONT_GLASS
const GLASS_DEEP := BroadcastUI.FRONT_GLASS_DEEP
const BAKELITE := BroadcastUI.FRONT_BAKELITE
const STEEL := BroadcastUI.FRONT_STEEL
const INK := BroadcastUI.FRONT_INK

static var _ROLES: Dictionary[String, PackedColorArray] = {
	"default": PackedColorArray([Color(0.055, 0.075, 0.095, 0.80), Color(0.12, 0.145, 0.16, 0.92), Color(0.08, 0.10, 0.12, 0.96), Color(MUTED, 0.36), AMBER, PAPER, AMBER_BRIGHT]),
	"primary": PackedColorArray([Color(0.18, 0.12, 0.04, 0.88), Color(0.28, 0.18, 0.05, 0.95), Color(0.14, 0.09, 0.03, 0.98), AMBER, AMBER_BRIGHT, AMBER_BRIGHT, Color.WHITE]),
	"ready": PackedColorArray([Color(0.08, 0.19, 0.07, 0.90), Color(0.13, 0.28, 0.10, 0.96), Color(0.06, 0.14, 0.05, 0.98), ACID, Color(0.71, 0.92, 0.45), Color(0.69, 0.91, 0.42), Color.WHITE]),
	"hazard": PackedColorArray([Color(0.19, 0.12, 0.03, 0.88), Color(0.28, 0.17, 0.04, 0.95), Color(0.14, 0.08, 0.02, 0.98), AMBER, AMBER_BRIGHT, AMBER_BRIGHT, Color.WHITE]),
	"system": PackedColorArray([Color(0.04, 0.13, 0.16, 0.86), Color(0.07, 0.20, 0.24, 0.94), Color(0.03, 0.10, 0.12, 0.96), CYAN, Color(0.50, 0.91, 0.93), Color(0.46, 0.90, 0.92), Color.WHITE]),
	"danger": PackedColorArray([Color(0.18, 0.05, 0.07, 0.86), Color(0.28, 0.08, 0.10, 0.95), Color(0.14, 0.04, 0.05, 0.98), Color(DANGER, 0.78), DANGER, Color(1.0, 0.71, 0.75), Color.WHITE]),
	"ghost": PackedColorArray([Color(0.03, 0.045, 0.06, 0.62), Color(0.09, 0.11, 0.13, 0.86), Color(0.05, 0.07, 0.09, 0.92), Color(MUTED, 0.28), AMBER, Color(PAPER, 0.9), AMBER_BRIGHT]),
	"channel": PackedColorArray([Color(0.04, 0.06, 0.08, 0.84), Color(0.11, 0.13, 0.15, 0.92), Color(0.07, 0.09, 0.11, 0.96), Color(CYAN, 0.35), AMBER, PAPER, AMBER_BRIGHT]),
}

static func make_theme() -> Theme:
	var t := BroadcastUI.theme()
	var focus := BroadcastUI.box(Color(AMBER, 0.08), AMBER_BRIGHT, 4, 0, 0, 2)
	for type: String in ["Button", "CheckButton"]:
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, PAPER)
		for k: String in ["font_focus_color", "font_hover_color", "font_hover_pressed_color"]:
			t.set_color(k, type, AMBER_BRIGHT)
		t.set_color("font_pressed_color", type, AMBER)
		t.set_color("font_disabled_color", type, MUTED.darkened(0.4))
	t.set_stylebox("focus", "HSlider", focus)
	BroadcastUI.apply_edit_scroll(t, [bezel(Color(0.025, 0.04, 0.055, 0.92), Color(CYAN, 0.42), 2, 10, 5),
		bezel(Color(0.04, 0.065, 0.085, 0.96), AMBER, 3, 10, 5), bezel(Color(0.02, 0.03, 0.04, 0.8), Color(MUTED, 0.25), 2, 10, 5)],
		21, Color(MUTED, 0.55), AMBER, Color(0.04, 0.06, 0.08, 0.7), [AMBER_DIM, AMBER, AMBER_BRIGHT])
	return t

static func bezel(bg := GLASS, border := Color(AMBER, 0.42), left_bar := 2, pad_x := 12, pad_y := 8) -> StyleBoxFlat:
	return BroadcastUI.front_bezel(bg, border, left_bar, pad_x, pad_y)

static func add_camera_feed(parent: Control, texture: Texture2D = null) -> TextureRect:
	var feed := TextureRect.new()
	feed.texture = texture
	feed.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	feed.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(feed)
	feed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return feed

static func style_switch(button: Button, role := "default", quiet := false) -> void:
	var c: PackedColorArray = _ROLES[role] if _ROLES.has(role) else _ROLES["default"]
	var py := 4 if quiet else 7
	var px := 10 if quiet else 14
	var lw := 4 if role in ["primary", "ready", "hazard"] else (2 if quiet else 3)
	BroadcastUI.apply_btn_boxes(button, [
		bezel(c[0], c[3], lw, px, py), bezel(c[1], c[4], lw + 1, px, py), bezel(c[2], c[4], lw + 1, px, py),
		bezel(Color(0.02, 0.03, 0.04, 0.55), Color(MUTED, 0.18), 2, px, py), BroadcastUI.box(Color(c[4], 0.09), c[4], lw + 1, 0, 0, 2),
	], 19 if quiet else 24)
	button.add_theme_color_override("font_color", c[5])
	for k: String in ["font_focus_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(k, c[6])

static func wire_switch(button: BaseButton, click_cue := "ui_click") -> void:
	BroadcastUI.animate_button(button, click_cue, 0.08)

static func make_switch(parent: Control, caption: String, action: Callable, role := "default",
		height := 44, quiet := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> Button:
	var b := Button.new()
	b.text = caption
	b.alignment = align
	b.custom_minimum_size.y = height
	style_switch(b, role, quiet)
	wire_switch(b, "ui_click")
	b.pressed.connect(action)
	parent.add_child(b)
	return b

static func shader_rect(parent: Control, code: String) -> ColorRect:
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = code
	mat.shader = sh
	rect.material = mat
	parent.add_child(rect)
	return rect

static func touch_target() -> float:
	return maxf(44.0, 44.0 * TouchInput.units_per_css_pixel()) if TouchInput.enabled else 0.0

static func touch_glyphs() -> bool:
	return TouchInput.enabled and not Settings.using_gamepad

static func label(text: String, font_size := 20, color := PAPER, outline := 1) -> Label:
	return BroadcastUI.lbl(null, text, font_size, color, outline)

static func hairline(color := Color(AMBER, 0.28), height := 1.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size.y = height
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

class StatusLed extends Control:
	var color := BroadcastUI.FRONT_AMBER:
		set(v):
			color = v
			queue_redraw()
	var lit := true:
		set(v):
			if lit != v:
				lit = v
				queue_redraw()
	var blink_hz := 0.0
	var _t := 0.0

	func _init(sz := 10.0, col := BroadcastUI.FRONT_AMBER, is_lit := true, hz := 0.0) -> void:
		custom_minimum_size = Vector2(sz + 6.0, sz + 6.0)
		color = col
		lit = is_lit
		blink_hz = hz
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		if blink_hz > 0.0 and not Settings.reduced_flash:
			_t += delta
			queue_redraw()

	func _draw() -> void:
		var on := lit and (blink_hz <= 0.0 or Settings.reduced_flash or fmod(_t * blink_hz, 1.0) < 0.62)
		RunTheme.draw_led(self, size * 0.5, minf(size.x, size.y) * 0.34, color, on)

class VotePips extends Control:
	var count := 0:
		set(v):
			if count != v:
				count = v
				queue_redraw()
	var max_pips := 4
	var accent := BroadcastUI.FRONT_AMBER:
		set(v):
			accent = v
			queue_redraw()
	var mine := false:
		set(v):
			if mine != v:
				mine = v
				queue_redraw()

	func _init(pips := 4, col := BroadcastUI.FRONT_AMBER) -> void:
		max_pips = pips
		accent = col
		custom_minimum_size = Vector2(pips * 13.0 + 4.0, 14.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var y := (size.y - 8.0) * 0.5
		for i: int in max_pips:
			var r := Rect2(Vector2(float(i) * 13.0, y), Vector2(9.0, 8.0))
			if i < count:
				var col := accent if mine else BroadcastUI.FRONT_ACID
				draw_rect(r.grow(1.0), Color(col, 0.24))
				draw_rect(r, col)
			else:
				draw_rect(r, Color(0.06, 0.09, 0.12, 0.85))
				draw_rect(r, Color(0.35, 0.44, 0.50, 0.35), false, 1.0)

class KeyCapBar extends Control:
	var entries: Array[Dictionary] = []
	var align_right := false
	var _last_pad := false
	var _last_touch := false

	func _init(items: Array[Dictionary], right := false) -> void:
		entries = items
		align_right = right
		custom_minimum_size = Vector2(120, 24)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(_delta: float) -> void:
		var touch := FrontEndTheme.touch_glyphs()
		if Settings.using_gamepad != _last_pad or touch != _last_touch:
			_last_pad = Settings.using_gamepad
			_last_touch = touch
			queue_redraw()

	func _draw() -> void:
		var touch := FrontEndTheme.touch_glyphs()
		var glyphs: PackedStringArray = []
		var labels: PackedStringArray = []
		for i: int in entries.size():
			var item: Variant = entries[i]
			var t_str := str(item["touch"]) if item.has("touch") else ""
			if touch and t_str.is_empty():
				continue
			glyphs.append(t_str if touch else (BroadcastUI.front_input_glyph(str(item["action"])) if item.has("action") else (str(item["glyph"]) if item.has("glyph") else "")))
			labels.append(str(item["label"]) if item.has("label") else "")
		RunTheme.draw_glyph_strip(self, glyphs, labels, [], 16, 1 if align_right else 0)

class CrtCornerOverlay extends Control:
	var color := Color(BroadcastUI.FRONT_AMBER, 0.55)
	var tick := 10.0

	func _init(col := Color(BroadcastUI.FRONT_AMBER, 0.55), length := 10.0) -> void:
		color = col
		tick = length
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		BroadcastUI.helmet_draw_brackets(self, Rect2(Vector2.ZERO, size), color, tick, 1.5)

class RockerSwitch extends Button:
	var caption := ""

	func _init(label_text: String, checked: bool, on_toggle: Callable) -> void:
		caption = label_text
		toggle_mode = true
		button_pressed = checked
		alignment = HORIZONTAL_ALIGNMENT_LEFT
		custom_minimum_size = Vector2(0, 34)
		FrontEndTheme.style_switch(self, "ghost", true)
		FrontEndTheme.wire_switch(self, "ui_click")
		toggled.connect(func(v: bool) -> void:
			on_toggle.call(v)
			queue_redraw())

	func _draw() -> void:
		var col := BroadcastUI.FRONT_AMBER_BRIGHT if (has_focus() or is_hovered()) else BroadcastUI.FRONT_PAPER
		draw_string(BroadcastUI.FONT, Vector2(12, size.y * 0.5 + 7.0), caption, HORIZONTAL_ALIGNMENT_LEFT, size.x - 96.0, 20, col)
		var rx := size.x - 74.0
		var ry := (size.y - 20.0) * 0.5
		draw_rect(Rect2(rx, ry, 64.0, 20.0), Color(0.04, 0.055, 0.075))
		draw_rect(Rect2(rx, ry, 64.0, 20.0), Color(BroadcastUI.FRONT_AMBER if button_pressed else BroadcastUI.FRONT_MUTED, 0.55), false, 1.0)
		draw_rect(Rect2(rx + (32.0 if button_pressed else 2.0), ry + 2.0, 30.0, 16.0), Color(BroadcastUI.FRONT_ACID, 0.85) if button_pressed else Color(0.15, 0.19, 0.22))
		draw_string(BroadcastUI.FONT, Vector2(rx + 2.0, ry + 16.0), "OFF", HORIZONTAL_ALIGNMENT_CENTER, 30.0, 15, Color(BroadcastUI.FRONT_MUTED, 0.35) if button_pressed else BroadcastUI.FRONT_PAPER)
		draw_string(BroadcastUI.FONT, Vector2(rx + 32.0, ry + 16.0), "ON", HORIZONTAL_ALIGNMENT_CENTER, 30.0, 15, Color(0.03, 0.06, 0.03) if button_pressed else Color(BroadcastUI.FRONT_MUTED, 0.35))

class MeterSlider extends VBoxContainer:
	var slider := HSlider.new()
	var _readout := Label.new()
	var _bar := RunTheme.SegmentedBar.new()
	var _formatter: Callable
	var _stack := Control.new()

	func _init(caption: String, lo: float, hi: float, initial: float, on_change: Callable, formatter: Callable) -> void:
		_formatter = formatter
		add_theme_constant_override("separation", 3)
		var top := HBoxContainer.new()
		add_child(top)
		var cap := FrontEndTheme.label(caption, 19, BroadcastUI.FRONT_CYAN, 1)
		cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(cap)
		_readout = FrontEndTheme.label("", 19, BroadcastUI.FRONT_AMBER_BRIGHT, 1)
		_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		top.add_child(_readout)
		_stack.custom_minimum_size = Vector2(280, 22)
		add_child(_stack)
		_bar.segments = 24
		_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_stack.add_child(_bar)
		slider.min_value = lo
		slider.max_value = hi
		slider.step = (hi - lo) / 100.0
		slider.value = initial
		slider.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var empty := StyleBoxEmpty.new()
		var blank := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
		for k: String in ["slider", "grabber_area", "grabber_area_highlight"]:
			slider.add_theme_stylebox_override(k, empty)
		for k: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
			slider.add_theme_icon_override(k, blank)
		slider.focus_entered.connect(func() -> void:
			Sound.ui_focus()
			_bar.color = BroadcastUI.FRONT_AMBER_BRIGHT)
		slider.focus_exited.connect(func() -> void: _bar.color = BroadcastUI.FRONT_AMBER)
		slider.value_changed.connect(func(v: float) -> void:
			_update_visual(v)
			on_change.call(v)
			Sound.ui_focus())
		_stack.add_child(slider)
		_update_visual(initial)

	func set_track_height(height: float) -> void:
		_stack.custom_minimum_size.y = height

	func _update_visual(v: float) -> void:
		_bar.value = clampf(inverse_lerp(slider.min_value, slider.max_value, v), 0.0, 1.0)
		_readout.text = str(_formatter.call(v))
