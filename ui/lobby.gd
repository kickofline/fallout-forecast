extends Control
## Cloud Play Lobby: Decon Bay 04 — live 3D 4-locker squad ready-room above a
## Forecast Vote strip and Radio Teletype log. Net owns the roster.

const TITLE_SCENE := "res://ui/title.tscn"
const RETRO_SCREEN := preload("res://retro/retro_screen.tscn")
const QUICK_CAP: PackedStringArray = ["RDY?", "1 SEC", "GO!", "GG"]
const QUICK_MSG: PackedStringArray = ["READY?", "ONE SEC", "LET'S GO", "GG"]

class _Plate extends RefCounted:
	var panel: PanelContainer
	var led: FrontEndTheme.StatusLed
	var callsign: Label
	var chip: ColorRect
	var skin: Label
	var state: Label

var _bay: LobbyBay3D
var _shell: MarginContainer
var _nameplate_layer: Control
var _nameplates: Array[_Plate] = []
var _suit_drawer: PanelContainer
var _suit_rig: SuitRigDrawer
var _suit_toggle: Button
var _suit_open := false
var _status_led: FrontEndTheme.StatusLed
var _status_label: Label
var _squad_pips: FrontEndTheme.VotePips
var _name_edit: LineEdit
var _ready_button: Button
var _force_button: Button
var _leave_button: Button
var _vote_panel: PanelContainer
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
var _desk_mins: Dictionary[Control, Vector2] = {}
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
	_bay = LobbyBay3D.new()
	add_child(_bay)
	FrontEndTheme.shader_rect(self, """shader_type canvas_item;
void fragment() {
	COLOR = vec4(.014, .022, .032, clamp((1.0 - smoothstep(0.0, .14, UV.y)) * .62 + smoothstep(.60, .86, UV.y) * .78, 0.0, .86));
}""")
	_nameplate_layer = BroadcastUI.full_rect(Control.new(), self)
	_build_bay_nameplates()
	_shell = MarginContainer.new()
	BroadcastUI.full_rect(_shell, self)
	_shell.add_theme_constant_override("margin_left", 18)
	_shell.add_theme_constant_override("margin_right", 18)
	_shell.add_theme_constant_override("margin_top", 12)
	_shell.add_theme_constant_override("margin_bottom", 12)
	var root_box := BroadcastUI.vbox(_shell, 8, BoxContainer.ALIGNMENT_BEGIN, true)
	BroadcastUI.reveal(root_box)
	_build_top_bar(root_box)
	var mid := Control.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_box.add_child(mid)
	_build_suit_drawer(mid)
	_deck = BroadcastUI.hbox(root_box, 10)
	_deck.custom_minimum_size.y = 176.0
	_build_vote_panel(_deck)
	_build_chat(_deck)
	if DisplayServer.get_name() != "headless":
		var retro := RETRO_SCREEN.instantiate() as CanvasLayer
		retro.interface_only = true
		retro.get_node("VHS").hide()
		add_child(retro)
	for c: Control in _touch_targets:
		_desk_mins[c] = c.custom_minimum_size
	TouchInput.layout_changed.connect(_layout_touch_actions)
	_layout_touch_actions()
	Net.chat_received.connect(_on_chat)
	Net.roster_changed.connect(_refresh)
	Net.run_started.connect(_on_run_started)
	Net.server_closed.connect(_on_server_closed)
	Net.connection_failed.connect(_on_connection_failed)
	SceneLoader.load_failed.connect(_on_load_failed)
	_refresh()
	(_ready_button if _ready_button.visible else _leave_button).grab_focus()


