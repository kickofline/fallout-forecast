extends Control
## Helmet-visor "Field Issue" weapon requisition: three floating visor weapon
## bays with live 3D rotating gun turntables and segmented LED stat bars.

const BAY_SIZE := Vector2(256, 368)

var loot: RunLoot

var _backdrop: RunTheme.VisorBackdrop
var _stage: VBoxContainer
var _warn_pill: PanelContainer
var _bays: Array[_WeaponBay] = []
var _bay_tweens: Array[Tween] = []
var _glyph_bar: RunTheme.KeyGlyphBar

var _focused := 0
var _pad := false
var _stick := PackedInt32Array([0, 0])
var _overlay_active := false
var _closing := false
var _clock := 0.0
var _pending_until := -1.0
var _fade_tween: Tween


func _ready() -> void:
	if RunTheme.is_server_only():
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
	RunTheme.kill_tween(_fade_tween)
	for t: Tween in _bay_tweens:
		RunTheme.kill_tween(t)


func _build_ui() -> void:
	_backdrop = RunTheme.VisorBackdrop.new(RunTheme.AMBER)
	add_child(_backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_stage = VBoxContainer.new()
	_stage.add_theme_constant_override("separation", 14)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.resized.connect(func() -> void: _stage.pivot_offset = _stage.size * 0.5)
	center.add_child(_stage)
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
	_warn_pill = PanelContainer.new()
	_warn_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_warn_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warn_pill.add_theme_stylebox_override("panel", ItemStatCard.badge_style(RunTheme.AMBER))
	_warn_pill.visible = false
	_stage.add_child(_warn_pill)
	_warn_pill.add_child(FrontEndTheme.label("FREE A SLOT TO CLAIM", 18, RunTheme.AMBER, 0))
	var kits := PackedStringArray(RunLoot.STARTER_KITS)
	var maxima := ItemStatCard.gun_maxima(kits, 0)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(row)
	for i: int in kits.size():
		var bay := _WeaponBay.new(i, kits[i], maxima)
		bay.custom_minimum_size = BAY_SIZE
		bay.focus_mode = Control.FOCUS_NONE
		bay.mouse_filter = Control.MOUSE_FILTER_STOP
		bay.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		bay.resized.connect(func() -> void: bay.pivot_offset = bay.size * 0.5)
		bay.mouse_entered.connect(_on_bay_hover.bind(i))
		bay.gui_input.connect(_on_bay_gui_input.bind(i))
		row.add_child(bay)
		_bays.append(bay)
		_bay_tweens.append(null)
	_glyph_bar = RunTheme.KeyGlyphBar.new()
	_glyph_bar.custom_minimum_size = Vector2(560, 28)
	_stage.add_child(_glyph_bar)


func _refresh_hints() -> void:
	var touch := TouchInput.enabled and not _pad
	for i: int in _bays.size():
		_bays[i].key_glyph = "" if touch else (RunTheme.PAD_HINTS[i] if _pad else str(i + 1))
		_bays[i].queue_redraw()
	if _glyph_bar:
		_glyph_bar.items = [["TAP", "EQUIP", RunTheme.AMBER]] if touch else (
			[["D-PAD", "BROWSE", RunTheme.CYAN], ["A", "EQUIP", RunTheme.AMBER]] if _pad else
			[["1-3", "PICK", RunTheme.AMBER], ["A / D", "BROWSE", RunTheme.CYAN], ["ENTER", "EQUIP", RunTheme.AMBER]])


func _apply_bay_styles(confirmed_idx: int) -> void:
	for i: int in _bays.size():
		_bays[i].set_state(i == _focused and confirmed_idx < 0, i == confirmed_idx)


func _animate_bay_focus() -> void:
	if Settings.reduced_flash:
		for bay: _WeaponBay in _bays:
			bay.scale = Vector2.ONE
			bay.modulate.a = 1.0
		return
	for i: int in _bays.size():
		RunTheme.kill_tween(_bay_tweens[i])
		var bay := _bays[i]
		bay.pivot_offset = bay.size * 0.5
		var tw := bay.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
		_bay_tweens[i] = tw
		# Focus changes can interrupt the open fade-in, so finish it here too.
		tw.tween_property(bay, "modulate:a", 1.0, 0.12)
		tw.tween_property(bay, "scale", Vector2.ONE * (1.03 if i == _focused else 1.0), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _set_turntables_active(on: bool) -> void:
	for bay: _WeaponBay in _bays:
		bay.turntable.set_active(on)


func _set_interactive(enabled: bool) -> void:
	var mode := Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	mouse_filter = mode
	_backdrop.mouse_filter = mode
	for bay: _WeaponBay in _bays:
		bay.mouse_filter = mode


func _should_show() -> bool:
	if RunTheme.is_server_only() or loot == null or _closing or (_pending_until > 0.0 and _clock < _pending_until):
		return false
	if not loot.starter_available() or not MenuState.stack.is_empty() or get_tree().paused \
			or GameManager.finished or GameManager.is_voting() or GameManager.awaiting_tape_choice:
		return false
	var player := get_tree().get_first_node_in_group("local_player") as Player
	return player != null and player.state == "ok"


func _open_overlay() -> void:
	RunTheme.kill_tween(_fade_tween)
	_overlay_active = true
	_stick[0] = 0
	_apply_bay_styles(-1)
	_set_interactive(true)
	_set_turntables_active(true)
	_stage.scale = Vector2.ONE * RunTheme.card_scale_for(get_viewport_rect().size.x)
	visible = true
	if Settings.reduced_flash:
		modulate.a = 1.0
		for bay: _WeaponBay in _bays:
			bay.modulate.a = 1.0
			bay.scale = Vector2.ONE
	else:
		modulate.a = 0.0
		_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_fade_tween.tween_property(self, "modulate:a", 1.0, 0.16)
		for i: int in _bays.size():
			var bay := _bays[i]
			bay.modulate.a = 0.0
			bay.scale = Vector2(0.92, 0.92)
			var tw := bay.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_bay_tweens[i] = tw
			tw.tween_interval(0.045 * float(i))
			tw.set_parallel(true)
			tw.tween_property(bay, "modulate:a", 1.0, 0.16)
			tw.tween_property(bay, "scale", Vector2.ONE * (1.03 if i == _focused else 1.0), 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		Sound.play("ui_tick", -10.0, 1.05)
	if MenuState.stack.is_empty() and not get_tree().paused:
		TouchInput.release_pointer()


func _close_overlay_immediate(restore_mouse: bool) -> void:
	RunTheme.kill_tween(_fade_tween)
	_overlay_active = false
	_closing = false
	_set_interactive(false)
	_set_turntables_active(false)
	hide()
	if restore_mouse and not RunTheme.is_server_only() and MenuState.stack.is_empty() and not get_tree().paused and not GameManager.finished:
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
	if _should_show():
		if not _overlay_active:
			_open_overlay()
		elif MenuState.stack.is_empty() and not get_tree().paused and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			TouchInput.release_pointer()
		_warn_pill.visible = not _can_claim_now()
	elif _overlay_active:
		_close_overlay_immediate(MenuState.stack.is_empty() and not get_tree().paused)


func _can_claim_now() -> bool:
	if loot == null or not loot.starter_available():
		return false
	var player := get_tree().get_first_node_in_group("local_player") as Player
	var inv := RunLoot.holder(player) if player != null and player.state == "ok" else null
	if inv == null or not inv.can_act():
		return false
	return inv.slots[0] == null or inv.slots[0].id == "service_revolver" or inv.slots.has(null)


func _set_focus(index: int, play_sound: bool) -> void:
	var clamped := clampi(index, 0, _bays.size() - 1)
	var changed := clamped != _focused
	_focused = clamped
	_apply_bay_styles(-1)
	_animate_bay_focus()
	if play_sound and changed:
		Sound.ui_focus()


func _on_bay_hover(index: int) -> void:
	if _overlay_active and not _closing:
		if _pad:
			_pad = false
			_refresh_hints()
		_set_focus(index, true)


func _on_bay_gui_input(event: InputEvent, index: int) -> void:
	if _overlay_active and not _closing and event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
		_bays[index].accept_event()
		_pick(index)


func _pick(index: int) -> void:
	if not _overlay_active or _closing or index < 0 or index >= RunLoot.STARTER_KITS.size():
		return
	if not _can_claim_now():
		_warn_pill.visible = true
		return
	_focused = index
	_closing = true
	_overlay_active = false
	_pending_until = _clock + 1.5
	_set_interactive(false)
	loot.choose_starter(index)
	Sound.play("vcr_insert")
	if not RunTheme.is_server_only() and MenuState.stack.is_empty() and not get_tree().paused and not GameManager.finished:
		TouchInput.capture_pointer()
	_apply_bay_styles(index)
	for i: int in _bays.size():
		RunTheme.kill_tween(_bay_tweens[i])
		if i == index and not Settings.reduced_flash:
			_bays[i].pivot_offset = _bays[i].size * 0.5
			_bay_tweens[i] = _bays[i].create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_bay_tweens[i].tween_property(_bays[i], "scale", Vector2.ONE * 1.06, 0.08)
		elif i != index:
			_bays[i].modulate.a = 0.28
	RunTheme.kill_tween(_fade_tween)
	if Settings.reduced_flash:
		_close_overlay_immediate(false)
		return
	_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_interval(0.08)
	_fade_tween.tween_property(self, "modulate:a", 0.0, 0.14)
	_fade_tween.tween_callback(func() -> void: _close_overlay_immediate(false))


func _input(event: InputEvent) -> void:
	if not visible or not _overlay_active or _closing or loot == null or not loot.starter_available():
		return
	if not MenuState.stack.is_empty() or get_tree().paused or GameManager.is_voting() or GameManager.awaiting_tape_choice:
		return
	var cmd := RunTheme.decode_card_input(event, _stick, false)
	if _stick[1] != 0 and _pad != (_stick[1] > 0):
		_pad = _stick[1] > 0
		_refresh_hints()
	if cmd.x == 0:
		return
	match cmd.x:
		1: _pick(cmd.y)
		2: _set_focus(posmod(_focused + cmd.y, _bays.size()), true)
		3: _pick(_focused)
		4: _set_focus(cmd.y, true)
	get_viewport().set_input_as_handled()


class _WeaponBay extends PanelContainer:
	var index := 0
	var kit_id := ""
	var key_glyph := "1"
	var turntable: GunTurntable
	var _focused := false
	var _confirmed := false
	var _name_label: Label
	var _trait_label: Label
	var _status_label: Label

	func _init(idx: int, id: String, maxima: ItemStatCard.GunMaxima) -> void:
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
		turntable = GunTurntable.new(id)
		turntable.custom_minimum_size = Vector2(226, 134)
		turntable.accent = RunTheme.AMBER
		col.add_child(turntable)
		_name_label = FrontEndTheme.label(ItemStatCard.display_name(id), 25, RunTheme.PAPER, 2)
		_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(_name_label)
		var stats := VBoxContainer.new()
		stats.add_theme_constant_override("separation", 4)
		stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(stats)
		for spec: ItemStatCard.StatSpec in ItemStatCard.stat_rows(id, 0, {}, maxima):
			ItemStatCard.build_stat_row(stats, spec, 16, 10)
		_trait_label = FrontEndTheme.label(ItemStatCard.traits(id), 15, RunTheme.CYAN, 0)
		_trait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(_trait_label)
		var sp := Control.new()
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(sp)
		_status_label = FrontEndTheme.label("", 18, RunTheme.MUTED, 0)
		_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(_status_label)

	func set_state(focused: bool, confirmed: bool) -> void:
		_focused = focused
		_confirmed = confirmed
		var hot := focused or confirmed
		turntable.accent = RunTheme.AMBER if hot else RunTheme.CYAN
		turntable.highlighted = hot
		_name_label.add_theme_color_override("font_color", RunTheme.AMBER if confirmed else RunTheme.PAPER)
		_trait_label.add_theme_color_override("font_color", RunTheme.AMBER if confirmed else (RunTheme.CYAN if focused else RunTheme.MUTED))
		_status_label.text = "LOCKED" if confirmed else ("EQUIP" if focused else "—")
		_status_label.add_theme_color_override("font_color", RunTheme.AMBER if hot else Color(RunTheme.MUTED, 0.45))
		queue_redraw()

	func _draw() -> void:
		var hot := _focused or _confirmed
		var accent := RunTheme.AMBER if hot else Color(RunTheme.CYAN, 0.85)
		var bg := Color(0.08, 0.065, 0.030, 0.88) if _confirmed else (Color(0.045, 0.068, 0.082, 0.86) if _focused else Color(0.022, 0.036, 0.048, 0.78))
		RunTheme.draw_visor_glass(self, Rect2(Vector2.ZERO, size), accent, hot, bg, 14.0)
		if hot:
			draw_rect(Rect2(2.0, 2.0, size.x - 4.0, 3.0), RunTheme.AMBER)
		if not key_glyph.is_empty():
			RunTheme.draw_keycap(self, Vector2(14.0, 10.0), key_glyph, RunTheme.AMBER if hot else RunTheme.CYAN, 16, hot)
		draw_string(RunTheme.FONT, Vector2(0.0, 26.0), ItemStatCard.role_tag(kit_id), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 28.0, 16, RunTheme.AMBER if hot else RunTheme.MUTED)
		RunTheme.draw_led(self, Vector2(size.x - 17.0, 21.0), 3.6, RunTheme.AMBER if hot else RunTheme.CYAN, hot)
		if hot:
			var by := size.y - 21.0
			draw_line(Vector2(20.0, by - 12.0), Vector2(size.x - 20.0, by - 12.0), Color(RunTheme.AMBER, 0.35), 1.0)
			RunTheme.draw_led(self, Vector2(size.x * 0.5 - 36.0, by), 3.2, RunTheme.AMBER, true)
