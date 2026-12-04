class_name ShelterBeacons
extends Node3D
## Shows, without text on the HUD, where it is safe from the acid rain.
##
## Every meaningful `shelter` Area3D (garages, carports, porches, bus stops,
## awnings, pavilions, culverts; never tree canopies) gets:
## - a 1960s-80s Civil Defense FALLOUT SHELTER plate hung under the eave,
##   screwed to the wall, or on a post, facing the most open side that points
##   back toward the middle of the map.
## - a warm "island of light": an emissive fixture, a camera-facing halo and a
##   soft pool of light on the floor. It is dim in Calm and swells as
##   storm_intensity rises, so the shelters glow warm against the cold storm.
##   Desktop also gives the biggest MAX_LIGHTS of them a real shadowless
##   OmniLight3D; web relies on the fake pools only.
##
## Visual only: no collision, no navigation or group changes, nothing
## networked. Every peer builds the same thing locally from the level's
## collision. Placement is generated from the shelter group with OVERRIDES
## for the spots the heuristic can't read.

const SIGN_TEXTURE := preload("res://assets/textures/fallout_shelter_sign.png")
const GLOW_SHADER := preload("res://props/shelter_glow.gdshader")

const SIGN_SIZE := 0.84
## Light fixtures closer than this are merged into one.
const LAMP_MERGE_M := 3.2
const MAX_LIGHTS := 4
const WARM := Color(1.0, 0.62, 0.26)
const TUBE := Color(1.0, 0.82, 0.52)
const NEON_PINK := Color(1.0, 0.34, 0.62)

## Hand-tuned placement by shelter name or district-relative path.
## Faces are in the box's local frame. Shift places the sign along the face.
const OVERRIDES := {
	"BlockAAwning": {"face": "-z", "shift": 1.6},
	"BlockBAwning": {"face": "-z", "shift": 1.6},
	"BackNorthEastPorch": {"face": "+x"},
	"BusStopWest": {"lamp": "tube"},
	"BusStopEast": {"lamp": "tube"},
	"SignalWalkRoof": {"face": "-x", "shift": -1.55},
	"CanneryFloor": {"face": "-z", "mount": "wall", "shift": -5.9},
	"DryPassage": {"sign_drop": 0.21},
	"Geometry/IntermodalYard/ThroughContainer/DryPassage": {"face": "-z", "sign_drop": 0.21},
	"FishExchangeRoof": {"sign_drop": 0.47},
	"IceMarketRoof": {"face": "-x", "shift": -2.2},
	"CraneBase": {"mount": "post", "lamp": "bulb", "post_lamp": true},
	"PicnicPavilion": {"shift": 1.25},
	"Culvert": {"face": "+z", "mount": "wall", "sign_height": 3.22, "pool_lift": 0.36},
	"Culvert2": {"face": "-z", "mount": "wall", "sign_height": 3.22, "pool_lift": 0.36},
}

var sign_count := 0
var light_count := 0
var plans: Array[Dictionary] = []

var _glow_mat: ShaderMaterial
var _sign_mat: StandardMaterial3D
var _metal_mat: StandardMaterial3D
var _lights: Array[OmniLight3D] = []
var _light_seed: Array[float] = []
var _storm := 0.0
var _clock := 0.0
var _st_glow: SurfaceTool
var _st_sign: SurfaceTool
var _st_metal: SurfaceTool
var _box := BoxMesh.new()


static func install(level: Node3D) -> void:
	if level == null or DisplayServer.get_name() == "headless" or Net.dedicated:
		return
	if level.has_node("ShelterBeacons"):
		return
	var node := ShelterBeacons.new()
	node.name = "ShelterBeacons"
	node.top_level = true
	level.add_child(node)


func _ready() -> void:
	set_process(false)
	# Level collision (CSG in particular) lands on a later physics tick.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	var started := Time.get_ticks_usec()
	plans = ShelterBeacons.plan(get_parent() as Node3D)
	_build()
	set_process(true)
	Perf.mark("shelter beacons %d signs %d lamps %d lights %.1f ms" % [sign_count, plans.size(), light_count,
		(Time.get_ticks_usec() - started) / 1000.0])


