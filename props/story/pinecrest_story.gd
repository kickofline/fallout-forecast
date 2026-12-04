extends Node3D
## Pinecrest, Halloween night 1987: the parade was hours away when Civil
## Defense cordoned the town and everybody left at once. Visual-only
## storytelling layered over the district:
##
## - a Civil Defense check-in/triage corner behind the Main Street shops
##   (overturned table, clipboards, sandbag half-wall, hazmat cases, CD water
##   drums, a tripod worklamp on a generator, flashing barricade cones)
## - the quarantine line across the mouth of Pinecrest Lane (sawhorses, snapped
##   and sagging tape tied off to the utility poles, ROAD CLOSED, road flares)
## - boarded and X-taped storefronts with painted stencil boards, and
##   EVACUATED / search-mark boards on the houses that were cleared
## - the cancelled parade: torn orange-and-black bunting over Main Street,
##   PARADE ROUTE and EVACUATION ROUTE signs knocked crooked, dropped candy
##   pails, costumes, flyers and a kid's bike
## - luggage dropped beside the parked cars, fallen cones, newspapers and
##   flickering flares with fake glow pools
##
## Placement is hand-authored from probed level positions, then every prop is
## dropped onto the real ground with a physics ray, so nothing floats.
## ZERO collision, ZERO navigation changes, ZERO dynamic lights. Everything is
## merged into one ArrayMesh per material (5 draw calls: one atlas material for
## every opaque prop, three additive glow materials sharing the shelter glow
## shader for the flares, battery lamps and worklamp, and soft contact
## shadows). No-op on headless dedicated servers. Built by DistrictDressing
## for Pinecrest only.

const ATLAS := preload("res://assets/textures/story_pinecrest_signs.png")
const GLOW_SHADER := preload("res://props/shelter_glow.gdshader")
const ATLAS_PX := 512.0

## Pixel rects in assets/textures/story_pinecrest_signs.png. Keep in sync with
## tools/art/gen_pinecrest_story_signs.py.
const CELLS := {
	"board_quarantine": Rect2(0, 0, 256, 96),
	"board_parade": Rect2(256, 0, 256, 96),
	"board_decon_r": Rect2(0, 96, 256, 96),
	"board_decon_l": Rect2(256, 96, 256, 96),
	"ply_a": Rect2(0, 192, 128, 64),
	"ply_b": Rect2(128, 192, 128, 64),
	"search_x": Rect2(256, 192, 128, 64),
	"board_evac": Rect2(384, 192, 128, 64),
	"tape_q": Rect2(0, 256, 512, 16),
	"tape_cd": Rect2(0, 272, 512, 16),
	"flyer_parade": Rect2(0, 288, 64, 80),
	"flyer_cd": Rect2(64, 288, 64, 80),
	"newspaper": Rect2(128, 288, 96, 64),
	"clipboard": Rect2(224, 288, 48, 64),
	"drum_label": Rect2(272, 288, 64, 64),
	"hazmat_label": Rect2(336, 288, 64, 32),
	"folder": Rect2(336, 320, 64, 32),
	"sign_road_closed": Rect2(400, 288, 112, 48),
	"sign_parade_route": Rect2(400, 336, 112, 48),
	"sign_evac_route": Rect2(0, 368, 96, 64),
	"banner_checkin": Rect2(96, 368, 160, 48),
	"stripes_ow": Rect2(256, 368, 128, 16),
	"white": Rect2(448, 448, 64, 64),
}

## One lit material for every opaque prop; the light sources (flare tips,
## battery lamps, worklamp lens) and their halos/pools share the unshaded
## additive shelter glow shader, so the Compatibility renderer adds no
## per-light passes for them.
enum { M_ATLAS, M_GLOW_FLARE, M_GLOW_LAMP, M_GLOW_CONE, M_SHADOW, M_COUNT }

const FACES := [
	[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0), "+z"],
	[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0), "-z"],
	[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0), "+x"],
	[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0), "-x"],
	[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1), "+y"],
	[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), "-y"],
]

# Palette.
const ORANGE := Color("e2762a")
const CD_YELLOW := Color("e6bd33")
const HAZMAT := Color("e0642a")
const STEEL := Color("8d969b")
const DARK := Color("23272c")
const WOOD := Color("b08a5c")
const SAND := Color("9c8a66")
const SAND_DK := Color("85744f")
const DUCT := Color("b6b2a6")
const TABLE := Color("cfc6ae")
const WHITE := Color("eee8da")
const PUMPKIN := Color("e8731f")
const BLACK := Color("1a1a1c")


class Buf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()

	func clear() -> void:
		v.clear()
		n.clear()
		c.clear()
		uv.clear()
		uv2.clear()


## Footprint of every placed prop (name, world AABB, check) for the probes.
var footprints: Array[Dictionary] = []
var prop_count := 0

var _bufs: Array[Buf] = []
var _stage: Array[Buf] = []
var _mats: Array[Material] = []
var _space: PhysicsDirectSpaceState3D
var _rng := RandomNumberGenerator.new()
var _web := false
var _t := 0.0
var _level: Node3D
var _uv_cache := {}


static func install(level: Node3D) -> void:
	if level == null or DisplayServer.get_name() == "headless":
		return
	var net := level.get_node_or_null("/root/Net")
	if net and net.get("dedicated"):
		return
	if level.has_node("PinecrestStory"):
		return
	var node: Node3D = load("res://props/story/pinecrest_story.gd").new()
	node.name = "PinecrestStory"
	node.top_level = true
	level.add_child(node)


func _ready() -> void:
	set_process(false)
	_level = get_parent() as Node3D
	# Level collision (CSG in particular) lands on a later physics tick.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	var started := Time.get_ticks_usec()
	_web = OS.has_feature("web") or WebMaterials.enabled()
	_rng.seed = 1031
	_space = get_world_3d().direct_space_state
	for i in M_COUNT:
		_bufs.append(Buf.new())
		_stage.append(Buf.new())
	_make_materials()
	_triage_corner()
	_lane_checkpoint()
	_storefronts()
	_houses()
	_parade_route()
	_parked_luggage()
	_town_square()
	_gas_station_corner()
	_weathering()
	var calls := _commit()
	set_process(true)
	var perf := get_node_or_null("/root/Perf")
	if perf and perf.has_method("mark"):
		perf.mark("pinecrest story %d props %d draws %.1f ms" % [prop_count, calls,
			(Time.get_ticks_usec() - started) / 1000.0])


func _process(delta: float) -> void:
	_t = fmod(_t + delta, 1000.0)
	# Road flares sputter; battery barricade lamps blink; the worklamp hums.
	var f := 0.80 + 0.13 * sin(_t * 13.7) + 0.08 * sin(_t * 31.3 + 1.7) + 0.06 * sin(_t * 57.1 + 0.4)
	(_mats[M_GLOW_FLARE] as ShaderMaterial).set_shader_parameter("energy", 2.2 * f)
	var blink := 1.0 if fmod(_t * 1.1, 1.0) < 0.3 else 0.04
	(_mats[M_GLOW_CONE] as ShaderMaterial).set_shader_parameter("energy", 2.6 * blink)
	(_mats[M_GLOW_LAMP] as ShaderMaterial).set_shader_parameter("clock", _t)


# ==============================================================================
# MATERIALS, BATCHING
# ==============================================================================

func _make_materials() -> void:
	_mats.resize(M_COUNT)
	var atlas := StandardMaterial3D.new()
	atlas.albedo_texture = ATLAS
	atlas.vertex_color_use_as_albedo = true
	atlas.vertex_color_is_srgb = true
	atlas.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	atlas.roughness = 0.9
	_mats[M_ATLAS] = atlas
	for m: int in [M_GLOW_FLARE, M_GLOW_LAMP, M_GLOW_CONE]:
		var g := ShaderMaterial.new()
		g.shader = GLOW_SHADER
		g.set_shader_parameter("storm", 1.0)
		g.set_shader_parameter("energy", 1.7 if m == M_GLOW_LAMP else 2.2)
		g.set_shader_parameter("fade_start", 22.0)
		g.set_shader_parameter("fade_length", 34.0)
		_mats[m] = g
	var shadow := StandardMaterial3D.new()
	shadow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow.vertex_color_use_as_albedo = true
	shadow.albedo_color = Color(1, 1, 1, 1)
	_mats[M_SHADOW] = shadow


func _commit() -> int:
	var calls := 0
	var names := ["Props", "FlareGlow", "WorklampGlow", "BarricadeLampGlow", "Shadows"]
	for m in M_COUNT:
		var b := _bufs[m]
		if b.v.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = b.v
		arrays[Mesh.ARRAY_NORMAL] = b.n
		arrays[Mesh.ARRAY_COLOR] = b.c
		arrays[Mesh.ARRAY_TEX_UV] = b.uv
		if _is_glow(m):
			arrays[Mesh.ARRAY_TEX_UV2] = b.uv2
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.name = names[m]
		mi.mesh = mesh
		mi.material_override = _mats[m]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if _is_glow(m):
			mi.extra_cull_margin = 2.0
		add_child(mi)
		calls += 1
		b.clear()
	return calls


