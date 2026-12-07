extends Node3D
## Pinecrest, Halloween night 1987: Civil Defense triage corner, lane cordon,
## boarded storefronts, cleared houses, cancelled parade bunting/pails/bike,
## dropped luggage, and flares. Visual-only; 5 batched draw calls.

const ATLAS: Texture2D = preload("res://assets/textures/story_pinecrest_signs.png")
const ATLAS_PX: float = 512.0
const CELLS: Dictionary[String, Rect2] = {
	"board_quarantine": Rect2(0, 0, 256, 96), "board_parade": Rect2(256, 0, 256, 96),
	"board_decon_r": Rect2(0, 96, 256, 96), "board_decon_l": Rect2(256, 96, 256, 96),
	"ply_a": Rect2(0, 192, 128, 64), "ply_b": Rect2(128, 192, 128, 64),
	"search_x": Rect2(256, 192, 128, 64), "board_evac": Rect2(384, 192, 128, 64),
	"tape_q": Rect2(0, 256, 512, 16), "tape_cd": Rect2(0, 272, 512, 16),
	"flyer_parade": Rect2(0, 288, 64, 80), "flyer_cd": Rect2(64, 288, 64, 80),
	"newspaper": Rect2(128, 288, 96, 64), "clipboard": Rect2(224, 288, 48, 64),
	"drum_label": Rect2(272, 288, 64, 64), "hazmat_label": Rect2(336, 288, 64, 32),
	"folder": Rect2(336, 320, 64, 32), "sign_road_closed": Rect2(400, 288, 112, 48),
	"sign_parade_route": Rect2(400, 336, 112, 48), "sign_evac_route": Rect2(0, 368, 96, 64),
	"banner_checkin": Rect2(96, 368, 160, 48), "stripes_ow": Rect2(256, 368, 128, 16),
	"white": Rect2(448, 448, 64, 64),
}
const ORANGE: Color = Color("e2762a"); const CD_YELLOW: Color = Color("e6bd33"); const HAZMAT: Color = Color("e0642a")
const STEEL: Color = Color("8d969b"); const DARK: Color = Color("23272c"); const WOOD: Color = Color("b08a5c")
const SAND: Color = Color("9c8a66"); const SAND_DK: Color = Color("85744f"); const DUCT: Color = Color("b6b2a6")
const TABLE: Color = Color("cfc6ae"); const WHITE: Color = Color("eee8da"); const PUMPKIN: Color = Color("e8731f")
const BLACK: Color = Color("1a1a1c")

var prop_count: int = 0
var _b: PropMeshBuilder
var _m_atlas: StandardMaterial3D
var _m_flare: ShaderMaterial
var _m_lamp: ShaderMaterial
var _m_cone: ShaderMaterial
var _m_shadow: StandardMaterial3D
var _wuv: Rect2
var _space: PhysicsDirectSpaceState3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: float = 0.0
var _level: Node3D

static func install(level: Node3D) -> void:
	if PropMeshBuilder.should_skip_visuals(level) or level.has_node("PinecrestStory"): return
	var node: Node3D = load("res://props/story/pinecrest_story.gd").new() as Node3D
	node.name = "PinecrestStory"; node.top_level = true; level.add_child(node)

func _ready() -> void:
	set_process(false); _level = get_parent() as Node3D
	await get_tree().physics_frame; await get_tree().physics_frame
	if not is_inside_tree(): return
	var t0: int = Time.get_ticks_usec()
	_rng.seed = 1031; _space = get_world_3d().direct_space_state
	_b = PropMeshBuilder.new(PropMeshBuilder.is_web())
	_wuv = Rect2(_uv("white").get_center(), Vector2.ZERO)
	_m_atlas = PropMeshBuilder.make_mat(Color.WHITE, 0.9, 0.0, 0.0, true)
	_m_atlas.albedo_texture = ATLAS; _m_atlas.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	_m_flare = PropMeshBuilder.make_glow_mat(2.2, 1.0, 22.0, 34.0)
	_m_lamp = PropMeshBuilder.make_glow_mat(1.7, 1.0, 22.0, 34.0)
	_m_cone = PropMeshBuilder.make_glow_mat(2.2, 1.0, 22.0, 34.0)
	_m_shadow = PropMeshBuilder.make_mat(Color.WHITE, 1.0, 0.0, 0.0, true)
	_m_shadow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; _m_shadow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_b.register(_m_atlas, "Props"); _b.register(_m_flare, "FlareGlow", false, 2.0)
	_b.register(_m_lamp, "WorklampGlow", false, 2.0); _b.register(_m_cone, "BarricadeLampGlow", false, 2.0)
	_b.register(_m_shadow, "Shadows")
	_triage_corner(); _lane_checkpoint(); _storefronts(); _houses()
	_parade_route(); _parked_luggage(); _town_square(); _gas_station_corner(); _weathering()
	var calls: int = _b.commit(self, false, true); set_process(true)
	Perf.mark("pinecrest story %d props %d draws %.1f ms" % [prop_count, calls, (Time.get_ticks_usec() - t0) / 1000.0])

func _process(delta: float) -> void:
	_t = fmod(_t + delta, 1000.0)
	var f: float = 0.80 + 0.13 * sin(_t * 13.7) + 0.08 * sin(_t * 31.3 + 1.7) + 0.06 * sin(_t * 57.1 + 0.4)
	_m_flare.set_shader_parameter("energy", 2.2 * f)
	_m_cone.set_shader_parameter("energy", 2.6 * lerpf(0.04, 1.0, float(fmod(_t * 1.1, 1.0) < 0.3)))
	_m_lamp.set_shader_parameter("clock", _t)

func _uv(cell: String) -> Rect2:
	var r: Rect2 = CELLS[cell]
	return Rect2((r.position + Vector2(0.5, 0.5)) / ATLAS_PX, (r.size - Vector2.ONE) / ATLAS_PX)

func _gp(x: float, z: float, lift: float = 0.012) -> Vector3:
	return Vector3(x, PropMeshBuilder.ground_y(_space, Vector3(x, 0.0, z)) + lift, z)

