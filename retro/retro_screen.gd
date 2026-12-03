extends CanvasLayer
## RetroScreen (design doc "Art and audio direction"). Local to each client,
## never networked.
## - Desktop post on the 3D view (retro_screen.gdshader): a camcorder signal
##   model at 240 lines: band-limited, delayed chroma, luma peaking halo,
##   in-signal bloom, tape noise and dropouts, head switching, ordered dither
##   into 15-bit colour, beam scanlines, halation and vignette.
## - Interface pass (retro_interface.gdshader, layer 5): a zero-copy overlay of
##   faint scanlines and vignette over interface layers below it. Title screen
##   uses it alone (interface_only).
## - PS1 materials: every opaque StandardMaterial3D in the scene, including
##   ones spawned later, is swapped for ps1.gdshader (vertex snapping).
## - VHS overlay: blinking REC, and a timestamp counting from OCT 31 1987 11:47 PM.
## - Signal events: tape noise grows with storm_intensity; lightning blows the
##   exposure out (AGC dip after) with a tracking glitch and, up close, a
##   vertical hold slip; heavy damage tears lines; downed keeps a glitch.
##   Reduced flash scales all of it down.
## - Subtle per-storm grade (lift/gain/saturation) on top of the environment.
## F8 toggles the whole effect.

const PS1 := preload("res://retro/ps1.gdshader")
const SurfaceWeather := preload("res://retro/surface_weather.gd")
const WeatherFX := preload("res://weather/weather_fx.gd")
const WEB_VHS := preload("res://retro/retro_web.gdshader")
const INTERFACE := preload("res://retro/retro_interface.gdshader")
const MONTH := "OCT"
const START_SECONDS := 23 * 3600 + 47 * 60  # 11:47 PM

## Grades per storm mood: [lift, gain, saturation]. Kept signal-level subtle.
const GRADE_CALM := [Vector3(0.008, 0.0, 0.022), Vector3(1.02, 0.995, 0.96), 1.04]
const GRADE_STORM := [Vector3(0.0, 0.016, 0.016), Vector3(0.97, 1.02, 1.0), 0.94]
const GRADE_ACID := [Vector3(0.006, 0.028, 0.0), Vector3(0.97, 1.05, 0.92), 0.97]

@export var enabled := true
@export var interface_only := false
var _interface_layer: CanvasLayer
var _interface_mat: ShaderMaterial
## Faint scanlines + grain laid over the HUD and menus too, so interface text
## reads as part of the tape instead of clean vector type. Darken-only, no
## screen read, so it is cheap on web as well.
var _ui_grain_layer: CanvasLayer
var _web := WebMaterials.emulate_web_look()
@export var vertex_snap := 120.0
@export var lightning_glitch := 1.0
@export var downed_glitch := 0.45
## Desktop: 3D internal height while the effect is on. The post resolves to
## 240 lines, so 720 still gives every virtual pixel a 3x3 supersample and
## frees a large share of 3D shading cost at 1440p. 0 keeps native.
@export var desktop_internal_lines := 720.0

var _glitch := 0.0
var _flash := 0.0
var _agc := 0.0
var _agc_delay := -1.0
var _agc_peak := 0.0
var _roll_t := -1.0
var _roll_amp := 0.0
var _tear := 0.0
var _storm := 0.0
var _acid := 0.0
var _lift := Vector3.ZERO
var _gain := Vector3.ONE
var _sat := 1.0
var _hurt_player: Node
var _clock := 0.0
var _converted := {}  # original material -> ShaderMaterial
var _ps1_materials: Array[ShaderMaterial] = []
var _world_shader: Shader
var _surface_wear: Texture2D