func _build_top_bar(parent: Control) -> void:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, Color(FrontEndTheme.AMBER, 0.45), 3, 12, 6))
	parent.add_child(bar)
	var row := BroadcastUI.hbox(bar, 10)
	var left := BroadcastUI.hbox(row, 8)
	_status_led = FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.ACID, true)
	_status_led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left.add_child(_status_led)
	BroadcastUI.lbl(left, "DECON BAY 04", 26, FrontEndTheme.AMBER_BRIGHT, 1)
	_squad_pips = FrontEndTheme.VotePips.new(Net.MAX_PLAYERS, FrontEndTheme.ACID)
	_squad_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left.add_child(_squad_pips)
	_status_label = BroadcastUI.lbl(left, "0/4", 19, FrontEndTheme.ACID, 1)
	_id_label = BroadcastUI.lbl(row, "ID", 17, FrontEndTheme.CYAN, 1)
	_name_edit = LineEdit.new()
	_name_edit.text = Settings.player_name if Settings.player_name != "" else Net.local_name
	_name_edit.placeholder_text = "CALLSIGN"
	_name_edit.max_length = 18
	_name_edit.custom_minimum_size = Vector2(142, 32)
	_name_edit.text_submitted.connect(func(v: String) -> void: Sound.play("ui_click"); _on_name_commit(v))
	_name_edit.focus_exited.connect(func() -> void: _on_name_commit(_name_edit.text))
	BroadcastUI.focus_sound(_name_edit)
	row.add_child(_name_edit)
	_touch_targets.append(_name_edit)
	_suit_toggle = _sw(row, "SUIT RIG", _toggle_suit_drawer, "system", 36, true, 96)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	_ready_button = _sw(row, "READY", func() -> void: Net.set_ready(not _is_ready(Net.local_id())), "primary", 36, false, 132, HORIZONTAL_ALIGNMENT_CENTER)
	_force_button = _sw(row, "START", Net.force_start, "hazard", 36, false, 104, HORIZONTAL_ALIGNMENT_CENTER)
	_leave_button = _sw(row, "LEAVE", _on_leave, "ghost", 36, true, 84, HORIZONTAL_ALIGNMENT_CENTER)


func _build_bay_nameplates() -> void:
	_nameplates.clear()
	for i: int in LobbyBay3D.SLOT_COUNT:
		var p := _Plate.new()
		p.panel = PanelContainer.new()
		p.panel.custom_minimum_size = Vector2(156, 46)
		p.panel.size = Vector2(156, 46)
		p.panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.02, 0.032, 0.045, 0.80), Color(FrontEndTheme.MUTED, 0.25), 3, 8, 4))
		_nameplate_layer.add_child(p.panel)
		var col := BroadcastUI.vbox(p.panel, 0, BoxContainer.ALIGNMENT_BEGIN, true)
		var top := BroadcastUI.hbox(col, 6, BoxContainer.ALIGNMENT_BEGIN, true)
		p.led = FrontEndTheme.StatusLed.new(7.5, FrontEndTheme.AMBER, false)
		p.led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(p.led)
		p.callsign = BroadcastUI.lbl(top, "BAY 0%d" % (i + 1), 19, FrontEndTheme.MUTED, 1, HORIZONTAL_ALIGNMENT_LEFT, true)
		p.callsign.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bot := BroadcastUI.hbox(col, 6, BoxContainer.ALIGNMENT_BEGIN, true)
		p.chip = ColorRect.new()
		p.chip.custom_minimum_size = Vector2(10, 10)
		p.chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		p.chip.color = Color(0.2, 0.25, 0.3, 0.5)
		p.chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bot.add_child(p.chip)
		p.skin = BroadcastUI.lbl(bot, "OPEN", 15, FrontEndTheme.MUTED, 0, HORIZONTAL_ALIGNMENT_LEFT, true)
		p.skin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.state = BroadcastUI.lbl(bot, "", 15, FrontEndTheme.ACID, 1, HORIZONTAL_ALIGNMENT_RIGHT)
		_nameplates.append(p)


