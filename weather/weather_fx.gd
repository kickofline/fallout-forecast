extends Node3D
## Local-only weather visuals driven by WeatherManager.storm_intensity & phase.
## Desktop (Forward+): storm sky, volumetric fog, ACES/glow/SSAO/SSIL, 4-layer GPU rain,
## directional lightning shadow burst, lamp shafts, wind sway & wet surfaces.
## Web (Compatibility): single-draw MultiMesh rain/splashes with shelter cutout, batched shafts,
## exponential fog only. NEVER toggles fog_enabled / volumetric_fog_enabled at runtime.

@export_group("Rain")
@export var max_drops := 6800
@export var area_size := 48.0
@export var spawn_height := 18.0
@export var fall_speed := 23.0
@export var rain_color := Color(0.42, 0.94, 0.36, 0.44)
@export var acid_color := Color(0.58, 1.0, 0.24, 0.58)
@export_group("Fog")
@export var fog_density_curve := PackedFloat32Array([0.0045, 0.012, 0.028, 0.036])
@export var fog_color := Color(0.16, 0.18, 0.30)
@export var acid_fog_color := Color(0.14, 0.30, 0.11)
@export var storm_fog_tint := Color(0.20, 0.30, 0.22)
@export_range(0.0, 1.0) var storm_fog_tint_amount := 0.55
@export_group("Light")
@export var min_sky_energy := 0.56
@export var min_sun_energy := 0.34
var flash := 0.0
@export var flash_fade := 2.6
@export var flash_sky := 0.52
@export var flash_ambient := 0.20
@export var flash_sun := 0.45

const SKY_SHADER := preload("res://weather/storm_sky.gdshader")
const RAIN_STREAK_SHADER := preload("res://weather/rain_streak.gdshader")
const RAIN_SPLASH_SHADER := preload("res://weather/rain_splash.gdshader")
const RAIN_MIST_SHADER := preload("res://weather/rain_mist.gdshader")
const RAIN_WEB_SHADER := preload("res://weather/rain_web.gdshader")
const RAIN_SPLASH_WEB_SHADER := preload("res://weather/rain_splash_web.gdshader")
const LIGHT_SHAFT_SHADER := preload("res://weather/light_shaft.gdshader")
const PuddleScript := preload("res://weather/puddle.gd")
const WET_TEXTURES: Array[String] = ["asphalt.png", "sidewalk.png", "pavers.png", "shingles_teal.png", "canopy.png", "awning_cyan.png", "awning_pink.png", "quay_steel.png", "diamond_plate.png"]
const WET_SURFACE := &"storm_wet_surface"
const WIND_FOLIAGE := &"wind_foliage"
const HUGE_AABB := AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))

const WEB_ENV: Dictionary[StringName, Variant] = {
	&"glow_enabled": false, &"ssao_enabled": false, &"ssil_enabled": false, &"sdfgi_enabled": false, &"volumetric_fog_enabled": false, &"adjustment_enabled": false,
}
const DESKTOP_ENV: Dictionary[StringName, Variant] = {
	&"volumetric_fog_enabled": true, &"volumetric_fog_density": 0.007, &"volumetric_fog_length": 48.0, &"volumetric_fog_detail_spread": 1.5, &"volumetric_fog_anisotropy": 0.62,
	&"volumetric_fog_gi_inject": 0.45, &"volumetric_fog_ambient_inject": 0.12, &"volumetric_fog_sky_affect": 0.10, &"volumetric_fog_temporal_reprojection_enabled": true, &"volumetric_fog_temporal_reprojection_amount": 0.85,
	&"glow_enabled": true, &"glow_normalized": true, &"glow_blend_mode": Environment.GLOW_BLEND_MODE_SCREEN, &"glow_hdr_threshold": 0.98, &"glow_hdr_scale": 1.60, &"glow_intensity": 0.50, &"glow_strength": 0.92, &"glow_bloom": 0.05,
	&"ssao_enabled": true, &"ssao_radius": 1.30, &"ssao_intensity": 1.35, &"ssao_power": 1.45, &"ssao_detail": 0.45, &"ssao_light_affect": 0.20,
	&"ssil_enabled": true, &"ssil_radius": 3.2, &"ssil_intensity": 0.34, &"ssil_normal_rejection": 1.0,
	&"adjustment_enabled": true, &"adjustment_brightness": 1.02, &"adjustment_contrast": 1.04, &"adjustment_saturation": 1.08,
}
const DISTRICT_FOG: Dictionary[String, Color] = {"harbor": Color(0.21, 0.29, 0.37), "maple_hollow": Color(0.16, 0.19, 0.28)}
const DISTRICT_CURVE := {"harbor": [0.004, 0.011, 0.022, 0.030], "maple_hollow": [0.0065, 0.013, 0.026, 0.034]}
const DISTRICT_SUN: Dictionary[String, float] = {"harbor": 0.50, "maple_hollow": 0.42}
const DISTRICT_MOON: Dictionary[String, Vector3] = {"harbor": Vector3(0.45, 0.34, -0.82), "maple_hollow": Vector3(-0.18, 0.34, -0.92)}
const DISTRICT_HORIZON: Dictionary[String, Color] = {"harbor": Color(0.14, 0.22, 0.34), "maple_hollow": Color(0.15, 0.17, 0.30)}

