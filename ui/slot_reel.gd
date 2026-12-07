extends CanvasLayer
## Helmet-visor "Mutation Draft" overlay (node SlotReel in main.tscn): incoming
## storm threat strip, countdown gauge, and three bio-specimen cards.

const CARD_SIZE := Vector2(252, 304)
const BOTTOM_CLEAR := 142
const TOP_CLEAR := 8
const LOSER_ALPHA := 0.28

var _root: Control
var _backdrop: RunTheme.VisorBackdrop
var _stage: VBoxContainer
var _wave_label: Label
var _mode_label: Label
var _countdown_label: Label
var _timer_bar: RunTheme.SegmentedBar
var _threat_bar: _ThreatStrip
var _cards_row: HBoxContainer
var _all_owned_panel: _AllOwnedBanner
var _glyph_bar: RunTheme.KeyGlyphBar
var _cards: Array[_SpecimenCard] = []
var _card_tweens: Array[Tween] = []

var _table: MutationTable
var _focused := 0
var _winner := -1
var _card_count := 0
var _pad := false
var _stick := PackedInt32Array([0, 0])
var _interactive := false
var _closing := false
var _dismissed := true
var _claimed_cursor := false
var _clock := 0.0
var _hide_at := -1.0
var _fade_tween: Tween


func _ready() -> void:
	layer = 7
	if RunTheme.is_server_only():
		visible = false
		set_process(false)
		set_process_input(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("mutation_draft_ui")
	_table = load("res://game/mutation_table.tres")
	_pad = Settings.using_gamepad
	_build_ui()
	TouchInput.layout_changed.connect(_refresh_hints)
	_refresh_hints()
	_root.hide()
	var roll := GameManager.mutations
	if roll:
		roll.cards_dealt.connect(_on_dealt)
		roll.votes_changed.connect(_on_votes)
		roll.vote_cast.connect(_on_vote_cast)
		roll.draft_resolved.connect(_on_resolved)
		roll.mutations_changed.connect(_on_mutations_changed)
		if roll.stage == "voting":
			_on_dealt(roll.enemy_pick, roll.cards)


func _exit_tree() -> void:
	RunTheme.kill_tween(_fade_tween)
	_kill_card_tweens()
	var roll := GameManager.mutations
	if roll == null:
		return
	var pairs: Array[Callable] = [_on_dealt, _on_votes, _on_vote_cast, _on_resolved, _on_mutations_changed]
	var sigs: Array[Signal] = [roll.cards_dealt, roll.votes_changed, roll.vote_cast, roll.draft_resolved, roll.mutations_changed]
	for i: int in sigs.size():
		if sigs[i].is_connected(pairs[i]):
			sigs[i].disconnect(pairs[i])


func _build_ui() -> void:
	_root = Control.new()
	_root.process_mode = Node.PROCESS_MODE_ALWAYS
	_root.theme = BroadcastUI.theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_backdrop = RunTheme.VisorBackdrop.new(RunTheme.ACID)
	_root.add_child(_backdrop)
	var frame := MarginContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_constant_override("margin_top", TOP_CLEAR)
	frame.add_theme_constant_override("margin_bottom", BOTTOM_CLEAR)
	_root.add_child(frame)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(center)
	_stage = VBoxContainer.new()
	_stage.custom_minimum_size = Vector2(792, 0)
	_stage.add_theme_constant_override("separation", 12)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.resized.connect(func() -> void: _stage.pivot_offset = _stage.size * 0.5)
	center.add_child(_stage)
	_build_header()
	_threat_bar = _ThreatStrip.new()
	_threat_bar.custom_minimum_size = Vector2(0, 62)
	_stage.add_child(_threat_bar)
	_cards_row = HBoxContainer.new()
	_cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards_row.add_theme_constant_override("separation", 18)
	_cards_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_cards_row)
	for i: int in 3:
		var card := _SpecimenCard.new(i)
		card.custom_minimum_size = CARD_SIZE
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.resized.connect(func() -> void: card.pivot_offset = card.size * 0.5)
		card.mouse_entered.connect(_on_card_hover.bind(i))
		card.gui_input.connect(_on_card_gui_input.bind(i))
		_cards_row.add_child(card)
		_cards.append(card)
		_card_tweens.append(null)
	_all_owned_panel = _AllOwnedBanner.new()
	_all_owned_panel.custom_minimum_size = Vector2(0, 78)
	_all_owned_panel.visible = false
	_stage.add_child(_all_owned_panel)
	_glyph_bar = RunTheme.KeyGlyphBar.new()
	_glyph_bar.custom_minimum_size = Vector2(560, 28)
	_stage.add_child(_glyph_bar)


