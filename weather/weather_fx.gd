extends Node3D
## Local-only weather visuals driven by WeatherManager.storm_intensity & phase:
## - Desktop (Forward Plus): layered Halloween storm sky shader (clouds, moon,
##   stars, live cloud-belly lightning flashes), per-phase lighting & color
##   grading (cold Calm, bruised Downpour, radioactive Acid Storm, warm
##   Clearing), volumetric fog + streetlamp light shafts, tuned ACES tonemapping,
##   HDR glow & SSAO, multi-layer GPU rain (core volume, near-camera driving
##   streaks, rooftop/ground collision splashes, distant rain-mist curtain), and
##   shadow-casting directional lightning flash frames.
## - Web (Compatibility): lightweight ProceduralSky + CPUParticles3D rain with
##   shelter cutout + exponential fog only (no volumetric fog, no SSAO/SSIL, no
##   extra shader passes).
## - Dedicated server / headless: clean no-op.
## Nothing here is networked; each client draws its own weather.

@export_group("Rain")
@export var max_drops := 6800
@export var area_size := 48.0
@export var spawn_height := 18.0
@export var fall_speed := 23.0
@export var rain_color := Color(0.42, 0.94, 0.36, 0.44)
@export var acid_color := Color(0.58, 1.0, 0.24, 0.58)

@export_group("Fog")
## Fog density at storm_intensity 0, 0.3, 0.7, 1.0 (Clear, Drizzle, Downpour, Acid Storm).
@export var fog_density_curve := PackedFloat32Array([0.0045, 0.012, 0.028, 0.036])
@export var fog_color := Color(0.16, 0.18, 0.30)
@export var acid_fog_color := Color(0.14, 0.30, 0.11)
## Sickly green the fog leans toward as the storm builds.
@export var storm_fog_tint := Color(0.20, 0.30, 0.22)
@export_range(0.0, 1.0) var storm_fog_tint_amount := 0.55

@export_group("Light")
@export var min_sky_energy := 0.56
@export var min_sun_energy := 0.34

## Lightning flash, 0-1 (already scaled by Settings.flash_scale()). LightningFX
## sets it via trigger_lightning(); it fades on its own with a soft tail.
var flash := 0.0
@export var flash_fade := 2.6
## How much a full flash lifts the sky, ambient light and sun.
@export var flash_sky := 0.52
@export var flash_ambient := 0.20
@export var flash_sun := 0.45

const SKY_SHADER := preload("res://weather/storm_sky.gdshader")
const RAIN_STREAK_SHADER := preload("res://weather/rain_streak.gdshader")
const RAIN_SPLASH_SHADER := preload("res://weather/rain_splash.gdshader")
const RAIN_MIST_SHADER := preload("res://weather/rain_mist.gdshader")
const LIGHT_SHAFT_SHADER := preload("res://weather/light_shaft.gdshader")

var _rain: GPUParticles3D
var _near_rain: GPUParticles3D
var _splashes: GPUParticles3D
var _mist_sheet: MeshInstance3D
var _web_rain: CPUParticles3D
var _rain_material: ShaderMaterial
var _near_rain_material: ShaderMaterial
var _splash_material: ShaderMaterial
var _mist_material: ShaderMaterial
var _web_rain_material: ShaderMaterial
var _rain_process: ParticleProcessMaterial
var _near_rain_process: ParticleProcessMaterial
var _collision: GPUParticlesCollisionHeightField3D

var _environment: Environment
var _sky_material: ShaderMaterial
var _sun: DirectionalLight3D
var _base_sky_energy := 1.0
var _base_ambient_energy := 1.0
var _base_ambient_color := Color(0.45, 0.48, 0.65)
var _base_sun_energy := 1.0
var _base_sun_color := Color(0.85, 0.80, 0.90)
var _base_sun_basis := Basis.IDENTITY
var _moon_dir := Vector3(-0.78, 0.34, -0.52).normalized()
var _map_id := "pinecrest"

var _shelter_query := PhysicsPointQueryParameters3D.new()
var _wet_materials: Dictionary[Material, Vector3] = {}
var _wet_colors: Dictionary[Material, Color] = {}
var _wetness := -1.0
var _wind_props: Array[Node3D] = []
var _wind_rest: Array[Basis] = []
var _wind_materials: Array[ShaderMaterial] = []
var _shaft_materials: Array[ShaderMaterial] = []
var _puddles: Array[Node] = []

var _wind_clock := 0.0
var _sky_clock := 0.0
var _wind_was_active := false
var _warming_rain := false
var _clearing_blend := 0.0

## Lightning strike state for directional shadow burst & cloud-belly flashes.
var _flash_origin := Vector3(0.0, 0.0, -20.0)
var _flash_peak := 0.0
var _shadow_flash_age := 99.0
var _sun_overridden := false
var _sheet_flash := 0.0
var _sheet_timer := 3.5
var _sheet_dir := Vector3(0.5, 0.45, -0.74).normalized()
var _puddle_sync_acc := 0.0

const WET_TEXTURES := [
	"asphalt.png", "sidewalk.png", "pavers.png", "shingles_teal.png",
	"canopy.png", "awning_cyan.png", "awning_pink.png", "quay_steel.png", "diamond_plate.png",
]
const WET_SURFACE := &"storm_wet_surface"
## Builder-authored leaf materials; RetroScreen copies it onto the PS1 copy.
const WIND_FOLIAGE := &"wind_foliage"

const SHADOW_FLASH_DURATION := 0.16


