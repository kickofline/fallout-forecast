extends Control
## 1987 VCR Telemetry & Mechanical Tape-Counter Results Deck.
## Tallies run metrics through split-flap odometer drums, physical wave lamps,
## a hairline squad manifest, illuminated bio-specimen medallions and suit
## unlock chips.

const TITLE_SCENE := "res://ui/title.tscn"
const LOBBY_SCENE := "res://ui/lobby.tscn"
const RETRO_SCENE := preload("res://retro/retro_screen.tscn")
const COUNT_TIME := 1.55
const TICK_INTERVAL := 0.105

enum Format { NUMBER, CLOCK, CAMPAIGN_WAVES, TAPE_SCORE }


class Tally:
	var target: Object
	var total: int
	var format: Format

	func _init(node: Object, value: int, display: Format) -> void:
		target = node
		total = maxi(0, value)
		format = display

	func show_fraction(fraction: float) -> bool:
		var value := roundi(float(total) * fraction)
		var caption := str(value)
		match format:
			Format.CLOCK:
				caption = "%02d:%02d" % [value / 60, value % 60]
			Format.CAMPAIGN_WAVES:
				caption = "%d/%d" % [value, WeatherManager.FINAL_WAVE]
			Format.TAPE_SCORE:
				caption = "%08d" % value
			Format.NUMBER:
				if target is _CounterGauge:
					caption = "%04d" % value
		if target is _CounterGauge:
			var g := target as _CounterGauge
			var changed := g.value_text != caption
			g.value_text = caption
			g.fill_ratio = fraction if total > 0 else 0.0
			return changed
		var lbl := target as Label
		if lbl == null or lbl.text == caption:
			return false
		lbl.text = caption
		return true


var _tallies: Array[Tally] = []
var _lamps: Array[_WaveLamp] = []
var _action_buttons: Array[Button] = []
var _deck: _ResultsDeck
var _header_strip: _TapeHeader
var _survived := 0
var _lit := -1
var _elapsed := 0.0
var _tick_left := 0.0
var _counting := true


func _ready() -> void:
	MenuState.reset()
	theme = BroadcastUI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if DisplayServer.get_name() != "headless":
		var bg := _DeckBackdrop.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
		var retro := RETRO_SCENE.instantiate()
		retro.interface_only = true
		add_child(retro)

	var result := GameManager.last_results
	var won := bool(result.get("won", false))
	var endless := bool(result.get("endless", false))
	var map_id := str(result.get("map_id", Maps.DEFAULT_ID))
	var district := Maps.display_name(map_id)
	_survived = int(result.get("waves", 0))
	var players: Dictionary = result.get("players", {})
	var accent := RunTheme.AMBER if won or endless else RunTheme.DANGER

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_deck = _ResultsDeck.new(accent)
	center.add_child(_deck)

	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 736
	box.add_theme_constant_override("separation", 11)
	_deck.add_child(box)

	var title := "ENDLESS TAPE COMPLETE" if endless else district + ("  ·  CLEAR" if won else "  ·  SIGNAL LOST")
	_header_strip = _TapeHeader.new(title, accent, won or endless)
	_header_strip.custom_minimum_size = Vector2(736, 74)
	box.add_child(_header_strip)

	if not endless:
		_build_lamps(box, accent)
	_build_summary(box, result, players, endless, accent)
	_build_players(box, players)
	_build_feats(box)
	_build_mutations(box, result)

	var actions := _row(box, 16)
	var back_caption := ">  LOBBY" if Net.is_online() else ">  PLAY AGAIN"
	var back := _button(actions, back_caption, func():
		if Net.is_online():
			SceneLoader.cut_to(LOBBY_SCENE)
		else:
			SceneLoader.goto(Maps.RUN_SCENE, map_id), accent, true)
	_button(actions, "«  MAIN MENU", _on_menu, RunTheme.CYAN, false)
	TouchInput.layout_changed.connect(_layout_buttons)
	_layout_buttons()
	back.grab_focus()
	_render_tally(0.0)


func _exit_tree() -> void:
	if TouchInput.layout_changed.is_connected(_layout_buttons):
		TouchInput.layout_changed.disconnect(_layout_buttons)


func _layout_buttons() -> void:
	var h := maxf(50.0, 44.0 * TouchInput.units_per_css_pixel()) if TouchInput.enabled else 50.0
	for button in _action_buttons:
		button.custom_minimum_size.y = h


func _build_lamps(box: Control, accent: Color) -> void:
	var row := _row(box, 10)
	for i in WeatherManager.FINAL_WAVE:
		var lamp := _WaveLamp.new(i + 1, accent)
		lamp.custom_minimum_size = Vector2(88, 28)
		row.add_child(lamp)
		_lamps.append(lamp)


