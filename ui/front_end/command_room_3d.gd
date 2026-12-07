class_name CommandRoom3D
extends SubViewportContainer
## Lightweight 1987 Civil Defense Ready-Room 3D diorama for the Title screen.

const SurvivorModel := preload("res://player/player_model.gd")
const STREET_TEX := preload("res://assets/ui/title_street.png")
const _CONCRETE := Color(0.106, 0.133, 0.165)
const _DARK_STEEL := Color(0.137, 0.169, 0.200)
const _OLIVE := Color(0.169, 0.212, 0.204)
const _TRIM := Color(0.227, 0.271, 0.310)
const _AMBER_PAINT := Color(0.776, 0.525, 0.165)
static var _STATIONS: Dictionary[String, PackedVector3Array] = {
	"suit": PackedVector3Array([Vector3(0.36, 1.24, 1.88), Vector3(0.76, 0.96, -1.65), Vector3(37.0, 0, 0)]),
	"terminal": PackedVector3Array([Vector3(-1.38, 1.38, 0.35), Vector3(-1.68, 1.05, -2.25), Vector3(34.0, 0, 0)]),
	"desk": PackedVector3Array([Vector3(-0.12, 1.46, 2.25), Vector3(0.08, 1.18, -1.70), Vector3(38.0, 0, 0)]),
}

var _kit := SceneMeshKit.new()
var _viewport: SubViewport
var _camera: Camera3D
var _model_pivot: Node3D
var _model: SurvivorModel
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


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if RunTheme.is_server_only():
		set_process(false)
		return
	_viewport = SceneMeshKit.make_viewport(self, Vector2i(960, 720))
	_build_world()
	set_station("desk", true)


func set_station(station_name: String, instant := false) -> void:
	_station = station_name
	var s := _STATIONS[station_name] if _STATIONS.has(station_name) else _STATIONS["desk"]
	_goal_pos = s[0]
	_goal_target = s[1]
	_goal_fov = s[2].x
	if instant:
		_cam_pos = _goal_pos
		_cam_target = _goal_target
		_cam_fov = _goal_fov
		_apply_camera()


func set_suit_look(color_idx: int, skin_idx: int) -> void:
	if _model:
		_model.set_look(Cosmetics.color(color_idx), skin_idx)
		SceneMeshKit.disable_shadows(_model)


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
		_turntable_angle = _turntable_angle + delta * (0.0 if Settings.reduced_flash else 0.55) if _station == "suit" else lerp_angle(_turntable_angle, 2.74, 1.0 - exp(-4.0 * delta))
		_model_pivot.rotation.y = _turntable_angle
	_next_flash -= delta
	if _next_flash <= 0.0:
		_next_flash = randf_range(5.0, 10.5)
		if not Settings.reduced_flash:
			_flash = randf_range(0.45, 0.85)
	_flash = maxf(0.0, _flash - delta * 2.8)
	if _window_mat:
		var g := 0.58 + _flash * 0.65
		_window_mat.albedo_color = Color(g * 0.85, g * 0.95, g * 1.06)
	if _beacon_mat:
		_beacon_mat.emission_energy_multiplier = 1.6 * (0.85 if Settings.reduced_flash else 0.62 + 0.38 * sin(_t * 2.6))
	if _key_light:
		var lp := Vector3(1.15, 2.35, -0.75) if _station == "suit" else Vector3(-0.35, 2.30, -0.85)
		_key_light.position = _key_light.position.lerp(lp, k)


func _apply_camera() -> void:
	if _camera == null:
		return
	var sway := Vector3.ZERO if Settings.reduced_flash else Vector3(sin(_t * 0.45) * 0.025, cos(_t * 0.37) * 0.014, 0.0)
	_camera.fov = _cam_fov
	_camera.transform = Transform3D(Basis(), _cam_pos + sway).looking_at(_cam_target, Vector3.UP)


func _build_world() -> void:
	var root3d := Node3D.new()
	_viewport.add_child(root3d)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = FrontEndTheme.INK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.275, 0.376, 0.455)
	env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	root3d.add_child(we)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-32, -28, 0)
	fill.light_color = Color(0.533, 0.784, 0.863)
	fill.light_energy = 0.95
	root3d.add_child(fill)
	_key_light = OmniLight3D.new()
	_key_light.position = Vector3(-0.35, 2.30, -0.85)
	_key_light.light_color = Color(1.0, 0.729, 0.40)
	_key_light.light_energy = 2.6
	_key_light.omni_range = 7.5
	root3d.add_child(_key_light)
	_camera = Camera3D.new()
	_camera.near = 0.1
	_camera.far = 35.0
	root3d.add_child(_camera)
	_build_shell_and_window(root3d)
	_build_desk(root3d)
	_build_locker(root3d)
	if WebMaterials.enabled():
		WebMaterials.apply_tree(root3d)


