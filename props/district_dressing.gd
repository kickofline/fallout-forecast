class_name DistrictDressing
extends Node3D
## Procedural visual-only Halloween 1987 set dressing for Pinecrest, Harbor Point,
## and Maple Hollow. Zero collision/lights; batched via PropMeshBuilder.

var _b: PropMeshBuilder
var _mats: Dictionary[String, StandardMaterial3D] = {}
var _candle_mat: StandardMaterial3D
var _hazard_mat: StandardMaterial3D
var _crt_mat: StandardMaterial3D
var _flame_mat: StandardMaterial3D
var _t: float = 0.0

static func install(level: Node3D) -> void:
	if PropMeshBuilder.should_skip_visuals(level) or level.has_node("DistrictDressing"): return
	var node: DistrictDressing = DistrictDressing.new()
	node.name = "DistrictDressing"; level.add_child(node); node._build_for(level)

func _build_for(level: Node3D) -> void:
	_b = PropMeshBuilder.new(OS.has_feature("web"))
	_candle_mat = PropMeshBuilder.make_mat(Color("ffbc48"), 0.35, 0.0, 2.1)
	_hazard_mat = PropMeshBuilder.make_mat(Color("ff9d24"), 0.35, 0.0, 2.6)
	_crt_mat = PropMeshBuilder.make_mat(Color("5ce8e6"), 0.35, 0.0, 1.65)
	_flame_mat = PropMeshBuilder.make_mat(Color("ff8e36"), 0.35, 0.0, 2.35)
	var rn: String = level.name
	if rn == "LevelPinecrest" or level.has_node("Geometry/Downtown"):
		_dress_pinecrest()
	elif rn == "HarborPoint" or level.has_node("Geometry/TidalBasin"):
		_dress_harbor()
	elif rn == "MapleHollow" or level.has_node("Geometry/MillCreek"):
		_dress_maple_hollow()
	else:
		set_process(false); return
	_b.commit(self)

func _process(delta: float) -> void:
	_t += delta
	_candle_mat.emission_energy_multiplier = 2.15 * clampf(0.80 + 0.14 * sin(_t * 7.3) + 0.08 * sin(_t * 17.9 + 1.1) + 0.05 * sin(_t * 29.4), 0.52, 1.15)
	_hazard_mat.emission_energy_multiplier = 2.8 * lerpf(0.12, 1.0, float(fmod(_t * 1.15, 1.0) < 0.42))
	_crt_mat.emission_energy_multiplier = 1.65 * (0.90 + 0.10 * sin(_t * 11.7) + 0.06 * sin(_t * 37.3))
	_flame_mat.emission_energy_multiplier = 2.4 * clampf(0.82 + 0.18 * sin(_t * 9.8 + 0.4) + 0.10 * sin(_t * 21.3), 0.55, 1.25)

func _mat(hex: String, rough: float = 0.86, metal: float = 0.0, energy: float = 0.0) -> StandardMaterial3D:
	var key: String = "%s|%.2f|%.2f|%.2f" % [hex, rough, metal, energy]
	if not _mats.has(key):
		_mats[key] = PropMeshBuilder.make_mat(Color(hex), rough, metal, energy)
	return _mats[key]

func _pumpkin(pos: Vector3, s: float, yaw: float) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw); var rot: Vector3 = Vector3(0.0, yaw, 0.0)
	_b.cyl(_mat("df6820", 0.78), pos + Vector3(0.0, 0.20 * s, 0.0), 0.25 * s, 0.36 * s, Color.WHITE, 0.88, rot, 7)
	_b.cyl(_mat("445d36", 0.90), pos + Vector3(0.0, 0.42 * s, 0.0), 0.045 * s, 0.14 * s, Color.WHITE, 0.6, Vector3(10.0, yaw, 0.0), 5)
	_b.box(_candle_mat, pos + Vector3(0.0, 0.25 * s, 0.0) + ax[1] * (0.22 * s) - ax[0] * (0.078 * s), Vector3(0.068, 0.068, 0.045) * s, Color.WHITE, rot)
	_b.box(_candle_mat, pos + Vector3(0.0, 0.25 * s, 0.0) + ax[1] * (0.22 * s) + ax[0] * (0.078 * s), Vector3(0.068, 0.068, 0.045) * s, Color.WHITE, rot)
	_b.box(_candle_mat, pos + Vector3(0.0, 0.13 * s, 0.0) + ax[1] * (0.22 * s), Vector3(0.18, 0.055, 0.045) * s, Color.WHITE, rot)
	_b.box(_candle_mat, pos + Vector3(0.0, 0.19 * s, 0.0) + ax[1] * (0.23 * s), Vector3(0.045, 0.045, 0.04) * s, Color.WHITE, rot)

func _candy_bag(pos: Vector3, yaw: float, hex: String) -> void:
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw)
	_b.box(_mat("b8956a", 0.92), pos + Vector3(0.0, 0.12, 0.0), Vector3(0.32, 0.22, 0.42), Color.WHITE, Vector3(12.0, yaw, 8.0))
	_b.cyl(_mat(hex, 0.72), pos + ax[0] * 0.34 + Vector3(0.0, 0.14, 0.0), 0.15, 0.26, Color.WHITE, 1.05, Vector3(0.0, yaw, 0.0), 7)
	var cs: PackedStringArray = ["f25c78", "ffcf48", "5ad9c4", "b774e8"]
	for i: int in 4:
		_b.box(_mat(cs[i], 0.55), pos + ax[1] * (0.30 + float(i) * 0.09) + ax[0] * (float(i % 2) * 0.22 - 0.11) + Vector3(0.0, 0.03, 0.0), Vector3(0.09, 0.04, 0.05), Color.WHITE, Vector3(0.0, yaw + float(i) * 35.0, 0.0))

func _wire(a: Vector3, b: Vector3, sag: float = 0.65, thick: float = 0.038, segs: int = 6) -> void:
	var n: int = maxi(3, segs / 2) if _b.web else segs; var wm: StandardMaterial3D = _mat("1b2128", 0.75); var prev: Vector3 = a
	for i: int in range(1, n + 1):
		var t: float = float(i) / float(n); var p: Vector3 = a.lerp(b, t); p.y -= 4.0 * sag * t * (1.0 - t)
		_b.beam(wm, prev, p, thick); prev = p