func _process(delta: float) -> void:
	_clock = fmod(_clock + delta, 1000.0)
	_storm = move_toward(_storm, clampf(WeatherManager.storm_intensity, 0.0, 1.0), delta * 0.4)
	_glow_mat.set_shader_parameter("storm", _storm)
	_glow_mat.set_shader_parameter("clock", _clock)
	# Enamel catches the porch light: readable in Calm, brightest in the storm.
	var v := 0.7 + 0.3 * _storm
	_sign_mat.albedo_color = Color(v, v, v)
	for i in _lights.size():
		_lights[i].light_energy = 1.6 * (0.3 + 0.7 * _storm) * flicker(_light_seed[i], _clock)


## Keep in sync with flicker() in shelter_glow.gdshader.
static func flicker(fseed: float, t: float) -> float:
	if fseed < 0.5:
		return 0.93 + 0.04 * sin(t * 3.1 + fseed * 40.0) + 0.03 * sin(t * 7.7 + fseed * 13.0)
	var a := fposmod(t * 0.23 + fseed * 0.71, 1.0)
	var b := fposmod(t * 0.61 + fseed * 0.37, 1.0)
	if a < 0.07 and b < 0.5:
		return 0.18 if fposmod(t * 13.0 + fseed, 1.0) < 0.5 else 0.85
	return 1.0


# ==============================================================================
# PLACEMENT
# ==============================================================================

## One entry per lit shelter: where its sign, fixture and pool go. Needs the
## level in the tree with its collision registered. Safe to call headless.
static func plan(level: Node3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if level == null or not level.is_inside_tree():
		return out
	var space := level.get_world_3d().direct_space_state
	var areas: Array[Dictionary] = []
	for node in level.get_tree().get_nodes_in_group("shelter"):
		var area := node as Area3D
		if area == null or not level.is_ancestor_of(area) or _is_canopy(area):
			continue
		var over: Dictionary = OVERRIDES.get(str(level.get_path_to(area)), OVERRIDES.get(str(area.name), {}))
		for child in area.get_children():
			var col := child as CollisionShape3D
			if col and col.shape is BoxShape3D and not col.disabled:
				areas.append({"area": area, "shape": col, "over": over})
				break
	# Stable largest-first ordering for the shared fixtures and desktop lights.
	areas.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _footprint(a.shape) > _footprint(b.shape))
	var lamps: Array[Vector3] = []
	var focus := level.global_position
	for entry in areas:
		var p := _plan_area(space, entry, focus)
		if p.is_empty():
			continue
		p["sign"] = p.mount != ""
		var lamp: Vector3 = p.lamp
		var lamp_ok: bool = p.lamp_roof < INF or p.post_lamp
		for l in lamps:
			if l.distance_to(lamp) < LAMP_MERGE_M:
				lamp_ok = false
				break
		p["lamp_ok"] = lamp_ok
		if lamp_ok:
			lamps.append(lamp)
		out.append(p)
	return out


static func _is_canopy(area: Area3D) -> bool:
	if str(area.name).begins_with("Canopy"):
		return true
	var parent := area.get_parent()
	return parent != null and parent.is_in_group("tree_canopy_trunks")


static func _footprint(col: CollisionShape3D) -> float:
	var s := (col.shape as BoxShape3D).size
	var b := col.global_transform.basis
	return s.x * b.x.length() * s.z * b.z.length()


static func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return space.intersect_ray(q)


