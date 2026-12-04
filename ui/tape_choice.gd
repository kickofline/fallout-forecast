extends CanvasLayer
## The host opens the decision. This screen waits for the local radio call to end.

var _panel: _DecisionPanel
var _prompt: Label
var _continue: Button
var _leave: Button
var _can_choose := false


func _ready() -> void:
	layer = 25
	hide()
	if Net.dedicated or DisplayServer.get_name() == "headless":
		return

	var shade := ColorRect.new()
	shade.color = Color(0.012, 0.020, 0.030, 0.76)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = _DecisionPanel.new()
	_panel.theme = BroadcastUI.theme()
	_panel.resized.connect(func(): _panel.pivot_offset = _panel.size * 0.5)
	center.add_child(_panel)

	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 476.0
	box.add_theme_constant_override("separation", 16)
	_panel.add_child(box)

	_add_label(box, "WX-03  /  STATION 03", 18, RunTheme.CYAN)
	_add_label(box, "THE STORM HAS CLEARED", 36, RunTheme.AMBER)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	box.add_child(row)
	_leave = _add_option(row, "LEAVE", "End the run and see results", false, RunTheme.CYAN)
	_continue = _add_option(row, "ENDLESS", "Stay for more waves", true, RunTheme.AMBER)
	_leave.focus_neighbor_right = _leave.get_path_to(_continue)
	_continue.focus_neighbor_left = _continue.get_path_to(_leave)

	_prompt = _add_label(box, "", 20, RunTheme.PAPER)
	GameManager.tape_choice_changed.connect(_refresh)
	Dispatch.tape_prompt_finished.connect(_refresh)
	Net.roster_changed.connect(_refresh)
	TouchInput.layout_changed.connect(_layout_buttons)
	_layout_buttons()
	_refresh()


func _layout_buttons() -> void:
	var h := maxf(56.0, 44.0 * TouchInput.units_per_css_pixel()) if TouchInput.enabled else 56.0
	_continue.custom_minimum_size.y = h
	_leave.custom_minimum_size.y = h


func _add_label(parent: Control, text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	BroadcastUI.text(label, font_size, color)
	parent.add_child(label)
	return label


func _add_option(row: Control, caption: String, detail: String, keep_playing: bool, accent: Color) -> Button:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)

	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(216, 56)
	RunTheme.style_key_button(button, accent, keep_playing, false)
	BroadcastUI.animate_button(button)
	button.pressed.connect(GameManager.choose_tape.bind(keep_playing))
	column.add_child(button)
	_add_label(column, detail, 17, RunTheme.MUTED)
	return button


func _refresh() -> void:
	var open := GameManager.awaiting_tape_choice and (Dispatch.tape_prompt_ready or not Dispatch.is_processing())
	var was_open := visible
	visible = open
	if not open:
		_can_choose = false
		if was_open and MenuState.stack.is_empty():
			TouchInput.capture_pointer()
		return

	if not was_open:
		_panel.scale = Vector2.ONE * minf(RunTheme.hud_scale(), 1.12)
		BroadcastUI.reveal(_panel)
		Sound.play("vcr_whirr", -10.0)

	var deciding_peer := GameManager.tape_decider()
	var can_choose := not Net.is_online() or multiplayer.get_unique_id() == deciding_peer
	_continue.disabled = not can_choose
	_leave.disabled = not can_choose
	_prompt.visible = not can_choose
	if can_choose:
		if not was_open or not _can_choose:
			_continue.grab_focus()
	else:
		var info: Dictionary = Net.roster.get(deciding_peer, {})
		_prompt.text = "WAITING FOR %s" % str(info.get("name", "HOST")).to_upper()
	_can_choose = can_choose
	TouchInput.release_pointer()


class _DecisionPanel extends PanelContainer:
	func _init() -> void:
		var pad := StyleBoxEmpty.new()
		pad.content_margin_left = 28
		pad.content_margin_right = 28
		pad.content_margin_top = 23
		pad.content_margin_bottom = 26
		add_theme_stylebox_override("panel", pad)

	func _draw() -> void:
		RunTheme.draw_instrument_chassis(self, Rect2(Vector2.ZERO, size), RunTheme.AMBER, true)
