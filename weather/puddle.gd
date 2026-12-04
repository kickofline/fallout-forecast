extends Area3D
## A puddle that grows while it rains and dries up when it stops.
## Players standing in one are exposed even under a roof (they detect it with
## a point query on physics layer 5). Gutters can crawl out of a puddle once
## it is half grown. A Bug Bomb dries it instantly with clear().
##
## Growth follows WeatherManager.storm_intensity, which every client already
## has, so each client grows its puddles locally; nothing is networked.
##
## It looks and sounds harmful before you step in: a dark reflective toxic pool
## with a damp wet-asphalt bleed border, swirling subsurface acid veins,
## delicate fizzing blisters and curling vapor wisps (puddle_hazard.gdshader,
## animated on the GPU) and a quiet hiss you only hear up close.

@export var max_radius := 2.5
## Seconds of full-intensity rain to grow from dry to max_radius.
@export var grow_time := 45.0
## Seconds to dry from full size once the rain stops.
@export var dry_time := 25.0
## Fallout rain pools dark oil-emerald from the first Drizzle, shifting richer
## and more actively corrosive toward acid_color as the storm builds.
@export var color := Color(0.08, 0.28, 0.14, 0.86)
@export var acid_color := Color(0.18, 0.56, 0.12, 0.92)

## 0 = dry, 1 = full size.
var growth := 0.0

var _shape := CylinderShape3D.new()
var _collision := CollisionShape3D.new()
var _mesh := MeshInstance3D.new()
var _shader_material: ShaderMaterial
var _draw_water := false
static var _marked_first_wet := false
static var _quad_mesh: QuadMesh
const PUDDLE_SHADER := preload("res://weather/puddle.gdshader")
const PUDDLE_WEB_SHADER := preload("res://weather/puddle_web.gdshader")
const HAZARD_SHADER := preload("res://weather/puddle_hazard.gdshader")
const HISS_PATH := "res://assets/audio/sfx/puddle_hiss.wav"
## The hiss only plays within this many metres of the puddle's edge.
const HISS_RANGE := 7.0
const STEAM_SPRITES := 7
const BUBBLE_SPRITES := 12
static var _hazard_fx_mesh: ArrayMesh
var _hazard_fx: MeshInstance3D
var _hazard_mat: ShaderMaterial
var _hiss: AudioStreamPlayer3D


func _ready() -> void:
	add_to_group("puddles")
	collision_layer = 1 << 4
	collision_mask = 0
	monitoring = false
	_shape.height = 0.4
	_collision.shape = _shape
	add_child(_collision)

	_draw_water = not Net.dedicated and DisplayServer.get_name() != "headless"
	if not _draw_water:
		_mesh.free()
		_apply()
		return
	var web_look := WebMaterials.emulate_web_look()
	if _quad_mesh == null:
		_quad_mesh = QuadMesh.new()
		# Extra margin past unit radius (1.0) holds the organic wet-asphalt bleed ring.
		_quad_mesh.size = Vector2(2.8, 2.8)
		_quad_mesh.orientation = PlaneMesh.FACE_Y
	_shader_material = ShaderMaterial.new()
	_shader_material.shader = PUDDLE_WEB_SHADER if web_look else PUDDLE_SHADER
	var seed_val := fmod(absf(global_position.x * 0.37 + global_position.z * 0.71 + 1.3), 100.0)
	_shader_material.set_shader_parameter("puddle_seed", seed_val)
	_shader_material.set_shader_parameter("water_color", color)
	_shader_material.set_shader_parameter("rim_color", Color(0.46, 0.94, 0.26, 0.85))
	_mesh.mesh = _quad_mesh
	_mesh.material_override = _shader_material
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.position.y = 0.075
	add_child(_mesh)
	_add_hazard_fx(web_look)
	_apply()
	_settle_water.call_deferred()


func _exit_tree() -> void:
	if _hiss:
		_hiss.stop()


