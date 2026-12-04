class_name FrontEndTheme
extends RefCounted
## Shared 1987 Civil Defense / CRT Hardware visual language for the front end.
## Dark CRT glass, amber phosphor primary, cyan secondary/system, acid green
## ready/hazard, danger red, bakelite/steel hardware, thin scanline-safe strokes.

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
const INK := Color("#070b10")


static func make_theme() -> Theme:
	var t := BroadcastUI.theme()
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color(AMBER, 0.08)
	focus.border_color = AMBER_BRIGHT
	focus.set_border_width_all(2)
	focus.border_width_left = 4
	focus.set_content_margin_all(0)

	for type: String in ["Button", "CheckButton"]:
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, PAPER)
		t.set_color("font_focus_color", type, AMBER_BRIGHT)
		t.set_color("font_hover_color", type, AMBER_BRIGHT)
		t.set_color("font_pressed_color", type, AMBER)
		t.set_color("font_hover_pressed_color", type, AMBER_BRIGHT)
		t.set_color("font_disabled_color", type, MUTED.darkened(0.4))

	var edit_normal := BroadcastUI.front_bezel(Color(0.025, 0.04, 0.055, 0.92), Color(CYAN, 0.42), 2, 10, 5)
	var edit_focus := BroadcastUI.front_bezel(Color(0.04, 0.065, 0.085, 0.96), AMBER, 3, 10, 5)
	var edit_ro := BroadcastUI.front_bezel(Color(0.02, 0.03, 0.04, 0.8), Color(MUTED, 0.25), 2, 10, 5)
	t.set_stylebox("normal", "LineEdit", edit_normal)
	t.set_stylebox("focus", "LineEdit", edit_focus)
	t.set_stylebox("read_only", "LineEdit", edit_ro)
	t.set_font_size("font_size", "LineEdit", 21)
	t.set_color("font_color", "LineEdit", PAPER)
	t.set_color("font_placeholder_color", "LineEdit", Color(MUTED, 0.55))
	t.set_color("caret_color", "LineEdit", AMBER)
	t.set_stylebox("focus", "HSlider", focus)

	var scroll_bg := StyleBoxFlat.new()
	scroll_bg.bg_color = Color(0.04, 0.06, 0.08, 0.7)
	scroll_bg.content_margin_left = 3
	scroll_bg.content_margin_right = 3
	t.set_stylebox("scroll", "VScrollBar", scroll_bg)
	t.set_stylebox("scroll_focus", "VScrollBar", scroll_bg)
	for spec: Array in [["grabber", AMBER_DIM], ["grabber_highlight", AMBER], ["grabber_pressed", AMBER_BRIGHT]]:
		var g := StyleBoxFlat.new()
		g.bg_color = spec[1]
		g.content_margin_left = 3
		g.content_margin_right = 3
		t.set_stylebox(spec[0], "VScrollBar", g)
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
	var pad_y := 4 if quiet else 7
	var pad_x := 10 if quiet else 14
	var left_w := 4 if role in ["primary", "ready", "hazard"] else (2 if quiet else 3)
	var bg := Color(0.055, 0.075, 0.095, 0.80)
	var hover_bg := Color(0.12, 0.145, 0.16, 0.92)
	var press_bg := Color(0.08, 0.10, 0.12, 0.96)
	var border := Color(MUTED, 0.36)
	var hover_border := AMBER
	var fg := PAPER
	var hover_fg := AMBER_BRIGHT

	match role:
		"primary":
			bg = Color(0.18, 0.12, 0.04, 0.88)
			hover_bg = Color(0.28, 0.18, 0.05, 0.95)
			press_bg = Color(0.14, 0.09, 0.03, 0.98)
			border = AMBER
			hover_border = AMBER_BRIGHT
			fg = AMBER_BRIGHT
			hover_fg = Color.WHITE
		"ready":
			bg = Color(0.08, 0.19, 0.07, 0.90)
			hover_bg = Color(0.13, 0.28, 0.10, 0.96)
			press_bg = Color(0.06, 0.14, 0.05, 0.98)
			border = ACID
			hover_border = ACID.lightened(0.25)
			fg = ACID.lightened(0.2)
			hover_fg = Color.WHITE
		"hazard":
			bg = Color(0.19, 0.12, 0.03, 0.88)
			hover_bg = Color(0.28, 0.17, 0.04, 0.95)
			press_bg = Color(0.14, 0.08, 0.02, 0.98)
			border = AMBER
			hover_border = AMBER_BRIGHT
			fg = AMBER_BRIGHT
			hover_fg = Color.WHITE
		"system":
			bg = Color(0.04, 0.13, 0.16, 0.86)
			hover_bg = Color(0.07, 0.20, 0.24, 0.94)
			press_bg = Color(0.03, 0.10, 0.12, 0.96)
			border = CYAN
			hover_border = CYAN.lightened(0.2)
			fg = CYAN.lightened(0.15)
			hover_fg = Color.WHITE
		"danger":
			bg = Color(0.18, 0.05, 0.07, 0.86)
			hover_bg = Color(0.28, 0.08, 0.10, 0.95)
			press_bg = Color(0.14, 0.04, 0.05, 0.98)
			border = Color(DANGER, 0.78)
			hover_border = DANGER
			fg = Color("#ffb6be")
			hover_fg = Color.WHITE
		"ghost":
			bg = Color(0.03, 0.045, 0.06, 0.62)
			hover_bg = Color(0.09, 0.11, 0.13, 0.86)
			press_bg = Color(0.05, 0.07, 0.09, 0.92)
			border = Color(MUTED, 0.28)
			hover_border = AMBER
			fg = Color(PAPER, 0.9)
			hover_fg = AMBER_BRIGHT
		"channel":
			bg = Color(0.04, 0.06, 0.08, 0.84)
			hover_bg = Color(0.11, 0.13, 0.15, 0.92)
			press_bg = Color(0.07, 0.09, 0.11, 0.96)
			border = Color(CYAN, 0.35)
			hover_border = AMBER
			fg = PAPER
			hover_fg = AMBER_BRIGHT

	button.add_theme_stylebox_override("normal", bezel(bg, border, left_w, pad_x, pad_y))
	button.add_theme_stylebox_override("hover", bezel(hover_bg, hover_border, left_w + 1, pad_x, pad_y))
	button.add_theme_stylebox_override("pressed", bezel(press_bg, hover_border, left_w + 1, pad_x, pad_y))
	button.add_theme_stylebox_override("disabled", bezel(Color(0.02, 0.03, 0.04, 0.55), Color(MUTED, 0.18), 2, pad_x, pad_y))
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color(hover_border, 0.09)
	focus.border_color = hover_border
	focus.set_border_width_all(2)
	focus.border_width_left = left_w + 1
	focus.set_content_margin_all(0)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_color_override("font_color", fg)
	button.add_theme_color_override("font_focus_color", hover_fg)
	button.add_theme_color_override("font_hover_color", hover_fg)
	button.add_theme_color_override("font_pressed_color", hover_fg)
	button.add_theme_font_size_override("font_size", 19 if quiet else 24)