func _build_suit_drawer(parent: Control) -> void:
	_suit_aligner = BroadcastUI.vbox(parent, 0, BoxContainer.ALIGNMENT_CENTER, true)
	_suit_aligner.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	_suit_aligner.offset_left = 0
	_suit_aligner.offset_right = 330
	_suit_drawer = PanelContainer.new()
	_suit_drawer.custom_minimum_size.x = 326
	_suit_drawer.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.AMBER, 3, 12, 10))
	_suit_drawer.hide()
	_suit_aligner.add_child(_suit_drawer)
	_suit_drawer.add_child(FrontEndTheme.CrtCornerOverlay.new(Color(FrontEndTheme.AMBER, 0.55), 8.0))
	var col := BroadcastUI.vbox(_suit_drawer, 6)
	var head := BroadcastUI.hbox(col, 6)
	head.add_child(FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.AMBER, true))
	BroadcastUI.lbl(head, "SUIT LOCKER RIG", 22, FrontEndTheme.AMBER_BRIGHT, 1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sw(head, "DONE", _toggle_suit_drawer, "primary", 28, true, 62, HORIZONTAL_ALIGNMENT_CENTER)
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
	var col := BroadcastUI.vbox(_vote_panel, 6)
	var head := BroadcastUI.hbox(col, 8)
	var led := FrontEndTheme.StatusLed.new(7.5, FrontEndTheme.AMBER, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(led)
	BroadcastUI.lbl(head, "FORECAST VOTE", 19, FrontEndTheme.AMBER_BRIGHT, 1)
	_map_status = BroadcastUI.lbl(head, "", 17, FrontEndTheme.CYAN, 1, HORIZONTAL_ALIGNMENT_RIGHT, true)
	_map_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_button = _sw(head, "MAP BOARD", _open_maps, "channel", 26, true, 96, HORIZONTAL_ALIGNMENT_CENTER)
	_map_button.add_theme_font_size_override("font_size", 16)
	_vote_row = BroadcastUI.hbox(col, 6)
	_vote_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vote_maps = Maps.available()
	for i: int in _vote_maps.size():
		_build_vote_card(_vote_row, _vote_maps[i])


func _build_vote_card(parent: Control, map: Dictionary) -> void:
	var card := Button.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 120)
	var map_id := str(map["id"])
	card.pressed.connect(func() -> void: Net.vote_for_map(map_id))
	FrontEndTheme.wire_switch(card, "ui_click")
	parent.add_child(card)
	_vote_cards.append(card)
	var inset := MarginContainer.new()
	BroadcastUI.full_rect(inset, card)
	for s: String in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + s, 6)
	var box := BroadcastUI.vbox(inset, 3, BoxContainer.ALIGNMENT_BEGIN, true)
	var acc: Color = map["accent"]
	BroadcastUI.lbl(box, "CH " + str(map["channel"]), 15, acc)
	var mon := ColorRect.new()
	mon.color = FrontEndTheme.INK
	mon.clip_contents = true
	mon.custom_minimum_size.y = 48
	mon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(mon)
	var ppath := str(map["preview"])
	if ppath != "" and ResourceLoader.exists(ppath, "Texture2D"):
		FrontEndTheme.add_camera_feed(mon, load(ppath) as Texture2D)
	else:
		var mat := ShaderMaterial.new()
		mat.shader = MapSelect._shared_monitor_shader()
		mat.set_shader_parameter("tint", acc)
		mon.material = mat
	BroadcastUI.lbl(box, str(map["name"]), 17, FrontEndTheme.PAPER, 1, HORIZONTAL_ALIGNMENT_LEFT, true)
	var pips := FrontEndTheme.VotePips.new(Net.MAX_PLAYERS, acc)
	box.add_child(pips)
	_vote_pips.append(pips)


func _build_chat(parent: Control) -> void:
	_chat_panel = PanelContainer.new()
	_chat_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_panel.size_flags_stretch_ratio = 0.92
	_chat_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, Color(FrontEndTheme.CYAN, 0.38), 3, 12, 8))
	parent.add_child(_chat_panel)
	var v := BroadcastUI.vbox(_chat_panel, 5)
	_chat_heading_row = BroadcastUI.hbox(v, 5)
	var led := FrontEndTheme.StatusLed.new(7.5, FrontEndTheme.CYAN, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chat_heading_row.add_child(led)
	BroadcastUI.lbl(_chat_heading_row, "RADIO LOG", 18, FrontEndTheme.CYAN, 1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i: int in QUICK_CAP.size():
		var msg := QUICK_MSG[i]
		var b := _sw(_chat_heading_row, QUICK_CAP[i], func() -> void: Net.send_chat(msg), "channel", 24, true)
		b.add_theme_font_size_override("font_size", 15)
		_quick_buttons.append(b)
	_chat_quick_row = BroadcastUI.hbox(v, 5)
	_chat_quick_row.hide()
	_chat_log_frame = PanelContainer.new()
	_chat_log_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_log_frame.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.012, 0.022, 0.032, 0.92), Color(FrontEndTheme.CYAN, 0.22), 1, 8, 4))
	v.add_child(_chat_log_frame)
	_chat_log.bbcode_enabled = false
	_chat_log.scroll_following = true
	_chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_log.add_theme_font_override("normal_font", BroadcastUI.FONT)
	_chat_log.add_theme_font_size_override("normal_font_size", 18)
	_chat_log.add_theme_color_override("default_color", FrontEndTheme.PAPER)
	_chat_log_frame.add_child(_chat_log)
	var row := BroadcastUI.hbox(v, 6)
	_chat_edit.placeholder_text = "TX // MESSAGE..."
	_chat_edit.custom_minimum_size.y = 30
	_chat_edit.max_length = Net.CHAT_MAX
	_chat_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_edit.text_submitted.connect(_send_chat)
	BroadcastUI.focus_sound(_chat_edit)
	row.add_child(_chat_edit)
	_touch_targets.append(_chat_edit)
	_sw(row, "TX", func() -> void: _send_chat(_chat_edit.text, false), "system", 30, true, 56, HORIZONTAL_ALIGNMENT_CENTER)
	for line: Variant in Net.chat_log:
		_on_chat(str(line[0]), str(line[1]))
	_chat_panel.visible = Net.is_online()