func _box(c: Vector3, sz: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> void: _b.box(_m_atlas, c, sz, col, rot, false, _wuv)
func _cyl(c: Vector3, r: float, h: float, col: Color, rot: Vector3 = Vector3.ZERO, sides: int = 8, tr: float = 1.0, cell: String = "") -> void:
	_b.cyl(_m_atlas, c, r, h, Color.WHITE if not cell.is_empty() else col, tr, rot, sides, false, _uv(cell) if not cell.is_empty() else _wuv)
func _beam(a: Vector3, b: Vector3, th: float, col: Color) -> void: _b.beam(_m_atlas, a, b, th, col, false, _wuv)

func _panel(c: Vector3, sz: Vector3, col: Color, cell: String, two_sided: bool = false, top_face: bool = false) -> void:
	_box(c, sz, col)
	if top_face:
		_b.quad(_m_atlas, c + Vector3(0.0, sz.y * 0.5 + 0.002, 0.0), Vector3.RIGHT * (sz.x * 0.5), Vector3.FORWARD * (sz.z * 0.5), Vector3.UP, Color.WHITE, _uv(cell))
	else:
		_b.quad(_m_atlas, c + Vector3(0.0, 0.0, sz.z * 0.5 + 0.002), Vector3.RIGHT * (sz.x * 0.5), Vector3.UP * (sz.y * 0.5), Vector3.BACK, Color.WHITE, _uv(cell))
		if two_sided:
			_b.quad(_m_atlas, c - Vector3(0.0, 0.0, sz.z * 0.5 + 0.002), Vector3.LEFT * (sz.x * 0.5), Vector3.UP * (sz.y * 0.5), Vector3.FORWARD, Color.WHITE, _uv(cell))

func _at(pos: Vector2, yaw: float, lift: float = -0.008, tilt: Basis = Basis.IDENTITY, blob_r: Vector2 = Vector2.ZERO, alpha: float = 0.0) -> Transform3D:
	var g: float = PropMeshBuilder.ground_y(_space, Vector3(pos.x, 0.0, pos.y))
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)) * tilt, Vector3(pos.x, g + lift, pos.y))
	_b.frame = xf; prop_count += 1
	if alpha > 0.0:
		var saved: Transform3D = _b.frame; _b.frame = Transform3D.IDENTITY
		_blob(Vector3(pos.x, g + 0.012, pos.y), blob_r.x, blob_r.y, alpha); _b.frame = saved
	return xf

func _blob(c: Vector3, rx: float, rz: float, alpha: float) -> void:
	var st: SurfaceTool = _b.register(_m_shadow); var sides: int = 6 if _b.web else 8; var w: Vector2 = _wuv.position
	for i: int in sides:
		var a0: float = TAU * float(i) / float(sides); var a1: float = TAU * float(i + 1) / float(sides)
		var pts: Array[Vector3] = [c, c + Vector3(cos(a1) * rx, 0.0, sin(a1) * rz), c + Vector3(cos(a0) * rx, 0.0, sin(a0) * rz)]
		var cols: Array[Color] = [Color(0.0, 0.0, 0.0, alpha), Color(0.0, 0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0, 0.0)]
		for k: int in 3: st.set_normal(Vector3.UP); st.set_color(cols[k]); st.set_uv(w); st.add_vertex(pts[k])

func _sag(a: Vector3, b: Vector3, sag: float, segs: int = 8) -> Array[Vector3]:
	var n: int = maxi(3, segs / 2) if _b.web else segs; var out: Array[Vector3] = []
	for i: int in n + 1:
		var t: float = float(i) / float(n); var p: Vector3 = a.lerp(b, t); p.y -= 4.0 * sag * t * (1.0 - t); out.append(p)
	return out

func _drape(a: Vector3, touch: Vector3, end: Vector3) -> Array[Vector3]:
	var n: int = 3 if _b.web else 6; var out: Array[Vector3] = []
	for i: int in n + 1:
		var t: float = float(i) / float(n); var p: Vector3 = a.lerp(touch, t)
		p.y = lerpf(a.y, touch.y, 1.0 - pow(1.0 - t, 2.2)); out.append(p)
	var mid: Vector3 = touch.lerp(end, 0.5) + Vector3(_rng.randf_range(-0.15, 0.15), 0.0, _rng.randf_range(-0.15, 0.15))
	mid.y = touch.y; out.append(mid); out.append(end)
	return out

func _ribbon(pts: Array[Vector3], width: float = 0.08, cell: String = "tape_q", flat: bool = false) -> void:
	_b.frame = Transform3D.IDENTITY; prop_count += 1
	var rect: Rect2 = _uv(cell) if cell != "white" else _wuv
	for i: int in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]; var b: Vector3 = pts[i]; var d: Vector3 = b - a; var l: float = d.length()
		if l < 0.001: continue
		var dir: Vector3 = d / l
		var side: Vector3 = dir.cross(Vector3.UP) if flat else Vector3.UP - dir * dir.dot(Vector3.UP)
		if side.length() < 0.05: side = Vector3.RIGHT
		side = side.normalized() * (width * 0.5)
		var n: Vector3 = dir.cross(side).normalized()
		if flat and n.y < 0.0:  # flip both so r x u == n and the flat cable faces up
			n = -n
			side = -side
		_b.quad(_m_atlas, (a + b) * 0.5 + n * 0.001, dir * (l * 0.5), side, n, Color.WHITE, rect)
		if not flat: _b.quad(_m_atlas, (a + b) * 0.5 - n * 0.001, -dir * (l * 0.5), side, -n, Color(0.9, 0.9, 0.9), rect)

func _bunting(pts: Array[Vector3], missing: float = 0.2, flat: bool = false) -> void:
	_b.frame = Transform3D.IDENTITY; prop_count += 1
	var st: SurfaceTool = _b.register(_m_atlas); var w: Vector2 = _wuv.position
	for i: int in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]; var b: Vector3 = pts[i]; _beam(a, b, 0.028, DARK)
		var l: float = a.distance_to(b); var steps: int = maxi(1, int(l / 0.5)); var dir: Vector3 = (b - a) / maxf(l, 0.001)
		for k: int in steps:
			if _rng.randf() < missing: continue
			var p: Vector3 = a.lerp(b, (float(k) + 0.5) / float(steps)); var col: Color = PUMPKIN if (i + k) % 2 == 0 else BLACK
			var droop: Vector3 = dir.cross(Vector3.UP).normalized() * 0.28 if flat else Vector3.DOWN * 0.42
			var v0: Vector3 = p - dir * 0.17; var v1: Vector3 = p + dir * 0.17; var v2: Vector3 = p + droop
			var n: Vector3 = (v1 - v0).cross(v2 - v0).normalized()
			for v: Vector3 in [v0, v1, v2]: st.set_normal(n); st.set_color(col); st.set_uv(w); st.add_vertex(v)
			for v: Vector3 in [v0, v2, v1]: st.set_normal(-n); st.set_color(col.darkened(0.15)); st.set_uv(w); st.add_vertex(v)