## Steam wisps and low-profile fizzing surface blisters: one shared sprite mesh,
## animated entirely on the GPU.
func _add_hazard_fx(web_look: bool) -> void:
	if _hazard_fx_mesh == null:
		_hazard_fx_mesh = _build_hazard_mesh()
	_hazard_mat = ShaderMaterial.new()
	_hazard_mat.shader = HAZARD_SHADER
	_hazard_mat.set_shader_parameter("time_offset", fmod(absf(global_position.x * 1.7 + global_position.z * 0.9), 50.0))
	_hazard_fx = MeshInstance3D.new()
	_hazard_fx.name = "HazardFX"
	_hazard_fx.mesh = _hazard_fx_mesh
	_hazard_fx.material_override = _hazard_mat
	_hazard_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hazard_fx.visibility_range_end = 22.0 if web_look else 34.0
	_hazard_fx.rotation.y = fmod(global_position.x * 0.53 + global_position.z * 0.29, TAU)
	_hazard_fx.position.y = 0.012
	_mesh.add_child(_hazard_fx)


static func _build_hazard_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6131
	var corners := [Vector2(-0.5, 0.5), Vector2(0.5, 0.5), Vector2(0.5, -0.5), Vector2(-0.5, -0.5)]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for i in STEAM_SPRITES + BUBBLE_SPRITES:
		var steam := i < STEAM_SPRITES
		var count := STEAM_SPRITES if steam else BUBBLE_SPRITES
		var index := i if steam else i - STEAM_SPRITES
		# Evenly spread seeds so a small puddle shows a few of each.
		var seed_value := (index + rng.randf_range(0.05, 0.95)) / count
		var spread := 0.58 if steam else 0.78
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * spread
		var at := Vector3(cos(a) * r, 0.0 if steam else 0.008, sin(a) * r)
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color(seed_value, 0.0 if steam else 1.0, 0.0, 1.0))
			st.set_uv(uvs[k])
			st.set_uv2(corners[k])
			st.set_normal(Vector3.UP)
			st.add_vertex(at)
	var mesh := st.commit()
	# Sprites expand in view space and steam rises: cull on the real volume.
	mesh.custom_aabb = AABB(Vector3(-1.3, -0.2, -1.3), Vector3(2.6, 2.2, 2.6))
	return mesh