static func _is_glow(m: int) -> bool:
	return m == M_GLOW_FLARE or m == M_GLOW_LAMP or m == M_GLOW_CONE


func _uv(cell: String) -> Rect2:
	if not _uv_cache.has(cell):
		var r: Rect2 = CELLS[cell]
		# Half-texel inset keeps nearest sampling inside the cell.
		_uv_cache[cell] = Rect2((r.position + Vector2(0.5, 0.5)) / ATLAS_PX, (r.size - Vector2.ONE) / ATLAS_PX)
	return _uv_cache[cell]


func _white() -> Vector2:
	var r := _uv("white")
	return r.get_center()


func _ground(x: float, z: float, top := 1.3) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, -2.0, z), 1)
	var hit := _space.intersect_ray(q)
	return float(hit.position.y) if hit else 0.0


# ==============================================================================
# STAGE: build a prop in local space (ground at y = 0), then place it
# ==============================================================================

func _tri(m: int, a: Vector3, b: Vector3, c: Vector3, n: Vector3, col: Color, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	# Godot front faces wind clockwise seen from the outside.
	if (c - a).cross(b - a).dot(n) < 0.0:
		var t := b
		b = c
		c = t
		var tu := ub
		ub = uc
		uc = tu
	var buf := _stage[m]
	buf.v.append(a)
	buf.v.append(b)
	buf.v.append(c)
	for i in 3:
		buf.n.append(n)
		buf.c.append(col)
	buf.uv.append(ua)
	buf.uv.append(ub)
	buf.uv.append(uc)


func _quad(m: int, p: Array, n: Vector3, col: Color, uvs: Array) -> void:
	_tri(m, p[0], p[1], p[2], n, col, uvs[0], uvs[1], uvs[2])
	_tri(m, p[0], p[2], p[3], n, col, uvs[0], uvs[2], uvs[3])


func _cell_uvs(cell: String, flip_u := false) -> Array:
	if cell.is_empty() or cell == "white":
		var w := _white()
		return [w, w, w, w]
	var r := _uv(cell)
	var l := r.position.x
	var rr := r.end.x
	if flip_u:
		var t := l
		l = rr
		rr = t
	# Corners in order: bottom-left, bottom-right, top-right, top-left.
	return [Vector2(l, r.end.y), Vector2(rr, r.end.y), Vector2(rr, r.position.y), Vector2(l, r.position.y)]


## Box centred at c. `cells` maps a face ("+z", "-y", ...) to an atlas cell.
func _box(c: Vector3, size: Vector3, col: Color, b := Basis.IDENTITY, cells := {}, m := M_ATLAS) -> void:
	var h := size * 0.5
	for f: Array in FACES:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var hn := absf(n.dot(h))
		var hu := absf(u.dot(h))
		var hv := absf(v.dot(h))
		var center := n * hn
		var pts := [
			c + b * (center - u * hu - v * hv),
			c + b * (center + u * hu - v * hv),
			c + b * (center + u * hu + v * hv),
			c + b * (center - u * hu + v * hv),
		]
		# Painted faces sample the atlas untinted; the rest take the prop colour.
		var face_col := Color.WHITE if cells.has(f[3]) else col
		if n.y < -0.5:
			face_col = col.darkened(0.35)
		_quad(m, pts, (b * n).normalized(), face_col, _cell_uvs(cells.get(f[3], "")))


## Cylinder along the basis Y axis, centred at c.
func _cyl(c: Vector3, r: float, h: float, col: Color, b := Basis.IDENTITY, sides := 8, top_ratio := 1.0,
		cell := "", m := M_ATLAS, caps := true) -> void:
	if _web:
		sides = maxi(5, sides - 2)
	var w := _white()
	var rect := _uv(cell) if not cell.is_empty() else Rect2()
	var rt := r * top_ratio
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var p := [
			c + b * (d0 * r + Vector3(0, -h * 0.5, 0)),
			c + b * (d1 * r + Vector3(0, -h * 0.5, 0)),
			c + b * (d1 * rt + Vector3(0, h * 0.5, 0)),
			c + b * (d0 * rt + Vector3(0, h * 0.5, 0)),
		]
		var mid := (d0 + d1).normalized()
		var n := (b * (mid * h + Vector3(0, r - rt, 0))).normalized()
		var uvs := [w, w, w, w]
		if not cell.is_empty():
			var u0 := rect.position.x + rect.size.x * float(i) / sides
			var u1 := rect.position.x + rect.size.x * float(i + 1) / sides
			uvs = [Vector2(u0, rect.end.y), Vector2(u1, rect.end.y), Vector2(u1, rect.position.y), Vector2(u0, rect.position.y)]
		_quad(m, p, n, Color.WHITE if not cell.is_empty() else col, uvs)
		if caps:
			var top := c + b * Vector3(0, h * 0.5, 0)
			var bot := c + b * Vector3(0, -h * 0.5, 0)
			_tri(m, top, p[3], p[2], (b * Vector3.UP).normalized(), col.darkened(0.12), w, w, w)
			_tri(m, bot, p[0], p[1], (b * Vector3.DOWN).normalized(), col.darkened(0.35), w, w, w)


## Paper lying on the ground: single-sided, slightly lifted, with a fold.
func _paper(c: Vector3, size: Vector2, yaw: float, cell: String, lift := 0.006, fold := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	var r := b * Vector3(size.x * 0.5, 0, 0)
	var f := b * Vector3(0, 0, size.y * 0.5)
	var uvs := _cell_uvs(cell)
	var p0 := c + Vector3(0, lift, 0) - r + f
	var p1 := c + Vector3(0, lift, 0) + r + f
	var p2 := c + Vector3(0, lift, 0) + r - f
	var p3 := c + Vector3(0, lift, 0) - r - f
	if fold > 0.0:
		# Raise the far edge (curled by the rain) about the middle line.
		var m0 := (p0 + p3) * 0.5
		var m1 := (p1 + p2) * 0.5
		var muv0: Vector2 = (uvs[0] + uvs[3]) * 0.5
		var muv1: Vector2 = (uvs[1] + uvs[2]) * 0.5
		var lift_v := Vector3(0, fold, 0)
		_quad(M_ATLAS, [p0, p1, m1, m0], Vector3.UP, WHITE, [uvs[0], uvs[1], muv1, muv0])
		var n2 := ((m1 - m0).cross((p2 + lift_v) - m1)).normalized()
		if n2.y < 0.0:
			n2 = -n2
		_quad(M_ATLAS, [m0, m1, p2 + lift_v, p3 + lift_v], n2, WHITE, [muv0, muv1, uvs[2], uvs[3]])
	else:
		_quad(M_ATLAS, [p0, p1, p2, p3], Vector3.UP, WHITE, uvs)


func _beam(a: Vector3, b: Vector3, thick: float, col: Color, m := M_ATLAS) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.002:
		return
	var dir := d / length
	var basis := Basis(Quaternion(Vector3.UP, dir)) if dir.y > -0.999 else Basis(Vector3.RIGHT, PI)
	_box((a + b) * 0.5, Vector3(thick, length, thick), col, basis, {}, m)


## Barrier tape (or a flat strip) along a polyline, double-sided, textured
## with a repeating cell.
func _ribbon(pts: Array, width: float, col: Color, cell := "tape_q", flat := false, twist := 0.0) -> void:
	var cell_len := width * (CELLS[cell] as Rect2).size.x / (CELLS[cell] as Rect2).size.y if cell != "white" else 1.0
	var rect := _uv(cell)
	var acc := _rng.randf() * cell_len
	for i in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]
		var b: Vector3 = pts[i]
		var d := b - a
		var length := d.length()
		if length < 0.001:
			continue
		var dir := d / length
		var side: Vector3
		if flat:
			side = dir.cross(Vector3.UP)
			if side.length() < 0.01:
				side = Vector3.RIGHT
		else:
			side = Vector3.UP - dir * dir.dot(Vector3.UP)
			if side.length() < 0.05:
				side = dir.cross(Vector3.RIGHT)
		side = side.normalized()
		if twist != 0.0:
			side = side.rotated(dir, twist * sin(float(i) * 1.7))
		side *= width * 0.5
		var n := dir.cross(side).normalized()
		if flat and n.y < 0.0:
			n = -n
		var done := 0.0
		while done < length - 0.0005:
			var u0 := fposmod(acc, cell_len) / cell_len
			var seg := minf(length - done, (1.0 - u0) * cell_len)
			seg = maxf(seg, 0.0005)
			var u1 := u0 + seg / cell_len
			var p0 := a + dir * done
			var p1 := a + dir * (done + seg)
			var ua := rect.position.x + rect.size.x * u0
			var ub := rect.position.x + rect.size.x * u1
			if cell == "white":
				ua = _white().x
				ub = ua
			var vt := rect.position.y if cell != "white" else _white().y
			var vb := rect.end.y if cell != "white" else _white().y
			var lift := n * 0.001
			_quad(M_ATLAS, [p0 - side + lift, p1 - side + lift, p1 + side + lift, p0 + side + lift], n, col,
				[Vector2(ua, vb), Vector2(ub, vb), Vector2(ub, vt), Vector2(ua, vt)])
			if not flat:
				_quad(M_ATLAS, [p1 - side - lift, p0 - side - lift, p0 + side - lift, p1 + side - lift], -n, col.darkened(0.1),
					[Vector2(ub, vb), Vector2(ua, vb), Vector2(ua, vt), Vector2(ub, vt)])
			done += seg
			acc += seg


func _sag(a: Vector3, b: Vector3, sag: float, segs := 8) -> Array:
	var n := maxi(3, segs / 2) if _web else segs
	var out := []
	for i in n + 1:
		var t := float(i) / n
		var p := a.lerp(b, t)
		p.y -= 4.0 * sag * t * (1.0 - t)
		out.append(p)
	return out


## A broken line: hangs from `a`, drops to the ground at `touch`, then lies
## along the ground to `end`.
func _drape(a: Vector3, touch: Vector3, end: Vector3, segs := 6) -> Array:
	var out := []
	var n := maxi(3, segs / 2) if _web else segs
	for i in n + 1:
		var t := float(i) / n
		var p := a.lerp(touch, t)
		# Hanging curve: steepest near the ground.
		p.y = lerpf(a.y, touch.y, 1.0 - pow(1.0 - t, 2.2))
		out.append(p)
	var mid := touch.lerp(end, 0.5) + Vector3(_rng.randf_range(-0.15, 0.15), 0, _rng.randf_range(-0.15, 0.15))
	mid.y = touch.y
	out.append(mid)
	out.append(end)
	return out


func _begin() -> void:
	for b in _stage:
		b.clear()


## Moves the staged prop to the world with `xform`, dropping it so its lowest
## vertex sits `sink` below the ground under xform.origin. Returns the final
## transform (shift baked in) so callers can place glows on its parts.
func _end(prop: String, xform: Transform3D, snap := true, sink := 0.008, blob := 0.0, check := true) -> Transform3D:
	var final := xform
	if snap:
		var lowest := INF
		for p in _stage[M_ATLAS].v:
			lowest = minf(lowest, (xform * p).y)
		if lowest < INF:
			var ground := _ground(xform.origin.x, xform.origin.z)
			final.origin.y += ground - sink - lowest
	var box := AABB()
	var first := true
	for m in M_COUNT:
		var s := _stage[m]
		if s.v.is_empty():
			continue
		var d := _bufs[m]
		var nb := final.basis.orthonormalized()
		var glow := _is_glow(m)
		for i in s.v.size():
			var p := final * s.v[i]
			d.v.append(p)
			d.n.append((nb * s.n[i]).normalized())
			if glow:
				# Fixture bodies: full-bright centre of the radial falloff, steady seed.
				var c := s.c[i]
				d.c.append(Color(c.r, c.g, c.b, 0.2))
				d.uv.append(Vector2(0.5, 0.5))
				d.uv2.append(Vector2.ZERO)
			else:
				d.c.append(s.c[i])
				d.uv.append(s.uv[i])
			if m != M_SHADOW:
				if first:
					box = AABB(p, Vector3.ZERO)
					first = false
				else:
					box = box.expand(p)
	if blob > 0.0 and not first:
		var g := _ground(box.get_center().x, box.get_center().z)
		_blob(Vector3(box.get_center().x, g, box.get_center().z), box.size.x * 0.5 + 0.12, box.size.z * 0.5 + 0.12, blob)
	footprints.append({"name": prop, "aabb": box, "check": check})
	prop_count += 1
	_begin()
	return final


func _place(pos: Vector2, yaw_deg: float, tilt := Basis.IDENTITY) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)) * tilt, Vector3(pos.x, 0, pos.y))