func _sawhorse(at: Vector2, yaw: float, knocked: bool = false, lamp: bool = false) -> Transform3D:
	var xf: Transform3D = _at(at, yaw, 0.26 if knocked else -0.01, Basis(Vector3.RIGHT, deg_to_rad(84.0)) if knocked else Basis.IDENTITY, Vector2(0.85, 0.45), 0.38)
	_panel(Vector3(0.0, 0.88, 0.0), Vector3(1.5, 0.2, 0.03), WHITE, "stripes_ow", true)
	for sx: float in [-0.62, 0.62]:
		_beam(Vector3(sx, 0.8, 0.0), Vector3(sx + signf(sx) * 0.04, 0.0, -0.32), 0.045, WOOD)
		_beam(Vector3(sx, 0.8, 0.0), Vector3(sx + signf(sx) * 0.04, 0.0, 0.32), 0.045, WOOD)
		_box(Vector3(sx, 0.3, 0.0), Vector3(0.05, 0.05, 0.42), WOOD)
	if lamp and not knocked:
		_box(Vector3(-0.55, 1.05, 0.0), Vector3(0.12, 0.14, 0.1), Color("d9b225"))
		_b.glow(_m_cone, Vector3(-0.55, 1.17, 0.0), Vector3(0.15, 0.12, 0.15), Color(1.0, 0.62, 0.12), 0.2, Vector3(90.0, 0.0, 0.0), true, 8)
		_b.frame = Transform3D.IDENTITY; _b.halo(_m_cone, xf * Vector3(-0.55, 1.17, 0.0), 0.2, Color(1.0, 0.6, 0.12), 0.2)
	_b.frame = Transform3D.IDENTITY; return xf

func _cone(at: Vector2, yaw: float, fallen: bool = false, lamp: bool = false) -> void:
	var xf: Transform3D = _at(at, yaw, 0.16 if fallen else -0.01, Basis(Vector3.FORWARD, deg_to_rad(76.0)) if fallen else Basis.IDENTITY, Vector2(0.32, 0.32), 0.35)
	_box(Vector3(0.0, 0.02, 0.0), Vector3(0.38, 0.04, 0.38), BLACK)
	_cyl(Vector3(0.0, 0.27, 0.0), 0.15, 0.46, ORANGE, Vector3.ZERO, 8, 0.25)
	_cyl(Vector3(0.0, 0.3, 0.0), 0.118, 0.1, WHITE, Vector3.ZERO, 8, 0.82)
	if lamp and not fallen:
		_box(Vector3(0.0, 0.55, 0.0), Vector3(0.12, 0.14, 0.1), Color("d9b225"))
		_b.glow(_m_cone, Vector3(0.0, 0.67, 0.0), Vector3(0.15, 0.12, 0.15), Color(1.0, 0.62, 0.12), 0.2, Vector3(90.0, 0.0, 0.0), true, 8)
		_b.frame = Transform3D.IDENTITY; _b.halo(_m_cone, xf * Vector3(0.0, 0.67, 0.0), 0.2, Color(1.0, 0.6, 0.12), 0.2)
	_b.frame = Transform3D.IDENTITY

func _flare(at: Vector2, yaw: float) -> void:
	var xf: Transform3D = _at(at, yaw, 0.0)
	_cyl(Vector3(0.0, 0.02, 0.0), 0.02, 0.26, Color("c9302a"), Vector3(0.0, 0.0, 90.0), 6)
	_b.glow(_m_flare, Vector3(0.14, 0.02, 0.0), Vector3(0.032, 0.04, 0.032), Color(1.0, 0.45, 0.3), 0.2, Vector3(0.0, 0.0, 90.0), true, 5)
	_box(Vector3(0.2, 0.012, 0.0), Vector3(0.08, 0.012, 0.05), Color("4a3a32"))
	var tp: Vector3 = xf * Vector3(0.16, 0.03, 0.0); _b.frame = Transform3D.IDENTITY
	_b.halo(_m_flare, tp + Vector3(0.0, 0.05, 0.0), 0.22, Color(1.0, 0.2, 0.1), 0.2)
	_b.pool(_m_flare, Vector3(tp.x, tp.y + 0.005, tp.z), Vector3.RIGHT * 1.6, Vector3.BACK * 1.6, Color(0.42, 0.067, 0.034), 0.2)

func _paper(at: Vector2, yaw: float, cell: String, sz: Vector2, fold: float = 0.0) -> void:
	_at(at, yaw, 0.004 + _rng.randf() * 0.004)
	_b.quad(_m_atlas, Vector3(0.0, fold * 0.25, 0.0), Vector3.RIGHT * (sz.x * 0.5), Vector3.FORWARD * (sz.y * 0.5), Vector3.UP, WHITE, _uv(cell))
	_b.frame = Transform3D.IDENTITY

func _scatter(c: Vector2, rad: float, count: int, cells: PackedStringArray) -> void:
	var n: int = count / 2 if _b.web else count
	for i: int in n:
		var a: float = _rng.randf() * TAU; var r: float = sqrt(_rng.randf()) * rad; var cell: String = cells[i % cells.size()]
		var sz: Vector2 = Vector2(0.58, 0.39) if cell == "newspaper" else (Vector2(0.22, 0.28) if cell.begins_with("flyer") else Vector2(0.3, 0.2))
		_paper(c + Vector2(cos(a), sin(a)) * r, _rng.randf() * 360.0, cell, sz, 0.03 * float(i % 3 == 0))

func _wall_board(center: Vector3, n: Vector3, wd: float, back: float, sz: Vector2, cell: String, roll: float = 0.0) -> void:
	var right: Vector3 = Vector3.UP.cross(n).normalized(); var pc: Vector3 = center + n * (wd - n.dot(center))
	_b.frame = Transform3D(Basis(n, deg_to_rad(roll)) * Basis(right, Vector3.UP, n), pc + n * (back + 0.011)); prop_count += 1
	_panel(Vector3.ZERO, Vector3(sz.x, sz.y, 0.022), WOOD, cell)
	if back > 0.03:
		_box(Vector3(-0.42 * sz.x, sz.y * 0.32, -back * 0.5 - 0.011), Vector3(0.05, 0.09, back), WOOD.darkened(0.1))
		_box(Vector3(0.42 * sz.x, sz.y * 0.32, -back * 0.5 - 0.011), Vector3(0.05, 0.09, back), WOOD.darkened(0.1))
	_b.frame = Transform3D.IDENTITY

