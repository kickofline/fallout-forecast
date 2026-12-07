extends Control
## Cold open on the 1987 Civil Defense VCR deck, then switch into WX-03's
## live 3D Ready-Room (Broadcast Desk, Decon Suit Locker, CRT Terminal).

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
var _menu_grid := GridContainer.new()
var _desk_col: VBoxContainer
var _download: Button
var _settings_panel := PanelContainer.new()
var _settings := VBoxContainer.new()
var _settings_initial: HSlider
var _suit_panel := PanelContainer.new()
var _settings_grid := GridContainer.new()
var _settings_left := VBoxContainer.new()
var _settings_tail: Array[Control] = []
var _settings_rows: Array[Control] = []
var _settings_meters: Array[FrontEndTheme.MeterSlider] = []
var _rockers_col: VBoxContainer
var _rockers: Array[Button] = []
var _terminal_touch := -1
var _suit_aligner: VBoxContainer
var _suit_back: Button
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
	BroadcastUI.full_rect(_playback, self)
	_build_ready_room()
	_build_playback_menu()
	TouchInput.layout_changed.connect(_layout_touch_menu)
	_layout_touch_menu()
	_build_tape_loader()
	for p: AudioStreamPlayer in [_transport, _tracking]:
		p.bus = &"UI"
		if OS.has_feature("web"):
			p.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(p)
	_tracking.volume_db = Sound.cue_gain("vhs_glitch", -19.0)
	var retro := RETRO_SCREEN.instantiate() as CanvasLayer
	retro.interface_only = true
	retro.get_node("VHS").hide()
	add_child(retro)
	if MenuState.title_played:
		_finish_intro()


func _build_tape_loader() -> void:
	BroadcastUI.full_rect(_intro, self)
	FrontEndTheme.shader_rect(_intro, """shader_type canvas_item;
void fragment() {
	float l = max(0.0, 1.0 - length((UV - vec2(.5, .52)) * vec2(1.45, 1.25)));
	COLOR = vec4(mix(vec3(.018,.022,.030), vec3(.075,.072,.062), l * l), 1.0);
}""")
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
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform float strength = 0.0;
uniform bool steady = false;
float h(vec2 p){return fract(sin(dot(p,vec2(13.37,78.233)))*43758.5453);}
void fragment(){
	if(steady){COLOR=vec4(.09,.14,.18,strength);}else{
		float t=floor(TIME*23.0),l=floor(UV.y*240.0);
		float g=h(vec2(floor(UV.x*320.0+(h(vec2(l,t))-.5)*30.0),l)+t);
		float b=1.0-smoothstep(.04,.23,abs(fract(UV.y+TIME*1.7)-.5));
		COLOR=vec4(vec3(.10,.14,.18)+vec3(g*.55+b*.15),strength);
	}
}"""
	_snow_material.shader = sh
	_snow_material.set_shader_parameter("steady", Settings.reduced_flash)
	_snow.material = _snow_material
	_snow.hide()
	BroadcastUI.full_rect(_snow, self)


func _build_ready_room() -> void:
	_room = CommandRoom3D.new()
	_playback.add_child(_room)
	FrontEndTheme.shader_rect(_playback, """shader_type canvas_item;
void fragment() {
	float o = .14 + .52 * (1.0 - smoothstep(.20, .66, UV.x)) + (1.0 - smoothstep(0.0, .14, UV.y)) * .45 + smoothstep(.86, 1.0, UV.y) * .50;
	COLOR = vec4(.014, .022, .032, clamp(o, 0.0, .82));
}""")
	FrontEndTheme.shader_rect(_playback, """shader_type canvas_item;
