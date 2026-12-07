class_name ShelterBeacons
extends Node3D
## Civil Defense FALLOUT SHELTER plates and warm storm-reactive light pools
## placed on every non-canopy `shelter` Area3D. Visual only; 3 merged draw calls.

const SIGN_TEXTURE: Texture2D = preload("res://assets/textures/fallout_shelter_sign.png")
const SIGN_SIZE: float = 0.84
const LAMP_MERGE_M: float = 3.2
const MAX_LIGHTS: int = 4
const WARM: Color = Color(1.0, 0.62, 0.26)
const TUBE: Color = Color(1.0, 0.82, 0.52)
const NEON_PINK: Color = Color(1.0, 0.34, 0.62)
const _FLOOR_OFFS: Array[Vector2] = [Vector2.ZERO, Vector2(0.6, 0.6), Vector2(-0.6, 0.6), Vector2(0.6, -0.6), Vector2(-0.6, -0.6)]
const _PROBE_T: PackedFloat32Array = [-0.36, -0.18, 0.0, 0.18, 0.36]
const _FACE_KEYS: PackedStringArray = ["+x", "-x", "+z", "-z"]

class Override extends RefCounted:
	var face: String; var shift: float; var mount: String; var lamp: String
	var sign_drop: float; var sign_height: float; var pool_lift: float; var post_lamp: bool
	func _init(f: String = "", sh: float = 0.0, m: String = "", l: String = "", drop: float = 0.0, sh_h: float = 2.27, lift: float = 0.06, pl: bool = false) -> void:
		face = f; shift = sh; mount = m; lamp = l; sign_drop = drop; sign_height = sh_h; pool_lift = lift; post_lamp = pl

class Plan extends RefCounted:
	var name: String = ""; var over: Override; var center: Vector3; var n: Vector3; var side: Vector3; var post_base: Vector3 = Vector3.INF
	var lamp: Vector3; var rods: Vector2; var sign_xf: Transform3D; var tint: Color = WARM; var mount: String = ""; var lamp_kind: String = "bulb"
	var floor_y: float; var width: float; var depth: float; var open: float; var footprint: float; var lamp_roof: float = INF; var fseed: float = 0.2
	var post_lamp: bool; var lamp_ok: bool

var sign_count: int = 0; var light_count: int = 0; var plans: Array[Plan] = []
var _glow_mat: ShaderMaterial; var _sign_mat: StandardMaterial3D; var _metal_mat: StandardMaterial3D
var _lights: Array[OmniLight3D] = []; var _light_seed: PackedFloat32Array = PackedFloat32Array()
var _storm: float = 0.0; var _clock: float = 0.0

static func _overrides() -> Dictionary[String, Override]:
	return {
		"BlockAAwning": Override.new("-z", 1.6), "BlockBAwning": Override.new("-z", 1.6), "BackNorthEastPorch": Override.new("+x"),
		"BusStopWest": Override.new("", 0.0, "", "tube"), "BusStopEast": Override.new("", 0.0, "", "tube"), "SignalWalkRoof": Override.new("-x", -1.55),
		"CanneryFloor": Override.new("-z", -5.9, "wall"), "DryPassage": Override.new("", 0.0, "", "", 0.21),
		"Geometry/IntermodalYard/ThroughContainer/DryPassage": Override.new("-z", 0.0, "", "", 0.21),
		"FishExchangeRoof": Override.new("", 0.0, "", "", 0.47), "IceMarketRoof": Override.new("-x", -2.2),
		"CraneBase": Override.new("", 0.0, "post", "bulb", 0.0, 2.27, 0.06, true), "PicnicPavilion": Override.new("", 1.25),
		"Culvert": Override.new("+z", 0.0, "wall", "", 0.0, 3.22, 0.36), "Culvert2": Override.new("-z", 0.0, "wall", "", 0.0, 3.22, 0.36),
	}

static func install(level: Node3D) -> void:
	if PropMeshBuilder.should_skip_visuals(level) or level.has_node("ShelterBeacons"): return
	var node: ShelterBeacons = ShelterBeacons.new()
	node.name = "ShelterBeacons"; node.top_level = true; level.add_child(node)