func _x_tape(center: Vector3, n: Vector3, wd: float, back: float, sz: Vector2, col: Color = DUCT, cell: String = "white", w: float = 0.06) -> void:
	var right: Vector3 = Vector3.UP.cross(n).normalized(); var pc: Vector3 = center + n * (wd - n.dot(center)) + n * back
	var diag: float = sz.length(); var ang: float = rad_to_deg(atan2(sz.y, sz.x)); var rect: Rect2 = _uv(cell) if cell != "white" else _wuv
	_b.frame = Transform3D(Basis(right, Vector3.UP, n), pc); prop_count += 1
	for s: float in [-1.0, 1.0]:
		var b2: Basis = Basis(Vector3.BACK, deg_to_rad(s * ang))
		_b.quad(_m_atlas, Vector3(0.0, 0.0, 0.002 + 0.001 * float(s > 0.0)), b2 * Vector3.RIGHT * (diag * 0.5), b2 * Vector3.UP * (w * 0.5), Vector3.BACK, col, rect)
	_b.frame = Transform3D.IDENTITY

func _sandbag_wall(at: Vector2, yaw: float, bags: int, rows: int) -> void:
	_at(at, yaw, -0.01, Basis.IDENTITY, Vector2(float(bags) * 0.3, 0.3), 0.3)
	for r: int in rows:
		var cnt: int = bags - (r % 2)
		for i: int in cnt:
			var c: Vector3 = Vector3((float(i) - float(cnt - 1) * 0.5) * 0.57, float(r) * 0.2, _rng.randf_range(-0.03, 0.03))
			var col: Color = SAND if (i + r) % 2 == 0 else SAND_DK; var ry: Vector3 = Vector3(0.0, _rng.randf_range(-4.5, 4.5), 0.0)
			_box(c + Vector3(0.0, 0.09, 0.0), Vector3(0.56, 0.18, 0.33), col, ry)
			_box(c + Vector3(0.0, 0.19, 0.0), Vector3(0.46, 0.04, 0.26), col.lightened(0.05), ry)
	_b.frame = Transform3D.IDENTITY

func _hazmat_case(at: Vector2, yaw: float, open: bool) -> void:
	_at(at, yaw, -0.01, Basis.IDENTITY, Vector2(0.4, 0.32), 0.4)
	if not open:
		_panel(Vector3(0.0, 0.12, 0.0), Vector3(0.56, 0.24, 0.4), HAZMAT, "hazmat_label", false, true)
		_box(Vector3(0.0, 0.12, 0.215), Vector3(0.2, 0.04, 0.03), BLACK)
		_box(Vector3(-0.2, 0.17, 0.205), Vector3(0.05, 0.05, 0.015), STEEL); _box(Vector3(0.2, 0.17, 0.205), Vector3(0.05, 0.05, 0.015), STEEL)
	else:
		_box(Vector3(0.0, 0.07, 0.0), Vector3(0.56, 0.14, 0.4), HAZMAT)
		_box(Vector3(0.0, 0.32, -0.26), Vector3(0.56, 0.06, 0.4), HAZMAT, Vector3(-112.0, 0.0, 0.0))
		for sx: float in [-0.14, 0.12]:
			_cyl(Vector3(sx, 0.16, 0.04), 0.07, 0.05, Color("3b4045"), Vector3.ZERO, 7)
			_cyl(Vector3(sx + 0.06, 0.17, 0.09), 0.03, 0.06, Color("5d6469"), Vector3(68.0, 0.0, 0.0), 6)
		_box(Vector3(0.0, 0.155, -0.1), Vector3(0.36, 0.04, 0.12), WHITE)
	_b.frame = Transform3D.IDENTITY

func _drum(at: Vector2, yaw: float, col: Color, tipped: bool = false) -> void:
	_at(at, yaw, 0.28 if tipped else -0.01, Basis(Vector3.FORWARD, PI * 0.5) if tipped else Basis.IDENTITY, Vector2(0.45, 0.45), 0.4)
	_cyl(Vector3(0.0, 0.44, 0.0), 0.29, 0.86, col, Vector3.ZERO, 10, 1.0, "drum_label")
	for y: float in [0.03, 0.44, 0.85]: _cyl(Vector3(0.0, y, 0.0), 0.3, 0.035, col.darkened(0.25), Vector3.ZERO, 10)
	_b.frame = Transform3D.IDENTITY

func _candy_pail(at: Vector2, yaw: float, spill: int = 6) -> void:
	_at(at, yaw, -0.005, Basis.IDENTITY, Vector2(0.28, 0.28), 0.25)
	_cyl(Vector3(0.0, 0.14, 0.0), 0.14, 0.22, PUMPKIN, Vector3(90.0, 0.0, 0.0), 12, 1.12)
	_cyl(Vector3(0.0, 0.14, 0.11), 0.156, 0.02, Color("8a3c12"), Vector3(90.0, 0.0, 0.0), 12)
	_box(Vector3(-0.05, 0.275, 0.03), Vector3(0.04, 0.006, 0.04), BLACK); _box(Vector3(0.05, 0.275, 0.03), Vector3(0.04, 0.006, 0.04), BLACK)
	_box(Vector3(0.0, 0.275, -0.04), Vector3(0.1, 0.006, 0.025), BLACK)
	_beam(Vector3(-0.13, 0.15, 0.06), Vector3(0.0, 0.12, 0.2), 0.012, BLACK); _beam(Vector3(0.0, 0.12, 0.2), Vector3(0.13, 0.15, 0.06), 0.012, BLACK)
	var cols: Array[Color] = [Color("f25c78"), Color("ffd24a"), Color("5ad9c4"), Color("b774e8"), Color("f2efe6"), Color("e8731f")]
	for i: int in (spill / 2 if _b.web else spill):
		_box(Vector3(_rng.randf_range(-0.22, 0.22), 0.015, 0.14 + _rng.randf() * 0.42), Vector3(0.07, 0.025, 0.04), cols[i % 6], Vector3(0.0, _rng.randf() * 180.0, 0.0))
	_b.frame = Transform3D.IDENTITY