@onready var screen: ColorRect = $Screen
@onready var rec: Label = %Rec
@onready var stamp: Label = %Stamp


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		hide()
		set_process(false)
		set_process_unhandled_input(false)
		return
	enabled = Settings.retro_enabled
	Settings.video_changed.connect(_on_video_changed)
	var recording_layer := CanvasLayer.new()
	recording_layer.layer = 4
	add_child(recording_layer)
	$VHS.reparent(recording_layer, false)
	rec.add_theme_font_override("font", BroadcastUI.FONT)
	stamp.add_theme_font_override("font", BroadcastUI.FONT)
	WeatherManager.lightning_struck.connect(_on_lightning_struck)
	WeatherManager.ambient_lightning_struck.connect(_on_ambient_lightning_struck)
	_snap_grade()
	# Web uses a zero-screen-copy VHS overlay + lowered 3D render scale for
	# crisp retro pixels and high WebGL2 framerates.
	if _web:
		layer = 5
		var mat := ShaderMaterial.new()
		mat.shader = WEB_VHS
		mat.set_shader_parameter("interface_only", 1.0 if interface_only else 0.0)
		screen.material = mat
		_add_ui_grain()
		_apply_enabled()
		return
	# Interface pass: no screen copy, just a faint scanline/vignette overlay.
	_interface_mat = ShaderMaterial.new()
	_interface_mat.shader = INTERFACE
	if interface_only:
		layer = 5
		_interface_mat.set_shader_parameter("scanline_strength", 0.11)
		_interface_mat.set_shader_parameter("vignette_strength", 0.16)
		_interface_mat.set_shader_parameter("grain", 0.03)
		_interface_mat.set_shader_parameter("hum", 0.0 if Settings.reduced_flash else 0.025)
		screen.material = _interface_mat
	else:
		screen.material = screen.material.duplicate()
		_interface_layer = CanvasLayer.new()
		_interface_layer.layer = 5
		add_child(_interface_layer)
		var overlay := ColorRect.new()
		overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.material = _interface_mat
		_interface_layer.add_child(overlay)

	_add_ui_grain()
	get_tree().node_added.connect(_on_node_added)
	_convert_tree.call_deferred(get_tree().root)
	get_viewport().size_changed.connect(_apply_enabled)
	_apply_enabled()


func _add_ui_grain() -> void:
	_ui_grain_layer = CanvasLayer.new()
	_ui_grain_layer.name = "UIGrain"
	_ui_grain_layer.layer = 90
	add_child(_ui_grain_layer)
	var mat := ShaderMaterial.new()
	mat.shader = INTERFACE
	mat.set_shader_parameter("scanline_strength", 0.16)
	mat.set_shader_parameter("vignette_strength", 0.0)
	mat.set_shader_parameter("grain", 0.04)
	mat.set_shader_parameter("hum", 0.0)
	var overlay := ColorRect.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.material = mat
	_ui_grain_layer.add_child(overlay)


func _exit_tree() -> void:
	if not interface_only and get_viewport():
		get_viewport().scaling_3d_scale = 1.0
		if get_viewport().size_changed.is_connected(_apply_enabled):
			get_viewport().size_changed.disconnect(_apply_enabled)
	if Settings.video_changed.is_connected(_on_video_changed):
		Settings.video_changed.disconnect(_on_video_changed)
	if WeatherManager.lightning_struck.is_connected(_on_lightning_struck):
		WeatherManager.lightning_struck.disconnect(_on_lightning_struck)
	if WeatherManager.ambient_lightning_struck.is_connected(_on_ambient_lightning_struck):
		WeatherManager.ambient_lightning_struck.disconnect(_on_ambient_lightning_struck)
	_track_player(null)
	if get_tree() and get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)


func _on_lightning_struck(at: Vector3, _seed: int) -> void:
	var fs := Settings.flash_scale()
	# Closer strikes hit the tape harder.
	var k := 1.0
	var camera := get_viewport().get_camera_3d() if get_viewport() else null
	if camera:
		k = clampf(1.25 - camera.global_position.distance_to(at) / 70.0, 0.45, 1.0)
	_glitch = maxf(_glitch, lightning_glitch * k * fs)
	_flash = maxf(_flash, 0.6 * k * fs)
	_queue_agc(0.75 * k * fs)
	if k > 0.7 and not Settings.reduced_flash and _roll_t < 0.0:
		_roll_t = 0.0
		_roll_amp = 0.11 * k


func _on_ambient_lightning_struck(_at: Vector3, _seed: int) -> void:
	var fs := Settings.flash_scale()
	_glitch = maxf(_glitch, 0.14 * fs)
	_flash = maxf(_flash, 0.22 * fs)
	_queue_agc(0.3 * fs)


func _queue_agc(peak: float) -> void:
	_agc_peak = maxf(_agc_peak, peak)
	if _agc_delay < 0.0:
		_agc_delay = 0.16


func _on_player_damaged(amount: float) -> void:
	if not is_instance_valid(_hurt_player):
		return
	var frac := amount / maxf(float(_hurt_player.get("max_health")), 1.0)
	if frac < 0.12:
		return
	var fs := Settings.flash_scale()
	_tear = maxf(_tear, clampf(frac * 2.5, 0.35, 1.0) * fs)
	_glitch = maxf(_glitch, clampf(frac * 1.2, 0.15, 0.5) * fs)