func _build_shell_and_window(r: Node3D) -> void:
	_kit.box(r, Vector3(0, -0.05, -0.8), Vector3(9.5, 0.1, 7.0), Color(0.078, 0.098, 0.122))
	_kit.box(r, Vector3(0, 1.8, -3.35), Vector3(9.5, 4.0, 0.2), _CONCRETE)
	_kit.box(r, Vector3(-4.2, 1.8, -0.5), Vector3(0.2, 4.0, 7.0), _CONCRETE.darkened(0.1))
	_kit.box(r, Vector3(4.2, 1.8, -0.5), Vector3(0.2, 4.0, 7.0), _CONCRETE.darkened(0.1))
	_kit.box(r, Vector3(0, 0.45, -3.22), Vector3(9.2, 0.9, 0.08), _DARK_STEEL)
	_kit.box(r, Vector3(0, 3.05, -2.6), Vector3(9.2, 0.24, 0.30), _DARK_STEEL)
	_kit.box(r, Vector3(0, 3.05, -0.6), Vector3(9.2, 0.24, 0.30), _DARK_STEEL)
	_kit.cyl(r, Vector3(0, 2.86, -3.08), Vector3(0.08, 8.8, 0.08), _TRIM, Vector3(0, 0, PI * 0.5))
	_kit.cyl(r, Vector3(0, 2.72, -3.12), Vector3(0.05, 8.8, 0.05), _AMBER_PAINT.darkened(0.3), Vector3(0, 0, PI * 0.5))
	var wc := Vector3(-0.72, 1.88, -3.16)
	_kit.box(r, wc + Vector3(0, 0, -0.05), Vector3(2.96, 1.56, 0.10), Color(0.067, 0.086, 0.110))
	var street := MeshInstance3D.new()
	var plane := QuadMesh.new()
	plane.size = Vector2(2.76, 1.38)
	street.mesh = plane
	street.position = wc + Vector3(0, 0, 0.01)
	street.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_window_mat = StandardMaterial3D.new()
	_window_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_window_mat.albedo_texture = STREET_TEX
	_window_mat.albedo_color = Color(0.50, 0.58, 0.66)
	street.material_override = _window_mat
	r.add_child(street)
	for mx: float in [-1.38, -0.46, 0.46, 1.38]:
		_kit.box(r, wc + Vector3(mx, 0, 0.05), Vector3(0.06, 1.48, 0.08), _TRIM)
	for my: float in [-0.72, 0.0, 0.72]:
		_kit.box(r, wc + Vector3(0, my, 0.05), Vector3(2.86, 0.07, 0.08), _TRIM)


