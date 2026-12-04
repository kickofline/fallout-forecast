extends CanvasLayer
## 1987 VCR / Camcorder PAUSE deck on the helmet visor.
## Preserves squad pause sync, gamepad Start tap-to-pause / hold-for-loadout,
## Achievements subscreen, touch button sizing and focus navigation.

const LOADOUT_HOLD := 0.4

var _deck: _PauseDeck
var _resume_button: Button
var _context_label: Label
var _glyph_bar: RunTheme.KeyGlyphBar
var _remote: _RemotePauseBanner
var _remote_resume: Button
var _remote_layer: CanvasLayer
var _start_held := false
var _start_device := -1
var _start_time := 0.0
## Radio settings: under the glyph bar with keys and mouse, a second column
## beside the main switches on touch so 44 CSS px rows fit a landscape phone.
var _box: VBoxContainer
var _columns := HBoxContainer.new()
var _main_col := VBoxContainer.new()
var _radio_col := VBoxContainer.new()
var _voice: FrontEndTheme.MeterSlider


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	if Net.dedicated or DisplayServer.get_name() == "headless":
		visible = false
		set_process(false)
		set_process_input(false)
		return

	var shade := _PauseScrim.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.theme = BroadcastUI.theme()
	add_child(center)

	_deck = _PauseDeck.new()
	_deck.custom_minimum_size = Vector2(366, 0)
	_deck.resized.connect(func(): _deck.pivot_offset = _deck.size * 0.5)
	center.add_child(_deck)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_deck.add_child(box)

	# VCR PAUSE transport header.
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var pause_icon := _PauseGlyph.new()
	head.add_child(pause_icon)

	var title := Label.new()
	title.text = "PAUSE"
	BroadcastUI.text(title, 36, RunTheme.AMBER, 2)
	head.add_child(title)

	_context_label = Label.new()
	_context_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	BroadcastUI.text(_context_label, 16, RunTheme.CYAN)
	box.add_child(_context_label)

	var top_rule := ColorRect.new()
	top_rule.color = Color(RunTheme.AMBER, 0.30)
	top_rule.custom_minimum_size = Vector2(0, 1)
	top_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top_rule)

	_box = box
	_columns.add_theme_constant_override("separation", 14)
	box.add_child(_columns)
	_main_col.add_theme_constant_override("separation", 10)
	_main_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns.add_child(_main_col)
	_radio_col.add_theme_constant_override("separation", 10)
	_radio_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var main_box := _main_col
	_resume_button = _button(main_box, ">  RESUME", _resume, RunTheme.AMBER, true, false)
	var feats: Button
	feats = _button(main_box, "*  FEATS", func():
		var screen := FeatsScreen.new()
		_deck.hide()
		screen.closed.connect(func():
			_deck.show()
			if is_instance_valid(feats):
				feats.grab_focus())
		add_child(screen), RunTheme.CYAN, false, false)
	_button(main_box, "«  MAIN MENU", _main_menu, RunTheme.CYAN, false, false)
	if not OS.has_feature("web"):
		_button(main_box, "X  QUIT", get_tree().quit, RunTheme.DANGER, false, true)

	var rule := ColorRect.new()
	rule.color = Color(RunTheme.MUTED, 0.22)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)

	_glyph_bar = RunTheme.KeyGlyphBar.new()
	_glyph_bar.font_size = 15
	_glyph_bar.custom_minimum_size = Vector2(0, 24)
	box.add_child(_glyph_bar)

	_glyph_bar.visible = not FrontEndTheme.touch_glyphs()
	box.add_child(_radio_col)
	var voice := FrontEndTheme.MeterSlider.new(
		"DISPATCH GAIN", 0.0, 1.0, Settings.voice_volume,
		func(value: float):
			Settings.voice_volume = value
			Settings.apply()
			Settings.queue_save(),
		func(value: float) -> String: return "%d%%" % roundi(value * 100.0)
	)
	_voice = voice
	_radio_col.add_child(voice)
	_radio_col.add_child(FrontEndTheme.RockerSwitch.new("RADIO SUBTITLES", Settings.dispatch_subtitles,
		func(enabled: bool):
			Settings.dispatch_subtitles = enabled
			Settings.queue_save()))
	var reset_tips := _button(_radio_col, "RESET RADIO TIPS", Settings.reset_dispatch_lessons, RunTheme.CYAN, false, true)
	reset_tips.pressed.connect(func(): reset_tips.text = "RADIO TIPS RESET")

	visible = false

	# Squad remote-pause overlay (layer 19).
	_remote = _RemotePauseBanner.new()
	_remote.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_remote.offset_left = -250
	_remote.offset_right = 250
	_remote.offset_top = -34
	_remote.offset_bottom = 34
	_remote.visible = false
	_remote_layer = CanvasLayer.new()
	_remote_layer.layer = 19
	_remote_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_remote_layer)
	_remote_layer.add_child(_remote)

	_remote_resume = Button.new()
	_remote_resume.text = ">  RESUME"
	_remote_resume.theme = BroadcastUI.theme()
	RunTheme.style_key_button(_remote_resume, RunTheme.AMBER, true, false)
	BroadcastUI.animate_button(_remote_resume)
	_remote_resume.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_remote_resume.offset_left = -104
	_remote_resume.offset_right = 104
	_remote_resume.offset_top = 46
	_remote_resume.pressed.connect(func(): GameManager.request_pause(false))
	_remote_resume.hide()
	_remote_layer.add_child(_remote_resume)

	TouchInput.layout_changed.connect(_layout_buttons)
	_layout_buttons()
	GameManager.global_pause_changed.connect(_on_global_pause)


