extends Node3D
## A spore glob on a ballistic arc. When it lands (or hits something) it leaves
## a SporeCloud. Spawned by the host; damage happens only on the host.

const SporeCloud := preload("res://enemies/mister/spore_cloud.gd")
const CLOUDBURST_CUE := preload("res://enemies/mister/cloudburst_cue.gdshader")
const BOSS_WARNING := preload("res://enemies/mister/boss_warning.gdshader")
const StormArt := preload("res://enemies/boss/fx/storm_art.gd")
const ACID_RADIUS := 3.0
const SPORE_RADIUS := 2.5
enum Warning { DEFAULT, DOWNBURST, CROSSWIND, SQUALL, RAIN_FRONT, POOL_RING }
const WARNING_COLORS := {
	Warning.DOWNBURST: Color("#ff8a55"),
	Warning.CROSSWIND: Color("#d0a1ff"),
	Warning.SQUALL: Color("#75edf0"),
	Warning.RAIN_FRONT: Color("#ffd069"),
	Warning.POOL_RING: Color("#f7a4bc"),
}

# The reliable salvo arrives in launch order. The three outer Downburst globs
# reuse the default acid flight time, so match their center shot and sequence.
static var _downburst_center: WeakRef
static var _cue_plane: PlaneMesh

var damage_per_second := 6.0
var source: Node = null
var acid := false
var cloudburst := false
var hazard_id := 0

var _velocity := Vector3.ZERO
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _age := 0.0
var _trail_left := 0.0
var _marker: MeshInstance3D
var _cue_material: ShaderMaterial
var _cue_duration := 0.0
var _downburst_origin := Vector3.INF
var _warning := Warning.DEFAULT
var _has_visuals := false
var _desktop_visuals := false


func _ready() -> void:
	add_to_group("enemy_hazards")
	_has_visuals = StormArt.visible_client()
	if not _has_visuals:
		return
	_desktop_visuals = StormArt.desktop()
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radial_segments = 12
	sphere.rings = 6
	sphere.radius = 0.2
	sphere.height = 0.4
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#ecfb5b") if acid else Color(0.5, 1.0, 0.3)
	material.emission_enabled = true
	material.emission = material.albedo_color
	sphere.material = material
	mesh.mesh = sphere
	add_child(mesh)


## Aim so the glob lands on `target` after `time` seconds.
func launch(from: Vector3, target: Vector3, time: float) -> void:
	global_position = from
	_velocity = (target - from) / time + Vector3.UP * 0.5 * _gravity * time
	if not _has_visuals:
		return
	_clear_marker()
	_warning = _read_warning(time)
	if cloudburst or (_desktop_visuals and _warning != Warning.DEFAULT):
		_make_impact_cue()
		return
	# Landing ring at the target so players can step out before it bursts.
	_marker = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.outer_radius = ACID_RADIUS if acid else SPORE_RADIUS
	torus.inner_radius = torus.outer_radius - .20
	torus.rings = 24
	torus.ring_segments = 4
	_marker.mesh = torus
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, .87, .22, .9) if acid else Color(0.7, 1.0, 0.3, 0.7)
	_marker.material_override = material
	get_parent().add_child(_marker)
	_marker.global_position = target + Vector3.UP * 0.06
	_marker.scale = Vector3.ONE * 0.3
	_marker.create_tween().tween_property(_marker, "scale", Vector3.ONE, time)


func _read_warning(flight: float) -> Warning:
	if cloudburst:
		return Warning.POOL_RING if is_equal_approx(flight, 1.55) else Warning.RAIN_FRONT
	# Core salvos share a damage value and have distinct flight times.
	# The local source is available in solo; native co-op clients have the
	# same launch arguments without a source node.
	if not _desktop_visuals or not is_equal_approx(damage_per_second, 13.0):
		return Warning.DEFAULT
	if is_instance_valid(source) and not source.is_in_group("boss"):
		return Warning.DEFAULT
	if is_equal_approx(flight, 1.15) and acid:
		_downburst_origin = global_position
		_downburst_center = weakref(self)
		return Warning.DOWNBURST
	if is_equal_approx(flight, 1.45):
		var center: Node3D = _downburst_center.get_ref() if _downburst_center else null
		if is_instance_valid(center) and center.get_parent() == get_parent() \
				and center.get("_downburst_origin") == global_position \
				and hazard_id > int(center.hazard_id) and hazard_id <= int(center.hazard_id) + 3:
			return Warning.DOWNBURST
		return Warning.DEFAULT
	if not acid or is_equal_approx(flight, 1.3) or is_equal_approx(flight, 1.55):
		return Warning.SQUALL
	if is_equal_approx(flight, 1.05) or is_equal_approx(flight, 1.23) \
			or is_equal_approx(flight, 1.41) or is_equal_approx(flight, 1.59):
		return Warning.CROSSWIND
	return Warning.DEFAULT