var _web_mode := false
var _rain: GPUParticles3D
var _near_rain: GPUParticles3D
var _mist_sheet: MeshInstance3D
var _web_rain_mm: MultiMeshInstance3D
var _web_splash_mm: MultiMeshInstance3D
var _rain_mat: ShaderMaterial
var _near_rain_mat: ShaderMaterial
var _splash_mat: ShaderMaterial
var _mist_mat: ShaderMaterial
var _web_rain_mat: ShaderMaterial
var _web_splash_mat: ShaderMaterial
var _rain_proc: ParticleProcessMaterial
var _near_rain_proc: ParticleProcessMaterial
var _collision: GPUParticlesCollisionHeightField3D
var _environment: Environment
var _sky_mat: ShaderMaterial
var _sun: DirectionalLight3D
var _base_energy := Vector3.ONE  # x:sky, y:ambient, z:sun
var _base_ambient_color := Color(0.45, 0.48, 0.65)
var _base_sun_color := Color(0.85, 0.80, 0.90)
var _base_sun_basis := Basis.IDENTITY
var _moon_dir := Vector3(-0.78, 0.34, -0.52).normalized()
var _horizon_calm := Color(0.24, 0.16, 0.32)
var _shelter_query := PhysicsPointQueryParameters3D.new()
var _wet_materials: Dictionary[Material, Vector3] = {}
var _wet_colors: Dictionary[Material, Color] = {}
var _wetness := -1.0
var _wind_props: Array[Node3D] = []
var _wind_rest: Array[Basis] = []
var _wind_materials: Array[ShaderMaterial] = []
var _shaft_materials: Array[ShaderMaterial] = []
var _puddles: Array[PuddleScript] = []
var _clocks := Vector4.ZERO  # x:wind, y:sky, z:clearing, w:blackout
var _flash_state := Vector4(0.0, 99.0, 0.0, 3.5)  # x:peak, y:shadow_age, z:sheet_flash, w:sheet_timer
var _flash_origin := Vector3(0.0, 0.0, -20.0)
var _sheet_dir := Vector3(0.5, 0.45, -0.74).normalized()
var _puddle_sync_acc := 0.0
var _wind_was_active := false
var _warming_rain := false
var _sun_overridden := false

