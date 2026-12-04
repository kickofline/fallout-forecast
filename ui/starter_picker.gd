extends Control
## Helmet-visor "Field Issue" weapon requisition: three floating visor weapon
## bays with live 3D rotating gun turntables (from GunModels / ItemModels) and
## four segmented LED stat bars (DMG, ROF, RNG, MAG).
##
## Preserves all input paths: 1/2/3 & numpad, A/D or arrows + Enter/Space,
## mouse hover/click, gamepad D-pad/stick/A, and touch tap. Turntable
## SubViewports are created only while the picker is open and freed on close.

const KEYS := [KEY_1, KEY_2, KEY_3]
const KP_KEYS := [KEY_KP_1, KEY_KP_2, KEY_KP_3]
const PAD_HINTS := ["◀", "▲", "▶"]
const BAY_SIZE := Vector2(256, 368)

var loot: RunLoot

var _backdrop: _VisorBackdrop
var _stage: Control
var _warn_pill: PanelContainer
var _warn_label: Label
var _bays: Array[_WeaponBay] = []
var _bay_tweens: Array = []
var _glyph_bar: RunTheme.KeyGlyphBar

var _focused := 0
var _pad := false
var _stick_dir := 0
var _overlay_active := false
var _closing := false
var _clock := 0.0
var _pending_until := -1.0
var _fade_tween: Tween


func _ready() -> void:
	if _is_server_only():
		visible = false
		set_process(false)
		set_process_input(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = BroadcastUI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad = Settings.using_gamepad
	_build_ui()
	TouchInput.layout_changed.connect(_refresh_hints)
	_refresh_hints()
	_apply_bay_styles(-1)
	hide()


func _exit_tree() -> void:
	_set_turntables_active(false)
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	for t in _bay_tweens:
		if t is Tween and t.is_valid():
			t.kill()


func _is_server_only() -> bool:
	return Net.dedicated or DisplayServer.get_name() == "headless"


# ------------------------------------------------------------------ layout
func _build_ui() -> void:
	_backdrop = _VisorBackdrop.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_stage = VBoxContainer.new()
	_stage.add_theme_constant_override("separation", 14)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.resized.connect(func(): _stage.pivot_offset = _stage.size * 0.5)
	center.add_child(_stage)

	# Compact visor header strip — no giant outer modal box, no filler sentences.
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 14)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(head)

	var title := Label.new()
	title.text = "FIELD ISSUE"
	BroadcastUI.hud_text(title, 36, RunTheme.AMBER)
	head.add_child(title)

	var wave_tag := Label.new()
	wave_tag.text = "//  ARMORY LOCK  01"
	BroadcastUI.hud_text(wave_tag, 20, RunTheme.CYAN)
	wave_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(wave_tag)

	# Slot-full warning (hidden unless all 5 slots are full with no revolver).
	_warn_pill = PanelContainer.new()
	_warn_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_warn_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warn_pill.add_theme_stylebox_override("panel", ItemStatCard.badge_style(RunTheme.AMBER))
	_warn_pill.visible = false
	_stage.add_child(_warn_pill)
	_warn_label = Label.new()
	_warn_label.text = "FREE A SLOT TO CLAIM"
	BroadcastUI.text(_warn_label, 18, RunTheme.AMBER)
	_warn_pill.add_child(_warn_label)

	var maxima := ItemStatCard.gun_maxima(RunLoot.STARTER_KITS, 0)

	# Three side-by-side floating visor weapon bays.
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(row)

	for i in RunLoot.STARTER_KITS.size():
		var bay := _WeaponBay.new(i, RunLoot.STARTER_KITS[i], maxima)
		bay.custom_minimum_size = BAY_SIZE
		bay.focus_mode = Control.FOCUS_NONE
		bay.mouse_filter = Control.MOUSE_FILTER_STOP
		bay.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		bay.resized.connect(func(): bay.pivot_offset = bay.size * 0.5)
		bay.mouse_entered.connect(_on_bay_hover.bind(i))
		bay.gui_input.connect(_on_bay_gui_input.bind(i))
		row.add_child(bay)
		_bays.append(bay)
		_bay_tweens.append(null)

	# Molded keycap glyph footer — zero prose.
	_glyph_bar = RunTheme.KeyGlyphBar.new()
	_glyph_bar.custom_minimum_size = Vector2(560, 28)
	_stage.add_child(_glyph_bar)


