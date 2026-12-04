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
var _psa: _PsaCard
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
	# Civil Defense public-safety card (pictograms, no sentences).
	_psa = _PsaCard.new()
	_psa.custom_minimum_size = Vector2(490, 134)
	box.add_child(_psa)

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


## Capture/testing: show PSA card `index` (wraps).
func preview_psa(index: int) -> void:
	if _psa:
		_psa.show_card(index)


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
	if _psa:
		_psa.show_card(_psa.card + 1)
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


## 1987 Civil Defense PSA strip: a flat pictogram tile in CD yellow and black,
## a verdict stamp (X, check, refill), and one or two stencil words. Cycles
## through CARDS on its own clock while the loading card is up; the loader's
## own loading logic never waits on it.
class _PsaCard extends Control:
	const SECONDS := 3.4
	const INK := Color("#15120d")
	const CD_YELLOW := Color("#e3b23c")
	const ACID := Color("#7fc23a")
	const WATER := Color("#3fa7c9")
	const NO := Color("#d63a2f")
	const YES := Color("#3f9e47")
	## Pictogram id and its stencil words, in rotation order.
	const CARDS := [
		["rain_x", "ACID RAIN"],
		["shelter_ok", "SEEK COVER"],
		["puddle_x", "STAY DRY"],
		["decon_refill", "DECON"],
		["revive", "BUDDY UP"],
	]

	var card := -1
	var _left := SECONDS

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		show_card(randi() % CARDS.size())

	func show_card(index: int) -> void:
		card = posmod(index, CARDS.size())
		_left = SECONDS
		queue_redraw()

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_left -= delta
		if _left <= 0.0:
			show_card(card + 1)

	func _draw() -> void:
		var tile := Rect2(Vector2(14.0, 4.0), Vector2(170.0, size.y - 8.0))
		# Tile: CD-yellow enamel plate with a heavy black rim.
		draw_rect(tile.grow(3.0), INK)
		draw_rect(tile, CD_YELLOW)
		draw_rect(tile.grow(-5.0), Color(INK, 0.9), false, 2.0)
		var spec: Array = CARDS[card]
		_pictogram(str(spec[0]), tile.grow(-8.0))
		# Right: CD triangle emblem, stencil words, rotation pips.
		var right := tile.end.x + 22.0
		var width := size.x - right - 10.0
		_cd_emblem(Vector2(right + 15.0, 24.0), 14.0)
		draw_string(BroadcastUI.FONT, Vector2(right + 36.0, 31.0), "PSA %02d" % (card + 1),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(BroadcastUI.FRONT_MUTED, 0.9))
		_stencil(str(spec[1]), Vector2(right, 84.0), width, 44)
		for i in CARDS.size():
			var dot := Rect2(Vector2(right + i * 16.0, size.y - 20.0), Vector2(9.0, 9.0))
			draw_rect(dot, BroadcastUI.FRONT_AMBER if i == card else Color(BroadcastUI.FRONT_AMBER, 0.22))

	## Stencil lettering: each glyph gets a bridge cut through its middle.
	func _stencil(text: String, at: Vector2, width: float, font_size: int) -> void:
		var font := BroadcastUI.FONT
		var full := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var scale := minf(1.0, width / maxf(full, 1.0))
		var px := int(font_size * scale)
		var x := at.x
		for ch in text:
			var w := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			draw_string(font, Vector2(x, at.y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, px, BroadcastUI.FRONT_AMBER_BRIGHT)
			if ch != " ":
				draw_rect(Rect2(Vector2(x + w * 0.5 - 1.0, at.y - px * 0.62), Vector2(2.0, px * 0.5)), BroadcastUI.FRONT_GLASS_DEEP)
			x += w

	func _cd_emblem(c: Vector2, r: float) -> void:
		draw_circle(c, r, Color("#1d3f8f"))
		draw_arc(c, r, 0.0, TAU, 24, BroadcastUI.FRONT_PAPER, 1.5)
		var tri := PackedVector2Array([c + Vector2(0, -r * 0.82), c + Vector2(r * 0.72, r * 0.42), c + Vector2(-r * 0.72, r * 0.42)])
		draw_colored_polygon(tri, BroadcastUI.FRONT_PAPER)
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.45), c + Vector2(r * 0.4, r * 0.24), c + Vector2(-r * 0.4, r * 0.24)]), NO)

	# ------------------------------------------------------------------ pictograms
	func _pictogram(kind: String, r: Rect2) -> void:
		var floor_y := r.end.y - 10.0
		var mid := r.get_center().x
		match kind:
			"rain_x":
				_rain(r, Rect2(r.position, Vector2(r.size.x, floor_y - r.position.y)))
				_person(Vector2(mid, floor_y), 1.0)
				_cross(r)
			"shelter_ok":
				_rain(r, Rect2(r.position, Vector2(22.0, floor_y - r.position.y)))
				_rain(r, Rect2(Vector2(r.end.x - 22.0, r.position.y), Vector2(22.0, floor_y - r.position.y)))
				var roof := PackedVector2Array([Vector2(r.position.x + 18.0, r.position.y + 44.0),
					Vector2(mid, r.position.y + 22.0), Vector2(r.end.x - 18.0, r.position.y + 44.0),
					Vector2(r.end.x - 18.0, r.position.y + 50.0), Vector2(r.position.x + 18.0, r.position.y + 50.0)])
				draw_colored_polygon(roof, INK)
				draw_rect(Rect2(Vector2(r.position.x + 24.0, r.position.y + 50.0), Vector2(5.0, floor_y - r.position.y - 50.0)), INK)
				draw_rect(Rect2(Vector2(r.end.x - 29.0, r.position.y + 50.0), Vector2(5.0, floor_y - r.position.y - 50.0)), INK)
				_shelter_sign(Vector2(mid, r.position.y + 12.0), 10.0)
				_person(Vector2(mid - 8.0, floor_y), 0.82)
				_check(Vector2(r.end.x - 22.0, floor_y - 22.0))
			"puddle_x":
				_rain(r, Rect2(r.position, Vector2(r.size.x, 34.0)))
				var pc := Vector2(mid, floor_y - 6.0)
				_ellipse(pc, Vector2(52.0, 10.0), ACID)
				_ellipse(pc, Vector2(52.0, 10.0), INK, false)
				_ellipse(pc, Vector2(30.0, 5.0), Color(INK, 0.5), false)
				# Boot coming down into the water.
				var boot := PackedVector2Array([Vector2(mid - 14.0, r.position.y + 18.0), Vector2(mid + 6.0, r.position.y + 18.0),
					Vector2(mid + 6.0, pc.y - 22.0), Vector2(mid + 30.0, pc.y - 15.0), Vector2(mid + 30.0, pc.y - 3.0),
					Vector2(mid - 14.0, pc.y - 3.0)])
				draw_colored_polygon(boot, INK)
				draw_rect(Rect2(Vector2(mid - 14.0, r.position.y + 30.0), Vector2(20.0, 5.0)), CD_YELLOW)
				for side in [-1.0, 1.0]:
					for k in 2:
						var drop := pc + Vector2(side * (34.0 + k * 10.0), -16.0 - k * 9.0)
						draw_circle(drop, 4.0, INK)
						draw_circle(drop, 2.5, ACID)
				_cross(r)
			"decon_refill":
				var pipe_x := mid - 6.0
				draw_rect(Rect2(Vector2(r.position.x + 10.0, r.position.y + 6.0), Vector2(pipe_x - r.position.x - 4.0, 5.0)), INK)
				draw_rect(Rect2(Vector2(r.position.x + 10.0, r.position.y + 6.0), Vector2(5.0, floor_y - r.position.y - 6.0)), INK)
				draw_colored_polygon(PackedVector2Array([Vector2(pipe_x - 16.0, r.position.y + 20.0), Vector2(pipe_x + 4.0, r.position.y + 8.0),
					Vector2(pipe_x + 24.0, r.position.y + 20.0)]), INK)
				for i in 5:
					var dx := pipe_x - 12.0 + i * 8.0
					for j in 3:
						var dy := r.position.y + 26.0 + j * 10.0 + (i % 2) * 4.0
						draw_line(Vector2(dx, dy), Vector2(dx, dy + 5.0), WATER, 3.0)
				_person(Vector2(pipe_x + 4.0, floor_y), 0.78)
				_refill(Vector2(r.end.x - 26.0, r.position.y + 60.0), 17.0)
			"revive":
				# Downed teammate on the ground, a buddy kneeling over them.
				draw_circle(Vector2(r.position.x + 22.0, floor_y - 7.0), 7.0, INK)
				draw_line(Vector2(r.position.x + 30.0, floor_y - 6.0), Vector2(r.position.x + 70.0, floor_y - 5.0), INK, 9.0)
				draw_line(Vector2(r.position.x + 70.0, floor_y - 5.0), Vector2(r.position.x + 96.0, floor_y - 2.0), INK, 6.0)
				var knee := Vector2(r.position.x + 104.0, floor_y)
				draw_circle(knee + Vector2(6.0, -56.0), 8.0, INK)
				draw_line(knee + Vector2(6.0, -46.0), knee + Vector2(14.0, -20.0), INK, 9.0)
				draw_line(knee + Vector2(14.0, -20.0), knee + Vector2(0.0, -14.0), INK, 6.0)
				draw_line(knee + Vector2(0.0, -14.0), knee + Vector2(0.0, 0.0), INK, 6.0)
				draw_line(knee + Vector2(14.0, -20.0), knee + Vector2(28.0, -2.0), INK, 6.0)
				draw_line(knee + Vector2(6.0, -40.0), knee + Vector2(-24.0, -20.0), INK, 5.0)
				var plus := Vector2(r.position.x + 52.0, r.position.y + 26.0)
				draw_circle(plus, 15.0, INK)
				draw_rect(Rect2(plus - Vector2(3.0, 10.0), Vector2(6.0, 20.0)), BroadcastUI.FRONT_PAPER)
				draw_rect(Rect2(plus - Vector2(10.0, 3.0), Vector2(20.0, 6.0)), BroadcastUI.FRONT_PAPER)

	## Stylized hazmat figure standing with feet at `feet`.
	func _person(feet: Vector2, s: float) -> void:
		var hip := feet + Vector2(0.0, -30.0 * s)
		var neck := feet + Vector2(0.0, -62.0 * s)
		draw_circle(neck + Vector2(0.0, -10.0 * s), 9.0 * s, INK)
		draw_rect(Rect2(neck + Vector2(-2.0, -16.0) * s, Vector2(10.0, 7.0) * s), Color(CD_YELLOW, 0.9))
		draw_line(neck, hip, INK, 14.0 * s)
		draw_line(hip + Vector2(-4.0, 0.0) * s, feet + Vector2(-10.0, 0.0) * s, INK, 7.0 * s)
		draw_line(hip + Vector2(4.0, 0.0) * s, feet + Vector2(10.0, 0.0) * s, INK, 7.0 * s)
		draw_line(neck + Vector2(-6.0, 4.0) * s, hip + Vector2(-16.0, -2.0) * s, INK, 6.0 * s)
		draw_line(neck + Vector2(6.0, 4.0) * s, hip + Vector2(16.0, -2.0) * s, INK, 6.0 * s)

	func _rain(clip: Rect2, area: Rect2) -> void:
		var step := 13.0
		var y := area.position.y + 2.0
		var row := 0
		while y < area.end.y - 8.0:
			var x := area.position.x + 4.0 + (row % 2) * step * 0.5
			while x < area.end.x - 2.0:
				var a := Vector2(x, y)
				var b := a + Vector2(-4.0, 9.0)
				if clip.has_point(b):
					draw_line(a, b, ACID, 2.5)
				x += step
			y += 15.0
			row += 1

	func _cross(r: Rect2) -> void:
		var inset := r.grow(-10.0)
		draw_line(inset.position, inset.end, NO, 11.0)
		draw_line(Vector2(inset.end.x, inset.position.y), Vector2(inset.position.x, inset.end.y), NO, 11.0)

	func _check(c: Vector2) -> void:
		draw_circle(c, 16.0, YES)
		draw_polyline(PackedVector2Array([c + Vector2(-8.0, 0.0), c + Vector2(-2.0, 7.0), c + Vector2(9.0, -7.0)]), BroadcastUI.FRONT_PAPER, 4.5)

	## Circular refill arrow around a suit-gauge bar that is filling up.
	func _refill(c: Vector2, rad: float) -> void:
		draw_arc(c, rad, -PI * 0.35, PI * 1.45, 28, YES, 5.0)
		var tip := c + Vector2.from_angle(-PI * 0.35) * rad
		draw_colored_polygon(PackedVector2Array([tip + Vector2(-9.0, -5.0), tip + Vector2(6.0, -6.0), tip + Vector2(1.0, 8.0)]), YES)
		var gauge := Rect2(c - Vector2(4.0, 10.0), Vector2(8.0, 20.0))
		draw_rect(gauge, INK, false, 2.0)
		draw_rect(Rect2(gauge.position + Vector2(2.0, 8.0), Vector2(4.0, 10.0)), YES)

	## Fallout-shelter style sign: black disc with three yellow wedges.
	func _shelter_sign(c: Vector2, rad: float) -> void:
		draw_circle(c, rad + 2.0, INK)
		for i in 3:
			var a := PI * 0.5 + i * TAU / 3.0
			var p1 := c + Vector2.from_angle(a - 0.42) * rad * 0.95
			var p2 := c + Vector2.from_angle(a + 0.42) * rad * 0.95
			draw_colored_polygon(PackedVector2Array([c + Vector2.from_angle(a) * rad * 0.18, p1, p2]), CD_YELLOW)

	func _ellipse(c: Vector2, radii: Vector2, color: Color, filled := true) -> void:
		var pts := PackedVector2Array()
		for i in 25:
			var a := TAU * float(i) / 24.0
			pts.append(c + Vector2(cos(a) * radii.x, sin(a) * radii.y))
		if filled:
			draw_colored_polygon(pts, color)
		else:
			draw_polyline(pts, color, 2.0)