func _pole(pos: Vector3, h: float, yaw: float, xfrm: bool = false) -> void:
	var wood: StandardMaterial3D = _mat("544237", 0.92); var right: Vector3 = PropMeshBuilder.axes(yaw)[0]; var rot: Vector3 = Vector3(0.0, yaw, 0.0)
	_b.cyl(wood, pos + Vector3(0.0, h * 0.5, 0.0), 0.17, h, Color.WHITE, 0.72, Vector3.ZERO, 6)
	_b.box(wood, pos + Vector3(0.0, h - 0.55, 0.0), Vector3(2.1, 0.15, 0.15), Color.WHITE, rot)
	_b.box(wood, pos + Vector3(0.0, h - 1.15, 0.0), Vector3(1.5, 0.12, 0.12), Color.WHITE, rot)
	var cer: StandardMaterial3D = _mat("c8d6d8", 0.45)
	for sx: float in [-0.88, 0.0, 0.88]:
		_b.cyl(cer, pos + Vector3(0.0, h - 0.40, 0.0) + right * sx, 0.06, 0.18, Color.WHITE, 0.7, Vector3.ZERO, 5)
	if xfrm: _b.cyl(_mat("2a343b", 0.65), pos + Vector3(0.0, h - 2.15, 0.0) + right * 0.42, 0.34, 0.92, Color.WHITE, 1.0, Vector3.ZERO, 7)

func _span(a: Vector3, b: Vector3, sag: float, count: int, hex_a: String, hex_b: String = "", bulbs: bool = false) -> void:
	var n: int = maxi(4, count / 2) if _b.web else count; _wire(a, b, sag, 0.024, maxi(3, n / 2))
	var ma: StandardMaterial3D = _mat(hex_a, 0.3 if hex_b.is_empty() else 0.82, 0.0, 1.85 if hex_b.is_empty() else 0.0)
	var mb: StandardMaterial3D = _mat(hex_b, 0.82) if not hex_b.is_empty() else ma
	var bm: StandardMaterial3D = _mat("ffbe5c", 0.3, 0.0, 1.8)
	var yaw: float = rad_to_deg(atan2(b.x - a.x, b.z - a.z)) + 90.0
	for i: int in range(1, n):
		var t: float = float(i) / float(n); var p: Vector3 = a.lerp(b, t); p.y -= 4.0 * sag * t * (1.0 - t)
		if hex_b.is_empty():
			_b.box(ma, p + Vector3(0.0, -0.07, 0.0), Vector3(0.11, 0.14, 0.11))
		else:
			_b.box(ma if i % 2 == 0 else mb, p + Vector3(0.0, -0.18, 0.0), Vector3(0.24, 0.28, 0.03), Color.WHITE, Vector3(0.0, yaw, 0.0))
			if bulbs and i % 2 == 0: _b.box(bm, p + Vector3(0.0, -0.06, 0.0), Vector3(0.09, 0.11, 0.09))

func _sandbags(pos: Vector3, yaw: float) -> void:
	var right: Vector3 = PropMeshBuilder.axes(yaw)[0]; var m0: StandardMaterial3D = _mat("9c8a6c", 0.95); var m1: StandardMaterial3D = _mat("847357", 0.95)
	for r: int in 2:
		for i: int in 3 - r:
			_b.box(m0 if (i + r) % 2 == 0 else m1, pos + right * ((float(i) - float(2 - r) * 0.5) * 0.58) + Vector3(0.0, 0.12 + float(r) * 0.21, 0.0), Vector3(0.56, 0.22, 0.34), Color.WHITE, Vector3(0.0, yaw + float((i * 7 + r * 3) % 9 - 4), 0.0))

func _barricade(pos: Vector3, yaw: float) -> void:
	var dark: StandardMaterial3D = _mat("262b30", 0.78); var wood: StandardMaterial3D = _mat("7c6248", 0.88)
	var ax: Array[Vector3] = PropMeshBuilder.axes(yaw); var rot: Vector3 = Vector3(0.0, yaw, 0.0)
	for sx: float in [-0.72, 0.72]:
		_b.box(wood, pos + ax[0] * sx + ax[1] * 0.18 + Vector3(0.0, 0.46, 0.0), Vector3(0.09, 0.96, 0.09), Color.WHITE, Vector3(-16.0, yaw, 0.0))
		_b.box(wood, pos + ax[0] * sx - ax[1] * 0.18 + Vector3(0.0, 0.46, 0.0), Vector3(0.09, 0.96, 0.09), Color.WHITE, Vector3(16.0, yaw, 0.0))
	_b.box(_mat("ebb834", 0.72), pos + Vector3(0.0, 0.76, 0.0), Vector3(1.85, 0.26, 0.10), Color.WHITE, rot)
	for i: int in 4:
		_b.box(dark, pos + ax[0] * (-0.56 + float(i) * 0.38) + Vector3(0.0, 0.76, 0.0), Vector3(0.16, 0.27, 0.115), Color.WHITE, Vector3(0.0, yaw, 22.0))
	_b.box(dark, pos + Vector3(0.0, 0.96, 0.0), Vector3(0.14, 0.14, 0.12), Color.WHITE, rot)
	_b.box(_hazard_mat, pos + Vector3(0.0, 1.09, 0.0), Vector3(0.16, 0.16, 0.12), Color.WHITE, rot)

func _tape(a: Vector3, b: Vector3, sag: float) -> void:
	var segs: int = 5 if _b.web else 8; var prev: Vector3 = a
	var my: StandardMaterial3D = _mat("f2c830", 0.65); var md: StandardMaterial3D = _mat("1c2024", 0.75)
	for i: int in range(1, segs + 1):
		var t: float = float(i) / float(segs); var p: Vector3 = a.lerp(b, t); p.y -= 4.0 * sag * t * (1.0 - t)
		var d: Vector3 = p - prev
		_b.box(my if i % 2 == 0 else md, (prev + p) * 0.5, Vector3(d.length() + 0.02, 0.085, 0.014), Color.WHITE, Vector3(0.0, rad_to_deg(atan2(d.x, d.z)) + 90.0, 0.0))
		prev = p