func _ready() -> void:
	set_process(false); await get_tree().physics_frame; await get_tree().physics_frame
	if not is_inside_tree(): return
	var t0: int = Time.get_ticks_usec()
	plans = ShelterBeacons.plan(get_parent() as Node3D); _build(); set_process(true)
	Perf.mark("shelter beacons %d signs %d lamps %d lights %.1f ms" % [sign_count, plans.size(), light_count, (Time.get_ticks_usec() - t0) / 1000.0])

func _process(delta: float) -> void:
	_clock = fmod(_clock + delta, 1000.0)
	_storm = move_toward(_storm, clampf(WeatherManager.storm_intensity, 0.0, 1.0), delta * 0.4)
	_glow_mat.set_shader_parameter("storm", _storm); _glow_mat.set_shader_parameter("clock", _clock)
	var v: float = 0.7 + 0.3 * _storm; _sign_mat.albedo_color = Color(v, v, v)
	for i: int in _lights.size():
		_lights[i].light_energy = 1.6 * (0.3 + 0.7 * _storm) * flicker(_light_seed[i], _clock)

## Keep in sync with flicker() in shelter_glow.gdshader.
static func flicker(fseed: float, t: float) -> float:
	if fseed < 0.5:
		return 0.93 + 0.04 * sin(t * 3.1 + fseed * 40.0) + 0.03 * sin(t * 7.7 + fseed * 13.0)
	if fposmod(t * 0.23 + fseed * 0.71, 1.0) < 0.07 and fposmod(t * 0.61 + fseed * 0.37, 1.0) < 0.5:
		return lerpf(0.85, 0.18, float(fposmod(t * 13.0 + fseed, 1.0) < 0.5))
	return 1.0

static func plan(level: Node3D) -> Array[Plan]:
	var out: Array[Plan] = []
	if level == null or not level.is_inside_tree(): return out
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	var ovs: Dictionary[String, Override] = _overrides(); var def: Override = Override.new()
	var cols: Array[CollisionShape3D] = []; var items: Array[Plan] = []
	for node: Node in level.get_tree().get_nodes_in_group("shelter"):
		var area: Area3D = node as Area3D
		if area == null or not level.is_ancestor_of(area) or _skip_area(area): continue
		var col: CollisionShape3D = _box_col(area)
		if col == null: continue
		var p: Plan = Plan.new(); p.name = str(area.name)
		p.over = ovs.get(str(level.get_path_to(area)), ovs.get(p.name, def))
		var s: Vector3 = (col.shape as BoxShape3D).size; var b: Basis = col.global_transform.basis
		p.footprint = s.x * b.x.length() * s.z * b.z.length(); items.append(p); cols.append(col)
	var order: Array[int] = []; order.assign(range(items.size()))
	order.sort_custom(func(a: int, b: int) -> bool: return items[a].footprint > items[b].footprint)
	var lamps: Array[Vector3] = []
	for idx: int in order:
		var p: Plan = items[idx]
		if not _plan_area(space, cols[idx], p, level.global_position): continue
		p.lamp_ok = (p.lamp_roof < INF or p.post_lamp) and not lamps.any(func(l: Vector3) -> bool: return l.distance_to(p.lamp) < LAMP_MERGE_M)
		if p.lamp_ok: lamps.append(p.lamp)
		out.append(p)
	return out

static func _skip_area(area: Area3D) -> bool:
	var par: Node = area.get_parent()
	return str(area.name).begins_with("Canopy") or (par != null and par.is_in_group("tree_canopy_trunks"))

static func _box_col(area: Area3D) -> CollisionShape3D:
	for c: Node in area.get_children():
		var col: CollisionShape3D = c as CollisionShape3D
		if col and col.shape is BoxShape3D and not col.disabled: return col
	return null