func _build_summary(box: Control, result: Dictionary, players: Dictionary, endless: bool, accent: Color) -> void:
	var total_kills := 0
	for stats: Variant in players.values():
		if stats is Dictionary:
			total_kills += int(stats.get("kills", 0))
	var row := _row(box, 14)
	_metric(row, "TAPE TIME", int(result.get("seconds", 0)), Format.CLOCK, RunTheme.CYAN)
	_metric(row, "WAVES", _survived, Format.NUMBER if endless else Format.CAMPAIGN_WAVES, accent)
	_metric(row, "CONFIRMED", total_kills, Format.NUMBER, RunTheme.AMBER)
	if endless:
		_metric(row, "TAPE SCORE", int(result.get("endless_score", 0)), Format.TAPE_SCORE, RunTheme.ACID)


func _metric(row: Control, caption: String, value: int, format: Format, color: Color) -> void:
	var gauge := _CounterGauge.new(caption, color)
	gauge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gauge.custom_minimum_size = Vector2(160, 78)
	row.add_child(gauge)
	_tallies.append(Tally.new(gauge, value, format))


func _build_players(box: Control, players: Dictionary) -> void:
	if players.is_empty():
		return
	var wrap := _ManifestTable.new()
	box.add_child(wrap)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 3)
	wrap.add_child(grid)

	for heading: String in ["UNIT", "KILLS", "REVIVES", "TURNED"]:
		var label := _label(grid, heading, 16, RunTheme.CYAN)
		label.custom_minimum_size.x = 240 if heading == "UNIT" else 84
		if heading == "UNIT":
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

	var mvp: Label
	var best := -1
	for stats: Variant in players.values():
		if not stats is Dictionary:
			continue
		var callsign := str(stats.get("name", "PLAYER")).to_upper()
		var name_label := _label(grid, callsign, 22, RunTheme.PAPER)
		name_label.custom_minimum_size.x = 240
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var kills := int(stats.get("kills", 0))
		var revives := int(stats.get("revives", 0))
		var turned := int(stats.get("turned", 0))
		for value: int in [kills, revives, turned]:
			var val_lbl := _label(grid, "", 22, RunTheme.PAPER)
			val_lbl.custom_minimum_size.x = 84
			_tallies.append(Tally.new(val_lbl, value, Format.NUMBER))
		var contribution := kills + 2 * revives
		if contribution > best:
			best = contribution
			mvp = name_label
	if players.size() > 1 and mvp:
		mvp.text = "* " + mvp.text
		mvp.add_theme_color_override("font_color", RunTheme.AMBER)


func _build_mutations(box: Control, result: Dictionary) -> void:
	var squad: Array = result.get("squad_mutations", [])
	if squad.is_empty():
		return
	var icons := _row(box, 8)
	for id: String in GameManager.PLAYER_MUTATIONS:
		var info: Dictionary = GameManager.PLAYER_MUTATIONS[id]
		if str(info.name) in squad:
			var chip := _SpecimenMedallion.new(id, info.color, str(info.name))
			icons.add_child(chip)


func _build_feats(box: Control) -> void:
	var earned: Array = GameManager.feats.earned_this_run if GameManager.feats else []
	if earned.is_empty():
		return
	var suits: Array[String] = []
	var others: Array[String] = []
	for id: String in earned:
		if Feats.is_suit_unlock(id):
			suits.append(id)
		else:
			others.append(id)
	if not suits.is_empty():
		var row := _row(box, 10)
		for i in mini(suits.size(), 3):
			row.add_child(_unlock_card(suits[i], suits.size()))
		if suits.size() > 3:
			_label(row, "+%d" % (suits.size() - 3), 22, RunTheme.ACID)
	if not others.is_empty():
		var names := PackedStringArray()
		for i in mini(others.size(), 3):
			names.append(str(Feats.entry(others[i]).name))
		var line := "* FEATS  //  " + " · ".join(names)
		if others.size() > 3:
			line += "  +%d" % (others.size() - 3)
		var label := _label(box, line, 18, RunTheme.AMBER)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Sound.play("ui_achievement", -9.0)


