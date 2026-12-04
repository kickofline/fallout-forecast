extends Area3D
## Damage cloud left by a Mister's spore, a Smog's acid glob, or the Spores
## mutation. Damages players standing in it, on the host only.
##
## Create clouds with SporeCloud.spawn(), not .new():
## - A cloud landing on top of a cloud of the same kind MERGES into it as a
##   compound pool or cloud (keeping each lobe's radius and center, refreshing
##   lifetime) instead of expanding or stacking damage.
## - A cloud landing under an active Shield Dome fizzles, and existing clouds
##   inside a fresh dome dissipate: the dome keeps acid and spores out.
## - A player takes damage from at most one cloud per tick, and none
##   while under a dome.

const MAX_LOBES := 8
const CIRCLE_SEGMENTS := 36
const SPORE_RIM_WIDTH := 0.09
const COINCIDENT_EPS := 0.12
const ACID_CELL := 0.20
const ACID_BLEED := 0.28
const ACID_BLEND := 0.36
const ACID_STEP := 0.55
const ACID_LIFT := 0.024
const ACID_FOOT_CLEARANCE := 0.20
const StormArt := preload("res://enemies/boss/fx/storm_art.gd")
const ACID_SURFACE := preload("res://enemies/mister/acid_surface.gdshader")
const ACID_VAPOR := preload("res://weather/puddle_hazard.gdshader")

var damage_per_second := 6.0
var radius := 2.5
var lifetime := 4.0
var source: Node = null
var acid := false
var hazard_id := 0
## The shader warm-up swatch sits in front of the camera.
var settle_on_floor := true

var _age := 0.0
var _damage_time := 0.0
var _lobes: Array[Dictionary] = []
var _shapes: Array[CollisionShape3D] = []
var _hazard_ids: Array[int] = []
var _mesh_material: StandardMaterial3D
var _spore_rim_material: StandardMaterial3D
var _acid_material: ShaderMaterial
var _vapor_material: ShaderMaterial
var _vapor: MeshInstance3D
var _steady_acid := false
var _acid_rebuild_pending := false
var _fill_mesh_instance: MeshInstance3D = null
var _spore_rim: MeshInstance3D = null
var _spore_meshes: Array[MeshInstance3D] = []

## body instance id -> msec it was last damaged by any cloud (one tick per 0.2 s).
static var _hit_frame := {}


## Spawn (or merge into) a cloud at `at`. Returns the cloud that now covers
## the spot, or null if a Shield Dome kept it out. Runs the same way on every
## peer, so all copies merge alike.
static func spawn(parent: Node, at: Vector3, is_acid: bool, cloud_radius: float, cloud_lifetime: float,
		dps: float, cloud_source: Variant = null, cloud_hazard_id := 0) -> Node:
	var tree := parent.get_tree()
	if _in_dome(at, tree, cloud_radius * 0.35):
		if StormArt.visible_client():
			ShotFX.puff(parent, at + Vector3.UP * 0.3, Color(0.55, 0.95, 1.0, 0.7), 0.4, 0.5)
		return null
	var matches: Array[Area3D] = []
	for node in tree.get_nodes_in_group("spore_clouds"):
		var other := node as Area3D
		if other == null or other.is_queued_for_deletion() or bool(other.get("acid")) != is_acid:
			continue
		if other.call("overlaps_circle", at, cloud_radius):
			matches.append(other)
	if not matches.is_empty():
		var primary := matches[0]
		primary.call("_absorb", at, cloud_radius, cloud_lifetime, dps, cloud_hazard_id)
		for extra in matches.slice(1):
			primary.call("_absorb_cloud", extra)
			extra.queue_free()
		return primary
	var cloud := (load("res://enemies/mister/spore_cloud.gd") as GDScript).new() as Area3D
	cloud.set("acid", is_acid)
	cloud.set("radius", cloud_radius)
	cloud.set("lifetime", cloud_lifetime)
	cloud.set("damage_per_second", dps)
	cloud.set("source", cloud_source if is_instance_valid(cloud_source) else null)
	cloud.set("hazard_id", cloud_hazard_id)
	var spatial_parent := parent as Node3D
	cloud.position = spatial_parent.to_local(at) if spatial_parent else at
	parent.add_child(cloud, true)
	return cloud