func _process(_delta: float) -> void:
	if _bay == null or _nameplates.is_empty():
		return
	var vs := size
	var pw := clampf(vs.x * 0.172, 156.0, 204.0)
	var deck_top := _deck.global_position.y - 52.0 if _deck and _deck.global_position.y > 120.0 else vs.y - 244.0
	for i: int in _nameplates.size():
		var plate := _nameplates[i].panel
		var uv := _bay.get_bay_screen_uv(i, -0.02)
		var show_p := not is_instance_valid(_map_picker) and uv.x >= 0.0 and uv.x <= 1.0
		if _suit_open:
			show_p = show_p and i < _ordered_slots.size() and bool(_ordered_slots[i]["local"] if _ordered_slots[i].has("local") else false)
		plate.visible = show_p
		if show_p:
			plate.custom_minimum_size.x = pw
			plate.size.x = pw
			plate.position = Vector2(clampf(uv.x * vs.x - pw * 0.5, 16.0, vs.x - pw - 16.0), clampf(uv.y * vs.y + 4.0, 74.0, deck_top))


func _toggle_suit_drawer() -> void:
	_suit_open = not _suit_open
	_suit_drawer.visible = _suit_open
	if _bay:
		_bay.set_suit_focus(_suit_open)
	if _suit_open:
		_suit_rig.focus_selected()
		Sound.play("vcr_whirr", -20.0, 1.3)
	else:
		if _bay: _bay.update_squad(_ordered_slots)
		_suit_toggle.grab_focus()
		Sound.play("vcr_whirr", -22.0, 1.1)


func _on_suit_preview(color: int, skin: int) -> void:
	if _bay == null or not _suit_open:
		return
	var preview := _ordered_slots.duplicate(true)
	for i: int in preview.size():
		if preview[i].has("local") and bool(preview[i]["local"]):
			preview[i]["color"] = color
			preview[i]["skin"] = skin
			break
	_bay.update_squad(preview)


func _on_name_commit(new_text: String) -> void:
	var clean := new_text.strip_edges().left(18)
	if not clean.is_empty():
		Settings.player_name = clean
		Settings.save()
		Net.set_display_name(clean)


func _refresh() -> void:
	if _leaving:
		return
	var online := Net.is_online()
	var ready_n := 0
	for pid: int in Net.roster:
		if _is_ready(pid):
			ready_n += 1
	var all_ready := not Net.roster.is_empty() and ready_n == Net.roster.size()
	_ready_button.visible = online
	_force_button.visible = online and not all_ready
	var me_ready := _is_ready(Net.local_id())
	_ready_button.text = "UNREADY" if me_ready else "READY UP"
	FrontEndTheme.style_switch(_ready_button, "ready" if me_ready else "primary", false)
	_squad_pips.count = ready_n
	_squad_pips.mine = false
	_refresh_status(ready_n, all_ready)
	var voting := online and Net.lobby_votes_enabled
	_vote_row.visible = voting
	_map_button.visible = voting
	_map_status.text = ("PICK: " + (Maps.display_name(Net.lobby_my_vote) if not Net.lobby_my_vote.is_empty() else "NONE")) if voting else (Maps.display_name(Net.lobby_map_id) if online else "OFFLINE")
	if voting:
		_refresh_vote_cards()
	_chat_panel.visible = online
	_rebuild_slots()


func _refresh_status(ready_n: int, all_ready: bool) -> void:
	var offline := Net.is_offline()
	_status_led.color = FrontEndTheme.DANGER if offline else (FrontEndTheme.ACID if all_ready else FrontEndTheme.AMBER)
	_status_led.blink_hz = 2.5 if offline else (0.0 if all_ready else 1.4)
	_status_label.text = (Net.last_error.to_upper() if Net.last_error != "" else "OFFLINE") if offline else "%d/%d READY" % [ready_n, Net.roster.size()]
	_status_label.add_theme_color_override("font_color", FrontEndTheme.DANGER if offline else (FrontEndTheme.ACID if all_ready else FrontEndTheme.AMBER_BRIGHT))