func _bike(pos: Vector3, yaw: float, hex: String, fallen: bool) -> void:
	var tire: StandardMaterial3D = _mat("1f2328", 0.85); var fm: StandardMaterial3D = _mat(hex, 0.55); var ch: StandardMaterial3D = _mat("b5c6ca", 0.35, 0.6)
	var tilt: Vector3 = Vector3(0.0, yaw, 74.0 if fallen else 12.0); var base: Vector3 = pos + Vector3(0.0, 0.14 if fallen else 0.34, 0.0)
	_b.frame = Transform3D(PropMeshBuilder.rot(tilt), base)
	for wx: float in [-0.48, 0.48]:
		_b.cyl(tire, Vector3(wx, 0.0, 0.0), 0.30, 0.07, Color.WHITE, 1.0, Vector3(90.0, 0.0, 0.0), 8)
		_b.cyl(ch, Vector3(wx, 0.0, 0.0), 0.16, 0.08, Color.WHITE, 1.0, Vector3(90.0, 0.0, 0.0), 6)
	_b.box(fm, Vector3(0.0, 0.24, 0.0), Vector3(0.86, 0.07, 0.06)); _b.box(fm, Vector3(-0.18, 0.18, 0.0), Vector3(0.07, 0.54, 0.06), Color.WHITE, Vector3(0.0, 0.0, 14.0))
	_b.box(fm, Vector3(0.38, 0.28, 0.0), Vector3(0.07, 0.66, 0.06), Color.WHITE, Vector3(0.0, 0.0, -14.0))
	_b.box(ch, Vector3(0.32, 0.58, 0.0), Vector3(0.06, 0.06, 0.54)); _b.box(tire, Vector3(-0.24, 0.46, 0.0), Vector3(0.24, 0.07, 0.14))
	_b.frame = Transform3D.IDENTITY

func _cargo(pos: Vector3, yaw: float, maritime: bool) -> void:
	var wood: StandardMaterial3D = _mat("a8744e", 0.88); var ax: Array[Vector3] = PropMeshBuilder.axes(yaw)
	_b.box(wood, pos + Vector3(0.0, 0.34, 0.0), Vector3(0.86, 0.68, 0.68), Color.WHITE, Vector3(0.0, yaw, 0.0))
	_b.box(wood, pos + ax[0] * 0.08 + Vector3(0.0, 0.90, 0.0), Vector3(0.64, 0.44, 0.56), Color.WHITE, Vector3(0.0, yaw + 14.0, 0.0))
	_b.cyl(_mat("3c6475" if maritime else "46585e", 0.55), pos + ax[0] * 0.82 + Vector3(0.0, 0.46, 0.0), 0.28, 0.92, Color.WHITE, 1.0, Vector3.ZERO, 7)
	_b.cyl(_mat("9c4f3d", 0.65), pos + ax[0] * 0.45 + ax[1] * 0.55 + Vector3(0.0, 0.46, 0.0), 0.28, 0.92, Color.WHITE, 1.0, Vector3.ZERO, 7)

func _emit_common(slicks: Array[Vector4], papers: Array[Vector4], y_p: float, y_s: float, leaves: PackedVector3Array, l_count: int, l_seed: int) -> void:
	var o0: StandardMaterial3D = _mat("1b2530", 0.18, 0.45); var o1: StandardMaterial3D = _mat("2d243b", 0.14, 0.55)
	for s: Vector4 in slicks:
		var p: Vector3 = Vector3(s.x, y_s, s.y)
		_b.cyl(o0, p + Vector3(0.0, 0.012, 0.0), s.z, 0.014, Color.WHITE, 1.0, Vector3(0.0, s.w, 0.0), 8)
		_b.cyl(o1, p + Vector3(0.0, 0.017, 0.0), s.z * 0.48, 0.012, Color.WHITE, 1.0, Vector3(0.0, s.w + 25.0, 0.0), 7)
	var pm: StandardMaterial3D = _mat("dcd3be", 0.92); var im: StandardMaterial3D = _mat("2b323a", 0.90)
	for pp: Vector4 in papers:
		var p: Vector3 = Vector3(pp.x, pp.y if y_p < 0.0 else y_p, pp.z)
		_b.box(pm, p + Vector3(0.0, 0.015, 0.0), Vector3(0.42, 0.016, 0.32), Color.WHITE, Vector3(0.0, pp.w, 0.0))
		_b.box(im, p + Vector3(0.0, 0.025, 0.0), Vector3(0.34, 0.008, 0.08), Color.WHITE, Vector3(0.0, pp.w, 0.0))
	var lcols: PackedStringArray = ["c95d28", "df9436", "a83d2e", "b87432"]; var n: int = maxi(2, l_count / 2) if _b.web else l_count
	for idx: int in leaves.size():
		var rng: RandomNumberGenerator = RandomNumberGenerator.new(); rng.seed = (idx + l_seed) * 7919 + 1987
		for i: int in n:
			var sz: float = rng.randf_range(0.18, 0.34)
			_b.box(_mat(lcols[i % 4], 0.90), leaves[idx] + Vector3(rng.randf_range(-1.15, 1.15), 0.014, rng.randf_range(-1.15, 1.15)), Vector3(sz, 0.016, sz * 0.72), Color.WHITE, Vector3(0.0, rng.randf_range(0.0, 180.0), 0.0))