static func _in_dome(point: Vector3, tree: SceneTree, margin := 0.0) -> bool:
	for dome in tree.get_nodes_in_group("active_flares"):
		if dome.is_queued_for_deletion() or str(dome.get("id")) != "shield_dome":
			continue
		var offset: Vector3 = point - dome.global_position
		offset.y = 0.0
		if offset.length() <= float(dome.data.effect_radius) + margin:
			return true
	return false


func overlaps_circle(point: Vector3, r: float) -> bool:
	if _lobes.is_empty():
		return Vector2(point.x - global_position.x, point.z - global_position.z).length() < radius + r * 0.96
	for l in _lobes:
		var off: Vector3 = l.offset
		if acid and absf(point.y - global_position.y - off.y) > ACID_STEP:
			continue
		var dist := Vector2(point.x - (global_position.x + off.x), point.z - (global_position.z + off.z)).length()
		if dist < float(l.radius) + r * 0.96:
			return true
	return false


func has_hazard_id(id: int) -> bool:
	if id <= 0:
		return false
	return hazard_id == id or _hazard_ids.has(id)


func lobe_world_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	if _lobes.is_empty():
		out.append(global_position)
		return out
	for l in _lobes:
		out.append(global_position + (l.offset as Vector3))
	return out


func get_lobe_count() -> int:
	return _lobes.size()


func _register_hazard_id(id: int) -> void:
	if id <= 0:
		return
	if hazard_id == 0:
		hazard_id = id
	if not _hazard_ids.has(id):
		_hazard_ids.append(id)


func _add_lobe(rel: Vector3, lobe_radius: float) -> void:
	var offset := rel if acid else Vector3(rel.x, 0.0, rel.z)
	var lobe := {"offset": offset, "radius": lobe_radius}
	var shape := CollisionShape3D.new()
	if acid:
		var center := global_position + offset
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(Vector2i(roundi(center.x * 32.0), roundi(center.z * 32.0)))
		lobe.phase = Vector4(rng.randf(), rng.randf(), rng.randf(), rng.randf()) * TAU
		# Broad phase for the puddle and existing Thin puddle markers.
		# Damage tests the warped liquid and local floor after overlap.
		var cylinder := CylinderShape3D.new()
		cylinder.radius = lobe_radius
		cylinder.height = 2.0 * (ACID_STEP + ACID_FOOT_CLEARANCE)
		shape.shape = cylinder
	else:
		var sphere_shape := SphereShape3D.new()
		sphere_shape.radius = lobe_radius
		shape.shape = sphere_shape
	_lobes.append(lobe)
	shape.position = offset
	add_child(shape)
	_shapes.append(shape)


func _append_lobe_if_needed(rel: Vector3, other_radius: float) -> bool:
	for l in _lobes:
		var off: Vector3 = l.offset
		var dist := Vector2(rel.x - off.x, rel.z - off.z).length()
		if dist < COINCIDENT_EPS and (not acid or absf(rel.y - off.y) < COINCIDENT_EPS) \
				and other_radius <= float(l.radius) + 0.01:
			return false
	if _lobes.size() >= MAX_LOBES:
		return false
	_add_lobe(rel, other_radius)
	return true


## Merge another landing into this cloud without expanding radius or shifting
## global_position: appends a new lobe & collision shape and refreshes lifetime.
func _absorb(at: Vector3, other_radius: float, other_lifetime: float, dps: float, other_hazard_id := 0) -> void:
	var left := maxf(lifetime - _age, other_lifetime)
	_age = 0.0
	lifetime = left
	damage_per_second = maxf(damage_per_second, dps)
	_register_hazard_id(other_hazard_id)
	if _append_lobe_if_needed(at - global_position, other_radius):
		_rebuild_visuals()


