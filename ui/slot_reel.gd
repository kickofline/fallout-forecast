extends CanvasLayer
## Helmet-visor "Mutation Draft" overlay (node is still named SlotReel in
## main.tscn). Displays the incoming storm threat strip + countdown gauge at
## top and three physical bio-specimen cards floating directly over the visor.
##
## Show, don't tell: each card communicates via a large illuminated emblem,
## specimen code, short name, and two directional stat-delta gauge bars — no
## paragraph text or repetitive per-card instructions.
##
## Preserves all input & co-op voting paths: 1/2/3 & numpad, A/D or arrows +
## Enter/Space, mouse hover/click, gamepad D-pad/stick/A, touch tap, vote
## tally display, all-owned fallback, and clean Pause/DevMenu yielding.

const KEYS := [KEY_1, KEY_2, KEY_3]
const KP_KEYS := [KEY_KP_1, KEY_KP_2, KEY_KP_3]
const PAD_HINTS := ["◀", "▲", "▶"]
const CARD_SIZE := Vector2(252, 304)
## Bottom band kept clear for the dispatcher caption (its panel sits 102-134 px
## above the bottom edge) and the HUD under it.
const BOTTOM_CLEAR := 142
const TOP_CLEAR := 8
## Alpha of the cards that lost the draft while the result shows.
const LOSER_ALPHA := 0.28

var _root: Control
var _backdrop: _DraftBackdrop
var _stage: Control
var _wave_label: Label
var _mode_label: Label
var _countdown_label: Label
var _timer_bar: RunTheme.SegmentedBar

var _threat_bar: _ThreatStrip
var _cards_row: HBoxContainer
var _all_owned_panel: _AllOwnedBanner
var _glyph_bar: RunTheme.KeyGlyphBar

var _cards: Array[_SpecimenCard] = []
var _card_tweens: Array = []

var _table: MutationTable
var _focused := 0
var _winner := -1
var _card_count := 0
var _pad := false
var _stick_dir := 0
var _interactive := false
var _closing := false
var _dismissed := true
var _claimed_cursor := false
var _clock := 0.0
var _hide_at := -1.0
var _fade_tween: Tween


func _ready() -> void:
	layer = 7
	if _is_server_only():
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
	_kill_fade_tween()
	_kill_card_tweens()
	var roll := GameManager.mutations
	if roll == null:
		return
	for pair in [
		[roll.cards_dealt, _on_dealt],
		[roll.votes_changed, _on_votes],
		[roll.vote_cast, _on_vote_cast],
		[roll.draft_resolved, _on_resolved],
		[roll.mutations_changed, _on_mutations_changed],
	]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])


func _is_server_only() -> bool:
	return Net.dedicated or DisplayServer.get_name() == "headless"


# ------------------------------------------------------------------ layout
func _build_ui() -> void:
	_root = Control.new()
	_root.process_mode = Node.PROCESS_MODE_ALWAYS
	_root.theme = BroadcastUI.theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_backdrop = _DraftBackdrop.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_backdrop)

	# The draft lives above the bottom band so its footer never sits under the
	# dispatcher's caption.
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
	_stage.resized.connect(func(): _stage.pivot_offset = _stage.size * 0.5)
	center.add_child(_stage)

	# Top visor instrument header: BIO-DRAFT title + Wave + Countdown.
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

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(spacer)

	_mode_label = Label.new()
	_mode_label.text = ""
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

	# Segmented countdown depletion bar.
	_timer_bar = RunTheme.SegmentedBar.new()
	_timer_bar.max_value = 1.0
	_timer_bar.value = 1.0
	_timer_bar.color = RunTheme.CYAN
	_timer_bar.segments = 28
	_timer_bar.custom_minimum_size = Vector2(0, 7)
	_stage.add_child(_timer_bar)

	# Incoming Enemy Threat instrument strip (compact hazard-striped readout).
	_threat_bar = _ThreatStrip.new()
	_threat_bar.custom_minimum_size = Vector2(0, 62)
	_stage.add_child(_threat_bar)

	# Three side-by-side Bio-Specimen cards.
	_cards_row = HBoxContainer.new()
	_cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards_row.add_theme_constant_override("separation", 18)
	_cards_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_cards_row)

	for i in 3:
		var card := _SpecimenCard.new(i)
		card.custom_minimum_size = CARD_SIZE
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.resized.connect(func(): card.pivot_offset = card.size * 0.5)
		card.mouse_entered.connect(_on_card_hover.bind(i))
		card.gui_input.connect(_on_card_gui_input.bind(i))
		_cards_row.add_child(card)
		_cards.append(card)
		_card_tweens.append(null)

	# Fallback notice when every squad mutation is already owned.
	_all_owned_panel = _AllOwnedBanner.new()
	_all_owned_panel.custom_minimum_size = Vector2(0, 78)
	_all_owned_panel.visible = false
	_stage.add_child(_all_owned_panel)

	# Molded keycap glyph footer — zero filler text.
	_glyph_bar = RunTheme.KeyGlyphBar.new()
	_glyph_bar.custom_minimum_size = Vector2(560, 28)
	_stage.add_child(_glyph_bar)