static func _plan_area(space: PhysicsDirectSpaceState3D, entry: Dictionary, focus: Vector3) -> Dictionary:
	var col := entry.shape as CollisionShape3D
	var over: Dictionary = entry.over
	var xf := col.global_transform
	var size := (col.shape as BoxShape3D).size
	var ax := Vector3(xf.basis.x.x, 0.0, xf.basis.x.z)
	var az := Vector3(xf.basis.z.x, 0.0, xf.basis.z.z)
	if ax.length() < 0.01 or az.length() < 0.01:
		return {}
	var ex := size.x * 0.5 * xf.basis.x.length()
	var ez := size.z * 0.5 * xf.basis.z.length()
	var ey := size.y * 0.5 * xf.basis.y.length()
	ax = ax.normalized()
	az = az.normalized()
	var center := xf.origin
	var bottom := center.y - ey
	# Floor: lowest hit under a few points, so a parked car isn't the floor.
	var floor_y := INF
	for o: Vector2 in [Vector2.ZERO, Vector2(0.6, 0.6), Vector2(-0.6, 0.6), Vector2(0.6, -0.6), Vector2(-0.6, -0.6)]:
		var at := center + ax * ex * o.x + az * ez * o.y
		var hit := _ray(space, Vector3(at.x, center.y + ey * 0.5, at.z), Vector3(at.x, bottom - 1.5, at.z))
		if not hit.is_empty():
			floor_y = minf(floor_y, (hit.position as Vector3).y)
	if floor_y == INF:
		floor_y = bottom
	var probe_h := floor_y + clampf((center.y + ey - floor_y) * 0.62, 1.15, 2.0)
	var roof_center := _roof(space, center, probe_h, floor_y)
	var faces := [
		{"key": "+x", "n": ax, "side": az, "depth": ex, "width": ez * 2.0},
		{"key": "-x", "n": -ax, "side": az, "depth": ex, "width": ez * 2.0},
		{"key": "+z", "n": az, "side": ax, "depth": ez, "width": ex * 2.0},
		{"key": "-z", "n": -az, "side": ax, "depth": ez, "width": ex * 2.0},
	]
	var to_focus := Vector3(focus.x - center.x, 0.0, focus.z - center.z)
	to_focus = to_focus.normalized() if to_focus.length() > 0.5 else Vector3.ZERO
	var best: Dictionary = {}
	var best_score := -INF
	for f: Dictionary in faces:
		var n: Vector3 = f.n
		var side: Vector3 = f.side
		var misses := 0
		var fw: float = f.width
		var fd: float = f.depth
		for t: float in [-0.36, -0.18, 0.0, 0.18, 0.36]:
			var from := Vector3(center.x, probe_h, center.z) + side * fw * t
			if _ray(space, from, from + n * (fd + 0.6)).is_empty():
				misses += 1
		f["open"] = misses / 5.0
		# Openness first, then favor the wide frontage of a deep rectangle.
		# A blocked long side still loses to an open end on a through passage.
		var frontage := (fw - fd * 2.0) / (fw + fd * 2.0)
		var score: float = f.open * (4.0 + 2.0 * frontage) + n.dot(to_focus) * 0.75
		if over.has("face"):
			score = 100.0 if over.face == f.key else -100.0
		if score > best_score:
			best_score = score
			best = f
	var n: Vector3 = best.n
	var side: Vector3 = best.side
	var depth: float = best.depth
	var width: float = best.width
	var shift: float = over.get("shift", 0.0)
	var face := Vector3(center.x, floor_y, center.z) + n * depth + side * shift
	var hang_at := face - n * 0.22
	var roof_left := _roof(space, hang_at - side * 0.3, probe_h, floor_y)
	var roof_right := _roof(space, hang_at + side * 0.3, probe_h, floor_y)
	var roof_low := minf(roof_left, roof_right)
	var can_hang := maxf(roof_left, roof_right) < INF and roof_low - SIGN_SIZE - 0.04 >= floor_y + 1.95
	var mount: String = over.get("mount", "")
	if mount.is_empty():
		if best.open >= 0.6 and can_hang:
			mount = "hang"
		elif best.open < 0.6:
			mount = "wall"
		else:
			mount = "post"
	var p := {"area": entry.area, "name": str(entry.area.name), "over": over, "center": center,
		"floor": floor_y, "n": n, "side": side, "width": width, "depth": depth, "open": best.open,
		"face_key": best.key, "footprint": ex * ez * 4.0}
	var sign_xf := Transform3D()
	var rods := Vector2.ZERO
	var sign_height: float = over.get("sign_height", 2.27)
	if mount == "hang":
		var drop: float = over.get("sign_drop", 0.0)
		var top := minf(roof_low - 0.03, floor_y + 3.4) - drop
		var at := hang_at
		at.y = top - SIGN_SIZE * 0.5
		sign_xf = Transform3D(_facing(n), at)
		# The mesh basis can point the opposite way from the box side.
		rods = Vector2(roof_left - top, roof_right - top)
		if sign_xf.basis.x.dot(side) < 0.0:
			rods = Vector2(rods.y, rods.x)
	if mount == "wall":
		var from := face + n * 1.6
		from.y = floor_y + sign_height
		var hit := _ray(space, from, from - n * 2.4)
		if not hit.is_empty() and (hit.normal as Vector3).dot(n) > 0.6:
			var wn := Vector3((hit.normal as Vector3).x, 0.0, (hit.normal as Vector3).z).normalized()
			sign_xf = Transform3D(_facing(wn), (hit.position as Vector3) + wn * 0.046)
		else:
			mount = "post"
	if mount == "post":
		var spot := Vector3.INF
		var corner := maxf(width * 0.5 - 0.55, 0.0)
		for lat: float in [corner, -corner, corner * 0.7, -corner * 0.7, 0.0]:
			var at := face + n * 0.75 + side * lat
			var down := _ray(space, Vector3(at.x, floor_y + 2.5, at.z), Vector3(at.x, floor_y - 1.5, at.z))
			if down.is_empty():
				continue
			var ground: Vector3 = down.position
			var q := PhysicsShapeQueryParameters3D.new()
			var probe := SphereShape3D.new()
			probe.radius = 0.18
			q.shape = probe
			q.collision_mask = 1
			q.transform = Transform3D(Basis(), ground + Vector3.UP * 1.0)
			if ground.y > floor_y - 1.0 and ground.y < floor_y + 0.4 and space.intersect_shape(q, 1).is_empty():
				spot = ground
				break
		if spot == Vector3.INF:
			mount = ""
		else:
			sign_xf = Transform3D(_facing(n), spot + Vector3.UP * sign_height)
		p["post_base"] = spot
	p["mount"] = mount
	p["sign_xf"] = sign_xf
	p["rods"] = rods
	# Fixture under the eave just inside the opening (or over a wall sign).
	var lamp_kind: String = over.get("lamp", "tube" if width >= 4.5 else "bulb")
	var lamp := face - n * minf(0.75, depth * 0.55)
	if lamp_kind == "bulb":
		lamp += side * minf(0.85, width * 0.22)
	var lamp_roof := _roof(space, lamp, probe_h, floor_y)
	if lamp_roof == INF:
		lamp = Vector3(center.x, floor_y, center.z)
		lamp_roof = roof_center
	lamp.y = minf(lamp_roof - 0.08, floor_y + 4.2)
	var post_lamp: bool = mount == "post" and (over.get("post_lamp", false) or lamp_roof == INF)
	if post_lamp:
		lamp = sign_xf.origin + Vector3.UP * 0.62 - n * 0.05
		lamp_roof = lamp.y + 0.11
	p["post_lamp"] = post_lamp
	p["lamp_roof"] = lamp_roof
	p["lamp"] = lamp
	p["lamp_kind"] = lamp_kind
	return p