func _triage_corner() -> void:
	_sandbag_wall(Vector2(-25.95, 16.92), 0.0, 5, 3); _sandbag_wall(Vector2(-24.05, 17.9), 90.0, 3, 2)
	_at(Vector2(-26.6, 17.3), 0.0, -0.02, Basis(Vector3.RIGHT, deg_to_rad(-24.0)))
	_panel(Vector3(0.0, 0.24, 0.0), Vector3(1.4, 0.42, 0.012), Color.WHITE, "banner_checkin")
	_at(Vector2(-25.4, 19.7), 14.0, 0.37, Basis(Vector3.RIGHT, deg_to_rad(-90.0)), Vector2(1.0, 0.5), 0.4)
	_box(Vector3(0.0, 0.72, 0.0), Vector3(1.83, 0.04, 0.76), TABLE); _box(Vector3(0.0, 0.69, 0.0), Vector3(1.75, 0.03, 0.7), STEEL.darkened(0.2))
	for sx: float in [-0.72, 0.72]:
		_cyl(Vector3(sx, 0.35, -0.3), 0.016, 0.68, STEEL, Vector3.ZERO, 5); _cyl(Vector3(sx, 0.35, 0.3), 0.016, 0.68, STEEL, Vector3.ZERO, 5)
		_cyl(Vector3(sx, 0.08, 0.0), 0.014, 0.6, STEEL, Vector3(90.0, 0.0, 0.0), 5)
	for ch: Vector4 in [Vector4(-27.15, 20.75, 205.0, 0.0), Vector4(-23.85, 21.05, 60.0, 1.0)]:
		var cc: Color = Color("6f6a5e") if ch.w < 0.5 else Color("5d6670")
		_at(Vector2(ch.x, ch.y), ch.z, 0.22 if ch.w > 0.5 else -0.01, Basis(Vector3.RIGHT, deg_to_rad(-96.0)) if ch.w > 0.5 else Basis.IDENTITY, Vector2(0.32, 0.32), 0.3)
		_box(Vector3(0.0, 0.45, 0.0), Vector3(0.42, 0.03, 0.4), cc); _box(Vector3(0.0, 0.78, -0.2), Vector3(0.4, 0.22, 0.025), cc)
		for sx: float in [-0.19, 0.19]:
			_beam(Vector3(sx, 0.0, 0.2), Vector3(sx, 0.9, -0.21), 0.022, STEEL); _beam(Vector3(sx, 0.0, -0.2), Vector3(sx, 0.45, 0.15), 0.022, STEEL)
	for cf: Vector4 in [Vector4(-24.75, 18.75, 30.0, 1.0), Vector4(-26.5, 21.35, 140.0, 1.0), Vector4(-25.9, 18.5, 75.0, 0.0), Vector4(-24.2, 20.2, 190.0, 0.0), Vector4(-26.9, 19.2, 12.0, 0.0)]:
		_at(Vector2(cf.x, cf.y), cf.z, 0.0)
		_panel(Vector3(0.0, 0.008, 0.0), Vector3(0.23, 0.016, 0.32) if cf.w > 0.5 else Vector3(0.34, 0.016, 0.24), Color("7a5530") if cf.w > 0.5 else Color("c9a865"), "clipboard" if cf.w > 0.5 else "folder", false, true)
	_scatter(Vector2(-25.3, 20.0), 2.4, 12, PackedStringArray(["flyer_cd", "flyer_cd", "folder", "newspaper"]))
	_hazmat_case(Vector2(-23.2, 18.35), 28.0, false); _hazmat_case(Vector2(-22.85, 19.65), -24.0, true)
	_drum(Vector2(-22.42, 16.86), 15.0, CD_YELLOW); _drum(Vector2(-23.3, 21.5), 70.0, CD_YELLOW, true); _drum(Vector2(-22.45, 22.75), -15.0, CD_YELLOW.darkened(0.1), true)
	_triage_power_and_cordon()

func _triage_power_and_cordon() -> void:
	_at(Vector2(-29.05, 17.45), 8.0, -0.01, Basis.IDENTITY, Vector2(0.45, 0.35), 0.45)
	_box(Vector3(0.0, 0.24, 0.0), Vector3(0.62, 0.36, 0.42), Color("b23a2e")); _box(Vector3(0.08, 0.46, 0.0), Vector3(0.3, 0.1, 0.26), Color("b23a2e").darkened(0.15))
	for sx: float in [-0.33, 0.33]:
		_beam(Vector3(sx, 0.0, -0.22), Vector3(sx, 0.54, -0.22), 0.03, BLACK); _beam(Vector3(sx, 0.0, 0.22), Vector3(sx, 0.54, 0.22), 0.03, BLACK)
		_beam(Vector3(sx, 0.54, -0.22), Vector3(sx, 0.54, 0.22), 0.03, BLACK)
	_cyl(Vector3(0.16, 0.53, 0.05), 0.04, 0.04, BLACK)
	var la: Vector2 = Vector2(-27.95, 18.35); var aim: Vector2 = Vector2(-25.4, 19.7) - la; var yaw: float = rad_to_deg(atan2(aim.x, aim.y))
	var xf: Transform3D = _at(la, yaw, -0.01)
	for i: int in 3:
		var a: float = TAU * float(i) / 3.0 + 0.5
		_beam(Vector3(0.0, 1.0, 0.0), Vector3(cos(a) * 0.5, 0.0, sin(a) * 0.5), 0.03, Color("3b3f44"))
	_beam(Vector3(0.0, 1.0, 0.0), Vector3(0.0, 1.72, 0.0), 0.035, Color("3b3f44"))
	_box(Vector3(0.0, 1.82, 0.02), Vector3(0.36, 0.26, 0.16), Color("d9b225"), Vector3(28.0, 0.0, 0.0))
	_b.glow(_m_lamp, Vector3(0.0, 1.778, 0.10), Vector3(0.3, 0.2, 0.02), Color(1.0, 0.9, 0.7), 0.2, Vector3(28.0, 0.0, 0.0))
	_box(Vector3(0.0, 1.94, 0.11), Vector3(0.38, 0.025, 0.2), Color("3b3f44"), Vector3(28.0, 0.0, 0.0))
	_b.frame = Transform3D.IDENTITY; _b.halo(_m_lamp, xf * Vector3(0.0, 1.76, 0.13), 0.55, Color(1.0, 0.78, 0.45), 0.2)
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw)
	_b.pool(_m_lamp, _gp(-25.6, 19.6, 0.035), ax[0] * 3.0, ax[1] * 2.3, Color(0.85, 0.52, 0.22) * 0.42, 0.2)
	_ribbon([_gp(-28.8, 17.6), _gp(-28.5, 17.95), _gp(-28.3, 18.1), _gp(-28.05, 18.3)], 0.075, "white", true)
	var st: Transform3D = _sawhorse(Vector2(-29.1, 23.1), 96.0, false, true); _sawhorse(Vector2(-23.75, 23.55), 72.0, true)
	_ribbon(_drape(st * Vector3(0.75, 0.88, 0.0), _gp(-27.0, 23.85, 0.01), _gp(-25.6, 23.7, 0.01)))
	var dump: Vector3 = Vector3(-20.67, 0.95, 21.15); _box(dump, Vector3(0.07, 0.06, 0.07), Color("d8be3a"))
	_ribbon(_drape(dump, _gp(-21.15, 21.45, 0.01), _gp(-21.75, 22.1, 0.01)))
	_cone(Vector2(-28.3, 21.7), 0.0, false, true); _cone(Vector2(-21.95, 19.2), 0.0, false, true); _cone(Vector2(-27.6, 22.6), 40.0, true)

