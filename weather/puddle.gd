extends Area3D
## A puddle that grows while it rains and dries up when it stops.
## Players standing in one are exposed even under a roof (they detect it with
## a point query on physics layer 5). Gutters can crawl out of a puddle once
## it is half grown. A Bug Bomb dries it instantly with clear().
##
## Growth follows WeatherManager.storm_intensity, which every client already
## has, so each client grows its puddles locally; nothing is networked.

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
	_apply()
	_settle_water.call_deferred()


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
	if _use_shader:
		var base := color.lerp(acid_color, clampf(intensity, 0.0, 1.0) if raining else 0.0)
		_shader_material.set_shader_parameter("water_color", base)
		_shader_material.set_shader_parameter("rain_intensity", intensity if raining else 0.0)
		_shader_material.set_shader_parameter("acid_amount", acid if raining else 0.0)
		_shader_material.set_shader_parameter("is_raining", 1.0 if raining else 0.0)
		_shader_material.set_shader_parameter("undertow_mix", undertow)
	else:
		var base := color.lerp(acid_color, clampf(intensity, 0.0, 1.0) if raining else 0.0)
		if undertow > 0.0:
			base = base.lerp(Color(0.22, 0.82, 0.9, 0.88), undertow)
		_material.albedo_color = base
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