## Absorb every lobe and hazard_id from another bridged SporeCloud.
func _absorb_cloud(other: Area3D) -> void:
	var other_left := maxf(float(other.get("lifetime")) - float(other.get("_age")), 0.0)
	var left := maxf(lifetime - _age, other_left)
	_age = 0.0
	lifetime = left
	damage_per_second = maxf(damage_per_second, float(other.get("damage_per_second")))
	_register_hazard_id(int(other.get("hazard_id")))
	var other_ids: Variant = other.get("_hazard_ids")
	if other_ids is Array:
		for hid in other_ids:
			_register_hazard_id(int(hid))
	var changed := false
	var other_lobes: Variant = other.get("_lobes")
	if other_lobes is Array and not other_lobes.is_empty():
		for l in other_lobes:
			var world_pos := other.global_position + (l.offset as Vector3)
			var rel := world_pos - global_position
			if _append_lobe_if_needed(rel, float(l.radius)):
				changed = true
	else:
		var rel := other.global_position - global_position
		if _append_lobe_if_needed(rel, float(other.get("radius"))):
			changed = true
	if changed:
		_rebuild_visuals()


## Signed distance in XZ (negative in the liquid), plus the nearest lobe.
## The same field drives the surface edge and the host's damage test.
func _acid_field(point: Vector2) -> Vector2:
	var nearest := 0
	var first := INF
	var second := INF
	var envelope := INF
	for i in _lobes.size():
		var lobe := _lobes[i]
		var center: Vector3 = lobe.offset
		var rel := point - Vector2(center.x, center.z)
		var r := float(lobe.radius)
		var distance := rel.length()
		envelope = minf(envelope, distance - r)
		if distance - r > second:
			continue
		var angle := rel.angle()
		var phase: Vector4 = lobe.phase
		var edge := 0.83 + 0.080 * cos(angle * 2.0 + phase.x) \
				+ 0.052 * sin(angle * 3.0 + phase.y) + 0.025 * cos(angle * 5.0 + phase.z) \
				+ 0.013 * sin(angle * 8.0 + phase.w)
		var d := distance - r * edge
		if d < first:
			second = first
			first = d
			nearest = i
		else:
			second = minf(second, d)
	# Soften the join between the two closest lobes. The nominal radii
	# bound the liquid, so its colliders still cover the whole footprint.
	var blend := maxf(ACID_BLEND - (second - first), 0.0) / ACID_BLEND
	return Vector2(maxf(envelope, first - ACID_BLEND * 0.25 * blend * blend), nearest)


## Limit the projection to the step height around this impact, so it can
## spill across a curb without reaching a roof, deep drop or another floor.
func _acid_floor_height(point: Vector2, lobe_index: int, ray: PhysicsRayQueryParameters3D) -> float:
	var center: Vector3 = _lobes[lobe_index].offset
	if not settle_on_floor:
		return center.y
	var at := global_position + Vector3(point.x, center.y, point.y)
	ray.from = at + Vector3.UP * ACID_STEP
	ray.to = at - Vector3.UP * ACID_STEP
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return INF
	return (hit.position as Vector3).y - global_position.y


func _build_acid_fill_mesh() -> ArrayMesh:
	var tiles := {}
	for lobe in _lobes:
		var offset: Vector3 = lobe.offset
		var center := Vector2(offset.x, offset.z)
		var extent := float(lobe.radius) + ACID_BLEED + ACID_CELL
		var lo := Vector2i(((center - Vector2.ONE * extent) / ACID_CELL).floor())
		var hi := Vector2i(((center + Vector2.ONE * extent) / ACID_CELL).ceil())
		for z in range(lo.y, hi.y):
			for x in range(lo.x, hi.x):
				var tile := Vector2i(x, z)
				var midpoint := (Vector2(tile) + Vector2(0.5, 0.5)) * ACID_CELL
				if midpoint.distance_squared_to(center) < extent * extent:
					tiles[tile] = true
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vertices := {}
	var points: Array[Vector3] = []
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = 1
	for tile: Vector2i in tiles:
		var a := _acid_vertex(tile, vertices, points, surface, ray)
		var b := _acid_vertex(tile + Vector2i.RIGHT, vertices, points, surface, ray)
		var c := _acid_vertex(tile + Vector2i.ONE, vertices, points, surface, ray)
		var d := _acid_vertex(tile + Vector2i.DOWN, vertices, points, surface, ray)
		_add_acid_triangle(a, b, c, points, surface, ray)
		_add_acid_triangle(a, c, d, points, surface, ray)
	return surface.commit()


