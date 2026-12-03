extends CanvasLayer
## Autoload "SceneLoader": a VHS "loading tape" screen for heavy scene changes
## (entering a run builds the whole map). Call SceneLoader.goto(path).
##
## The card is shown first and drawn for a couple of frames, then the scene is
## loaded through ResourceLoader's threaded API only (never a plain load() of
## the same path at the same time, which deadlocked). Desktop loads in the
## background with a live progress bar; the single-threaded web build blocks
## during the load, but behind this card instead of a frozen frame.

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

var _target := ""
var _loading_path := ""
var _map_id := ""
var _map_scene: PackedScene
var _online_run := false
var _announcement := ""
var _entering := false
## Desktop background prefetch (title/lobby): path -> true while in flight.
var _prefetching := {}
var _prefetched := {}
var _waited := 0
var _bar := ProgressBar.new()
var _caption := Label.new()
var _district := Label.new()
var _counter := Label.new()
var _reels: _ReelTransport
var _clock := 0.0
var _wipe := ColorRect.new()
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
	var tag := Label.new()
	tag.text = "VHS TRANSPORT  //  CH 03"
	BroadcastUI.text(tag, 17, BroadcastUI.FRONT_CYAN, 1)
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tag)
	var mode_lbl := Label.new()
	mode_lbl.text = "EBS-87"
	BroadcastUI.text(mode_lbl, 17, BroadcastUI.FRONT_AMBER, 1)
	head.add_child(mode_lbl)

	_reels = _ReelTransport.new()
	_reels.custom_minimum_size = Vector2(490, 74)
	box.add_child(_reels)

	_caption.text = "LOADING TAPE"
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	BroadcastUI.text(_caption, 42, BroadcastUI.FRONT_PAPER, 2)
	box.add_child(_caption)
	_district.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	BroadcastUI.text(_district, 24, BroadcastUI.FRONT_AMBER_BRIGHT, 1)
	box.add_child(_district)
	_bar.custom_minimum_size = Vector2(490, 12)
	_bar.show_percentage = false
	_bar.max_value = 1.0
	BroadcastUI.bar(_bar, BroadcastUI.FRONT_AMBER)
	box.add_child(_bar)
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	BroadcastUI.text(_counter, 20, BroadcastUI.FRONT_CYAN, 1)
	box.add_child(_counter)

	# Broadcast OSD corner stamps matching Title
	for spec: Array in [[">" if OS.has_feature("web") else "▶", Vector2(36, 22), 18], ["PLAY  //  TAPE FEED", Vector2(58, 20), 20]]:
		var corner := Label.new()
		corner.text = str(spec[0])
		BroadcastUI.text(corner, int(spec[2]), BroadcastUI.FRONT_PAPER, 2)
		corner.position = spec[1]
		back.add_child(corner)
	var stamp_right := Label.new()
	stamp_right.text = "OCT 31 1987"
	BroadcastUI.text(stamp_right, 19, BroadcastUI.FRONT_AMBER, 2)
	stamp_right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	stamp_right.offset_left = -160
	stamp_right.offset_right = -36
	stamp_right.offset_top = 20
	stamp_right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	back.add_child(stamp_right)

	var tracking := CanvasLayer.new()
	tracking.layer = 121
	add_child(tracking)
	_wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shader := Shader.new()
	shader.code = TRACKING_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	_wipe.material = material
	_wipe.hide()
	tracking.add_child(_wipe)
	visible = false
	set_process(false)
	set_process_input(false)


## Presentation helper for capture/testing.
func preview_loading_card(caption: String, district: String, progress: float, detail: String) -> void:
	_caption.text = caption
	_district.text = district
	_district.visible = not district.is_empty()
	_bar.value = clampf(progress, 0.0, 1.0)
	_counter.text = detail
	if _reels:
		_reels.angle = progress * 6.0
		_reels.queue_redraw()


## Light menus switch on the normal scene-change frame while the wipe plays.
func cut_to(path: String) -> void:
	var error := get_tree().change_scene_to_file(path)
	if error == OK:
		tracking_wipe()
	else:
		push_error("SceneLoader: could not enter " + path)


func tracking_wipe() -> void:
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		return
	if _wipe_tween and _wipe_tween.is_valid():
		_wipe_tween.kill()
	var material := _wipe.material as ShaderMaterial
	material.set_shader_parameter("steady", Settings.reduced_flash)
	material.set_shader_parameter("progress", 0.0)
	_wipe.show()
	_wipe_tween = create_tween()
	_wipe_tween.tween_method(func(progress: float): material.set_shader_parameter("progress", progress), 0.0, 1.0, 0.21)
	_wipe_tween.tween_callback(_wipe.hide)
	if not Settings.reduced_flash:
		Sound.play("vhs_glitch", -29.0, 1.35)