func _layout_buttons() -> void:
	if _resume_button == null:
		return
	var touch := TouchInput.enabled
	var target := maxf(46.0, FrontEndTheme.touch_target())
	var radio_parent: Control = _columns if touch else _box
	if _radio_col.get_parent() != radio_parent:
		_radio_col.reparent(radio_parent, false)
		if not touch:
			_box.move_child(_radio_col, -1)
	_deck.custom_minimum_size.x = 700.0 if touch else 366.0
	for control: Control in _main_col.get_children() + _radio_col.get_children():
		if control is Button:
			control.custom_minimum_size.y = target if touch or not control is FrontEndTheme.RockerSwitch else 34.0
	_voice.set_track_height(target if touch else 22.0)
	_remote_resume.offset_bottom = _remote_resume.offset_top + target


func _on_global_pause(paused: bool, by: String) -> void:
	if _remote == null:
		return
	_remote.caller = by.to_upper()
	_remote.visible = paused and not visible
	_remote_resume.visible = _remote.visible and TouchInput.enabled
	if not paused and visible:
		MenuState.close(self)


func _button(box: Control, text: String, action: Callable, accent: Color, primary: bool, quiet: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 46
	RunTheme.style_key_button(button, accent, primary, quiet)
	BroadcastUI.animate_button(button)
	button.pressed.connect(action)
	box.add_child(button)
	return button


func _input(event: InputEvent) -> void:
	if Net.dedicated or DisplayServer.get_name() == "headless":
		return
	if event is InputEventJoypadButton and event.is_action("pause") and not GameManager.awaiting_tape_choice:
		if _start_held and event.device == _start_device and event.is_released():
			get_viewport().set_input_as_handled()
			_start_held = false
			if not event.is_canceled() and _start_time < LOADOUT_HOLD and InventoryMenu.can_open():
				toggle_pause()
			return
		if event.is_pressed() and InventoryMenu.can_open() and not GameManager.global_paused:
			get_viewport().set_input_as_handled()
			Settings.using_gamepad = true
			_start_held = true
			_start_device = event.device
			_start_time = 0.0
			return
	var pause_pressed := event.is_action_pressed("pause")
	var cancel_open_menu := visible and event.is_action_pressed("ui_cancel")
	var can_toggle := not GameManager.awaiting_tape_choice or visible or GameManager.global_paused
	if can_toggle and (pause_pressed or cancel_open_menu) and not event.is_echo():
		if InventoryMenu.blocks_gameplay_actions():
			return
		if not MenuState.stack.is_empty() and MenuState.stack.back() != self:
			return
		get_viewport().set_input_as_handled()
		toggle_pause()


func _process(delta: float) -> void:
	if visible and _glyph_bar:
		_glyph_bar.visible = not FrontEndTheme.touch_glyphs()
		if _glyph_bar.visible:
			_glyph_bar.items = [
				[BroadcastUI.input_hint("inventory"), "RIG", RunTheme.CYAN],
				[BroadcastUI.input_hint("pause"), "RESUME", RunTheme.AMBER],
			]
	if not _start_held or _start_time >= LOADOUT_HOLD:
		return
	if not InventoryMenu.can_open() or GameManager.global_paused:
		_start_time = LOADOUT_HOLD
		return
	_start_time += delta
	if _start_time >= LOADOUT_HOLD:
		InventoryMenu.open_from_gamepad()


func toggle_pause() -> void:
	Sound.play("ui_click")
	if visible:
		_resume()
	elif GameManager.global_paused:
		GameManager.request_pause(false)
	else:
		if _context_label:
			var dist := Maps.display_name(GameManager.map_id)
			var w := maxi(1, WeatherManager.wave)
			_context_label.text = "%s  //  WAVE %02d" % [dist, w]
		if _deck:
			_deck.scale = Vector2.ONE * minf(RunTheme.hud_scale(), 1.12)
		MenuState.open(self)
		if _deck:
			BroadcastUI.reveal(_deck)
		GameManager.request_pause(true)
		if _remote:
			_remote.visible = false
		if _remote_resume:
			_remote_resume.hide()


func focus_default() -> void:
	if _resume_button:
		_resume_button.grab_focus()


func _resume() -> void:
	MenuState.close(self)
	GameManager.request_pause(false)


func _main_menu() -> void:
	GameManager.request_pause(false)
	MenuState.reset()
	GameManager.run_active = false
	GameManager.mutations.clear()
	WeatherManager.stop()
	TouchInput.release_pointer()
	Net.leave()
	SceneLoader.cut_to("res://ui/title.tscn")


# ------------------------------------------------------------------ widgets
class _PauseScrim extends Control:
	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, Color(0.012, 0.020, 0.030, 0.72))
		RunTheme.draw_visor_rails(self, rect, RunTheme.AMBER, 34.0, 26.0, 26.0)