func _build_header() -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(top)
	var title := Label.new()
	title.text = "BIO-ASSAY DRAFT"
	BroadcastUI.hud_text(title, 34, RunTheme.ACID)
	top.add_child(title)
	_wave_label = Label.new()
	_wave_label.text = "// WAVE 02"
	_wave_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	BroadcastUI.hud_text(_wave_label, 20, RunTheme.CYAN)
	top.add_child(_wave_label)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(sp)
	_mode_label = Label.new()
	_mode_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	BroadcastUI.hud_text(_mode_label, 18, RunTheme.AMBER)
	top.add_child(_mode_label)
	_countdown_label = Label.new()
	_countdown_label.text = "14S"
	_countdown_label.custom_minimum_size = Vector2(56, 0)
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	BroadcastUI.hud_text(_countdown_label, 28, RunTheme.AMBER)
	top.add_child(_countdown_label)
	_timer_bar = RunTheme.SegmentedBar.new()
	_timer_bar.value = 1.0
	_timer_bar.color = RunTheme.CYAN
	_timer_bar.segments = 28
	_timer_bar.custom_minimum_size = Vector2(0, 7)
	_stage.add_child(_timer_bar)


func _refresh_hints() -> void:
	var touch := TouchInput.enabled and not _pad
	for i: int in _cards.size():
		_cards[i].key_glyph = "" if touch else (RunTheme.PAD_HINTS[i] if _pad else str(i + 1))
		_cards[i].queue_redraw()
	if _glyph_bar:
		var verb := "VOTE" if GameManager.player_count() > 1 else "DRAFT"
		_glyph_bar.items = [["TAP", verb, RunTheme.ACID]] if touch else (
			[["D-PAD", verb, RunTheme.AMBER], ["STICK", "BROWSE", RunTheme.CYAN], ["A", "LOCK", RunTheme.ACID]] if _pad else
			[["1-3", verb, RunTheme.AMBER], ["A / D", "BROWSE", RunTheme.CYAN], ["ENTER", "LOCK", RunTheme.ACID]])


func _apply_card_styles() -> void:
	var roll := GameManager.mutations
	var lp: int = roll.local_pick if roll else -1
	var resolved := _winner >= 0 or (roll != null and str(roll.stage) == "result")
	var multi := GameManager.player_count() > 1
	for i: int in _card_count:
		_cards[i].set_state(not resolved and i == _focused, not resolved and i == lp, resolved and i == _winner, resolved and i != _winner, multi)


func _card_alpha(i: int) -> float:
	return LOSER_ALPHA if _winner >= 0 and i != _winner else 1.0


func _card_scale(i: int) -> Vector2:
	var lp: int = GameManager.mutations.local_pick if GameManager.mutations else -1
	var lifted := _winner < 0 and (i == _focused or i == lp)
	return Vector2.ONE * (1.03 if lifted and not Settings.reduced_flash else 1.0)


func _settle_cards() -> void:
	_kill_card_tweens()
	for i: int in _card_count:
		_cards[i].pivot_offset = _cards[i].size * 0.5
		_cards[i].modulate.a = _card_alpha(i)
		_cards[i].scale = _card_scale(i)