func _refresh_hints() -> void:
	var touch := TouchInput.enabled and not _pad
	for i in _cards.size():
		_cards[i].key_glyph = "" if touch else (PAD_HINTS[i] if _pad else str(i + 1))
		_cards[i].queue_redraw()
	if _glyph_bar:
		var verb := "VOTE" if GameManager.player_count() > 1 else "DRAFT"
		if touch:
			_glyph_bar.items = [["TAP", verb, RunTheme.ACID]]
		elif _pad:
			_glyph_bar.items = [
				["D-PAD", verb, RunTheme.AMBER],
				["STICK", "BROWSE", RunTheme.CYAN],
				["A", "LOCK", RunTheme.ACID],
			]
		else:
			_glyph_bar.items = [
				["1-3", verb, RunTheme.AMBER],
				["A / D", "BROWSE", RunTheme.CYAN],
				["ENTER", "LOCK", RunTheme.ACID],
			]


func _apply_card_styles() -> void:
	var roll := GameManager.mutations
	var local_pick: int = roll.local_pick if roll else -1
	var resolved: bool = _winner >= 0 or (roll != null and str(roll.stage) == "result")
	var multi := GameManager.player_count() > 1

	for i in _cards.size():
		if i >= _card_count:
			continue
		var is_winner := resolved and i == _winner
		var is_voted := not resolved and i == local_pick
		var is_focused := not resolved and i == _focused
		var is_loser := resolved and i != _winner
		_cards[i].set_state(is_focused, is_voted, is_winner, is_loser, multi)


## Resting opacity: every card is fully lit except the losers of a resolved draft.
func _card_alpha(i: int) -> float:
	return LOSER_ALPHA if _winner >= 0 and i != _winner else 1.0


func _card_scale(i: int) -> Vector2:
	var local_pick: int = GameManager.mutations.local_pick if GameManager.mutations else -1
	var lifted := _winner < 0 and (i == _focused or i == local_pick)
	return Vector2.ONE * (1.03 if lifted and not Settings.reduced_flash else 1.0)


## Snap every dealt card to its resting look (stops any deal/focus tween).
func _settle_cards() -> void:
	_kill_card_tweens()
	for i in _card_count:
		_cards[i].pivot_offset = _cards[i].size * 0.5
		_cards[i].modulate.a = _card_alpha(i)
		_cards[i].scale = _card_scale(i)


## Focus changes retarget scale AND opacity, so cutting a deal tween short can
## never strand a card invisible or edge-on.
func _animate_card_focus() -> void:
	if Settings.reduced_flash:
		_settle_cards()
		return
	for i in _card_count:
		if _card_tweens[i] is Tween and _card_tweens[i].is_valid():
			_card_tweens[i].kill()
		var card := _cards[i]
		card.pivot_offset = card.size * 0.5
		var tween := card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel(true)
		_card_tweens[i] = tween
		tween.tween_property(card, "modulate:a", _card_alpha(i), 0.1)
		tween.tween_property(card, "scale", _card_scale(i), 0.11) 			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _kill_fade_tween() -> void:
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null