## Lowest roof above (at.x, at.z) between probe_h and floor + 10, or INF.
static func _roof(space: PhysicsDirectSpaceState3D, at: Vector3, probe_h: float, floor_y: float) -> float:
	var hit := _ray(space, Vector3(at.x, probe_h, at.z), Vector3(at.x, floor_y + 10.0, at.z))
	return INF if hit.is_empty() else (hit.position as Vector3).y


## Basis whose +Z (the sign face) points along `n`.
static func _facing(n: Vector3) -> Basis:
	return Basis.looking_at(-n, Vector3.UP)


# ==============================================================================
# BUILD (merged meshes: 3 draw calls for the whole map)
# ==============================================================================

func _build() -> void:
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = GLOW_SHADER
	_sign_mat = StandardMaterial3D.new()
	_sign_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sign_mat.albedo_texture = SIGN_TEXTURE
	_sign_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	_metal_mat = StandardMaterial3D.new()
	_metal_mat.albedo_color = Color("#3b3d3f")
	_metal_mat.roughness = 0.55
	_metal_mat.metallic = 0.4
	_box.size = Vector3.ONE
	_st_glow = _new_st()
	_st_sign = _new_st()
	_st_metal = _new_st()
	var web_lights := OS.has_feature("web") or WebMaterials.emulate_web_look()
	var seed_i := 0
	for p: Dictionary in plans:
		seed_i += 1
		if p.sign:
			_add_sign(p)
			sign_count += 1
		if not p.lamp_ok:
			continue
		var kind: String = p.lamp_kind
		if p.name.contains("Awning") and not p.over.has("lamp"):
			kind = "neon"
		var fseed := fposmod(seed_i * 0.618034, 0.49)
		if kind != "bulb":
			fseed += 0.5
		p["seed"] = fseed
		_add_fixture(p, kind, fseed)
		_add_pool(p, fseed)
	for p: Dictionary in plans:
		if _lights.size() >= MAX_LIGHTS:
			break
		if p.lamp_ok:
			_add_light(p, web_lights)
	light_count = _lights.size()
	_commit(_st_glow, _glow_mat, "Glow")
	_commit(_st_sign, _sign_mat, "Signs")
	_commit(_st_metal, _metal_mat, "Mounts")


