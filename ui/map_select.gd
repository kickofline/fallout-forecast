class_name MapSelect
extends Control
## 1987 Civil Defense Emergency Weather Forecast Wall: Doppler radar backdrop,
## large recessed CRT Channel Monitor + pinned Sector Dossier, and a horizontal
## channel tuner strip for Solo deploy, Host select, or Squad voting.

signal dismissed

enum Mode { SOLO, HOST_PICK, VOTE }
const TITLE_SCENE := "res://ui/title.tscn"
const RETRO_SCREEN := preload("res://retro/retro_screen.tscn")
const MONITOR_SHADER := """
shader_type canvas_item;
uniform vec4 tint : source_color;
void fragment() {
	vec2 uv = UV;
	float bars = step(.5, fract(floor(uv.x * 7.0) * .43));
	float strip = step(.73, uv.y);
	float grid = step(.975, fract(uv.y * 13.0));
	float scan = step(.45, fract(uv.y * 56.0));
	float level = .18 + .19 * bars + .1 * strip + .06 * grid + .06 * scan;
	float vignette = 1.0 - .65 * distance(uv, vec2(.5));
	COLOR = vec4(tint.rgb * level * vignette + vec3(.02, .03, .045), 1.0);
}
"""
const RADAR_WALL_SHADER := """
shader_type canvas_item;
uniform bool steady = false;
void fragment() {
	vec2 uv = UV;
	vec3 bg = mix(vec3(.024, .036, .048), vec3(.042, .058, .068), 1.0 - uv.y);
	// Graticule grid
	float gx = step(.988, fract(uv.x * 16.0));
	float gy = step(.986, fract(uv.y * 12.0));
	bg += vec3(.04, .09, .10) * max(gx, gy) * .55;
	// Doppler radar scope anchored upper-right
	vec2 rc = (uv - vec2(.78, .28)) * vec2(1.4, 1.0);
	float r = length(rc);
	float rings = smoothstep(.006, .0, abs(fract(r * 6.0) - .5) - .48) * step(r, .52);
	float cross = (smoothstep(.003, .0, abs(rc.x)) + smoothstep(.003, .0, abs(rc.y))) * step(r, .52);
	bg += vec3(.08, .22, .16) * (rings * .45 + cross * .25);
	if (!steady && r < .52) {
		float ang = atan(rc.y, rc.x);
		float sweep = fract((ang / 6.2831853) - TIME * .18);
		float beam = pow(1.0 - sweep, 7.0) * .24;
		float storm = smoothstep(.18, .02, length(rc - vec2(-.12, .08))) * .25;
		bg += vec3(.55, .82, .28) * (beam + storm * beam * 2.4);
	}
	float vig = 1.0 - .45 * dot(uv * 2.0 - 1.0, uv * 2.0 - 1.0);
	COLOR = vec4(bg * clamp(vig, .45, 1.0), 1.0);
}
"""

var mode := Mode.SOLO
var _maps: Array[Dictionary] = []
var _cards: Array[Button] = []
var _card_pips: Array[FrontEndTheme.VotePips] = []
var _card_leds: Array[FrontEndTheme.StatusLed] = []
var _selection := ""
var _inspected := ""

var _hero_channel: Label
var _hero_name: Label
var _hero_blurb: Label
var _hero_badge_panel: PanelContainer
var _hero_badge_label: Label
var _hero_freq: Label
var _hero_acid_bar: ProgressBar
var _hero_shelter_bar: ProgressBar
var _hero_pips: FrontEndTheme.VotePips
var _hero_vote_row: HBoxContainer
var _hero_tex: TextureRect
var _hero_bars: ColorRect
var _hero_led: FrontEndTheme.StatusLed