func _lane_checkpoint() -> void:
	var west: Transform3D = _sawhorse(Vector2(-3.55, -9.75), 4.0, false, true)
	var east: Transform3D = _sawhorse(Vector2(3.6, -10.15), -9.0, false, true)
	_sawhorse(Vector2(-0.9, -9.2), 21.0, true)
	var rc: Vector3 = west * Vector3(0.1, 0.0, 0.36)
	_b.frame = Transform3D(west.basis * Basis(Vector3.RIGHT, deg_to_rad(-24.0)), Vector3(rc.x, PropMeshBuilder.ground_y(_space, rc) - 0.02, rc.z))
	_panel(Vector3(0.0, 0.24, 0.0), Vector3(1.05, 0.45, 0.014), STEEL, "sign_road_closed"); _b.frame = Transform3D.IDENTITY
	var wa: Vector3 = west * Vector3(-0.75, 0.9, 0.0); var ea: Vector3 = east * Vector3(0.75, 0.9, 0.0)
	var wp: Vector3 = Vector3(-12.0, 1.05, -8.8) + Vector3(wa.x + 12.0, 0.0, wa.z + 8.8).normalized() * 0.16
	var ep: Vector3 = Vector3(12.0, 1.05, -8.8) + Vector3(ea.x - 12.0, 0.0, ea.z + 8.8).normalized() * 0.16
	_box(wp, Vector3(0.07, 0.06, 0.07), Color("d8be3a")); _box(ep, Vector3(0.07, 0.06, 0.07), Color("d8be3a"))
	_ribbon(_sag(wa, wp, 0.32, 10)); _ribbon(_sag(ea, ep, 0.22, 10))
	_ribbon(_drape(west * Vector3(0.75, 0.9, 0.0), _gp(-2.0, -10.35), _gp(-1.05, -10.85)))
	_ribbon(_drape(east * Vector3(-0.75, 0.9, 0.0), _gp(2.35, -10.55), _gp(1.45, -11.2)))
	_cone(Vector2(4.35, -8.7), 0.0, false, true); _cone(Vector2(1.95, -8.75), 120.0, true)
	_cone(Vector2(-2.3, -11.45), -30.0, true); _cone(Vector2(-4.2, -11.3), 0.0)
	_flare(Vector2(0.9, -10.05), 35.0); _flare(Vector2(-1.75, -8.7), -70.0)
	_paper(Vector2(-3.1, -12.8), 20.0, "newspaper", Vector2(0.58, 0.39)); _paper(Vector2(3.4, -13.9), 140.0, "flyer_cd", Vector2(0.22, 0.28), 0.03)

func _storefronts() -> void:
	var n: Vector3 = Vector3.FORWARD; var w: float = -10.0
	for x: float in [-40.55, -35.45]: _x_tape(Vector3(x, 1.83, 0.0), n, w, 0.33, Vector2(1.5, 1.72))
	_x_tape(Vector3(-30.95, 1.69, 0.0), n, w, 0.205, Vector2(2.5, 1.75))
	_x_tape(Vector3(9.15, 1.78, 0.0), n, w, 0.27, Vector2(2.1, 1.5))
	_x_tape(Vector3(5.15, 1.67, 0.0), n, w, 0.25, Vector2(1.1, 1.6), Color.WHITE, "tape_q", 0.07)
	var b_p: Array[Vector4] = [Vector4(-25.05, 1.72, 0.205, -1.5), Vector4(0.45, 1.92, 0.235, 1.0), Vector4(11.75, 2.06, 0.235, -2.0), Vector4(21.74, 1.86, 0.27, 1.5), Vector4(22.2, 1.0, 0.3, -3.0)]
	var b_s: PackedVector2Array = [Vector2(2.3, 0.86), Vector2(1.9, 0.71), Vector2(2.3, 0.86), Vector2(2.3, 0.86), Vector2(1.4, 0.6)]
	var b_c: PackedStringArray = ["board_parade", "board_decon_r", "board_quarantine", "board_decon_l", "ply_a"]
	for i: int in b_p.size(): _wall_board(Vector3(b_p[i].x, b_p[i].y, 0.0), n, w, b_p[i].z, b_s[i], b_c[i], b_p[i].w)

func _houses() -> void:
	var paths: PackedStringArray = ["Geometry/Houses/MainNorthEast2/Building", "Geometry/Houses/HouseNorth/Building", "Geometry/Houses/BackNorthEast/Building"]
	var offs: PackedVector2Array = [Vector2(0.1, -0.65), Vector2(0.0, 1.2), Vector2(-0.86, -1.0)]
	for i: int in paths.size():
		var body: Node3D = _level.get_node_or_null(paths[i]) as Node3D
		if body == null: continue
		var sh: CollisionShape3D = body.get_node_or_null("Collision") as CollisionShape3D
		if sh == null or not (sh.shape is BoxShape3D): continue
		var fr: float = (sh.shape as BoxShape3D).size.z * 0.5 + sh.position.z; var xf: Transform3D = body.global_transform
		var n: Vector3 = (xf.basis * Vector3.BACK); n.y = 0.0; n = n.normalized(); var wd: float = n.dot(xf * Vector3(0.0, 0.0, fr))
		_wall_board(xf * Vector3(offs[i].x, 1.45, fr), n, wd, 0.32, Vector2(1.25, 0.62), "board_evac", offs[i].y)
		_wall_board(xf * Vector3(offs[i].x - 1.75, 1.55, fr), n, wd, 0.25, Vector2(0.84, 0.42), "search_x", 2.0)