func _dress_pinecrest() -> void:
	preload("res://props/story/pinecrest_story.gd").install(get_parent() as Node3D)
	var px: PackedFloat32Array = [-56.0, -34.0, -12.0, 12.0, 34.0, 56.0]
	for i: int in px.size():
		_pole(Vector3(px[i], 0.0, -8.8), 7.8, 90.0, i == 1 or i == 4)
		if i > 0:
			for dz: float in [-0.82, 0.0, 0.82]: _wire(Vector3(px[i - 1], 7.35, -8.8 + dz), Vector3(px[i], 7.35, -8.8 + dz), 0.72, 0.036, 7)
	for w: Array[Vector3] in [[Vector3(-34.0, 7.35, -8.0), Vector3(-38.0, 5.9, 10.6)], [Vector3(-12.0, 7.35, -8.0), Vector3(-18.0, 5.8, 10.6)],
			[Vector3(12.0, 7.35, -8.0), Vector3(9.0, 5.9, 10.6)], [Vector3(34.0, 7.35, -8.0), Vector3(40.2, 5.05, 16.2)],
			[Vector3(-12.0, 7.35, -8.8), Vector3(-10.5, 7.0, -26.0)], [Vector3(-10.5, 7.0, -26.0), Vector3(-10.5, 7.0, -44.0)],
			[Vector3(-10.5, 7.0, -44.0), Vector3(0.0, 6.2, -55.0)], [Vector3(-10.5, 7.0, -44.0), Vector3(-18.0, 6.0, -39.0)]]:
		_wire(w[0], w[1], 0.58, 0.032, 6)
	_pole(Vector3(-10.5, 0.0, -26.0), 7.5, 0.0); _pole(Vector3(-10.5, 0.0, -44.0), 7.5, 0.0, true)
	_span(Vector3(-42.5, 3.18, 7.45), Vector3(-13.5, 3.18, 7.45), 0.28, 16, "e87822", "7c4696", true)
	_span(Vector3(-5.5, 3.18, 7.45), Vector3(23.5, 3.18, 7.45), 0.28, 16, "e87822", "7c4696", true)
	_span(Vector3(40.5, 4.9, 16.2), Vector3(57.5, 4.9, 16.2), 0.40, 10, "e87822", "f0e8d6")
	_span(Vector3(40.5, 4.9, 16.2), Vector3(40.5, 4.9, 27.8), 0.35, 8, "e87822", "f0e8d6")
	_span(Vector3(57.5, 4.9, 27.8), Vector3(56.5, 5.2, 34.0), 0.30, 6, "e87822", "f0e8d6")
	var gz: Vector3 = Vector3(-53.0, 3.35, 28.0)
	for i: int in 6:
		var a0: float = float(i) * TAU / 6.0; var a1: float = float(i + 1) * TAU / 6.0
		_span(gz + Vector3(cos(a0) * 4.45, 0.0, sin(a0) * 4.45), gz + Vector3(cos(a1) * 4.45, 0.0, sin(a1) * 4.45), 0.28, 5, "ffb44d" if i % 2 == 0 else "ff8440")
	_span(Vector3(-49.2, 3.35, 25.5), Vector3(-48.0, 3.85, 22.0), 0.25, 4, "ffb44d")
	_dress_pinecrest_props()

func _dress_pinecrest_props() -> void:
	var pk_p: PackedVector3Array = [Vector3(-39.4, 0.055, 8.7), Vector3(-36.6, 0.055, 8.7), Vector3(-29.7, 0.055, 8.7), Vector3(-26.3, 0.055, 8.7),
		Vector3(-15.5, 0.055, 8.7), Vector3(-3.3, 0.055, 8.7), Vector3(1.8, 0.055, 8.7), Vector3(10.6, 0.055, 8.7), Vector3(17.5, 0.055, 8.7),
		Vector3(-50.2, 0.70, 15.0), Vector3(-53.0, 0.70, 12.2), Vector3(-55.8, 0.70, 15.0), Vector3(-49.2, 0.10, 24.5), Vector3(-56.8, 0.10, 24.5),
		Vector3(55.4, 0.08, 34.0), Vector3(41.8, 0.08, 17.5), Vector3(-17.8, 0.04, -37.2), Vector3(-12.6, 0.04, -51.4), Vector3(-1.4, 0.04, -54.0),
		Vector3(1.5, 0.04, -54.0), Vector3(12.2, 0.04, -51.0), Vector3(17.5, 0.04, -37.5), Vector3(-12.6, 0.04, -18.2), Vector3(12.6, 0.04, -19.8),
		Vector3(34.5, 0.04, -12.6), Vector3(51.2, 0.04, -12.6)]
	var pk_m: PackedVector2Array = [Vector2(0.95, 195.0), Vector2(0.78, 165.0), Vector2(0.90, 185.0), Vector2(0.80, 170.0), Vector2(0.88, 180.0),
		Vector2(1.00, 192.0), Vector2(0.82, 168.0), Vector2(0.92, 178.0), Vector2(0.96, 186.0), Vector2(0.95, 90.0), Vector2(0.88, 180.0),
		Vector2(0.84, -90.0), Vector2(0.96, 45.0), Vector2(0.85, -45.0), Vector2(0.95, -90.0), Vector2(0.88, -135.0), Vector2(0.95, 90.0),
		Vector2(0.92, 45.0), Vector2(1.02, 10.0), Vector2(0.82, -14.0), Vector2(0.94, -45.0), Vector2(0.90, -90.0), Vector2(0.95, 90.0),
		Vector2(0.92, -90.0), Vector2(0.95, 0.0), Vector2(0.90, 8.0)]
	for i: int in pk_p.size(): _pumpkin(pk_p[i], pk_m[i].x, pk_m[i].y)
	_candy_bag(Vector3(-25.0, 0.055, 6.6), 32.0, "eb7a24"); _candy_bag(Vector3(-19.5, 0.06, 2.8), -45.0, "8c4ec4")
	_candy_bag(Vector3(3.2, 0.055, 6.4), 115.0, "eb7a24"); _candy_bag(Vector3(-48.0, 0.10, 21.0), -20.0, "e6a632")
	_candy_bag(Vector3(-5.2, 0.04, -27.5), 68.0, "eb7a24")
	_bike(Vector3(-34.2, 0.055, 7.6), 28.0, "c84448", true); _bike(Vector3(13.6, 0.055, 8.2), -82.0, "4ea2b8", false); _bike(Vector3(-8.4, 0.04, -44.2), 54.0, "d8a244", true)
	var gp: Vector3 = Vector3(37.5, 0.05, 11.2); var gf: Vector3 = PropMeshBuilder.axes(-20.0)[1]; var gr: Vector3 = Vector3(0.0, -20.0, 0.0)
	_b.box(_mat("3c4a52", 0.65), gp + Vector3(0.0, 2.1, 0.0), Vector3(0.26, 4.2, 0.26), Color.WHITE, gr)
	_b.box(_mat("d8cdb5", 0.72), gp + Vector3(0.0, 3.65, 0.0), Vector3(1.85, 2.25, 0.34), Color.WHITE, gr)
	_b.box(_mat("c84448", 0.65), gp + Vector3(0.0, 4.55, 0.0), Vector3(1.94, 0.52, 0.38), Color.WHITE, gr)
	var led: StandardMaterial3D = _mat("ff6248", 0.3, 0.0, 1.9); var bg: StandardMaterial3D = _mat("1b2126")
	for row: int in 3:
		var ry: float = 3.92 - float(row) * 0.44
		for sd: float in [-1.0, 1.0]:
			_b.box(bg, gp + Vector3(0.0, ry, 0.0) + gf * (sd * 0.18), Vector3(1.48, 0.28, 0.04), Color.WHITE, gr)
			_b.box(led, gp + Vector3(0.0, ry, 0.0) + gf * (sd * 0.21), Vector3(0.95, 0.16, 0.02), Color.WHITE, gr)
	for sb: Vector4 in [Vector4(-58.2, 0.06, -4.0, 90.0), Vector4(58.2, 0.06, -4.0, 90.0), Vector4(39.0, 0.08, 15.8, 15.0), Vector4(-5.8, 0.04, -26.2, 35.0)]:
		_sandbags(Vector3(sb.x, sb.y, sb.z), sb.w)
	for br: Vector4 in [Vector4(-57.5, 0.06, 5.2, 78.0), Vector4(57.5, 0.06, 5.2, -78.0), Vector4(-6.2, 0.04, -24.5, 22.0), Vector4(36.2, 0.08, 17.5, 88.0)]:
		_barricade(Vector3(br.x, br.y, br.z), br.w)
	_tape(Vector3(-57.5, 0.82, 4.4), Vector3(-58.2, 0.82, -2.5), 0.22); _tape(Vector3(57.5, 0.82, 4.4), Vector3(58.2, 0.82, -2.5), 0.22)
	_tape(Vector3(36.2, 0.82, 16.8), Vector3(39.0, 0.82, 15.8), 0.16)
	for cg: Vector4 in [Vector4(-42.2, 0.055, 9.6, 8.0), Vector4(-8.4, 0.055, 10.6, -12.0), Vector4(23.5, 0.055, 9.6, 16.0), Vector4(56.2, 0.08, 39.2, -90.0)]:
		_cargo(Vector3(cg.x, cg.y, cg.z), cg.w, false)
	_emit_common([Vector4(-22.5, 2.8, 1.4, 22.0), Vector4(14.5, -0.4, 1.3, -15.0), Vector4(44.0, 2.6, 1.2, 40.0), Vector4(47.0, 22.5, 1.5, 10.0), Vector4(-2.5, -32.2, 1.35, -28.0)],
		[Vector4(-32.0, 0.055, 5.4, 24.0), Vector4(-14.5, 0.06, 3.6, -40.0), Vector4(2.8, 0.055, 5.6, 65.0), Vector4(16.2, 0.055, -5.6, 18.0), Vector4(-48.5, 0.10, 19.2, 112.0), Vector4(42.5, 0.08, 20.5, -30.0), Vector4(-1.5, 0.04, -22.0, 48.0)],
		-1.0, 0.06, PackedVector3Array([Vector3(-36.0, 0.055, 5.2), Vector3(-20.0, 0.055, 5.1), Vector3(-4.0, 0.055, 5.2), Vector3(12.0, 0.055, 5.2), Vector3(28.0, 0.055, 5.1), Vector3(-30.0, 0.055, -5.1), Vector3(-6.0, 0.055, -5.1), Vector3(22.0, 0.055, -5.2), Vector3(-50.5, 0.10, 18.5), Vector3(-55.5, 0.10, 22.0), Vector3(-49.0, 0.10, 31.0), Vector3(-10.0, 0.04, -24.0), Vector3(10.0, 0.04, -28.0), Vector3(-6.0, 0.04, -46.0), Vector3(8.0, 0.04, -48.0)]), 7, 10)