func _refresh_hints() -> void:
	var touch := TouchInput.enabled and not _pad
	for i in _bays.size():
		_bays[i].key_glyph = "" if touch else (PAD_HINTS[i] if _pad else str(i + 1))
		_bays[i].queue_redraw()
	if _glyph_bar:
		if touch:
			_glyph_bar.items = [["TAP", "EQUIP", RunTheme.AMBER]]
		elif _pad:
			_glyph_bar.items = [
				["D-PAD", "BROWSE", RunTheme.CYAN],
				["A", "EQUIP", RunTheme.AMBER],
			]
		else:
			_glyph_bar.items = [
				["1-3", "PICK", RunTheme.AMBER],
				["A / D", "BROWSE", RunTheme.CYAN],
				["ENTER", "EQUIP", RunTheme.AMBER],
			]


func _apply_bay_styles(confirmed_index: int) -> void:
	for i in _bays.size():
		var confirmed := i == confirmed_index
		var focused := i == _focused and confirmed_index < 0
		_bays[i].set_state(focused, confirmed)


func _animate_bay_focus() -> void:
	if Settings.reduced_flash:
		for bay in _bays:
			bay.scale = Vector2.ONE
		return
	for i in _bays.size():
		if _bay_tweens[i] is Tween and _bay_tweens[i].is_valid():
			_bay_tweens[i].kill()
		var bay := _bays[i]
		bay.pivot_offset = bay.size * 0.5
		var target := Vector2.ONE * (1.03 if i == _focused else 1.0)
		var tween := bay.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_bay_tweens[i] = tween
		tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(bay, "scale", target, 0.12)


func _set_turntables_active(on: bool) -> void:
	for bay in _bays:
		bay.turntable.set_active(on)


func _set_interactive(enabled: bool) -> void:
	var mode := Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	mouse_filter = mode
	if _backdrop:
		_backdrop.mouse_filter = mode
	for bay in _bays:
		bay.mouse_filter = mode


# ------------------------------------------------------------------ lifecycle
func _should_show() -> bool:
	if _is_server_only() or loot == null or _closing:
		return false
	if _pending_until > 0.0 and _clock < _pending_until:
		return false
	if not loot.starter_available():
		return false
	if not MenuState.stack.is_empty() or get_tree().paused:
		return false
	if GameManager.finished or GameManager.is_voting() or GameManager.awaiting_tape_choice:
		return false
	var player := get_tree().get_first_node_in_group("local_player")
	return player != null and player.state == "ok"


func _open_overlay() -> void:
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_overlay_active = true
	_stick_dir = 0
	_apply_bay_styles(-1)
	_set_interactive(true)
	_set_turntables_active(true)
	# Fit Large HUD safely within 960x720 minimum canvas.
	var vp_w := get_viewport_rect().size.x
	var s := RunTheme.hud_scale()
	if vp_w > 0.0 and vp_w < 1060.0:
		s = minf(s, 1.04)
	_stage.scale = Vector2.ONE * s
	visible = true
	if Settings.reduced_flash:
		modulate.a = 1.0
		for bay in _bays:
			bay.modulate.a = 1.0
			bay.scale = Vector2.ONE
	else:
		modulate.a = 0.0
		_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_fade_tween.tween_property(self, "modulate:a", 1.0, 0.16)
		for i in _bays.size():
			var bay := _bays[i]
			bay.modulate.a = 0.0
			bay.scale = Vector2(0.92, 0.92)
			var tw := bay.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_bay_tweens[i] = tw
			tw.tween_interval(0.045 * float(i))
			tw.set_parallel(true)
			tw.tween_property(bay, "modulate:a", 1.0, 0.16)
			tw.tween_property(bay, "scale", Vector2.ONE * (1.03 if i == _focused else 1.0), 0.20)\
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		Sound.play("ui_tick", -10.0, 1.05)
	if MenuState.stack.is_empty() and not get_tree().paused:
		TouchInput.release_pointer()


