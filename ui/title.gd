extends Control
## Cold open on the 1987 Civil Defense VCR deck, then switch into Station 03's
## live 3D Ready-Room with camera transitions between the Broadcast Desk,
## Decon Suit Locker, and CRT Calibration Terminal.

const LOBBY_SCENE := "res://ui/lobby.tscn"
const RETRO_SCREEN := preload("res://retro/retro_screen.tscn")
const INSERT := preload("res://assets/audio/sfx/vcr_insert.wav")
const WHIRR := preload("res://assets/audio/sfx/vcr_whirr.wav")
const EJECT := preload("res://assets/audio/sfx/vcr_eject.wav")
const FAST_FORWARD := preload("res://assets/audio/sfx/vcr_ff.wav")
const TRACKING := preload("res://assets/audio/sfx/vhs_glitch.ogg")
const RELEASES := "https://github.com/kickofline/fallout-forecast/releases"
const ENGAGE := 0.22
const THREAD := 0.36
const TRACK := 0.72
const PLAY := 0.96

var _playback := Control.new()
var _room: CommandRoom3D
var _ui_root := MarginContainer.new()
var _desk_view := Control.new()
var _menu := VBoxContainer.new()
## Secondary switches: one column with keys, two side by side on touch so
## 44 CSS px tap targets still fit a landscape phone.
var _menu_grid := GridContainer.new()
var _desk_col: VBoxContainer
var _download: Button
var _settings_panel := PanelContainer.new()
var _settings := VBoxContainer.new()
var _settings_initial: HSlider
var _suit_panel := PanelContainer.new()
## Touch re-layout handles for the CRT terminal and the suit locker.
var _settings_grid := GridContainer.new()
var _settings_left := VBoxContainer.new()
var _settings_tail: Array[Control] = []
var _settings_rows: Array[Control] = []
var _settings_meters: Array = []
var _rockers_col: VBoxContainer
var _rockers: Array[Button] = []
## Which arrangement the terminal's rows are in (-1 before the first layout).
var _terminal_touch := -1
var _suit_aligner: VBoxContainer
var _suit_actions := GridContainer.new()
var _suit_rig: SuitRigDrawer
var _intro := Control.new()
var _deck := VcrDeck.new()
var _snow := ColorRect.new()
var _snow_material := ShaderMaterial.new()
var _transport := AudioStreamPlayer.new()
var _tracking := AudioStreamPlayer.new()
var _counter: Label
var _station_tag: Label
var _settings_button: Button
var _suit_button: Button
var _feats_button: Button
var _feats_screen: FeatsScreen
var _status_banner: PanelContainer
var _status_label: Label
var _error_panel: PanelContainer
var _t := 0.0
var _menu_ready := false
var _ejecting := false
var _seconds := 0
var _dragging_suit := false


func _ready() -> void:
	theme = FrontEndTheme.make_theme()
	TouchInput.release_pointer()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if Net.dedicated:
		set_process(false)
		return

	_add_full_rect(_playback, self)
	_build_ready_room_backdrop()
	_build_playback_menu()
	TouchInput.layout_changed.connect(_layout_touch_menu)
	_layout_touch_menu()
	_build_tape_loader()

	_transport.bus = &"UI"
	if OS.has_feature("web"):
		_transport.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(_transport)
	_tracking.bus = &"UI"
	_tracking.volume_db = Sound.cue_gain("vhs_glitch", -19.0)
	if OS.has_feature("web"):
		_tracking.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(_tracking)

	var retro := RETRO_SCREEN.instantiate() as CanvasLayer
	retro.interface_only = true
	retro.get_node("VHS").hide()
	add_child(retro)
	if MenuState.title_played:
		_finish_intro()