func _dress_harbor() -> void:
	for x: float in [-50.0, -20.0, 18.0, 52.0]: _pole(Vector3(x, 0.0, -30.0), 8.2, 0.0, x == -50.0 or x == 18.0)
	for w: Array[Vector3] in [[Vector3(-50.0, 7.6, -30.0), Vector3(-20.0, 7.6, -30.0)], [Vector3(-20.0, 7.6, -30.0), Vector3(18.0, 7.6, -30.0)],
			[Vector3(18.0, 7.6, -30.0), Vector3(52.0, 7.6, -30.0)], [Vector3(-20.0, 7.6, -30.0), Vector3(-14.0, 8.4, -39.0)],
			[Vector3(18.0, 7.6, -30.0), Vector3(14.0, 8.4, -39.0)], [Vector3(-20.0, 7.6, -30.0), Vector3(-34.0, 3.6, 4.4)],
			[Vector3(18.0, 7.6, -30.0), Vector3(12.7, 5.9, -2.2)], [Vector3(12.7, 5.9, 2.2), Vector3(3.75, 6.2, 12.6)],
			[Vector3(3.75, 6.2, 18.1), Vector3(6.5, 3.5, 21.0)], [Vector3(6.0, 5.1, 59.0), Vector3(43.0, 5.1, 60.0)],
			[Vector3(43.0, 5.1, 60.0), Vector3(60.0, 5.1, 30.0)], [Vector3(60.0, 5.1, 30.0), Vector3(56.0, 4.5, 9.8)]]:
		_wire(w[0], w[1], 0.85, 0.042, 7)
	_span(Vector3(-14.5, 4.55, -33.4), Vector3(12.5, 4.55, -33.4), 0.42, 12, "ffd074")
	_span(Vector3(-48.5, 4.55, -33.4), Vector3(-21.5, 4.55, -33.4), 0.42, 10, "ffd074")
	_span(Vector3(25.5, 4.55, -33.4), Vector3(52.5, 4.55, -33.4), 0.42, 10, "ffd074")
	for h: Vector4 in [Vector4(0.0, 24.9, 13.4, 7.8), Vector4(24.0, 44.0, 13.4, 11.2), Vector4(-34.0, 20.0, 5.0, 9.0),
			Vector4(-52.0, 47.0, 5.7, 8.8), Vector4(47.0, 29.0, 6.4, 6.8), Vector4(-38.0, 4.4, 9.4, 7.4)]:
		var c: Vector3 = Vector3(h.x, 3.15, h.y)
		_span(c + Vector3(-h.z * 0.48, 0.0, h.w * 0.48), c + Vector3(h.z * 0.48, 0.0, h.w * 0.48), 0.25, 6, "ffd27a")
		_span(c + Vector3(-h.z * 0.48, 0.0, -h.w * 0.48), c + Vector3(h.z * 0.48, 0.0, -h.w * 0.48), 0.25, 6, "ffd27a")
	_span(Vector3(51.5, 3.05, 11.2), Vector3(60.5, 3.05, 11.2), 0.26, 8, "e87822", "52b8b8", true)
	var tm: StandardMaterial3D = _mat("473b35", 0.94); var rm: StandardMaterial3D = _mat("c4a574", 0.92)
	for p: Vector2 in [Vector2(-48.4, 20.0), Vector2(-48.4, 25.0), Vector2(-48.4, 42.0), Vector2(-55.6, 20.0), Vector2(-55.6, 36.0),
			Vector2(-37.4, 18.0), Vector2(-30.6, 18.0), Vector2(-30.6, 28.0), Vector2(-12.5, 21.3), Vector2(-2.5, 31.8), Vector2(13.5, 21.5),
			Vector2(24.0, 21.4), Vector2(38.0, 21.4), Vector2(43.0, 16.0)]:
		var ty: float = 1.05 + fmod(absf(p.x * 0.13 + p.y * 0.07), 0.45); var ph: float = ty + 2.15
		_b.cyl(tm, Vector3(p.x, -2.15 + ph * 0.5, p.y), 0.24, ph, Color.WHITE, 0.92, Vector3.ZERO, 7)
		_b.cyl(rm, Vector3(p.x, ty - 0.35, p.y), 0.28, 0.26, Color.WHITE, 1.0, Vector3.ZERO, 7)
	_dress_harbor_props()
	if not _b.web: _add_harbor_mist()
	preload("res://props/story/harbor_story.gd").install(get_parent() as Node3D)