const SECTOR_TELEMETRY := {
	"pinecrest": {"freq": "103.7 MHz", "acid": 0.72, "shelter": 0.78},
	"harbor": {"freq": "105.1 MHz", "acid": 0.85, "shelter": 0.62},
	"maple_hollow": {"freq": "107.9 MHz", "acid": 0.80, "shelter": 0.56},
	"sandbox": {"freq": "DEV 00.0", "acid": 0.20, "shelter": 0.90},
	"random": {"freq": "SCANNING", "acid": 0.65, "shelter": 0.65},
}

var _back: Button
var _deploy: Button
var _error: Label
var _starting := false

static var _monitor_shader: Shader
static var _radar_shader: Shader


func _ready() -> void:
	TouchInput.release_pointer()
	theme = FrontEndTheme.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if Net.dedicated:
		return

	# 1. Doppler Radar Weather Wall backdrop
	var wall := ColorRect.new()
	wall.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rmat := ShaderMaterial.new()
	rmat.shader = _shared_radar_shader()
	rmat.set_shader_parameter("steady", Settings.reduced_flash)
	wall.material = rmat
	add_child(wall)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 12)
	margin.add_child(root_box)
	BroadcastUI.reveal(root_box)

	# 2. Top Forecast Board Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	root_box.add_child(header)
	var h_led := FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.AMBER, true, 1.4)
	h_led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(h_led)
	var heading := FrontEndTheme.label("EBS FORECAST BOARD  //  SECTOR TUNER", 28, FrontEndTheme.AMBER_BRIGHT, 1)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	var mode_tag := "SOLO DEPLOY" if mode == Mode.SOLO else ("HOST CHANNEL" if mode == Mode.HOST_PICK else "SQUAD VOTE")
	var mode_pill := PanelContainer.new()
	mode_pill.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.04, 0.12, 0.15, 0.88), FrontEndTheme.CYAN, 3, 10, 3))
	header.add_child(mode_pill)
	mode_pill.add_child(FrontEndTheme.label(mode_tag, 18, FrontEndTheme.CYAN, 0))

	root_box.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.32)))

	# 3. Upper Hero Area: Recessed CRT Monitor (left) + Pinned Sector Dossier (right)
	var hero := HBoxContainer.new()
	hero.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero.add_theme_constant_override("separation", 14)
	root_box.add_child(hero)
	_build_hero_monitor(hero)
	_build_hero_dossier(hero)

	# 4. Horizontal Channel Tuner Strip
	var tuner_frame := PanelContainer.new()
	tuner_frame.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, Color(FrontEndTheme.CYAN, 0.34), 2, 10, 8))
	root_box.add_child(tuner_frame)
	var cards := HBoxContainer.new()
	cards.alignment = BoxContainer.ALIGNMENT_CENTER
	cards.add_theme_constant_override("separation", 8)
	tuner_frame.add_child(cards)

	_maps = Maps.available()
	_maps.append(Maps.RANDOM)
	for map in _maps:
		_build_channel_card(cards, map)

	# 5. Error line (Solo load fail)
	if mode == Mode.SOLO:
		_error = FrontEndTheme.label("", 19, FrontEndTheme.DANGER, 1)
		_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_error.hide()
		root_box.add_child(_error)
		SceneLoader.load_failed.connect(_on_load_failed)

	# 6. Bottom Key-Caps + Action Switches
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	root_box.add_child(bottom)
	var caps := FrontEndTheme.KeyCapBar.new([
		{"action": "lr", "label": "TUNE"},
		{"action": "confirm", "label": "VOTE" if mode == Mode.VOTE else "SELECT", "touch": "TAP"},
		{"action": "cancel", "label": "BACK"},
	])
	caps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caps.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom.add_child(caps)

	_back = _action(bottom, "BACK", _on_back, "primary" if mode == Mode.VOTE else "ghost")
	if mode != Mode.VOTE:
		_deploy = _action(bottom, "PLAY" if mode == Mode.SOLO else "SET CHANNEL", _confirm, "primary")

	# Subtle VHS interface scanlines when standalone (in Solo mode)
	if mode == Mode.SOLO and DisplayServer.get_name() != "headless":
		var retro := RETRO_SCREEN.instantiate() as CanvasLayer
		retro.interface_only = true
		retro.get_node("VHS").hide()
		add_child(retro)

	TouchInput.layout_changed.connect(_layout_touch)
	_layout_touch()

	_selection = Maps.fallback(Settings.solo_map_id) if mode == Mode.SOLO else Net.lobby_map_id
	_inspected = _selection if not _selection.is_empty() else str(_maps[0].id)
	if mode == Mode.VOTE:
		Net.roster_changed.connect(_refresh)
	_refresh()
	_link_focus()
	var initial: Button = _cards[0]
	for i in _maps.size():
		if _maps[i].id == _selection:
			initial = _cards[i]
	initial.grab_focus()


