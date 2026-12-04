extends Area3D
## A puddle that grows while it rains and dries up when it stops.
## Players standing in one are exposed even under a roof (they detect it with
## a point query on physics layer 5). Gutters can crawl out of a puddle once
## it is half grown. A Bug Bomb dries it instantly with clear().
##
## Growth follows WeatherManager.storm_intensity, which every client already
## has, so each client grows its puddles locally; nothing is networked.
##
## It looks and sounds harmful before you step in: a sickly acid tint that
## deepens as it grows, steam wisps and popping bubbles (puddle_hazard.gdshader,
## animated on the GPU) and a quiet hiss you only hear up close.

@export var max_radius := 2.5
## Seconds of full-intensity rain to grow from dry to max_radius.
@export var grow_time := 45.0
## Seconds to dry from full size once the rain stops.
@export var dry_time := 25.0
## Fallout rain pools green from the first Drizzle: murky toxic green, glowing
## brighter toward acid_color as the storm builds, and still green as it dries.
@export var color := Color(0.3, 0.62, 0.27, 0.7)
@export var acid_color := Color(0.42, 0.88, 0.2, 0.82)

## 0 = dry, 1 = full size.
var growth := 0.0

var _shape := CylinderShape3D.new()
var _collision := CollisionShape3D.new()
var _mesh := MeshInstance3D.new()
var _hazard_rim: MeshInstance3D
var _material := StandardMaterial3D.new()
var _shader_material: ShaderMaterial
var _use_shader := false
var _draw_water := false
static var _marked_first_wet := false
static var _hazard_mesh: TorusMesh
static var _quad_mesh: QuadMesh
const PUDDLE_SHADER := preload("res://weather/puddle.gdshader")
const HAZARD_SHADER := preload("res://weather/puddle_hazard.gdshader")
const HISS_PATH := "res://assets/audio/sfx/puddle_hiss.wav"
## The hiss only plays within this many metres of the puddle's edge.
const HISS_RANGE := 7.0
const STEAM_SPRITES := 5
const BUBBLE_SPRITES := 9
static var _hazard_fx_mesh: ArrayMesh
static var _hiss_stream: AudioStreamWAV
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
	_use_shader = not OS.has_feature("web")
	if _use_shader:
		if _quad_mesh == null:
			_quad_mesh = QuadMesh.new()
			_quad_mesh.size = Vector2(2.2, 2.2)
			_quad_mesh.orientation = PlaneMesh.FACE_Y
		_shader_material = ShaderMaterial.new()
		_shader_material.shader = PUDDLE_SHADER
		var seed_val := fmod(absf(global_position.x * 0.37 + global_position.z * 0.71 + 1.3), 100.0)
		_shader_material.set_shader_parameter("puddle_seed", seed_val)
		_shader_material.set_shader_parameter("water_color", color)
		_shader_material.set_shader_parameter("rim_color", Color(0.72, 1.0, 0.34, 0.88))
		_mesh.mesh = _quad_mesh
		_mesh.material_override = _shader_material
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mesh.position.y = 0.075
		add_child(_mesh)
	else:
		var disc := CylinderMesh.new()
		disc.top_radius = 1.0
		disc.bottom_radius = 1.0
		disc.height = 0.01
		disc.radial_segments = 20
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		# Reads as a sheet of toxic water against wet asphalt: green, glossy, sky-lit.
		_material.roughness = 0.02
		_material.metallic = 0.3
		_material.metallic_specular = 1.0
		_material.albedo_color = color
		disc.material = _material
		_mesh.mesh = disc
		_mesh.position.y = 0.075
		add_child(_mesh)
		if _hazard_mesh == null:
			var edge := StandardMaterial3D.new()
			edge.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			edge.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			edge.albedo_color = Color(0.72, 1.0, 0.34, 0.58)
			_hazard_mesh = TorusMesh.new()
			_hazard_mesh.inner_radius = 0.955
			_hazard_mesh.outer_radius = 1.0
			_hazard_mesh.rings = 24
			_hazard_mesh.ring_segments = 4
			_hazard_mesh.material = edge
		_hazard_rim = MeshInstance3D.new()
		_hazard_rim.mesh = _hazard_mesh
		_hazard_rim.position.y = 0.008
		_hazard_rim.scale.y = 0.1
		_hazard_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mesh.add_child(_hazard_rim)
		# Sickly glow that deepens with growth (set in _physics_process).
		_material.emission_enabled = true
		_material.emission = Color(0.36, 0.75, 0.12)
		_material.emission_energy_multiplier = 0.0
	_add_hazard_fx()
	_apply()
	_settle_water.call_deferred()


## Steam and bubbles: one shared sprite mesh, animated in the shader.
func _add_hazard_fx() -> void:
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
	_hazard_fx.visibility_range_end = 34.0
	_hazard_fx.rotation.y = fmod(global_position.x * 0.53 + global_position.z * 0.29, TAU)
	_hazard_fx.position.y = 0.02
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
		var spread := 0.55 if steam else 0.78
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * spread
		var at := Vector3(cos(a) * r, 0.0 if steam else 0.05, sin(a) * r)
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color(seed_value, 0.0 if steam else 1.0, 0.0, 1.0))
			st.set_uv(uvs[k])
			st.set_uv2(corners[k])
			st.set_normal(Vector3.UP)
			st.add_vertex(at)
	var mesh := st.commit()
	# Sprites expand in view space and steam rises: cull on the real volume.
	mesh.custom_aabb = AABB(Vector3(-1.2, -0.2, -1.2), Vector3(2.4, 2.4, 2.4))
	return mesh