func _rebuild_slots() -> void:
	var ids: Array[int] = []
	for pid: int in Net.roster.keys():
		ids.append(pid)
	ids.sort()
	_ordered_slots.clear()
	for i: int in LobbyBay3D.SLOT_COUNT:
		if i < ids.size():
			var pid := ids[i]
			var info: Dictionary = Net.roster[pid]
			_ordered_slots.append({
				"occupied": true, "peer_id": pid, "local": pid == Net.local_id(),
				"name": str(info["name"] if info.has("name") else "PLAYER").to_upper(),
				"ready": bool(info["ready"]) if info.has("ready") else false,
				"color": int(info["color"]) if info.has("color") else pid,
				"skin": int(info["skin"]) if info.has("skin") else 0,
			})
		else:
			_ordered_slots.append({"occupied": false})
	if _bay:
		_bay.update_squad(_ordered_slots)
	_sync_nameplates()
	_sync_picker()


func _sync_nameplates() -> void:
	for i: int in _nameplates.size():
		var np := _nameplates[i]
		var slot: Dictionary = _ordered_slots[i] if i < _ordered_slots.size() else {"occupied": false}
		if bool(slot["occupied"]):
			var rdy := bool(slot["ready"])
			var loc := bool(slot["local"])
			var acc := FrontEndTheme.ACID if rdy else (FrontEndTheme.AMBER if loc else FrontEndTheme.CYAN)
			np.panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.02, 0.034, 0.048, 0.86), acc, 3, 8, 4))
			np.led.color = FrontEndTheme.ACID if rdy else FrontEndTheme.AMBER
			np.led.lit = true
			np.led.blink_hz = 0.0 if rdy else 1.8
			np.callsign.text = str(slot["name"]) + (" *" if loc else "")
			np.callsign.add_theme_color_override("font_color", FrontEndTheme.AMBER_BRIGHT if loc else FrontEndTheme.PAPER)
			np.chip.visible = true
			np.chip.color = Cosmetics.color(int(slot["color"]))
			np.skin.text = Cosmetics.skin_name(int(slot["skin"]))
			np.skin.add_theme_color_override("font_color", FrontEndTheme.MUTED)
			np.state.text = "SEALED" if rdy else "WAIT"
			np.state.add_theme_color_override("font_color", FrontEndTheme.ACID if rdy else FrontEndTheme.AMBER)
		else:
			np.panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.015, 0.022, 0.030, 0.52), Color(FrontEndTheme.MUTED, 0.20), 2, 8, 4))
			np.led.color = FrontEndTheme.MUTED
			np.led.lit = false
			np.led.blink_hz = 0.0
			np.callsign.text = "BAY 0%d" % (i + 1)
			np.callsign.add_theme_color_override("font_color", Color(FrontEndTheme.MUTED, 0.55))
			np.chip.visible = false
			np.skin.text = "STANDBY"
			np.skin.add_theme_color_override("font_color", Color(FrontEndTheme.MUTED, 0.45))
			np.state.text = ""


func _refresh_vote_cards() -> void:
	for i: int in _vote_maps.size():
		var id := str(_vote_maps[i]["id"])
		var acc: Color = _vote_maps[i]["accent"]
		var sel := id == Net.lobby_my_vote
		var bg := Color(acc * 0.22, 0.90) if sel else Color(0.035, 0.052, 0.068, 0.86)
		var card := _vote_cards[i]
		card.add_theme_stylebox_override("normal", BroadcastUI.box(bg, FrontEndTheme.AMBER_BRIGHT if sel else Color(FrontEndTheme.MUTED, 0.30), 3 if sel else 2, 0, 0, 2 if sel else 1))
		card.add_theme_stylebox_override("hover", BroadcastUI.box(bg.lightened(0.10), FrontEndTheme.AMBER, 3, 0, 0, 2))
		card.add_theme_stylebox_override("pressed", BroadcastUI.box(bg, FrontEndTheme.AMBER_BRIGHT, 3, 0, 0, 2))
		card.add_theme_stylebox_override("focus", BroadcastUI.box(Color(FrontEndTheme.AMBER, 0.08), FrontEndTheme.AMBER_BRIGHT, 3, 0, 0, 2))
		_vote_pips[i].count = int(Net.lobby_vote_counts[id]) if Net.lobby_vote_counts.has(id) else 0
		_vote_pips[i].accent = FrontEndTheme.AMBER_BRIGHT if sel else acc
		_vote_pips[i].mine = sel