func _kill_card_tweens() -> void:
	for i in _card_tweens.size():
		if _card_tweens[i] is Tween and _card_tweens[i].is_valid():
			_card_tweens[i].kill()
		_card_tweens[i] = null


func _set_interactive(enabled: bool) -> void:
	if _interactive == enabled:
		return
	_interactive = enabled
	var mode := Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	_root.mouse_filter = mode
	if _backdrop:
		_backdrop.mouse_filter = mode
	for i in _cards.size():
		_cards[i].mouse_filter = mode if (enabled and i < _card_count) else Control.MOUSE_FILTER_IGNORE


# ------------------------------------------------------------------ lifecycle & events
func _menu_on_top() -> bool:
	return not MenuState.stack.is_empty() or get_tree().paused \
		or GameManager.awaiting_tape_choice or GameManager.finished


func _reveal_root(animate_deal := false) -> void:
	_kill_fade_tween()
	var vp_w := _root.get_viewport_rect().size.x
	var s := RunTheme.hud_scale()
	if vp_w > 0.0 and vp_w < 1060.0:
		s = minf(s, 1.04)
	_stage.scale = Vector2.ONE * s
	_root.visible = true
	if Settings.reduced_flash or not animate_deal:
		# Re-showing after a menu: cards may have been cut off mid-deal.
		_settle_cards()
	if Settings.reduced_flash:
		_root.modulate.a = 1.0
		return
	_root.modulate.a = 0.0
	_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(_root, "modulate:a", 1.0, 0.16)
	if animate_deal and _card_count > 0:
		_kill_card_tweens()
		for i in _card_count:
			var card := _cards[i]
			card.pivot_offset = card.size * 0.5
			card.modulate.a = 0.0
			# Snappy edge-on flip + settle deal animation.
			card.scale = Vector2(0.08, 0.94)
			var tw := card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_card_tweens[i] = tw
			tw.tween_interval(0.065 * float(i))
			tw.tween_callback(func(): Sound.play("ui_tick", -12.0, 0.95 + 0.08 * float(i)))
			tw.set_parallel(true)
			tw.tween_property(card, "modulate:a", 1.0, 0.14)
			tw.tween_property(card, "scale", Vector2.ONE * (1.03 if i == _focused else 1.0), 0.22)\
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _yield_for_menu() -> void:
	_kill_fade_tween()
	_set_interactive(false)
	_root.hide()


func _close_immediate(restore_mouse: bool) -> void:
	_kill_fade_tween()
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
	_kill_fade_tween()
	if Settings.reduced_flash:
		_closing = false
		_root.hide()
		return
	_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(_root, "modulate:a", 0.0, 0.22)
	_fade_tween.tween_callback(func():
		_closing = false
		_root.hide())


func _restore_mouse_capture() -> void:
	if _is_server_only() or not _claimed_cursor:
		return
	_claimed_cursor = false
	if MenuState.stack.is_empty() and not get_tree().paused \
			and not InventoryMenu.is_open() and GameManager.run_active \
			and not GameManager.finished and not GameManager.awaiting_tape_choice:
		TouchInput.capture_pointer()


func _populate_threat_banner(enemy: String) -> void:
	var entry: MutationData = _table.get_entry(enemy) if _table else null
	var modifier: String = WeatherManager.wave_modifier()
	var forecast: String = str(WeatherManager.WavePlan.FORECAST.get(modifier, "STORM FORECAST"))
	if entry != null:
		_threat_bar.visible = true
		_threat_bar.set_threat(entry.id, entry.display_name.to_upper(), forecast,
			MutationGlyphs.enemy_tags(entry.id), entry.color)
	elif not modifier.is_empty():
		_threat_bar.visible = true
		_threat_bar.set_threat("weather", forecast, modifier, [], RunTheme.DANGER)
	else:
		_threat_bar.visible = false