func _acid_vertex(grid: Vector2i, vertices: Dictionary, points: Array[Vector3],
		surface: SurfaceTool, ray: PhysicsRayQueryParameters3D) -> int:
	if vertices.has(grid):
		return vertices[grid]
	var point := Vector2(grid) * ACID_CELL
	var field := _acid_field(point)
	var height := _acid_floor_height(point, int(field.y), ray)
	var index := _add_acid_vertex(point, height, field, points, surface)
	vertices[grid] = index
	return index


func _add_acid_vertex(point: Vector2, height: float, field: Vector2, points: Array[Vector3],
		surface: SurfaceTool) -> int:
	var index := points.size()
	points.append(Vector3(point.x, height, point.y))
	var grounded := is_finite(height)
	if not grounded:
		height = (_lobes[int(field.y)].offset as Vector3).y
	# Fade unsupported portions over one grid cell at steep drops and gaps.
	surface.set_uv(Vector2(field.x, 1.0 if grounded else 0.0))
	surface.add_vertex(Vector3(point.x, height + ACID_LIFT, point.y))
	return index


func _add_acid_triangle(a: int, b: int, c: int, points: Array[Vector3],
		surface: SurfaceTool, ray: PhysicsRayQueryParameters3D) -> void:
	var ab := _is_ground_step(points[a], points[b])
	var bc := _is_ground_step(points[b], points[c])
	var ca := _is_ground_step(points[c], points[a])
	if ab and ca:
		_split_acid_triangle(a, b, c, points, surface, ray)
	elif ab and bc:
		_split_acid_triangle(b, c, a, points, surface, ray)
	elif bc and ca:
		_split_acid_triangle(c, a, b, points, surface, ray)
	else:
		surface.add_index(a)
		surface.add_index(b)
		surface.add_index(c)


static func _is_ground_step(a: Vector3, b: Vector3) -> bool:
	var rise := b.y - a.y
	var run_squared := Vector2(b.x - a.x, b.z - a.z).length_squared()
	return is_finite(rise) and rise * rise > run_squared * 0.65 * 0.65


func _split_acid_triangle(a: int, b: int, c: int, points: Array[Vector3],
		surface: SurfaceTool, ray: PhysicsRayQueryParameters3D) -> void:
	# End both faces against the riser. A sloped triangle across a curb can
	# stick out at the bottom and be cut into sawteeth by the top surface.
	var ab := _cut_acid_edge(points[a], points[b], points, surface, ray)
	var ac := _cut_acid_edge(points[a], points[c], points, surface, ray)
	for index: int in [a, ab.x, ac.x, ab.y, b, c, ab.y, c, ac.y]:
		surface.add_index(index)


func _cut_acid_edge(a: Vector3, b: Vector3, points: Array[Vector3], surface: SurfaceTool,
		ray: PhysicsRayQueryParameters3D) -> Vector2i:
	var cutoff := (a.y + b.y) * 0.5
	var ascending := a.y < b.y
	for i in 5:
		var point := Vector2(a.x + b.x, a.z + b.z) * 0.5
		var field := _acid_field(point)
		var height := _acid_floor_height(point, int(field.y), ray)
		if not is_finite(height):
			break
		if (height < cutoff) == ascending:
			a = Vector3(point.x, height, point.y)
		else:
			b = Vector3(point.x, height, point.y)
	var xz_a := Vector2(a.x, a.z)
	var xz_b := Vector2(b.x, b.z)
	return Vector2i(
		_add_acid_vertex(xz_a, a.y, _acid_field(xz_a), points, surface),
		_add_acid_vertex(xz_b, b.y, _acid_field(xz_b), points, surface)
	)


