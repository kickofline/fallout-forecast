extends Control
## Cloud Play Lobby: Decon Bay 04 — a live 3D 4-locker squad ready-room where
## all 1-4 hazmat survivors stand in their real suit colors/skins with visual
## ready beacons & stances, above a Forecast Vote strip and Radio Teletype log.
##
## Net owns the roster; this screen only reflects it and sends player requests.

const TITLE_SCENE := "res://ui/title.tscn"
const RETRO_SCREEN := preload("res://retro/retro_screen.tscn")
const QUICK := [
	["RDY?", "READY?"],
	["1 SEC", "ONE SEC"],
	["GO!", "LET'S GO"],
	["GG", "GG"],
]

var _bay: LobbyBay3D
var _shell: MarginContainer
var _nameplate_layer: Control
var _nameplates: Array[Dictionary] = []
var _suit_drawer: PanelContainer
var _suit_rig: SuitRigDrawer
var _suit_toggle: Button
var _suit_open := false
var _preview_override := {} # {"color": int, "skin": int, "locked": bool}

var _status_led: FrontEndTheme.StatusLed
var _status_label: Label
var _squad_pips: FrontEndTheme.VotePips
var _name_edit: LineEdit
var _ready_button: Button
var _force_button: Button
var _leave_button: Button

var _vote_panel: PanelContainer
var _map_heading: Label
var _map_status: Label
var _map_button: Button
var _vote_row: HBoxContainer
var _vote_maps: Array[Dictionary] = []
var _vote_cards: Array[Button] = []
var _vote_pips: Array[FrontEndTheme.VotePips] = []
var _map_picker: MapSelect

var _chat_panel: PanelContainer
var _chat_log := RichTextLabel.new()
var _chat_edit := LineEdit.new()
var _leaving := false
var _dragging_suit := false
var _ordered_slots: Array[Dictionary] = []
var _touch_targets: Array[Control] = []
var _chat_heading_row: HBoxContainer
var _chat_quick_row: HBoxContainer
var _quick_buttons: Array[Button] = []
var _deck: HBoxContainer
var _suit_aligner: VBoxContainer
var _chat_log_frame: PanelContainer
var _id_label: Label


func _ready() -> void:
	theme = FrontEndTheme.make_theme()
	TouchInput.release_pointer()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if Net.dedicated:
		set_process(false)
		return

	# 1. Live 3D Decon Bay 04 backdrop
	_bay = LobbyBay3D.new()
	add_child(_bay)

	# Bottom/top dark glass scrim so 3D squad pops while overlays stay razor-sharp
	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var smat := ShaderMaterial.new()
	var sshader := Shader.new()
	sshader.code = """shader_type canvas_item;
void fragment() {
	float top = (1.0 - smoothstep(0.0, .14, UV.y)) * .62;
	float bot = smoothstep(.60, .86, UV.y) * .78;
	COLOR = vec4(.014, .022, .032, clamp(top + bot, 0.0, .86));
}"""
	smat.shader = sshader
	scrim.material = smat
	add_child(scrim)

	# 2. Projected 3D Squad Nameplates Layer (aligned under each locker bay)
	_nameplate_layer = Control.new()
	_nameplate_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_nameplate_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_nameplate_layer)
	_build_bay_nameplates()

	# 3. Main HUD Shell (Top Bar + Optional Suit Drawer + Bottom Console Deck)
	_shell = MarginContainer.new()
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shell.add_theme_constant_override("margin_left", 18)
	_shell.add_theme_constant_override("margin_right", 18)
	_shell.add_theme_constant_override("margin_top", 12)
	_shell.add_theme_constant_override("margin_bottom", 12)
	_shell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_shell)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 8)
	root_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shell.add_child(root_box)
	BroadcastUI.reveal(root_box)

	_build_top_bar(root_box)

	# Middle open window over the 3D squad bays (holds expandable Suit Rig Drawer on left)
	var mid := Control.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_box.add_child(mid)
	_build_suit_drawer(mid)

	# Bottom console deck: Forecast Vote Board + Radio Teletype Comms
	var deck := HBoxContainer.new()
	_deck = deck
	deck.add_theme_constant_override("separation", 10)
	deck.custom_minimum_size.y = 176.0
	root_box.add_child(deck)
	_build_vote_panel(deck)
	_build_chat(deck)

	# Subtle VHS interface scanlines matching Title
	if DisplayServer.get_name() != "headless":
		var retro := RETRO_SCREEN.instantiate() as CanvasLayer
		retro.interface_only = true
		retro.get_node("VHS").hide()
		add_child(retro)

	for control in _touch_targets:
		control.set_meta(&"desk_minimum", control.custom_minimum_size)
	TouchInput.layout_changed.connect(_layout_touch_actions)
	_layout_touch_actions()

	Net.chat_received.connect(_on_chat)
	Net.roster_changed.connect(_refresh)
	Net.run_started.connect(_on_run_started)
	Net.server_closed.connect(_on_server_closed)
	Net.connection_failed.connect(_on_connection_failed)
	SceneLoader.load_failed.connect(_on_load_failed)
	_refresh()
	var primary: Button = _ready_button if _ready_button.visible else _leave_button
	primary.grab_focus()