func _on_dealt(enemy: String, cards: Array) -> void:
	if _is_server_only():
		return
	_kill_fade_tween()
	_kill_card_tweens()
	_set_interactive(false)
	_closing = false
	_dismissed = false
	_hide_at = -1.0
	_winner = -1
	_stick_dir = 0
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
	_timer_bar.visible = true
	_timer_bar.value = 1.0
	_timer_bar.color = RunTheme.CYAN

	for i in _cards.size():
		var shown := i < _card_count
		_cards[i].visible = shown
		_cards[i].modulate.a = 1.0
		_cards[i].scale = Vector2.ONE
		if not shown:
			continue
		var card_id: String = str(cards[i])
		var info: Dictionary = GameManager.PLAYER_MUTATIONS.get(card_id, {})
		var color: Color = info.get("color", RunTheme.ACID)
		_cards[i].set_mutation(card_id, str(info.get("name", card_id)).to_upper(),
			str(info.get("desc", "")), color)

	_pad = Settings.using_gamepad
	_refresh_hints()
	_on_votes(GameManager.mutations.vote_counts)
	_apply_card_styles()
	_update_countdown(GameManager.mutations)

	if not _menu_on_top():
		_reveal_root(true)
		if _card_count > 0:
			_set_interactive(true)
			if not InventoryMenu.is_open():
				_claimed_cursor = true
				TouchInput.release_pointer()
		else:
			_set_interactive(false)
	else:
		_yield_for_menu()

	Sound.play("reel_land", -10.0, 1.2)


func _on_votes(counts: Array) -> void:
	var multi := GameManager.player_count() > 1
	for i in _cards.size():
		var n: int = int(counts[i]) if i < counts.size() else 0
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
	for i in _card_count:
		if i == index:
			_cards[i].modulate.a = 1.0
			if not Settings.reduced_flash:
				_cards[i].pivot_offset = _cards[i].size * 0.5
				var tween := _cards[i].create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
				_card_tweens[i] = tween
				tween.tween_property(_cards[i], "scale", Vector2.ONE * 1.06, 0.11)
				tween.tween_property(_cards[i], "scale", Vector2.ONE * 1.02, 0.15)
		else:
			_cards[i].modulate.a = LOSER_ALPHA
			_cards[i].scale = Vector2.ONE

	Sound.play("reel_land")
	var beat := maxf(GameManager.mutations.RESULT_TIME - 0.35, 1.4) if _card_count > 0 else 1.25
	_hide_at = _clock + beat


func _on_mutations_changed(active: Array) -> void:
	if active.is_empty() and GameManager.mutations != null and GameManager.mutations.stage == "":
		_close_immediate(_claimed_cursor)


func _update_countdown(roll: Node) -> void:
	if roll == null:
		return
	if roll.stage == "voting":
		var total: float = roll.DRAFT_TIME if _card_count > 0 else 1.5
		_timer_bar.value = clampf(roll.time_left / maxf(total, 0.01), 0.0, 1.0)
		if _card_count > 0:
			var secs := ceili(roll.time_left)
			_countdown_label.text = "%02dS" % secs
			var urgent := secs <= 4
			_countdown_label.add_theme_color_override("font_color", RunTheme.DANGER if urgent else RunTheme.AMBER)
			_timer_bar.color = RunTheme.DANGER if urgent else RunTheme.CYAN


func _process(delta: float) -> void:
	if not get_tree().paused:
		_clock += delta
	if _pad != Settings.using_gamepad:
		_pad = Settings.using_gamepad
		_refresh_hints()
		if _card_count > 0:
			_apply_card_styles()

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
			if not menu_up:
				_restore_mouse_capture()
			else:
				_claimed_cursor = false
		return

	if _dismissed:
		return

	if menu_up:
		if _root.visible or _interactive:
			_yield_for_menu()
		return

	if not _root.visible:
		_reveal_root(false)
		_refresh_hints()
		_apply_card_styles()

	# Subtle animated specimen ring sweep while visible (skipped for reduced_flash).
	if not Settings.reduced_flash:
		for i in _card_count:
			_cards[i].tick_anim(delta)

	if roll.stage == "voting":
		_update_countdown(roll)
		if _card_count > 0:
			_set_interactive(true)
			if not InventoryMenu.is_open():
				_claimed_cursor = true
				if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
					TouchInput.release_pointer()
		else:
			_set_interactive(false)
	elif roll.stage == "result":
		_set_interactive(false)
		if _hide_at > 0.0 and _clock >= _hide_at:
			_begin_fade_out()


