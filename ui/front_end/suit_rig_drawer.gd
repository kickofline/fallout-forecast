class_name SuitRigDrawer
extends VBoxContainer
## Tactile 1987 Decon Locker suit customization rig (enamel color chips + skin dial).

signal changed(color: int, skin: int)
signal preview_changed(color: int, skin: int)

var color := 0
var skin := 0
var _taken: Array[int] = []
var _swatches: Array[Button] = []
var _color_label: Label
var _skin_label: Label
var _chip_h := 34.0
var _dial_buttons: Array[Button] = []


func _init(compact := false) -> void:
	add_theme_constant_override("separation", 6 if compact else 8)
	color = posmod(Settings.suit_color, Cosmetics.COLORS.size())
	skin = Cosmetics.wrap_skin(Settings.suit_skin)
	var c_head := HBoxContainer.new()
	c_head.add_theme_constant_override("separation", 8)
	add_child(c_head)
	c_head.add_child(FrontEndTheme.label("COAT", 17, FrontEndTheme.CYAN, 1))
	_color_label = FrontEndTheme.label("", 20, FrontEndTheme.AMBER_BRIGHT, 1)
	_color_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	c_head.add_child(_color_label)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(grid)
	_chip_h = 30.0 if compact else 34.0
	for i: int in Cosmetics.COLORS.size():
		var sw := Button.new()
		sw.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sw.custom_minimum_size = Vector2(40.0, _chip_h)
		FrontEndTheme.wire_switch(sw, "ui_click")
		sw.pressed.connect(func() -> void: _pick(i, skin))
		grid.add_child(sw)
		_swatches.append(sw)
	add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.22)))
	add_child(FrontEndTheme.label("RIG MODEL", 17, FrontEndTheme.CYAN, 1))
	var dial := HBoxContainer.new()
	dial.add_theme_constant_override("separation", 6)
	add_child(dial)
	_dial_button(dial, "<", -1)
	var readout := PanelContainer.new()
	readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	readout.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.02, 0.032, 0.045, 0.92), Color(FrontEndTheme.AMBER, 0.35), 2, 8, 4))
	dial.add_child(readout)
	var rbox := HBoxContainer.new()
	rbox.alignment = BoxContainer.ALIGNMENT_CENTER
	rbox.add_theme_constant_override("separation", 6)
	readout.add_child(rbox)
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


func set_touch_target(height: float) -> void:
	for sw: Button in _swatches:
		sw.custom_minimum_size = Vector2(maxf(height, 40.0), maxf(height, _chip_h))
	for btn: Button in _dial_buttons:
		btn.custom_minimum_size = Vector2(maxf(height, 38.0), maxf(height, 34.0))


func focus_selected() -> void:
	if color >= 0 and color < _swatches.size():
		_swatches[color].grab_focus()


func set_value(new_color: int, new_skin: int, taken: Array[int]) -> void:
	var res := SuitPicker.sync_selection(color, skin, _taken, new_color, new_skin, taken)
	if res.z == 0:
		return
	color = res.x
	skin = res.y
	_taken = taken
	_refresh()


func _pick(new_color: int, new_skin: int) -> void:
	set_value(new_color, new_skin, _taken)
	changed.emit(color, skin)


func _refresh() -> void:
	SuitPicker.refresh_swatches(_swatches, color, _taken, FrontEndTheme.AMBER_BRIGHT, FrontEndTheme.AMBER, FrontEndTheme.INK)
	_skin_label.text = Cosmetics.skin_name(skin)
	_color_label.text = Cosmetics.COLOR_NAMES[color]
	preview_changed.emit(color, skin)


func _dial_button(parent: Control, glyph: String, step: int) -> void:
	var b := FrontEndTheme.make_switch(parent, glyph, func() -> void: _pick(color, skin + step), "channel", 34, true, HORIZONTAL_ALIGNMENT_CENTER)
	b.custom_minimum_size.x = 38.0
	_dial_buttons.append(b)