## Start loading `path` in the background (desktop only: the web build has no
## worker threads, so a "background" load would freeze the menu). goto() on
## the same path then reuses this request, or switches at once if it's done.
## NOTE: not called anywhere. A threaded prefetch of main.tscn from the title
## deadlocked (the run never started), so entering a run always goes through
## goto() and the loading card. Kept for a future retry.
func prefetch(path: String) -> void:
	if OS.has_feature("web") or Net.dedicated or _prefetching.has(path) or _prefetched.has(path):
		return
	if ResourceLoader.load_threaded_request(path, "PackedScene", true) == OK:
		_prefetching[path] = true
		set_process(true)


## True while a background prefetch is loading (Preload holds off meanwhile).
func busy() -> bool:
	return not _prefetching.is_empty() or _target != "" or _entering


func _poll_prefetch() -> void:
	for path in _prefetching.keys():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_prefetched[path] = ResourceLoader.load_threaded_get(path)
			_prefetching.erase(path)
		elif status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_prefetching.erase(path)


## Show the loading card and switch to `path` once it has loaded.
func goto(path: String, map_id := "") -> void:
	if _target != "" or _entering:
		return
	Perf.mark("load start " + path.get_file())
	_target = path
	_loading_path = path
	_map_id = ""
	_map_scene = null
	_online_run = path == Maps.RUN_SCENE and Net.is_online()
	_announcement = ""
	if path == Maps.RUN_SCENE:
		_map_id = Net.run_map_id if _online_run else Maps.fallback(map_id if map_id != "" else Settings.solo_map_id)
		_loading_path = Maps.entry(_map_id).scene
		if _online_run and Net.lobby_votes_enabled:
			_announcement = "VOTED: " + Maps.display_name(_map_id)
	_waited = 0
	_clock = 0.0
	_bar.value = 0.0
	_caption.text = _announcement if _announcement != "" else "LOADING TAPE"
	_district.text = Maps.display_name(_map_id) if not _map_id.is_empty() and _announcement.is_empty() else ""
	_district.visible = not _district.text.is_empty()
	_counter.text = "00:00"
	visible = true
	tracking_wipe()
	set_process(true)
	set_process_input(true)


func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_poll_prefetch()
	if _target == "":
		if _prefetching.is_empty():
			set_process(false)
		return
	_clock += delta
	if _reels and not Settings.reduced_flash:
		_reels.angle = _clock * 5.2
		_reels.queue_redraw()
	if _announcement != "" and _clock < MAP_REVEAL_SECONDS:
		return
	_caption.text = "LOADING TAPE"
	if not _map_id.is_empty():
		_district.text = Maps.display_name(_map_id)
		_district.show()
	_counter.text = "%02d:%02d" % [int(_clock) / 60, int(_clock) % 60]
	if _prefetched.has(_loading_path):
		var scene: PackedScene = _prefetched[_loading_path]
		_prefetched.erase(_loading_path)
		_on_loaded(scene)
		return
	# Let the card reach the screen before any blocking work.
	if _waited < 2:
		_waited += 1
		if _waited == 2 and not _prefetching.has(_loading_path):
			if ResourceLoader.load_threaded_request(_loading_path, "PackedScene", false) != OK:
				_on_loaded(load(_loading_path) as PackedScene)
		return
	var progress := []
	var status := ResourceLoader.load_threaded_get_status(_loading_path, progress)
	if not progress.is_empty():
		var stage := float(progress[0])
		if not _map_id.is_empty():
			# Reserve 0.45..1.0 for post-load map batching and shader warm-up.
			stage = 0.34 + stage * 0.11 if _map_scene else stage * 0.34
		_bar.value = lerpf(_bar.value, stage, 0.4)
	match status:
		ResourceLoader.THREAD_LOAD_LOADED:
			_on_loaded(ResourceLoader.load_threaded_get(_loading_path) as PackedScene)
		ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			push_warning("SceneLoader: threaded load failed for %s; loading directly" % _loading_path)
			_on_loaded(load(_loading_path) as PackedScene)


func _on_loaded(scene: PackedScene) -> void:
	if scene == null or (_online_run and not Net.is_online()):
		_abort("COULD NOT LOAD " + _loading_path.get_file() if scene == null else "")
		return
	if _map_id != "" and _map_scene == null:
		_map_scene = scene
		_loading_path = _target
		_waited = 0
		return
	_finish(scene)