## Puddle markers sit at slightly different heights from the road under them
## (Pinecrest's are at 0 on a 6-8 cm road), so the disc could end up buried.
## Rest it just above whatever floor is under the marker.
func _settle_water() -> void:
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	var from := global_position + Vector3.UP * 0.6
	var query := PhysicsRayQueryParameters3D.create(from, global_position + Vector3.DOWN * 0.6, 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_mesh.position.y = (hit.position as Vector3).y - global_position.y + 0.03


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
	if _hazard_fx and _hazard_fx.is_visible_in_tree():
		_hazard_mat.set_shader_parameter("growth", growth)
		_hazard_mat.set_shader_parameter("acid", acid if raining else 0.0)
		_hazard_mat.set_shader_parameter("rain", intensity if raining else 0.0)
	_update_hiss(acid if raining else 0.0)
	var undertow := 0.0
	if GameManager.has_mutation("undertow"):
		undertow = 0.55 + 0.25 * sin(Time.get_ticks_msec() * 0.006)
	if _use_shader:
		var base := color.lerp(acid_color, clampf(intensity, 0.0, 1.0) if raining else 0.0)
		_shader_material.set_shader_parameter("water_color", base)
		_shader_material.set_shader_parameter("rain_intensity", intensity if raining else 0.0)
		_shader_material.set_shader_parameter("acid_amount", acid if raining else 0.0)
		_shader_material.set_shader_parameter("is_raining", 1.0 if raining else 0.0)
		_shader_material.set_shader_parameter("undertow_mix", undertow)
		_shader_material.set_shader_parameter("growth", growth)
	else:
		var base := color.lerp(acid_color, clampf(intensity, 0.0, 1.0) if raining else 0.0)
		if undertow > 0.0:
			base = base.lerp(Color(0.22, 0.82, 0.9, 0.88), undertow)
		_material.albedo_color = base
		_material.emission_energy_multiplier = growth * (0.12 + 0.4 * (acid if raining else 0.0))
		if raining and growth > 0.3 and randf() < intensity * 0.35:
			_ripple()


## Called by WeatherFX on desktop so puddles reflect the live sky tint, moon and lightning flashes.
func update_atmosphere(sky_reflect: Color, moon_dir: Vector3, lightning_flash: float) -> void:
	if not _use_shader or _shader_material == null:
		return
	_shader_material.set_shader_parameter("sky_reflect_color", sky_reflect)
	_shader_material.set_shader_parameter("moon_dir", moon_dir)
	_shader_material.set_shader_parameter("lightning_flash", lightning_flash)


static var _ripple_mesh: TorusMesh
var _ripples := 0


## A raindrop ring: expands and fades at a random spot on the puddle.
func _ripple() -> void:
	if _ripples >= 3:
		return
	if _ripple_mesh == null:
		_ripple_mesh = TorusMesh.new()
		_ripple_mesh.inner_radius = 0.85
		_ripple_mesh.outer_radius = 1.0
		_ripple_mesh.rings = 16
		_ripple_mesh.ring_segments = 3
	var ring := MeshInstance3D.new()
	ring.mesh = _ripple_mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.84, 1.0, 0.42, 0.65)
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	var r := radius() * 0.8
	var a := randf() * TAU
	ring.position = Vector3(cos(a), 0.0, sin(a)) * randf() * r + Vector3.UP * (_mesh.position.y + 0.012)
	ring.scale = Vector3(0.05, 0.05, 0.05)
	_ripples += 1
	var tween := ring.create_tween().set_parallel(true)
	tween.tween_property(ring, "scale", Vector3(0.35, 0.05, 0.35), 0.6)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.6)
	tween.chain().tween_callback(func():
		_ripples -= 1
		ring.queue_free())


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
		if _hiss_stream == null:
			var source := load(HISS_PATH) as AudioStreamWAV
			if source == null:
				return
			_hiss_stream = source.duplicate() as AudioStreamWAV
			_hiss_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			_hiss_stream.loop_end = roundi(_hiss_stream.get_length() * _hiss_stream.mix_rate)
		_hiss = AudioStreamPlayer3D.new()
		_hiss.name = "Hiss"
		_hiss.stream = _hiss_stream
		_hiss.bus = &"Ambience"
		_hiss.unit_size = 1.6
		_hiss.max_distance = HISS_RANGE + max_radius + 1.0
		if OS.has_feature("web"):
			_hiss.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(_hiss)
	_hiss.volume_db = -17.0 + 8.0 * growth + 4.0 * acid
	if not _hiss.playing:
		_hiss.play(randf() * _hiss_stream.get_length())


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
		if _hazard_rim:
			_hazard_rim.visible = wet and WeatherManager.is_raining()
		if _use_shader and _shader_material:
			_shader_material.set_shader_parameter("is_raining", 1.0 if WeatherManager.is_raining() else 0.0)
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