func _open_maps() -> void:
	if _leaving or _map_picker:
		return
	Perf.mark("lobby open maps")
	_map_picker = (load(Maps.SELECT_SCENE) as PackedScene).instantiate() as MapSelect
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
	var taken: Array[int] = []
	for pid: int in Net.roster:
		if pid != me:
			var r: Dictionary = Net.roster[pid]
			taken.append(int(r["color"]) if r.has("color") else -1)
	var mine: Dictionary = Net.roster[me] if Net.roster.has(me) else {}
	_suit_rig.set_value(int(mine["color"]) if mine.has("color") else _suit_rig.color, int(mine["skin"]) if mine.has("skin") else _suit_rig.skin, taken)


func _on_suit_changed(color: int, skin: int) -> void:
	Settings.suit_color = color
	Settings.suit_skin = skin
	Settings.save()
	Net.set_cosmetic(color, skin)


func _layout_touch_actions() -> void:
	var target := FrontEndTheme.touch_target()
	for c: Control in _touch_targets:
		var init_sz := _desk_mins[c]
		c.custom_minimum_size = Vector2(maxf(init_sz.x, target), maxf(init_sz.y, target))
	_id_label.visible = not TouchInput.enabled
	_squad_pips.visible = not TouchInput.enabled
	if TouchInput.enabled:
		_name_edit.custom_minimum_size.x = 118.0
	_suit_rig.set_touch_target(target)
	_suit_drawer.z_index = 2 if TouchInput.enabled else 0
	var bg := Color(0.014, 0.022, 0.032, 0.98) if TouchInput.enabled else FrontEndTheme.GLASS_DEEP
	_suit_drawer.add_theme_stylebox_override("panel", FrontEndTheme.bezel(bg, FrontEndTheme.AMBER, 3, 12, 10))
	if _suit_aligner:
		_suit_aligner.alignment = BoxContainer.ALIGNMENT_BEGIN if TouchInput.enabled else BoxContainer.ALIGNMENT_CENTER
	if _chat_log_frame:
		_chat_log_frame.custom_minimum_size.y = 48.0 if TouchInput.enabled else 0.0
	_chat_quick_row.visible = TouchInput.enabled
	var qp := _chat_quick_row if TouchInput.enabled else _chat_heading_row
	for b: Button in _quick_buttons:
		if b.get_parent() != qp:
			b.reparent(qp, false)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL if TouchInput.enabled else Control.SIZE_FILL


func _is_ready(peer_id: int) -> bool:
	return Net.roster.has(peer_id) and Net.roster[peer_id].has("ready") and bool(Net.roster[peer_id]["ready"])


func _sw(parent: Control, caption: String, action: Callable, role := "default", height := 36, quiet := false, min_w := 0.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> Button:
	var b := FrontEndTheme.make_switch(parent, caption, action, role, height, quiet, align)
	if min_w > 0.0:
		b.custom_minimum_size.x = min_w
	_touch_targets.append(b)
	return b


func _send_chat(msg: String, sound := true) -> void:
	if msg.strip_edges().is_empty():
		return
	if sound:
		Sound.play("ui_click")
	Net.send_chat(msg)
	_chat_edit.clear()


func _input(event: InputEvent) -> void:
	if _suit_open and _bay:
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_dragging_suit = event.is_pressed() and (event as InputEventMouseButton).position.x > 350.0
		elif event is InputEventMouseMotion and _dragging_suit:
			_bay.spin_focused((event as InputEventMouseMotion).relative.x * 0.012)


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_map_picker) or not event.is_action_pressed("ui_cancel") or event.is_echo():
		return
	get_viewport().set_input_as_handled()
	Sound.play("ui_click")
	if _suit_open:
		_toggle_suit_drawer()
	else:
		_on_leave()


func _on_chat(sender: String, txt: String) -> void:
	_chat_log.add_text("> %s: %s\n" % [sender.to_upper(), txt])


func _on_leave() -> void:
	_leaving = true
	Net.leave()
	SceneLoader.cut_to(TITLE_SCENE)


func _on_run_started() -> void:
	if not _leaving:
		_leaving = true
		hide()
		SceneLoader.goto(Maps.RUN_SCENE)


func _on_server_closed() -> void:
	_on_leave()


func _on_connection_failed() -> void:
	if Net.last_error == "":
		_on_leave()
		return
	_leaving = false
	show()
	_close_maps()
	_refresh()
	_leave_button.grab_focus()


func _on_load_failed(msg: String) -> void:
	if _leaving:
		Net.leave()
		Net.last_error = msg
		_on_connection_failed()