# ==============================================================================
# WORLD-SPACE EFFECTS (not staged)
# ==============================================================================

func _glow_vert(m: int, p: Vector3, col: Color, uv: Vector2, uv2: Vector2) -> void:
	var b := _bufs[m]
	b.v.append(p)
	b.n.append(Vector3.UP)
	b.c.append(col)
	b.uv.append(uv)
	b.uv2.append(uv2)


## A soft pool of light on the ground (additive, radial falloff in shader).
func _pool(m: int, center: Vector3, rx: float, rz: float, yaw: float, col: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	var c := center + Vector3(0, 0.035, 0)
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	# Pools are dimmer than the source so they tint the ground, not white it out.
	var tint := Color(col.r * 0.42, col.g * 0.42, col.b * 0.42, 0.2)
	var p := []
	for k: Vector2 in corners:
		p.append(c + b * Vector3(k.x * rx, 0, k.y * rz))
	for idx: int in [0, 1, 2, 0, 2, 3]:
		var k: Vector2 = corners[idx]
		_glow_vert(m, p[idx], tint, (k + Vector2.ONE) * 0.5, Vector2.ZERO)


## Camera-facing halo, expanded in view space by the shader (UV2).
func _halo(m: int, center: Vector3, radius: float, col: Color) -> void:
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	var tint := Color(col.r, col.g, col.b, 0.2)
	for idx: int in [0, 1, 2, 0, 2, 3]:
		var k: Vector2 = corners[idx]
		_glow_vert(m, center, tint, (k + Vector2.ONE) * 0.5, k * radius)


## Soft contact shadow under a prop.
func _blob(center: Vector3, rx: float, rz: float, alpha: float) -> void:
	var b := _bufs[M_SHADOW]
	var c := center + Vector3(0, 0.012, 0)
	var sides := 8 if not _web else 6
	var w := _white()
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var p0 := c + Vector3(cos(a0) * rx, 0, sin(a0) * rz)
		var p1 := c + Vector3(cos(a1) * rx, 0, sin(a1) * rz)
		# Clockwise from above.
		for pc: Array in [[c, Color(0, 0, 0, alpha)], [p1, Color(0, 0, 0, 0)], [p0, Color(0, 0, 0, 0)]]:
			b.v.append(pc[0])
			b.n.append(Vector3.UP)
			b.c.append(pc[1])
			b.uv.append(w)


# ==============================================================================
# PROP KIT (local space, ground at y = 0)
# ==============================================================================

## Type I barricade sawhorse: striped rail on two A-frame leg pairs.
func _sawhorse(lamp := false) -> void:
	var cells := {"+z": "stripes_ow", "-z": "stripes_ow"}
	_box(Vector3(0, 0.88, 0), Vector3(1.5, 0.2, 0.03), WHITE, Basis.IDENTITY, cells)
	for sx: float in [-0.62, 0.62]:
		for sz: float in [-1.0, 1.0]:
			_beam(Vector3(sx, 0.8, 0.0), Vector3(sx + signf(sx) * 0.04, 0.0, sz * 0.32), 0.045, WOOD)
		_box(Vector3(sx, 0.3, 0), Vector3(0.05, 0.05, 0.42), WOOD)
	if lamp:
		_barricade_lamp(Vector3(-0.55, 0.98, 0))


func _barricade_lamp(at: Vector3) -> void:
	_box(at + Vector3(0, 0.07, 0), Vector3(0.12, 0.14, 0.1), Color("d9b225"))
	_cyl(at + Vector3(0, 0.19, 0), 0.075, 0.12, Color(1.0, 0.62, 0.12), Basis(Vector3.RIGHT, PI * 0.5), 8, 1.0, "", M_GLOW_CONE)


func _cone(lamp := false) -> void:
	_box(Vector3(0, 0.02, 0), Vector3(0.38, 0.04, 0.38), BLACK)
	_cyl(Vector3(0, 0.27, 0), 0.15, 0.46, ORANGE, Basis.IDENTITY, 8, 0.25)
	_cyl(Vector3(0, 0.3, 0), 0.118, 0.1, WHITE, Basis.IDENTITY, 8, 0.82, "", M_ATLAS, false)
	if lamp:
		_barricade_lamp(Vector3(0, 0.48, 0))


func _sandbag(c: Vector3, yaw: float, col: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box(c + Vector3(0, 0.09, 0), Vector3(0.56, 0.18, 0.33), col, b)
	_box(c + Vector3(0, 0.19, 0), Vector3(0.46, 0.04, 0.26), col.lightened(0.05), b)
	_box(c + b * Vector3(0.29, 0.1, 0), Vector3(0.04, 0.12, 0.2), col.darkened(0.1), b)


## Bags along local X, `rows` high, half-offset per row.
func _sandbag_wall(length_bags: int, rows: int) -> void:
	for r in rows:
		var count := length_bags - (r % 2)
		for i in count:
			var x := (float(i) - float(count - 1) * 0.5) * 0.57
			var col := SAND if (i + r) % 2 == 0 else SAND_DK
			_sandbag(Vector3(x, float(r) * 0.2, _rng.randf_range(-0.03, 0.03)), _rng.randf_range(-0.08, 0.08), col)


func _folding_table() -> void:
	_box(Vector3(0, 0.72, 0), Vector3(1.83, 0.04, 0.76), TABLE)
	_box(Vector3(0, 0.69, 0), Vector3(1.75, 0.03, 0.7), STEEL.darkened(0.2))
	for sx: float in [-0.72, 0.72]:
		for sz: float in [-0.3, 0.3]:
			_cyl(Vector3(sx, 0.35, sz), 0.016, 0.68, STEEL, Basis.IDENTITY, 5, 1.0, "", M_ATLAS, false)
		_cyl(Vector3(sx, 0.08, 0), 0.014, 0.6, STEEL, Basis(Vector3.RIGHT, PI * 0.5), 5, 1.0, "", M_ATLAS, false)


func _folding_chair(col: Color) -> void:
	_box(Vector3(0, 0.45, 0), Vector3(0.42, 0.03, 0.4), col)
	_box(Vector3(0, 0.78, -0.2), Vector3(0.4, 0.22, 0.025), col)
	for sx: float in [-0.19, 0.19]:
		_beam(Vector3(sx, 0.0, 0.2), Vector3(sx, 0.9, -0.21), 0.022, STEEL)
		_beam(Vector3(sx, 0.0, -0.2), Vector3(sx, 0.45, 0.15), 0.022, STEEL)


func _hazmat_case(open := false) -> void:
	var cells := {"+y": "hazmat_label"}
	if not open:
		_box(Vector3(0, 0.12, 0), Vector3(0.56, 0.24, 0.4), HAZMAT, Basis.IDENTITY, cells)
		_box(Vector3(0, 0.12, 0.215), Vector3(0.2, 0.04, 0.03), BLACK)
		for sx: float in [-0.2, 0.2]:
			_box(Vector3(sx, 0.17, 0.205), Vector3(0.05, 0.05, 0.015), STEEL)
		return
	_box(Vector3(0, 0.07, 0), Vector3(0.56, 0.14, 0.4), HAZMAT)
	# Lid hinged open on the back edge, label up to the sky.
	var lid := Basis(Vector3.RIGHT, deg_to_rad(-112.0))
	_box(Vector3(0, 0.14, -0.2) + lid * Vector3(0, 0.03, 0.2), Vector3(0.56, 0.06, 0.4), HAZMAT, lid, {"-y": "hazmat_label"})
	# Respirators and sealed packs.
	for sx: float in [-0.14, 0.12]:
		_cyl(Vector3(sx, 0.16, 0.04), 0.07, 0.05, Color("3b4045"), Basis.IDENTITY, 7)
		_cyl(Vector3(sx + 0.06, 0.17, 0.09), 0.03, 0.06, Color("5d6469"), Basis(Vector3.RIGHT, 1.2), 6)
	_box(Vector3(0.0, 0.155, -0.1), Vector3(0.36, 0.04, 0.12), WHITE)


func _drum(col: Color, label := true) -> void:
	_cyl(Vector3(0, 0.44, 0), 0.29, 0.86, col, Basis.IDENTITY, 10, 1.0, "drum_label" if label else "", M_ATLAS, true)
	for y: float in [0.03, 0.44, 0.85]:
		_cyl(Vector3(0, y, 0), 0.3, 0.035, col.darkened(0.25), Basis.IDENTITY, 10, 1.0, "", M_ATLAS, false)


func _suitcase(col: Color, size := Vector3(0.64, 0.44, 0.21)) -> void:
	_box(Vector3(0, size.y * 0.5, 0), size, col)
	_box(Vector3(0, size.y * 0.5, 0), size + Vector3(0.012, -0.08, 0.012), col.darkened(0.25))
	_box(Vector3(0, size.y + 0.03, 0), Vector3(0.18, 0.05, 0.035), BLACK)
	for sx: float in [-0.08, 0.08]:
		_box(Vector3(sx, size.y + 0.012, 0), Vector3(0.025, 0.03, 0.03), BLACK)


func _open_suitcase(col: Color) -> void:
	_box(Vector3(0, 0.05, 0), Vector3(0.64, 0.1, 0.44), col)
	_box(Vector3(0, 0.05, -0.46), Vector3(0.64, 0.08, 0.44), col.darkened(0.08))
	_box(Vector3(0, 0.095, -0.46), Vector3(0.58, 0.01, 0.38), Color("8e5b66"))
	var clothes := [Color("d7cfc0"), Color("5a7ea6"), Color("b2493d"), Color("e7a43b"), Color("6d8c58")]
	for i in clothes.size():
		var x := _rng.randf_range(-0.22, 0.22)
		var z := _rng.randf_range(-0.12, 0.5)
		var y := 0.11 if z < 0.2 else 0.02
		_box(Vector3(x, y, z), Vector3(_rng.randf_range(0.2, 0.36), 0.03, _rng.randf_range(0.14, 0.3)), clothes[i],
			Basis(Vector3.UP, _rng.randf_range(-0.8, 0.8)))


func _duffel(col: Color) -> void:
	_cyl(Vector3(0, 0.16, 0), 0.16, 0.66, col, Basis(Vector3.FORWARD, PI * 0.5), 8)
	_cyl(Vector3(0, 0.16, 0), 0.165, 0.05, col.darkened(0.3), Basis(Vector3.FORWARD, PI * 0.5), 8, 1.0, "", M_ATLAS, false)
	_beam(Vector3(-0.16, 0.3, 0.0), Vector3(0.0, 0.36, 0.08), 0.03, BLACK)
	_beam(Vector3(0.0, 0.36, 0.08), Vector3(0.16, 0.3, 0.0), 0.03, BLACK)


## Plastic jack-o'-lantern trick-or-treat pail lying on its side, candy spilled
## out of the mouth towards local +Z.
func _candy_pail(spill := 6) -> void:
	var tip := Basis(Vector3.RIGHT, PI * 0.5)
	_cyl(Vector3(0, 0.14, 0), 0.14, 0.22, PUMPKIN, tip, 12, 1.12)
	# Dark mouth rim so the open end reads as a pail.
	_cyl(Vector3(0, 0.14, 0.11), 0.156, 0.02, Color("8a3c12"), tip, 12, 1.0, "", M_ATLAS, false)
	var face := Vector3(0.0, 0.14, 0.0)
	for sx: float in [-0.05, 0.05]:
		_box(face + Vector3(sx, 0.135, 0.03), Vector3(0.04, 0.006, 0.04), BLACK)
	_box(face + Vector3(0, 0.135, -0.04), Vector3(0.1, 0.006, 0.025), BLACK)
	_beam(Vector3(-0.13, 0.15, 0.06), Vector3(0.0, 0.12, 0.2), 0.012, BLACK)
	_beam(Vector3(0.0, 0.12, 0.2), Vector3(0.13, 0.15, 0.06), 0.012, BLACK)
	var colors := [Color("f25c78"), Color("ffd24a"), Color("5ad9c4"), Color("b774e8"), Color("f2efe6"), Color("e8731f")]
	for i in (spill / 2 if _web else spill):
		var p := Vector3(_rng.randf_range(-0.22, 0.22), 0.015, 0.14 + _rng.randf() * 0.42)
		_box(p, Vector3(0.07, 0.025, 0.04), colors[i % colors.size()], Basis(Vector3.UP, _rng.randf() * PI))


## Kid's banana-seat bike lying on its left side (wheels flat).
func _kid_bike(col: Color) -> void:
	for wx: float in [-0.42, 0.42]:
		_cyl(Vector3(wx, 0.035, 0), 0.24, 0.06, BLACK, Basis.IDENTITY, 10)
		_cyl(Vector3(wx, 0.07, 0), 0.06, 0.03, STEEL, Basis.IDENTITY, 6)
	# Frame in the ground plane (bike lying down): along X, up the frame is -Z.
	_beam(Vector3(-0.42, 0.08, 0), Vector3(-0.05, 0.08, -0.3), 0.035, col)
	_beam(Vector3(-0.05, 0.08, -0.3), Vector3(0.36, 0.08, -0.34), 0.035, col)
	_beam(Vector3(-0.05, 0.08, 0), Vector3(-0.05, 0.08, -0.3), 0.035, col)
	_beam(Vector3(-0.42, 0.08, 0), Vector3(-0.05, 0.08, 0), 0.035, col)
	_beam(Vector3(0.42, 0.08, 0), Vector3(0.36, 0.08, -0.34), 0.035, col)
	_beam(Vector3(0.36, 0.08, -0.34), Vector3(0.3, 0.14, -0.62), 0.03, STEEL)
	_beam(Vector3(0.12, 0.14, -0.62), Vector3(0.48, 0.14, -0.62), 0.03, STEEL)
	_box(Vector3(-0.16, 0.1, -0.38), Vector3(0.5, 0.06, 0.12), Color("2b2b33"), Basis.IDENTITY)
	# Handlebar streamers.
	for i in 3:
		var a := Vector3(0.48, 0.14, -0.62)
		_box(a + Vector3(0.1 + i * 0.04, -0.12, 0.02 + i * 0.05), Vector3(0.22, 0.01, 0.015),
			[Color("f2c230"), Color("e8731f"), Color("7c4696")][i], Basis(Vector3.UP, 0.6 + i * 0.3))


func _flare() -> Vector3:
	_cyl(Vector3(0, 0.02, 0), 0.02, 0.26, Color("c9302a"), Basis(Vector3.FORWARD, PI * 0.5), 6)
	_cyl(Vector3(0.14, 0.02, 0), 0.016, 0.04, Color(1.0, 0.45, 0.3), Basis(Vector3.FORWARD, PI * 0.5), 5, 1.0, "", M_GLOW_FLARE)
	_box(Vector3(0.2, 0.012, 0.0), Vector3(0.08, 0.012, 0.05), Color("4a3a32"))
	return Vector3(0.16, 0.03, 0)


func _post_sign(cell: String, size: Vector2, height := 2.25) -> void:
	_box(Vector3(0, height * 0.5, 0), Vector3(0.055, height, 0.055), STEEL.darkened(0.15))
	var top := height - size.y * 0.5 - 0.05
	_box(Vector3(0, top, 0.04), Vector3(size.x, size.y, 0.014), STEEL, Basis.IDENTITY, {"+z": cell})
	for y: float in [top - size.y * 0.3, top + size.y * 0.3]:
		_box(Vector3(0, y, 0.05), Vector3(0.03, 0.03, 0.012), STEEL)


func _tripod_lamp() -> Vector3:
	# Legs from a hub at 1.0 m to feet on a 0.5 m circle; lamp head looks +Z.
	var hub := Vector3(0, 1.0, 0)
	for i in 3:
		var a := TAU * i / 3.0 + 0.5
		_beam(hub, Vector3(cos(a) * 0.5, 0.0, sin(a) * 0.5), 0.03, Color("3b3f44"))
	_beam(hub, Vector3(0, 1.72, 0), 0.035, Color("3b3f44"))
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(28.0))
	var head := Vector3(0, 1.82, 0.02)
	_box(head, Vector3(0.36, 0.26, 0.16), Color("d9b225"), tilt)
	_box(head + tilt * Vector3(0, 0, 0.09), Vector3(0.3, 0.2, 0.02), Color(1.0, 0.9, 0.7), tilt, {}, M_GLOW_LAMP)
	_box(head + tilt * Vector3(0, 0.15, 0.02), Vector3(0.38, 0.025, 0.2), Color("3b3f44"), tilt)
	return head + tilt * Vector3(0, 0, 0.12)


func _generator() -> void:
	_box(Vector3(0, 0.24, 0), Vector3(0.62, 0.36, 0.42), Color("b23a2e"))
	_box(Vector3(0.08, 0.46, 0), Vector3(0.3, 0.1, 0.26), Color("b23a2e").darkened(0.15))
	for sx: float in [-0.33, 0.33]:
		_beam(Vector3(sx, 0.0, -0.22), Vector3(sx, 0.54, -0.22), 0.03, BLACK)
		_beam(Vector3(sx, 0.0, 0.22), Vector3(sx, 0.54, 0.22), 0.03, BLACK)
		_beam(Vector3(sx, 0.54, -0.22), Vector3(sx, 0.54, 0.22), 0.03, BLACK)
	_cyl(Vector3(0.16, 0.53, 0.05), 0.04, 0.04, BLACK)


func _clothes_pile(col: Color) -> void:
	# Crumpled costume or sheet.
	for i in 4:
		_box(Vector3(_rng.randf_range(-0.2, 0.2), 0.03 + i * 0.015, _rng.randf_range(-0.2, 0.2)),
			Vector3(_rng.randf_range(0.3, 0.5), 0.05, _rng.randf_range(0.25, 0.45)), col.darkened(i * 0.05),
			Basis(Vector3.UP, _rng.randf_range(0, PI)) * Basis(Vector3.RIGHT, _rng.randf_range(-0.1, 0.1)))


# ==============================================================================
# PLACEMENT HELPERS
# ==============================================================================

func _put_sawhorse(at: Vector2, yaw: float, knocked := false, lamp := false, prop := "sawhorse") -> Transform3D:
	_begin()
	_sawhorse(lamp and not knocked)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(84.0)) if knocked else Basis.IDENTITY
	var xf := _end(prop, _place(at, yaw, tilt), true, 0.01, 0.38)
	if lamp and not knocked:
		_halo(M_GLOW_CONE, xf * Vector3(-0.55, 1.17, 0), 0.2, Color(1.0, 0.6, 0.12))
	return xf