func _parade_route() -> void:
	for sp: Vector4 in [Vector4(-34.0, -27.0, 0.0, 0.15), Vector4(34.0, 27.0, 0.0, 0.28), Vector4(-12.0, -9.0, 0.45, 0.2)]:
		var np: Vector2 = Vector2(sp.x, -8.8); var s2: Vector2 = Vector2(sp.y, 6.32); var d: Vector2 = (s2 - np).normalized()
		var a: Vector3 = Vector3(np.x + d.x * 0.14, 5.0, np.y + d.y * 0.14); var b: Vector3 = Vector3(s2.x - d.x * 0.09, 3.8, s2.y - d.y * 0.09)
		_box(a, Vector3(0.07, 0.06, 0.07), Color("d8be3a")); _box(b, Vector3(0.07, 0.06, 0.07), Color("d8be3a"))
		if sp.z <= 0.0:
			_bunting(_sag(a, b, 0.55, 12), sp.w)
		else:
			var brk: Vector3 = a.lerp(b, sp.z) - Vector3(0.0, 0.6, 0.0); var hang: Array[Vector3] = _sag(a, brk, 0.25, 6); hang.append(brk + Vector3(0.25, -1.7, 0.1))
			_bunting(hang, 0.2)
			var ft: Vector3 = _gp(s2.x - 0.5, s2.y - 0.65, 0.01); _bunting([b, b.lerp(ft, 0.5) + Vector3(-0.15, 0.0, -0.1), ft], 0.3)
			_bunting([ft, _gp(s2.x - 2.0, s2.y - 1.15, 0.01)], 0.3, true)
	var ps_p: Array[Vector3] = [Vector3(-48.6, -8.75, 6.0), Vector3(23.0, -8.85, -4.0), Vector3(-22.6, -8.8, 3.0)]
	var ps_t: Array[Vector2] = [Vector2(5.0, 13.0), Vector2(0.0, -9.0), Vector2(-7.0, 0.0)]
	var ps_s: PackedVector2Array = [Vector2(0.95, 0.41), Vector2(0.72, 0.48), Vector2(0.72, 0.48)]
	var ps_c: PackedStringArray = ["sign_parade_route", "sign_evac_route", "sign_evac_route"]
	for i: int in 3:
		_at(Vector2(ps_p[i].x, ps_p[i].y), ps_p[i].z, -0.32, Basis(Vector3.FORWARD, deg_to_rad(ps_t[i].y)) * Basis(Vector3.RIGHT, deg_to_rad(ps_t[i].x)))
		_box(Vector3(0.0, 1.125, 0.0), Vector3(0.055, 2.25, 0.055), STEEL.darkened(0.15))
		_panel(Vector3(0.0, 2.2 - ps_s[i].y * 0.5, 0.04), Vector3(ps_s[i].x, ps_s[i].y, 0.014), STEEL, ps_c[i])
	_at(Vector2(-40.6, -6.1), 22.0, -0.005, Basis.IDENTITY, Vector2(0.6, 0.4), 0.3)
	var bc: Color = Color("7c4696")
	for wx: float in [-0.42, 0.42]: _cyl(Vector3(wx, 0.035, 0.0), 0.24, 0.06, BLACK, Vector3.ZERO, 10); _cyl(Vector3(wx, 0.07, 0.0), 0.06, 0.03, STEEL, Vector3.ZERO, 6)
	_beam(Vector3(-0.42, 0.08, 0.0), Vector3(-0.05, 0.08, -0.3), 0.035, bc); _beam(Vector3(-0.05, 0.08, -0.3), Vector3(0.36, 0.08, -0.34), 0.035, bc)
	_beam(Vector3(-0.05, 0.08, 0.0), Vector3(-0.05, 0.08, -0.3), 0.035, bc); _beam(Vector3(-0.42, 0.08, 0.0), Vector3(-0.05, 0.08, 0.0), 0.035, bc)
	_beam(Vector3(0.42, 0.08, 0.0), Vector3(0.36, 0.08, -0.34), 0.035, bc); _beam(Vector3(0.36, 0.08, -0.34), Vector3(0.3, 0.14, -0.62), 0.03, STEEL)
	_beam(Vector3(0.12, 0.14, -0.62), Vector3(0.48, 0.14, -0.62), 0.03, STEEL); _box(Vector3(-0.16, 0.1, -0.38), Vector3(0.5, 0.06, 0.12), Color("2b2b33"))
	for i: int in 3: _box(Vector3(0.58 + float(i) * 0.04, 0.02, -0.60 + float(i) * 0.05), Vector3(0.22, 0.01, 0.015), [Color("f2c230"), Color("e8731f"), bc][i], Vector3(0.0, 34.0 + float(i) * 17.0, 0.0))
	for p: Vector3 in [Vector3(-39.35, -5.3, 160.0), Vector3(-15.3, -6.45, 35.0), Vector3(21.2, -6.9, -110.0), Vector3(39.2, -6.2, 80.0)]: _candy_pail(Vector2(p.x, p.y), p.z, 7)
	_at(Vector2(8.6, -6.55), 30.0, -0.005, Basis.IDENTITY, Vector2(0.4, 0.4), 0.2)
	for i: int in 4: _box(Vector3(_rng.randf_range(-0.2, 0.2), 0.03 + float(i) * 0.015, _rng.randf_range(-0.2, 0.2)), Vector3(_rng.randf_range(0.3, 0.5), 0.05, _rng.randf_range(0.25, 0.45)), Color("e9e4d6").darkened(float(i) * 0.05), Vector3(_rng.randf_range(-6.0, 6.0), _rng.randf_range(0.0, 180.0), 0.0))
	_at(Vector2(-0.6, -6.9), 15.0, -0.005, Basis.IDENTITY, Vector2(0.28, 0.28), 0.2)
	_cyl(Vector3(0.0, 0.012, 0.0), 0.24, 0.02, BLACK, Vector3.ZERO, 10); _cyl(Vector3(0.05, 0.13, 0.0), 0.11, 0.26, BLACK, Vector3(0.0, 0.0, 29.0), 8, 0.05)
	_scatter(Vector2(-20.0, -6.2), 3.0, 5, PackedStringArray(["flyer_parade"])); _scatter(Vector2(10.0, -6.2), 3.0, 5, PackedStringArray(["flyer_parade", "flyer_parade", "flyer_cd"]))
	_scatter(Vector2(-36.0, 2.5), 1.7, 4, PackedStringArray(["flyer_parade"])); _scatter(Vector2(30.0, -2.5), 1.7, 4, PackedStringArray(["flyer_parade", "newspaper"]))
	_flare(Vector2(-25.1, -2.15), 15.0); _flare(Vector2(-18.85, 0.35), -60.0); _flare(Vector2(11.35, 1.35), 100.0)
	_open_suitcase(Vector2(-24.95, 1.45), 75.0, Color("7a2f34"))