func _close_overlay_immediate(restore_mouse: bool) -> void:
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_overlay_active = false
	_closing = false
	_set_interactive(false)
	_set_turntables_active(false)
	hide()
	if restore_mouse:
		_restore_mouse_capture()


func _restore_mouse_capture() -> void:
	if _is_server_only():
		return
	if MenuState.stack.is_empty() and not get_tree().paused and not GameManager.finished:
		TouchInput.capture_pointer()


func _process(delta: float) -> void:
	_clock += delta
	if _pad != Settings.using_gamepad:
		_pad = Settings.using_gamepad
		_refresh_hints()

	if _closing:
		if not MenuState.stack.is_empty() or get_tree().paused:
			_close_overlay_immediate(false)
		return

	var want := _should_show()
	if want:
		if not _overlay_active:
			_open_overlay()
		elif MenuState.stack.is_empty() and not get_tree().paused and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			TouchInput.release_pointer()
		_update_slot_hint()
	elif _overlay_active:
		var menu_on_top := not MenuState.stack.is_empty() or get_tree().paused
		_close_overlay_immediate(not menu_on_top)


func _update_slot_hint() -> void:
	if _warn_pill:
		_warn_pill.visible = not _can_claim_now()


func _can_claim_now() -> bool:
	if loot == null or not loot.starter_available():
		return false
	var player := get_tree().get_first_node_in_group("local_player")
	if player == null or player.state != "ok":
		return false
	var inventory := RunLoot.holder(player)
	if inventory == null or not inventory.can_act():
		return false
	var slot0 := inventory.slots[0]
	return slot0 == null or slot0.id == "service_revolver" or inventory.slots.has(null)


# ------------------------------------------------------------------ input
func _set_pad(is_pad: bool) -> void:
	if _pad != is_pad:
		_pad = is_pad
		_refresh_hints()


func _set_focus(index: int, play_sound: bool) -> void:
	var clamped := clampi(index, 0, _bays.size() - 1)
	var changed := clamped != _focused
	_focused = clamped
	_apply_bay_styles(-1)
	_animate_bay_focus()
	if play_sound and changed:
		Sound.ui_focus()


func _move_focus(step: int) -> void:
	_set_focus(posmod(_focused + step, _bays.size()), true)


func _on_bay_hover(index: int) -> void:
	if not _overlay_active or _closing:
		return
	_set_pad(false)
	_set_focus(index, true)


func _on_bay_gui_input(event: InputEvent, index: int) -> void:
	if not _overlay_active or _closing:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_bays[index].accept_event()
		_pick(index)


func _pick(index: int) -> void:
	if not _overlay_active or _closing or index < 0 or index >= RunLoot.STARTER_KITS.size():
		return
	if not _can_claim_now():
		_update_slot_hint()
		return
	_focused = index
	_closing = true
	_overlay_active = false
	_pending_until = _clock + 1.5
	_set_interactive(false)
	loot.choose_starter(index)
	Sound.play("vcr_insert")
	_restore_mouse_capture()
	_apply_bay_styles(index)
	for i in _bays.size():
		if _bay_tweens[i] is Tween and _bay_tweens[i].is_valid():
			_bay_tweens[i].kill()
		if i == index:
			if not Settings.reduced_flash:
				_bays[i].pivot_offset = _bays[i].size * 0.5
				var pop := _bays[i].create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
				_bay_tweens[i] = pop
				pop.tween_property(_bays[i], "scale", Vector2.ONE * 1.06, 0.08)
		else:
			_bays[i].modulate.a = 0.28
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	if Settings.reduced_flash:
		_closing = false
		_set_turntables_active(false)
		hide()
		return
	_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_interval(0.08)
	_fade_tween.tween_property(self, "modulate:a", 0.0, 0.14)
	_fade_tween.tween_callback(func():
		_closing = false
		_set_turntables_active(false)
		hide())