func _ready() -> void:
	if Net.dedicated or DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_shelter_query.collide_with_areas = true
	_shelter_query.collide_with_bodies = false
	_shelter_query.collision_mask = 1 << 3
	_build_rain()


## Called by LightningFX with the strike's world position and comfort-scaled strength.
func trigger_lightning(world_pos: Vector3, strength: float) -> void:
	var s := clampf(strength, 0.0, 1.2)
	flash = maxf(flash, s)
	_flash_origin = world_pos
	_flash_peak = maxf(_flash_peak, s)
	_shadow_flash_age = 0.0


func _process(delta: float) -> void:
	_sky_clock += delta
	flash = maxf(flash - flash_fade * delta, 0.0)
	if flash <= 0.001:
		_flash_peak = 0.0
	# Smoothstep: a quick bright peak that eases out instead of snapping off.
	var glow := flash * flash * (3.0 - 2.0 * flash)

	var intensity := WeatherManager.storm_intensity
	var phase := WeatherManager.phase
	var target_clearing := 1.0 if phase == WeatherManager.Phase.CLEARING else 0.0
	_clearing_blend = move_toward(_clearing_blend, target_clearing, delta * 1.15)

	_update_wet_surfaces(intensity)
	_update_wind(intensity, delta)
	# 0 at Downpour and below, 1 at the full Acid Storm.
	var acid := clampf((intensity - 0.7) / 0.3, 0.0, 1.0)
	var storm_t := clampf(intensity / 0.7, 0.0, 1.0)

	# Occasional subtle distant sheet lightning inside storm clouds on desktop.
	if _sky_material:
		_sheet_flash = maxf(_sheet_flash - delta * 3.4, 0.0)
		if intensity >= 0.45 and Settings.flash_scale() > 0.3:
			_sheet_timer -= delta
			if _sheet_timer <= 0.0:
				_sheet_timer = lerpf(4.8, 2.2, acid) * randf_range(0.7, 1.35)
				_sheet_flash = randf_range(0.32, 0.65) * Settings.flash_scale()
				var ang := randf() * TAU
				_sheet_dir = Vector3(cos(ang), randf_range(0.28, 0.58), sin(ang)).normalized()

	var camera := get_viewport().get_camera_3d()
	var cam_pos := camera.global_position if camera else Vector3.ZERO
	if camera:
		var rain_position := cam_pos + Vector3.UP * spawn_height
		if _web_rain:
			if _warming_rain:
				rain_position = cam_pos - camera.global_basis.z * 6.0 + Vector3.UP
			_web_rain.global_position = rain_position
		else:
			_rain.global_position = rain_position
			_near_rain.global_position = cam_pos + Vector3.UP * 8.5
			# Only rerender the heightfield when the camera moves to another cell.
			_collision.global_position = cam_pos.snapped(Vector3.ONE * 4.0)
			if _mist_sheet:
				_mist_sheet.global_position = Vector3(cam_pos.x, cam_pos.y + 4.5, cam_pos.z)

	var flare_cover := camera and preload("res://weapons/projectile.gd").protects(cam_pos, get_tree())
	var rain_intensity := intensity * (0.25 if flare_cover else 1.0)
	var color := rain_color.lerp(acid_color, acid)

	if _web_rain:
		# Keep rain pouring visibly outside while cutting a dry hole over the
		# shelter the local player stands under.
		var player := get_tree().get_first_node_in_group("local_player") as Player
		color.a *= rain_intensity
		_web_rain.emitting = intensity > 0.01 or _warming_rain
		_web_rain_material.set_shader_parameter("rain_color", color)
		_update_web_shelter_hole(player)
	else:
		var emitting := intensity > 0.01 or _warming_rain
		var wind_gust := intensity * (0.65 + 0.35 * sin(_wind_clock * 1.35))
		var slant_x := 0.07 + 0.16 * wind_gust
		var slant_z := 0.03 + 0.06 * sin(_wind_clock * 0.7) * wind_gust
		_rain_process.direction = Vector3(slant_x, -1.0, slant_z).normalized()
		_near_rain_process.direction = Vector3(slant_x * 1.15, -1.0, slant_z).normalized()

		_rain.amount_ratio = maxf(rain_intensity, 0.03 if _warming_rain else 0.0)
		_rain.emitting = emitting
		_rain_material.set_shader_parameter("rain_color", color)
		_rain_material.set_shader_parameter("lightning_boost", glow * 1.2)

		var near_color := color
		near_color.a = clampf(color.a * 0.55, 0.0, 0.34)
		_near_rain.amount_ratio = maxf(rain_intensity, 0.05 if _warming_rain else 0.0)
		_near_rain.emitting = emitting
		_near_rain_material.set_shader_parameter("rain_color", near_color)
		_near_rain_material.set_shader_parameter("lightning_boost", glow * 1.1)

		if _splash_material:
			# Cold translucent rain-silver with faint acidic tint in Drizzle/Downpour;
			# shifts to sharper eerie luminescent yellow-green sizzling mist in Acid Storm.
			var sp_downpour := Color(0.62, 0.80, 0.70, lerpf(0.36, 0.60, storm_t))
			var sp_acid := Color(0.64, 1.0, 0.34, 0.74)
			var sp_col := sp_downpour.lerp(sp_acid, acid)
			_splash_material.set_shader_parameter("splash_color", sp_col)
			_splash_material.set_shader_parameter("acid_amount", acid)
			_splash_material.set_shader_parameter("lightning_boost", glow)

		if _mist_sheet and _mist_material:
			var mist_i := clampf((rain_intensity - 0.12) / 0.88, 0.0, 1.0)
			_mist_sheet.visible = mist_i > 0.01 or _warming_rain
			if _mist_sheet.visible:
				var mist_col := Color(0.24, 0.36, 0.32, 0.24).lerp(Color(0.26, 0.58, 0.20, 0.32), acid)
				_mist_material.set_shader_parameter("sheet_color", mist_col)
				_mist_material.set_shader_parameter("intensity", 0.02 if _warming_rain and mist_i <= 0.01 else mist_i)
				_mist_material.set_shader_parameter("wind_slant", slant_x)
				_mist_material.set_shader_parameter("lightning_boost", glow)
				_mist_material.set_shader_parameter("clock", _sky_clock)

	var blackout := WeatherManager.wave_modifier() == WeatherManager.WavePlan.BLACKOUT and WeatherManager.is_storm_active()
	var darken := 0.60 if blackout else 1.0

	# Phase-graded atmospheric colors (cold blue Calm -> moody acid-slate Downpour -> toxic Acid Storm -> warm Clearing).
	var calm_fog := fog_color
	var downpour_fog := fog_color.lerp(storm_fog_tint, storm_fog_tint_amount)
	var clearing_fog := Color(0.34, 0.23, 0.28)
	var active_fog := calm_fog.lerp(downpour_fog, storm_t).lerp(acid_fog_color, acid)
	active_fog = active_fog.lerp(clearing_fog, _clearing_blend * (1.0 - storm_t * 0.65))

	# Sky dome colors (desktop shader sky).
	var zenith_col := Color(0.024, 0.036, 0.105).lerp(Color(0.03, 0.055, 0.065), storm_t).lerp(Color(0.025, 0.09, 0.03), acid)
	zenith_col = zenith_col.lerp(Color(0.055, 0.045, 0.12), _clearing_blend)
	var horizon_col := _district_horizon_calm().lerp(Color(0.14, 0.22, 0.20), storm_t).lerp(Color(0.16, 0.36, 0.12), acid)
	horizon_col = horizon_col.lerp(Color(0.56, 0.31, 0.28), _clearing_blend * 0.85)
	var cloud_dark := Color(0.04, 0.05, 0.11).lerp(Color(0.035, 0.055, 0.05), storm_t).lerp(Color(0.03, 0.085, 0.025), acid)
	var cloud_belly := Color(0.18, 0.18, 0.30).lerp(Color(0.17, 0.26, 0.21), storm_t).lerp(Color(0.20, 0.44, 0.14), acid)
	cloud_belly = cloud_belly.lerp(Color(0.46, 0.28, 0.26), _clearing_blend * 0.8)

	if _sky_material:
		_sky_material.set_shader_parameter("zenith_color", zenith_col)
		_sky_material.set_shader_parameter("horizon_color", horizon_col)
		_sky_material.set_shader_parameter("cloud_dark_color", cloud_dark)
		_sky_material.set_shader_parameter("cloud_belly_color", cloud_belly)
		_sky_material.set_shader_parameter("storm_intensity", intensity)
		_sky_material.set_shader_parameter("clearing_amount", _clearing_blend)
		_sky_material.set_shader_parameter("acid_amount", acid)
		_sky_material.set_shader_parameter("cloud_clock", _sky_clock)
		_sky_material.set_shader_parameter("lightning_flash", glow * 1.35)
		var l_dir := (_flash_origin + Vector3.UP * 38.0 - cam_pos).normalized()
		l_dir.y = maxf(l_dir.y, 0.24)
		_sky_material.set_shader_parameter("lightning_dir", l_dir.normalized())
		_sky_material.set_shader_parameter("sheet_flash", _sheet_flash)
		_sky_material.set_shader_parameter("sheet_dir", _sheet_dir)

	if _environment:
		# Never toggle fog_enabled or volumetric_fog_enabled at runtime: vary density only.
		var fog := _sample_fog(intensity)
		if blackout:
			fog = fog * 1.35 + minf(intensity, 0.3) * 0.032
		_environment.fog_density = fog * (0.62 if flare_cover else 1.0) * (1.0 - glow * 0.35)
		_environment.fog_light_color = active_fog.lerp(Color(0.52, 0.74, 0.90), glow * 0.14)
		_environment.fog_light_energy = lerpf(0.95, 1.08, acid) + glow * 0.10

		if not _web_rain:
			# Volumetric fog: subtle atmospheric depth in Calm, crisp streetlamp shafts in Downpour/Acid Storm.
			var vfog := lerpf(0.007, 0.028, storm_t)
			vfog = lerpf(vfog, 0.036, acid)
			vfog = lerpf(vfog, 0.012, _clearing_blend * (1.0 - storm_t * 0.5))
			if blackout:
				vfog *= 1.35
			if flare_cover:
				vfog *= 0.52
			_environment.volumetric_fog_density = vfog * (1.0 - glow * 0.32)
			var v_albedo := Color(0.54, 0.64, 0.80).lerp(Color(0.58, 0.78, 0.60), storm_t).lerp(Color(0.52, 0.90, 0.38), acid)
			v_albedo = v_albedo.lerp(Color(0.88, 0.70, 0.58), _clearing_blend * 0.7)
			_environment.volumetric_fog_albedo = v_albedo
			var v_emit := active_fog * lerpf(0.06, 0.13, storm_t + acid * 0.45)
			v_emit = v_emit.lerp(Color(0.20, 0.34, 0.48), glow * 0.14)
			_environment.volumetric_fog_emission = v_emit

			# Per-phase subtle color grading (keeps silhouettes & shadows crisp and readable through 240p VHS).
			_environment.adjustment_brightness = lerpf(1.03, 1.01, storm_t) + _clearing_blend * 0.03 + glow * 0.02
			_environment.adjustment_contrast = lerpf(1.04, 1.05, storm_t) + acid * 0.02
			_environment.adjustment_saturation = lerpf(1.08, 1.05, storm_t) + acid * 0.09 + _clearing_blend * 0.06

			# Ambient color shifts cleanly across storm phases while keeping shadow detail readable.
			var calm_amb := _base_ambient_color.lerp(Color(0.42, 0.54, 0.76), 0.48)
			var down_amb := Color(0.40, 0.52, 0.48)
			var acid_amb := Color(0.36, 0.64, 0.32)
			var clear_amb := Color(0.68, 0.52, 0.48)
			var amb := calm_amb.lerp(down_amb, storm_t).lerp(acid_amb, acid)
			amb = amb.lerp(clear_amb, _clearing_blend * 0.85)
			_environment.ambient_light_color = amb.lerp(Color(0.68, 0.86, 1.0), glow * 0.22)

		var amb_base := _base_ambient_energy if _web_rain else maxf(_base_ambient_energy, 0.88)
		_environment.background_energy_multiplier = lerpf(_base_sky_energy, min_sky_energy, storm_t) * darken + glow * flash_sky
		_environment.ambient_light_energy = amb_base * (lerpf(0.98, 0.88, storm_t) * lerpf(1.0, darken, minf(intensity / 0.3, 1.0)) + _clearing_blend * 0.12 + glow * flash_ambient)

	# Update streetlamp volumetric shaft cones (desktop only).
	if not _shaft_materials.is_empty():
		var shaft_boost := lerpf(0.45, 1.08, storm_t) + acid * 0.12 + _clearing_blend * 0.10
		if blackout:
			shaft_boost *= 0.22
		for mat in _shaft_materials:
			mat.set_shader_parameter("storm_boost", shaft_boost)
			mat.set_shader_parameter("clock", _sky_clock)

	# Directional light (moonlight/sun) + brief shadow-casting directional lightning flash.
	if _sun:
		_update_sun_and_lightning(delta, storm_t, acid, darken, glow, cam_pos)

	# Feed sky reflection tint & lightning flash into desktop puddle shaders.
	if not _puddles.is_empty():
		_puddle_sync_acc += delta
		if glow > 0.01 or _puddle_sync_acc >= 0.15:
			_puddle_sync_acc = 0.0
			var refl_sky := horizon_col.lerp(cloud_belly, 0.45)
			for p in _puddles:
				if is_instance_valid(p):
					p.update_atmosphere(refl_sky, _moon_dir, glow)