func _build_hero_monitor(parent: Control) -> void:
	var bezel := PanelContainer.new()
	bezel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bezel.size_flags_stretch_ratio = 1.35
	bezel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.018, 0.028, 0.038, 0.94), FrontEndTheme.AMBER, 3, 10, 10))
	parent.add_child(bezel)
	bezel.add_child(FrontEndTheme.CrtCornerOverlay.new(Color(FrontEndTheme.AMBER, 0.70), 12.0))

	var box := Control.new()
	box.clip_contents = true
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bezel.add_child(box)

	_hero_bars = ColorRect.new()
	_hero_bars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = _shared_monitor_shader()
	mat.set_shader_parameter("tint", FrontEndTheme.AMBER)
	_hero_bars.material = mat
	box.add_child(_hero_bars)

	_hero_tex = TextureRect.new()
	_hero_tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hero_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hero_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	box.add_child(_hero_tex)

	# CRT monitor OSD overlay bar
	var osd := PanelContainer.new()
	osd.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	osd.offset_bottom = 32
	osd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	osd.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.01, 0.02, 0.03, 0.72), Color(FrontEndTheme.AMBER, 0.28), 0, 10, 4))
	box.add_child(osd)
	var orow := HBoxContainer.new()
	orow.add_theme_constant_override("separation", 8)
	orow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	osd.add_child(orow)
	_hero_led = FrontEndTheme.StatusLed.new(8.0, FrontEndTheme.ACID, true)
	_hero_led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	orow.add_child(_hero_led)
	_hero_channel = FrontEndTheme.label("CH 01", 19, FrontEndTheme.AMBER_BRIGHT, 1)
	_hero_channel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	orow.add_child(_hero_channel)
	orow.add_child(FrontEndTheme.label("LIVE CAM FEED", 16, FrontEndTheme.CYAN, 1))