func _open_suitcase(at: Vector2, yaw: float, col: Color) -> void:
	_at(at, yaw, -0.005, Basis.IDENTITY, Vector2(0.45, 0.55), 0.3)
	_box(Vector3(0.0, 0.05, 0.0), Vector3(0.64, 0.1, 0.44), col); _box(Vector3(0.0, 0.05, -0.46), Vector3(0.64, 0.08, 0.44), col.darkened(0.08))
	_box(Vector3(0.0, 0.095, -0.46), Vector3(0.58, 0.01, 0.38), Color("8e5b66"))
	var cl: Array[Color] = [Color("d7cfc0"), Color("5a7ea6"), Color("b2493d"), Color("e7a43b"), Color("6d8c58")]
	for i: int in 5:
		var z: float = _rng.randf_range(-0.12, 0.5)
		_box(Vector3(_rng.randf_range(-0.22, 0.22), 0.11 if z < 0.2 else 0.02, z), Vector3(_rng.randf_range(0.2, 0.36), 0.03, _rng.randf_range(0.14, 0.3)), cl[i], Vector3(0.0, _rng.randf_range(-46.0, 46.0), 0.0))
	_b.frame = Transform3D.IDENTITY

func _parked_luggage() -> void:
	var lp: Array[Vector4] = [Vector4(-24.15, 29.35, 12.0, 1.0), Vector4(-24.0, 31.1, 80.0, 2.0), Vector4(-28.15, 44.35, 100.0, 3.0),
		Vector4(9.3, 37.2, -20.0, 0.0), Vector4(9.55, 36.35, 64.0, 1.0), Vector4(-40.1, 31.35, 15.0, 2.0), Vector4(16.0, 30.05, 95.0, 0.0), Vector4(-11.9, 44.6, -35.0, 2.0)]
	var lc: Array[Color] = [Color("c79a5a"), Color("3f8a64"), Color("6f9cc4"), Color("d0b06a"), Color("b04a58"), Color("c8553a"), Color("8a8f9c"), Color("5b7cc0")]
	for i: int in lp.size():
		var k: int = int(lp[i].w); var at: Vector2 = Vector2(lp[i].x, lp[i].y)
		if k == 3: _open_suitcase(at, lp[i].z, lc[i])
		elif k == 2:
			_at(at, lp[i].z, -0.006, Basis.IDENTITY, Vector2(0.4, 0.25), 0.35)
			_cyl(Vector3(0.0, 0.16, 0.0), 0.16, 0.66, lc[i], Vector3(0.0, 0.0, 90.0), 8)
			_cyl(Vector3(0.0, 0.16, 0.0), 0.165, 0.05, lc[i].darkened(0.3), Vector3(0.0, 0.0, 90.0), 8)
			_beam(Vector3(-0.16, 0.3, 0.0), Vector3(0.0, 0.36, 0.08), 0.03, BLACK); _beam(Vector3(0.0, 0.36, 0.08), Vector3(0.16, 0.3, 0.0), 0.03, BLACK)
		else:
			_at(at, lp[i].z, 0.105 if k == 0 else -0.006, Basis(Vector3.RIGHT, PI * 0.5) if k == 0 else Basis.IDENTITY, Vector2(0.4, 0.3), 0.35)
			_box(Vector3(0.0, 0.22, 0.0), Vector3(0.64, 0.44, 0.21), lc[i]); _box(Vector3(0.0, 0.22, 0.0), Vector3(0.652, 0.36, 0.222), lc[i].darkened(0.25))
			_box(Vector3(0.0, 0.47, 0.0), Vector3(0.18, 0.05, 0.035), BLACK)
			_box(Vector3(-0.08, 0.452, 0.0), Vector3(0.025, 0.03, 0.03), BLACK); _box(Vector3(0.08, 0.452, 0.0), Vector3(0.025, 0.03, 0.03), BLACK)
	_b.frame = Transform3D.IDENTITY; _candy_pail(Vector2(-40.4, 29.55), 200.0, 5)
	_flare(Vector2(-23.35, 30.25), 140.0); _flare(Vector2(10.3, 36.9), 20.0); _scatter(Vector2(-8.0, 36.0), 3.5, 4, PackedStringArray(["flyer_parade", "newspaper"]))

func _town_square() -> void:
	_candy_pail(Vector2(-47.45, 29.7), 210.0, 6); _candy_pail(Vector2(-47.6, 33.55), 120.0, 6)
	_at(Vector2(-58.35, 35.6), 30.0, -0.01, Basis.IDENTITY, Vector2(0.45, 0.45), 0.4)
	_cyl(Vector3(0.0, 0.38, 0.0), 0.38, 0.32, Color("e8e2d2"), Vector3(90.0, 0.0, 0.0), 12)
	_cyl(Vector3(0.0, 0.38, 0.0), 0.39, 0.22, Color("8c2a2a"), Vector3(90.0, 0.0, 0.0), 12)
	_beam(Vector3(0.25, 0.02, 0.4), Vector3(0.55, 0.02, 0.62), 0.025, Color("d8c8a0")); _b.frame = Transform3D.IDENTITY
	_scatter(Vector2(-52.0, 21.5), 3.0, 5, PackedStringArray(["flyer_parade"])); _scatter(Vector2(-58.0, 30.0), 2.5, 3, PackedStringArray(["flyer_parade", "flyer_cd"]))

func _gas_station_corner() -> void:
	_hazmat_case(Vector2(46.0, 29.55), -12.0, false); _drum(Vector2(47.35, 30.85), 35.0, CD_YELLOW, true)
	_cone(Vector2(35.55, 30.3), 60.0, true); _cone(Vector2(35.9, 31.6), 0.0, false, true)

func _weathering() -> void:
	for sp: Vector3 in [Vector3(-7.4, -20.0, 30.0), Vector3(6.9, -16.0, -50.0), Vector3(-9.0, -38.5, 80.0),
			Vector3(9.2, -45.5, 10.0), Vector3(36.0, -10.4, 120.0), Vector3(-44.0, -6.4, -15.0), Vector3(48.5, -6.0, 60.0)]:
		_paper(Vector2(sp.x, sp.y), sp.z, "newspaper", Vector2(0.58, 0.39), 0.03)
	_cone(Vector2(-52.6, 2.6), 15.0, true); _cone(Vector2(52.4, -2.3), 200.0, true); _cone(Vector2(31.6, -5.3), 90.0, true)