func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _commit(st: SurfaceTool, mat: Material, title: String) -> void:
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.name = title
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if mat == _glow_mat:
		# Halos expand in the vertex shader; keep them from being culled.
		mi.extra_cull_margin = 2.0
	add_child(mi)


func _metal_box(center: Vector3, size: Vector3, basis := Basis()) -> void:
	_st_metal.append_from(_box, 0, Transform3D(basis.scaled_local(size), center))


func _add_sign(p: Dictionary) -> void:
	var xf: Transform3D = p.sign_xf
	var right := xf.basis.x
	var up := xf.basis.y
	var fwd := xf.basis.z
	var h := SIGN_SIZE * 0.5
	var two_sided: bool = p.mount != "wall"
	# Steel backing plate a little bigger than the enamel.
	_metal_box(xf.origin - fwd * (0.0 if two_sided else 0.015), Vector3(SIGN_SIZE + 0.06, SIGN_SIZE + 0.06, 0.025), xf.basis)
	# Clear the steel by enough to survive the retro vertex snap.
	_quad(_st_sign, xf.origin + fwd * 0.035, right * h, up * h, fwd, Color.WHITE)
	if two_sided:
		_quad(_st_sign, xf.origin - fwd * 0.035, -right * h, up * h, -fwd, Color.WHITE)
	if p.mount == "hang":
		for i in 2:
			var rod: float = p.rods[i]
			var sx := -0.3 if i == 0 else 0.3
			_metal_box(xf.origin + right * sx + up * (h + rod * 0.5), Vector3(0.03, rod, 0.03), xf.basis)
	elif p.mount == "post":
		var base: Vector3 = p.post_base
		var top: float = p.lamp.y + 0.11 if p.post_lamp else xf.origin.y + h
		_metal_box(Vector3(base.x, (base.y + top) * 0.5, base.z) - fwd * 0.05, Vector3(0.08, top - base.y, 0.08), xf.basis)