func _build_spore_rim() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_verts := false
	var lobe_count := _lobes.size()
	for i in lobe_count:
		var c_i := Vector2((_lobes[i].offset as Vector3).x, (_lobes[i].offset as Vector3).z)
		var r_i := float(_lobes[i].radius)
		var r_inner := maxf(r_i - SPORE_RIM_WIDTH, 0.01)
		for k in CIRCLE_SEGMENTS:
			var a0 := float(k) / float(CIRCLE_SEGMENTS) * TAU
			var a1 := float((k + 1) % CIRCLE_SEGMENTS) / float(CIRCLE_SEGMENTS) * TAU
			var dir0 := Vector2(cos(a0), sin(a0))
			var dir1 := Vector2(cos(a1), sin(a1))
			var p0 := c_i + dir0 * r_i
			var p1 := c_i + dir1 * r_i
			var pm := (p0 + p1) * 0.5
			var inside_other := false
			for j in lobe_count:
				if j == i:
					continue
				var c_j := Vector2((_lobes[j].offset as Vector3).x, (_lobes[j].offset as Vector3).z)
				var r_j := float(_lobes[j].radius)
				if c_i.distance_to(c_j) < 0.015 and absf(r_i - r_j) < 0.015:
					if j < i:
						inside_other = true
						break
				elif pm.distance_to(c_j) < r_j - 0.015:
					inside_other = true
					break
			if inside_other:
				continue
			var q0 := c_i + dir0 * r_inner
			var q1 := c_i + dir1 * r_inner
			var vq0 := Vector3(q0.x, 0.0, q0.y)
			var vp0 := Vector3(p0.x, 0.0, p0.y)
			var vp1 := Vector3(p1.x, 0.0, p1.y)
			var vq1 := Vector3(q1.x, 0.0, q1.y)
			st.set_normal(Vector3.UP)
			st.add_vertex(vq0)
			st.set_normal(Vector3.UP)
			st.add_vertex(vp0)
			st.set_normal(Vector3.UP)
			st.add_vertex(vp1)
			st.set_normal(Vector3.UP)
			st.add_vertex(vq0)
			st.set_normal(Vector3.UP)
			st.add_vertex(vp1)
			st.set_normal(Vector3.UP)
			st.add_vertex(vq1)
			has_verts = true
	return st.commit() if has_verts else ArrayMesh.new()


func _rebuild_visuals() -> void:
	if _acid_material:
		if not _acid_rebuild_pending:
			# Several impacts (including a bridge between existing clouds)
			# can append lobes before the next frame.
			_acid_rebuild_pending = true
			_rebuild_acid.call_deferred()
		return
	if _mesh_material == null:
		return
	for old_mesh in _spore_meshes:
		old_mesh.queue_free()
	_spore_meshes.clear()
	for l in _lobes:
		var r := float(l.radius)
		var sphere := StormArt.blob(r, 12, 6)
		_spore_meshes.append(StormArt.mount(self, sphere, _mesh_material, l.offset))
	if _spore_rim == null:
		_spore_rim = StormArt.mount(self, null, _spore_rim_material, Vector3.UP * 0.075)
	_spore_rim.mesh = _build_spore_rim()


func _rebuild_acid() -> void:
	_acid_rebuild_pending = false
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var mesh := _build_acid_fill_mesh()
	if _fill_mesh_instance == null:
		_fill_mesh_instance = StormArt.mount(self, mesh, _acid_material)
	else:
		_fill_mesh_instance.mesh = mesh
	_rebuild_vapor()


func _rebuild_vapor() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = 1
	var corners := [Vector2(-0.5, 0.5), Vector2(0.5, 0.5), Vector2(0.5, -0.5), Vector2(-0.5, -0.5)]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var has_steam := false
	for i in _lobes.size():
		var lobe := _lobes[i]
		var center: Vector3 = lobe.offset
		var phase: Vector4 = lobe.phase
		for j in 5:
			var angle := phase.x + j * 2.4
			var spread := lerpf(0.19, 0.63, float(j) / 4.0) * float(lobe.radius)
			var point := Vector2(center.x, center.z) + Vector2.from_angle(angle) * spread
			var field := _acid_field(point)
			if field.x >= 0.0 or int(field.y) != i:
				continue
			var height := _acid_floor_height(point, i, ray)
			if not is_finite(height):
				continue
			has_steam = true
			var seed := fposmod(phase.y / TAU + j * 0.21, 1.0)
			for k: int in [0, 1, 2, 0, 2, 3]:
				surface.set_color(Color(seed, 0.0, 0.0, 1.0))
				surface.set_uv(uvs[k])
				surface.set_uv2(corners[k])
				surface.add_vertex(Vector3(point.x, height + ACID_LIFT, point.y))
	if not has_steam:
		if _vapor:
			_vapor.mesh = null
		return
	var mesh := surface.commit()
	mesh.custom_aabb = mesh.get_aabb().grow(2.1)
	if _vapor == null:
		_vapor = StormArt.mount(self, mesh, _vapor_material)
		_vapor.sorting_offset = 0.5
	else:
		_vapor.mesh = mesh