static func _plan_area(space: PhysicsDirectSpaceState3D, col: CollisionShape3D, p: Plan, focus: Vector3) -> bool:
	var xf: Transform3D = col.global_transform; var size: Vector3 = (col.shape as BoxShape3D).size
	var ax: Vector3 = Vector3(xf.basis.x.x, 0.0, xf.basis.x.z); var az: Vector3 = Vector3(xf.basis.z.x, 0.0, xf.basis.z.z)
	if ax.length() < 0.01 or az.length() < 0.01: return false
	var ex: float = size.x * 0.5 * xf.basis.x.length(); var ez: float = size.z * 0.5 * xf.basis.z.length(); var ey: float = size.y * 0.5 * xf.basis.y.length()
	ax = ax.normalized(); az = az.normalized(); p.center = xf.origin; var fy: float = INF
	for o: Vector2 in _FLOOR_OFFS:
		fy = minf(fy, PropMeshBuilder.ground_y(space, p.center + ax * ex * o.x + az * ez * o.y, p.center.y + ey * 0.5, p.center.y - ey - 1.5, INF))
	p.floor_y = fy if fy < INF else p.center.y - ey
	var probe_h: float = p.floor_y + clampf((p.center.y + ey - p.floor_y) * 0.62, 1.15, 2.0)
	_pick_face(space, p, ax, az, ex, ez, probe_h, focus)
	var face: Vector3 = Vector3(p.center.x, p.floor_y, p.center.z) + p.n * p.depth + p.side * p.over.shift
	_place_sign(space, p, face, probe_h); _place_lamp(space, p, face, probe_h)
	return true

static func _pick_face(space: PhysicsDirectSpaceState3D, p: Plan, ax: Vector3, az: Vector3, ex: float, ez: float, probe_h: float, focus: Vector3) -> void:
	var to_f: Vector3 = Vector3(focus.x - p.center.x, 0.0, focus.z - p.center.z)
	to_f = to_f.normalized() * float(to_f.length() > 0.5)
	var ns: Array[Vector3] = [ax, -ax, az, -az]; var sides: Array[Vector3] = [az, az, ax, ax]
	var ds: PackedFloat32Array = [ex, ex, ez, ez]; var ws: PackedFloat32Array = [ez * 2.0, ez * 2.0, ex * 2.0, ex * 2.0]
	var best_s: float = -INF
	for i: int in 4:
		var misses: int = 0
		for t: float in _PROBE_T:
			var f: Vector3 = Vector3(p.center.x, probe_h, p.center.z) + sides[i] * ws[i] * t
			misses += int(not PropMeshBuilder.ray_hit(space, f, f + ns[i] * (ds[i] + 0.6)).ok)
		var open_r: float = float(misses) / 5.0; var front: float = (ws[i] - ds[i] * 2.0) / (ws[i] + ds[i] * 2.0)
		var sc: float = open_r * (4.0 + 2.0 * front) + ns[i].dot(to_f) * 0.75 + 100.0 * float(p.over.face == _FACE_KEYS[i])
		if sc > best_s:
			best_s = sc; p.n = ns[i]; p.side = sides[i]; p.depth = ds[i]; p.width = ws[i]; p.open = open_r

static func _place_sign(space: PhysicsDirectSpaceState3D, p: Plan, face: Vector3, probe_h: float) -> void:
	var hang: Vector3 = face - p.n * 0.22
	var rl: float = PropMeshBuilder.ground_y(space, hang - p.side * 0.3, probe_h, p.floor_y + 10.0, INF)
	var rr: float = PropMeshBuilder.ground_y(space, hang + p.side * 0.3, probe_h, p.floor_y + 10.0, INF)
	var rlow: float = minf(rl, rr); var can_hang: bool = maxf(rl, rr) < INF and rlow - SIGN_SIZE - 0.04 >= p.floor_y + 1.95
	p.mount = p.over.mount if not p.over.mount.is_empty() else ("hang" if p.open >= 0.6 and can_hang else ("wall" if p.open < 0.6 else "post"))
	if p.mount == "hang":
		var top: float = minf(rlow - 0.03, p.floor_y + 3.4) - p.over.sign_drop
		p.sign_xf = Transform3D(Basis.looking_at(-p.n, Vector3.UP), Vector3(hang.x, top - SIGN_SIZE * 0.5, hang.z))
		p.rods = Vector2(rr - top, rl - top) if p.sign_xf.basis.x.dot(p.side) < 0.0 else Vector2(rl - top, rr - top)
	elif p.mount == "wall":
		var from: Vector3 = Vector3(face.x, p.floor_y + p.over.sign_height, face.z) + p.n * 1.6
		var h: PropMeshBuilder.RayHit = PropMeshBuilder.ray_hit(space, from, from - p.n * 2.4)
		if h.ok and h.normal.dot(p.n) > 0.6:
			var wn: Vector3 = Vector3(h.normal.x, 0.0, h.normal.z).normalized()
			p.sign_xf = Transform3D(Basis.looking_at(-wn, Vector3.UP), h.pos + wn * 0.046); return
		p.mount = "post"
	if p.mount == "post":
		p.post_base = _find_post(space, face, p); p.mount = "" if p.post_base == Vector3.INF else "post"
		p.sign_xf = Transform3D(Basis.looking_at(-p.n, Vector3.UP), p.post_base + Vector3.UP * p.over.sign_height)