func _build_tape_loader() -> void:
	_add_full_rect(_intro, self)
	var wall := ColorRect.new()
	var wall_material := ShaderMaterial.new()
	var wall_shader := Shader.new()
	wall_shader.code = """shader_type canvas_item;
void fragment() {
	vec2 p = UV - vec2(.5, .52);
	float light = max(0.0, 1.0 - length(p * vec2(1.45, 1.25)));
	vec3 wall = mix(vec3(.018, .022, .030), vec3(.075, .072, .062), light * light);
	COLOR = vec4(wall, 1.0);
}"""
	wall_material.shader = wall_shader
	wall.material = wall_material
	_add_full_rect(wall, _intro)
	_intro.add_child(_deck)
	_deck.tape_depth = -84.0

	var skip_wrap := CenterContainer.new()
	skip_wrap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	skip_wrap.offset_top = -40
	skip_wrap.offset_bottom = -12
	skip_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro.add_child(skip_wrap)
	var skip_caps := FrontEndTheme.KeyCapBar.new([{"glyph": "ANY KEY", "label": "FAST-FORWARD >>", "touch": "TAP"}])
	skip_caps.custom_minimum_size = Vector2(210, 24)
	skip_wrap.add_child(skip_caps)

	_snow_material.shader = _snow_shader()
	_snow_material.set_shader_parameter("steady", Settings.reduced_flash)
	_snow.material = _snow_material
	_snow.hide()
	_add_full_rect(_snow, self)


func _build_ready_room_backdrop() -> void:
	_room = CommandRoom3D.new()
	_playback.add_child(_room)

	# Directional dark-glass scrim: darkens left column for effortless legibility
	# while keeping the right-side 3D Decon Locker & hazmat suit luminous.
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
void fragment() {
	float left = 1.0 - smoothstep(.20, .66, UV.x);
	float top = (1.0 - smoothstep(0.0, .14, UV.y)) * .45;
	float bot = smoothstep(.86, 1.0, UV.y) * .50;
	float opacity = .14 + .52 * left + top + bot;
	COLOR = vec4(.014, .022, .032, clamp(opacity, 0.0, .82));
}"""
	mat.shader = shader
	shade.material = mat
	_playback.add_child(shade)

	# Quiet rain-streak reflection across the bunker atmosphere
	var rain := ColorRect.new()
	rain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rmat := ShaderMaterial.new()
	var rshader := Shader.new()
	rshader.code = """shader_type canvas_item;