class _PauseDeck extends PanelContainer:
	func _init() -> void:
		var pad := StyleBoxEmpty.new()
		pad.content_margin_left = 24
		pad.content_margin_right = 24
		pad.content_margin_top = 20
		pad.content_margin_bottom = 18
		add_theme_stylebox_override("panel", pad)

	func _draw() -> void:
		RunTheme.draw_instrument_chassis(self, Rect2(Vector2.ZERO, size), RunTheme.AMBER, true)
		RunTheme.draw_led(self, Vector2(size.x - 24.0, 24.0), 4.0, RunTheme.AMBER, true)


class _PauseGlyph extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(22, 26)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		draw_rect(Rect2(2, 3, 6, 20), RunTheme.AMBER)
		draw_rect(Rect2(13, 3, 6, 20), RunTheme.AMBER)


class _RemotePauseBanner extends Control:
	var caller := "":
		set(v):
			if caller != v:
				caller = v
				queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		RunTheme.draw_instrument_chassis(self, rect, RunTheme.AMBER, false)
		RunTheme.draw_led(self, Vector2(24.0, size.y * 0.5), 4.5, RunTheme.AMBER, true)
		draw_string(RunTheme.FONT, Vector2(0.0, size.y * 0.5 + 10.0),
			"|| PAUSED  ·  " + caller, HORIZONTAL_ALIGNMENT_CENTER, size.x, 28, RunTheme.AMBER)