func _update_sun_and_lightning(delta: float, storm_t: float, acid: float, darken: float, glow: float, cam_pos: Vector3) -> void:
	# Base per-phase moonlight / clearing light.
	var calm_sun := _base_sun_color.lerp(Color(0.64, 0.78, 1.0), 0.58)
	var down_sun := Color(0.50, 0.70, 0.56)
	var acid_sun := Color(0.56, 0.96, 0.38)
	var clear_sun := Color(1.0, 0.72, 0.48)
	var phase_sun := calm_sun.lerp(down_sun, storm_t).lerp(acid_sun, acid)
	phase_sun = phase_sun.lerp(clear_sun, _clearing_blend * 0.85)
	var base_energy := lerpf(_base_sun_energy * 0.94, min_sun_energy, storm_t) * darken + _clearing_blend * 0.22

	if not _web_rain and _shadow_flash_age < SHADOW_FLASH_DURATION and _flash_peak > 0.15:
		_shadow_flash_age += delta
		# Double-stroke lightning envelope: stark first strike, split-second dip, second return stroke.
		var stroke := 1.0
		if _shadow_flash_age < 0.055:
			stroke = 1.0 - (_shadow_flash_age / 0.055) * 0.25
		elif _shadow_flash_age < 0.09:
			stroke = 0.22
		else:
			stroke = clampf(1.0 - (_shadow_flash_age - 0.09) / (SHADOW_FLASH_DURATION - 0.09), 0.0, 1.0)
		var strike_top := _flash_origin + Vector3.UP * 42.0
		var focus := Vector3(cam_pos.x, 0.0, cam_pos.z)
		var light_dir := (focus - strike_top)
		if light_dir.length_squared() < 1.0:
			light_dir = Vector3(0.25, -1.0, 0.25)
		light_dir = light_dir.normalized()
		# Ensure a steep enough downward angle for crisp long street shadows.
		light_dir.y = minf(light_dir.y, -0.45)
		light_dir = light_dir.normalized()
		var up_ref := Vector3.UP if absf(light_dir.y) < 0.98 else Vector3.FORWARD
		_sun.global_basis = Basis.looking_at(light_dir, up_ref)
		_sun_overridden = true
		_sun.light_color = Color(0.76, 0.94, 1.0).lerp(Color(0.78, 1.0, 0.76), acid * 0.35)
		_sun.light_energy = base_energy + stroke * _flash_peak * 1.85
	else:
		if _sun_overridden:
			_sun.global_basis = _base_sun_basis
			_sun_overridden = false
		_sun.light_color = phase_sun.lerp(Color(0.76, 0.94, 1.0), glow * 0.65)
		_sun.light_energy = base_energy + glow * flash_sun