func _dress_harbor_props() -> void:
	var nm: StandardMaterial3D = _mat("466457", 0.94); var cm: StandardMaterial3D = _mat("d8aa72", 0.88)
	for n: Vector4 in [Vector4(-49.2, 43.0, 90.0, 2.8), Vector4(-54.6, 34.0, -90.0, 2.4), Vector4(-10.5, 23.0, 180.0, 2.6),
			Vector4(-7.0, 29.5, 180.0, 2.6), Vector4(10.5, 21.5, 0.0, 2.4), Vector4(-24.0, 26.8, 180.0, 2.5), Vector4(26.0, 27.0, 180.0, 2.4)]:
		var pos: Vector3 = Vector3(n.x, 0.04, n.y); var ax: Array[Vector3] = PropMeshBuilder.axes(n.z)
		_b.box(nm, pos + Vector3(0.0, 0.14, 0.0), Vector3(n.w, 0.26, 1.05), Color.WHITE, Vector3(4.0, n.z, -3.0))
		_b.box(nm, pos + ax[1] * 0.48 + Vector3(0.0, -0.36, 0.0), Vector3(n.w * 0.86, 0.92, 0.14), Color.WHITE, Vector3(12.0, n.z, 0.0))
		for i: int in 5: _b.cyl(cm, pos + ax[0] * ((float(i) / 4.0 - 0.5) * n.w * 0.82) + ax[1] * 0.42 + Vector3(0.0, 0.24, 0.0), 0.08, 0.12, Color.WHITE, 1.0, Vector3(0.0, n.z, 90.0), 6)
	var ro: StandardMaterial3D = _mat("e85d35", 0.65); var rw: StandardMaterial3D = _mat("f0e7d4", 0.72)
	for r: Vector4 in [Vector4(-6.6, 1.55, 28.9, 0.0), Vector4(6.6, 1.55, 20.9, 180.0), Vector4(-31.5, 1.55, 24.4, 0.0),
			Vector4(-49.2, 1.55, 51.3, 0.0), Vector4(43.8, 1.55, 32.3, 0.0), Vector4(51.4, 1.65, 12.8, 0.0)]:
		_b.cyl(ro, Vector3(r.x, r.y, r.z), 0.34, 0.10, Color.WHITE, 1.0, Vector3(90.0, r.w, 0.0), 8)
		_b.cyl(rw, Vector3(r.x, r.y, r.z), 0.18, 0.12, Color.WHITE, 1.0, Vector3(90.0, r.w, 0.0), 7)
	for cg: Vector3 in [Vector3(-48.5, -35.8, 15.0), Vector3(-13.5, -35.5, -10.0), Vector3(5.2, -35.2, 18.0), Vector3(25.5, -35.8, 22.0),
			Vector3(-41.5, 8.2, 45.0), Vector3(52.5, 9.8, -15.0), Vector3(37.5, 35.8, -28.0), Vector3(17.5, 48.5, 30.0), Vector3(48.5, 56.5, -20.0), Vector3(-10.2, 52.5, 12.0)]:
		_cargo(Vector3(cg.x, 0.0, cg.y), cg.z, true)
	for ct: Vector4 in [Vector4(55.0, 0.65, 9.65, 0.95), Vector4(9.0, 1.72, 16.0, 0.85)]:
		var cp: Vector3 = Vector3(ct.x, ct.y + 0.28 * ct.w, ct.z)
		_b.box(_mat("3f332c", 0.75), cp, Vector3(0.68, 0.54, 0.52) * ct.w)
		_b.box(_mat("1c2228", 0.65), cp + Vector3(0.0, 0.0, 0.26 * ct.w), Vector3(0.56, 0.42, 0.04) * ct.w)
		_b.box(_crt_mat, cp + Vector3(0.0, 0.0, 0.28 * ct.w), Vector3(0.46, 0.34, 0.03) * ct.w)
	for p: Vector4 in [Vector4(-34.0, 8.0, 0.95, 15.0), Vector4(-42.0, 8.0, 0.84, -20.0), Vector4(52.8, 12.2, 1.00, -18.0), Vector4(59.2, 12.2, 0.86, 22.0),
			Vector4(-6.2, 28.2, 0.92, -30.0), Vector4(-8.4, 22.2, 0.88, -110.0), Vector4(38.2, 34.4, 0.94, -140.0), Vector4(18.0, 38.8, 0.96, 180.0),
			Vector4(48.5, 55.2, 0.94, -140.0), Vector4(-12.5, -36.5, 0.90, 10.0), Vector4(3.5, -34.2, 0.92, -16.0)]:
		_pumpkin(Vector3(p.x, 0.0, p.y), p.z, p.w)
	for sb: Vector3 in [Vector3(-34.2, 0.5, 12.0), Vector3(6.2, -35.2, 0.0), Vector3(47.2, 52.2, -20.0)]: _sandbags(Vector3(sb.x, 0.0, sb.y), sb.z)
	for br: Vector3 in [Vector3(-29.5, -2.5, 25.0), Vector3(-8.2, -33.2, 14.0), Vector3(32.5, -19.5, -18.0), Vector3(24.0, 36.2, 10.0)]: _barricade(Vector3(br.x, 0.0, br.y), br.z)
	_tape(Vector3(-29.5, 0.82, -2.5), Vector3(-34.2, 0.82, 0.5), 0.22)
	_emit_common([Vector4(-6.0, -28.0, 1.6, 15.0), Vector4(18.0, -24.0, 1.45, -22.0), Vector4(-18.0, 2.0, 1.5, 35.0), Vector4(28.0, 48.0, 1.5, -12.0), Vector4(45.0, 39.0, 1.35, 28.0)],
		[Vector4(-16.0, 0.0, -26.0, 35.0), Vector4(4.0, 0.0, -31.0, -24.0), Vector4(-34.0, 0.0, 10.5, 72.0), Vector4(22.0, 0.0, 37.5, 14.0), Vector4(46.0, 0.0, 48.0, -52.0)], 0.0, 0.0, PackedVector3Array(), 0, 0)