## Hook the local player's damage signal (players respawn / late-spawn).
func _track_player(player: Node) -> void:
	if player == _hurt_player:
		return
	if is_instance_valid(_hurt_player) and _hurt_player.is_connected("damaged", _on_player_damaged):
		_hurt_player.disconnect("damaged", _on_player_damaged)
	_hurt_player = player
	if player and player.has_signal("damaged"):
		player.connect("damaged", _on_player_damaged)


func _on_video_changed() -> void:
	enabled = Settings.retro_enabled
	_apply_enabled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and not event.shift_pressed and event.keycode == KEY_F8:
		enabled = not enabled
		_apply_enabled()


func _process(delta: float) -> void:
	_clock += delta
	_prune_left -= delta
	if _prune_left <= 0.0:
		_prune_left = 5.0
		_prune_cache()
	var target := 0.0
	var player := get_tree().get_first_node_in_group("local_player")
	if not interface_only:
		_track_player(player)
	if player and player.get("state") == "downed":
		target = downed_glitch * Settings.flash_scale()
	_glitch = maxf(move_toward(_glitch, 0.0, delta * 1.6), target)
	_flash *= exp(-delta * 7.0)
	_tear = move_toward(_tear, 0.0, delta * 3.5)
	if _agc_delay >= 0.0:
		_agc_delay -= delta
		if _agc_delay < 0.0:
			_agc = maxf(_agc, _agc_peak)
			_agc_peak = 0.0
	_agc = move_toward(_agc, 0.0, delta * 0.9)
	var roll := 0.0
	if _roll_t >= 0.0:
		_roll_t += delta
		# Slip down, catch, snap back to lock.
		var p := _roll_t / 0.42
		if p >= 1.0:
			_roll_t = -1.0
		else:
			roll = _roll_amp * sin(PI * pow(p, 0.6)) * (1.0 - p * 0.3)
	_update_grade(delta)

	if _web:
		var web := screen.material as ShaderMaterial
		if web:
			web.set_shader_parameter("glitch", _glitch)
			web.set_shader_parameter("storm", _storm)
			web.set_shader_parameter("flash", _flash)
	elif not interface_only and screen.material is ShaderMaterial:
		var m := screen.material as ShaderMaterial
		m.set_shader_parameter("glitch", _glitch)
		m.set_shader_parameter("storm", _storm)
		m.set_shader_parameter("flash", _flash)
		m.set_shader_parameter("agc", _agc)
		m.set_shader_parameter("roll", roll)
		m.set_shader_parameter("tear", _tear)
		m.set_shader_parameter("noise_scale", 0.5 if Settings.reduced_flash else 1.0)
		m.set_shader_parameter("grade_lift", _lift)
		m.set_shader_parameter("grade_gain", _gain)
		m.set_shader_parameter("grade_saturation", _sat)

	var recording := Settings.reduced_flash or fmod(_clock, 1.0) < 0.6
	if _web:
		rec.text = ("* REC" if recording else "   REC") + "  >"
	else:
		rec.text = ("● REC" if recording else "   REC") + "  ▶"
	var s := START_SECONDS + int(_clock)
	var day := 31 + s / 86400
	s %= 86400
	var hour := s / 3600
	var ampm := "PM" if hour >= 12 else "AM"
	var h12 := hour % 12
	if h12 == 0:
		h12 = 12
	var month := MONTH if day <= 31 else "NOV"
	if day > 31:
		day -= 31
	stamp.visible = enabled and (interface_only or get_tree().paused)
	rec.add_theme_font_size_override("font_size", 20)
	stamp.add_theme_font_size_override("font_size", 16)
	stamp.text = "%s %02d 1987\n%2d:%02d:%02d %s" % [month, day, h12, (s / 60) % 60, s % 60, ampm]


var _prune_left := 5.0


func _grade_target() -> Array:
	var storm_mix := smoothstep(0.1, 0.75, _storm)
	var lift: Vector3 = GRADE_CALM[0].lerp(GRADE_STORM[0], storm_mix).lerp(GRADE_ACID[0], _acid)
	var gain: Vector3 = GRADE_CALM[1].lerp(GRADE_STORM[1], storm_mix).lerp(GRADE_ACID[1], _acid)
	var sat := lerpf(lerpf(GRADE_CALM[2], GRADE_STORM[2], storm_mix), GRADE_ACID[2], _acid)
	return [lift, gain, sat]


func _snap_grade() -> void:
	_storm = WeatherManager.storm_intensity
	_acid = 1.0 if WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM else 0.0
	var g := _grade_target()
	_lift = g[0]
	_gain = g[1]
	_sat = g[2]