func _district_horizon_calm() -> Color:
	match _map_id:
		"harbor":
			return Color(0.14, 0.22, 0.34)
		"maple_hollow":
			return Color(0.15, 0.17, 0.30)
		_:
			return Color(0.24, 0.16, 0.32)


func warm_rain(value: bool) -> void:
	_warming_rain = value


static func is_wet_surface(material: StandardMaterial3D) -> bool:
	return material.has_meta(WET_SURFACE) or material.resource_name == "roof" or (
		material.albedo_texture != null and material.albedo_texture.resource_path.get_file() in WET_TEXTURES)


func _collect_surface(material: Material) -> void:
	if material is ShaderMaterial and material.has_meta(WIND_FOLIAGE) and not OS.has_feature("web") and not _wind_materials.has(material):
		_wind_materials.append(material)
	if material == null or _wet_materials.has(material):
		return
	if material is StandardMaterial3D and is_wet_surface(material):
		_wet_materials[material] = Vector3(material.roughness, material.metallic_specular, 0.0)
		_wet_colors[material] = material.albedo_color
	elif material is ShaderMaterial and material.has_meta(WET_SURFACE):
		_wet_materials[material] = Vector3.ZERO


func refresh_wet_surfaces(level: Node3D) -> void:
	if Net.dedicated or DisplayServer.get_name() == "headless" or level == null:
		return
	_update_wet_surfaces(0.0)
	_wet_materials.clear()
	_wet_colors.clear()
	_wind_materials.clear()
	_collect_surface_finish(level)


