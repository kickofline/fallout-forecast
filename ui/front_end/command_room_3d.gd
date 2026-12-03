class_name CommandRoom3D
extends SubViewportContainer
## Lightweight 1987 Civil Defense Ready-Room 3D diorama for the Title screen.
## Three physical camera stations:
##   "desk"     - Broadcast console, storm window, and survivor standing by Locker 01
##   "suit"     - Close-up on Locker 01 and rotatable 3D Hazmat Survivor
##   "terminal" - Close-up on the CRT calibration console & oscilloscope rack
## Built from shared low-poly primitives + 1 live PlayerModel (~35 draws, 0 shadows,
## 2 lights) so desktop and Web Compatibility both load fast and stay silky.

const SurvivorModel := preload("res://player/player_model.gd")
const STREET_TEX := preload("res://assets/ui/title_street.png")

var _viewport: SubViewport
var _camera: Camera3D
var _model_pivot: Node3D
var _model: Node3D
var _beacon_mat: StandardMaterial3D
var _window_mat: StandardMaterial3D
var _key_light: OmniLight3D

var _station := "desk"
var _cam_pos := Vector3(-0.15, 1.48, 2.25)
var _cam_target := Vector3(0.05, 1.18, -1.75)
var _cam_fov := 38.0
var _goal_pos := Vector3(-0.15, 1.48, 2.25)
var _goal_target := Vector3(0.05, 1.18, -1.75)
var _goal_fov := 38.0
var _t := 0.0
var _flash := 0.0
var _next_flash := 4.5
var _turntable_angle := 2.72
var _suit_locked := false
var _mats := {}
var _box_mesh := BoxMesh.new()
var _cyl_mesh := CylinderMesh.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		set_process(false)
		return

	_cyl_mesh.top_radius = 0.5
	_cyl_mesh.bottom_radius = 0.5
	_cyl_mesh.height = 1.0
	_cyl_mesh.radial_segments = 12
	_cyl_mesh.rings = 0

	_viewport = SubViewport.new()
	_viewport.size = Vector2i(960, 720)
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED if WebMaterials.enabled() or OS.has_feature("web") else Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_viewport)

	_build_world()
	set_station("desk", true)


func set_station(name: String, instant := false) -> void:
	_station = name
	match name:
		"suit":
			_goal_pos = Vector3(0.36, 1.24, 1.88)
			_goal_target = Vector3(0.76, 0.96, -1.65)
			_goal_fov = 37.0
		"terminal":
			_goal_pos = Vector3(-1.38, 1.38, 0.35)
			_goal_target = Vector3(-1.68, 1.05, -2.25)
			_goal_fov = 34.0
		_:
			_goal_pos = Vector3(-0.12, 1.46, 2.25)
			_goal_target = Vector3(0.08, 1.18, -1.70)
			_goal_fov = 38.0
	if instant:
		_cam_pos = _goal_pos
		_cam_target = _goal_target
		_cam_fov = _goal_fov
		_apply_camera()


func set_suit_look(color_idx: int, skin_idx: int, locked := false) -> void:
	_suit_locked = locked
	if _model:
		var col := Cosmetics.color(color_idx)
		if locked:
			col = col.darkened(0.42)
		_model.set_look(col, skin_idx)
		_disable_shadows(_model)


func spin_suit(delta_rad: float) -> void:
	_turntable_angle += delta_rad


func set_active(active: bool) -> void:
	if _viewport:
		_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if active else SubViewport.UPDATE_DISABLED
	set_process(active)