static func _place_lamp(space: PhysicsDirectSpaceState3D, p: Plan, face: Vector3, probe_h: float) -> void:
	p.lamp_kind = p.over.lamp if not p.over.lamp.is_empty() else ("tube" if p.width >= 4.5 else "bulb")
	p.lamp = face - p.n * minf(0.75, p.depth * 0.55) + p.side * (minf(0.85, p.width * 0.22) * float(p.lamp_kind == "bulb"))
	p.lamp_roof = PropMeshBuilder.ground_y(space, p.lamp, probe_h, p.floor_y + 10.0, INF)
	if p.lamp_roof == INF:
		p.lamp = Vector3(p.center.x, p.floor_y, p.center.z)
		p.lamp_roof = PropMeshBuilder.ground_y(space, p.center, probe_h, p.floor_y + 10.0, INF)
	p.lamp.y = minf(p.lamp_roof - 0.08, p.floor_y + 4.2)
	p.post_lamp = p.mount == "post" and (p.over.post_lamp or p.lamp_roof == INF)
	if p.post_lamp:
		p.lamp = p.sign_xf.origin + Vector3.UP * 0.62 - p.n * 0.05; p.lamp_roof = p.lamp.y + 0.11

static func _find_post(space: PhysicsDirectSpaceState3D, face: Vector3, p: Plan) -> Vector3:
	var c: float = maxf(p.width * 0.5 - 0.55, 0.0); var probe: SphereShape3D = SphereShape3D.new(); probe.radius = 0.18
	for lat: float in [c, -c, c * 0.7, -c * 0.7, 0.0]:
		var at: Vector3 = face + p.n * 0.75 + p.side * lat
		var h: PropMeshBuilder.RayHit = PropMeshBuilder.ray_hit(space, Vector3(at.x, p.floor_y + 2.5, at.z), Vector3(at.x, p.floor_y - 1.5, at.z))
		if not h.ok or h.pos.y <= p.floor_y - 1.0 or h.pos.y >= p.floor_y + 0.4: continue
		var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
		q.shape = probe; q.collision_mask = 1; q.transform = Transform3D(Basis(), h.pos + Vector3.UP)
		if space.intersect_shape(q, 1).is_empty(): return h.pos
	return Vector3.INF

func _build() -> void:
	_glow_mat = PropMeshBuilder.make_glow_mat(); _sign_mat = PropMeshBuilder.make_sign_mat(SIGN_TEXTURE)
	_metal_mat = PropMeshBuilder.make_mat(Color("3b3d3f"), 0.55, 0.4)
	var mb: PropMeshBuilder = PropMeshBuilder.new()
	mb.register(_glow_mat, "Glow", false, 2.0); mb.register(_sign_mat, "Signs"); mb.register(_metal_mat, "Mounts")
	var web_l: bool = OS.has_feature("web") or WebMaterials.emulate_web_look()
	for i: int in plans.size():
		var p: Plan = plans[i]
		if not p.mount.is_empty(): _add_sign(mb, p); sign_count += 1
		if not p.lamp_ok: continue
		var kind: String = "neon" if p.name.contains("Awning") and p.over.lamp.is_empty() else p.lamp_kind
		p.fseed = fposmod(float(i + 1) * 0.618034, 0.49) + 0.5 * float(kind != "bulb")
		_add_fixture_and_pool(mb, p, kind)
		if _lights.size() < MAX_LIGHTS: _add_light(p, web_l)
	light_count = _lights.size(); mb.commit(self)