# ------------------------------------------------------------------ input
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


func _move_focus(step: int) -> void:
	if _card_count <= 1:
		return
	_set_focus(posmod(_focused + step, _card_count), true)


func _vote_card(index: int) -> void:
	if not _interactive or _closing or index < 0 or index >= _card_count:
		return
	var roll := GameManager.mutations
	if roll == null or roll.stage != "voting":
		return
	_focused = index
	roll.vote(index)


func _on_card_hover(index: int) -> void:
	if not _interactive or _closing or index < 0 or index >= _card_count:
		return
	_set_pad(false)
	_set_focus(index, true)


func _on_card_gui_input(event: InputEvent, index: int) -> void:
	if not _interactive or _closing or index < 0 or index >= _card_count:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_cards[index].accept_event()
		_vote_card(index)


func _input(event: InputEvent) -> void:
	if not _root.visible or not _interactive or _closing or _card_count <= 0:
		return
	var roll := GameManager.mutations
	if roll == null or roll.stage != "voting":
		return
	if _menu_on_top() or InventoryMenu.is_open():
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
		if event.keycode in [KEY_ESCAPE, KEY_F10] or event.physical_keycode in [KEY_ESCAPE, KEY_F10] \
				or event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
			return
		var quick := KEYS.find(event.physical_keycode)
		if quick < 0:
			quick = KEYS.find(event.keycode)
		if quick < 0:
			quick = KP_KEYS.find(event.keycode)
		if quick >= 0:
			_set_pad(false)
			if quick < _card_count:
				_vote_card(quick)
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode in [KEY_A, KEY_LEFT] or event.keycode in [KEY_A, KEY_LEFT]:
			_set_pad(false)
			_move_focus(-1)
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode in [KEY_D, KEY_RIGHT] or event.keycode in [KEY_D, KEY_RIGHT]:
			_set_pad(false)
			_move_focus(1)
			get_viewport().set_input_as_handled()
			return
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] \
				or event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] \
				or event.is_action_pressed("ui_accept"):
			_set_pad(false)
			_vote_card(_focused)
			get_viewport().set_input_as_handled()
			return
	elif event is InputEventJoypadButton:
		if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
			return
		if event.button_index == JOY_BUTTON_DPAD_LEFT:
			_set_pad(true)
			_vote_card(0)
			get_viewport().set_input_as_handled()
			return
		if event.button_index == JOY_BUTTON_DPAD_UP:
			_set_pad(true)
			_vote_card(1)
			get_viewport().set_input_as_handled()
			return
		if event.button_index == JOY_BUTTON_DPAD_RIGHT:
			_set_pad(true)
			_vote_card(2)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("ui_accept") or event.button_index == JOY_BUTTON_A:
			_set_pad(true)
			_vote_card(_focused)
			get_viewport().set_input_as_handled()
			return


# ------------------------------------------------------------------ inner widgets
class _DraftBackdrop extends Control:
	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, RunTheme.VISOR_SCRIM)
		RunTheme.draw_visor_rails(self, rect, RunTheme.ACID, 34.0, 26.0, 26.0)