func _process(delta: float) -> void:
	if _camera == null:
		return
	_t += delta
	var k := 1.0 - exp(-6.5 * delta)
	_cam_pos = _cam_pos.lerp(_goal_pos, k)
	_cam_target = _cam_target.lerp(_goal_target, k)
	_cam_fov = lerpf(_cam_fov, _goal_fov, k)
	_apply_camera()

	if _model_pivot:
		if _station == "suit":
			_turntable_angle += delta * (0.0 if Settings.reduced_flash else 0.55)
			_model_pivot.rotation.y = _turntable_angle
		else:
			_turntable_angle = lerp_angle(_turntable_angle, 2.74, 1.0 - exp(-4.0 * delta))
			_model_pivot.rotation.y = _turntable_angle

	# Distant storm lightning pulse on the bunker window
	_next_flash -= delta
	if _next_flash <= 0.0:
		_next_flash = randf_range(5.0, 10.5)
		if not Settings.reduced_flash:
			_flash = randf_range(0.45, 0.85)
	_flash = maxf(0.0, _flash - delta * 2.8)
	if _window_mat:
		var glow := 0.58 + _flash * 0.65
		_window_mat.albedo_color = Color(glow * 0.85, glow * 0.95, glow * 1.06)

	if _beacon_mat:
		var pulse := 0.85 if Settings.reduced_flash else 0.62 + 0.38 * sin(_t * 2.6)
		_beacon_mat.emission_energy_multiplier = 1.6 * pulse
	if _key_light:
		var target_pos := Vector3(1.15, 2.35, -0.75) if _station == "suit" else Vector3(-0.35, 2.30, -0.85)
		_key_light.position = _key_light.position.lerp(target_pos, k)


func _apply_camera() -> void:
	if _camera == null:
		return
	var sway := Vector3.ZERO
	if not Settings.reduced_flash:
		sway = Vector3(sin(_t * 0.45) * 0.025, cos(_t * 0.37) * 0.014, 0.0)
	_camera.fov = _cam_fov
	_camera.transform = Transform3D(Basis(), _cam_pos + sway).looking_at(_cam_target, Vector3.UP)