func _update_grade(delta: float) -> void:
	_storm = move_toward(_storm, WeatherManager.storm_intensity, delta * 0.5)
	var acid_goal := 1.0 if WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM else 0.0
	_acid = move_toward(_acid, acid_goal, delta * 0.25)
	var g := _grade_target()
	var k := 1.0 - exp(-delta * 1.5)
	_lift = _lift.lerp(g[0], k)
	_gain = _gain.lerp(g[1], k)
	_sat = lerpf(_sat, g[2], k)


## Drop converted materials nothing renders with any more (freed enemies,
## debris), so the cache doesn't grow for the whole run.
func _prune_cache() -> void:
	for original in _converted.keys():
		var converted: ShaderMaterial = _converted[original]
		# References: the dict value, the array entry and this local variable.
		if converted.get_reference_count() <= 3:
			_converted.erase(original)
			_ps1_materials.erase(converted)


func _apply_enabled() -> void:
	screen.visible = enabled
	if _web and not interface_only and get_viewport():
		get_viewport().scaling_3d_scale = 0.50 if enabled else 0.65
	elif not interface_only and get_viewport():
		var scale := 1.0
		var height := float(get_viewport().get_visible_rect().size.y)
		if get_viewport() is Window:
			height = float((get_viewport() as Window).size.y)
		if enabled and desktop_internal_lines > 0.0 and height > 0.0:
			scale = clampf(desktop_internal_lines / height, 0.5, 1.0)
		get_viewport().scaling_3d_scale = scale
	if _interface_layer:
		_interface_layer.visible = enabled
	if _ui_grain_layer:
		_ui_grain_layer.visible = enabled
	rec.visible = enabled
	stamp.visible = enabled
	for m in _ps1_materials:
		m.set_shader_parameter("snap", vertex_snap if enabled else 0.0)


func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D or node is CSGShape3D:
		_convert_id.call_deferred(node.get_instance_id())


func _convert_id(id: int) -> void:
	var node := instance_from_id(id) as Node
	if is_instance_valid(node):
		_convert_node(node)


func _convert_tree(node: Node) -> void:
	add_child(SurfaceWeather.new())
	_world_shader = load("res://retro/ps1_world.gdshader")
	_surface_wear = load("res://assets/textures/surface_wear.png")
	for n in node.find_children("*", "GeometryInstance3D", true, false):
		_convert_node(n)


func _convert_node(node: Node) -> void:
	if not is_instance_valid(node):
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.material_override:
			var o := _convert(mi.material_override)
			if o:
				mi.material_override = o
			return
		if mi.mesh == null:
			return
		for i in mi.mesh.get_surface_count():
			var c := _convert(mi.get_active_material(i))
			if c:
				mi.set_surface_override_material(i, c)
	elif node is CSGPrimitive3D:
		var csg := node as CSGPrimitive3D
		var c := _convert(csg.material)
		if c:
			csg.material = c


func _convert(material: Material) -> ShaderMaterial:
	if material == null or not (material is StandardMaterial3D):
		return null
	if _converted.has(material):
		return _converted[material]
	var m := material as StandardMaterial3D
	# Leave anything special alone: glass, puddles, glows, unshaded effects.
	if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED \
			or WebMaterials.glows(m) or m.grow or m.no_depth_test:
		return null
	var profile := SurfaceWeather.profile(m)
	if profile == 0.0 and WeatherFX.is_wet_surface(m):
		profile = 0.62
	var s := ShaderMaterial.new()
	s.shader = _world_shader if profile > 0.0 else PS1
	s.set_shader_parameter("albedo", m.albedo_color)
	if m.albedo_texture:
		s.set_shader_parameter("albedo_texture", m.albedo_texture)
		s.set_shader_parameter("use_texture", true)
	s.set_shader_parameter("triplanar", m.uv1_triplanar)
	s.set_shader_parameter("use_vertex_color", m.vertex_color_use_as_albedo)
	s.set_shader_parameter("uv_scale", m.uv1_scale)
	s.set_shader_parameter("uv_offset", m.uv1_offset)
	s.set_shader_parameter("snap", vertex_snap if enabled else 0.0)
	if m.has_meta(WeatherFX.WIND_FOLIAGE):
		s.set_meta(WeatherFX.WIND_FOLIAGE, true)
		s.set_shader_parameter("foliage", float(m.get_meta(WeatherFX.WIND_FOLIAGE)))
	if profile > 0.0:
		s.set_shader_parameter("surface_profile", profile)
		s.set_shader_parameter("surface_wear", _surface_wear)
		s.set_shader_parameter("dry_roughness", m.roughness)
	_converted[material] = s
	_ps1_materials.append(s)
	return s