func _input(event: InputEvent) -> void:
	if not visible or not _overlay_active or _closing or loot == null or not loot.starter_available():
		return
	if not MenuState.stack.is_empty() or get_tree().paused or GameManager.is_voting() or GameManager.awaiting_tape_choice:
		return

	if event is InputEventJoypadMotion:
		if event.axis == JOY_AXIS_LEFT_X:
			if absf(event.axis_value) < 0.30:
				_stick_dir = 0
			elif event.axis_value < -0.55 and _stick_dir != -1:
				_stick_dir = -1
				_set_pad(true)
				_move_focus(-1)
				get_viewport().set_input_as_handled()
			elif event.axis_value > 0.55 and _stick_dir != 1:
				_stick_dir = 1
				_set_pad(true)
				_move_focus(1)
				get_viewport().set_input_as_handled()
		return

	if not event.is_pressed() or event.is_echo():
		return

	if event is InputEventKey:
		_set_pad(false)
		var quick := KEYS.find(event.physical_keycode)
		if quick < 0:
			quick = KEYS.find(event.keycode)
		if quick < 0:
			quick = KP_KEYS.find(event.keycode)
		if quick >= 0:
			_pick(quick)
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode in [KEY_A, KEY_LEFT] or event.keycode in [KEY_A, KEY_LEFT]:
			_move_focus(-1)
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode in [KEY_D, KEY_RIGHT] or event.keycode in [KEY_D, KEY_RIGHT]:
			_move_focus(1)
			get_viewport().set_input_as_handled()
			return
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] \
				or event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] \
				or event.is_action_pressed("ui_accept"):
			_pick(_focused)
			get_viewport().set_input_as_handled()
			return
	elif event is InputEventJoypadButton:
		_set_pad(true)
		if event.button_index == JOY_BUTTON_DPAD_LEFT:
			_move_focus(-1)
			get_viewport().set_input_as_handled()
			return
		if event.button_index == JOY_BUTTON_DPAD_RIGHT:
			_move_focus(1)
			get_viewport().set_input_as_handled()
			return
		if event.button_index == JOY_BUTTON_DPAD_UP:
			_set_focus(1, true)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("ui_accept") or event.button_index == JOY_BUTTON_A:
			_pick(_focused)
			get_viewport().set_input_as_handled()
			return


# ------------------------------------------------------------------ inner widgets
class _VisorBackdrop extends Control:
	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, RunTheme.VISOR_SCRIM)
		# Soft top and bottom visor framing rails (no opaque center box!).
		RunTheme.draw_visor_rails(self, rect, RunTheme.AMBER, 34.0, 26.0, 26.0)