func _build_hero_dossier(parent: Control) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 0.92
	panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, Color(FrontEndTheme.CYAN, 0.45), 3, 16, 14))
	parent.add_child(panel)
	panel.add_child(FrontEndTheme.CrtCornerOverlay.new(Color(FrontEndTheme.CYAN, 0.45), 10.0))

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	var top := HBoxContainer.new()
	col.add_child(top)
	var b_lbl := FrontEndTheme.label("SECTOR BRIEFING", 17, FrontEndTheme.CYAN, 1)
	b_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(b_lbl)
	_hero_freq = FrontEndTheme.label("103.7 MHz", 17, FrontEndTheme.AMBER, 1)
	top.add_child(_hero_freq)
	col.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.30)))

	_hero_name = FrontEndTheme.label("PINECREST", 42, FrontEndTheme.PAPER, 2)
	_hero_name.clip_text = true
	_hero_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(_hero_name)

	_hero_badge_panel = PanelContainer.new()
	_hero_badge_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_hero_badge_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.20, 0.12, 0.03, 0.88), FrontEndTheme.AMBER, 3, 10, 3))
	col.add_child(_hero_badge_panel)
	_hero_badge_label = FrontEndTheme.label("ACID STORM WARNING", 17, FrontEndTheme.AMBER_BRIGHT, 0)
	_hero_badge_panel.add_child(_hero_badge_label)

	_hero_blurb = FrontEndTheme.label("", 22, FrontEndTheme.MUTED, 1)
	_hero_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hero_blurb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_hero_blurb)

	# Visual weather telemetry gauges
	col.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.CYAN, 0.22)))
	var g1 := HBoxContainer.new()
	g1.add_theme_constant_override("separation", 10)
	col.add_child(g1)
	var l1 := FrontEndTheme.label("ACID FRONT", 16, FrontEndTheme.MUTED, 0)
	l1.custom_minimum_size.x = 104
	g1.add_child(l1)
	_hero_acid_bar = ProgressBar.new()
	_hero_acid_bar.show_percentage = false
	_hero_acid_bar.max_value = 1.0
	_hero_acid_bar.custom_minimum_size.y = 10
	_hero_acid_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_acid_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	BroadcastUI.bar(_hero_acid_bar, FrontEndTheme.ACID)
	g1.add_child(_hero_acid_bar)

	var g2 := HBoxContainer.new()
	g2.add_theme_constant_override("separation", 10)
	col.add_child(g2)
	var l2 := FrontEndTheme.label("COVER DENSITY", 16, FrontEndTheme.MUTED, 0)
	l2.custom_minimum_size.x = 104
	g2.add_child(l2)
	_hero_shelter_bar = ProgressBar.new()
	_hero_shelter_bar.show_percentage = false
	_hero_shelter_bar.max_value = 1.0
	_hero_shelter_bar.custom_minimum_size.y = 10
	_hero_shelter_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_shelter_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	BroadcastUI.bar(_hero_shelter_bar, FrontEndTheme.CYAN)
	g2.add_child(_hero_shelter_bar)

	_hero_vote_row = HBoxContainer.new()
	_hero_vote_row.add_theme_constant_override("separation", 10)
	_hero_vote_row.visible = mode == Mode.VOTE
	col.add_child(_hero_vote_row)
	_hero_vote_row.add_child(FrontEndTheme.label("SQUAD VOTES", 18, FrontEndTheme.CYAN, 1))
	_hero_pips = FrontEndTheme.VotePips.new(Net.MAX_PLAYERS, FrontEndTheme.AMBER_BRIGHT)
	_hero_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hero_vote_row.add_child(_hero_pips)


func _build_channel_card(parent: Control, map: Dictionary) -> void:
	var card := Button.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(140, 128)
	var id := str(map.id)
	card.pressed.connect(_pick.bind(id))
	var inspect := func():
		_inspected = id
		_refresh_hero()
	card.focus_entered.connect(inspect)
	card.mouse_entered.connect(inspect)
	FrontEndTheme.wire_switch(card, "ui_click")
	parent.add_child(card)
	_cards.append(card)

	var inset := MarginContainer.new()
	inset.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, 7)
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(inset)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.add_child(content)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(top)
	var ch := FrontEndTheme.label("CH " + str(map.channel), 16, map.accent, 0)
	ch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(ch)
	var led := FrontEndTheme.StatusLed.new(7.0, FrontEndTheme.AMBER, false)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(led)
	_card_leds.append(led)

	var monitor := ColorRect.new()
	monitor.clip_contents = true
	monitor.custom_minimum_size.y = 54
	monitor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	monitor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(monitor)
	if str(map.preview) != "" and ResourceLoader.exists(str(map.preview), "Texture2D"):
		var preview := TextureRect.new()
		preview.texture = load(str(map.preview)) as Texture2D
		preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		monitor.add_child(preview)
	else:
		var material := ShaderMaterial.new()
		material.shader = _shared_monitor_shader()
		material.set_shader_parameter("tint", map.accent)
		monitor.material = material

	var name_lbl := FrontEndTheme.label(str(map.name), 19, FrontEndTheme.PAPER, 1)
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(name_lbl)

	var pips := FrontEndTheme.VotePips.new(Net.MAX_PLAYERS, map.accent)
	pips.visible = mode == Mode.VOTE
	content.add_child(pips)
	_card_pips.append(pips)