func _put_cone(at: Vector2, yaw: float, fallen := false, lamp := false) -> void:
	_begin()
	_cone(lamp and not fallen)
	var tilt := Basis(Vector3.FORWARD, deg_to_rad(76.0)) if fallen else Basis.IDENTITY
	var xf := _end("cone", _place(at, yaw, tilt), true, 0.01, 0.35)
	if lamp and not fallen:
		_halo(M_GLOW_CONE, xf * Vector3(0, 0.67, 0), 0.2, Color(1.0, 0.6, 0.12))


func _put_flare(at: Vector2, yaw: float) -> void:
	_begin()
	var tip := _flare()
	var xf := _end("flare", _place(at, yaw))
	var tp := xf * tip
	_halo(M_GLOW_FLARE, tp + Vector3(0, 0.05, 0), 0.22, Color(1.0, 0.2, 0.1))
	_pool(M_GLOW_FLARE, Vector3(tp.x, tp.y - 0.03, tp.z), 1.6, 1.6, 0.0, Color(1.0, 0.16, 0.08))


func _put_paper(at: Vector2, yaw: float, cell: String, size: Vector2, fold := 0.0) -> void:
	_begin()
	_paper(Vector3.ZERO, size, 0.0, cell, 0.004 + _rng.randf() * 0.004, fold)
	_end(cell, _place(at, yaw), true, 0.0, 0.0, false)