static func wire_switch(button: BaseButton, click_cue := "ui_click") -> void:
	button.resized.connect(func(): button.pivot_offset = button.size * 0.5)
	var active := [null]
	var animate := func():
		if active[0] is Tween and active[0].is_valid():
			active[0].kill()
		var hi := not button.disabled and (button.is_hovered() or button.has_focus())
		var down := not button.disabled and button.is_pressed() and not button.toggle_mode
		var bright := 0.92 if down else (1.10 if hi else 1.0)
		var sc := 0.988 if down else (1.012 if hi else 1.0)
		if Settings.reduced_flash:
			sc = 1.0
		var tw := button.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		active[0] = tw
		tw.set_parallel(true)
		tw.tween_property(button, "modulate", Color(bright, bright, bright), 0.08)
		tw.tween_property(button, "scale", Vector2.ONE * sc, 0.08)
	var on_focus := func():
		if not button.disabled:
			Sound.ui_focus()
		animate.call()
	button.mouse_entered.connect(on_focus)
	button.mouse_exited.connect(animate)
	button.focus_entered.connect(on_focus)
	button.focus_exited.connect(animate)
	button.button_down.connect(animate)
	button.button_up.connect(animate)
	button.pressed.connect(func(): Sound.play(click_cue))


## Minimum tap-target size in viewport units: 44 CSS px on touch screens,
## 0 (no constraint) otherwise.
static func touch_target() -> float:
	return maxf(44.0, 44.0 * TouchInput.units_per_css_pixel()) if TouchInput.enabled else 0.0