func _add_harbor_mist() -> void:
	var sh: Shader = Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled, blend_mix, depth_draw_never;\nuniform vec4 mist_color : source_color = vec4(0.46, 0.62, 0.68, 0.16);\nvoid fragment() { float s = smoothstep(1.0, 0.18, length(UV * 2.0 - vec2(1.0))); ALBEDO = mist_color.rgb; ALPHA = mist_color.a * s * s; }\n"
	var mat: ShaderMaterial = ShaderMaterial.new(); mat.shader = sh
	_b.register(mat, "HarborMist")
	for p: Vector4 in [Vector4(-42.0, 32.0, 12.0, 13.0), Vector4(-16.0, 22.0, 12.0, 10.0), Vector4(18.0, 20.0, 13.0, 9.0), Vector4(34.0, 26.0, 11.0, 9.0)]:
		_b.quad(mat, Vector3(p.x, -1.08, p.y), Vector3.RIGHT * p.z, Vector3.BACK * p.w, Vector3.UP)

func _dress_maple_hollow() -> void:
	var iron: StandardMaterial3D = _mat("232832", 0.65)
	for ar: Vector4 in [Vector4(31.8, -21.8, 7.0, 90.0), Vector4(44.0, 4.2, 7.2, 0.0), Vector4(47.0, -52.0, 6.0, 0.0)]:
		var pos: Vector3 = Vector3(ar.x, 0.0, ar.y); var right: Vector3 = PropMeshBuilder.axes(ar.w)[0]; var hw: float = ar.z * 0.5
		for sd: float in [-1.0, 1.0]:
			_b.box(iron, pos + right * (sd * hw) + Vector3(0.0, 2.2, 0.0), Vector3(0.18, 4.4, 0.18), Color.WHITE, Vector3(0.0, ar.w, 0.0))
			var lp: Vector3 = pos + right * (sd * (hw - 0.55)) + Vector3(0.0, 3.95, 0.0)
			_b.box(iron, lp + Vector3(0.0, 0.16, 0.0), Vector3(0.28, 0.06, 0.28)); _b.box(_candle_mat, lp, Vector3(0.20, 0.28, 0.20)); _b.box(iron, lp + Vector3(0.0, -0.16, 0.0), Vector3(0.24, 0.05, 0.24))
		var prev: Vector3 = pos - right * hw + Vector3(0.0, 4.4, 0.0)
		for i: int in range(1, 7):
			var t: float = float(i) / 6.0; var cur: Vector3 = pos + right * lerpf(-hw, hw, t) + Vector3(0.0, 4.4 + sin(t * PI) * 1.15, 0.0)
			_b.beam(iron, prev, cur, 0.11); _b.beam(iron, prev - Vector3.UP * 0.34, cur - Vector3.UP * 0.34, 0.07)
			_b.box(iron, (prev + cur) * 0.5 - Vector3.UP * 0.17, Vector3(0.06, 0.34, 0.06)); prev = cur
		_b.box(iron, pos + Vector3(0.0, 5.95, 0.0), Vector3(0.10, 0.95, 0.10), Color.WHITE, Vector3(0.0, ar.w, 0.0))
		_b.box(iron, pos + Vector3(0.0, 6.13, 0.0), Vector3(0.54, 0.09, 0.09), Color.WHITE, Vector3(0.0, ar.w, 0.0))
	var iron2: StandardMaterial3D = _mat("22262e", 0.68)
	for lp: Vector3 in [Vector3(44.6, -14.0, 90.0), Vector3(49.4, -14.0, -90.0), Vector3(44.6, -26.0, 90.0), Vector3(49.4, -26.0, -90.0),
			Vector3(44.6, -38.0, 90.0), Vector3(49.4, -38.0, -90.0), Vector3(20.5, -31.0, 0.0), Vector3(27.5, -31.0, 0.0), Vector3(-5.0, 38.0, 180.0), Vector3(-8.2, -2.2, -125.0)]:
		var p: Vector3 = Vector3(lp.x, 0.0, lp.y); var fwd: Vector3 = PropMeshBuilder.axes(lp.z)[1]; var h: Vector3 = p + Vector3(0.0, 2.12, 0.0) + fwd * 0.42
		_b.cyl(iron2, p + Vector3(0.0, 1.15, 0.0), 0.045, 2.3, Color.WHITE, 0.85, Vector3.ZERO, 5)
		_b.beam(iron2, p + Vector3(0.0, 2.25, 0.0), p + Vector3(0.0, 2.42, 0.0) + fwd * 0.42, 0.05)
		_b.box(iron2, h + Vector3(0.0, 0.16, 0.0), Vector3(0.28, 0.06, 0.28)); _b.box(_candle_mat, h, Vector3(0.18, 0.24, 0.18)); _b.box(iron2, h + Vector3(0.0, -0.15, 0.0), Vector3(0.24, 0.05, 0.24))
	_dress_maple_hollow_props()
	preload("res://props/story/maple_hollow_story.gd").install(get_parent() as Node3D)