func _build_top_bar(parent: Control) -> void:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, Color(FrontEndTheme.AMBER, 0.45), 3, 12, 6))
	parent.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	bar.add_child(row)

	# Bay title & readiness pip counter
	var left_info := HBoxContainer.new()
	left_info.add_theme_constant_override("separation", 8)
	row.add_child(left_info)
	_status_led = FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.ACID, true)
	_status_led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left_info.add_child(_status_led)
	left_info.add_child(FrontEndTheme.label("DECON BAY 04", 26, FrontEndTheme.AMBER_BRIGHT, 1))
	_squad_pips = FrontEndTheme.VotePips.new(Net.MAX_PLAYERS, FrontEndTheme.ACID)
	_squad_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left_info.add_child(_squad_pips)
	_status_label = FrontEndTheme.label("0/4", 19, FrontEndTheme.ACID, 1)
	_status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left_info.add_child(_status_label)

	# Inline Callsign badge
	var id_lbl := FrontEndTheme.label("ID", 17, FrontEndTheme.CYAN, 1)
	id_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(id_lbl)
	_id_label = id_lbl
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name if Settings.player_name != "" else Net.local_name
	_name_edit.placeholder_text = "CALLSIGN"
	_name_edit.max_length = 18
	_name_edit.custom_minimum_size = Vector2(142, 32)
	_name_edit.text_submitted.connect(func(value: String):
		Sound.play("ui_click")
		_on_name_commit(value))
	BroadcastUI.focus_sound(_name_edit)
	_name_edit.focus_exited.connect(func(): _on_name_commit(_name_edit.text))
	row.add_child(_name_edit)
	_touch_targets.append(_name_edit)

	# Suit Gear Locker Toggle
	_suit_toggle = _switch(row, "SUIT RIG", _toggle_suit_drawer, "system", 36, true)
	_suit_toggle.custom_minimum_size.x = 96

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	# Primary Squad Action Switches
	_ready_button = _switch(row, "READY", _on_ready, "primary", 36, false)
	_ready_button.custom_minimum_size.x = 132
	_ready_button.alignment = HORIZONTAL_ALIGNMENT_CENTER

	_force_button = _switch(row, "START", _on_force, "hazard", 36, false)
	_force_button.custom_minimum_size.x = 104
	_force_button.alignment = HORIZONTAL_ALIGNMENT_CENTER

	_leave_button = _switch(row, "LEAVE", _on_leave, "ghost", 36, true)
	_leave_button.custom_minimum_size.x = 84
	_leave_button.alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_bay_nameplates() -> void:
	_nameplates.clear()
	for i in LobbyBay3D.SLOT_COUNT:
		var plate := PanelContainer.new()
		plate.custom_minimum_size = Vector2(156, 46)
		plate.size = Vector2(156, 46)
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.02, 0.032, 0.045, 0.80), Color(FrontEndTheme.MUTED, 0.25), 3, 8, 4))
		_nameplate_layer.add_child(plate)

		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.add_child(col)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 6)
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(top)

		var led := FrontEndTheme.StatusLed.new(7.5, FrontEndTheme.AMBER, false)
		led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(led)

		var callsign := FrontEndTheme.label("BAY 0%d" % (i + 1), 19, FrontEndTheme.MUTED, 1)
		callsign.clip_text = true
		callsign.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		callsign.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(callsign)

		var bot := HBoxContainer.new()
		bot.add_theme_constant_override("separation", 6)
		bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(bot)

		var chip := ColorRect.new()
		chip.custom_minimum_size = Vector2(10, 10)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.color = Color(0.2, 0.25, 0.3, 0.5)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bot.add_child(chip)

		var skin_lbl := FrontEndTheme.label("OPEN", 15, FrontEndTheme.MUTED, 0)
		skin_lbl.clip_text = true
		skin_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bot.add_child(skin_lbl)

		var state_lbl := FrontEndTheme.label("", 15, FrontEndTheme.ACID, 1)
		state_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		bot.add_child(state_lbl)

		_nameplates.append({
			"panel": plate,
			"led": led,
			"name": callsign,
			"chip": chip,
			"skin": skin_lbl,
			"state": state_lbl,
		})