func _build_world() -> void:
	var root3d := Node3D.new()
	_viewport.add_child(root3d)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#070c11")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#466074")
	env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	root3d.add_child(we)

	# Light 1: Cool storm-night fill directional (no shadows for web speed)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-32, -28, 0)
	fill.light_color = Color("#88c8dc")
	fill.light_energy = 0.95
	fill.shadow_enabled = false
	root3d.add_child(fill)

	# Light 2: Warm amber overhead worklamp
	_key_light = OmniLight3D.new()
	_key_light.position = Vector3(-0.35, 2.30, -0.85)
	_key_light.light_color = Color("#ffba66")
	_key_light.light_energy = 2.6
	_key_light.omni_range = 7.5
	_key_light.shadow_enabled = false
	root3d.add_child(_key_light)

	_camera = Camera3D.new()
	_camera.near = 0.1
	_camera.far = 35.0
	root3d.add_child(_camera)

	# --- Bunker Room Shell ---
	var concrete := Color("#1b222a")
	var dark_steel := Color("#232b33")
	var olive_steel := Color("#2b3634")
	var floor_col := Color("#14191f")
	var trim := Color("#3a454f")
	var amber_paint := Color("#c6862a")

	# Floor, back wall, side walls, ceiling beam
	_box(root3d, Vector3(0, -0.05, -0.8), Vector3(9.5, 0.1, 7.0), floor_col)
	_box(root3d, Vector3(0, 1.8, -3.35), Vector3(9.5, 4.0, 0.2), concrete)
	_box(root3d, Vector3(-4.2, 1.8, -0.5), Vector3(0.2, 4.0, 7.0), concrete.darkened(0.1))
	_box(root3d, Vector3(4.2, 1.8, -0.5), Vector3(0.2, 4.0, 7.0), concrete.darkened(0.1))
	# Wainscoting & overhead structural steel beams
	_box(root3d, Vector3(0, 0.45, -3.22), Vector3(9.2, 0.9, 0.08), dark_steel)
	_box(root3d, Vector3(0, 3.05, -2.6), Vector3(9.2, 0.24, 0.30), dark_steel)
	_box(root3d, Vector3(0, 3.05, -0.6), Vector3(9.2, 0.24, 0.30), dark_steel)
	# Overhead conduit pipes
	_cyl(root3d, Vector3(0, 2.86, -3.08), Vector3(0.08, 8.8, 0.08), trim, Vector3(0, 0, PI * 0.5))
	_cyl(root3d, Vector3(0, 2.72, -3.12), Vector3(0.05, 8.8, 0.05), amber_paint.darkened(0.3), Vector3(0, 0, PI * 0.5))

	# --- Armored Storm Window looking onto Halloween Pinecrest ---
	var win_center := Vector3(-0.72, 1.88, -3.16)
	_box(root3d, win_center + Vector3(0, 0, -0.05), Vector3(2.96, 1.56, 0.10), Color("#11161c"))
	# Recessed street view plate
	var street := MeshInstance3D.new()
	var plane := QuadMesh.new()
	plane.size = Vector2(2.76, 1.38)
	street.mesh = plane
	street.position = win_center + Vector3(0, 0, 0.01)
	street.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_window_mat = StandardMaterial3D.new()
	_window_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_window_mat.albedo_texture = STREET_TEX
	_window_mat.albedo_color = Color(0.50, 0.58, 0.66)
	street.material_override = _window_mat
	root3d.add_child(street)
	# Window mullions
	for mx: float in [-1.38, -0.46, 0.46, 1.38]:
		_box(root3d, win_center + Vector3(mx, 0, 0.05), Vector3(0.06, 1.48, 0.08), trim)
	for my: float in [-0.72, 0.0, 0.72]:
		_box(root3d, win_center + Vector3(0, my, 0.05), Vector3(2.86, 0.07, 0.08), trim)

	# --- Left Station: 1987 Broadcast & CRT Calibration Desk ---
	var desk_x := -1.65
	var desk_z := -2.30
	_box(root3d, Vector3(desk_x, 0.76, desk_z), Vector3(2.15, 0.08, 0.92), dark_steel.lightened(0.08))
	_box(root3d, Vector3(desk_x - 0.96, 0.38, desk_z), Vector3(0.10, 0.76, 0.84), dark_steel)
	_box(root3d, Vector3(desk_x + 0.96, 0.38, desk_z), Vector3(0.10, 0.76, 0.84), dark_steel)
	# Stacked VCR deck on desk
	_box(root3d, Vector3(desk_x - 0.08, 0.89, desk_z - 0.06), Vector3(0.76, 0.16, 0.48), Color("#191d23"))
	_box(root3d, Vector3(desk_x - 0.14, 0.90, desk_z + 0.19), Vector3(0.36, 0.04, 0.02), Color("#050709"))
	_glow_box(root3d, Vector3(desk_x + 0.18, 0.90, desk_z + 0.19), Vector3(0.14, 0.05, 0.02), Color("#5ce1e6"), 1.6)
	# Primary CRT Monitor on top of VCR
	_box(root3d, Vector3(desk_x - 0.08, 1.24, desk_z - 0.08), Vector3(0.72, 0.56, 0.52), Color("#252a30"))
	_box(root3d, Vector3(desk_x - 0.08, 1.25, desk_z + 0.18), Vector3(0.60, 0.44, 0.03), Color("#0a1218"))
	_glow_box(root3d, Vector3(desk_x - 0.08, 1.25, desk_z + 0.20), Vector3(0.54, 0.38, 0.015), Color("#2e625e"), 0.85)
	_glow_box(root3d, Vector3(desk_x - 0.08, 1.34, desk_z + 0.21), Vector3(0.42, 0.03, 0.01), Color("#ffb347"), 1.5)
	_glow_box(root3d, Vector3(desk_x + 0.24, 1.04, desk_z + 0.20), Vector3(0.03, 0.03, 0.02), Color("#ff4757"), 2.2)
	# Secondary Amber Oscilloscope / Radio unit to left of CRT
	_box(root3d, Vector3(desk_x - 0.72, 1.02, desk_z - 0.04), Vector3(0.44, 0.42, 0.42), olive_steel)
	_glow_box(root3d, Vector3(desk_x - 0.72, 1.07, desk_z + 0.18), Vector3(0.28, 0.18, 0.02), Color("#9be04a"), 1.1)
	_cyl(root3d, Vector3(desk_x - 0.86, 1.54, desk_z - 0.14), Vector3(0.016, 0.65, 0.016), trim)
	# Desk Emergency Beacon Lamp (amber)
	_cyl(root3d, Vector3(desk_x + 0.56, 0.84, desk_z + 0.16), Vector3(0.14, 0.07, 0.14), dark_steel)
	var beacon := _cyl(root3d, Vector3(desk_x + 0.56, 0.93, desk_z + 0.16), Vector3(0.11, 0.13, 0.11), Color("#ffb347"))
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.albedo_color = Color("#ffb347")
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = Color("#ff9f2e")
	_beacon_mat.emission_energy_multiplier = 1.6
	beacon.material_override = _beacon_mat

	# --- Right Station: Open Steel Decon Locker 01 + Live 3D Survivor ---
	var lx := 1.28
	var lz := -1.85
	# Raised circular/octagonal grated decon floor pad + hazard stripe curb
	_cyl(root3d, Vector3(lx, 0.03, lz + 0.18), Vector3(1.36, 0.06, 1.36), Color("#20272e"))
	_cyl(root3d, Vector3(lx, 0.065, lz + 0.18), Vector3(1.18, 0.02, 1.18), Color("#2c353e"))
	# Hazard curb strip along front of decon pad
	for h in 5:
		var col := amber_paint if h % 2 == 0 else Color("#12161b")
		_box(root3d, Vector3(lx - 0.48 + h * 0.24, 0.012, lz + 0.95), Vector3(0.22, 0.02, 0.14), col)

	# Locker cabinet shell behind survivor
	_box(root3d, Vector3(lx, 1.22, lz - 0.58), Vector3(1.34, 2.44, 0.12), olive_steel)
	_box(root3d, Vector3(lx - 0.64, 1.22, lz - 0.22), Vector3(0.10, 2.44, 0.80), olive_steel.darkened(0.12))
	_box(root3d, Vector3(lx + 0.64, 1.22, lz - 0.22), Vector3(0.10, 2.44, 0.80), olive_steel.darkened(0.12))
	_box(root3d, Vector3(lx, 2.42, lz - 0.20), Vector3(1.38, 0.10, 0.86), dark_steel)
	# Top shelf & spare air tank inside locker
	_box(root3d, Vector3(lx, 2.02, lz - 0.34), Vector3(1.18, 0.05, 0.44), trim)
	_cyl(root3d, Vector3(lx - 0.36, 2.18, lz - 0.36), Vector3(0.18, 0.28, 0.18), Color("#b5b29c"))
	_cyl(root3d, Vector3(lx - 0.12, 2.18, lz - 0.36), Vector3(0.18, 0.28, 0.18), Color("#7fa88e"))
	# Overhead locker light bar (amber-cyan inspection strip)
	_glow_box(root3d, Vector3(lx, 2.34, lz + 0.08), Vector3(0.84, 0.04, 0.08), Color("#ffd89a"), 2.0)
	_glow_box(root3d, Vector3(lx + 0.50, 2.34, lz + 0.20), Vector3(0.08, 0.06, 0.06), Color("#9be04a"), 2.2)

	# Live 3D Hazmat Survivor standing on the decon pad
	_model_pivot = Node3D.new()
	_model_pivot.position = Vector3(lx, 0.06, lz + 0.18)
	_model_pivot.rotation.y = _turntable_angle
	root3d.add_child(_model_pivot)

	_model = SurvivorModel.new()
	_model.suit_color = Cosmetics.color(Settings.suit_color)
	_model.skin = Cosmetics.wrap_skin(Settings.suit_skin)
	_model_pivot.add_child(_model)
	_disable_shadows(_model)

	if WebMaterials.enabled():
		WebMaterials.apply_tree(root3d)


func _disable_shadows(node: Node) -> void:
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _mat(color: Color, glow := 0.0) -> StandardMaterial3D:
	var key := Vector2i(color.to_rgba32(), int(glow * 100.0))
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.78 if glow <= 0.0 else 0.35
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	_mats[key] = m
	return m


func _box(parent: Node3D, at: Vector3, sz: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh
	mi.position = at
	mi.scale = sz
	mi.rotation = rot
	mi.material_override = _mat(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _glow_box(parent: Node3D, at: Vector3, sz: Vector3, color: Color, energy := 1.4) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh
	mi.position = at
	mi.scale = sz
	mi.material_override = _mat(color, energy)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, at: Vector3, sz: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _cyl_mesh
	mi.position = at
	mi.scale = sz
	mi.rotation = rot
	mi.material_override = _mat(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