void fragment() {
	vec2 p = UV * vec2(170.0, 35.0); p.y += TIME * 8.5;
	COLOR = vec4(.55, .82, .85, step(.975, fract(p.x + p.y * .07)) * step(.74, fract(p.y)) * .10);
}""")


func _build_playback_menu() -> void:
	BroadcastUI.full_rect(_ui_root, _playback)
	_ui_root.add_theme_constant_override("margin_left", 34)
	_ui_root.add_theme_constant_override("margin_right", 34)
	_ui_root.add_theme_constant_override("margin_top", 20)
	_ui_root.add_theme_constant_override("margin_bottom", 18)
	var frame := BroadcastUI.vbox(_ui_root, 10, BoxContainer.ALIGNMENT_BEGIN, true)
	var top := BroadcastUI.hbox(frame, 10, BoxContainer.ALIGNMENT_BEGIN, true)
	var led := FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.DANGER, true, 1.2)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(led)
	BroadcastUI.lbl(top, "PLAY  //  EBS-87", 20, FrontEndTheme.PAPER, 2)
	_station_tag = BroadcastUI.lbl(top, "WX-03 : BROADCAST DESK", 18, FrontEndTheme.AMBER, 2, HORIZONTAL_ALIGNMENT_CENTER)
	_station_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_counter = BroadcastUI.lbl(top, "SP   00:00:00", 20, FrontEndTheme.CYAN, 2, HORIZONTAL_ALIGNMENT_RIGHT)
	frame.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.30)))
	var stage := Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(stage)
	_build_desk_station(stage)
	_build_settings_terminal(stage)
	_build_suit_locker_station(stage)
	frame.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.CYAN, 0.22)))
	var bottom := BroadcastUI.hbox(frame, 12, BoxContainer.ALIGNMENT_BEGIN, true)
	var caps := FrontEndTheme.KeyCapBar.new([{"action": "nav", "label": "SELECT"}, {"action": "confirm", "label": "ENGAGE"}, {"action": "cancel", "label": "BACK"}])
	caps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(caps)
	BroadcastUI.lbl(bottom, "OCT 31 1987  //  CH 03", 18, Color(FrontEndTheme.AMBER, 0.80), 1)
	_playback.hide()


func _build_desk_station(parent: Control) -> void:
	BroadcastUI.full_rect(_desk_view, parent)
	_desk_col = BroadcastUI.vbox(_desk_view, 12, BoxContainer.ALIGNMENT_BEGIN, true)
	_desk_col.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	_desk_col.offset_left = 10
	_desk_col.offset_top = 18
	_desk_col.offset_right = 430
	_desk_col.offset_bottom = -8
	var tbox := BroadcastUI.vbox(_desk_col, -18, BoxContainer.ALIGNMENT_BEGIN, true)
	for pair: Array in [["FALLOUT", FrontEndTheme.PAPER, Color(0.098, 0.294, 0.302)], ["FORECAST", FrontEndTheme.AMBER, Color(0.290, 0.161, 0.031)]]:
		var l := BroadcastUI.lbl(tbox, str(pair[0]), 96, pair[1] as Color, 2)
		l.add_theme_constant_override("shadow_offset_x", 3)
		l.add_theme_constant_override("shadow_offset_y", 3)
		l.add_theme_color_override("font_shadow_color", pair[2] as Color)
	var alert_row := BroadcastUI.hbox(_desk_col, 8, BoxContainer.ALIGNMENT_BEGIN, true)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.24, 0.14, 0.03, 0.90), FrontEndTheme.AMBER, 3, 8, 2))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	alert_row.add_child(badge)
	BroadcastUI.lbl(badge, "CIVIL DEFENSE ALERT", 16, FrontEndTheme.AMBER_BRIGHT)
	BroadcastUI.lbl(alert_row, "ACID FRONT // PINECREST", 17, FrontEndTheme.CYAN, 1)
	_status_banner = PanelContainer.new()
	_status_banner.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.CYAN, 3, 10, 5))
	_status_banner.hide()
	_desk_col.add_child(_status_banner)
	var srow := BroadcastUI.hbox(_status_banner, 8)
	srow.add_child(FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.CYAN, true, 3.0))
	_status_label = BroadcastUI.lbl(srow, "", 19, FrontEndTheme.CYAN, 1)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu.custom_minimum_size.x = 368.0
	_menu.add_theme_constant_override("separation", 7)
	_desk_col.add_child(_menu)
	if OS.has_feature("web"):
		var row := BroadcastUI.hbox(_menu, 7)
		FrontEndTheme.make_switch(row, "01  PLAY SOLO", _on_play, "primary").size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_download = FrontEndTheme.make_switch(row, "DESKTOP", _on_download, "channel", 44, false, HORIZONTAL_ALIGNMENT_CENTER)
		_download.custom_minimum_size.x = 132
		_download.tooltip_text = "Windows / Linux build"
	else:
		FrontEndTheme.make_switch(_menu, "01  PLAY SOLO", _on_play, "primary")
	_menu_grid.add_theme_constant_override("h_separation", 7)
	_menu_grid.add_theme_constant_override("v_separation", 7)
	_menu.add_child(_menu_grid)
	FrontEndTheme.make_switch(_menu_grid, "02  CLOUD PLAY", _on_join, "system")
	_suit_button = FrontEndTheme.make_switch(_menu_grid, "03  SUIT LOCKER", func() -> void: _show_station("suit"))
	_feats_button = FrontEndTheme.make_switch(_menu_grid, "04  ACHIEVEMENTS", _open_feats)
	_settings_button = FrontEndTheme.make_switch(_menu_grid, "05  SETTINGS", func() -> void: _show_station("terminal"))
	FrontEndTheme.make_switch(_menu_grid, "06  QUIT", _on_quit, "ghost").visible = not OS.has_feature("web")
	_set_menu_enabled(false)
	_build_locker_tag()


func _build_locker_tag() -> void:
	var tag := PanelContainer.new()
	tag.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	tag.offset_left = -216
	tag.offset_top = -54
	tag.offset_right = -10
	tag.offset_bottom = -8
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.025, 0.04, 0.055, 0.72), Color(FrontEndTheme.AMBER, 0.40), 3, 10, 5))
	_desk_view.add_child(tag)
	var row := BroadcastUI.hbox(tag, 8, BoxContainer.ALIGNMENT_BEGIN, true)
	var led := FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.ACID, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(led)
	var col := BroadcastUI.vbox(row, -2, BoxContainer.ALIGNMENT_BEGIN, true)
	BroadcastUI.lbl(col, "LOCKER 01 // READY", 16, FrontEndTheme.AMBER_BRIGHT, 1)
	var cs := Settings.player_name.to_upper() if Settings.player_name != "" else "UNIT-01"
	BroadcastUI.lbl(col, cs + "  /  " + Cosmetics.skin_name(Settings.suit_skin), 15, FrontEndTheme.MUTED)


func _build_settings_terminal(parent: Control) -> void:
	var center := BroadcastUI.full_rect(CenterContainer.new(), parent)
	_settings_panel.custom_minimum_size.x = 486
	_settings_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.AMBER, 3, 18, 14))
	_settings_panel.hide()
	center.add_child(_settings_panel)
	_settings_panel.add_child(FrontEndTheme.CrtCornerOverlay.new(Color(FrontEndTheme.AMBER, 0.65), 12.0))
	_settings.add_theme_constant_override("separation", 6)
	_settings_panel.add_child(_settings)
	var head := BroadcastUI.hbox(_settings, 8)
	var led := FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.AMBER, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(led)
	BroadcastUI.lbl(head, "SYS://CALIBRATION_TERM_87", 28, FrontEndTheme.AMBER_BRIGHT, 1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	BroadcastUI.lbl(head, "REV 4.7", 17, FrontEndTheme.CYAN, 1)
	_settings.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.35)))
	_settings_grid.add_theme_constant_override("h_separation", 18)
	_settings_grid.add_theme_constant_override("v_separation", 6)
	_settings.add_child(_settings_grid)
	_settings_left.add_theme_constant_override("separation", 6)
	_settings_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_grid.add_child(_settings_left)
	_rockers_col = BroadcastUI.vbox(_settings_grid, 6)
	_rockers_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sens := FrontEndTheme.MeterSlider.new("AIM SENSITIVITY", 0.0005, 0.006, Settings.mouse_sensitivity,
		func(v: float) -> void: Settings.mouse_sensitivity = v,
		func(v: float) -> String: return "%d%%" % int(round(inverse_lerp(0.0005, 0.006, v) * 100.0)))
	var vol := FrontEndTheme.MeterSlider.new("AUDIO GAIN", 0.0, 1.0, Settings.master_volume,
		func(v: float) -> void: Settings.master_volume = v; Settings.apply(),
		func(v: float) -> String: return "%d%%" % int(round(v * 100.0)))
	_settings_left.add_child(sens)
	_settings_left.add_child(vol)
	_settings_initial = sens.slider
	_settings_meters = [sens, vol]
	var rr := FrontEndTheme.hairline(Color(FrontEndTheme.CYAN, 0.22))
	_rockers_col.add_child(rr)
	_settings_rows.append(rr)
	for r: Button in [
		FrontEndTheme.RockerSwitch.new("RETRO VHS SIGNAL", Settings.retro_enabled, Settings.set_retro),
		FrontEndTheme.RockerSwitch.new("REDUCED FLASHING", Settings.reduced_flash, Settings.set_reduced_flash),
		FrontEndTheme.RockerSwitch.new("LARGE HELMET HUD", Settings.hud_scale > 1.0, Settings.set_large_hud),
		FrontEndTheme.RockerSwitch.new("FPS TELEMETRY", Settings.perf_overlay, func(on: bool) -> void: Settings.perf_overlay = on; Settings.save()),
		FrontEndTheme.RockerSwitch.new("SEND DIAGNOSTICS", Settings.telemetry_enabled, func(on: bool) -> void: Settings.telemetry_enabled = on; Settings.save()),
	]:
		_rockers_col.add_child(r)
		_settings_rows.append(r)
		_rockers.append(r)
	var tr := FrontEndTheme.hairline(Color(FrontEndTheme.CYAN, 0.22))
	_settings.add_child(tr)
	var srv := BroadcastUI.hbox(_settings, 8)
	BroadcastUI.lbl(srv, "RELAY (WSS)", 18, FrontEndTheme.CYAN, 1)
	var edit := LineEdit.new()
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text = Settings.server_url
	edit.placeholder_text = Net.CLOUD_URL
	edit.custom_minimum_size.y = 34
	edit.text_changed.connect(func(t: String) -> void: Settings.server_url = t.strip_edges())
	edit.text_submitted.connect(func(_t: String) -> void: Sound.play("ui_click"); Settings.save())
	BroadcastUI.focus_sound(edit)
	srv.add_child(edit)
	_settings_rows.append(edit)
	var foot := BroadcastUI.hbox(_settings, 8)
	var exp_btn := FrontEndTheme.make_switch(foot, "EXPORT PERF LOG", func() -> void: pass, "channel", 38, true, HORIZONTAL_ALIGNMENT_CENTER)
	exp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exp_btn.pressed.connect(func() -> void: Perf.export_report(); exp_btn.text = "REPORT DOWNLOADED" if OS.has_feature("web") else "REPORT SAVED")
	var back := FrontEndTheme.make_switch(foot, "BACK", func() -> void: _show_station("desk"), "primary", 38, true, HORIZONTAL_ALIGNMENT_CENTER)
	back.custom_minimum_size.x = 128
	_settings_rows.append_array([exp_btn, back])
	_settings_tail = [tr, srv, foot]


func _build_suit_locker_station(parent: Control) -> void:
	_suit_aligner = BroadcastUI.vbox(parent, 0, BoxContainer.ALIGNMENT_CENTER, true)
	_suit_aligner.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	_suit_aligner.offset_left = 10
	_suit_aligner.offset_right = 398
	_suit_panel.custom_minimum_size.x = 388
	_suit_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.AMBER, 3, 16, 14))
	_suit_panel.hide()
	_suit_aligner.add_child(_suit_panel)
	_suit_panel.add_child(FrontEndTheme.CrtCornerOverlay.new(Color(FrontEndTheme.AMBER, 0.55), 10.0))
	var col := BroadcastUI.vbox(_suit_panel, 10)
	var head := BroadcastUI.hbox(col, 8)
	var led := FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.ACID, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(led)
	BroadcastUI.lbl(head, "DECON LOCKER 01", 28, FrontEndTheme.AMBER_BRIGHT, 1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.35)))
	_suit_rig = SuitRigDrawer.new(false)
	_suit_rig.changed.connect(func(c: int, s: int) -> void:
		Settings.suit_color = c
		Settings.suit_skin = s
		Settings.save()
		if _room:
			_room.set_suit_look(c, s))
	col.add_child(_suit_rig)
	_suit_back = FrontEndTheme.make_switch(col, "BACK TO DESK", func() -> void: _show_station("desk"), "primary", 40, true, HORIZONTAL_ALIGNMENT_CENTER)


func _layout_touch_menu() -> void:
	var touch := TouchInput.enabled
	var target := maxf(44.0, FrontEndTheme.touch_target())
	for b: Button in _menu_buttons():
		b.custom_minimum_size.y = target
		if b.get_parent() == _menu_grid:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_grid.columns = 2 if touch else 1
	if _desk_col:
		_desk_col.offset_right = 560 if touch else 430
	if _download:
		_download.visible = not touch
	_settings_grid.columns = 2 if touch else 1
	_settings_panel.custom_minimum_size.x = 880.0 if touch else 486.0
	if _terminal_touch != int(touch) and not (_terminal_touch == -1 and not touch):
		_reflow_terminal(touch)
	_terminal_touch = int(touch)
	_layout_settings_rows(touch, target)
	_suit_panel.custom_minimum_size.x = 540.0 if touch else 388.0
	if _suit_aligner:
		_suit_aligner.offset_right = 560.0 if touch else 398.0
	_suit_back.custom_minimum_size.y = target if touch else 40.0
	_suit_rig.set_touch_target(target if touch else 0.0)


func _reflow_terminal(touch: bool) -> void:
	if touch:
		for n: Control in [_settings_tail[1], _rockers[0], _rockers[1]]:
			n.reparent(_settings_left, false)
		_settings_tail[0].reparent(_settings, false)
		_settings_tail[2].reparent(_rockers_col, false)
		return
	for r: Button in _rockers:
		r.reparent(_rockers_col, false)
	for n: Control in _settings_tail:
		n.reparent(_settings, false)


func _layout_settings_rows(touch: bool, target: float) -> void:
	for row: Control in _settings_rows:
		if row is ColorRect:
			row.visible = not touch
		elif row is LineEdit:
			row.custom_minimum_size.y = target if touch else 34.0
		elif row is Button:
			row.custom_minimum_size.y = target if touch else (34.0 if row is FrontEndTheme.RockerSwitch else 38.0)
	for m: FrontEndTheme.MeterSlider in _settings_meters:
		m.set_track_height(target if touch else 22.0)


func _process(delta: float) -> void:
	if _ejecting:
		return
	var prev := _t
	_t += delta
	if _menu_ready:
		var secs := int(_t - PLAY)
		if secs != _seconds:
			_seconds = secs
			_counter.text = "SP   %02d:%02d:%02d" % [secs / 3600, (secs / 60) % 60, secs % 60]
		return
	if prev < ENGAGE and _t >= ENGAGE:
		_play_transport(INSERT)
	if prev < THREAD and _t >= THREAD:
		_play_transport(WHIRR)
	if prev < TRACK and _t >= TRACK and not Settings.reduced_flash:
		_tracking.stream = TRACKING
		_tracking.play()
	if _t >= PLAY:
		_finish_intro()
	else:
		_animate_intro()


func _animate_intro() -> void:
	_deck.tape_depth = lerpf(-84.0, 0.0, smoothstep(0.0, ENGAGE, _t)) + VcrDeck.CASSETTE.y * smoothstep(ENGAGE, 0.62, _t)
	_deck.reel_angle = maxf(0.0, _t - THREAD) * 18.0
	_deck.shake = 3.0 * sin(TAU * 8.0 * (_t - ENGAGE)) * exp(-11.0 * (_t - ENGAGE)) if _t >= ENGAGE and not Settings.reduced_flash else 0.0
	_deck.display = "--:--" if _t < ENGAGE else ("LOAD" if _t < TRACK else "00:00")
	_deck.play_lit = _t >= TRACK
	if _t >= TRACK:
		var sw := smoothstep(TRACK, PLAY, _t)
		_intro.modulate.a = 1.0 - sw
		_playback.show()
		if _room:
			_room.set_active(true)
		var strength := sin(PI * sw) * (0.22 if Settings.reduced_flash else 0.58)
		_snow_material.set_shader_parameter("strength", strength)
		_snow.visible = strength > 0.001


func _input(event: InputEvent) -> void:
	if not _menu_ready and event.is_pressed() and not event.is_echo() and (
			event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton or event is InputEventScreenTouch):
		_tracking.stop()
		_play_transport(FAST_FORWARD)
		_finish_intro()
		get_viewport().set_input_as_handled()
		return
	if _suit_panel.visible and _room:
		_drag_suit(event)
	if (_settings_panel.visible or _suit_panel.visible) and event.is_action_pressed("ui_cancel"):
		Sound.play("ui_click")
		_show_station("desk")
		get_viewport().set_input_as_handled()


func _drag_suit(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		_dragging_suit = button.pressed and button.position.x > 420.0
	elif event is InputEventMouseMotion and _dragging_suit:
		_room.spin_suit((event as InputEventMouseMotion).relative.x * 0.012)


func _finish_intro() -> void:
	MenuState.title_played = true
	_t = PLAY
	_menu_ready = true
	_intro.hide()
	_snow.hide()
	_playback.show()
	if _room:
		_room.set_active(true)
		_room.set_suit_look(Settings.suit_color, Settings.suit_skin)
	_set_menu_enabled(true)
	_menu_buttons()[0].grab_focus()


func _play_transport(stream: AudioStream) -> void:
	_transport.stream = stream
	_transport.volume_db = Sound.cue_gain(stream.resource_path.get_file().get_basename(), -11.0)
	_transport.play()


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
	_status_label.text = "TUNING RELAY..."
	_status_banner.show()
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
	_status_banner.hide()
	_set_menu_enabled(true)
	_show_error("JOIN FAILED  //  %s" % (Net.last_error if Net.last_error != "" else "NO ANSWER"))


func _set_menu_enabled(enabled: bool) -> void:
	for b: Button in _menu_buttons():
		b.disabled = not enabled


func _menu_buttons() -> Array[Button]:
	var out: Array[Button] = []
	for child: Node in _menu.get_children():
		if child is Button:
			out.append(child as Button)
		elif child is Container:
			for inner: Node in child.get_children():
				if inner is Button:
					out.append(inner as Button)
	return out


func _on_download() -> void:
	var file := ""
	if OS.has_feature("web"):
		var agent := str(JavaScriptBridge.eval("navigator.userAgent", true)).to_lower()
		if "windows" in agent: file = "FalloutForecast-windows-x86_64.zip"
		elif "linux" in agent and not ("android" in agent): file = "FalloutForecast-linux-x86_64.tar.gz"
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
	var tw := create_tween()
	tw.tween_property(_deck, "tape_depth", -45.0, 0.78).from(VcrDeck.CASSETTE.y).set_trans(Tween.TRANS_CUBIC)
	tw.tween_interval(0.16)
	tw.tween_callback(_finish_eject)


func _finish_eject() -> void:
	_transport.stop()
	_transport.stream = null
	await get_tree().process_frame
	get_tree().quit()


func _show_error(txt: String) -> void:
	if is_instance_valid(_error_panel):
		_error_panel.queue_free()
	_menu.hide()
	_error_panel = PanelContainer.new()
	_error_panel.custom_minimum_size.x = 380.0
	_error_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.DANGER, 4, 14, 12))
	_menu.get_parent().add_child(_error_panel)
	var col := BroadcastUI.vbox(_error_panel, 10)
	var head := BroadcastUI.hbox(col, 8)
	head.add_child(FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.DANGER, true, 2.5))
	BroadcastUI.lbl(head, "SIGNAL FAULT", 20, FrontEndTheme.DANGER, 1)
	BroadcastUI.lbl(col, txt.to_upper(), 20, FrontEndTheme.PAPER, 1).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var back := FrontEndTheme.make_switch(col, "DISMISS", func() -> void:
		_error_panel.queue_free()
		_error_panel = null
		_menu.show()
		_menu_buttons()[0].grab_focus(), "danger", 40, true, HORIZONTAL_ALIGNMENT_CENTER)
	back.grab_focus()
	BroadcastUI.reveal(_error_panel)


func _open_feats() -> void:
	if is_instance_valid(_feats_screen):
		return
	_feats_screen = FeatsScreen.new()
	_ui_root.hide()
	_feats_screen.closed.connect(func() -> void:
		_ui_root.show()
		_feats_button.grab_focus())
	add_child(_feats_screen)
	SceneLoader.tracking_wipe()


func _show_station(station: String) -> void:
	var was_suit := _suit_panel.visible
	if station == "desk":
		Settings.save()
		_dragging_suit = false
	_desk_view.visible = station == "desk"
	_settings_panel.visible = station == "terminal"
	_suit_panel.visible = station == "suit"
	_station_tag.text = "WX-03 : " + ("CRT CALIBRATION TERMINAL" if station == "terminal" else ("DECON LOCKER 01" if station == "suit" else "BROADCAST DESK"))
	if _room:
		_room.set_station(station)
		_room.set_suit_look(_suit_rig.color if station == "suit" else Settings.suit_color, _suit_rig.skin if station == "suit" else Settings.suit_skin)
	if station == "terminal":
		_settings_initial.grab_focus()
	elif station == "suit":
		_suit_rig.focus_selected()
	else:
		(_suit_button if was_suit else _settings_button).grab_focus()
	Sound.play("vcr_whirr", -20.0 if station != "desk" else -22.0, 1.35 if station == "terminal" else (1.25 if station == "suit" else 1.15))
	SceneLoader.tracking_wipe()