func _make_impact_cue() -> void:
	# Trace the same fixed-step arc against world geometry. The nominal aim can
	# sit over a curb, or the glob can strike a facade before reaching it.
	var space := get_world_3d().direct_space_state
	var point := global_position
	var velocity := _velocity
	# Hit-stop lasts a fraction of the flight. Predict the rest at normal
	# speed so a slow tick cannot multiply the ray count across the salvo.
	var dt := maxf(Engine.time_scale, 1.0) / Engine.physics_ticks_per_second
	var query := PhysicsRayQueryParameters3D.create(point, point, 1)
	while _cue_duration <= 5.0:
		_cue_duration += dt
		velocity.y -= _gravity * dt
		query.from = point
		query.to = point + velocity * dt
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			point = hit.position
			break
		if _cue_duration <= 5.0:
			point = query.to

	if _cue_plane == null:
		_cue_plane = PlaneMesh.new()
		_cue_plane.size = Vector2(2.0, 2.0)
	_cue_material = ShaderMaterial.new()
	_cue_material.shader = BOSS_WARNING if _desktop_visuals else CLOUDBURST_CUE
	if _desktop_visuals:
		_cue_material.set_shader_parameter("glyph", int(_warning))
		_cue_material.set_shader_parameter("warning_color", WARNING_COLORS[_warning])
	_marker = MeshInstance3D.new()
	_marker.mesh = _cue_plane
	var footprint := ACID_RADIUS if acid else SPORE_RADIUS
	_marker.scale = Vector3(footprint, 1.0, footprint)
	_marker.material_override = _cue_material
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(_marker)
	# A small stable offset keeps overlapping cues from z-fighting.
	var landing := _acid_floor(point) if acid else point
	var stagger := float(hazard_id % 8) * 0.004 if _desktop_visuals else 0.0
	_marker.global_position = landing + Vector3.UP * (0.11 + stagger)
	_update_impact_cue()


func _update_impact_cue() -> void:
	# The shrinking inner line gives the order of impact. Keep the full-size
	# footprint and hatch steady, and drop the moving line with reduced flash.
	var countdown := -1.0 if Settings.reduced_flash else lerpf(0.80, 0.12, clampf(_age / _cue_duration, 0.0, 1.0))
	_cue_material.set_shader_parameter("countdown", countdown)


func _physics_process(delta: float) -> void:
	if GameManager.victory_locked or GameManager.finished:
		_clear_marker()
		queue_free()
		return
	_age += delta
	if _cue_material:
		_update_impact_cue()
	_velocity.y -= _gravity * delta
	var step := _velocity * delta
	var query := PhysicsRayQueryParameters3D.create(global_position, global_position + step, 1 << 0)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() or _age > 5.0:
		_burst(hit.get("position", global_position))
		return
	# A Shield Dome stops globs at its shell: they splash off it harmlessly.
	if SporeCloud._in_dome(global_position + step, get_tree()) and not SporeCloud._in_dome(global_position, get_tree()):
		if _has_visuals:
			CombatFX.acid_shield_splash(global_position, -_velocity.normalized(), acid)
		Sound.play_at("spore_burst", global_position, -8.0)
		_clear_marker()
		queue_free()
		return
	global_position += step
	_trail_left -= delta
	if _trail_left <= 0.0 and _has_visuals:
		# Stagger trail spawns in large salvos to cap live puff geometry.
		_trail_left = 0.11 if _desktop_visuals and _warning != Warning.DEFAULT else 0.055
		var color := Color(0.54, 0.82, 0.18, 0.62) if acid else Color(0.38, 0.76, 0.24, 0.55)
		ShotFX.puff(get_parent(), global_position, color, 0.09, 0.30)


func _exit_tree() -> void:
	_clear_marker()


func _clear_marker() -> void:
	if is_instance_valid(_marker):
		_marker.hide()
		_marker.queue_free()
	_marker = null
	_cue_material = null


func _burst(at: Vector3) -> void:
	_clear_marker()
	if acid:
		at = _acid_floor(at)
	if _has_visuals:
		CombatFX.acid_burst(at, ACID_RADIUS if acid else SPORE_RADIUS, acid)
	Sound.play_at("smog_splash" if acid else "spore_burst", at)
	SporeCloud.spawn(get_parent(), at, acid, ACID_RADIUS if acid else 2.5, 6.0 if acid else 4.0, damage_per_second, source if is_instance_valid(source) else null, hazard_id)
	queue_free()


func _acid_floor(at: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * .16, at + Vector3.DOWN * 12.0, 1)
	var floor_hit := get_world_3d().direct_space_state.intersect_ray(query)
	return floor_hit.get("position", at)