func _build_suit_drawer(parent: Control) -> void:
	var aligner := VBoxContainer.new()
	_suit_aligner = aligner
	aligner.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	aligner.offset_left = 0
	aligner.offset_right = 330
	aligner.alignment = BoxContainer.ALIGNMENT_CENTER
	aligner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(aligner)

	_suit_drawer = PanelContainer.new()
	_suit_drawer.custom_minimum_size.x = 326
	_suit_drawer.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.AMBER, 3, 12, 10))
	_suit_drawer.hide()
	aligner.add_child(_suit_drawer)
	_suit_drawer.add_child(FrontEndTheme.CrtCornerOverlay.new(Color(FrontEndTheme.AMBER, 0.55), 8.0))

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_suit_drawer.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	col.add_child(head)
	head.add_child(FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.AMBER, true))
	var title := FrontEndTheme.label("SUIT LOCKER RIG", 22, FrontEndTheme.AMBER_BRIGHT, 1)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_btn := _switch(head, "DONE", _toggle_suit_drawer, "primary", 28, true)
	close_btn.custom_minimum_size.x = 62
	close_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER

	col.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.30)))

	_suit_rig = SuitRigDrawer.new(true)
	_suit_rig.changed.connect(_on_suit_changed)
	_suit_rig.preview_changed.connect(_on_suit_preview)
	col.add_child(_suit_rig)


