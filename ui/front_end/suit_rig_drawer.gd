class_name SuitRigDrawer
extends VBoxContainer
## Tactile 1987 Decon Locker suit customization rig (enamel color chips + skin dial).
## Drives a live 3D PlayerModel in the room directly (no redundant SubViewport).
## Preserves all feat-lock, multiplayer taken-color, and locked-skin browsing rules.

signal changed(color: int, skin: int)
signal preview_changed(color: int, view_skin: int, locked: bool)

var color := 0
var skin := 0
var _view_skin := 0
var _taken: Array = []

var _swatches: Array[Button] = []
var _color_label: Label
var _skin_label: Label
var _skin_lock_led: FrontEndTheme.StatusLed
var _unlock_badge: Label
var _lock_note: Label
var _chip_h := 34.0
var _dial_buttons: Array[Button] = []


func _init(compact := false) -> void:
	add_theme_constant_override("separation", 6 if compact else 8)
	color = posmod(Settings.suit_color, Cosmetics.COLORS.size())
	skin = Cosmetics.wrap_skin(Settings.suit_skin)
	if not Feats.color_unlocked(color):
		color = 0
	if not Feats.skin_unlocked(skin):
		skin = 0
	_view_skin = skin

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
		var show_lock := func():
			var feat := Feats.color_feat(i)
			if not feat.is_empty() and not Feats.is_done(feat.id):
				_show_lock_note("LOCKED // " + Feats.lock_text(feat), FrontEndTheme.AMBER)
		swatch.mouse_entered.connect(show_lock)
		swatch.focus_entered.connect(show_lock)
		swatch.mouse_exited.connect(_restore_lock_note)
		swatch.focus_exited.connect(_restore_lock_note)
		grid.add_child(swatch)
		_swatches.append(swatch)

	add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.22)))

	# Skin mechanical selector row
	var s_head := HBoxContainer.new()
	s_head.add_theme_constant_override("separation", 8)
	add_child(s_head)
	s_head.add_child(FrontEndTheme.label("RIG MODEL", 17, FrontEndTheme.CYAN, 1))
	_unlock_badge = FrontEndTheme.label("", 17, FrontEndTheme.ACID, 1)
	_unlock_badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_unlock_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s_head.add_child(_unlock_badge)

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
	_skin_lock_led = FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.ACID, true)
	_skin_lock_led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rbox.add_child(_skin_lock_led)
	_skin_label = FrontEndTheme.label("", 21, FrontEndTheme.PAPER, 1)
	_skin_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skin_label.clip_text = true
	_skin_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rbox.add_child(_skin_label)
	_dial_button(dial, ">", 1)

	# Lock requirement strip (hidden unless hovering/viewing a locked cosmetic)
	_lock_note = FrontEndTheme.label("", 16, FrontEndTheme.AMBER, 1)
	_lock_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lock_note.custom_minimum_size.y = 34.0 if compact else 40.0
	_lock_note.max_lines_visible = 2
	add_child(_lock_note)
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


func refresh_locks() -> void:
	_refresh()


func set_value(new_color: int, new_skin: int, taken: Array) -> void:
	new_color = posmod(new_color, Cosmetics.COLORS.size())
	new_skin = Cosmetics.wrap_skin(new_skin)
	if color == new_color and skin == new_skin and _taken == taken:
		return
	if skin != new_skin:
		_view_skin = new_skin
	color = new_color
	skin = new_skin
	_taken = taken
	_refresh()


func _pick(new_color: int, new_skin: int) -> void:
	new_color = posmod(new_color, Cosmetics.COLORS.size())
	new_skin = Cosmetics.wrap_skin(new_skin)
	if not Feats.color_unlocked(new_color):
		Sound.play("ui_tick", -12.0, 0.55)
		_show_lock_note("LOCKED // " + Feats.lock_text(Feats.color_feat(new_color)), FrontEndTheme.DANGER)
		return
	_view_skin = new_skin
	if not Feats.skin_unlocked(new_skin):
		Sound.play("ui_tick", -12.0, 0.72)
		_refresh()
		return
	set_value(new_color, new_skin, _taken)
	changed.emit(color, skin)


func _show_lock_note(msg: String, tint: Color) -> void:
	_lock_note.text = msg
	_lock_note.add_theme_color_override("font_color", tint)


func _restore_lock_note() -> void:
	var feat := Feats.skin_feat(_view_skin)
	if not feat.is_empty() and not Feats.is_done(feat.id):
		_show_lock_note("LOCKED RIG // " + Feats.lock_text(feat), FrontEndTheme.AMBER)
	else:
		_lock_note.text = ""


func _refresh() -> void:
	for i in _swatches.size():
		var swatch := _swatches[i]
		var taken := i in _taken and i != color
		var locked := not Feats.color_unlocked(i)
		var selected := i == color
		for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Cosmetics.COLORS[i].darkened(0.62 if taken else (0.74 if locked else 0.0))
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
		mark.mode = 3 if locked else (2 if taken else (1 if selected else 0))
		mark.queue_redraw()
		var feat := Feats.color_feat(i)
		swatch.tooltip_text = Cosmetics.COLOR_NAMES[i] + (" (IN USE)" if taken else "") \
			+ (("\nLOCKED: " + Feats.lock_text(feat)) if locked else "")

	var view_locked := not Feats.skin_unlocked(_view_skin)
	_skin_label.text = Cosmetics.skin_name(_view_skin)
	_skin_label.add_theme_color_override("font_color", FrontEndTheme.AMBER if view_locked else FrontEndTheme.PAPER)
	_skin_lock_led.color = FrontEndTheme.DANGER if view_locked else FrontEndTheme.ACID
	_skin_lock_led.lit = true
	_color_label.text = Cosmetics.COLOR_NAMES[color]

	var earned := 0
	var total := 0
	for entry in Feats.LIST:
		if Feats.is_suit_unlock(entry.id):
			total += 1
			earned += 1 if Feats.is_done(entry.id) else 0
	_unlock_badge.text = "%d/%d UNLOCKED" % [earned, total]
	_restore_lock_note()
	preview_changed.emit(color, _view_skin, view_locked)


func _dial_button(parent: Control, glyph: String, step: int) -> void:
	var b := Button.new()
	b.text = glyph
	b.custom_minimum_size = Vector2(38, 34)
	FrontEndTheme.style_switch(b, "channel", true)
	FrontEndTheme.wire_switch(b, "ui_click")
	b.pressed.connect(func(): _pick(color, _view_skin + step))
	parent.add_child(b)
	_dial_buttons.append(b)


class _ChipMark extends Control:
	var mode := 0  # 0=none, 1=selected check, 2=taken X, 3=locked padlock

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
		elif mode == 3:
			SuitPicker.draw_padlock(self, Vector2(w * 0.5, h * 0.54), minf(w, h) * 0.52, FrontEndTheme.PAPER)
		elif mode == 2:
			var pad := minf(w, h) * 0.28
			draw_line(Vector2(pad, pad), Vector2(w - pad, h - pad), ink, 5.0, true)
			draw_line(Vector2(w - pad, pad), Vector2(pad, h - pad), ink, 5.0, true)
			draw_line(Vector2(pad, pad), Vector2(w - pad, h - pad), Color("#ff8a96"), 2.5, true)
			draw_line(Vector2(w - pad, pad), Vector2(pad, h - pad), Color("#ff8a96"), 2.5, true)