## A quad centred on `c` spanning ±r and ±u. UVs run 0..1 left→right, top→bottom.
func _quad(st: SurfaceTool, c: Vector3, r: Vector3, u: Vector3, n: Vector3, color: Color, uv2 := false) -> void:
	var corners := [c - r + u, c + r + u, c + r - u, c - r - u]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var offs := [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(n)
		st.set_color(color)
		st.set_uv(uvs[i])
		st.set_uv2(offs[i] * r.length() if uv2 else Vector2.ZERO)
		st.add_vertex(c if uv2 else corners[i])


## Solid glow box (UV pinned at the centre = full bright).
func _glow_box(center: Vector3, size: Vector3, basis: Basis, color: Color) -> void:
	var b := basis.scaled_local(size)
	var mesh_arrays := _box.get_mesh_arrays()
	var verts: PackedVector3Array = mesh_arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = mesh_arrays[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = mesh_arrays[Mesh.ARRAY_INDEX]
	for i in idx:
		_st_glow.set_normal(basis * norms[i])
		_st_glow.set_color(color)
		_st_glow.set_uv(Vector2(0.5, 0.5))
		_st_glow.set_uv2(Vector2.ZERO)
		_st_glow.add_vertex(center + b * verts[i])


func _add_fixture(p: Dictionary, kind: String, fseed: float) -> void:
	var at: Vector3 = p.lamp
	var n: Vector3 = p.n
	var side: Vector3 = p.side
	var basis := Basis(side, Vector3.UP, side.cross(Vector3.UP)).orthonormalized()
	var tint := WARM
	var halo := 0.55
	var wire: float = p.lamp_roof - at.y - 0.05
	if wire > 0.08 and wire < 6.0:
		_metal_box(at + Vector3.UP * (0.05 + wire * 0.5), Vector3(0.045, wire, 0.045))
	match kind:
		"tube":
			tint = TUBE
			var length := clampf(float(p.width) * 0.3, 1.0, 1.8)
			_metal_box(at + Vector3.UP * 0.045, Vector3(length + 0.08, 0.04, 0.16), basis)
			_glow_box(at, Vector3(length, 0.05, 0.08), basis, Color(tint, fseed))
			halo = 0.85
		"neon":
			tint = NEON_PINK
			var length := clampf(float(p.width) * 0.5, 1.6, 4.0)
			var neon_at := at + n * 0.25
			_glow_box(neon_at, Vector3(length, 0.045, 0.045), basis, Color(tint, fseed))
			_glow_box(neon_at - Vector3.UP * 0.12, Vector3(length * 0.92, 0.035, 0.035), basis, Color(WARM, fseed))
			halo = 0.9
		_:
			_metal_box(at + Vector3.UP * 0.08, Vector3(0.2, 0.06, 0.2), basis)
			_glow_box(at - Vector3.UP * 0.02, Vector3(0.13, 0.16, 0.13), basis, Color(Color(1.0, 0.86, 0.6), fseed))
	p["tint"] = tint
	# Camera-facing halo: what sells the light through rain and fog.
	_quad(_st_glow, at, Vector3.RIGHT * halo, Vector3.UP * halo, Vector3.BACK, Color(tint * 0.16, fseed), true)


func _add_pool(p: Dictionary, fseed: float) -> void:
	var n: Vector3 = p.n
	var side: Vector3 = p.side
	var depth: float = p.depth
	var width: float = p.width
	var tint := Color(1.0, 0.48, 0.17)
	# From the back of the shelter to well past the opening: the light spills
	# onto the wet ground in front, which is what you see on approach.
	var back := minf(depth * 1.6, 4.5)
	var front := 1.8
	var along := clampf(back + front, 2.5, 9.0)
	var across := clampf(width * 1.1 + 1.0, 2.8, 10.0)
	var c: Vector3 = p.center
	var face := Vector3(c.x, p.floor, c.z) + n * depth
	var lift: float = p.over.get("pool_lift", 0.06)
	var mid := face + n * (front - back) * 0.5 + Vector3.UP * lift
	_quad(_st_glow, mid, side * across * 0.5, n * along * 0.5, Vector3.UP, Color(tint * 0.2, fseed))


func _add_light(p: Dictionary, web := false) -> void:
	var light := OmniLight3D.new()
	light.position = to_local((p.lamp as Vector3) - Vector3.UP * 0.25)
	light.light_color = p.get("tint", WARM).lerp(WARM, 0.4)
	light.omni_range = clampf(maxf(float(p.width), float(p.depth) * 2.0) * 0.7 + 1.0, 3.5, 7.0)
	light.omni_attenuation = 1.3
	light.shadow_enabled = false
	light.light_specular = 0.6
	light.distance_fade_enabled = true
	light.distance_fade_begin = 18.0 if web else 30.0
	light.distance_fade_length = 8.0 if web else 10.0
	light.light_energy = 0.0
	add_child(light)
	_lights.append(light)
	_light_seed.append(float(p.get("seed", 0.2)))