func _refresh() -> void:
	if mode == Mode.VOTE:
		_selection = Net.lobby_my_vote
	for i in _maps.size():
		var id: String = _maps[i].id
		var accent: Color = _maps[i].accent
		var selected := id == _selection
		var bg := Color(accent.r * 0.22, accent.g * 0.22, accent.b * 0.22, 0.90) if selected else Color(0.035, 0.052, 0.068, 0.86)
		var card := _cards[i]
		card.add_theme_stylebox_override("normal", _border(bg, FrontEndTheme.AMBER_BRIGHT if selected else Color(FrontEndTheme.MUTED, 0.30), 2 if selected else 1))
		card.add_theme_stylebox_override("hover", _border(bg.lightened(0.10), FrontEndTheme.AMBER, 2))
		card.add_theme_stylebox_override("pressed", _border(bg, FrontEndTheme.AMBER_BRIGHT, 2))
		card.add_theme_stylebox_override("focus", _border(Color(FrontEndTheme.AMBER, 0.09), FrontEndTheme.AMBER_BRIGHT, 2))
		_card_leds[i].lit = selected
		_card_leds[i].color = FrontEndTheme.ACID if selected else FrontEndTheme.AMBER
		if mode == Mode.VOTE:
			var count := int(Net.lobby_vote_counts.get(id, 0))
			_card_pips[i].count = count
			_card_pips[i].accent = FrontEndTheme.AMBER_BRIGHT if selected else accent
			_card_pips[i].mine = selected
	_refresh_hero()


func _refresh_hero() -> void:
	var target_id := _inspected if not _inspected.is_empty() else (_selection if not _selection.is_empty() else str(_maps[0].id))
	var map: Dictionary = _maps[0]
	for entry in _maps:
		if str(entry.id) == target_id:
			map = entry
			break
	var id := str(map.id)
	var accent: Color = map.accent
	_hero_channel.text = "CH " + str(map.channel) + "  //  " + str(map.name)
	_hero_channel.add_theme_color_override("font_color", accent)
	_hero_name.text = str(map.name)
	_hero_blurb.text = str(map.blurb)
	_hero_led.color = FrontEndTheme.ACID if id == _selection else FrontEndTheme.AMBER
	var tele: Dictionary = SECTOR_TELEMETRY.get(id, {"freq": "EBS CH", "acid": 0.7, "shelter": 0.7})
	_hero_freq.text = str(tele.freq)
	_hero_acid_bar.value = float(tele.acid)
	_hero_shelter_bar.value = float(tele.shelter)

	var preview_path := str(map.preview)
	if preview_path != "" and ResourceLoader.exists(preview_path, "Texture2D"):
		_hero_tex.texture = load(preview_path) as Texture2D
		_hero_tex.show()
		_hero_bars.hide()
	else:
		_hero_tex.hide()
		_hero_bars.show()
		(_hero_bars.material as ShaderMaterial).set_shader_parameter("tint", accent)

	var feat_id := str(Feats.MAP_FEATS.get(id, ""))
	if feat_id != "" and Feats.is_done(feat_id):
		_hero_badge_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.08, 0.20, 0.08, 0.90), FrontEndTheme.ACID, 3, 10, 3))
		_hero_badge_label.text = "STORM CLEARED  //  RECORDED"
		_hero_badge_label.add_theme_color_override("font_color", FrontEndTheme.ACID)
	elif id == Maps.RANDOM_ID:
		_hero_badge_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.20, 0.06, 0.12, 0.88), accent, 3, 10, 3))
		_hero_badge_label.text = "AUTO-SCAN // ALL CHANNELS"
		_hero_badge_label.add_theme_color_override("font_color", accent)
	elif bool(map.get("dev_only", false)):
		_hero_badge_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.18, 0.14, 0.04, 0.88), FrontEndTheme.AMBER, 3, 10, 3))
		_hero_badge_label.text = "CALIBRATION RANGE // DEV"
		_hero_badge_label.add_theme_color_override("font_color", FrontEndTheme.AMBER_BRIGHT)
	else:
		_hero_badge_panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(Color(0.22, 0.11, 0.03, 0.88), FrontEndTheme.AMBER, 3, 10, 3))
		_hero_badge_label.text = "ACID FRONT WARNING"
		_hero_badge_label.add_theme_color_override("font_color", FrontEndTheme.AMBER_BRIGHT)

	if mode == Mode.VOTE:
		_hero_pips.count = int(Net.lobby_vote_counts.get(id, 0))
		_hero_pips.mine = id == _selection
		_hero_pips.accent = FrontEndTheme.AMBER_BRIGHT if id == _selection else accent