func _dress_maple_hollow_props() -> void:
	_cargo(Vector3(-9.5, 0.0, -1.6), 28.0, false)
	var wax: StandardMaterial3D = _mat("e6dcc6", 0.85)
	for i: int in 5:
		var z: float = -44.0 + float(i) * 7.0
		for gp: Vector3 in [Vector3(35.6, z, 90.0), Vector3(57.4, z + 2.0, -90.0)]:
			var ax: Array[Vector3] = PropMeshBuilder.axes(gp.z); var o: Vector3 = Vector3(gp.x, 0.0, gp.y)
			for cs: Vector3 in [Vector3(0.0, 0.0, 0.26), Vector3(0.16, 0.08, 0.18), Vector3(-0.14, 0.10, 0.21)]:
				var cp: Vector3 = o + ax[0] * cs.x + ax[1] * cs.y
				_b.cyl(wax, cp + Vector3(0.0, cs.z * 0.5, 0.0), 0.05, cs.z, Color.WHITE, 0.92, Vector3.ZERO, 6)
				_b.cyl(_candle_mat, cp + Vector3(0.0, cs.z + 0.05, 0.0), 0.032, 0.09, Color.WHITE, 0.25, Vector3.ZERO, 5)
		if i % 2 == 0:
			_pumpkin(Vector3(35.8, 0.0, z + 1.4), 0.88, 75.0); _pumpkin(Vector3(57.2, 0.0, z - 1.2), 0.92, -85.0)
	for p: Vector4 in [Vector4(32.8, -18.8, 0.96, -90.0), Vector4(32.8, -24.8, 0.85, -80.0), Vector4(41.2, 3.2, 0.94, 15.0), Vector4(46.8, 3.2, 0.86, -15.0),
			Vector4(15.2, -31.0, 0.92, 10.0), Vector4(18.8, -31.0, 0.82, -12.0), Vector4(2.2, 38.4, 0.95, 180.0), Vector4(7.0, 38.4, 0.86, 172.0),
			Vector4(-5.8, -31.8, 0.90, 40.0), Vector4(-2.6, -28.0, 0.82, -35.0)]:
		_pumpkin(Vector3(p.x, 0.0, p.y), p.z, p.w)
	var fire: Vector3 = Vector3(-4.0, 0.18, -30.0); var coal: StandardMaterial3D = _mat("2a1e1c", 0.95)
	_b.cyl(_flame_mat, fire + Vector3(0.0, 0.34, 0.0), 0.30, 0.72, Color.WHITE, 0.06, Vector3(0.0, 15.0, 4.0), 6)
	_b.cyl(_flame_mat, fire + Vector3(0.18, 0.24, 0.12), 0.20, 0.50, Color.WHITE, 0.08, Vector3(8.0, 0.0, -12.0), 5)
	_b.cyl(_flame_mat, fire + Vector3(-0.16, 0.26, -0.10), 0.22, 0.54, Color.WHITE, 0.08, Vector3(-10.0, 20.0, 10.0), 5)
	for i: int in 5:
		var a: float = float(i) * TAU / 5.0
		_b.box(coal, fire + Vector3(cos(a) * 0.42, 0.06, sin(a) * 0.42), Vector3(0.22, 0.14, 0.18), Color.WHITE, Vector3(0.0, float(i) * 37.0, 0.0))
	var rpoles: PackedVector3Array = [Vector3(-54.0, 0.0, 36.2), Vector3(-26.0, 0.0, 37.2), Vector3(8.0, 0.0, 34.5), Vector3(36.0, 0.0, 25.5), Vector3(58.0, 0.0, 19.5)]
	for i: int in rpoles.size():
		_pole(rpoles[i], 7.4, 82.0, i == 1)
		if i > 0:
			_wire(rpoles[i - 1] + Vector3(0.0, 6.85, 0.0), rpoles[i] + Vector3(0.0, 6.85, 0.0), 0.75, 0.036, 7)
			_wire(rpoles[i - 1] + Vector3(0.0, 6.30, 0.0), rpoles[i] + Vector3(0.0, 6.30, 0.0), 0.82, 0.030, 7)
	_wire(Vector3(-26.0, 6.85, 37.2), Vector3(-14.0, 5.4, 43.2), 0.52, 0.030, 5)
	_span(Vector3(-8.2, 3.45, 39.5), Vector3(2.2, 3.20, 39.2), 0.40, 7, "ffbd5c")
	_sandbags(Vector3(-19.5, 0.0, 37.0), -12.0); _sandbags(Vector3(12.0, 0.0, -30.5), 18.0)
	_barricade(Vector3(-58.5, 0.0, 34.8), 88.0); _barricade(Vector3(58.5, 0.0, 17.8), 92.0); _barricade(Vector3(-1.5, 0.0, 36.2), 12.0)
	_tape(Vector3(-1.5, 0.82, 36.2), Vector3(2.2, 0.82, 39.0), 0.18)
	_candy_bag(Vector3(24.5, 0.04, -17.5), 40.0, "eb7a24"); _candy_bag(Vector3(-7.2, 0.04, 37.8), -32.0, "8c4ec4"); _bike(Vector3(-18.8, 0.04, 41.2), 68.0, "c84c48", true)
	var reed: StandardMaterial3D = _mat("4f6846", 0.90); var head: StandardMaterial3D = _mat("5a3b2c", 0.92)
	for bx: float in [-50.4, -43.0]:
		for dz: float in [-5.8, -4.6, 2.2, 3.6]:
			for k: int in 3:
				var rp: Vector3 = Vector3(bx + float(k - 1) * 0.28, -1.65, -2.0 + dz + float(k % 2) * 0.25); var rr: Vector3 = Vector3(float(k - 1) * 6.0, 0.0, float(k) * 4.0)
				_b.cyl(reed, rp + Vector3(0.0, 0.65, 0.0), 0.032, 1.35, Color.WHITE, 0.7, rr, 4); _b.cyl(head, rp + Vector3(0.0, 1.22, 0.0), 0.06, 0.26, Color.WHITE, 0.9, rr, 5)
	_emit_common([Vector4(-24.2, 41.5, 1.35, 16.0), Vector4(14.6, -25.5, 1.25, 80.0), Vector4(26.5, -15.0, 1.30, -15.0), Vector4(45.5, 31.0, 1.40, -40.0)],
		[Vector4(-6.0, 0.04, 34.0, 28.0), Vector4(19.5, 0.04, -23.0, -36.0), Vector4(-10.0, 0.04, 1.5, 55.0), Vector4(44.2, 0.04, -19.0, -18.0)], 0.04, 0.04,
		PackedVector3Array([Vector3(8.0, 0.03, -34.0), Vector3(24.0, 0.03, -33.0), Vector3(17.0, 0.03, -29.0), Vector3(38.0, 0.03, -22.0), Vector3(47.0, 0.03, -16.0), Vector3(47.0, 0.03, -34.0), Vector3(54.0, 0.03, -26.0), Vector3(-3.0, 0.03, 25.0), Vector3(-11.0, 0.03, 34.0), Vector3(2.0, 0.03, 34.0), Vector3(-12.0, 0.03, -10.0), Vector3(-6.0, 0.03, -2.0), Vector3(-18.0, 0.03, -36.0), Vector3(-8.0, 0.03, -34.0), Vector3(-39.5, 0.03, -1.5), Vector3(-53.5, 0.03, -2.5), Vector3(32.0, 0.03, 28.0)]), 8, 100)