static func _headless() -> bool: return Net.dedicated or DisplayServer.get_name() == "headless"
static func _shader(s: Shader, params: Dictionary[String, Variant] = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = s
	_uniforms(m, params)
	return m
static func _uniforms(m: ShaderMaterial, params: Dictionary[String, Variant]) -> void:
	for k: String in params: m.set_shader_parameter(k, params[k])
static func _grade(calm: Color, down: Color, acid_c: Color, clear_c: Color, st: float, ac: float, cl: float) -> Color:
	return calm.lerp(down, st).lerp(acid_c, ac).lerp(clear_c, cl)

func _ready() -> void:
	if _headless():
		set_process(false)
		return
	_web_mode = OS.has_feature("web") or WebMaterials.emulate_web_look() or RenderingServer.get_current_rendering_method() == "gl_compatibility"
	_shelter_query.collide_with_areas = true
	_shelter_query.collide_with_bodies = false
	_shelter_query.collision_mask = 1 << 3
	if _web_mode: _build_web_rain()
	else: _build_desktop_rain()
	_mist_mat = _shader(RAIN_MIST_SHADER)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 25.0
	cyl.bottom_radius = 25.0
	cyl.height = 24.0
	cyl.radial_segments = [24, 20][int(_web_mode)]
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	cyl.material = _mist_mat
	_mist_sheet = MeshInstance3D.new()
	_mist_sheet.name = "RainMistSheet"
	_mist_sheet.mesh = cyl
	_mist_sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mist_sheet.visible = false
	add_child(_mist_sheet)

func trigger_lightning(world_pos: Vector3, strength: float) -> void:
	var s := clampf(strength, 0.0, 1.2)
	flash = maxf(flash, s)
	_flash_origin = world_pos
	_flash_state.x = maxf(_flash_state.x, s)
	_flash_state.y = 0.0

func warm_rain(value: bool) -> void: _warming_rain = value

func _process(delta: float) -> void:
	_clocks.y += delta
	flash = maxf(flash - flash_fade * delta, 0.0)
	_flash_state.x *= float(flash > 0.001)
	var glow := flash * flash * (3.0 - 2.0 * flash)
	var intensity := WeatherManager.storm_intensity
	var acid := clampf((intensity - 0.7) / 0.3, 0.0, 1.0)
	var storm_t := clampf(intensity / 0.7, 0.0, 1.0)
	_clocks.z = move_toward(_clocks.z, float(WeatherManager.phase == WeatherManager.Phase.CLEARING), delta * 1.15)
	_clocks.w = move_toward(_clocks.w, float(WeatherManager.wave_modifier() == WeatherManager.WavePlan.BLACKOUT) * float(WeatherManager.is_storm_active()), delta * 1.15)
	_update_wet_surfaces(intensity)
	_update_wind(intensity, delta)
	var camera := get_viewport().get_camera_3d()
	var cam_pos := Vector3.ZERO
	var flare_cover := false
	if camera:
		cam_pos = camera.global_position
		flare_cover = WeaponProjectile.protects(cam_pos, get_tree())
	_tick_rain(cam_pos, camera != null, intensity, storm_t, acid, glow, flare_cover)
	var refl_sky := _tick_atmosphere(delta, cam_pos, intensity, storm_t, acid, glow, flare_cover)
	if _sun: _tick_sun(delta, storm_t, acid, lerpf(1.0, 0.60, _clocks.w), glow, cam_pos)
	_tick_shafts_and_puddles(delta, storm_t, acid, glow, refl_sky)

func _tick_rain(cam_pos: Vector3, has_cam: bool, intensity: float, storm_t: float, acid: float, glow: float, flare_cover: bool) -> void:
	if has_cam:
		_mist_sheet.global_position = Vector3(cam_pos.x, cam_pos.y + 4.5, cam_pos.z)
		if not _web_mode:
			_rain.global_position = cam_pos + Vector3.UP * spawn_height
			_near_rain.global_position = cam_pos + Vector3.UP * 8.5
			_collision.global_position = cam_pos.snapped(Vector3.ONE * 4.0)
	var rain_i := intensity * lerpf(1.0, 0.25, float(flare_cover))
	var emitting := (rain_i + float(_warming_rain)) > 0.0
	var opacity := maxf(float(_warming_rain), smoothstep(0.0, 0.12, intensity))
	var col := rain_color.lerp(acid_color, acid)
	var gust := intensity * (0.65 + 0.35 * sin(_clocks.x * 1.35))
	var slant_x := 0.07 + 0.16 * gust
	var slant_z := 0.03 + 0.06 * sin(_clocks.x * 0.7) * gust
	if _web_mode: _tick_web_rain(cam_pos, rain_i, emitting, opacity, col, slant_x, slant_z, storm_t, acid, glow)
	else: _tick_desktop_rain(rain_i, emitting, opacity, col, slant_x, slant_z, storm_t, acid, glow)
	var mist_i := maxf(clampf((rain_i - 0.12) / 0.88, 0.0, 1.0), 0.02 * float(_warming_rain))
	_mist_sheet.visible = mist_i > 0.01
	if _mist_sheet.visible:
		_uniforms(_mist_mat, {"sheet_color": Color(0.24, 0.36, 0.32, 0.24).lerp(Color(0.26, 0.58, 0.20, 0.32), acid), "intensity": mist_i, "wind_slant": slant_x, "lightning_boost": glow, "clock": _clocks.y})

func _tick_web_rain(cam_pos: Vector3, rain_i: float, emitting: bool, opacity: float, col: Color,
		slant_x: float, slant_z: float, storm_t: float, acid: float, glow: float) -> void:
	var player := get_tree().get_first_node_in_group("local_player") as Player
	var ratio := maxf(rain_i, 0.04 * float(_warming_rain))
	_web_rain_mm.visible = emitting
	_web_splash_mm.visible = emitting
	if emitting:
		var sp_col := Color(0.70, 0.88, 0.78, lerpf(0.46, 0.72, storm_t)).lerp(Color(0.68, 1.0, 0.38, 0.82), acid)
		sp_col.a *= opacity
		_uniforms(_web_rain_mat, {"rain_color": Color(col, clampf(col.a * 1.48, 0.0, 0.86) * opacity), "cam_pos": cam_pos, "wind_vel": Vector3(slant_x * fall_speed, -fall_speed, slant_z * fall_speed), "active_ratio": ratio, "lightning_boost": glow * 1.2, "clock": _clocks.y})
		_uniforms(_web_splash_mat, {"splash_color": sp_col, "cam_pos": cam_pos, "ground_y": (player.global_position.y + 0.04) if player else (cam_pos.y - 1.62), "active_ratio": ratio, "acid_amount": acid, "lightning_boost": glow, "clock": _clocks.y})
	_update_web_shelter_hole(player)

func _tick_desktop_rain(rain_i: float, emitting: bool, opacity: float, col: Color,
		slant_x: float, slant_z: float, storm_t: float, acid: float, glow: float) -> void:
	_rain_proc.direction = Vector3(slant_x, -1.0, slant_z).normalized()
	_near_rain_proc.direction = Vector3(slant_x * 1.15, -1.0, slant_z).normalized()
	_rain.amount_ratio = maxf(rain_i, 0.03 * float(_warming_rain))
	_rain.emitting = emitting
	_near_rain.amount_ratio = maxf(rain_i, 0.05 * float(_warming_rain))
	_near_rain.emitting = emitting
	_uniforms(_rain_mat, {"rain_color": Color(col, col.a * opacity), "lightning_boost": glow * 1.2})
	_uniforms(_near_rain_mat, {"rain_color": Color(col, clampf(col.a * 0.55, 0.0, 0.34) * opacity), "lightning_boost": glow * 1.1})
	var sp_col := Color(0.62, 0.80, 0.70, lerpf(0.36, 0.60, storm_t)).lerp(Color(0.64, 1.0, 0.34, 0.74), acid)
	sp_col.a *= opacity
	_uniforms(_splash_mat, {"splash_color": sp_col, "acid_amount": acid, "lightning_boost": glow})

func _tick_atmosphere(delta: float, cam_pos: Vector3, intensity: float, storm_t: float, acid: float, glow: float, flare_cover: bool) -> Color:
	var cl := _clocks.z
	var active_fog := _grade(fog_color, fog_color.lerp(storm_fog_tint, storm_fog_tint_amount), acid_fog_color, Color(0.34, 0.23, 0.28), storm_t, acid, cl * (1.0 - storm_t * 0.65))
	var zenith := _grade(Color(0.024, 0.036, 0.105), Color(0.03, 0.055, 0.065), Color(0.025, 0.09, 0.03), Color(0.055, 0.045, 0.12), storm_t, acid, cl)
	var horizon := _grade(_horizon_calm, Color(0.14, 0.22, 0.20), Color(0.16, 0.36, 0.12), Color(0.56, 0.31, 0.28), storm_t, acid, cl * 0.85)
	var cloud_dark := Color(0.04, 0.05, 0.11).lerp(Color(0.035, 0.055, 0.05), storm_t).lerp(Color(0.03, 0.085, 0.025), acid)
	var cloud_belly := _grade(Color(0.18, 0.18, 0.30), Color(0.17, 0.26, 0.21), Color(0.20, 0.44, 0.14), Color(0.46, 0.28, 0.26), storm_t, acid, cl * 0.8)
	if _sky_mat:
		_flash_state.z = maxf(_flash_state.z - delta * 3.4, 0.0)
		_flash_state.w -= delta * float(intensity >= 0.45) * float(Settings.flash_scale() > 0.3)
		if _flash_state.w <= 0.0:
			_flash_state.w = lerpf(4.8, 2.2, acid) * randf_range(0.7, 1.35)
			_flash_state.z = randf_range(0.32, 0.65) * Settings.flash_scale()
			var ang := randf() * TAU
			_sheet_dir = Vector3(cos(ang), randf_range(0.28, 0.58), sin(ang)).normalized()
		var l_dir := (_flash_origin + Vector3.UP * 38.0 - cam_pos).normalized()
		l_dir.y = maxf(l_dir.y, 0.24)
		_uniforms(_sky_mat, {
			"zenith_color": zenith, "horizon_color": horizon, "cloud_dark_color": cloud_dark, "cloud_belly_color": cloud_belly,
			"storm_intensity": intensity, "clearing_amount": cl, "acid_amount": acid, "cloud_clock": _clocks.y,
			"lightning_flash": glow * 1.35, "lightning_dir": l_dir.normalized(), "sheet_flash": _flash_state.z, "sheet_dir": _sheet_dir,
		})
	if _environment: _tick_environment(intensity, storm_t, acid, glow, flare_cover, active_fog)
	return horizon.lerp(cloud_belly, 0.45)

func _tick_environment(intensity: float, storm_t: float, acid: float, glow: float, flare_cover: bool, active_fog: Color) -> void:
	var cl := _clocks.z
	var bo := _clocks.w
	var darken := lerpf(1.0, 0.60, bo)
	var fog := (_sample_fog(intensity) * lerpf(1.0, 1.35, bo) + minf(intensity, 0.3) * 0.032 * bo) * lerpf(1.0, lerpf(1.02, 1.32, storm_t), float(_web_mode))
	_environment.fog_density = fog * lerpf(1.0, 0.62, float(flare_cover)) * (1.0 - glow * 0.35)
	_environment.fog_light_color = active_fog.lerp(Color(0.52, 0.74, 0.90), glow * 0.14)
	_environment.fog_light_energy = lerpf(0.95, 1.08, acid) + glow * 0.10
	if not _web_mode:
		var vfog := lerpf(lerpf(lerpf(0.007, 0.028, storm_t), 0.036, acid), 0.012, cl * (1.0 - storm_t * 0.5))
		_environment.volumetric_fog_density = vfog * lerpf(1.0, 1.35, bo) * lerpf(1.0, 0.52, float(flare_cover)) * (1.0 - glow * 0.32)
		_environment.volumetric_fog_albedo = _grade(Color(0.54, 0.64, 0.80), Color(0.58, 0.78, 0.60), Color(0.52, 0.90, 0.38), Color(0.88, 0.70, 0.58), storm_t, acid, cl * 0.7)
		_environment.volumetric_fog_emission = (active_fog * lerpf(0.06, 0.13, storm_t + acid * 0.45)).lerp(Color(0.20, 0.34, 0.48), glow * 0.14)
		_environment.adjustment_brightness = lerpf(1.03, 1.01, storm_t) + cl * 0.03 + glow * 0.02
		_environment.adjustment_contrast = lerpf(1.04, 1.05, storm_t) + acid * 0.02
		_environment.adjustment_saturation = lerpf(1.08, 1.05, storm_t) + acid * 0.09 + cl * 0.06
	var amb := _grade(_base_ambient_color.lerp(Color(0.42, 0.54, 0.76), 0.48), Color(0.40, 0.52, 0.48), Color(0.36, 0.64, 0.32), Color(0.68, 0.52, 0.48), storm_t, acid, cl * 0.85)
	_environment.ambient_light_color = amb.lerp(Color(0.68, 0.86, 1.0), glow * 0.22)
	_environment.background_energy_multiplier = lerpf(_base_energy.x, min_sky_energy, storm_t) * darken + glow * flash_sky
	_environment.ambient_light_energy = maxf(_base_energy.y, 0.88) * (lerpf(0.98, 0.88, storm_t) * lerpf(1.0, darken, minf(intensity / 0.3, 1.0)) + cl * 0.12 + glow * flash_ambient)

func _tick_shafts_and_puddles(delta: float, storm_t: float, acid: float, glow: float, refl_sky: Color) -> void:
	var boost := (lerpf(0.45, 1.08, storm_t) + acid * 0.12 + _clocks.z * 0.10) * lerpf(1.0, 0.22, _clocks.w)
	for mat: ShaderMaterial in _shaft_materials:
		mat.set_shader_parameter("storm_boost", boost)
		mat.set_shader_parameter("clock", _clocks.y)
	_puddle_sync_acc += delta
	if _puddles.is_empty(): return
	if int(glow > 0.01) + int(_puddle_sync_acc >= 0.15) == 0: return
	_puddle_sync_acc = 0.0
	for p: PuddleScript in _puddles:
		if is_instance_valid(p): p.update_atmosphere(refl_sky, _moon_dir, glow)

func _tick_sun(delta: float, storm_t: float, acid: float, darken: float, glow: float, cam_pos: Vector3) -> void:
	var phase_sun := _grade(_base_sun_color.lerp(Color(0.64, 0.78, 1.0), 0.58), Color(0.50, 0.70, 0.56), Color(0.56, 0.96, 0.38), Color(1.0, 0.72, 0.48), storm_t, acid, _clocks.z * 0.85)
	var base_energy := lerpf(_base_energy.z * 0.94, min_sun_energy, storm_t) * darken + _clocks.z * 0.22
	if int(_flash_state.y < 0.16) * int(_flash_state.x > 0.15) == 1:
		_flash_state.y += delta
		var age := _flash_state.y
		var stroke := lerpf(lerpf(clampf(1.0 - (age - 0.09) / 0.07, 0.0, 1.0), 0.22, float(age < 0.09)), 1.0 - (age / 0.055) * 0.25, float(age < 0.055))
		if not _web_mode:
			var ldir := Vector3(cam_pos.x, 0.0, cam_pos.z) - (_flash_origin + Vector3.UP * 42.0)
			ldir = ([Vector3(0.25, -1.0, 0.25), ldir][int(ldir.length_squared() >= 1.0)] as Vector3).normalized()
			ldir.y = minf(ldir.y, -0.45)
			ldir = ldir.normalized()
			_sun.global_basis = Basis.looking_at(ldir, [Vector3.FORWARD, Vector3.UP][int(absf(ldir.y) < 0.98)])
			_sun_overridden = true
		_sun.light_color = Color(0.76, 0.94, 1.0).lerp(Color(0.78, 1.0, 0.76), acid * 0.35)
		_sun.light_energy = base_energy + stroke * _flash_state.x * 1.85
		return
	if _sun_overridden:
		_sun.global_basis = _base_sun_basis
		_sun_overridden = false
	_sun.light_color = phase_sun.lerp(Color(0.76, 0.94, 1.0), glow * 0.65)
	_sun.light_energy = base_energy + glow * flash_sun

static func is_wet_surface(material: StandardMaterial3D) -> bool:
	return material.has_meta(WET_SURFACE) or material.resource_name == "roof" or (
		material.albedo_texture != null and material.albedo_texture.resource_path.get_file() in WET_TEXTURES)

func _collect_surface(material: Material) -> void:
	if material == null: return
	var sh := material as ShaderMaterial
	if sh != null:
		if int(sh.has_meta(WIND_FOLIAGE)) * int(not OS.has_feature("web")) * int(not _wind_materials.has(sh)) == 1:
			_wind_materials.append(sh)
		if sh.has_meta(WET_SURFACE): _wet_materials[sh] = Vector3.ZERO
		return
	var sm := material as StandardMaterial3D
	if sm != null and not _wet_materials.has(sm) and is_wet_surface(sm):
		_wet_materials[sm] = Vector3(sm.roughness, sm.metallic_specular, 0.0)
		_wet_colors[sm] = sm.albedo_color

func refresh_wet_surfaces(level: Node3D) -> void:
	if _headless() or level == null: return
	_update_wet_surfaces(0.0)
	_wet_materials.clear()
	_wet_colors.clear()
	_wind_materials.clear()
	_collect_surface_finish(level)

func _collect_surface_finish(level: Node3D) -> void:
	for node: Node in level.find_children("*", "GeometryInstance3D", true, false):
		if node is MeshInstance3D and (node as MeshInstance3D).mesh:
			var mi := node as MeshInstance3D
			for i: int in mi.mesh.get_surface_count(): _collect_surface(mi.get_active_material(i))
		elif node is CSGPrimitive3D: _collect_surface((node as CSGPrimitive3D).material)
	_wetness = -1.0

func _update_wet_surfaces(intensity: float) -> void:
	var wet := snappedf(intensity, 0.025)
	if is_equal_approx(wet, _wetness): return
	_wetness = wet
	var sheen := Color(0.016, 0.025, 0.028).lerp(Color(0.022, 0.040, 0.016), clampf((wet - 0.65) / 0.35, 0.0, 1.0)) * wet
	for mat: Material in _wet_materials:
		if mat is ShaderMaterial: (mat as ShaderMaterial).set_shader_parameter("wetness", wet)
		else:
			var m := mat as StandardMaterial3D
			var dry := _wet_materials[mat]
			m.albedo_color = _wet_colors[mat].darkened(wet * 0.32)
			m.roughness = lerpf(dry.x, 0.20, wet)
			m.metallic_specular = lerpf(dry.y, 0.62, wet)
			if m.has_meta(&"_web_emission_added"): m.emission = sheen

func _exit_tree() -> void: _update_wet_surfaces(0.0)

func _update_wind(intensity: float, delta: float) -> void:
	if (_wind_props.size() + _wind_materials.size()) * (int(intensity > 0.0) + int(_wind_was_active)) == 0: return
	_clocks.x += delta
	_wind_was_active = intensity > 0.0
	var gust := intensity * (0.6 + 0.4 * sin(_clocks.x * 1.35))
	for i: int in _wind_props.size():
		var ph := _clocks.x * 2.8 + i * 1.73
		_wind_props[i].basis = Basis.from_euler(Vector3(sin(ph) * gust * 0.026, 0.0, (sin(ph * 0.8) + 0.45) * gust * 0.045)) * _wind_rest[i]
	for mat: ShaderMaterial in _wind_materials:
		mat.set_shader_parameter("wind", gust)
		mat.set_shader_parameter("wind_time", _clocks.x)

func _update_web_shelter_hole(player: Player) -> void:
	if player == null or not player.sheltered:
		_web_rain_mat.set_shader_parameter("hole_active", 0.0)
		_web_splash_mat.set_shader_parameter("hole_active", 0.0)
		return
	var hmin := player.global_position + Vector3(-3.4, -2.0, -3.4)
	var hmax := player.global_position + Vector3(3.4, 4.5, 3.4)
	_shelter_query.position = player.head.global_position
	var hits := get_world_3d().direct_space_state.intersect_point(_shelter_query, 1)
	var area := hits[0].collider as Area3D if not hits.is_empty() else null
	if area != null:
		for child: Node in area.get_children():
			var cs := child as CollisionShape3D
			if cs == null or cs.shape == null: continue
			var ext := Vector3(3.4, 2.5, 3.4)
			if cs.shape is BoxShape3D: ext = (cs.shape as BoxShape3D).size * 0.5
			elif cs.shape is CylinderShape3D:
				var cy := cs.shape as CylinderShape3D
				ext = Vector3(cy.radius, cy.height * 0.5, cy.radius)
			var c := cs.global_position
			var b := cs.global_basis
			var w := Vector3(absf(b.x.x) * ext.x + absf(b.y.x) * ext.y + absf(b.z.x) * ext.z,
					absf(b.x.y) * ext.x + absf(b.y.y) * ext.y + absf(b.z.y) * ext.z,
					absf(b.x.z) * ext.x + absf(b.y.z) * ext.y + absf(b.z.z) * ext.z)
			hmin = c - w - Vector3(0, 1.5, 0)
			hmax = c + w + Vector3(0, 0.5, 0)
			break
	var hole: Dictionary[String, Variant] = {"hole_active": 1.0, "hole_min": hmin, "hole_max": hmax}
	_uniforms(_web_rain_mat, hole)
	_uniforms(_web_splash_mat, hole)

func _make_gpu_layer(label: String, count: int, life: float, quad_size: Vector2, mat: ShaderMaterial,
		proc: ParticleProcessMaterial, aabb: AABB, col_size := 0.0) -> GPUParticles3D:
	var q := QuadMesh.new()
	q.size = quad_size
	q.material = mat
	var p := GPUParticles3D.new()
	p.name = label
	p.amount = count
	p.lifetime = life
	p.local_coords = false
	p.fixed_fps = 0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = aabb
	p.process_material = proc
	p.draw_pass_1 = q
	p.collision_base_size = col_size
	add_child(p)
	return p

func _rain_proc_mat(ext: Vector3, dir: Vector3, spread: float, v_min: float, v_max: float, sub := false) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = ext
	pm.direction = dir.normalized()
	pm.spread = spread
	pm.initial_velocity_min = v_min
	pm.initial_velocity_max = v_max
	pm.gravity = Vector3.ZERO
	pm.particle_flag_align_y = true
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	if sub:
		pm.sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_AT_COLLISION
		pm.sub_emitter_amount_at_collision = 1
		pm.sub_emitter_keep_velocity = false
	return pm

func _build_desktop_rain() -> void:
	_splash_mat = _shader(RAIN_SPLASH_SHADER)
	var sp_proc := ParticleProcessMaterial.new()
	sp_proc.direction = Vector3.UP
	sp_proc.spread = 0.0
	sp_proc.initial_velocity_min = 0.0
	sp_proc.initial_velocity_max = 0.0
	sp_proc.gravity = Vector3.ZERO
	sp_proc.scale_min = 0.68
	sp_proc.scale_max = 1.22
	var splashes := _make_gpu_layer("RainSplashes", 1600, 0.24, Vector2(0.42, 0.34), _splash_mat, sp_proc, AABB(Vector3(-area_size, -25, -area_size), Vector3(area_size * 2, 55, area_size * 2)))
	splashes.emitting = false
	_rain_mat = _shader(RAIN_STREAK_SHADER, {"rain_color": rain_color, "near_fade_start": 1.2, "near_fade_end": 2.8})
	_rain_proc = _rain_proc_mat(Vector3(area_size * 0.5, 1.5, area_size * 0.5), Vector3(0.08, -1.0, 0.02), 2.2, fall_speed * 0.88, fall_speed * 1.15, true)
	_rain = _make_gpu_layer("Rain", max_drops, (spawn_height + 10.0) / fall_speed, Vector2(0.030, 0.82), _rain_mat, _rain_proc, AABB(Vector3(-area_size, -spawn_height - 20, -area_size), Vector3(area_size * 2, spawn_height + 30, area_size * 2)), 0.06)
	_rain.sub_emitter = _rain.get_path_to(splashes)
	_near_rain_mat = _shader(RAIN_STREAK_SHADER, {"rain_color": rain_color, "near_fade_start": 1.6, "near_fade_end": 3.4})
	_near_rain_proc = _rain_proc_mat(Vector3(5.5, 1.2, 5.5), Vector3(0.10, -1.0, 0.02), 2.8, fall_speed * 1.08, fall_speed * 1.32)
	_near_rain = _make_gpu_layer("NearRain", 1100, 0.55, Vector2(0.015, 0.86), _near_rain_mat, _near_rain_proc, AABB(Vector3(-12, -14, -12), Vector3(24, 26, 24)), 0.05)
	_collision = GPUParticlesCollisionHeightField3D.new()
	_collision.name = "RainCollision"
	_collision.size = Vector3(area_size, 60.0, area_size)
	_collision.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_512
	_collision.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	add_child(_collision)

func _make_web_mm(label: String, count: int, mat: ShaderMaterial, use_colors: bool) -> MultiMeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = use_colors
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = count
	mm.custom_aabb = HUGE_AABB
	var mmi := MultiMeshInstance3D.new()
	mmi.name = label
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.custom_aabb = HUGE_AABB
	mmi.visible = false
	add_child(mmi)
	return mmi

func _build_web_rain() -> void:
	_web_rain_mat = _shader(RAIN_WEB_SHADER, {"rain_color": rain_color})
	_web_rain_mm = _make_web_mm("WebRainStreaks", 2000, _web_rain_mat, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 198703
	var mm := _web_rain_mm.multimesh
	var cols: Array[Color] = [Color(15.5, 18.5, 0.048, 1.05), Color(6.5, 11.5, 0.026, 0.98)]
	for i: int in 2000:
		var near := i >= 1500
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		mm.set_instance_color(i, cols[int(near)])
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), lerpf(float(i) / 1500.0, float(i - 1500) / 500.0, float(near))))
	_web_splash_mat = _shader(RAIN_SPLASH_WEB_SHADER)
	_web_splash_mm = _make_web_mm("WebRainSplashes", 240, _web_splash_mat, false)
	var sp_mm := _web_splash_mm.multimesh
	for i: int in 240:
		sp_mm.set_instance_transform(i, Transform3D.IDENTITY)
		sp_mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), float(i) / 240.0))