func _scatter_papers(center: Vector2, radius: float, count: int, cells: Array) -> void:
	var n := count / 2 if _web else count
	for i in n:
		var a := _rng.randf() * TAU
		var r := sqrt(_rng.randf()) * radius
		var cell: String = cells[i % cells.size()]
		var size := Vector2(0.22, 0.28) if cell.begins_with("flyer") else Vector2(0.3, 0.2)
		if cell == "newspaper":
			size = Vector2(0.58, 0.39)
		_put_paper(center + Vector2(cos(a), sin(a)) * r, _rng.randf() * 360.0, cell, size, 0.03 if i % 3 == 0 else 0.0)


## Plywood board nailed over a storefront window or door. `wall_n` is the
## outward wall normal (horizontal); `back` is the gap from the wall plane to
## the back of the board. Boards further than 3 cm out get 2x4 cleats.
func _wall_board(center: Vector3, wall_n: Vector3, wall_d: float, back: float, size: Vector2, cell: String, roll := 0.0, prop := "board") -> void:
	_begin()
	var n := wall_n.normalized()
	var right := Vector3.UP.cross(n).normalized()  # viewer's right when facing the wall
	var b := Basis(right, Vector3.UP, n)
	b = Basis(n, deg_to_rad(roll)) * b
	var t := 0.022
	var plane_c := center + n * (wall_d - n.dot(center))
	var c := plane_c + n * (back + t * 0.5)
	_box(c, Vector3(size.x, size.y, t), WOOD, b, {"+z": cell, "-z": "ply_b"})
	if back > 0.03:
		for sx: float in [-0.42, 0.42]:
			var cp := plane_c + b * Vector3(sx * size.x, size.y * 0.32, 0) + n * (back * 0.5)
			_box(cp, Vector3(0.05, 0.09, back), WOOD.darkened(0.1), Basis(right, Vector3.UP, n))
	_end(prop, Transform3D.IDENTITY, false, 0.0, 0.0, false)