void fragment(){
	vec2 p = UV * vec2(170.0, 35.0);
	p.y += TIME * 8.5;
	float streak = step(.975, fract(p.x + p.y * .07)) * step(.74, fract(p.y));
	COLOR = vec4(.55, .82, .85, streak * .10);
}"""
	rmat.shader = rshader
	rain.material = rmat
	_playback.add_child(rain)


func _build_playback_menu() -> void:
	_ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		_ui_root.add_theme_constant_override("margin_" + side, 34)
	_ui_root.add_theme_constant_override("margin_top", 20)
	_ui_root.add_theme_constant_override("margin_bottom", 18)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_playback.add_child(_ui_root)

	var frame := VBoxContainer.new()
	frame.add_theme_constant_override("separation", 10)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(frame)

	# --- Top Broadcast Telemetry Strip ---
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(top)

	var rec_led := FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.DANGER, true, 1.2)
	rec_led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(rec_led)
	var play_lbl := FrontEndTheme.label("PLAY  //  EBS-87", 20, FrontEndTheme.PAPER, 2)
	top.add_child(play_lbl)

	_station_tag = FrontEndTheme.label("STATION 03 : BROADCAST DESK", 18, FrontEndTheme.AMBER, 2)
	_station_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_station_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(_station_tag)

	_counter = FrontEndTheme.label("SP   00:00:00", 20, FrontEndTheme.CYAN, 2)
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.add_child(_counter)

	frame.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.30), 1.0))

	# --- Middle Content Area (Desk Switchbank / Suit Locker / CRT Terminal) ---
	var stage := Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(stage)

	_build_desk_station(stage)
	_build_settings_terminal(stage)
	_build_suit_locker_station(stage)

	# --- Bottom Key-Cap Strip ---
	frame.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.CYAN, 0.22), 1.0))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(bottom)
	var caps := FrontEndTheme.KeyCapBar.new([
		{"action": "nav", "label": "SELECT"},
		{"action": "confirm", "label": "ENGAGE"},
		{"action": "cancel", "label": "BACK"},
	])
	caps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(caps)
	var date_stamp := FrontEndTheme.label("OCT 31 1987  //  CH 03", 18, Color(FrontEndTheme.AMBER, 0.80), 1)
	bottom.add_child(date_stamp)

	_playback.hide()


func _build_desk_station(parent: Control) -> void:
	_desk_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_desk_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_desk_view)

	var col := VBoxContainer.new()
	_desk_col = col
	col.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	col.offset_left = 10
	col.offset_top = 18
	col.offset_right = 430
	col.offset_bottom = -8
	col.add_theme_constant_override("separation", 12)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_desk_view.add_child(col)

	# Hero Broadcast Title Lockup
	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", -18)
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(title_box)

	var first := FrontEndTheme.label("FALLOUT", 96, Color("#f2ecda"), 2)
	first.add_theme_constant_override("shadow_offset_x", 3)
	first.add_theme_constant_override("shadow_offset_y", 3)
	first.add_theme_color_override("font_shadow_color", Color("#194b4d"))
	title_box.add_child(first)

	var second := FrontEndTheme.label("FORECAST", 96, FrontEndTheme.AMBER, 2)
	second.add_theme_constant_override("shadow_offset_x", 3)
	second.add_theme_constant_override("shadow_offset_y", 3)
	second.add_theme_color_override("font_shadow_color", Color("#4a2908"))
	title_box.add_child(second)

	# Compact Civil Defense Warning Strip
	var alert_row := HBoxContainer.new()
	alert_row.add_theme_constant_override("separation", 8)
	alert_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(alert_row)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.24, 0.14, 0.03, 0.90), FrontEndTheme.AMBER, 3, 8, 2))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	alert_row.add_child(badge)
	badge.add_child(FrontEndTheme.label("CIVIL DEFENSE ALERT", 16, FrontEndTheme.AMBER_BRIGHT, 0))
	alert_row.add_child(FrontEndTheme.label("ACID FRONT // PINECREST", 17, FrontEndTheme.CYAN, 1))

	# Connection status strip (shown only while connecting)
	_status_banner = PanelContainer.new()
	_status_banner.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.CYAN, 3, 10, 5))
	_status_banner.hide()
	col.add_child(_status_banner)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 8)
	_status_banner.add_child(srow)
	srow.add_child(FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.CYAN, true, 3.0))
	_status_label = FrontEndTheme.label("", 19, FrontEndTheme.CYAN, 1)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow.add_child(_status_label)

	# Broadcast Switchbank Menu
	_menu.custom_minimum_size.x = 368.0
	_menu.add_theme_constant_override("separation", 7)
	col.add_child(_menu)

	if OS.has_feature("web"):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 7)
		_menu.add_child(row)
		var play := _switch(row, "01  PLAY SOLO", _on_play, "primary")
		play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# Desktop build download: hidden on touch devices (see _layout_touch_menu).
		_download = _switch(row, "DESKTOP", _on_download, "channel")
		_download.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_download.custom_minimum_size.x = 132
		_download.tooltip_text = "Windows / Linux build"
	else:
		_switch(_menu, "01  PLAY SOLO", _on_play, "primary")
	_menu_grid.add_theme_constant_override("h_separation", 7)
	_menu_grid.add_theme_constant_override("v_separation", 7)
	_menu.add_child(_menu_grid)
	_switch(_menu_grid, "02  CLOUD PLAY", _on_join, "system")
	_suit_button = _switch(_menu_grid, "03  SUIT LOCKER", _on_suit, "default")
	_feats_button = _switch(_menu_grid, "04  PATCH WALL", func(): _open_feats(FeatsScreen.Filter.ALL, _feats_button), "default")
	_settings_button = _switch(_menu_grid, "05  CRT TERMINAL", _on_settings, "default")
	var quit := _switch(_menu_grid, "06  EJECT TAPE", _on_quit, "ghost")
	quit.visible = not OS.has_feature("web")
	_set_menu_enabled(false)

	# Subtle diegetic nameplate tag pointing at Locker 01 on the right
	var locker_tag := PanelContainer.new()
	locker_tag.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	locker_tag.offset_left = -216
	locker_tag.offset_top = -54
	locker_tag.offset_right = -10
	locker_tag.offset_bottom = -8
	locker_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	locker_tag.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.025, 0.04, 0.055, 0.72), Color(FrontEndTheme.AMBER, 0.40), 3, 10, 5))
	_desk_view.add_child(locker_tag)
	var lt_box := HBoxContainer.new()
	lt_box.add_theme_constant_override("separation", 8)
	lt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	locker_tag.add_child(lt_box)
	var lt_led := FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.ACID, true)
	lt_led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lt_box.add_child(lt_led)
	var lt_col := VBoxContainer.new()
	lt_col.add_theme_constant_override("separation", -2)
	lt_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lt_box.add_child(lt_col)
	lt_col.add_child(FrontEndTheme.label("LOCKER 01 // READY", 16, FrontEndTheme.AMBER_BRIGHT, 1))
	var callsign := Settings.player_name.to_upper() if Settings.player_name != "" else "UNIT-01"
	lt_col.add_child(FrontEndTheme.label(callsign + "  /  " + Cosmetics.skin_name(Settings.suit_skin), 15, FrontEndTheme.MUTED, 0))


func _build_settings_terminal(parent: Control) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(center)

	_settings_panel.custom_minimum_size.x = 486
	_settings_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.AMBER, 3, 18, 14))
	_settings_panel.hide()
	center.add_child(_settings_panel)
	_settings_panel.add_child(FrontEndTheme.CrtCornerOverlay.new(Color(FrontEndTheme.AMBER, 0.65), 12.0))

	_settings.add_theme_constant_override("separation", 6)
	_settings_panel.add_child(_settings)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	_settings.add_child(head)
	var led := FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.AMBER, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(led)
	var title := FrontEndTheme.label("SYS://CALIBRATION_TERM_87", 28, FrontEndTheme.AMBER_BRIGHT, 1)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(FrontEndTheme.label("REV 4.7", 17, FrontEndTheme.CYAN, 1))
	_settings.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.35)))

	# Sliders and rocker switches: one column with keys and mouse, two side by
	# side on touch (the relay row and buttons then join the slider column).
	_settings_grid.add_theme_constant_override("h_separation", 18)
	_settings_grid.add_theme_constant_override("v_separation", 6)
	_settings.add_child(_settings_grid)
	_settings_left.add_theme_constant_override("separation", 6)
	_settings_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_grid.add_child(_settings_left)
	var rockers := VBoxContainer.new()
	_rockers_col = rockers
	rockers.add_theme_constant_override("separation", 6)
	rockers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_grid.add_child(rockers)

	# Calibration sliders (segmented phosphor bars)
	var sens_meter := FrontEndTheme.MeterSlider.new(
		"AIM SENSITIVITY", 0.0005, 0.006, Settings.mouse_sensitivity,
		func(v: float): Settings.mouse_sensitivity = v,
		func(v: float) -> String: return "%d%%" % int(round(inverse_lerp(0.0005, 0.006, v) * 100.0))
	)
	_settings_left.add_child(sens_meter)
	_settings_initial = sens_meter.slider

	var vol_meter := FrontEndTheme.MeterSlider.new(
		"AUDIO GAIN", 0.0, 1.0, Settings.master_volume,
		_set_volume,
		func(v: float) -> String: return "%d%%" % int(round(v * 100.0))
	)
	_settings_left.add_child(vol_meter)
	_settings_meters = [sens_meter, vol_meter]

	var rocker_rule := FrontEndTheme.hairline(Color(FrontEndTheme.CYAN, 0.22))
	rockers.add_child(rocker_rule)
	_settings_rows.append(rocker_rule)

	# Bakelite Rocker Switches
	for rocker: Button in [
		FrontEndTheme.RockerSwitch.new("RETRO VHS SIGNAL", Settings.retro_enabled, Settings.set_retro),
		FrontEndTheme.RockerSwitch.new("REDUCED FLASHING", Settings.reduced_flash, Settings.set_reduced_flash),
		FrontEndTheme.RockerSwitch.new("LARGE HELMET HUD", Settings.hud_scale > 1.0, Settings.set_large_hud),
		FrontEndTheme.RockerSwitch.new("FPS TELEMETRY", Settings.perf_overlay, func(on: bool):
			Settings.perf_overlay = on
			Settings.save()),
		FrontEndTheme.RockerSwitch.new("SEND DIAGNOSTICS", Settings.telemetry_enabled, func(on: bool):
			Settings.telemetry_enabled = on
			Settings.save()),
		FrontEndTheme.RockerSwitch.new("REPLAY TRAINING", not Settings.onboarding_done, Settings.set_replay_training),
	]:
		rockers.add_child(rocker)
		_settings_rows.append(rocker)
		_rockers.append(rocker)

	var tail_rule := FrontEndTheme.hairline(Color(FrontEndTheme.CYAN, 0.22))
	_settings.add_child(tail_rule)

	# Server Relay Address
	var srv_row := HBoxContainer.new()
	srv_row.add_theme_constant_override("separation", 8)
	_settings.add_child(srv_row)
	srv_row.add_child(FrontEndTheme.label("RELAY (WSS)", 18, FrontEndTheme.CYAN, 1))
	var server_edit := LineEdit.new()
	server_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	server_edit.text = Settings.server_url
	server_edit.placeholder_text = Net.CLOUD_URL
	server_edit.custom_minimum_size.y = 34
	server_edit.text_changed.connect(func(t: String): Settings.server_url = t.strip_edges())
	server_edit.text_submitted.connect(func(_t: String):
		Sound.play("ui_click")
		Settings.save())
	BroadcastUI.focus_sound(server_edit)
	srv_row.add_child(server_edit)
	_settings_rows.append(server_edit)

	# Bottom action row: Export Perf + Back
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	_settings.add_child(foot)
	var export := _switch(foot, "EXPORT PERF LOG", func(): pass, "channel", 38, true)
	export.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	export.alignment = HORIZONTAL_ALIGNMENT_CENTER
	export.pressed.connect(func():
		Perf.export_report()
		export.text = "REPORT DOWNLOADED" if OS.has_feature("web") else "REPORT SAVED")
	var settings_back := _switch(foot, "BACK", _on_back, "primary", 38, true)
	settings_back.custom_minimum_size.x = 128
	settings_back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_settings_rows.append_array([export, settings_back])
	_settings_tail = [tail_rule, srv_row, foot]


func _build_suit_locker_station(parent: Control) -> void:
	var aligner := VBoxContainer.new()
	_suit_aligner = aligner
	aligner.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	aligner.offset_left = 10
	aligner.offset_right = 398
	aligner.alignment = BoxContainer.ALIGNMENT_CENTER
	aligner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(aligner)

	_suit_panel.custom_minimum_size.x = 388
	_suit_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.AMBER, 3, 16, 14))
	_suit_panel.hide()
	aligner.add_child(_suit_panel)
	_suit_panel.add_child(FrontEndTheme.CrtCornerOverlay.new(Color(FrontEndTheme.AMBER, 0.55), 10.0))

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_suit_panel.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	col.add_child(head)
	var led := FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.ACID, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(led)
	var heading := FrontEndTheme.label("DECON LOCKER 01", 28, FrontEndTheme.AMBER_BRIGHT, 1)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(heading)
	col.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.35)))

	_suit_rig = SuitRigDrawer.new(false)
	_suit_rig.changed.connect(func(c: int, s: int):
		Settings.suit_color = c
		Settings.suit_skin = s
		Settings.save())
	_suit_rig.preview_changed.connect(func(c: int, s: int, locked: bool):
		if _room:
			_room.set_suit_look(c, s, locked))
	col.add_child(_suit_rig)

	# Stacked with keys and mouse; side by side on touch.
	_suit_actions.add_theme_constant_override("h_separation", 8)
	_suit_actions.add_theme_constant_override("v_separation", 10)
	col.add_child(_suit_actions)
	var suit_feats: Button
	suit_feats = _switch(_suit_actions, "PATCH WALL  //  UNLOCKS", func(): _open_feats(FeatsScreen.Filter.SUITS, suit_feats), "system", 40, true)
	suit_feats.alignment = HORIZONTAL_ALIGNMENT_CENTER
	suit_feats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var suit_back := _switch(_suit_actions, "BACK TO DESK", _on_back, "primary", 40, true)
	suit_back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	suit_back.size_flags_horizontal = Control.SIZE_EXPAND_FILL


## Touch: 44 CSS px rows. The terminal splits into two balanced columns
## (sliders, relay and two rockers | four rockers and EXPORT/BACK bottom
## right); the suit locker widens its chips and pairs its two switches.
func _layout_touch_terminal(touch: bool, target: float) -> void:
	_settings_grid.columns = 2 if touch else 1
	_settings_panel.custom_minimum_size.x = 880.0 if touch else 486.0
	var tail_rule: Control = _settings_tail[0]
	var srv_row: Control = _settings_tail[1]
	var foot: Control = _settings_tail[2]
	if _terminal_touch == int(touch) or (_terminal_touch == -1 and not touch):
		pass  # Already arranged (the build order is the desk arrangement).
	elif touch:
		for node: Control in [srv_row, _rockers[0], _rockers[1]]:
			node.reparent(_settings_left, false)
		tail_rule.reparent(_settings, false)
		foot.reparent(_rockers_col, false)
	else:
		for i in _rockers.size():
			_rockers[i].reparent(_rockers_col, false)
		for node: Control in _settings_tail:
			node.reparent(_settings, false)
	_terminal_touch = int(touch)
	for row in _settings_rows:
		if row is ColorRect:
			row.visible = not touch
		elif row is LineEdit:
			row.custom_minimum_size.y = target if touch else 34.0
		elif row is Button:
			row.custom_minimum_size.y = target if touch else (34.0 if row is FrontEndTheme.RockerSwitch else 38.0)
	for meter: FrontEndTheme.MeterSlider in _settings_meters:
		meter.set_track_height(target if touch else 22.0)
	_suit_actions.columns = 2 if touch else 1
	_suit_panel.custom_minimum_size.x = 540.0 if touch else 388.0
	if _suit_aligner:
		_suit_aligner.offset_right = 560.0 if touch else 398.0
	for button in _suit_actions.get_children():
		(button as Control).custom_minimum_size.y = target if touch else 40.0
	_suit_rig.set_touch_target(target if touch else 0.0)


func _layout_touch_menu() -> void:
	var touch := TouchInput.enabled
	var target := maxf(44.0, 44.0 * TouchInput.units_per_css_pixel()) if touch else 44.0
	for button in _menu_buttons():
		button.custom_minimum_size.y = target
		if button.get_parent() == _menu_grid:
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A phone can't stack six 44 CSS px switches under the title: pair them up.
	_menu_grid.columns = 2 if touch else 1
	if _desk_col:
		_desk_col.offset_right = 560 if touch else 430
	if _download:
		_download.visible = not touch
	_layout_touch_terminal(touch, target)


func _process(delta: float) -> void:
	if _ejecting:
		return
	var previous := _t
	_t += delta
	if _menu_ready:
		var seconds := int(_t - PLAY)
		if seconds != _seconds:
			_seconds = seconds
			_counter.text = "SP   %02d:%02d:%02d" % [seconds / 3600, (seconds / 60) % 60, seconds % 60]
		return
	if previous < ENGAGE and _t >= ENGAGE:
		_play_transport(INSERT)
	if previous < THREAD and _t >= THREAD:
		_play_transport(WHIRR)
	if previous < TRACK and _t >= TRACK and not Settings.reduced_flash:
		_tracking.stream = TRACKING
		_tracking.play()
	if _t >= PLAY:
		_finish_intro()
		return
	var approach := smoothstep(0.0, ENGAGE, _t)
	var feed := smoothstep(ENGAGE, 0.62, _t)
	_deck.tape_depth = lerpf(-84.0, 0.0, approach) + VcrDeck.CASSETTE.y * feed
	_deck.reel_angle = maxf(0.0, _t - THREAD) * 18.0
	_deck.shake = 3.0 * sin(TAU * 8.0 * (_t - ENGAGE)) * exp(-11.0 * (_t - ENGAGE)) if _t >= ENGAGE and not Settings.reduced_flash else 0.0
	_deck.display = "--:--" if _t < ENGAGE else ("LOAD" if _t < TRACK else "00:00")
	_deck.play_lit = _t >= TRACK
	if _t >= TRACK:
		var switch := smoothstep(TRACK, PLAY, _t)
		_intro.modulate.a = 1.0 - switch
		_playback.show()
		if _room:
			_room.set_active(true)
		_set_tracking(sin(PI * switch) * (0.22 if Settings.reduced_flash else 0.58))


func _input(event: InputEvent) -> void:
	if not _menu_ready and event.is_pressed() and not event.is_echo() and (
		event is InputEventKey or event is InputEventMouseButton
		or event is InputEventJoypadButton or event is InputEventScreenTouch
	):
		_tracking.stop()
		_play_transport(FAST_FORWARD)
		_finish_intro()
		get_viewport().set_input_as_handled()
		return
	if _suit_panel.visible and _room:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_dragging_suit = event.pressed and event.position.x > 420.0
		elif event is InputEventMouseMotion and _dragging_suit:
			_room.spin_suit(event.relative.x * 0.012)
	if (_settings_panel.visible or _suit_panel.visible) and event.is_action_pressed("ui_cancel"):
		Sound.play("ui_click")
		_on_back()
		get_viewport().set_input_as_handled()


func _finish_intro() -> void:
	MenuState.title_played = true
	_t = PLAY
	_menu_ready = true
	_intro.hide()
	_snow.hide()
	_playback.show()
	if _room:
		_room.set_active(true)
		_room.set_suit_look(Settings.suit_color, Settings.suit_skin, false)
	_set_menu_enabled(true)
	_menu_buttons()[0].grab_focus()


func _play_transport(stream: AudioStream) -> void:
	_transport.stream = stream
	_transport.volume_db = Sound.cue_gain(stream.resource_path.get_file().get_basename(), -11.0)
	_transport.play()


func _set_tracking(strength: float) -> void:
	_snow_material.set_shader_parameter("strength", strength)
	_snow.visible = strength > 0.001


func _add_full_rect(control: Control, parent: Control) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(control)


func _switch(parent: Control, caption: String, action: Callable, role := "default", height := 44, quiet := false) -> Button:
	var button := Button.new()
	button.text = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = height
	FrontEndTheme.style_switch(button, role, quiet)
	FrontEndTheme.wire_switch(button, "ui_click")
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _set_volume(value: float) -> void:
	Settings.master_volume = value
	Settings.apply()


func _on_play() -> void:
	Settings.save()
	Net.leave()
	SceneLoader.cut_to(Maps.SELECT_SCENE)


func _on_join() -> void:
	Settings.save()
	var err := Net.join_cloud()
	if err != OK:
		_show_error("Can't reach server (%d)" % err)
		return
	_set_menu_enabled(false)
	_join_status("TUNING RELAY...")
	if not Net.joined_server.is_connected(_on_joined):
		Net.joined_server.connect(_on_joined, CONNECT_ONE_SHOT)
	if not Net.connection_failed.is_connected(_on_join_failed):
		Net.connection_failed.connect(_on_join_failed, CONNECT_ONE_SHOT)


func _on_joined() -> void:
	if Net.connection_failed.is_connected(_on_join_failed):
		Net.connection_failed.disconnect(_on_join_failed)
	SceneLoader.cut_to(LOBBY_SCENE)


func _on_join_failed() -> void:
	if Net.joined_server.is_connected(_on_joined):
		Net.joined_server.disconnect(_on_joined)
	_join_status("")
	_set_menu_enabled(true)
	var why: String = Net.last_error if Net.last_error != "" else "NO ANSWER"
	_show_error("JOIN FAILED  //  %s" % why)


func _join_status(text: String) -> void:
	_status_label.text = text
	_status_banner.visible = text != ""


func _set_menu_enabled(enabled: bool) -> void:
	for button in _menu_buttons():
		button.disabled = not enabled


func _menu_buttons() -> Array[Button]:
	var out: Array[Button] = []
	for child in _menu.get_children():
		if child is Button:
			out.append(child)
		elif child is Container:
			for inner in child.get_children():
				if inner is Button:
					out.append(inner)
	return out


func _on_download() -> void:
	var file := ""
	if OS.has_feature("web"):
		var agent := str(JavaScriptBridge.eval("navigator.userAgent", true)).to_lower()
		if "windows" in agent:
			file = "FalloutForecast-windows-x86_64.zip"
		elif "linux" in agent and not "android" in agent:
			file = "FalloutForecast-linux-x86_64.tar.gz"
	OS.shell_open(RELEASES + ("/download/nightly/" + file if file != "" else "/tag/nightly"))


func _on_quit() -> void:
	_ejecting = true
	_playback.hide()
	if _room:
		_room.set_active(false)
	_intro.modulate.a = 1.0
	_intro.show()
	_deck.display = "EJECT"
	_deck.play_lit = false
	_deck.shake = 0.0
	_play_transport(EJECT)
	var eject := create_tween()
	eject.tween_property(_deck, "tape_depth", -45.0, 0.78).from(VcrDeck.CASSETTE.y).set_trans(Tween.TRANS_CUBIC)
	eject.tween_interval(0.16)
	eject.tween_callback(_finish_eject)


func _finish_eject() -> void:
	_transport.stop()
	_transport.stream = null
	await get_tree().process_frame
	get_tree().quit()


func _show_error(text: String) -> void:
	if is_instance_valid(_error_panel):
		_error_panel.queue_free()
	_menu.hide()
	_error_panel = PanelContainer.new()
	_error_panel.custom_minimum_size.x = 380.0
	_error_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.DANGER, 4, 14, 12))
	_menu.get_parent().add_child(_error_panel)
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_error_panel.add_child(row)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	row.add_child(head)
	head.add_child(FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.DANGER, true, 2.5))
	head.add_child(FrontEndTheme.label("SIGNAL FAULT", 20, FrontEndTheme.DANGER, 1))
	var label := FrontEndTheme.label(text.to_upper(), 20, FrontEndTheme.PAPER, 1)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(label)
	var back := _switch(row, "DISMISS", func():
		_error_panel.queue_free()
		_error_panel = null
		_menu.show()
		_menu_buttons()[0].grab_focus(), "danger", 40, true)
	back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	back.grab_focus()
	BroadcastUI.reveal(_error_panel)


func _on_settings() -> void:
	_desk_view.hide()
	_suit_panel.hide()
	_settings_panel.show()
	_station_tag.text = "STATION 03 : CRT CALIBRATION TERMINAL"
	if _room:
		_room.set_station("terminal")
	_settings_initial.grab_focus()
	Sound.play("vcr_whirr", -20.0, 1.35)
	SceneLoader.tracking_wipe()


func _open_feats(start: FeatsScreen.Filter, from: Control) -> void:
	if is_instance_valid(_feats_screen):
		return
	_feats_screen = FeatsScreen.new(start)
	_ui_root.hide()
	_feats_screen.closed.connect(func():
		_ui_root.show()
		_suit_rig.refresh_locks()
		if is_instance_valid(from):
			from.grab_focus())
	add_child(_feats_screen)
	SceneLoader.tracking_wipe()


func _on_suit() -> void:
	_desk_view.hide()
	_settings_panel.hide()
	_suit_panel.show()
	_station_tag.text = "STATION 03 : DECON LOCKER 01"
	if _room:
		_room.set_station("suit")
		_room.set_suit_look(_suit_rig.color, _suit_rig.skin, false)
	_suit_rig.refresh_locks()
	_suit_rig.focus_selected()
	Sound.play("vcr_whirr", -20.0, 1.25)
	SceneLoader.tracking_wipe()


func _on_back() -> void:
	Settings.save()
	var button := _suit_button if _suit_panel.visible else _settings_button
	_dragging_suit = false
	_settings_panel.hide()
	_suit_panel.hide()
	_desk_view.show()
	_station_tag.text = "STATION 03 : BROADCAST DESK"
	if _room:
		_room.set_station("desk")
		_room.set_suit_look(Settings.suit_color, Settings.suit_skin, false)
	button.grab_focus()
	Sound.play("vcr_whirr", -22.0, 1.15)
	SceneLoader.tracking_wipe()


func _snow_shader() -> Shader:
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
uniform float strength = 0.0;
uniform bool steady = false;
float hash(vec2 p) { return fract(sin(dot(p, vec2(13.37, 78.233))) * 43758.5453); }
void fragment() {
	if (steady) {
		COLOR = vec4(.09, .14, .18, strength);
	} else {
		float time = floor(TIME * 23.0);
		float line = floor(UV.y * 240.0);
		float slip = (hash(vec2(line, time)) - .5) * 30.0;
		vec2 cell = vec2(floor(UV.x * 320.0 + slip), line);
		float grain = hash(cell + time);
		float band = 1.0 - smoothstep(.04, .23, abs(fract(UV.y + TIME * 1.7) - .5));
		vec3 snow = vec3(.10, .14, .18) + vec3(grain * .55 + band * .15);
		COLOR = vec4(snow, strength);
	}
}"""
	return shader