func _unlock_card(id: String, count: int) -> Control:
	var feat := Feats.entry(id)
	var card := PanelContainer.new()
	var style := ItemStatCard.badge_style(RunTheme.ACID)
	style.set_content_margin_all(7)
	style.content_margin_left = 10
	style.content_margin_right = 12
	card.add_theme_stylebox_override("panel", style)
	var width := 700.0 if count == 1 else (344.0 if count == 2 else 224.0)
	card.custom_minimum_size.x = width
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var chip := ColorRect.new()
	chip.custom_minimum_size = Vector2(26, 26)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.color = Cosmetics.color(int(feat.color)) if feat.has("color") else RunTheme.AMBER
	row.add_child(chip)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -2)
	row.add_child(col)
	var look: String = Cosmetics.COLOR_NAMES[int(feat.color)] if feat.has("color") else Cosmetics.SKINS[int(feat.skin)]
	var head := Label.new()
	head.text = ("UNLOCKED · " if count > 1 else "SUIT UNLOCKED · ") + look
	head.clip_text = true
	head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	BroadcastUI.text(head, 20 if count == 1 else 18, RunTheme.ACID)
	col.add_child(head)
	var sub := Label.new()
	sub.text = str(feat.name)
	sub.clip_text = true
	sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	BroadcastUI.text(sub, 16, RunTheme.MUTED)
	col.add_child(sub)
	if count > 1:
		head.custom_minimum_size.x = width - 58.0
		sub.custom_minimum_size.x = width - 58.0
	return card


func _render_tally(fraction: float) -> bool:
	var changed := false
	for tally in _tallies:
		if tally.show_fraction(fraction):
			changed = true
	var lit := roundi(_survived * fraction)
	if lit != _lit:
		_lit = lit
		for i in _lamps.size():
			_lamps[i].lit = i < lit
	return changed


func _process(delta: float) -> void:
	_elapsed += delta
	if _header_strip and not Settings.reduced_flash:
		_header_strip.spin(delta * 4.0)
	if _elapsed >= COUNT_TIME:
		_finish_tally()
		return
	var fraction := _elapsed / COUNT_TIME
	var changed := _render_tally(1.0 - pow(1.0 - fraction, 2.0))
	_tick_left = maxf(0.0, _tick_left - delta)
	if changed and _tick_left <= 0.0:
		Sound.play("ui_tick", -18.0, lerpf(0.94, 1.14, fraction))
		_tick_left = TICK_INTERVAL


func _finish_tally() -> void:
	_counting = false
	_render_tally(1.0)
	set_process(false)


func _input(event: InputEvent) -> void:
	if event.is_echo() or not event.is_pressed():
		return
	if _counting and (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton or event is InputEventScreenTouch):
		_finish_tally()
		Sound.play("ui_tick", -18.0, 1.18)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		Sound.play("ui_click")
		get_viewport().set_input_as_handled()
		_on_menu()


func _on_menu() -> void:
	Net.leave()
	SceneLoader.cut_to(TITLE_SCENE)


func _row(parent: Control, spacing: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", spacing)
	parent.add_child(row)
	return row


func _label(parent: Control, caption: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	BroadcastUI.text(label, font_size, color)
	parent.add_child(label)
	return label


func _button(parent: Control, caption: String, action: Callable, accent: Color, primary: bool) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(224, 50)
	RunTheme.style_key_button(button, accent, primary, false)
	BroadcastUI.animate_button(button)
	button.pressed.connect(action)
	parent.add_child(button)
	_action_buttons.append(button)
	return button


# ------------------------------------------------------------------ widgets
class _DeckBackdrop extends Control:
	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.025, 0.034, 0.042, 1.0))
		# Subtle dark instrument desk grid and scanline patina.
		var gcol := Color(RunTheme.CYAN.r, RunTheme.CYAN.g, RunTheme.CYAN.b, 0.045)
		var step := 40.0
		var x := step
		while x < size.x:
			draw_line(Vector2(x, 0), Vector2(x, size.y), gcol, 1.0)
			x += step
		var y := step
		while y < size.y:
			draw_line(Vector2(0, y), Vector2(size.x, y), gcol, 1.0)
			y += step
		RunTheme.draw_visor_rails(self, rect, RunTheme.AMBER, 26.0, 18.0, 18.0)


class _ResultsDeck extends PanelContainer:
	var _accent := RunTheme.AMBER

	func _init(accent: Color) -> void:
		_accent = accent
		var pad := StyleBoxEmpty.new()
		pad.content_margin_left = 24
		pad.content_margin_right = 24
		pad.content_margin_top = 18
		pad.content_margin_bottom = 18
		add_theme_stylebox_override("panel", pad)

	func _draw() -> void:
		RunTheme.draw_instrument_chassis(self, Rect2(Vector2.ZERO, size), _accent, true)


