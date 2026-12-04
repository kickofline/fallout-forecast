class_name SuitRigDrawer
extends VBoxContainer
## Tactile 1987 Decon Locker suit customization rig (enamel color chips + skin dial).
## Drives a live 3D PlayerModel in the room directly (no redundant SubViewport).
## Marks colors currently worn by other players in a multiplayer lobby.

signal changed(color: int, skin: int)
signal preview_changed(color: int, skin: int)

var color := 0
var skin := 0
var _taken: Array = []

var _swatches: Array[Button] = []
var _color_label: Label
var _skin_label: Label
var _chip_h := 34.0
var _dial_buttons: Array[Button] = []


func _init(compact := false) -> void:
	add_theme_constant_override("separation", 6 if compact else 8)
	color = posmod(Settings.suit_color, Cosmetics.COLORS.size())
	skin = Cosmetics.wrap_skin(Settings.suit_skin)

	# Color tag header
	var c_head := HBoxContainer.new()
	c_head.add_theme_constant_override("separation", 8)
	add_child(c_head)
	var c_tag := FrontEndTheme.label("COAT", 17, FrontEndTheme.CYAN, 1)
	c_head.add_child(c_tag)
	_color_label = FrontEndTheme.label("", 20, FrontEndTheme.AMBER_BRIGHT, 1)
	_color_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	c_head.add_child(_color_label)

	# 2x5 Enamel Swatch Strip
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(grid)
	var chip_h := 30.0 if compact else 34.0
	_chip_h = chip_h
	for i in Cosmetics.COLORS.size():
		var swatch := Button.new()
		swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		swatch.custom_minimum_size = Vector2(40.0, chip_h)
		FrontEndTheme.wire_switch(swatch, "ui_click")
		swatch.pressed.connect(func(): _pick(i, skin))
		grid.add_child(swatch)
		_swatches.append(swatch)

	add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.22)))

	# Skin mechanical selector row
	add_child(FrontEndTheme.label("RIG MODEL", 17, FrontEndTheme.CYAN, 1))

	var dial := HBoxContainer.new()
	dial.add_theme_constant_override("separation", 6)
	add_child(dial)
	_dial_button(dial, "<", -1)
	var readout_panel := PanelContainer.new()
	readout_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	readout_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.02, 0.032, 0.045, 0.92), Color(FrontEndTheme.AMBER, 0.35), 2, 8, 4))
	dial.add_child(readout_panel)
	var rbox := HBoxContainer.new()
	rbox.alignment = BoxContainer.ALIGNMENT_CENTER
	rbox.add_theme_constant_override("separation", 6)
	readout_panel.add_child(rbox)
	var led := FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.ACID, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rbox.add_child(led)
	_skin_label = FrontEndTheme.label("", 21, FrontEndTheme.PAPER, 1)
	_skin_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skin_label.clip_text = true
	_skin_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rbox.add_child(_skin_label)
	_dial_button(dial, ">", 1)

	_refresh()


## Touch: chips and dial buttons at least `height` tall (0 restores them).
func set_touch_target(height: float) -> void:
	for swatch in _swatches:
		swatch.custom_minimum_size = Vector2(maxf(height, 40.0), maxf(height, _chip_h))
	for button in _dial_buttons:
		button.custom_minimum_size = Vector2(maxf(height, 38.0), maxf(height, 34.0))


func focus_selected() -> void:
	if color >= 0 and color < _swatches.size():
		_swatches[color].grab_focus()


func set_value(new_color: int, new_skin: int, taken: Array) -> void:
	new_color = posmod(new_color, Cosmetics.COLORS.size())
	new_skin = Cosmetics.wrap_skin(new_skin)
	if color == new_color and skin == new_skin and _taken == taken:
		return
	color = new_color
	skin = new_skin
	_taken = taken
	_refresh()


func _pick(new_color: int, new_skin: int) -> void:
	set_value(new_color, new_skin, _taken)
	changed.emit(color, skin)


func _refresh() -> void:
	for i in _swatches.size():
		var swatch := _swatches[i]
		var taken := i in _taken and i != color
		var selected := i == color
		for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Cosmetics.COLORS[i].darkened(0.62 if taken else 0.0)
			style.border_color = FrontEndTheme.AMBER_BRIGHT if selected else (FrontEndTheme.AMBER if state in ["hover", "focus"] else Color("#090e14"))
			style.set_border_width_all(3 if selected else (2 if state in ["hover", "focus"] else 1))
			swatch.add_theme_stylebox_override(state, style)
		swatch.disabled = taken
		swatch.text = ""
		var mark := swatch.get_node_or_null("Mark") as _ChipMark
		if mark == null:
			mark = _ChipMark.new()
			mark.name = "Mark"
			swatch.add_child(mark)
		mark.mode = 2 if taken else (1 if selected else 0)
		mark.queue_redraw()
		swatch.tooltip_text = Cosmetics.COLOR_NAMES[i] + (" (IN USE)" if taken else "")

	_skin_label.text = Cosmetics.skin_name(skin)
	_color_label.text = Cosmetics.COLOR_NAMES[color]
	preview_changed.emit(color, skin)


func _dial_button(parent: Control, glyph: String, step: int) -> void:
	var b := Button.new()
	b.text = glyph
	b.custom_minimum_size = Vector2(38, 34)
	FrontEndTheme.style_switch(b, "channel", true)
	FrontEndTheme.wire_switch(b, "ui_click")
	b.pressed.connect(func(): _pick(color, skin + step))
	parent.add_child(b)
	_dial_buttons.append(b)


class _ChipMark extends Control:
	var mode := 0  # 0=none, 1=selected check, 2=taken X

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		if mode == 0:
			return
		var w := size.x
		var h := size.y
		var ink := Color("#080c12")
		if mode == 1:
			var pts := PackedVector2Array([
				Vector2(w * 0.25, h * 0.54),
				Vector2(w * 0.43, h * 0.72),
				Vector2(w * 0.76, h * 0.30),
			])
			draw_polyline(pts, ink, 5.5, true)
			draw_polyline(pts, Color.WHITE, 2.8, true)
		elif mode == 2:
			var pad := minf(w, h) * 0.28
			draw_line(Vector2(pad, pad), Vector2(w - pad, h - pad), ink, 5.0, true)
			draw_line(Vector2(w - pad, pad), Vector2(pad, h - pad), ink, 5.0, true)
			draw_line(Vector2(pad, pad), Vector2(w - pad, h - pad), Color("#ff8a96"), 2.5, true)
			draw_line(Vector2(w - pad, pad), Vector2(pad, h - pad), Color("#ff8a96"), 2.5, true)