class _WeaponBay extends PanelContainer:
	var index := 0
	var kit_id := ""
	var key_glyph := "1"
	var turntable: GunTurntable

	var _focused := false
	var _confirmed := false
	var _role_label: Label
	var _name_label: Label
	var _trait_label: Label
	var _status_label: Label

	func _init(idx: int, id: String, maxima: Dictionary) -> void:
		index = idx
		kit_id = id
		key_glyph = str(idx + 1)
		var pad := StyleBoxEmpty.new()
		pad.content_margin_left = 14
		pad.content_margin_right = 14
		pad.content_margin_top = 40
		pad.content_margin_bottom = 12
		add_theme_stylebox_override("panel", pad)

		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 8)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(col)

		# 3D rotating gun model turntable.
		turntable = GunTurntable.new(id)
		turntable.custom_minimum_size = Vector2(226, 134)
		turntable.accent = RunTheme.AMBER
		col.add_child(turntable)

		# Weapon name.
		_name_label = Label.new()
		_name_label.text = ItemStatCard.display_name(id)
		_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		BroadcastUI.text(_name_label, 25, RunTheme.PAPER, 2)
		col.add_child(_name_label)

		# 4 segmented LED stat bars: DMG, ROF, RNG, MAG.
		var stats := VBoxContainer.new()
		stats.add_theme_constant_override("separation", 4)
		stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(stats)
		for spec: Array in ItemStatCard.stat_rows(id, 0, maxima):
			ItemStatCard.build_stat_row(stats, spec[0], spec[1], spec[2], spec[3], 16, 10)

		# Compact 1-line trait stamp.
		_trait_label = Label.new()
		_trait_label.text = ItemStatCard.traits(id)
		_trait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		BroadcastUI.text(_trait_label, 15, RunTheme.CYAN)
		col.add_child(_trait_label)

		var spacer := Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(spacer)

		_status_label = Label.new()
		_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		BroadcastUI.text(_status_label, 18, RunTheme.MUTED)
		col.add_child(_status_label)

	func set_state(focused: bool, confirmed: bool) -> void:
		_focused = focused
		_confirmed = confirmed
		var accent := RunTheme.AMBER if (focused or confirmed) else RunTheme.CYAN
		turntable.accent = accent
		turntable.highlighted = focused or confirmed
		_name_label.add_theme_color_override("font_color", RunTheme.AMBER if confirmed else RunTheme.PAPER)
		_trait_label.add_theme_color_override("font_color", RunTheme.AMBER if confirmed else (RunTheme.CYAN if focused else RunTheme.MUTED))
		if confirmed:
			_status_label.text = "LOCKED"
			_status_label.add_theme_color_override("font_color", RunTheme.AMBER)
		elif focused:
			_status_label.text = "EQUIP"
			_status_label.add_theme_color_override("font_color", RunTheme.AMBER)
		else:
			_status_label.text = "—"
			_status_label.add_theme_color_override("font_color", Color(RunTheme.MUTED, 0.45))
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var accent := RunTheme.AMBER if (_focused or _confirmed) else Color(RunTheme.CYAN, 0.85)
		var bg := Color(0.08, 0.065, 0.030, 0.88) if _confirmed else (Color(0.045, 0.068, 0.082, 0.86) if _focused else Color(0.022, 0.036, 0.048, 0.78))
		RunTheme.draw_visor_glass(self, rect, accent, _focused or _confirmed, bg, 14.0)

		# Top accent strip when active.
		if _focused or _confirmed:
			draw_rect(Rect2(2.0, 2.0, size.x - 4.0, 3.0), RunTheme.AMBER)

		# Molded keycap at top-left.
		if not key_glyph.is_empty():
			RunTheme.draw_keycap(self, Vector2(14.0, 10.0), key_glyph,
				RunTheme.AMBER if (_focused or _confirmed) else RunTheme.CYAN, 16, _focused or _confirmed)

		# Role stamp + indicator LED at top-right.
		var role := ItemStatCard.role_tag(kit_id)
		draw_string(RunTheme.FONT, Vector2(0.0, 26.0), role, HORIZONTAL_ALIGNMENT_RIGHT,
			size.x - 28.0, 16, RunTheme.AMBER if (_focused or _confirmed) else RunTheme.MUTED)
		RunTheme.draw_led(self, Vector2(size.x - 17.0, 21.0), 3.6,
			RunTheme.AMBER if (_focused or _confirmed) else RunTheme.CYAN, _focused or _confirmed)

		# Bottom indicator LED beside status word.
		if _focused or _confirmed:
			var by := size.y - 21.0
			draw_line(Vector2(20.0, by - 12.0), Vector2(size.x - 20.0, by - 12.0), Color(RunTheme.AMBER, 0.35), 1.0)
			RunTheme.draw_led(self, Vector2(size.x * 0.5 - 36.0, by), 3.2, RunTheme.AMBER, true)