func _build_vote_panel(parent: Control) -> void:
	_vote_panel = PanelContainer.new()
	_vote_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vote_panel.size_flags_stretch_ratio = 1.28
	_vote_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, Color(FrontEndTheme.AMBER, 0.40), 3, 12, 8))
	parent.add_child(_vote_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_vote_panel.add_child(col)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	col.add_child(header)

	var led := FrontEndTheme.StatusLed.new(7.5, FrontEndTheme.AMBER, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(led)

	_map_heading = FrontEndTheme.label("FORECAST VOTE", 19, FrontEndTheme.AMBER_BRIGHT, 1)
	header.add_child(_map_heading)

	_map_status = FrontEndTheme.label("", 17, FrontEndTheme.CYAN, 1)
	_map_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_map_status.clip_text = true
	_map_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_map_status)

	_map_button = _switch(header, "MAP BOARD", _open_maps, "channel", 26, true)
	_map_button.custom_minimum_size.x = 96
	_map_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_map_button.add_theme_font_size_override("font_size", 16)

	_vote_row = HBoxContainer.new()
	_vote_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vote_row.add_theme_constant_override("separation", 6)
	col.add_child(_vote_row)

	_vote_maps = Maps.available()
	_vote_maps.append(Maps.RANDOM)
	for map in _vote_maps:
		_build_vote_card(_vote_row, map)


func _build_vote_card(parent: Control, map: Dictionary) -> void:
	var card := Button.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 120)
	card.pressed.connect(func(): Net.vote_for_map(str(map.id)))
	FrontEndTheme.wire_switch(card, "ui_click")
	parent.add_child(card)
	_vote_cards.append(card)

	var inset := MarginContainer.new()
	inset.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, 6)
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(inset)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.add_child(box)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top)
	var ch := FrontEndTheme.label("CH " + str(map.channel), 15, map.accent, 0)
	ch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(ch)

	var monitor := ColorRect.new()
	monitor.clip_contents = true
	monitor.custom_minimum_size.y = 48
	monitor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	monitor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(monitor)
	var preview_path := str(map.preview)
	if preview_path != "" and ResourceLoader.exists(preview_path, "Texture2D"):
		var preview := TextureRect.new()
		preview.texture = load(preview_path) as Texture2D
		preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		monitor.add_child(preview)
	else:
		var material := ShaderMaterial.new()
		material.shader = MapSelect._shared_monitor_shader()
		material.set_shader_parameter("tint", map.accent)
		monitor.material = material

	var title := FrontEndTheme.label(str(map.name), 17, FrontEndTheme.PAPER, 1)
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(title)

	var pips := FrontEndTheme.VotePips.new(Net.MAX_PLAYERS, map.accent)
	box.add_child(pips)
	_vote_pips.append(pips)


func _build_chat(parent: Control) -> void:
	_chat_panel = PanelContainer.new()
	_chat_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_panel.size_flags_stretch_ratio = 0.92
	_chat_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, Color(FrontEndTheme.CYAN, 0.38), 3, 12, 8))
	parent.add_child(_chat_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	_chat_panel.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 5)
	v.add_child(top)
	_chat_heading_row = top
	var led := FrontEndTheme.StatusLed.new(7.5, FrontEndTheme.CYAN, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(led)
	var heading := FrontEndTheme.label("RADIO LOG", 18, FrontEndTheme.CYAN, 1)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	for pair: Array in QUICK:
		var b := _switch(top, str(pair[0]), func(): Net.send_chat(str(pair[1])), "channel", 24, true)
		b.add_theme_font_size_override("font_size", 15)
		_quick_buttons.append(b)

	_chat_quick_row = HBoxContainer.new()
	_chat_quick_row.add_theme_constant_override("separation", 5)
	_chat_quick_row.hide()
	v.add_child(_chat_quick_row)

	var log_frame := PanelContainer.new()
	_chat_log_frame = log_frame
	log_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_frame.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.012, 0.022, 0.032, 0.92), Color(FrontEndTheme.CYAN, 0.22), 1, 8, 4))
	v.add_child(log_frame)
	_chat_log.bbcode_enabled = false
	_chat_log.scroll_following = true
	_chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_log.add_theme_font_override("normal_font", BroadcastUI.FONT)
	_chat_log.add_theme_font_size_override("normal_font_size", 18)
	_chat_log.add_theme_color_override("default_color", FrontEndTheme.PAPER)
	log_frame.add_child(_chat_log)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	_chat_edit.placeholder_text = "TX // MESSAGE..."
	_chat_edit.custom_minimum_size.y = 30
	BroadcastUI.focus_sound(_chat_edit)
	_chat_edit.max_length = Net.CHAT_MAX
	_chat_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_edit.text_submitted.connect(_send_chat)
	row.add_child(_chat_edit)
	_touch_targets.append(_chat_edit)
	var send := _switch(row, "TX", func(): _send_chat(_chat_edit.text, false), "system", 30, true)
	send.custom_minimum_size.x = 56
	send.alignment = HORIZONTAL_ALIGNMENT_CENTER

	for line in Net.chat_log:
		_on_chat(str(line[0]), str(line[1]))
	_chat_panel.visible = Net.is_online()