func _pick(id: String) -> void:
	if _starting:
		return
	_inspected = id
	if mode == Mode.VOTE:
		Net.vote_for_map(id)
		_refresh()
	else:
		_selection = id
		_refresh()


func _confirm() -> void:
	if _starting:
		return
	if mode == Mode.HOST_PICK:
		Net.set_lobby_map(_selection)
		dismissed.emit()
		return
	if TouchInput.enabled and not TouchInput.landscape:
		return
	_starting = true
	_error.hide()
	Settings.solo_map_id = Maps.resolve(_selection)
	Settings.save()
	hide()
	SceneLoader.goto(Maps.RUN_SCENE)


func _layout_touch() -> void:
	var height := maxf(44.0, 44.0 * TouchInput.units_per_css_pixel()) if TouchInput.enabled else 44.0
	if _deploy:
		_deploy.custom_minimum_size.y = height
		if mode == Mode.SOLO:
			_deploy.text = "ROTATE TO PLAY" if TouchInput.enabled and not TouchInput.landscape else "PLAY"
	_back.custom_minimum_size.y = height


func _on_load_failed(message: String) -> void:
	if _starting:
		_starting = false
		_error.text = message
		_error.show()
		show()
		_deploy.grab_focus()


func _on_back() -> void:
	if _starting:
		return
	if mode == Mode.SOLO:
		SceneLoader.cut_to(TITLE_SCENE)
	else:
		dismissed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		Sound.play("ui_click")
		_on_back()


func _link_focus() -> void:
	var last := _cards.size() - 1
	for i in _cards.size():
		var card := _cards[i]
		card.focus_neighbor_left = card.get_path_to(_cards[posmod(i - 1, _cards.size())])
		card.focus_neighbor_right = card.get_path_to(_cards[(i + 1) % _cards.size()])
		var action := _deploy if _deploy and i > last / 2.0 else _back
		card.focus_neighbor_bottom = card.get_path_to(action)
	_back.focus_neighbor_top = _back.get_path_to(_cards[0])
	if _deploy:
		_deploy.focus_neighbor_top = _deploy.get_path_to(_cards[last])


func _border(background: Color, accent: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = accent
	style.set_border_width_all(width)
	style.border_width_left = maxi(width, 3 if width >= 2 else 2)
	style.set_content_margin_all(0)
	return style


func _action(parent: Control, value: String, action: Callable, role: String) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size = Vector2(168, 44)
	FrontEndTheme.style_switch(button, role, false)
	FrontEndTheme.wire_switch(button, "ui_click")
	button.pressed.connect(action)
	parent.add_child(button)
	return button


static func _shared_monitor_shader() -> Shader:
	if _monitor_shader == null:
		_monitor_shader = Shader.new()
		_monitor_shader.code = MONITOR_SHADER
	return _monitor_shader


static func _shared_radar_shader() -> Shader:
	if _radar_shader == null:
		_radar_shader = Shader.new()
		_radar_shader.code = RADAR_WALL_SHADER
	return _radar_shader