func _animate_card_focus() -> void:
	if Settings.reduced_flash:
		_settle_cards()
		return
	for i: int in _card_count:
		RunTheme.kill_tween(_card_tweens[i])
		var card := _cards[i]
		card.pivot_offset = card.size * 0.5
		var tw := card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
		_card_tweens[i] = tw
		tw.tween_property(card, "modulate:a", _card_alpha(i), 0.1)
		tw.tween_property(card, "scale", _card_scale(i), 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _kill_card_tweens() -> void:
	for i: int in _card_tweens.size():
		RunTheme.kill_tween(_card_tweens[i])
		_card_tweens[i] = null


func _set_interactive(enabled: bool) -> void:
	if _interactive == enabled:
		return
	_interactive = enabled
	var mode := Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	_root.mouse_filter = mode
	_backdrop.mouse_filter = mode
	for i: int in _cards.size():
		_cards[i].mouse_filter = mode if (enabled and i < _card_count) else Control.MOUSE_FILTER_IGNORE


func _menu_on_top() -> bool:
	return not MenuState.stack.is_empty() or get_tree().paused or GameManager.awaiting_tape_choice or GameManager.finished


func _reveal_root(animate_deal := false) -> void:
	RunTheme.kill_tween(_fade_tween)
	_stage.scale = Vector2.ONE * RunTheme.card_scale_for(_root.get_viewport_rect().size.x)
	_root.visible = true
	if Settings.reduced_flash or not animate_deal:
		_settle_cards()
	if Settings.reduced_flash:
		_root.modulate.a = 1.0
		return
	_root.modulate.a = 0.0
	_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(_root, "modulate:a", 1.0, 0.16)
	if animate_deal and _card_count > 0:
		_kill_card_tweens()
		for i: int in _card_count:
			var card := _cards[i]
			card.pivot_offset = card.size * 0.5
			card.modulate.a = 0.0
			card.scale = Vector2(0.08, 0.94)
			var tw := card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_card_tweens[i] = tw
			tw.tween_interval(0.065 * float(i))
			tw.tween_callback(func() -> void: Sound.play("ui_tick", -12.0, 0.95 + 0.08 * float(i)))
			tw.set_parallel(true)
			tw.tween_property(card, "modulate:a", 1.0, 0.14)
			tw.tween_property(card, "scale", Vector2.ONE * (1.03 if i == _focused else 1.0), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _close_immediate(restore_mouse: bool) -> void:
	RunTheme.kill_tween(_fade_tween)
	_kill_card_tweens()
	_closing = false
	_dismissed = true
	_hide_at = -1.0
	_set_interactive(false)
	_root.hide()
	if restore_mouse:
		_restore_mouse_capture()
	else:
		_claimed_cursor = false


func _begin_fade_out() -> void:
	_dismissed = true
	if _closing or not _root.visible:
		_restore_mouse_capture()
		return
	_closing = true
	_hide_at = -1.0
	_set_interactive(false)
	_restore_mouse_capture()
	RunTheme.kill_tween(_fade_tween)
	if Settings.reduced_flash:
		_closing = false
		_root.hide()
		return
	_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(_root, "modulate:a", 0.0, 0.22)
	_fade_tween.tween_callback(func() -> void:
		_closing = false
		_root.hide())


func _restore_mouse_capture() -> void:
	if RunTheme.is_server_only() or not _claimed_cursor:
		return
	_claimed_cursor = false
	if not _menu_on_top() and not InventoryMenu.is_open() and GameManager.run_active:
		TouchInput.capture_pointer()


func _populate_threat_banner(enemy: String) -> void:
	var entry: MutationData = _table.get_entry(enemy) if _table else null
	var mod := WeatherManager.wave_modifier()
	var fc := str(WeatherManager.WavePlan.FORECAST[mod]) if WeatherManager.WavePlan.FORECAST.has(mod) else "STORM FORECAST"
	if entry != null:
		_threat_bar.visible = true
		_threat_bar.set_threat(entry.id, entry.display_name.to_upper(), fc, PackedStringArray(MutationGlyphs.enemy_tags(entry.id)), entry.color)
	elif not mod.is_empty():
		_threat_bar.visible = true
		_threat_bar.set_threat("weather", fc, mod, PackedStringArray(), RunTheme.DANGER)
	else:
		_threat_bar.visible = false


func _on_dealt(enemy: String, cards: Array) -> void:
	if RunTheme.is_server_only():
		return
	RunTheme.kill_tween(_fade_tween)
	_kill_card_tweens()
	_set_interactive(false)
	_closing = false
	_dismissed = false
	_hide_at = -1.0
	_winner = -1
	_stick[0] = 0
	_card_count = mini(cards.size(), _cards.size())
	_focused = 0
	_wave_label.text = "// WAVE %02d" % maxi(1, WeatherManager.wave)
	_mode_label.text = "SQUAD VOTE" if GameManager.player_count() > 1 and _card_count > 0 else ""
	_populate_threat_banner(enemy)
	_cards_row.visible = _card_count > 0
	_all_owned_panel.visible = _card_count == 0
	_glyph_bar.visible = _card_count > 0
	_countdown_label.visible = _card_count > 0
	_countdown_label.add_theme_color_override("font_color", RunTheme.CYAN)
	_timer_bar.value = 1.0
	_timer_bar.color = RunTheme.CYAN
	for i: int in _cards.size():
		_cards[i].visible = i < _card_count
		_cards[i].modulate.a = 1.0
		_cards[i].scale = Vector2.ONE
		if i < _card_count:
			var cid := str(cards[i])
			var info: Dictionary = GameManager.PLAYER_MUTATIONS[cid] if GameManager.PLAYER_MUTATIONS.has(cid) else {}
			var col: Color = info["color"] if info.has("color") else RunTheme.ACID
			_cards[i].set_mutation(cid, str(info["name"] if info.has("name") else cid).to_upper(), str(info["desc"] if info.has("desc") else ""), col)
	_pad = Settings.using_gamepad
	_refresh_hints()
	_on_votes(GameManager.mutations.vote_counts)
	_apply_card_styles()
	_update_countdown(GameManager.mutations)
	if not _menu_on_top():
		_reveal_root(true)
		_set_interactive(_card_count > 0)
		if _card_count > 0 and not InventoryMenu.is_open():
			_claimed_cursor = true
			TouchInput.release_pointer()
	else:
		_root.hide()
	Sound.play("reel_land", -10.0, 1.2)


func _on_votes(counts: Array) -> void:
	var multi := GameManager.player_count() > 1
	for i: int in _cards.size():
		var n := int(counts[i]) if i < counts.size() else 0
		_cards[i].set_votes(n if (multi and i < _card_count) else 0)


func _on_vote_cast(index: int) -> void:
	if index < 0 or index >= _card_count:
		return
	_focused = index
	_apply_card_styles()
	Sound.play("ui_click")
	_animate_card_focus()


func _on_resolved(index: int) -> void:
	_winner = index
	_set_interactive(false)
	_apply_card_styles()
	if _card_count > 0:
		_mode_label.text = "LOCKED"
		_countdown_label.text = "OK"
		_countdown_label.add_theme_color_override("font_color", RunTheme.AMBER)
		_timer_bar.color = RunTheme.AMBER
		_timer_bar.value = 1.0
	_kill_card_tweens()
	for i: int in _card_count:
		_cards[i].modulate.a = 1.0 if i == index else LOSER_ALPHA
		_cards[i].scale = Vector2.ONE
		if i == index and not Settings.reduced_flash:
			_cards[i].pivot_offset = _cards[i].size * 0.5
			var tw := _cards[i].create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_card_tweens[i] = tw
			tw.tween_property(_cards[i], "scale", Vector2.ONE * 1.06, 0.11)
			tw.tween_property(_cards[i], "scale", Vector2.ONE * 1.02, 0.15)
	Sound.play("reel_land")
	_hide_at = _clock + (maxf(GameManager.mutations.RESULT_TIME - 0.35, 1.4) if _card_count > 0 else 1.25)


func _on_mutations_changed(active: Array) -> void:
	if active.is_empty() and GameManager.mutations != null and GameManager.mutations.stage == "":
		_close_immediate(_claimed_cursor)


func _update_countdown(roll: Node) -> void:
	if roll == null or roll.stage != "voting":
		return
	var total: float = roll.DRAFT_TIME if _card_count > 0 else 1.5
	_timer_bar.value = clampf(roll.time_left / maxf(total, 0.01), 0.0, 1.0)
	if _card_count > 0:
		var secs := ceili(roll.time_left)
		_countdown_label.text = "%02dS" % secs
		_countdown_label.add_theme_color_override("font_color", RunTheme.DANGER if secs <= 4 else RunTheme.AMBER)
		_timer_bar.color = RunTheme.DANGER if secs <= 4 else RunTheme.CYAN


func _process(delta: float) -> void:
	if not get_tree().paused:
		_clock += delta
	if _pad != Settings.using_gamepad:
		_set_pad(Settings.using_gamepad)
	var roll := GameManager.mutations
	if roll == null:
		return
	var menu_up := _menu_on_top()
	if _closing:
		if menu_up:
			_close_immediate(false)
		return
	if roll.stage == "":
		if _root.visible:
			if menu_up:
				_close_immediate(false)
			else:
				_begin_fade_out()
		elif _claimed_cursor:
			if menu_up:
				_claimed_cursor = false
			else:
				_restore_mouse_capture()
		return
	if _dismissed:
		return
	if menu_up:
		if _root.visible or _interactive:
			RunTheme.kill_tween(_fade_tween)
			_set_interactive(false)
			_root.hide()
		return
	if not _root.visible:
		_reveal_root(false)
		_refresh_hints()
		_apply_card_styles()
	if not Settings.reduced_flash:
		for i: int in _card_count:
			_cards[i].tick_anim(delta)
	_tick_stage(roll)


func _tick_stage(roll: Node) -> void:
	if roll.stage == "voting":
		_update_countdown(roll)
		_set_interactive(_card_count > 0)
		if _card_count > 0 and not InventoryMenu.is_open():
			_claimed_cursor = true
			if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
				TouchInput.release_pointer()
	elif roll.stage == "result":
		_set_interactive(false)
		if _hide_at > 0.0 and _clock >= _hide_at:
			_begin_fade_out()


func _set_pad(is_pad: bool) -> void:
	if _pad != is_pad:
		_pad = is_pad
		_refresh_hints()
		if _card_count > 0:
			_apply_card_styles()


func _set_focus(index: int, play_sound: bool) -> void:
	if _card_count <= 0:
		return
	var clamped := clampi(index, 0, _card_count - 1)
	var changed := clamped != _focused
	_focused = clamped
	_apply_card_styles()
	_animate_card_focus()
	if play_sound and changed:
		Sound.ui_focus()


func _vote_card(index: int) -> void:
	var roll := GameManager.mutations
	if _interactive and not _closing and index >= 0 and index < _card_count and roll != null and roll.stage == "voting":
		_focused = index
		roll.vote(index)


func _on_card_hover(index: int) -> void:
	if _interactive and not _closing and index >= 0 and index < _card_count:
		_set_pad(false)
		_set_focus(index, true)


func _on_card_gui_input(event: InputEvent, index: int) -> void:
	if _interactive and not _closing and index >= 0 and index < _card_count and event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
		_cards[index].accept_event()
		_vote_card(index)


func _input(event: InputEvent) -> void:
	var roll := GameManager.mutations
	if not _root.visible or not _interactive or _closing or _card_count <= 0 or roll == null or roll.stage != "voting" or _menu_on_top() or InventoryMenu.is_open():
		return
	var cmd := RunTheme.decode_card_input(event, _stick, true)
	if _stick[1] != 0:
		_set_pad(_stick[1] > 0)
	if cmd.x == 0:
		return
	match cmd.x:
		1:
			if cmd.y < _card_count:
				_vote_card(cmd.y)
		2:
			if _card_count > 1:
				_set_focus(posmod(_focused + cmd.y, _card_count), true)
		3: _vote_card(_focused)
	get_viewport().set_input_as_handled()


class _ThreatStrip extends Control:
	var _icon := GameIcon.new()
	var _title := ""
	var _forecast := ""
	var _tags := PackedStringArray()
	var _color := RunTheme.DANGER

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon.custom_minimum_size = Vector2(34, 34)
		_icon.position = Vector2(18, 16)
		_icon.size = Vector2(34, 34)
		add_child(_icon)

	func set_threat(kind: String, title: String, forecast: String, tags: PackedStringArray, color: Color) -> void:
		_icon.kind = kind
		_icon.color = color
		_title = title
		_forecast = forecast
		_tags = tags
		_color = color
		queue_redraw()

	func _draw() -> void:
		RunTheme.draw_visor_glass(self, Rect2(Vector2.ZERO, size), RunTheme.DANGER, true, Color(0.11, 0.028, 0.042, 0.84), 10.0)
		RunTheme.draw_hazard_stripe(self, Rect2(2.0, 2.0, size.x - 4.0, 5.0), Color(RunTheme.DANGER, 0.55), Color(0.04, 0.02, 0.03, 0.9), 14.0)
		draw_rect(Rect2(11.0, 12.0, 48.0, 42.0), Color(0.03, 0.015, 0.022, 0.9))
		draw_rect(Rect2(11.0, 12.0, 48.0, 42.0), Color(_color, 0.55), false, 1.0)
		draw_string(RunTheme.FONT, Vector2(70.0, 27.0), "STORM THREAT // " + _forecast, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, RunTheme.DANGER)
		draw_string(RunTheme.FONT, Vector2(70.0, 51.0), _title, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, RunTheme.PAPER)
		var rx := size.x - 14.0
		for i: int in range(_tags.size() - 1, -1, -1):
			var tw := RunTheme.FONT.get_string_size(_tags[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 16.0
			var tr := Rect2(rx - tw, 21.0, tw, 26.0)
			draw_rect(tr, Color(RunTheme.DANGER, 0.16))
			draw_rect(tr, Color(_color, 0.65), false, 1.0)
			draw_string(RunTheme.FONT, Vector2(tr.position.x, tr.position.y + 19.0), _tags[i], HORIZONTAL_ALIGNMENT_CENTER, tw, 17, RunTheme.PAPER)
			rx -= tw + 8.0


class _AllOwnedBanner extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		RunTheme.draw_visor_glass(self, Rect2(Vector2.ZERO, size), RunTheme.ACID, true, Color(0.03, 0.07, 0.05, 0.84), 12.0)
		draw_string(RunTheme.FONT, Vector2(0, 36.0), "ALL BIO-SPECIMENS ACTIVE", HORIZONTAL_ALIGNMENT_CENTER, size.x, 28, RunTheme.ACID)
		draw_string(RunTheme.FONT, Vector2(0, 60.0), "STANDBY FOR STORMFRONT", HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, RunTheme.MUTED)


class _SpecimenCard extends Control:
	var index := 0
	var key_glyph := "1"
	var card_id := ""
	var _name := ""
	var _accent := RunTheme.ACID
	var _deltas: Array = []
	var _votes := 0
	var _focused := false
	var _voted := false
	var _winner := false
	var _loser := false
	var _multi := false
	var _anim_t := 0.0
	var _icon := GameIcon.new()

	func _init(idx: int) -> void:
		index = idx
		key_glyph = str(idx + 1)
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_icon)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			_icon.position = Vector2((size.x - 54.0) * 0.5, 60.0)
			_icon.size = Vector2(54.0, 54.0)

	func set_mutation(id: String, display_name: String, description: String, color: Color) -> void:
		card_id = id
		_name = display_name
		_accent = color
		_deltas = MutationGlyphs.player_deltas(id)
		_icon.kind = id
		_icon.color = color
		tooltip_text = description
		queue_redraw()

	func set_votes(count: int) -> void:
		if _votes != count:
			_votes = count
			queue_redraw()

	func set_state(focused: bool, voted: bool, winner: bool, loser: bool, multi: bool) -> void:
		_focused = focused
		_voted = voted
		_winner = winner
		_loser = loser
		_multi = multi
		_icon.color = RunTheme.AMBER if winner else _accent
		queue_redraw()

	func tick_anim(delta: float) -> void:
		if _focused or _voted or _winner:
			_anim_t += delta
			queue_redraw()

	func _draw() -> void:
		var active := _focused or _voted or _winner
		var fc := RunTheme.AMBER if _winner else (RunTheme.CYAN if _voted else (_accent if _focused else Color(_accent, 0.86)))
		var bg := Color(0.085, 0.068, 0.028, 0.95) if _winner else (Color(0.032, 0.068, 0.082, 0.95) if _voted else (Color(0.038, 0.058, 0.072, 0.94) if _focused else Color(0.020, 0.034, 0.046, 0.92)))
		RunTheme.draw_visor_glass(self, Rect2(Vector2.ZERO, size), fc, active, bg, 14.0)
		if active:
			draw_rect(Rect2(2.0, 2.0, size.x - 4.0, 3.0), fc)
		if not key_glyph.is_empty():
			RunTheme.draw_keycap(self, Vector2(14.0, 10.0), key_glyph, fc, 16, active)
		if _votes > 0:
			var pr := Rect2(size.x - 66.0, 11.0, 54.0, 22.0)
			draw_rect(pr, Color(RunTheme.CYAN, 0.22))
			draw_rect(pr, RunTheme.CYAN, false, 1.2)
			for p: int in mini(_votes, 4):
				RunTheme.draw_led(self, Vector2(pr.position.x + 10.0 + float(p) * 10.0, pr.get_center().y), 2.8, RunTheme.CYAN, true)
			if _votes > 1:
				draw_string(RunTheme.FONT, Vector2(pr.position.x, pr.position.y + 17.0), str(_votes), HORIZONTAL_ALIGNMENT_RIGHT, 49.0, 16, RunTheme.PAPER)
		else:
			draw_string(RunTheme.FONT, Vector2(0.0, 26.0), MutationGlyphs.player_code(card_id), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 14.0, 15, Color(fc, 0.8))
		var c := Vector2(size.x * 0.5, 87.0)
		draw_circle(c, 44.0, Color(0.014, 0.024, 0.034, 0.90))
		draw_arc(c, 44.0, 0.0, TAU, 36, Color(fc, 0.62 if active else 0.28), 1.6)
		draw_arc(c, 35.0, 0.0, TAU, 28, Color(fc, 0.20), 1.0)
		var rot := _anim_t * 1.1 if active else 0.0
		for t: int in 4:
			var d := Vector2.from_angle(rot + float(t) * PI * 0.5)
			draw_line(c + d * 41.0, c + d * 49.0, Color(fc, 0.85 if active else 0.35), 1.8)
		draw_string(RunTheme.FONT, Vector2(8.0, 160.0), _name, HORIZONTAL_ALIGNMENT_CENTER, size.x - 16.0, 25, RunTheme.AMBER if _winner else _accent)
		draw_line(Vector2(20.0, 169.0), Vector2(size.x - 20.0, 169.0), Color(fc, 0.32), 1.0)
		for i: int in mini(_deltas.size(), 2):
			MutationGlyphs.draw_delta_row(self, Rect2(14.0, 178.0 + float(i) * 41.0, size.x - 28.0, 35.0), _deltas[i], fc if _winner else _accent, false)
		var fy := size.y - 16.0
		var tag := "LOCKED" if _winner else (("VOTED" if _multi else "LOCKED") if _voted else ("SELECT" if (_focused and not _loser) else ""))
		if not tag.is_empty():
			var tc := RunTheme.AMBER if _winner else (RunTheme.CYAN if _voted else fc)
			RunTheme.draw_led(self, Vector2(c.x - 38.0, fy - 5.0), 3.2, tc, true)
			draw_string(RunTheme.FONT, Vector2(0.0, fy), tag, HORIZONTAL_ALIGNMENT_CENTER, size.x, 19, tc)
		else:
			draw_line(Vector2(c.x - 18.0, fy - 5.0), Vector2(c.x + 18.0, fy - 5.0), Color(RunTheme.MUTED, 0.28), 1.5)