func _process(_delta: float) -> void:
	if _bay == null or _nameplates.is_empty():
		return
	var view_sz := size
	var pad_w := clampf(view_sz.x * 0.172, 156.0, 204.0)
	for i in _nameplates.size():
		var plate := _nameplates[i].panel as PanelContainer
		var uv := _bay.get_bay_screen_uv(i, -0.02)
		var show_plate := not is_instance_valid(_map_picker) and uv.x >= 0.0 and uv.x <= 1.0
		if _suit_open:
			var is_mine := i < _ordered_slots.size() and bool(_ordered_slots[i].get("local", false))
			show_plate = show_plate and is_mine
		plate.visible = show_plate
		if show_plate:
			plate.custom_minimum_size.x = pad_w
			plate.size.x = pad_w
			var px := clampf(uv.x * view_sz.x - pad_w * 0.5, 16.0, view_sz.x - pad_w - 16.0)
			var deck_top := _deck.global_position.y - 52.0 if _deck and _deck.global_position.y > 120.0 else view_sz.y - 244.0
			var py := clampf(uv.y * view_sz.y + 4.0, 74.0, deck_top)
			plate.position = Vector2(px, py)


func _toggle_suit_drawer() -> void:
	_suit_open = not _suit_open
	_suit_drawer.visible = _suit_open
	if _bay:
		_bay.set_suit_focus(_suit_open)
	if _suit_open:
		_suit_rig.refresh_locks()
		_suit_rig.focus_selected()
		Sound.play("vcr_whirr", -20.0, 1.3)
	else:
		_preview_override.clear()
		_sync_3d_squad()
		_suit_toggle.grab_focus()
		Sound.play("vcr_whirr", -22.0, 1.1)


func _on_suit_preview(c: int, view_skin: int, locked: bool) -> void:
	_preview_override = {"color": c, "skin": view_skin, "locked": locked}
	_sync_3d_squad()


func _on_name_commit(new_text: String) -> void:
	var clean := new_text.strip_edges().left(18)
	if clean == "":
		return
	Settings.player_name = clean
	Settings.save()
	Net.set_display_name(clean)