class _TapeHeader extends Control:
	var _title := ""
	var _accent := RunTheme.AMBER
	var _ok := true
	var _angle := 0.4

	func _init(title: String, accent: Color, ok: bool) -> void:
		_title = title
		_accent = accent
		_ok = ok
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func spin(delta_angle: float) -> void:
		_angle = fmod(_angle + delta_angle, TAU)
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.015, 0.022, 0.030, 0.92))
		draw_rect(rect, Color(_accent, 0.35), false, 1.0)

		# Left & right mini VHS tape spools flanking the STOP / outcome header.
		RunTheme.draw_cassette_reel(self, Vector2(42.0, size.y * 0.5), 24.0, _angle, _accent, 0.25 if _ok else 0.65)
		RunTheme.draw_cassette_reel(self, Vector2(size.x - 42.0, size.y * 0.5), 24.0, _angle, RunTheme.CYAN, 0.90 if _ok else 0.40)

		# Top VCR STOP transport strip.
		var cx := size.x * 0.5
		RunTheme.draw_led(self, Vector2(cx - 78.0, 15.0), 3.4, _accent, true)
		draw_string(RunTheme.FONT, Vector2(0.0, 21.0), "STOP  //  TAPE LOG",
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 16, RunTheme.MUTED)
		draw_string(RunTheme.FONT, Vector2(0.0, 58.0), _title,
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 42, _accent)


class _WaveLamp extends Control:
	var wave_num := 1
	var accent := RunTheme.AMBER
	var lit := false:
		set(v):
			if lit != v:
				lit = v
				queue_redraw()

	func _init(num: int, col: Color) -> void:
		wave_num = num
		accent = col
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var bg := Color(accent.r * 0.22, accent.g * 0.22, accent.b * 0.22, 0.95) if lit else Color(0.02, 0.03, 0.04, 0.85)
		draw_rect(rect, bg)
		draw_rect(rect, accent if lit else Color(RunTheme.MUTED, 0.28), false, 1.5 if lit else 1.0)
		RunTheme.draw_led(self, Vector2(16.0, size.y * 0.5), 3.8, accent, lit)
		draw_string(RunTheme.FONT, Vector2(22.0, size.y * 0.5 + 6.0), "W%02d" % wave_num,
			HORIZONTAL_ALIGNMENT_CENTER, size.x - 26.0, 18, RunTheme.PAPER if lit else Color(RunTheme.MUTED, 0.45))


class _CounterGauge extends Control:
	var caption := ""
	var color := RunTheme.AMBER
	var value_text := "0000":
		set(v):
			if value_text != v:
				value_text = v
				queue_redraw()
	var fill_ratio := 0.0:
		set(v):
			if not is_equal_approx(fill_ratio, v):
				fill_ratio = v
				queue_redraw()

	func _init(title: String, col: Color) -> void:
		caption = title
		color = col
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		RunTheme.draw_visor_glass(self, rect, Color(color, 0.65), false, Color(0.016, 0.025, 0.034, 0.88), 8.0)
		draw_string(RunTheme.FONT, Vector2(8.0, 17.0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, RunTheme.MUTED)
		RunTheme.draw_led(self, Vector2(size.x - 11.0, 12.0), 2.8, color, fill_ratio > 0.05)
		var odo_rect := Rect2(8.0, 22.0, size.x - 16.0, 38.0)
		RunTheme.draw_odometer(self, odo_rect, value_text, color, 30)
		RunTheme.draw_segmented_bar(self, Rect2(8.0, size.y - 11.0, size.x - 16.0, 5.0), fill_ratio, color, 12, 2.0)


class _ManifestTable extends PanelContainer:
	func _init() -> void:
		var pad := StyleBoxEmpty.new()
		pad.content_margin_left = 14
		pad.content_margin_right = 14
		pad.content_margin_top = 8
		pad.content_margin_bottom = 8
		add_theme_stylebox_override("panel", pad)

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.014, 0.022, 0.030, 0.78))
		draw_rect(rect, Color(RunTheme.CYAN, 0.25), false, 1.0)
		draw_line(Vector2(10.0, 28.0), Vector2(size.x - 10.0, 28.0), Color(RunTheme.CYAN, 0.35), 1.0)


class _SpecimenMedallion extends Control:
	var _color := RunTheme.ACID

	func _init(id: String, color: Color, title: String) -> void:
		_color = color
		custom_minimum_size = Vector2(36, 36)
		tooltip_text = title
		var icon := GameIcon.new()
		icon.kind = id
		icon.color = color
		icon.position = Vector2(6, 6)
		icon.size = Vector2(24, 24)
		add_child(icon)

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 16.0, Color(0.015, 0.024, 0.034, 0.92))
		draw_arc(c, 16.0, 0.0, TAU, 24, Color(_color, 0.65), 1.5)
