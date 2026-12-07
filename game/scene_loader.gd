extends CanvasLayer
## Autoload "SceneLoader": a VHS "loading tape" card for heavy scene changes
## (entering a run builds the whole map). Call SceneLoader.goto(path).
## The card draws for a couple of frames, then the scene loads through
## ResourceLoader's threaded API only (a plain load() of the same path at the
## same time deadlocked). Desktop loads in the background with a live bar; the
## single-threaded web build blocks behind the card instead of a frozen frame.
signal load_failed(message: String)
const MAP_REVEAL_SECONDS := 1.35
const TRACKING_SHADER := """
shader_type canvas_item;
uniform float progress = 1.0;
uniform bool steady = false;
void fragment() {
	float band = 1.0 - smoothstep(.025, .16, abs(UV.y - progress * 1.32 + .16));
	vec2 cell = floor(UV * vec2(260.0, 160.0));
	float noise = fract(sin(dot(cell, vec2(12.9898, 78.233)) + floor(progress * 17.0)) * 43758.5453);
	float lines = step(.56, fract(UV.y * 130.0));
	vec3 ink = vec3(.03, .06, .11);
	float fade = 1.0 - smoothstep(0.0, .76, progress);
	COLOR = vec4(ink + (steady ? 0.0 : band * noise * lines * .22),
		steady ? fade * .60 : max(fade * .84, band * .55));
}
"""
const PsaCard := preload("res://game/psa_card.gd")
## The run scene (main.gd) takes its district from here on _ready.
var run_map_id: String = ""
var run_map_scene: PackedScene
var _target: String = ""
var _loading_path: String = ""
var _map_id: String = ""
var _map_scene: PackedScene
var _online_run: bool = false
var _announcement: String = ""
var _entering: bool = false
var _map_pending: bool = false
var _waited: int = 0
var _clock: float = 0.0
var _bar: ProgressBar = ProgressBar.new()
var _caption: Label = Label.new()
var _district: Label = Label.new()
var _counter: Label = Label.new()
var _reels: _ReelTransport = _ReelTransport.new()
var _psa: PsaCard = PsaCard.new()
var _wipe: ColorRect = ColorRect.new()
var _wipe_tween: Tween
func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	var back := ColorRect.new()
	back.color = Color("#060a0f")
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var test_card := _TestCardBackdrop.new()
	test_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	test_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_child(test_card)
	var center := CenterContainer.new()
	center.theme = BroadcastUI.theme()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", BroadcastUI.front_bezel(BroadcastUI.FRONT_GLASS_DEEP, BroadcastUI.FRONT_AMBER, 3, 22, 18))
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 490
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	_label(head, "VHS TRANSPORT  //  CH 03", 17, BroadcastUI.FRONT_CYAN, 1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(head, "EBS-87", 17, BroadcastUI.FRONT_AMBER, 1)
	_reels.custom_minimum_size = Vector2(490, 74)
	box.add_child(_reels)
	for spec: Array in [[_caption, 42, BroadcastUI.FRONT_PAPER, 2], [_district, 24, BroadcastUI.FRONT_AMBER_BRIGHT, 1]]:
		var label: Label = spec[0]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		BroadcastUI.text(label, spec[1], spec[2], spec[3])
		box.add_child(label)
	_bar.custom_minimum_size = Vector2(490, 12); _bar.show_percentage = false; _bar.max_value = 1.0
	BroadcastUI.bar(_bar, BroadcastUI.FRONT_AMBER)
	box.add_child(_bar)
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	BroadcastUI.text(_counter, 20, BroadcastUI.FRONT_CYAN, 1)
	box.add_child(_counter)
	_psa.custom_minimum_size = Vector2(490, 134)  # Civil Defense pictograms, no sentences.
	box.add_child(_psa)
	# Broadcast OSD corner stamps matching Title.
	_label(back, ">" if OS.has_feature("web") else "▶", 18, BroadcastUI.FRONT_PAPER, 2).position = Vector2(36, 22)
	_label(back, "PLAY  //  TAPE FEED", 20, BroadcastUI.FRONT_PAPER, 2).position = Vector2(58, 20)
	var stamp := _label(back, "OCT 31 1987", 19, BroadcastUI.FRONT_AMBER, 2)
	stamp.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	stamp.offset_left = -160; stamp.offset_right = -36; stamp.offset_top = 20; stamp.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var tracking := CanvasLayer.new()
	tracking.layer = 121
	add_child(tracking)
	_wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shader := Shader.new()
	shader.code = TRACKING_SHADER
	_wipe.material = ShaderMaterial.new()
	(_wipe.material as ShaderMaterial).shader = shader
	_wipe.hide()
	tracking.add_child(_wipe)
	visible = false
	set_process(false); set_process_input(false)
func _label(parent: Node, text: String, font_size: int, color: Color, outline: int) -> Label:
	var label := Label.new()
	label.text = text
	BroadcastUI.text(label, font_size, color, outline)
	parent.add_child(label)
	return label
## Light menus switch on the normal scene-change frame while the wipe plays.
func cut_to(path: String) -> void:
	if get_tree().change_scene_to_file(path) == OK: tracking_wipe()
	else: push_error("SceneLoader: could not enter " + path)
func tracking_wipe() -> void:
	if DisplayServer.get_name() == "headless" or Net.dedicated: return
	if _wipe_tween and _wipe_tween.is_valid(): _wipe_tween.kill()
	var material := _wipe.material as ShaderMaterial
	material.set_shader_parameter("steady", Settings.reduced_flash)
	material.set_shader_parameter("progress", 0.0)
	_wipe.show()
	_wipe_tween = create_tween()
	_wipe_tween.tween_method(func(progress: float) -> void: material.set_shader_parameter("progress", progress), 0.0, 1.0, 0.21)
	_wipe_tween.tween_callback(_wipe.hide)
	if not Settings.reduced_flash: Sound.play("vhs_glitch", -29.0, 1.35)
## True while a scene change is in flight (Preload holds off meanwhile).
func busy() -> bool: return _target != "" or _entering
## Show the loading card and switch to `path` once it has loaded. Entering a run
## loads the district first, then main.tscn.
func goto(path: String, map_id: String = "") -> void:
	if _target != "" or _entering: return
	Perf.mark("load start " + path.get_file())
	_target = path; _loading_path = path; _map_id = ""; _map_scene = null; _announcement = ""
	_online_run = path == Maps.RUN_SCENE and Net.is_online()
	if path == Maps.RUN_SCENE:
		_map_id = Net.run_map_id if _online_run else Maps.fallback(map_id if map_id != "" else Settings.solo_map_id)
		_loading_path = Maps.entry(_map_id).scene
		if _online_run and Net.lobby_votes_enabled: _announcement = "VOTED: " + Maps.display_name(_map_id)
	_waited = 0; _clock = 0.0; _bar.value = 0.0
	_caption.text = _announcement if _announcement != "" else "LOADING TAPE"
	_district.text = Maps.display_name(_map_id) if not _map_id.is_empty() and _announcement.is_empty() else ""
	_district.visible = not _district.text.is_empty()
	_counter.text = "00:00"
	_psa.show_card(_psa.card + 1)
	visible = true
	tracking_wipe()
	set_process(true); set_process_input(true)
func _input(_event: InputEvent) -> void: get_viewport().set_input_as_handled()
func _process(delta: float) -> void:
	if _target == "": set_process(false); return
	_clock += delta
	if not Settings.reduced_flash: _reels.angle = _clock * 5.2; _reels.queue_redraw()
	if _announcement != "" and _clock < MAP_REVEAL_SECONDS: return
	_caption.text = "LOADING TAPE"
	if not _map_id.is_empty(): _district.text = Maps.display_name(_map_id); _district.show()
	_counter.text = "%02d:%02d" % [int(_clock / 60.0), int(_clock) % 60]
	# Let the card reach the screen before any blocking work.
	if _waited < 2:
		_waited += 1
		if _waited == 2 and ResourceLoader.load_threaded_request(_loading_path, "PackedScene", false) != OK:
			_on_loaded(load(_loading_path) as PackedScene)
		return
	var progress: Array[float] = []
	var status := ResourceLoader.load_threaded_get_status(_loading_path, progress)
	if not progress.is_empty():
		# Reserve 0.45..1.0 for post-load map batching and shader warm-up.
		var stage := float(progress[0])
		_bar.value = lerpf(_bar.value, stage if _map_id.is_empty() else (0.34 + stage * 0.11 if _map_scene else stage * 0.34), 0.4)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_on_loaded(ResourceLoader.load_threaded_get(_loading_path) as PackedScene)
	elif status in [ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE]:
		push_warning("SceneLoader: threaded load failed for %s; loading directly" % _loading_path)
		_on_loaded(load(_loading_path) as PackedScene)
func _on_loaded(scene: PackedScene) -> void:
	if scene == null or (_online_run and not Net.is_online()):
		_abort("COULD NOT LOAD " + _loading_path.get_file() if scene == null else "")
	elif _map_id != "" and _map_scene == null:
		_map_scene = scene; _loading_path = _target; _waited = 0
	else:
		_finish(scene)
## Update the visible loading card during post-load stages (batching, warm-up).
func set_stage(caption: String, progress: float, detail: String = "") -> void:
	if not visible: return
	_caption.text = caption
	_bar.value = maxf(_bar.value, clampf(progress, 0.0, 1.0))
	if not detail.is_empty(): _counter.text = detail
## The run scene calls this once its map, players and warm-up are ready.
func map_ready() -> void: _map_pending = false
func _finish(scene: PackedScene) -> void:
	Perf.mark("load done, entering scene")
	_entering = true; _target = ""
	_bar.value = 1.0 if _map_scene == null else maxf(_bar.value, 0.45)
	run_map_id = _map_id if _map_scene else ""; run_map_scene = _map_scene
	_map_pending = _map_scene != null; _map_scene = null
	var error := get_tree().change_scene_to_packed(scene)
	if error != OK:
		_abort("COULD NOT ENTER " + _loading_path.get_file())
		return
	# Keep the card up while the new scene's first draw (and the run's TUNING IN
	# warm-up) replaces it, so there is no flash.
	await get_tree().process_frame
	await get_tree().process_frame
	var run := get_tree().current_scene
	while _map_pending and is_instance_valid(run) and run.is_inside_tree(): await get_tree().process_frame
	_entering = false; _map_pending = false; visible = false
	set_process_input(false)
func _abort(message: String) -> void:
	_target = ""; _map_scene = null; run_map_scene = null; _entering = false; _map_pending = false; visible = false
	set_process_input(false)
	if not message.is_empty(): push_error("SceneLoader: " + message); load_failed.emit(message)

class _TestCardBackdrop extends Control:
	const BARS: Array[Color] = [Color("#3c3e36"), Color("#4d3c1a"), Color("#193d44"), Color("#1f3a1f"), Color("#3e1e36"), Color("#471d22"), Color("#192844")]
	func _draw() -> void:
		var w := size.x; var h := size.y
		draw_rect(Rect2(Vector2.ZERO, size), Color("#070c11"))
		# Subtle dark SMPTE strip across top and bottom, quiet CRT graticule, tape-window crosshair.
		var bw := w / float(BARS.size())
		for i: int in BARS.size():
			draw_rect(Rect2(i * bw, 0.0, bw + 1.0, 10.0), BARS[i])
			draw_rect(Rect2(i * bw, h - 10.0, bw + 1.0, 10.0), BARS[i].darkened(0.25))
		var grid := Color(0.36, 0.88, 0.90, 0.05)
		for gx: int in range(1, 12): draw_line(Vector2(w * gx / 12.0, 12.0), Vector2(w * gx / 12.0, h - 12.0), grid, 1.0)
		for gy: int in range(1, 9): draw_line(Vector2(0.0, h * gy / 9.0), Vector2(w, h * gy / 9.0), grid, 1.0)
		var tick := Color(BroadcastUI.FRONT_AMBER, 0.16)
		draw_line(Vector2(24.0, h * 0.5), Vector2(w * 0.5 - 280.0, h * 0.5), tick, 1.0)
		draw_line(Vector2(w * 0.5 + 280.0, h * 0.5), Vector2(w - 24.0, h * 0.5), tick, 1.0)

class _ReelTransport extends Control:
	var angle: float = 0.0
	func _draw() -> void:
		var win := Rect2(size.x * 0.5 - 150.0, 6.0, 300.0, size.y - 12.0)
		draw_rect(win, Color("#0a0f14"))
		draw_rect(win, Color(BroadcastUI.FRONT_AMBER, 0.42), false, 1.5)
		var left_c := Vector2(win.position.x + 76.0, win.get_center().y)
		var right_c := Vector2(win.end.x - 76.0, win.get_center().y)
		draw_line(left_c + Vector2(0, 21), right_c + Vector2(0, 14), Color("#2d2018"), 3.0)  # Tape bridge.
		for spool: Vector3 in [Vector3(left_c.x, left_c.y, 24.0), Vector3(right_c.x, right_c.y, 18.0)]:
			var c := Vector2(spool.x, spool.y)
			draw_circle(c, spool.z, Color("#3a281d"))
			draw_circle(c, 11.0, Color("#ded8c6"))
			for i: int in 6:
				var a := angle + i * TAU / 6.0
				draw_line(c + Vector2.from_angle(a) * 4.0, c + Vector2.from_angle(a) * 10.0, Color("#11161c"), 2.0)
			draw_circle(c, 3.5, Color("#11161c"))
		draw_string(BroadcastUI.FONT, Vector2(win.position.x, win.get_center().y + 6.0), "T-120", HORIZONTAL_ALIGNMENT_CENTER, win.size.x, 18, Color(BroadcastUI.FRONT_MUTED, 0.72))