func _refresh() -> void:
	if _leaving:
		return
	var online := Net.is_online()
	var all_ready := not Net.roster.is_empty()
	for peer_id in Net.roster:
		if not _is_ready(int(peer_id)):
			all_ready = false

	_ready_button.visible = online
	_force_button.visible = online and not all_ready
	var me_ready := _is_ready(Net.local_id())
	_ready_button.text = "UNREADY" if me_ready else "READY UP"
	FrontEndTheme.style_switch(_ready_button, "ready" if me_ready else "primary", false)

	var ready_n := _ready_count()
	_squad_pips.count = ready_n
	_squad_pips.mine = false
	if Net.is_offline():
		_status_led.color = FrontEndTheme.DANGER
		_status_led.blink_hz = 2.5
		_status_label.text = Net.last_error.to_upper() if Net.last_error != "" else "OFFLINE"
		_status_label.add_theme_color_override("font_color", FrontEndTheme.DANGER)
	else:
		_status_led.color = FrontEndTheme.ACID if all_ready else FrontEndTheme.AMBER
		_status_led.blink_hz = 0.0 if all_ready else 1.4
		_status_label.text = "%d/%d READY" % [ready_n, Net.roster.size()]
		_status_label.add_theme_color_override("font_color", FrontEndTheme.ACID if all_ready else FrontEndTheme.AMBER_BRIGHT)

	var voting := online and Net.lobby_votes_enabled
	_vote_row.visible = voting
	_map_button.visible = voting
	if voting:
		var pick := Maps.display_name(Net.lobby_my_vote) if not Net.lobby_my_vote.is_empty() else "NONE"
		_map_status.text = "PICK: " + pick
		_refresh_vote_cards()
	else:
		_map_status.text = Maps.display_name(Net.lobby_map_id) if online else "OFFLINE"

	_chat_panel.visible = online

	# Build ordered 4-slot squad array (local player + teammates sorted by peer_id)
	var ids := Net.roster.keys()
	ids.sort()
	_ordered_slots.clear()
	for i in LobbyBay3D.SLOT_COUNT:
		if i < ids.size():
			var pid := int(ids[i])
			var info: Dictionary = Net.roster[pid]
			var is_local := pid == Net.local_id()
			var col_idx := int(info.get("color", pid))
			var skin_idx := int(info.get("skin", 0))
			var locked := false
			if is_local and _suit_open and not _preview_override.is_empty():
				col_idx = int(_preview_override.color)
				skin_idx = int(_preview_override.skin)
				locked = bool(_preview_override.locked)
			_ordered_slots.append({
				"occupied": true,
				"peer_id": pid,
				"local": is_local,
				"name": str(info.get("name", "PLAYER")).to_upper(),
				"ready": bool(info.get("ready", false)),
				"color": col_idx,
				"skin": skin_idx,
				"locked_preview": locked,
			})
		else:
			_ordered_slots.append({"occupied": false})

	_sync_3d_squad()
	_sync_nameplates()
	_sync_picker()


func _sync_3d_squad() -> void:
	if _bay == null:
		return
	for slot in _ordered_slots:
		if bool(slot.get("local", false)) and _suit_open and not _preview_override.is_empty():
			slot["color"] = int(_preview_override.color)
			slot["skin"] = int(_preview_override.skin)
			slot["locked_preview"] = bool(_preview_override.locked)
	_bay.update_squad(_ordered_slots)


func _sync_nameplates() -> void:
	for i in _nameplates.size():
		var np := _nameplates[i]
		var slot: Dictionary = _ordered_slots[i] if i < _ordered_slots.size() else {"occupied": false}
		var occupied := bool(slot.get("occupied", false))
		var panel := np.panel as PanelContainer
		var led := np.led as FrontEndTheme.StatusLed
		var name_lbl := np.name as Label
		var chip := np.chip as ColorRect
		var skin_lbl := np.skin as Label
		var state_lbl := np.state as Label
		if occupied:
			var ready := bool(slot.get("ready", false))
			var is_local := bool(slot.get("local", false))
			var accent := FrontEndTheme.ACID if ready else (FrontEndTheme.AMBER if is_local else FrontEndTheme.CYAN)
			panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.02, 0.034, 0.048, 0.86), accent, 3, 8, 4))
			led.color = FrontEndTheme.ACID if ready else FrontEndTheme.AMBER
			led.lit = true
			led.blink_hz = 0.0 if ready else 1.8
			name_lbl.text = str(slot.name) + (" *" if is_local else "")
			name_lbl.add_theme_color_override("font_color", FrontEndTheme.AMBER_BRIGHT if is_local else FrontEndTheme.PAPER)
			chip.visible = true
			chip.color = Cosmetics.color(int(slot.color))
			skin_lbl.text = Cosmetics.skin_name(int(slot.skin))
			skin_lbl.add_theme_color_override("font_color", FrontEndTheme.MUTED)
			state_lbl.text = "SEALED" if ready else "WAIT"
			state_lbl.add_theme_color_override("font_color", FrontEndTheme.ACID if ready else FrontEndTheme.AMBER)
		else:
			panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.015, 0.022, 0.030, 0.52), Color(FrontEndTheme.MUTED, 0.20), 2, 8, 4))
			led.color = FrontEndTheme.MUTED
			led.lit = false
			led.blink_hz = 0.0
			name_lbl.text = "BAY 0%d" % (i + 1)
			name_lbl.add_theme_color_override("font_color", Color(FrontEndTheme.MUTED, 0.55))
			chip.visible = false
			skin_lbl.text = "STANDBY"
			skin_lbl.add_theme_color_override("font_color", Color(FrontEndTheme.MUTED, 0.45))
			state_lbl.text = ""