func configure_level(level: Node3D, map_id: String) -> void:
	if _headless(): return
	_shaft_materials.clear()
	_puddles.clear()
	_wind_props.clear()
	_wind_rest.clear()
	_sky_mat = null
	fog_color = DISTRICT_FOG.get(map_id, Color(0.18, 0.16, 0.28))
	fog_density_curve = PackedFloat32Array(DISTRICT_CURVE.get(map_id, [0.0038, 0.011, 0.025, 0.033]))
	min_sun_energy = DISTRICT_SUN.get(map_id, 0.34)
	_moon_dir = DISTRICT_MOON.get(map_id, Vector3(-0.78, 0.34, -0.52)).normalized()
	_horizon_calm = DISTRICT_HORIZON.get(map_id, Color(0.24, 0.16, 0.32))
	var envs := level.find_children("*", "WorldEnvironment", true, false)
	if not envs.is_empty() and (envs[0] as WorldEnvironment).environment:
		var we := envs[0] as WorldEnvironment
		_environment = we.environment.duplicate() as Environment
		we.environment = _environment
		_setup_environment(map_id)
	var suns := level.find_children("*", "DirectionalLight3D", true, false)
	if not suns.is_empty():
		_sun = suns[0] as DirectionalLight3D
		_base_energy.z = _sun.light_energy
		_base_sun_color = _sun.light_color
		_base_sun_basis = _sun.transform.basis
		if _web_mode:
			_sun.shadow_enabled = false
			_base_energy.z *= 0.88
		else: _sun.light_volumetric_fog_energy = 0.35
	_enhance_streetlamps(level)
	for node: Node in level.find_children("*", "Node3D", true, false):
		if int(not _web_mode) * int(node.is_in_group("wind_sway")) == 1:
			var n3 := node as Node3D
			_wind_props.append(n3)
			_wind_rest.append(n3.basis)
		if node is PuddleScript: _puddles.append(node as PuddleScript)
	_collect_surface_finish.call_deferred(level)