## Touch without a pad: hide keyboard glyphs, show TAP (or nothing) instead.
static func touch_glyphs() -> bool:
	return TouchInput.enabled and not Settings.using_gamepad


static func label(text: String, font_size := 20, color := PAPER, outline := 1) -> Label:
	var l := Label.new()
	l.text = text
	BroadcastUI.text(l, font_size, color, outline)
	return l


## Thin horizontal hairline rule (metal/phosphor divider).
static func hairline(color := Color(AMBER, 0.28), height := 1.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size.y = height
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## Hardware LED indicator (recessed bezel, phosphor glow, optional blink).
class StatusLed extends Control:
	var color := Color("#ffb347"):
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

	func _init(sz := 10.0, col := Color("#ffb347"), is_lit := true, hz := 0.0) -> void:
		custom_minimum_size = Vector2(sz + 6.0, sz + 6.0)
		color = col
		lit = is_lit
		blink_hz = hz
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		if blink_hz <= 0.0 or Settings.reduced_flash:
			return
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.34
		var on := lit and (blink_hz <= 0.0 or Settings.reduced_flash or fmod(_t * blink_hz, 1.0) < 0.62)
		# Dark metal bezel socket
		draw_circle(c, r + 2.2, Color("#0a0f14"))
		draw_arc(c, r + 2.0, 0.0, TAU, 16, Color(0.45, 0.50, 0.55, 0.45), 1.0, true)
		if on:
			draw_circle(c, r * 1.9, Color(color, 0.22))
			draw_circle(c, r, color)
			draw_circle(c - Vector2(r * 0.28, r * 0.28), r * 0.35, Color(1.0, 1.0, 1.0, 0.72))
		else:
			draw_circle(c, r, color.darkened(0.76))
			draw_circle(c - Vector2(r * 0.25, r * 0.25), r * 0.22, Color(1.0, 1.0, 1.0, 0.14))


## Visual vote pips (1..max_pips lit squares) for map voting without text clipping.
class VotePips extends Control:
	var count := 0:
		set(v):
			if count != v:
				count = v
				queue_redraw()
	var max_pips := 4
	var accent := Color("#ffb347"):
		set(v):
			accent = v
			queue_redraw()
	var mine := false:
		set(v):
			if mine != v:
				mine = v
				queue_redraw()

	func _init(pips := 4, col := Color("#ffb347")) -> void:
		max_pips = pips
		accent = col
		custom_minimum_size = Vector2(pips * 13.0 + 4.0, 14.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var pip_w := 9.0
		var pip_h := 8.0
		var gap := 4.0
		var y := (size.y - pip_h) * 0.5
		for i in max_pips:
			var r := Rect2(Vector2(i * (pip_w + gap), y), Vector2(pip_w, pip_h))
			if i < count:
				var col := accent if mine else BroadcastUI.FRONT_ACID
				draw_rect(r.grow(1.0), Color(col, 0.24))
				draw_rect(r, col)
			else:
				draw_rect(r, Color(0.06, 0.09, 0.12, 0.85))
				draw_rect(r, Color(0.35, 0.44, 0.50, 0.35), false, 1.0)


## Physical key-cap / gamepad button glyph legend strip (Show, Don't Tell).
## On touch screens without a pad only entries with a "touch" glyph are drawn
## (for example "TAP"), so phones never show ENTER / ESC / arrow keys.
class KeyCapBar extends Control:
	## Array of {"action": String (optional), "glyph": String (fallback),
	## "label": String, "touch": String (optional touch glyph)}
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
		var font := BroadcastUI.FONT
		var fsz := 16
		var total_w := 0.0
		var parts: Array[Dictionary] = []
		var touch := FrontEndTheme.touch_glyphs()
		for item in entries:
			if touch and str(item.get("touch", "")).is_empty():
				continue
			var g := str(item.touch) if touch else (BroadcastUI.front_input_glyph(str(item.action)) if item.has("action") else str(item.get("glyph", "")))
			var lbl := str(item.get("label", ""))
			var cap_w := maxf(font.get_string_size(g, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x + 12.0, 24.0)
			var lbl_w := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			parts.append({"g": g, "lbl": lbl, "cap_w": cap_w, "lbl_w": lbl_w})
			total_w += cap_w + 6.0 + lbl_w + 18.0
		if not parts.is_empty():
			total_w -= 18.0
		var x := (size.x - total_w) if align_right else 0.0
		var y := (size.y - 18.0) * 0.5
		for p in parts:
			var rect := Rect2(Vector2(x, y), Vector2(p.cap_w, 18.0))
			# Beveled bakelite key-cap
			draw_rect(Rect2(rect.position + Vector2(0, 2), rect.size), Color(0.02, 0.03, 0.04, 0.9))
			draw_rect(rect, Color(0.10, 0.13, 0.16, 0.92))
			draw_rect(rect, Color(BroadcastUI.FRONT_AMBER, 0.65), false, 1.0)
			draw_line(rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1), Color(1, 1, 1, 0.15), 1.0)
			draw_string(font, Vector2(rect.position.x, rect.position.y + 14.0), p.g, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fsz, BroadcastUI.FRONT_AMBER_BRIGHT)
			x += p.cap_w + 6.0
			draw_string(font, Vector2(x, rect.position.y + 14.0), p.lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, BroadcastUI.FRONT_MUTED)
			x += p.lbl_w + 18.0


## Corner registration brackets overlay for CRT glass frames.
class CrtCornerOverlay extends Control:
	var color := Color(BroadcastUI.FRONT_AMBER, 0.55)
	var tick := 10.0

	func _init(col := Color(BroadcastUI.FRONT_AMBER, 0.55), length := 10.0) -> void:
		color = col
		tick = length
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var t := tick
		draw_line(Vector2(0, 0), Vector2(t, 0), color, 1.5)
		draw_line(Vector2(0, 0), Vector2(0, t), color, 1.5)
		draw_line(Vector2(w, 0), Vector2(w - t, 0), color, 1.5)
		draw_line(Vector2(w, 0), Vector2(w, t), color, 1.5)
		draw_line(Vector2(0, h), Vector2(t, h), color, 1.5)
		draw_line(Vector2(0, h), Vector2(0, h - t), color, 1.5)
		draw_line(Vector2(w, h), Vector2(w - t, h), color, 1.5)
		draw_line(Vector2(w, h), Vector2(w, h - t), color, 1.5)


## Tactile 1987 Bakelite Rocker Switch for CRT Terminal settings.
class RockerSwitch extends Button:
	var caption := ""

	func _init(label_text: String, checked: bool, on_toggle: Callable) -> void:
		caption = label_text
		toggle_mode = true
		button_pressed = checked
		alignment = HORIZONTAL_ALIGNMENT_LEFT
		custom_minimum_size = Vector2(0, 34)
		text = ""
		FrontEndTheme.style_switch(self, "ghost", true)
		FrontEndTheme.wire_switch(self, "ui_click")
		toggled.connect(func(v: bool):
			on_toggle.call(v)
			queue_redraw())

	func _draw() -> void:
		var font := BroadcastUI.FONT
		var col := BroadcastUI.FRONT_AMBER_BRIGHT if (has_focus() or is_hovered()) else BroadcastUI.FRONT_PAPER
		draw_string(font, Vector2(12, size.y * 0.5 + 7.0), caption, HORIZONTAL_ALIGNMENT_LEFT, size.x - 96.0, 20, col)
		# Physical rocker housing on right
		var rw := 64.0
		var rh := 20.0
		var rx := size.x - rw - 10.0
		var ry := (size.y - rh) * 0.5
		var box := Rect2(rx, ry, rw, rh)
		draw_rect(box, Color("#0a0e13"))
		draw_rect(box, Color(BroadcastUI.FRONT_AMBER if button_pressed else BroadcastUI.FRONT_MUTED, 0.55), false, 1.0)
		var half := rw * 0.5
		if button_pressed:
			var on_r := Rect2(rx + half, ry + 2, half - 2, rh - 4)
			draw_rect(on_r, Color(BroadcastUI.FRONT_ACID, 0.85))
			draw_string(font, Vector2(rx + 2, ry + 16), "OFF", HORIZONTAL_ALIGNMENT_CENTER, half - 2, 15, Color(BroadcastUI.FRONT_MUTED, 0.35))
			draw_string(font, Vector2(rx + half, ry + 16), "ON", HORIZONTAL_ALIGNMENT_CENTER, half - 2, 15, Color("#081008"))
		else:
			var off_r := Rect2(rx + 2, ry + 2, half - 2, rh - 4)
			draw_rect(off_r, Color("#273038"))
			draw_string(font, Vector2(rx + 2, ry + 16), "OFF", HORIZONTAL_ALIGNMENT_CENTER, half - 2, 15, BroadcastUI.FRONT_PAPER)
			draw_string(font, Vector2(rx + half, ry + 16), "ON", HORIZONTAL_ALIGNMENT_CENTER, half - 2, 15, Color(BroadcastUI.FRONT_MUTED, 0.35))


## Segmented phosphor calibration meter wrapping HSlider with live numeric readout.
class MeterSlider extends VBoxContainer:
	var slider := HSlider.new()
	var _readout := Label.new()
	var _bar := _SegmentedFill.new()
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
		var stack := _stack
		_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_child(_bar)

		slider.min_value = lo
		slider.max_value = hi
		slider.step = (hi - lo) / 100.0
		slider.value = initial
		slider.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		# Keep slider invisible over the custom segmented bar while retaining full mouse/kb/pad control
		var empty := StyleBoxEmpty.new()
		slider.add_theme_stylebox_override("slider", empty)
		slider.add_theme_stylebox_override("grabber_area", empty)
		slider.add_theme_stylebox_override("grabber_area_highlight", empty)
		var clear_icon := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
		slider.add_theme_icon_override("grabber", clear_icon)
		slider.add_theme_icon_override("grabber_highlight", clear_icon)
		slider.add_theme_icon_override("grabber_disabled", clear_icon)
		slider.focus_entered.connect(func():
			Sound.ui_focus()
			_bar.focused = true)
		slider.focus_exited.connect(func(): _bar.focused = false)
		slider.mouse_entered.connect(func(): _bar.hovered = true)
		slider.mouse_exited.connect(func(): _bar.hovered = false)
		slider.value_changed.connect(func(v: float):
			_update_visual(v)
			on_change.call(v)
			Sound.ui_focus())
		stack.add_child(slider)
		_update_visual(initial)

	## Taller grab area for touch (the segmented bar stretches with it).
	func set_track_height(height: float) -> void:
		_stack.custom_minimum_size.y = height

	func _update_visual(v: float) -> void:
		var frac := inverse_lerp(slider.min_value, slider.max_value, v)
		_bar.ratio = clampf(frac, 0.0, 1.0)
		_readout.text = str(_formatter.call(v))

	class _SegmentedFill extends Control:
		var ratio := 0.5:
			set(v):
				ratio = v
				queue_redraw()
		var focused := false:
			set(v):
				focused = v
				queue_redraw()
		var hovered := false:
			set(v):
				hovered = v
				queue_redraw()

		func _draw() -> void:
			var r := Rect2(Vector2.ZERO, size)
			draw_rect(r, Color(0.025, 0.04, 0.055, 0.92))
			var border := BroadcastUI.FRONT_AMBER_BRIGHT if focused else (BroadcastUI.FRONT_AMBER if hovered else Color(BroadcastUI.FRONT_CYAN, 0.35))
			draw_rect(r, border, false, 1.5 if focused else 1.0)
			var segs := 24
			var pad := 4.0
			var usable := size.x - pad * 2.0
			var gap := 2.0
			var sw := (usable - gap * (segs - 1)) / float(segs)
			var lit_count := int(round(ratio * segs))
			for i in segs:
				var sr := Rect2(pad + i * (sw + gap), 4.0, sw, size.y - 8.0)
				if i < lit_count:
					var col := BroadcastUI.FRONT_AMBER if i < 18 else BroadcastUI.FRONT_AMBER_BRIGHT
					if focused or hovered:
						col = col.lightened(0.12)
					draw_rect(sr, col)
				else:
					draw_rect(sr, Color(0.12, 0.17, 0.21, 0.55))