func _refresh_vote_cards() -> void:
	for i in _vote_maps.size():
		var id := str(_vote_maps[i].id)
		var accent: Color = _vote_maps[i].accent
		var selected := id == Net.lobby_my_vote
		var count := int(Net.lobby_vote_counts.get(id, 0))
		var bg := Color(accent.r * 0.22, accent.g * 0.22, accent.b * 0.22, 0.90) if selected else Color(0.035, 0.052, 0.068, 0.86)
		var border := FrontEndTheme.AMBER_BRIGHT if selected else Color(FrontEndTheme.MUTED, 0.30)
		var card := _vote_cards[i]
		card.add_theme_stylebox_override("normal", _vote_card_style(bg, border, 2 if selected else 1))
		card.add_theme_stylebox_override("hover", _vote_card_style(bg.lightened(0.10), FrontEndTheme.AMBER, 2))
		card.add_theme_stylebox_override("pressed", _vote_card_style(bg, FrontEndTheme.AMBER_BRIGHT, 2))
		card.add_theme_stylebox_override("focus", _vote_card_style(Color(FrontEndTheme.AMBER, 0.08), FrontEndTheme.AMBER_BRIGHT, 2))
		_vote_pips[i].count = count
		_vote_pips[i].accent = FrontEndTheme.AMBER_BRIGHT if selected else accent
		_vote_pips[i].mine = selected