func _ready() -> void:
	add_to_group("spore_clouds")
	add_to_group("enemy_hazards")
	collision_layer = 0
	collision_mask = 1 << 1  # players
	monitorable = false
	_register_hazard_id(hazard_id)
	_add_lobe(Vector3.ZERO, radius)
	if not StormArt.visible_client():
		return
	if acid:
		_acid_material = ShaderMaterial.new()
		_acid_material.shader = ACID_SURFACE
		_acid_material.set_shader_parameter("bleed_width", ACID_BLEED)
		_vapor_material = ShaderMaterial.new()
		_vapor_material.shader = ACID_VAPOR
		_vapor_material.set_shader_parameter("growth", 1.0)
		_vapor_material.set_shader_parameter("acid", 1.0)
		_vapor_material.set_shader_parameter("steam_color", Color(0.69, 0.83, 0.32, 0.51))
		_steady_acid = Settings.reduced_flash
		_acid_material.set_shader_parameter("steady", _steady_acid)
		_vapor_material.set_shader_parameter("steady", _steady_acid)
	else:
		_mesh_material = StandardMaterial3D.new()
		_mesh_material.albedo_color = Color(0.45, 0.9, 0.25, 0.35)
		_mesh_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mesh_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mesh_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_spore_rim_material = StandardMaterial3D.new()
		_spore_rim_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_spore_rim_material.albedo_color = Color(0.7, 1.0, 0.3)
		_spore_rim_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_rebuild_visuals()


func _in_acid(foot: Vector3) -> bool:
	var point := Vector2(foot.x - global_position.x, foot.z - global_position.z)
	var field := _acid_field(point)
	if field.x > 0.0:
		return false
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = 1
	var lobe_index := int(field.y)
	var floor_y := _acid_floor_height(point, lobe_index, ray)
	if not is_finite(floor_y) or absf(foot.y - (global_position.y + floor_y)) > ACID_FOOT_CLEARANCE:
		return false
	# A thin wall can separate the landing from a nearby player.
	var clearance := Vector3.UP * (ACID_STEP + 0.04)
	ray.from = global_position + (_lobes[lobe_index].offset as Vector3) + clearance
	ray.to = foot + clearance
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _physics_process(delta: float) -> void:
	_age += delta
	# A dome deployed over any lobe of this cloud burns it off quickly.
	var tree := get_tree()
	for pos in lobe_world_positions():
		if _in_dome(pos, tree):
			_age += delta * 6.0
			break
	var left := clampf(1.0 - _age / lifetime, 0.0, 1.0)
	if _acid_material:
		if _steady_acid != Settings.reduced_flash:
			_steady_acid = Settings.reduced_flash
			_acid_material.set_shader_parameter("steady", _steady_acid)
			_vapor_material.set_shader_parameter("steady", _steady_acid)
		_acid_material.set_shader_parameter("opacity", lerpf(0.46, 0.86, smoothstep(0.0, 0.24, left)))
	elif _mesh_material:
		_mesh_material.albedo_color.a = 0.35 * left
	if _age >= lifetime or GameManager.victory_locked or GameManager.finished:
		queue_free()
		return
	if not Net.is_host() or damage_per_second <= 0.0:
		return
	_damage_time += delta
	if _damage_time < 0.2:
		return
	var amount := damage_per_second * _damage_time
	_damage_time = 0.0
	var now := Time.get_ticks_msec()
	for body in get_overlapping_bodies():
		if not body is Player:
			continue
		var id := body.get_instance_id()
		if now - int(_hit_frame.get(id, -100000)) < 190:
			continue  # An overlapping cloud already ticked on this player.
		if _in_dome(body.global_position, tree):
			continue
		if acid and not _in_acid(body.global_position):
			continue
		_hit_frame[id] = now
		# The cloud outlives the enemy that spat it out.
		body.take_damage(amount, source if is_instance_valid(source) else null, true)
	if _hit_frame.size() > 64:
		_hit_frame.clear()