## Two diagonal strips of tape across glass.
func _x_tape(center: Vector3, wall_n: Vector3, wall_d: float, back: float, size: Vector2, col := DUCT, cell := "white", width := 0.06) -> void:
	_begin()
	var n := wall_n.normalized()
	var right := Vector3.UP.cross(n).normalized()
	var plane_c := center + n * (wall_d - n.dot(center)) + n * back
	for s: float in [-1.0, 1.0]:
		var a := plane_c + right * (-size.x * 0.5) + Vector3.UP * (s * -size.y * 0.5)
		var b := plane_c + right * (size.x * 0.5) + Vector3.UP * (s * size.y * 0.5)
		_wall_strip(a, b, n, width, col, cell)
	_end("xtape", Transform3D.IDENTITY, false, 0.0, 0.0, false)


func _wall_strip(a: Vector3, b: Vector3, n: Vector3, width: float, col: Color, cell: String) -> void:
	var dir := (b - a).normalized()
	var side := n.cross(dir).normalized() * width * 0.5
	var off := n * (0.0015 if cell == "white" else 0.003)
	var uvs := _cell_uvs(cell)
	if cell != "white":
		var r := _uv(cell)
		var len_px := (b - a).length() / width * r.size.y
		var u1 := r.position.x + minf(len_px, r.size.x)
		uvs = [Vector2(r.position.x, r.end.y), Vector2(u1, r.end.y), Vector2(u1, r.position.y), Vector2(r.position.x, r.position.y)]
	_quad(M_ATLAS, [a - side + off, b - side + off, b + side + off, a + side + off], n, col, uvs)


## Torn parade bunting: cord with alternating orange/black pennants, some
## missing, some hanging by one corner.
func _bunting(pts: Array, missing := 0.2, flat := false) -> void:
	_begin()
	for i in range(1, pts.size()):
		_beam(pts[i - 1], pts[i], 0.028, DARK)
	var total := 0.0
	for i in range(1, pts.size()):
		total += (pts[i] - pts[i - 1]).length()
	var step := 0.5
	var k := 0
	var s := step * 0.5
	while s < total - 0.1:
		var p := _along(pts, s)
		var dir := (_along(pts, s + 0.05) - _along(pts, s - 0.05)).normalized()
		k += 1
		s += step
		if _rng.randf() < missing:
			continue
		var col := PUMPKIN if k % 2 == 0 else BLACK
		var half := dir * 0.17
		var droop := Vector3.DOWN * 0.42
		if flat:
			droop = dir.cross(Vector3.UP).normalized() * 0.28
		if _rng.randf() < 0.18 and not flat:
			# Hanging by one corner.
			_flag(p - half, p - half + Vector3(0.05, -0.27, 0.06), p - half + Vector3(0.18, -0.12, 0.04), col)
		else:
			var tipp := p + droop + Vector3(_rng.randf_range(-0.03, 0.03), 0, _rng.randf_range(-0.03, 0.03))
			if flat:
				tipp.y = p.y
			_flag(p - half, p + half, tipp, col)
	_end("bunting", Transform3D.IDENTITY, false, 0.0, 0.0, false)