func _vote_card_style(bg: Color, border: Color, w: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(w)
	style.border_width_left = maxi(w, 3 if w >= 2 else 2)
	style.set_content_margin_all(0)
	return style


func _open_maps() -> void:
	if _leaving or _map_picker:
		return
	Perf.mark("lobby open maps")
	var scene := load(Maps.SELECT_SCENE) as PackedScene
	_map_picker = scene.instantiate() as MapSelect
	_map_picker.mode = MapSelect.Mode.VOTE if Net.lobby_votes_enabled else MapSelect.Mode.HOST_PICK
	_map_picker.dismissed.connect(_close_maps)
	_shell.hide()
	_nameplate_layer.hide()
	add_child(_map_picker)
	SceneLoader.tracking_wipe()


func _close_maps() -> void:
	if _map_picker:
		_map_picker.hide()
		_map_picker.queue_free()
		_map_picker = null
	_shell.show()
	_nameplate_layer.show()
	_chat_panel.visible = Net.is_online()
	if _map_button.visible:
		_map_button.grab_focus()
	SceneLoader.tracking_wipe()


func _sync_picker() -> void:
	var me := Net.local_id()
	var taken: Array = []
	for peer_id in Net.roster:
		if int(peer_id) != me:
			taken.append(int(Net.roster[peer_id].get("color", -1)))
	var mine: Dictionary = Net.roster.get(me, {})
	_suit_rig.set_value(int(mine.get("color", _suit_rig.color)), int(mine.get("skin", _suit_rig.skin)), taken)


func _on_suit_changed(color: int, skin: int) -> void:
	Settings.suit_color = color
	Settings.suit_skin = skin
	Settings.save()
	Net.set_cosmetic(color, skin)


func _layout_touch_actions() -> void:
	var target := FrontEndTheme.touch_target()
	for control in _touch_targets:
		var initial: Vector2 = control.get_meta(&"desk_minimum")
		control.custom_minimum_size = Vector2(maxf(initial.x, target), maxf(initial.y, target))
	# A landscape phone can't fit the whole top bar with 44 CSS px keys: drop
	# the decorative ID tag and squad pips (the "0/4 READY" count stays).
	_id_label.visible = not TouchInput.enabled
	_squad_pips.visible = not TouchInput.enabled
	if TouchInput.enabled:
		_name_edit.custom_minimum_size.x = 118.0
	_suit_rig.set_touch_target(target)
	_suit_drawer.z_index = 2 if TouchInput.enabled else 0
	var drawer_bg := Color(0.014, 0.022, 0.032, 0.98) if TouchInput.enabled else FrontEndTheme.GLASS_DEEP
	_suit_drawer.add_theme_stylebox_override("panel", FrontEndTheme.bezel(drawer_bg, FrontEndTheme.AMBER, 3, 12, 10))
	if _suit_aligner:
		_suit_aligner.alignment = BoxContainer.ALIGNMENT_BEGIN if TouchInput.enabled else BoxContainer.ALIGNMENT_CENTER
	if _chat_log_frame:
		_chat_log_frame.custom_minimum_size.y = 48.0 if TouchInput.enabled else 0.0
	_chat_quick_row.visible = TouchInput.enabled
	var quick_parent := _chat_quick_row if TouchInput.enabled else _chat_heading_row
	for button in _quick_buttons:
		if button.get_parent() != quick_parent:
			button.reparent(quick_parent, false)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL if TouchInput.enabled else Control.SIZE_FILL


func _is_ready(peer_id: int) -> bool:
	var info: Dictionary = Net.roster.get(peer_id, {})
	return bool(info.get("ready", false))


func _switch(parent: Control, caption: String, action: Callable, role := "default", height := 36, quiet := false) -> Button:
	var b := Button.new()
	b.text = caption
	b.custom_minimum_size.y = height
	FrontEndTheme.style_switch(b, role, quiet)
	FrontEndTheme.wire_switch(b, "ui_click")
	b.pressed.connect(action)
	parent.add_child(b)
	_touch_targets.append(b)
	return b


func _send_chat(message: String, sound := true) -> void:
	if message.strip_edges().is_empty():
		return
	if sound:
		Sound.play("ui_click")
	Net.send_chat(message)
	_chat_edit.clear()


func _input(event: InputEvent) -> void:
	if _suit_open and _bay:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_dragging_suit = event.pressed and event.position.x > 350.0
		elif event is InputEventMouseMotion and _dragging_suit:
			_bay.spin_focused(event.relative.x * 0.012)


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_map_picker) or not event.is_action_pressed("ui_cancel") or event.is_echo():
		return
	get_viewport().set_input_as_handled()
	if _suit_open:
		Sound.play("ui_click")
		_toggle_suit_drawer()
		return
	Sound.play("ui_click")
	_on_leave()


func _on_chat(sender: String, text: String) -> void:
	_chat_log.add_text("> %s: %s\n" % [sender.to_upper(), text])


func _on_ready() -> void:
	Net.set_ready(not _is_ready(Net.local_id()))


func _on_force() -> void:
	Net.force_start()


func _on_leave() -> void:
	_leaving = true
	Net.leave()
	SceneLoader.cut_to(TITLE_SCENE)


func _on_run_started() -> void:
	if _leaving:
		return
	_leaving = true
	hide()
	SceneLoader.goto(Maps.RUN_SCENE)


func _on_server_closed() -> void:
	_leaving = true
	Net.leave()
	SceneLoader.cut_to(TITLE_SCENE)


func _on_connection_failed() -> void:
	if Net.last_error == "":
		_on_server_closed()
		return
	_leaving = false
	show()
	_close_maps()
	_refresh()
	_leave_button.grab_focus()


func _on_load_failed(message: String) -> void:
	if _leaving:
		Net.leave()
		Net.last_error = message
		_on_connection_failed()


func _ready_count() -> int:
	var count := 0
	for info: Variant in Net.roster.values():
		if info is Dictionary and bool(info.get("ready", false)):
			count += 1
	return count