## Update the visible loading card during post-load stages (batching, warm-up).
func set_stage(caption: String, progress: float, detail := "") -> void:
	if not visible:
		return
	_caption.text = caption
	_bar.value = maxf(_bar.value, clampf(progress, 0.0, 1.0))
	if not detail.is_empty():
		_counter.text = detail


func _finish(scene: PackedScene) -> void:
	Perf.mark("load done, entering scene")
	_entering = true
	if _map_scene == null:
		_bar.value = 1.0
	else:
		_bar.value = maxf(_bar.value, 0.45)
	_target = ""
	var run: Node
	var error: Error
	if _map_scene:
		run = scene.instantiate()
		run.set("map_id", _map_id)
		run.set("map_scene", _map_scene)
		_map_scene = null
		error = get_tree().change_scene_to_node(run)
	else:
		error = get_tree().change_scene_to_packed(scene)
	if error != OK:
		if is_instance_valid(run):
			run.free()
		_abort("COULD NOT ENTER " + _loading_path.get_file())
		return
	# Keep the card up one more frame so the new scene's first draw (and the
	# run's TUNING IN warm-up) replaces it without a flash.
	await get_tree().process_frame
	await get_tree().process_frame
	while is_instance_valid(run) and bool(run.get("loading_map")):
		await get_tree().process_frame
	_entering = false
	visible = false
	set_process_input(false)


func _abort(message: String) -> void:
	_target = ""
	_map_scene = null
	_entering = false
	visible = false
	set_process_input(false)
	if not message.is_empty():
		push_error("SceneLoader: " + message)
		load_failed.emit(message)


class _TestCardBackdrop extends Control:
	func _draw() -> void:
		var w := size.x
		var h := size.y
		draw_rect(Rect2(Vector2.ZERO, size), Color("#070c11"))
		# Subtle dark SMPTE calibration strip across top & bottom borders
		var bars := [
			Color("#3c3e36"), Color("#4d3c1a"), Color("#193d44"),
			Color("#1f3a1f"), Color("#3e1e36"), Color("#471d22"), Color("#192844"),
		]
		var bw := w / float(bars.size())
		for i in bars.size():
			draw_rect(Rect2(i * bw, 0.0, bw + 1.0, 10.0), bars[i])
			draw_rect(Rect2(i * bw, h - 10.0, bw + 1.0, 10.0), bars[i].darkened(0.25))
		# Quiet CRT graticule lines
		var gcol := Color(0.36, 0.88, 0.90, 0.05)
		for gx in range(1, 12):
			draw_line(Vector2(w * float(gx) / 12.0, 12.0), Vector2(w * float(gx) / 12.0, h - 12.0), gcol, 1.0)
		for gy in range(1, 9):
			draw_line(Vector2(0.0, h * float(gy) / 9.0), Vector2(w, h * float(gy) / 9.0), gcol, 1.0)
		# Center crosshair framing the tape window
		var cx := w * 0.5
		var cy := h * 0.5
		var tcol := Color(BroadcastUI.FRONT_AMBER, 0.16)
		draw_line(Vector2(24.0, cy), Vector2(cx - 280.0, cy), tcol, 1.0)
		draw_line(Vector2(cx + 280.0, cy), Vector2(w - 24.0, cy), tcol, 1.0)


class _ReelTransport extends Control:
	var angle := 0.0

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var win := Rect2(w * 0.5 - 150.0, 6.0, 300.0, h - 12.0)
		draw_rect(win, Color("#0a0f14"))
		draw_rect(win, Color(BroadcastUI.FRONT_AMBER, 0.42), false, 1.5)
		var left_c := Vector2(win.position.x + 76.0, win.get_center().y)
		var right_c := Vector2(win.end.x - 76.0, win.get_center().y)
		# Magnetic tape bridge between spools
		draw_line(left_c + Vector2(0, 21), right_c + Vector2(0, 14), Color("#2d2018"), 3.0)
		_spool(left_c, 24.0)
		_spool(right_c, 18.0)
		draw_string(BroadcastUI.FONT, Vector2(win.position.x, win.get_center().y + 6.0), "T-120", HORIZONTAL_ALIGNMENT_CENTER, win.size.x, 18, Color(BroadcastUI.FRONT_MUTED, 0.72))

	func _spool(c: Vector2, pack: float) -> void:
		draw_circle(c, pack, Color("#3a281d"))
		draw_circle(c, 11.0, Color("#ded8c6"))
		for i in 6:
			var a := angle + i * TAU / 6.0
			draw_line(c + Vector2.from_angle(a) * 4.0, c + Vector2.from_angle(a) * 10.0, Color("#11161c"), 2.0)
		draw_circle(c, 3.5, Color("#11161c"))