func _setup_environment(map_id: String) -> void:
	_base_energy.x = _environment.background_energy_multiplier
	_base_energy.y = _environment.ambient_light_energy
	_base_ambient_color = _environment.ambient_light_color
	_environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_environment.fog_enabled = true
	_environment.fog_density = fog_density_curve[0]
	_sky_mat = _shader(SKY_SHADER, {"moon_dir": _moon_dir})
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = [Sky.RADIANCE_SIZE_64, Sky.RADIANCE_SIZE_32][int(_web_mode)]
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_sky_contribution = 0.45
	_environment.fog_sky_affect = lerpf(0.34, 0.40, float(map_id == "maple_hollow"))
	_environment.fog_height = 2.2
	_environment.fog_height_density = 0.032
	_environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	_environment.tonemap_exposure = lerpf(1.18, 1.05, float(_web_mode))
	_environment.tonemap_white = 4.5
	var props: Dictionary[StringName, Variant] = [DESKTOP_ENV, WEB_ENV][int(_web_mode)]
	for k: StringName in props: _environment.set(k, props[k])

func _enhance_streetlamps(level: Node3D) -> void:
	var cone := CylinderMesh.new()
	cone.top_radius = lerpf(0.22, 0.24, float(_web_mode))
	cone.bottom_radius = lerpf(1.55, 1.85, float(_web_mode))
	cone.height = 1.0
	cone.radial_segments = [14, 10][int(_web_mode)]
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	var mats: Dictionary[String, ShaderMaterial] = {}
	var tools: Dictionary[String, SurfaceTool] = {}
	var colors: Dictionary[String, Color] = {}
	for light: Node in level.find_children("*", "OmniLight3D", true, false):
		var omni := light as OmniLight3D
		if _web_mode:
			omni.shadow_enabled = false
			omni.light_energy *= 1.12
			omni.distance_fade_enabled = true
			omni.distance_fade_begin = 22.0
			omni.distance_fade_length = 10.0
		else:
			omni.light_volumetric_fog_energy = 2.15
			omni.light_energy *= 1.15
		if omni.position.y < 2.2: continue
		var h := clampf(omni.position.y - 0.1, 2.2, 4.2)
		var key := omni.light_color.to_html(false)
		if _web_mode:
			var xf := _rel_transform(omni, level)
			if not tools.has(key):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[key] = st
				colors[key] = omni.light_color
			tools[key].append_from(cone, 0, Transform3D(Basis.from_scale(Vector3(1.0, h, 1.0)), xf.origin + Vector3(0.0, -h * 0.5, 0.0)))
		else:
			if not mats.has(key):
				var m := _shader(LIGHT_SHAFT_SHADER, {"shaft_color": omni.light_color, "shaft_energy": 0.18})
				mats[key] = m
				_shaft_materials.append(m)
			var shaft := MeshInstance3D.new()
			shaft.name = "LightShaft"
			shaft.mesh = cone
			shaft.material_override = mats[key]
			shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			shaft.position = Vector3(0.0, -h * 0.5, 0.0)
			shaft.scale = Vector3(1.0, h, 1.0)
			omni.add_child(shaft)
	if not tools.is_empty(): _commit_web_shafts(level, tools, colors)

static func _rel_transform(node: Node3D, root: Node3D) -> Transform3D:
	var xf := node.transform
	var p := node.get_parent()
	while p and p != root:
		if p is Node3D: xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf

func _commit_web_shafts(level: Node3D, tools: Dictionary[String, SurfaceTool], colors: Dictionary[String, Color]) -> void:
	var holder := Node3D.new()
	holder.name = "WebLightShafts"
	level.add_child(holder)
	for key: String in tools:
		var mesh := tools[key].commit()
		if mesh == null or mesh.get_surface_count() == 0: continue
		var m := _shader(LIGHT_SHAFT_SHADER, {"shaft_color": colors[key], "shaft_energy": 0.34})
		_shaft_materials.append(m)
		var mi := MeshInstance3D.new()
		mi.name = "Shaft_" + key
		mi.mesh = mesh
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(mi)

func _sample_fog(intensity: float) -> float:
	var stops := WeatherManager.STORM_INTENSITY
	var i: int = 1 + int(intensity > stops[1]) + int(intensity > stops[2])
	return lerpf(fog_density_curve[i - 1], fog_density_curve[i], clampf(inverse_lerp(stops[i - 1], stops[i], intensity), 0.0, 1.0))