class _ThreatStrip extends Control:
	var _icon: GameIcon
	var _title := ""
	var _forecast := ""
	var _tags: Array = []
	var _color := RunTheme.DANGER

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon = GameIcon.new()
		_icon.custom_minimum_size = Vector2(34, 34)
		_icon.position = Vector2(18, 16)
		_icon.size = Vector2(34, 34)
		add_child(_icon)

	func set_threat(kind: String, title: String, forecast: String, tags: Array, color: Color) -> void:
		_icon.kind = kind
		_icon.color = color
		_title = title
		_forecast = forecast
		_tags = tags
		_color = color
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		# Dark threat glass + top hazard stripe trim.
		RunTheme.draw_visor_glass(self, rect, RunTheme.DANGER, true, Color(0.11, 0.028, 0.042, 0.84), 10.0)
		RunTheme.draw_hazard_stripe(self, Rect2(2.0, 2.0, size.x - 4.0, 5.0),
			Color(RunTheme.DANGER, 0.55), Color(0.04, 0.02, 0.03, 0.9), 14.0)
		# Icon reticle well.
		var icon_rect := Rect2(11.0, 12.0, 48.0, 42.0)
		draw_rect(icon_rect, Color(0.03, 0.015, 0.022, 0.9))
		draw_rect(icon_rect, Color(_color, 0.55), false, 1.0)
		# Threat classification + enemy mutation name.
		draw_string(RunTheme.FONT, Vector2(70.0, 27.0), "STORM THREAT // " + _forecast,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, RunTheme.DANGER)
		draw_string(RunTheme.FONT, Vector2(70.0, 51.0), _title,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 26, RunTheme.PAPER)
		# Right-aligned visual mechanic tag chips (no prose sentences!).
		var rx := size.x - 14.0
		for i in range(_tags.size() - 1, -1, -1):
			var tag: String = str(_tags[i])
			var tw := RunTheme.FONT.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 16.0
			var tr := Rect2(rx - tw, 21.0, tw, 26.0)
			draw_rect(tr, Color(RunTheme.DANGER, 0.16))
			draw_rect(tr, Color(_color, 0.65), false, 1.0)
			draw_string(RunTheme.FONT, Vector2(tr.position.x, tr.position.y + 19.0), tag,
				HORIZONTAL_ALIGNMENT_CENTER, tw, 17, RunTheme.PAPER)
			rx -= tw + 8.0