func _build_desk(r: Node3D) -> void:
	var dx := -1.65
	var dz := -2.30
	_kit.box(r, Vector3(dx, 0.76, dz), Vector3(2.15, 0.08, 0.92), _DARK_STEEL.lightened(0.08))
	_kit.box(r, Vector3(dx - 0.96, 0.38, dz), Vector3(0.10, 0.76, 0.84), _DARK_STEEL)
	_kit.box(r, Vector3(dx + 0.96, 0.38, dz), Vector3(0.10, 0.76, 0.84), _DARK_STEEL)
	_kit.box(r, Vector3(dx - 0.08, 0.89, dz - 0.06), Vector3(0.76, 0.16, 0.48), Color(0.098, 0.114, 0.137))
	_kit.box(r, Vector3(dx - 0.14, 0.90, dz + 0.19), Vector3(0.36, 0.04, 0.02), Color(0.02, 0.027, 0.035))
	_kit.box(r, Vector3(dx + 0.18, 0.90, dz + 0.19), Vector3(0.14, 0.05, 0.02), FrontEndTheme.CYAN, Vector3.ZERO, 1.6)
	_kit.box(r, Vector3(dx - 0.08, 1.24, dz - 0.08), Vector3(0.72, 0.56, 0.52), Color(0.145, 0.165, 0.188))
	_kit.box(r, Vector3(dx - 0.08, 1.25, dz + 0.18), Vector3(0.60, 0.44, 0.03), Color(0.039, 0.071, 0.094))
	_kit.box(r, Vector3(dx - 0.08, 1.25, dz + 0.20), Vector3(0.54, 0.38, 0.015), Color(0.180, 0.384, 0.369), Vector3.ZERO, 0.85)
	_kit.box(r, Vector3(dx - 0.08, 1.34, dz + 0.21), Vector3(0.42, 0.03, 0.01), FrontEndTheme.AMBER, Vector3.ZERO, 1.5)
	_kit.box(r, Vector3(dx + 0.24, 1.04, dz + 0.20), Vector3(0.03, 0.03, 0.02), FrontEndTheme.DANGER, Vector3.ZERO, 2.2)
	_kit.box(r, Vector3(dx - 0.72, 1.02, dz - 0.04), Vector3(0.44, 0.42, 0.42), _OLIVE)
	_kit.box(r, Vector3(dx - 0.72, 1.07, dz + 0.18), Vector3(0.28, 0.18, 0.02), FrontEndTheme.ACID, Vector3.ZERO, 1.1)
	_kit.cyl(r, Vector3(dx - 0.86, 1.54, dz - 0.14), Vector3(0.016, 0.65, 0.016), _TRIM)
	_kit.cyl(r, Vector3(dx + 0.56, 0.84, dz + 0.16), Vector3(0.14, 0.07, 0.14), _DARK_STEEL)
	var beacon := _kit.cyl(r, Vector3(dx + 0.56, 0.93, dz + 0.16), Vector3(0.11, 0.13, 0.11), FrontEndTheme.AMBER)
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.albedo_color = FrontEndTheme.AMBER
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = Color(1.0, 0.624, 0.18)
	_beacon_mat.emission_energy_multiplier = 1.6
	beacon.material_override = _beacon_mat


func _build_locker(r: Node3D) -> void:
	var lx := 1.28
	var lz := -1.85
	_kit.cyl(r, Vector3(lx, 0.03, lz + 0.18), Vector3(1.36, 0.06, 1.36), Color(0.125, 0.153, 0.180))
	_kit.cyl(r, Vector3(lx, 0.065, lz + 0.18), Vector3(1.18, 0.02, 1.18), Color(0.173, 0.208, 0.243))
	for h: int in 5:
		_kit.box(r, Vector3(lx - 0.48 + float(h) * 0.24, 0.012, lz + 0.95), Vector3(0.22, 0.02, 0.14),
			_AMBER_PAINT if h % 2 == 0 else Color(0.071, 0.086, 0.106))
	_kit.box(r, Vector3(lx, 1.22, lz - 0.58), Vector3(1.34, 2.44, 0.12), _OLIVE)
	_kit.box(r, Vector3(lx - 0.64, 1.22, lz - 0.22), Vector3(0.10, 2.44, 0.80), _OLIVE.darkened(0.12))
	_kit.box(r, Vector3(lx + 0.64, 1.22, lz - 0.22), Vector3(0.10, 2.44, 0.80), _OLIVE.darkened(0.12))
	_kit.box(r, Vector3(lx, 2.42, lz - 0.20), Vector3(1.38, 0.10, 0.86), _DARK_STEEL)
	_kit.box(r, Vector3(lx, 2.02, lz - 0.34), Vector3(1.18, 0.05, 0.44), _TRIM)
	_kit.cyl(r, Vector3(lx - 0.36, 2.18, lz - 0.36), Vector3(0.18, 0.28, 0.18), Color(0.710, 0.698, 0.612))
	_kit.cyl(r, Vector3(lx - 0.12, 2.18, lz - 0.36), Vector3(0.18, 0.28, 0.18), Color(0.498, 0.659, 0.557))
	_kit.box(r, Vector3(lx, 2.34, lz + 0.08), Vector3(0.84, 0.04, 0.08), Color(1.0, 0.847, 0.604), Vector3.ZERO, 2.0)
	_kit.box(r, Vector3(lx + 0.50, 2.34, lz + 0.20), Vector3(0.08, 0.06, 0.06), FrontEndTheme.ACID, Vector3.ZERO, 2.2)
	_model_pivot = Node3D.new()
	_model_pivot.position = Vector3(lx, 0.06, lz + 0.18)
	_model_pivot.rotation.y = _turntable_angle
	r.add_child(_model_pivot)
	_model = SurvivorModel.new()
	_model.suit_color = Cosmetics.color(Settings.suit_color)
	_model.skin = Cosmetics.wrap_skin(Settings.suit_skin)
	_model_pivot.add_child(_model)
	SceneMeshKit.disable_shadows(_model)