func _add_sign(mb: PropMeshBuilder, p: Plan) -> void:
	var h: float = SIGN_SIZE * 0.5; var two: bool = p.mount != "wall"; mb.frame = p.sign_xf
	mb.box(_metal_mat, Vector3(0.0, 0.0, -0.015 * float(not two)), Vector3(SIGN_SIZE + 0.06, SIGN_SIZE + 0.06, 0.025))
	mb.quad(_sign_mat, Vector3(0.0, 0.0, 0.035), Vector3.RIGHT * h, Vector3.UP * h, Vector3.BACK)
	if two: mb.quad(_sign_mat, Vector3(0.0, 0.0, -0.035), Vector3.LEFT * h, Vector3.UP * h, Vector3.FORWARD)
	if p.mount == "hang":
		mb.box(_metal_mat, Vector3(-0.3, h + p.rods.x * 0.5, 0.0), Vector3(0.03, p.rods.x, 0.03))
		mb.box(_metal_mat, Vector3(0.3, h + p.rods.y * 0.5, 0.0), Vector3(0.03, p.rods.y, 0.03))
	elif p.mount == "post":
		var top: float = p.lamp.y + 0.11 if p.post_lamp else p.sign_xf.origin.y + h
		mb.frame = Transform3D(p.sign_xf.basis, Vector3(p.post_base.x, (p.post_base.y + top) * 0.5, p.post_base.z) - p.sign_xf.basis.z * 0.05)
		mb.box(_metal_mat, Vector3.ZERO, Vector3(0.08, top - p.post_base.y, 0.08))
	mb.frame = Transform3D.IDENTITY

func _add_fixture_and_pool(mb: PropMeshBuilder, p: Plan, kind: String) -> void:
	var basis: Basis = Basis(p.side, Vector3.UP, p.side.cross(Vector3.UP)).orthonormalized()
	var wire: float = p.lamp_roof - p.lamp.y - 0.05
	if wire > 0.08 and wire < 6.0: mb.box(_metal_mat, p.lamp + Vector3.UP * (0.05 + wire * 0.5), Vector3(0.045, wire, 0.045))
	mb.frame = Transform3D(basis, p.lamp); var halo_r: float = 0.55
	match kind:
		"tube":
			p.tint = TUBE; halo_r = 0.85; var l: float = clampf(p.width * 0.3, 1.0, 1.8)
			mb.box(_metal_mat, Vector3(0.0, 0.045, 0.0), Vector3(l + 0.08, 0.04, 0.16))
			mb.glow(_glow_mat, Vector3.ZERO, Vector3(l, 0.05, 0.08), p.tint, p.fseed)
		"neon":
			p.tint = NEON_PINK; halo_r = 0.9; var l: float = clampf(p.width * 0.5, 1.6, 4.0)
			mb.frame = Transform3D(basis, p.lamp + p.n * 0.25)
			mb.glow(_glow_mat, Vector3.ZERO, Vector3(l, 0.045, 0.045), p.tint, p.fseed)
			mb.glow(_glow_mat, Vector3(0.0, -0.12, 0.0), Vector3(l * 0.92, 0.035, 0.035), WARM, p.fseed)
		_:
			mb.box(_metal_mat, Vector3(0.0, 0.08, 0.0), Vector3(0.2, 0.06, 0.2))
			mb.glow(_glow_mat, Vector3(0.0, -0.02, 0.0), Vector3(0.13, 0.16, 0.13), Color(1.0, 0.86, 0.6), p.fseed)
	mb.frame = Transform3D.IDENTITY; mb.halo(_glow_mat, p.lamp, halo_r, p.tint * 0.16, p.fseed)
	var back: float = minf(p.depth * 1.6, 4.5); var along: float = clampf(back + 1.8, 2.5, 9.0)
	var mid: Vector3 = Vector3(p.center.x, p.floor_y + p.over.pool_lift, p.center.z) + p.n * (p.depth + (1.8 - back) * 0.5)
	mb.pool(_glow_mat, mid, p.side * clampf(p.width * 1.1 + 1.0, 2.8, 10.0) * 0.5, p.n * along * 0.5, Color(1.0, 0.48, 0.17) * 0.2, p.fseed)

func _add_light(p: Plan, web: bool) -> void:
	var light: OmniLight3D = OmniLight3D.new()
	light.position = to_local(p.lamp - Vector3.UP * 0.25); light.light_color = p.tint.lerp(WARM, 0.4)
	light.omni_range = clampf(maxf(p.width, p.depth * 2.0) * 0.7 + 1.0, 3.5, 7.0)
	light.omni_attenuation = 1.3; light.shadow_enabled = false; light.light_specular = 0.6
	light.distance_fade_enabled = true; light.distance_fade_begin = lerpf(30.0, 18.0, float(web))
	light.distance_fade_length = lerpf(10.0, 8.0, float(web)); light.light_energy = 0.0
	add_child(light); _lights.append(light); _light_seed.append(p.fseed)