func _flag(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	var w := _white()
	_tri(M_ATLAS, a, b, c, n, col, w, w, w)
	_tri(M_ATLAS, a + -n * 0.002, c + -n * 0.002, b + -n * 0.002, -n, col.darkened(0.15), w, w, w)


func _along(pts: Array, s: float) -> Vector3:
	s = maxf(s, 0.0)
	for i in range(1, pts.size()):
		var seg := (pts[i] - pts[i - 1]).length() as float
		if s <= seg:
			return (pts[i - 1] as Vector3).lerp(pts[i], s / maxf(seg, 0.0001))
		s -= seg
	return pts[pts.size() - 1]


## Point on the surface of a vertical pole facing `toward`.
func _pole_point(pole: Vector2, y: float, radius: float, toward: Vector2) -> Vector3:
	var d := (toward - pole).normalized()
	return Vector3(pole.x + d.x * radius, y, pole.y + d.y * radius)


func _tie(at: Vector3) -> void:
	_begin()
	_box(at, Vector3(0.07, 0.06, 0.07), Color("d8be3a"))
	_end("tie", Transform3D.IDENTITY, false, 0.0, 0.0, false)


func _tape_span(points: Array, cell := "tape_q") -> void:
	_begin()
	_ribbon(points, 0.075, Color.WHITE, cell, false, 0.35)
	_end("tape", Transform3D.IDENTITY, false, 0.0, 0.0, false)


func _ground_tape(points: Array, cell := "tape_q") -> void:
	_begin()
	_ribbon(points, 0.075, Color.WHITE, cell, true)
	_end("tape_ground", Transform3D.IDENTITY, false, 0.0, 0.0, false)


func _gp(x: float, z: float, lift := 0.012) -> Vector3:
	return Vector3(x, _ground(x, z) + lift, z)


# ==============================================================================
# VIGNETTES
# ==============================================================================

## Civil Defense check-in behind the Arcade: the evacuation was processed
## here, on the grass between the shop backs and the parking lot.
func _triage_corner() -> void:
	# Sandbag half-wall under the Arcade's back window, with a short return.
	_begin()
	_sandbag_wall(5, 3)
	_end("sandbag_wall", _place(Vector2(-25.95, 16.92), 0.0), true, 0.01, 0.3)
	_begin()
	_sandbag_wall(3, 2)
	_end("sandbag_return", _place(Vector2(-24.05, 17.9), 90.0), true, 0.01, 0.3)
	# Check-in banner propped against the sandbags.
	_begin()
	_box(Vector3(0, 0.24, 0), Vector3(1.4, 0.42, 0.012), Color.WHITE, Basis.IDENTITY, {"+z": "banner_checkin"})
	_end("checkin_banner", _place(Vector2(-26.6, 17.3), 0.0, Basis(Vector3.RIGHT, deg_to_rad(-24.0))), true, 0.02)

	# Overturned check-in table on its side, legs out, papers everywhere.
	_begin()
	_folding_table()
	_end("table", _place(Vector2(-25.4, 19.7), 14.0, Basis(Vector3.RIGHT, deg_to_rad(-90.0))), true, 0.01, 0.4)
	_begin()
	_folding_chair(Color("6f6a5e"))
	_end("chair_up", _place(Vector2(-27.15, 20.75), 205.0), true, 0.01, 0.3)
	_begin()
	_folding_chair(Color("5d6670"))
	_end("chair_down", _place(Vector2(-23.85, 21.05), 60.0, Basis(Vector3.RIGHT, deg_to_rad(-96.0))), true, 0.01, 0.3)
	for spec: Array in [
		[Vector2(-24.75, 18.75), 30.0, "clipboard", Vector2(0.23, 0.32)],
		[Vector2(-26.5, 21.35), 140.0, "clipboard", Vector2(0.23, 0.32)],
		[Vector2(-25.9, 18.5), 75.0, "folder", Vector2(0.34, 0.24)],
		[Vector2(-24.2, 20.2), 190.0, "folder", Vector2(0.34, 0.24)],
		[Vector2(-26.9, 19.2), 12.0, "folder", Vector2(0.34, 0.24)],
	]:
		_begin()
		var cell: String = spec[2]
		var sz: Vector2 = spec[3]
		_box(Vector3(0, 0.008, 0), Vector3(sz.x, 0.016, sz.y), Color("7a5530") if cell == "clipboard" else Color("c9a865"),
			Basis.IDENTITY, {"+y": cell})
		_end(cell, _place(spec[0], spec[1]), true, 0.0)
	_scatter_papers(Vector2(-25.3, 20.0), 2.4, 12, ["flyer_cd", "flyer_cd", "folder", "newspaper"])

	# Hazmat kits and Civil Defense water drums.
	_begin()
	_hazmat_case(false)
	_end("hazmat", _place(Vector2(-23.2, 18.35), 28.0), true, 0.01, 0.4)
	_begin()
	_hazmat_case(true)
	_end("hazmat_open", _place(Vector2(-22.85, 19.65), -24.0), true, 0.01, 0.4)
	_begin()
	_drum(CD_YELLOW)
	_end("drum", _place(Vector2(-22.42, 16.86), 15.0), true, 0.01, 0.45)
	_begin()
	_drum(CD_YELLOW)
	_end("drum_tipped", _place(Vector2(-23.3, 21.5), 70.0, Basis(Vector3.FORWARD, PI * 0.5)), true, 0.01, 0.4)
	_begin()
	_drum(CD_YELLOW.darkened(0.1))
	_end("drum_rolled", _place(Vector2(-22.45, 22.75), -15.0, Basis(Vector3.FORWARD, PI * 0.5)), true, 0.01, 0.4)

	# Tripod worklamp on a generator, aimed at the table.
	_begin()
	_generator()
	_end("generator", _place(Vector2(-29.05, 17.45), 8.0), true, 0.01, 0.45)
	var lamp_at := Vector2(-27.95, 18.35)
	var aim := Vector2(-25.4, 19.7) - lamp_at
	var yaw := rad_to_deg(atan2(aim.x, aim.y))
	_begin()
	var lens := _tripod_lamp()
	var xf := _end("worklamp", _place(lamp_at, yaw), true, 0.01, 0.0)
	var lp := xf * lens
	_halo(M_GLOW_LAMP, lp, 0.55, Color(1.0, 0.78, 0.45))
	var pool_c := Vector2(-25.6, 19.6)
	_pool(M_GLOW_LAMP, _gp(pool_c.x, pool_c.y, 0.0), 3.0, 2.3, deg_to_rad(yaw), Color(0.85, 0.52, 0.22))
	# Power cable from the generator to the lamp, lying on the grass.
	_ground_tape([_gp(-28.8, 17.6), _gp(-28.5, 17.95), _gp(-28.3, 18.1), _gp(-28.05, 18.3)], "white")

	# Cordon: one barricade standing with its lamp, one knocked flat, snapped tape.
	var stand := _put_sawhorse(Vector2(-29.1, 23.1), 96.0, false, true)
	_put_sawhorse(Vector2(-23.75, 23.55), 72.0, true)
	var end_a := stand * Vector3(0.75, 0.88, 0)
	_tape_span(_drape(end_a, _gp(-27.0, 23.85, 0.01), _gp(-25.6, 23.7, 0.01)))
	# The other half still tied to the dumpster's corner.
	var dump := Vector3(-20.67, 0.95, 21.15)
	_tie(dump)
	_tape_span(_drape(dump, _gp(-21.15, 21.45, 0.01), _gp(-21.75, 22.1, 0.01)))
	_put_cone(Vector2(-28.3, 21.7), 0.0, false, true)
	_put_cone(Vector2(-21.95, 19.2), 0.0, false, true)
	_put_cone(Vector2(-27.6, 22.6), 40.0, true)


## Pinecrest Lane, where the evacuation of the houses was cordoned.
func _lane_checkpoint() -> void:
	var west := _put_sawhorse(Vector2(-3.55, -9.75), 4.0, false, true, "lane_sawhorse_w")
	var east := _put_sawhorse(Vector2(3.6, -10.15), -9.0, false, true, "lane_sawhorse_e")
	_put_sawhorse(Vector2(-0.9, -9.2), 21.0, true, false, "lane_sawhorse_down")
	# ROAD CLOSED plate leaning on the west sawhorse.
	_begin()
	_box(Vector3(0, 0.24, 0), Vector3(1.05, 0.45, 0.014), STEEL, Basis.IDENTITY, {"+z": "sign_road_closed"})
	_end("road_closed", Transform3D(west.basis * Basis(Vector3.RIGHT, deg_to_rad(-24.0)), west * Vector3(0.1, 0, 0.36)), true, 0.02)
	# Cordon tape tied off to the utility poles in the front yards.
	var wa := west * Vector3(-0.75, 0.9, 0)
	var ea := east * Vector3(0.75, 0.9, 0)
	var wp := _pole_point(Vector2(-12.0, -8.8), 1.05, 0.16, Vector2(wa.x, wa.z))
	var ep := _pole_point(Vector2(12.0, -8.8), 1.05, 0.16, Vector2(ea.x, ea.z))
	_tie(wp)
	_tie(ep)
	_tape_span(_sag(wa, wp, 0.32, 10))
	_tape_span(_sag(ea, ep, 0.22, 10))
	# The span across the lane itself was torn through.
	var wi := west * Vector3(0.75, 0.9, 0)
	var ei := east * Vector3(-0.75, 0.9, 0)
	_tape_span(_drape(wi, _gp(-2.0, -10.35), _gp(-1.05, -10.85)))
	_tape_span(_drape(ei, _gp(2.35, -10.55), _gp(1.45, -11.2)))
	_put_cone(Vector2(4.35, -8.7), 0.0, false, true)
	_put_cone(Vector2(1.95, -8.75), 120.0, true)
	_put_cone(Vector2(-2.3, -11.45), -30.0, true)
	_put_cone(Vector2(-4.2, -11.3), 0.0)
	_put_flare(Vector2(0.9, -10.05), 35.0)
	_put_flare(Vector2(-1.75, -8.7), -70.0)
	_put_paper(Vector2(-3.1, -12.8), 20.0, "newspaper", Vector2(0.58, 0.39))
	_put_paper(Vector2(3.4, -13.9), 140.0, "flyer_cd", Vector2(0.22, 0.28), 0.03)


## Boarded and X-taped storefronts on the south side of Main Street. The shop
## fronts face -Z with their wall at z = 10.
func _storefronts() -> void:
	var n := Vector3(0, 0, -1)
	var wall := -10.0  # n.dot(p) of the wall plane
	# Video Vault one-sheet cases: taped like the glass would blow in.
	for x: float in [-40.55, -35.45]:
		_x_tape(Vector3(x, 1.83, 0), n, wall, 0.33, Vector2(1.5, 1.72))
	# Arcade: the east display is boarded with the parade notice.
	_wall_board(Vector3(-25.05, 1.72, 0), n, wall, 0.205, Vector2(2.3, 0.86), "board_parade", -1.5, "board_arcade")
	_x_tape(Vector3(-30.95, 1.69, 0), n, wall, 0.205, Vector2(2.5, 1.75), DUCT)
	# Diner: points survivors to the Laundromat's decon shower (west).
	_wall_board(Vector3(0.45, 1.92, 0), n, wall, 0.235, Vector2(1.9, 0.71), "board_decon_r", 1.0, "board_diner")
	# Pharmacy: half boarded, half taped so the shelves still read.
	_wall_board(Vector3(11.75, 2.06, 0), n, wall, 0.235, Vector2(2.3, 0.86), "board_quarantine", -2.0, "board_pharmacy")
	_x_tape(Vector3(9.15, 1.78, 0), n, wall, 0.27, Vector2(2.1, 1.5))
	_x_tape(Vector3(5.15, 1.67, 0), n, wall, 0.25, Vector2(1.1, 1.6), Color.WHITE, "tape_q", 0.07)
	# Hardware: arrow east to the gas station decon, plus a blank sheet.
	_wall_board(Vector3(21.74, 1.86, 0), n, wall, 0.27, Vector2(2.3, 0.86), "board_decon_l", 1.5, "board_hardware")
	_wall_board(Vector3(22.2, 1.0, 0), n, wall, 0.3, Vector2(1.4, 0.6), "ply_a", -3.0, "board_hardware_low")


## Front doors of cleared houses: EVACUATED boards and Civil Defense search
## marks, placed from each house's own collision box.
func _houses() -> void:
	for spec: Array in [
		["Geometry/Houses/MainNorthEast2/Building", 0.1, "board_evac", -0.65],
		["Geometry/Houses/HouseNorth/Building", 0.0, "board_evac", 1.2],
		["Geometry/Houses/BackNorthEast/Building", -0.86, "board_evac", -1.0],
	]:
		var body := _level.get_node_or_null(spec[0]) as Node3D
		if body == null:
			continue
		var shape := body.get_node_or_null("Collision") as CollisionShape3D
		if shape == null or not (shape.shape is BoxShape3D):
			continue
		var front := (shape.shape as BoxShape3D).size.z * 0.5 + shape.position.z
		var xf := body.global_transform
		var n := (xf.basis * Vector3.BACK).normalized()
		n.y = 0.0
		n = n.normalized()
		var door := xf * Vector3(float(spec[1]), 1.45, front)
		_wall_board(door, n, n.dot(xf * Vector3(0, 0, front)), 0.32, Vector2(1.25, 0.62), spec[2], spec[3], "board_door")
		# Search mark on the siding beside the door.
		var side := xf * Vector3(float(spec[1]) - 1.75, 1.55, front)
		_wall_board(side, n, n.dot(xf * Vector3(0, 0, front)), 0.25, Vector2(0.84, 0.42), "search_x", 2.0, "board_search")


## The parade that never started: bunting over Main Street, route signs,
## dropped costumes and pails on the north sidewalk, flares by the wrecks.
func _parade_route() -> void:
	# Bunting spans from the utility poles (north verge) to the south lamps.
	var lamp_r := 0.09
	var spans := [
		[Vector2(-34.0, -8.8), Vector2(-27.0, 6.32), 0.0],
		[Vector2(34.0, -8.8), Vector2(27.0, 6.32), 0.0],
		[Vector2(-12.0, -8.8), Vector2(-9.0, 6.32), 0.45],
	]
	for s: Array in spans:
		var np: Vector2 = s[0]
		var sp: Vector2 = s[1]
		var a := _pole_point(np, 5.0, 0.14, sp)
		var b := _pole_point(sp, 3.8, lamp_r, np)
		_tie(a)
		_tie(b)
		var snap_at: float = s[2]
		if snap_at <= 0.0:
			_bunting(_sag(a, b, 0.55, 12), 0.28 if np.x > 0 else 0.15)
		else:
			# Snapped: the north half dangles; the south half fell along the pole.
			var brk := a.lerp(b, snap_at)
			brk.y -= 0.6
			var tail := brk + Vector3(0.25, -1.7, 0.1)
			var hang := _sag(a, brk, 0.25, 6)
			hang.append(tail)
			_bunting(hang, 0.2)
			var foot := _gp(sp.x - 0.5, sp.y - 0.65, 0.01)
			var ground_end := _gp(sp.x - 2.0, sp.y - 1.15, 0.01)
			_bunting([b, b.lerp(foot, 0.5) + Vector3(-0.15, 0, -0.1), foot], 0.3)
			_bunting([foot, ground_end], 0.3, true)
	# Route signs knocked crooked in the north verge.
	_begin()
	_post_sign("sign_parade_route", Vector2(0.95, 0.41))
	_end("sign_parade", _place(Vector2(-48.6, -8.75), 6.0, Basis(Vector3.FORWARD, deg_to_rad(13.0)) * Basis(Vector3.RIGHT, deg_to_rad(5.0))), true, 0.32)
	_begin()
	_post_sign("sign_evac_route", Vector2(0.72, 0.48))
	_end("sign_evac", _place(Vector2(23.0, -8.85), -4.0, Basis(Vector3.FORWARD, deg_to_rad(-9.0))), true, 0.32)
	_begin()
	_post_sign("sign_evac_route", Vector2(0.72, 0.48))
	_end("sign_evac_w", _place(Vector2(-22.6, -8.8), 3.0, Basis(Vector3.RIGHT, deg_to_rad(-7.0))), true, 0.32)

	# Kid's bike and pail dropped on the north sidewalk.
	_begin()
	_kid_bike(Color("7c4696"))
	_end("kid_bike", _place(Vector2(-40.6, -6.1), 22.0), true, 0.005, 0.3)
	for spec: Array in [
		[Vector2(-39.35, -5.3), 160.0],
		[Vector2(-15.3, -6.45), 35.0],
		[Vector2(21.2, -6.9), -110.0],
		[Vector2(39.2, -6.2), 80.0],
	]:
		_begin()
		_candy_pail(7)
		_end("candy_pail", _place(spec[0], spec[1]), true, 0.005, 0.25)
	# A bedsheet ghost costume and a witch hat in the gutter.
	_begin()
	_clothes_pile(Color("e9e4d6"))
	_end("ghost_sheet", _place(Vector2(8.6, -6.55), 30.0), true, 0.005, 0.2)
	_begin()
	_cyl(Vector3(0, 0.012, 0), 0.24, 0.02, BLACK, Basis.IDENTITY, 10)
	_cyl(Vector3(0.05, 0.13, 0), 0.11, 0.26, BLACK, Basis(Vector3.FORWARD, 0.5), 8, 0.05)
	_end("witch_hat", _place(Vector2(-0.6, -6.9), 15.0), true, 0.005, 0.2)
	_scatter_papers(Vector2(-20.0, -6.2), 3.0, 5, ["flyer_parade"])
	_scatter_papers(Vector2(10.0, -6.2), 3.0, 5, ["flyer_parade", "flyer_parade", "flyer_cd"])
	_scatter_papers(Vector2(-36.0, 2.5), 1.7, 4, ["flyer_parade"])
	_scatter_papers(Vector2(30.0, -2.5), 1.7, 4, ["flyer_parade", "newspaper"])

	# Flares around the wrecks, and a suitcase burst open by the sedan.
	_put_flare(Vector2(-25.1, -2.15), 15.0)
	_put_flare(Vector2(-18.85, 0.35), -60.0)
	_put_flare(Vector2(11.35, 1.35), 100.0)
	_begin()
	_open_suitcase(Color("7a2f34"))
	_end("suitcase_open", _place(Vector2(-24.95, 1.45), 75.0), true, 0.005, 0.3)


## Families loaded what they could and dropped the rest by the cars.
func _parked_luggage() -> void:
	var items := [
		["suitcase", Vector2(-24.15, 29.35), 12.0, Color("c79a5a"), true],
		["duffel", Vector2(-24.0, 31.1), 80.0, Color("3f8a64"), false],
		["open", Vector2(-28.15, 44.35), 100.0, Color("6f9cc4"), false],
		["suitcase", Vector2(9.3, 37.2), -20.0, Color("d0b06a"), false],
		["suitcase", Vector2(9.55, 36.35), 64.0, Color("b04a58"), true],
		["duffel", Vector2(-40.1, 31.35), 15.0, Color("c8553a"), false],
		["suitcase", Vector2(16.0, 30.05), 95.0, Color("8a8f9c"), false],
		["duffel", Vector2(-11.9, 44.6), -35.0, Color("5b7cc0"), false],
	]
	for it: Array in items:
		_begin()
		var tilt := Basis.IDENTITY
		match String(it[0]):
			"suitcase":
				_suitcase(it[3])
				if not it[4]:
					tilt = Basis(Vector3.RIGHT, PI * 0.5)
			"duffel":
				_duffel(it[3])
			"open":
				_open_suitcase(it[3])
		_end("luggage", _place(it[1], it[2], tilt), true, 0.006, 0.35)
	_begin()
	_candy_pail(5)
	_end("candy_pail", _place(Vector2(-40.4, 29.55), 200.0), true, 0.005, 0.25)
	# Somebody lit flares to load the cars by.
	_put_flare(Vector2(-23.35, 30.25), 140.0)
	_put_flare(Vector2(10.3, 36.9), 20.0)
	_scatter_papers(Vector2(-8.0, 36.0), 3.5, 4, ["flyer_parade", "newspaper"])


## The square was the parade's reviewing stand.
func _town_square() -> void:
	for spec: Array in [[Vector2(-47.45, 29.7), 210.0], [Vector2(-47.6, 33.55), 120.0]]:
		_begin()
		_candy_pail(6)
		_end("candy_pail", _place(spec[0], spec[1]), true, 0.005, 0.25)
	# Marching band bass drum dropped beside the bench.
	_begin()
	var tip := Basis(Vector3.RIGHT, PI * 0.5)
	_cyl(Vector3(0, 0.38, 0), 0.38, 0.32, Color("e8e2d2"), tip, 12)
	_cyl(Vector3(0, 0.38, 0), 0.39, 0.22, Color("8c2a2a"), tip, 12, 1.0, "", M_ATLAS, false)
	_beam(Vector3(0.25, 0.02, 0.4), Vector3(0.55, 0.02, 0.62), 0.025, Color("d8c8a0"))
	_end("bass_drum", _place(Vector2(-58.35, 35.6), 30.0), true, 0.01, 0.4)
	_scatter_papers(Vector2(-52.0, 21.5), 3.0, 5, ["flyer_parade"])
	_scatter_papers(Vector2(-58.0, 30.0), 2.5, 3, ["flyer_parade", "flyer_cd"])


## Decon overflow at the gas station.
func _gas_station_corner() -> void:
	_begin()
	_hazmat_case(false)
	_end("hazmat", _place(Vector2(46.0, 29.55), -12.0), true, 0.01, 0.4)
	_begin()
	_drum(CD_YELLOW)
	_end("drum_tipped", _place(Vector2(47.35, 30.85), 35.0, Basis(Vector3.FORWARD, PI * 0.5)), true, 0.01, 0.4)
	_put_cone(Vector2(35.55, 30.3), 60.0, true)
	_put_cone(Vector2(35.9, 31.6), 0.0, false, true)


## Newspapers, fallen cones and loose flyers across the rest of town.
func _weathering() -> void:
	for spec: Array in [
		[Vector2(-7.4, -20.0), 30.0], [Vector2(6.9, -16.0), -50.0], [Vector2(-9.0, -38.5), 80.0],
		[Vector2(9.2, -45.5), 10.0], [Vector2(36.0, -10.4), 120.0], [Vector2(-44.0, -6.4), -15.0],
		[Vector2(48.5, -6.0), 60.0],
	]:
		_put_paper(spec[0], spec[1], "newspaper", Vector2(0.58, 0.39), 0.03)
	_put_cone(Vector2(-52.6, 2.6), 15.0, true)
	_put_cone(Vector2(52.4, -2.3), 200.0, true)
	_put_cone(Vector2(31.6, -5.3), 90.0, true)