func _collect_surface_finish(level: Node3D) -> void:
	for node in level.find_children("*", "GeometryInstance3D", true, false):
		if node is MeshInstance3D and node.mesh:
			for i in node.mesh.get_surface_count():
				_collect_surface(node.get_active_material(i))
		elif node is CSGPrimitive3D:
			_collect_surface(node.material)
	_wetness = -1.0


func _update_wet_surfaces(intensity: float) -> void:
	# Quantize while ramping. At a steady intensity neither renderer has to
	# resend material data, even when the map has hundreds of wet surfaces.
	var wet := snappedf(intensity, 0.025)
	if is_equal_approx(wet, _wetness):
		return
	_wetness = wet
	for material in _wet_materials:
		if material is ShaderMaterial:
			material.set_shader_parameter("wetness", wet)
		else:
			var dry: Vector3 = _wet_materials[material]
			var tint: Color = _wet_colors[material]
			material.albedo_color = tint.darkened(wet * 0.24)
			material.roughness = lerpf(dry.x, 0.22, wet)
			material.metallic_specular = lerpf(dry.y, 0.58, wet)


func _exit_tree() -> void:
	_update_wet_surfaces(0.0)


func _update_wind(intensity: float, delta: float) -> void:
	if (_wind_props.is_empty() and _wind_materials.is_empty()) or (intensity <= 0.0 and not _wind_was_active):
		return
	_wind_clock += delta
	_wind_was_active = intensity > 0.0
	# Only authored visual roots move. Their trunks/posts, world collision and
	# navigation stay in place. A common gust with phase offsets avoids lockstep.
	var gust := intensity * (0.6 + 0.4 * sin(_wind_clock * 1.35))
	for i in _wind_props.size():
		var phase := _wind_clock * 2.8 + i * 1.73
		var node := _wind_props[i]
		node.basis = Basis.from_euler(Vector3(sin(phase) * gust * 0.026, 0.0,
			(sin(phase * 0.8) + 0.45) * gust * 0.045)) * _wind_rest[i]
	# Merged forest leaves bend in the PS1 vertex shader instead.
	for material in _wind_materials:
		material.set_shader_parameter("wind", gust)
		material.set_shader_parameter("wind_time", _wind_clock)


func _update_web_shelter_hole(player: Player) -> void:
	if player == null or not player.sheltered:
		_web_rain_material.set_shader_parameter("hole_active", 0.0)
		return
	var hole_min := player.global_position + Vector3(-3.4, -2.0, -3.4)
	var hole_max := player.global_position + Vector3(3.4, 4.5, 3.4)
	var space := get_world_3d().direct_space_state
	_shelter_query.position = player.head.global_position
	var hits := space.intersect_point(_shelter_query, 1)
	if not hits.is_empty():
		var area := hits[0].collider as Area3D
		if area:
			for child in area.get_children():
				if child is CollisionShape3D and child.shape:
					var ext := Vector3(3.4, 2.5, 3.4)
					if child.shape is BoxShape3D:
						ext = (child.shape as BoxShape3D).size * 0.5
					elif child.shape is CylinderShape3D:
						var cyl := child.shape as CylinderShape3D
						ext = Vector3(cyl.radius, cyl.height * 0.5, cyl.radius)
					var c: Vector3 = (child as Node3D).global_position
					# Transform box corners to world AABB so rotated shelters match too.
					var b: Basis = (child as Node3D).global_basis
					var wx := absf(b.x.x) * ext.x + absf(b.y.x) * ext.y + absf(b.z.x) * ext.z
					var wy := absf(b.x.y) * ext.x + absf(b.y.y) * ext.y + absf(b.z.y) * ext.z
					var wz := absf(b.x.z) * ext.x + absf(b.y.z) * ext.y + absf(b.z.z) * ext.z
					hole_min = Vector3(c.x - wx, c.y - wy - 1.5, c.z - wz)
					hole_max = Vector3(c.x + wx, c.y + wy + 0.5, c.z + wz)
					break
	_web_rain_material.set_shader_parameter("hole_active", 1.0)
	_web_rain_material.set_shader_parameter("hole_min", hole_min)
	_web_rain_material.set_shader_parameter("hole_max", hole_max)