## Puddle markers sit at slightly different heights from the road under them
## (Pinecrest's are at 0 on a 6-8 cm road), so the disc could end up buried.
## Rest it above the floor and thin visual overlays such as gravel trails.
func _settle_water() -> void:
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	var from := global_position + Vector3.UP * 0.6
	var query := PhysicsRayQueryParameters3D.create(from, global_position + Vector3.DOWN * 0.6, 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_mesh.position.y = (hit.position as Vector3).y - global_position.y + 0.06


var _tick_elapsed := 0.0


func _physics_process(delta: float) -> void:
	_tick_elapsed += delta
	if _tick_elapsed < 0.1:
		return
	var dt := _tick_elapsed
	_tick_elapsed = 0.0
	var raining := WeatherManager.is_raining()
	if not raining and growth <= 0.0:
		if _hiss and _hiss.playing:
			_hiss.stop()
		return
	var intensity := WeatherManager.storm_intensity
	if raining:
		var growth_rate := 3.0 if WeatherManager.wave_modifier() == WeatherManager.WavePlan.FLOOD else 1.0
		var cap := _sandbag_growth_cap()
		growth = minf(growth + intensity * growth_rate * dt / grow_time, cap)
	else:
		growth = maxf(growth - dt / dry_time, 0.0)
	_apply()
	if not _draw_water:
		return
	var acid := clampf((intensity - 0.7) / 0.3, 0.0, 1.0)
	var undertow := 0.0
	if GameManager.has_mutation("undertow"):
		undertow = 0.55 + 0.25 * sin(Time.get_ticks_msec() * 0.006)
	if _hazard_fx and _mesh.visible:
		_hazard_mat.set_shader_parameter("growth", growth)
		_hazard_mat.set_shader_parameter("acid", acid if raining else 0.0)
		_hazard_mat.set_shader_parameter("rain", intensity if raining else 0.0)
		_hazard_mat.set_shader_parameter("undertow", undertow)
	_update_hiss(acid if raining else 0.0)
	if _shader_material:
		var base := color.lerp(acid_color, clampf(intensity, 0.0, 1.0) if raining else 0.0)
		_shader_material.set_shader_parameter("water_color", base)
		_shader_material.set_shader_parameter("rain_intensity", intensity if raining else 0.0)
		_shader_material.set_shader_parameter("acid_amount", acid if raining else 0.0)
		_shader_material.set_shader_parameter("is_raining", 1.0 if raining else 0.0)
		_shader_material.set_shader_parameter("undertow_mix", undertow)
		_shader_material.set_shader_parameter("growth", growth)


## Called by WeatherFX so puddles reflect the live sky tint, moon and lightning flashes.
func update_atmosphere(sky_reflect: Color, moon_dir: Vector3, lightning_flash: float) -> void:
	if _shader_material:
		_shader_material.set_shader_parameter("sky_reflect_color", sky_reflect)
		_shader_material.set_shader_parameter("moon_dir", moon_dir)
		_shader_material.set_shader_parameter("lightning_flash", lightning_flash)
	if _hazard_mat:
		_hazard_mat.set_shader_parameter("lightning", lightning_flash)


## Gentle fizz, only for the local camera and only up close.
func _update_hiss(acid: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var near := growth > 0.12 and cam != null \
		and cam.global_position.distance_to(global_position) < HISS_RANGE + radius()
	if not near:
		if _hiss and _hiss.playing:
			_hiss.stop()
		return
	if _hiss == null:
		_hiss = AudioStreamPlayer3D.new()
		_hiss.name = "Hiss"
		_hiss.stream = load(HISS_PATH) as AudioStreamWAV
		_hiss.bus = &"Ambience"
		_hiss.unit_size = 1.6
		_hiss.max_distance = HISS_RANGE + max_radius + 1.0
		if OS.has_feature("web"):
			_hiss.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(_hiss)
	_hiss.volume_db = -20.0 + 6.0 * growth + 3.0 * acid
	if not _hiss.playing:
		var offset := fposmod(global_position.x * 0.731 + global_position.z * 0.319, _hiss.stream.get_length())
		_hiss.play(offset)


func radius() -> float:
	return max_radius * growth


func can_spawn_gutter() -> bool:
	return growth >= 0.5


## Dry the puddle at once (Bug Bomb).
func clear() -> void:
	set_growth(0.0)


func set_growth(value: float) -> void:
	growth = clampf(value, 0.0, 1.0)
	_apply()


func _apply() -> void:
	var r := radius()
	var wet := r > 0.25
	_collision.disabled = not wet
	if wet:
		_shape.radius = r
	if _draw_water:
		if wet and not _marked_first_wet:
			_marked_first_wet = true
			Perf.mark("first puddle visible")
		_mesh.visible = wet
		if not wet and _hiss and _hiss.playing:
			_hiss.stop()
		if _shader_material:
			_shader_material.set_shader_parameter("is_raining", 1.0 if WeatherManager.is_raining() else 0.0)
			_shader_material.set_shader_parameter("growth", growth)
		if wet:
			_mesh.scale = Vector3(r, 1.0, r)


func _sandbag_growth_cap() -> float:
	var limit := max_radius
	for wall: Node3D in get_tree().get_nodes_in_group("sandbag_walls"):
		var local := wall.to_local(global_position)
		if absf(local.y) > 0.7:
			continue
		var edge := Vector2(maxf(absf(local.x) - 0.9, 0.0), maxf(absf(local.z) - 0.36, 0.0)).length()
		limit = minf(limit, edge)
	# Cap the circular edge against the nearest wall.
	return clampf(limit / maxf(max_radius, 0.01), 0.0, 1.0)
