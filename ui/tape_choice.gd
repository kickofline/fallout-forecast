extends CanvasLayer
## Post-Cumulus physical VHS cassette deck prompt: keep the tape rolling into
## Endless Mode, or hit STOP/EJECT to end the tape and tally results.

var _deck: _CassetteDeck
var _reels: _CassetteWindow
var _prompt: Label
var _continue: Button
var _stop: Button
var _can_choose := false


func _ready() -> void:
	layer = 25
	if Net.dedicated or DisplayServer.get_name() == "headless":
		visible = false
		set_process(false)
		return

	_prompt = Label.new()
	_continue = Button.new()
	_stop = Button.new()

	var shade := _TapeScrim.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_deck = _CassetteDeck.new()
	_deck.theme = BroadcastUI.theme()
	_deck.resized.connect(func(): _deck.pivot_offset = _deck.size * 0.5)
	center.add_child(_deck)

	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(520, 0)
	box.add_theme_constant_override("separation", 14)
	_deck.add_child(box)

	# Animated VHS cassette tape window with spinning left/right spools.
	_reels = _CassetteWindow.new()
	_reels.custom_minimum_size = Vector2(520, 118)
	box.add_child(_reels)

	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	BroadcastUI.text(_prompt, 20, RunTheme.AMBER)
	box.add_child(_prompt)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	box.add_child(row)
	_add_button(row, _continue, ">>  ENDLESS", true, RunTheme.AMBER, true)
	_add_button(row, _stop, "[]  END TAPE", false, RunTheme.CYAN, false)

	GameManager.tape_choice_changed.connect(_refresh)
	Net.roster_changed.connect(_refresh)
	TouchInput.layout_changed.connect(_layout_buttons)
	_layout_buttons()
	hide()
	_refresh()


func _exit_tree() -> void:
	if TouchInput.layout_changed.is_connected(_layout_buttons):
		TouchInput.layout_changed.disconnect(_layout_buttons)


func _layout_buttons() -> void:
	var h := maxf(52.0, 44.0 * TouchInput.units_per_css_pixel()) if TouchInput.enabled else 52.0
	if _continue:
		_continue.custom_minimum_size.y = h
	if _stop:
		_stop.custom_minimum_size.y = h


func _add_button(row: Control, button: Button, caption: String, keep_playing: bool,
		accent: Color, primary: bool) -> void:
	button.text = caption
	button.custom_minimum_size = Vector2(226, 52)
	RunTheme.style_key_button(button, accent, primary, false)
	BroadcastUI.animate_button(button)
	button.pressed.connect(GameManager.choose_tape.bind(keep_playing))
	row.add_child(button)


func _refresh() -> void:
	var open := GameManager.awaiting_tape_choice
	var was_open := visible
	visible = open
	if _reels:
		_reels.set_process(open)
	if not open:
		_can_choose = false
		if was_open and MenuState.stack.is_empty() and not Net.dedicated:
			TouchInput.capture_pointer()
		return

	if not was_open and _deck:
		_deck.scale = Vector2.ONE * minf(RunTheme.hud_scale(), 1.12)
		BroadcastUI.reveal(_deck)
		Sound.play("vcr_whirr", -10.0)
	var deciding_peer := GameManager.tape_decider()
	var can_choose := not Net.is_online() or multiplayer.get_unique_id() == deciding_peer
	_continue.disabled = not can_choose
	_stop.disabled = not can_choose
	if can_choose:
		_prompt.text = ""
		if not was_open or not _can_choose:
			_continue.grab_focus()
	else:
		var info: Dictionary = Net.roster.get(deciding_peer, {})
		_prompt.text = "WAITING  ·  %s" % str(info.get("name", "HOST")).to_upper()
	_can_choose = can_choose
	_prompt.visible = not _prompt.text.is_empty()
	TouchInput.release_pointer()


# ------------------------------------------------------------------ widgets
class _TapeScrim extends Control:
	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.012, 0.020, 0.030, 0.76))
		RunTheme.draw_visor_rails(self, rect, RunTheme.AMBER, 34.0, 26.0, 26.0)


class _CassetteDeck extends PanelContainer:
	func _init() -> void:
		var pad := StyleBoxEmpty.new()
		pad.content_margin_left = 24
		pad.content_margin_right = 24
		pad.content_margin_top = 20
		pad.content_margin_bottom = 20
		add_theme_stylebox_override("panel", pad)

	func _draw() -> void:
		RunTheme.draw_instrument_chassis(self, Rect2(Vector2.ZERO, size), RunTheme.AMBER, true)


class _CassetteWindow extends Control:
	var _angle := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		if not Settings.reduced_flash:
			_angle = fmod(_angle + delta * 1.4, TAU)
			queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		# Molded VHS cassette shell window.
		draw_rect(rect, Color(0.025, 0.032, 0.038, 0.96))
		draw_rect(rect, Color(RunTheme.METAL, 0.85), false, 1.5)

		# Top cassette label strip (aged warm cream/amber civil-defense tape sticker).
		var sticker := Rect2(10.0, 8.0, size.x - 20.0, 28.0)
		draw_rect(sticker, Color(0.14, 0.11, 0.06, 0.95))
		draw_rect(Rect2(sticker.position, Vector2(sticker.size.x, 3.0)), RunTheme.AMBER)
		draw_string(RunTheme.FONT, Vector2(18.0, 29.0), "VHS-CD87 // SIDE A COMPLETE",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18, RunTheme.AMBER)
		draw_string(RunTheme.FONT, Vector2(0.0, 29.0), "SP  05:00",
			HORIZONTAL_ALIGNMENT_RIGHT, size.x - 18.0, 18, RunTheme.CYAN)

		# Left & right animated cassette tape spools.
		var spool_y := 76.0
		RunTheme.draw_cassette_reel(self, Vector2(72.0, spool_y), 30.0, _angle, RunTheme.AMBER, 0.35)
		RunTheme.draw_cassette_reel(self, Vector2(size.x - 72.0, spool_y), 30.0, _angle, RunTheme.CYAN, 0.88)

		# Center recessed transparent tape bridge & headline.
		var bridge := Rect2(120.0, 48.0, size.x - 240.0, 56.0)
		draw_rect(bridge, Color(0.012, 0.020, 0.028, 0.96))
		draw_rect(bridge, Color(RunTheme.AMBER, 0.45), false, 1.0)
		draw_string(RunTheme.FONT, Vector2(bridge.position.x, bridge.position.y + 34.0),
			"CUMULUS DOWN", HORIZONTAL_ALIGNMENT_CENTER, bridge.size.x, 34, RunTheme.AMBER)
		draw_string(RunTheme.FONT, Vector2(bridge.position.x, bridge.position.y + 50.0),
			"KEEP ROLLING  OR  EJECT", HORIZONTAL_ALIGNMENT_CENTER, bridge.size.x, 15, RunTheme.MUTED)