func _build_rain() -> void:
	if OS.has_feature("web"):
		_build_web_rain()
		return

	# Layer 3 (built first so _rain can point sub_emitter at it):
	# GPU-driven rooftop/awning/ground collision splashes.
	_splash_material = ShaderMaterial.new()
	_splash_material.shader = RAIN_SPLASH_SHADER
	var splash_quad := QuadMesh.new()
	splash_quad.size = Vector2(0.42, 0.34)
	splash_quad.material = _splash_material

	var splash_proc := ParticleProcessMaterial.new()
	splash_proc.direction = Vector3.UP
	splash_proc.spread = 0.0
	splash_proc.initial_velocity_min = 0.0
	splash_proc.initial_velocity_max = 0.0
	splash_proc.gravity = Vector3.ZERO
	splash_proc.scale_min = 0.68
	splash_proc.scale_max = 1.22

	_splashes = GPUParticles3D.new()
	_splashes.name = "RainSplashes"
	_splashes.amount = 1600
	_splashes.lifetime = 0.24
	_splashes.local_coords = false
	_splashes.emitting = false
	_splashes.visibility_aabb = AABB(Vector3(-area_size, -25.0, -area_size), Vector3(area_size * 2.0, 55.0, area_size * 2.0))
	_splashes.process_material = splash_proc
	_splashes.draw_pass_1 = splash_quad
	_splashes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_splashes)

	# Layer 1: Core storm rain volume with velocity-aligned tapered streaks.
	_rain_material = ShaderMaterial.new()
	_rain_material.shader = RAIN_STREAK_SHADER
	_rain_material.set_shader_parameter("rain_color", rain_color)
	_rain_material.set_shader_parameter("near_fade_start", 1.2)
	_rain_material.set_shader_parameter("near_fade_end", 2.8)

	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.030, 0.82)
	mesh.material = _rain_material

	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = max_drops
	_rain.lifetime = (spawn_height + 10.0) / fall_speed
	_rain.local_coords = false
	_rain.fixed_fps = 0
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain.visibility_aabb = AABB(Vector3(-area_size, -spawn_height - 20.0, -area_size), Vector3(area_size * 2.0, spawn_height + 30.0, area_size * 2.0))

	_rain_process = ParticleProcessMaterial.new()
	_rain_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_process.emission_box_extents = Vector3(area_size * 0.5, 1.5, area_size * 0.5)
	_rain_process.direction = Vector3(0.08, -1.0, 0.02).normalized()
	_rain_process.spread = 2.2
	_rain_process.initial_velocity_min = fall_speed * 0.88
	_rain_process.initial_velocity_max = fall_speed * 1.15
	_rain_process.gravity = Vector3.ZERO
	_rain_process.particle_flag_align_y = true
	_rain_process.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	_rain_process.sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_AT_COLLISION
	_rain_process.sub_emitter_amount_at_collision = 1
	_rain_process.sub_emitter_keep_velocity = false
	_rain.process_material = _rain_process
	_rain.collision_base_size = 0.06
	_rain.draw_pass_1 = mesh
	add_child(_rain)
	_rain.sub_emitter = _rain.get_path_to(_splashes)

	# Layer 2: Dense near-camera driving streaks for immediate storm parallax.
	_near_rain_material = ShaderMaterial.new()
	_near_rain_material.shader = RAIN_STREAK_SHADER
	_near_rain_material.set_shader_parameter("rain_color", rain_color)
	_near_rain_material.set_shader_parameter("near_fade_start", 1.6)
	_near_rain_material.set_shader_parameter("near_fade_end", 3.4)

	var near_mesh := QuadMesh.new()
	near_mesh.size = Vector2(0.015, 0.86)
	near_mesh.material = _near_rain_material

	_near_rain_process = ParticleProcessMaterial.new()
	_near_rain_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_near_rain_process.emission_box_extents = Vector3(5.5, 1.2, 5.5)
	_near_rain_process.direction = Vector3(0.10, -1.0, 0.02).normalized()
	_near_rain_process.spread = 2.8
	_near_rain_process.initial_velocity_min = fall_speed * 1.08
	_near_rain_process.initial_velocity_max = fall_speed * 1.32
	_near_rain_process.gravity = Vector3.ZERO
	_near_rain_process.particle_flag_align_y = true
	_near_rain_process.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT

	_near_rain = GPUParticles3D.new()
	_near_rain.name = "NearRain"
	_near_rain.amount = 1100
	_near_rain.lifetime = 0.55
	_near_rain.local_coords = false
	_near_rain.fixed_fps = 0
	_near_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_near_rain.visibility_aabb = AABB(Vector3(-12.0, -14.0, -12.0), Vector3(24.0, 26.0, 24.0))
	_near_rain.process_material = _near_rain_process
	_near_rain.collision_base_size = 0.05
	_near_rain.draw_pass_1 = near_mesh
	add_child(_near_rain)

	# Layer 4: Distant blowing rain-curtain / mist sheet cylinder around camera.
	_mist_material = ShaderMaterial.new()
	_mist_material.shader = RAIN_MIST_SHADER
	var cyl := CylinderMesh.new()
	cyl.top_radius = 25.0
	cyl.bottom_radius = 25.0
	cyl.height = 24.0
	cyl.radial_segments = 24
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	cyl.material = _mist_material

	_mist_sheet = MeshInstance3D.new()
	_mist_sheet.name = "RainMistSheet"
	_mist_sheet.mesh = cyl
	_mist_sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mist_sheet.visible = false
	add_child(_mist_sheet)

	# Heightfield around the camera so drops vanish (and splash!) on roofs, cars, and awnings.
	_collision = GPUParticlesCollisionHeightField3D.new()
	_collision.name = "RainCollision"
	_collision.size = Vector3(area_size, 60.0, area_size)
	_collision.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_512
	_collision.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	add_child(_collision)