class _AllOwnedBanner extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		RunTheme.draw_visor_glass(self, rect, RunTheme.ACID, true, Color(0.03, 0.07, 0.05, 0.84), 12.0)
		draw_string(RunTheme.FONT, Vector2(0, 36.0), "ALL BIO-SPECIMENS ACTIVE",
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 28, RunTheme.ACID)
		draw_string(RunTheme.FONT, Vector2(0, 60.0), "STANDBY FOR STORMFRONT",
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, RunTheme.MUTED)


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
	var _icon: GameIcon

	func _init(idx: int) -> void:
		index = idx
		key_glyph = str(idx + 1)
		_icon = GameIcon.new()
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_icon)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			var side := 54.0
			_icon.position = Vector2((size.x - side) * 0.5, 60.0)
			_icon.size = Vector2(side, side)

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
		var rect := Rect2(Vector2.ZERO, size)
		var active := _focused or _voted or _winner
		var frame_col := RunTheme.AMBER if _winner else (RunTheme.CYAN if _voted else (_accent if _focused else Color(_accent, 0.86)))
		var bg := Color(0.085, 0.068, 0.028, 0.95) if _winner else (Color(0.032, 0.068, 0.082, 0.95) if _voted else (Color(0.038, 0.058, 0.072, 0.94) if _focused else Color(0.020, 0.034, 0.046, 0.92)))
		RunTheme.draw_visor_glass(self, rect, frame_col, active, bg, 14.0)

		if active:
			draw_rect(Rect2(2.0, 2.0, size.x - 4.0, 3.0), frame_col)

		# Molded keycap at top-left.
		if not key_glyph.is_empty():
			RunTheme.draw_keycap(self, Vector2(14.0, 10.0), key_glyph, frame_col, 16, active)

		# Specimen code or co-op vote tally lamp at top-right.
		if _votes > 0:
			var pill_w := 54.0
			var pr := Rect2(size.x - pill_w - 12.0, 11.0, pill_w, 22.0)
			draw_rect(pr, Color(RunTheme.CYAN, 0.22))
			draw_rect(pr, RunTheme.CYAN, false, 1.2)
			for p in mini(_votes, 4):
				RunTheme.draw_led(self, Vector2(pr.position.x + 10.0 + float(p) * 10.0, pr.get_center().y), 2.8, RunTheme.CYAN, true)
			if _votes > 1:
				draw_string(RunTheme.FONT, Vector2(pr.position.x, pr.position.y + 17.0), str(_votes),
					HORIZONTAL_ALIGNMENT_RIGHT, pill_w - 5.0, 16, RunTheme.PAPER)
		else:
			draw_string(RunTheme.FONT, Vector2(0.0, 26.0), MutationGlyphs.player_code(card_id),
				HORIZONTAL_ALIGNMENT_RIGHT, size.x - 14.0, 15, Color(frame_col, 0.8))

		# Illuminated bio-specimen petri/oscilloscope reticle around the 58x58 GameIcon.
		var cx := size.x * 0.5
		var cy := 87.0
		var ring_r := 44.0
		draw_circle(Vector2(cx, cy), ring_r, Color(0.014, 0.024, 0.034, 0.90))
		draw_arc(Vector2(cx, cy), ring_r, 0.0, TAU, 36, Color(frame_col, 0.62 if active else 0.28), 1.6)
		draw_arc(Vector2(cx, cy), ring_r - 9.0, 0.0, TAU, 28, Color(frame_col, 0.20), 1.0)
		# Rotating calibration arc ticks when active.
		var rot := _anim_t * 1.1 if active else 0.0
		for t in 4:
			var a := rot + float(t) * PI * 0.5
			var d := Vector2.from_angle(a)
			draw_line(Vector2(cx, cy) + d * (ring_r - 3.0), Vector2(cx, cy) + d * (ring_r + 5.0),
				Color(frame_col, 0.85 if active else 0.35), 1.8)

		# Bold uppercase mutation name.
		draw_string(RunTheme.FONT, Vector2(8.0, 160.0), _name,
			HORIZONTAL_ALIGNMENT_CENTER, size.x - 16.0, 25, RunTheme.AMBER if _winner else _accent)
		draw_line(Vector2(20.0, 169.0), Vector2(size.x - 20.0, 169.0), Color(frame_col, 0.32), 1.0)

		# Two visual stat-delta gauge bars (NO paragraphs!).
		var dy := 178.0
		for i in mini(_deltas.size(), 2):
			MutationGlyphs.draw_delta_row(self, Rect2(14.0, dy + float(i) * 41.0, size.x - 28.0, 35.0),
				_deltas[i], frame_col if _winner else _accent, false)

		# Bottom status strip (clean LED + 1 word only when active/voted/locked).
		var foot_y := size.y - 16.0
		if _winner:
			RunTheme.draw_led(self, Vector2(cx - 38.0, foot_y - 5.0), 3.4, RunTheme.AMBER, true)
			draw_string(RunTheme.FONT, Vector2(0.0, foot_y), "LOCKED", HORIZONTAL_ALIGNMENT_CENTER, size.x, 19, RunTheme.AMBER)
		elif _voted:
			RunTheme.draw_led(self, Vector2(cx - 38.0, foot_y - 5.0), 3.4, RunTheme.CYAN, true)
			draw_string(RunTheme.FONT, Vector2(0.0, foot_y), "VOTED" if _multi else "LOCKED",
				HORIZONTAL_ALIGNMENT_CENTER, size.x, 19, RunTheme.CYAN)
		elif _focused and not _loser:
			RunTheme.draw_led(self, Vector2(cx - 36.0, foot_y - 5.0), 3.0, frame_col, true)
			draw_string(RunTheme.FONT, Vector2(0.0, foot_y), "SELECT", HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, frame_col)
		else:
			draw_line(Vector2(cx - 18.0, foot_y - 5.0), Vector2(cx + 18.0, foot_y - 5.0), Color(RunTheme.MUTED, 0.28), 1.5)