func _build_web_rain() -> void:
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform vec4 rain_color : source_color = vec4(0.42, 0.92, 0.36, 0.42);
uniform float hole_active = 0.0;
uniform vec3 hole_min = vec3(0.0);
uniform vec3 hole_max = vec3(0.0);

varying vec3 world_pos;

void vertex() {
	// Fixed-Y billboard so streaks stay vertical while facing the camera.
	vec3 center = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 to_cam = normalize(vec3(INV_VIEW_MATRIX[3].x - center.x, 0.0, INV_VIEW_MATRIX[3].z - center.z));
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), to_cam));
	vec3 pos = center + right * VERTEX.x + vec3(0.0, VERTEX.y, 0.0);
	world_pos = pos;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(pos, 1.0);
}

void fragment() {
	if (hole_active > 0.5) {
		if (world_pos.x > hole_min.x && world_pos.x < hole_max.x &&
			world_pos.z > hole_min.z && world_pos.z < hole_max.z &&
			world_pos.y < hole_max.y) {
			discard;
		}
	}
	ALBEDO = rain_color.rgb;
	ALPHA = rain_color.a;
}"""
	_web_rain_material = ShaderMaterial.new()
	_web_rain_material.shader = shader
	_web_rain_material.set_shader_parameter("rain_color", rain_color)

	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.036, 0.78)
	mesh.material = _web_rain_material

	_web_rain = CPUParticles3D.new()
	_web_rain.name = "Rain"
	_web_rain.amount = mini(max_drops, 220)
	_web_rain.lifetime = (spawn_height + 10.0) / fall_speed
	_web_rain.fixed_fps = 24
	_web_rain.emitting = false
	_web_rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_web_rain.emission_box_extents = Vector3(area_size * 0.3, 1.0, area_size * 0.3)
	_web_rain.direction = Vector3(0.05, -1.0, 0.0)
	_web_rain.spread = 2.0
	_web_rain.initial_velocity_min = fall_speed * 0.9
	_web_rain.initial_velocity_max = fall_speed * 1.1
	_web_rain.gravity = Vector3.ZERO
	_web_rain.mesh = mesh
	add_child(_web_rain)


func configure_level(level: Node3D, map_id: String) -> void:
	if Net.dedicated or DisplayServer.get_name() == "headless":
		return
	_map_id = map_id
	_shaft_materials.clear()
	_puddles.clear()
	_wind_props.clear()
	_wind_rest.clear()
	_sky_material = null

	match map_id:
		"harbor":
			fog_color = Color(0.21, 0.29, 0.37)
			fog_density_curve = PackedFloat32Array([0.004, 0.011, 0.022, 0.030])
			min_sun_energy = 0.50
			_moon_dir = Vector3(0.45, 0.34, -0.82).normalized()
		"maple_hollow":
			fog_color = Color(0.16, 0.19, 0.28)
			fog_density_curve = PackedFloat32Array([0.0065, 0.013, 0.026, 0.034])
			min_sun_energy = 0.42
			_moon_dir = Vector3(-0.18, 0.34, -0.92).normalized()
		_:
			fog_color = Color(0.18, 0.16, 0.28)
			fog_density_curve = PackedFloat32Array([0.0038, 0.011, 0.025, 0.033])
			min_sun_energy = 0.34
			_moon_dir = Vector3(-0.78, 0.34, -0.52).normalized()

	for node in level.find_children("*", "WorldEnvironment", true, false):
		var world_env := node as WorldEnvironment
		if world_env.environment:
			_environment = world_env.environment.duplicate() as Environment
			world_env.environment = _environment
		break
	for node in level.find_children("*", "DirectionalLight3D", true, false):
		_sun = node
		break

	if _environment:
		_base_sky_energy = _environment.background_energy_multiplier
		_base_ambient_energy = _environment.ambient_light_energy
		_base_ambient_color = _environment.ambient_light_color
		_environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		_environment.fog_enabled = true
		_environment.fog_density = fog_density_curve[0]
		if _web_rain:
			_environment.glow_enabled = false
			_environment.ssao_enabled = false
			_environment.ssil_enabled = false
			_environment.sdfgi_enabled = false
			_environment.volumetric_fog_enabled = false
		else:
			# Moody procedural night storm sky (desktop Forward+ only).
			_sky_material = ShaderMaterial.new()
			_sky_material.shader = SKY_SHADER
			_sky_material.set_shader_parameter("moon_dir", _moon_dir)
			var storm_sky := Sky.new()
			storm_sky.sky_material = _sky_material
			storm_sky.radiance_size = Sky.RADIANCE_SIZE_64
			storm_sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
			_environment.background_mode = Environment.BG_SKY
			_environment.sky = storm_sky
			_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			_environment.ambient_light_sky_contribution = 0.45

			# Keep sky clouds & moon readable above the street mist.
			_environment.fog_sky_affect = 0.34 if map_id != "maple_hollow" else 0.40
			_environment.fog_height = 2.2
			_environment.fog_height_density = 0.032

			# Desktop volumetric fog: enabled once before tree entry; density varies per phase.
			_environment.volumetric_fog_enabled = true
			_environment.volumetric_fog_density = 0.007
			_environment.volumetric_fog_length = 48.0
			_environment.volumetric_fog_detail_spread = 1.5
			_environment.volumetric_fog_anisotropy = 0.62
			_environment.volumetric_fog_gi_inject = 0.45
			_environment.volumetric_fog_ambient_inject = 0.12
			_environment.volumetric_fog_sky_affect = 0.10
			_environment.volumetric_fog_temporal_reprojection_enabled = true
			_environment.volumetric_fog_temporal_reprojection_amount = 0.85

			# Cinema ACES tonemapping + tuned HDR glow + grounded SSAO + subtle color grading.
			_environment.tonemap_mode = Environment.TONE_MAPPER_ACES
			_environment.tonemap_exposure = 1.18
			_environment.tonemap_white = 4.5
			_environment.glow_enabled = true
			_environment.glow_normalized = true
			_environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
			_environment.glow_hdr_threshold = 0.98
			_environment.glow_hdr_scale = 1.60
			_environment.glow_intensity = 0.50
			_environment.glow_strength = 0.92
			_environment.glow_bloom = 0.05
			_environment.ssao_enabled = true
			_environment.ssao_radius = 1.30
			_environment.ssao_intensity = 1.35
			_environment.ssao_power = 1.45
			_environment.ssao_detail = 0.45
			_environment.ssao_light_affect = 0.20
			_environment.ssil_enabled = true
			_environment.ssil_radius = 3.2
			_environment.ssil_intensity = 0.34
			_environment.ssil_normal_rejection = 1.0
			_environment.adjustment_enabled = true
			_environment.adjustment_brightness = 1.02
			_environment.adjustment_contrast = 1.04
			_environment.adjustment_saturation = 1.08

	if _sun:
		_base_sun_energy = _sun.light_energy
		_base_sun_color = _sun.light_color
		_base_sun_basis = _sun.transform.basis
		if _web_rain:
			# Disable real-time sun shadow map on WebGL2: cuts full-scene geometry
			# draw calls in half while keeping directional lighting and fog intact.
			_base_sun_energy *= 0.75
			_sun.shadow_enabled = false
		else:
			_sun.light_volumetric_fog_energy = 0.35

	if _web_rain:
		# Aggressively fade distant streetlamps so WebGL2 forward shaders only
		# evaluate nearby lights.
		for light in level.find_children("*", "OmniLight3D", true, false):
			var omni := light as OmniLight3D
			if omni:
				omni.shadow_enabled = false
				omni.distance_fade_enabled = true
				omni.distance_fade_begin = 14.0
				omni.distance_fade_length = 6.0
		for node in level.find_children("*", "Node3D", true, false):
			if node.has_method("update_atmosphere"):
				_puddles.append(node)
	else:
		_enhance_streetlamps(level)
		for node in level.find_children("*", "Node3D", true, false):
			if node.is_in_group("wind_sway"):
				_wind_props.append(node)
				_wind_rest.append(node.basis)
			if node.has_method("update_atmosphere"):
				_puddles.append(node)

	# Run after RetroScreen converts the already attached map geometry.
	_collect_surface_finish.call_deferred(level)


## Desktop only: boost streetlamp volumetric fog scatter and add soft downward
## light-shaft cones so every sodium lamp carves beams through rain & mist.
func _enhance_streetlamps(level: Node3D) -> void:
	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.22
	cone_mesh.bottom_radius = 1.55
	cone_mesh.height = 1.0
	cone_mesh.radial_segments = 14
	cone_mesh.rings = 1
	cone_mesh.cap_top = false
	cone_mesh.cap_bottom = false

	var mats_by_color: Dictionary[String, ShaderMaterial] = {}
	for light in level.find_children("*", "OmniLight3D", true, false):
		var omni := light as OmniLight3D
		if omni == null:
			continue
		omni.light_volumetric_fog_energy = 2.15
		omni.light_energy *= 1.15
		var lamp_y := omni.position.y
		if lamp_y < 2.2:
			continue
		var col_key := omni.light_color.to_html(false)
		var mat: ShaderMaterial = mats_by_color.get(col_key)
		if mat == null:
			mat = ShaderMaterial.new()
			mat.shader = LIGHT_SHAFT_SHADER
			mat.set_shader_parameter("shaft_color", omni.light_color)
			mat.set_shader_parameter("shaft_energy", 0.18)
			mats_by_color[col_key] = mat
			_shaft_materials.append(mat)
		var shaft_h := clampf(lamp_y - 0.1, 2.2, 4.2)
		var shaft := MeshInstance3D.new()
		shaft.name = "LightShaft"
		shaft.mesh = cone_mesh
		shaft.material_override = mat
		shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shaft.position = Vector3(0.0, -shaft_h * 0.5, 0.0)
		shaft.scale = Vector3(1.0, shaft_h, 1.0)
		omni.add_child(shaft)


func _sample_fog(intensity: float) -> float:
	var stops := WeatherManager.STORM_INTENSITY
	for i in range(1, stops.size()):
		if intensity <= stops[i]:
			var t := inverse_lerp(stops[i - 1], stops[i], intensity)
			return lerpf(fog_density_curve[i - 1], fog_density_curve[i], t)
	return fog_density_curve[fog_density_curve.size() - 1]
