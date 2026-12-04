class_name MapleHollowStory
extends Node3D
## Visual-only 1987 Halloween environmental storytelling for Maple Hollow.
## "Rangers Gone Quiet, Cordoned Trailhead & Chapel Sanctuary" (Oct 31, 1987).
##
## - Adds ZERO collision shapes, ZERO navmesh edits, ZERO dynamic lights, ZERO Label3Ds.
## - Batches all static geometry into <= 10 shared ArrayMeshes (vertex-colored matte &
##   metal passes, 3 animated emissives, 1 additive glow/pool pass reusing
##   props/shelter_glow.gdshader, and 4 nearest-filtered painted 1987 textures).
## - No-ops completely on headless dedicated servers.

const GLOW_SHADER := preload("res://props/shelter_glow.gdshader")
const TEX_CLOSED := preload("res://assets/textures/story_maple_hollow_closed.png")
const TEX_CHAPEL := preload("res://assets/textures/story_maple_hollow_chapel.png")
const TEX_CHECKPOINT := preload("res://assets/textures/story_maple_hollow_checkpoint.png")
const TEX_MAP_FLYER := preload("res://assets/textures/story_maple_hollow_map_flyer.png")

var _web := false
var _clock := 0.0
var _storm := 0.0

var _matte_mat: StandardMaterial3D
var _metal_mat: StandardMaterial3D
var _flare_mat: StandardMaterial3D
var _candle_mat: StandardMaterial3D
var _radio_mat: StandardMaterial3D
var _glow_mat: ShaderMaterial
var _sign_mats := {}

var _st_matte: SurfaceTool
var _st_metal: SurfaceTool
var _st_flare: SurfaceTool
var _st_candle: SurfaceTool
var _st_radio: SurfaceTool
var _st_glow: SurfaceTool
var _st_signs := {}

var _prim_cache := {} # key -> [PackedVector3Array verts, PackedVector3Array norms, PackedInt32Array idx]


static func install(level: Node3D) -> void:
	if level == null or DisplayServer.get_name() == "headless":
		return
	var tree := level.get_tree()
	if tree:
		var net := tree.root.get_node_or_null("Net")
		if net and net.get("dedicated"):
			return
	if level.has_node("MapleHollowStory"):
		return
	var node := MapleHollowStory.new()
	node.name = "MapleHollowStory"
	level.add_child(node)
	node._build()


func _build() -> void:
	_web = OS.has_feature("web") or WebMaterials.emulate_web_look()
	_init_materials()
	_init_surface_tools()
	_init_primitives()

	_build_trailhead_checkpoint()
	_build_south_culvert_and_west_roadblock()
	_build_chapel_sanctuary()
	_build_cemetery_gates()
	_build_campground_leanto1_cabin1()
	_build_creek_crossing_and_north_culvert()
	_build_cabin2_and_leanto2()
	_build_east_roadblock_and_tower()

	_commit_all()
	_prim_cache.clear()


func _init_materials() -> void:
	_matte_mat = StandardMaterial3D.new()
	_matte_mat.albedo_color = Color.WHITE
	_matte_mat.vertex_color_use_as_albedo = true
	_matte_mat.vertex_color_is_srgb = true
	_matte_mat.roughness = 0.88

	_metal_mat = StandardMaterial3D.new()
	_metal_mat.albedo_color = Color.WHITE
	_metal_mat.vertex_color_use_as_albedo = true
	_metal_mat.vertex_color_is_srgb = true
	_metal_mat.roughness = 0.45
	_metal_mat.metallic = 0.25

	_flare_mat = _make_emissive(Color("#ff5224"), 3.2)
	_candle_mat = _make_emissive(Color("#ffc45c"), 2.45)
	_radio_mat = _make_emissive(Color("#54f0a8"), 2.0)

	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = GLOW_SHADER
	_glow_mat.set_shader_parameter("energy", 1.85)
	_glow_mat.set_shader_parameter("fade_start", 28.0)
	_glow_mat.set_shader_parameter("fade_length", 44.0)

	_sign_mats = {
		"closed": _make_sign_mat(TEX_CLOSED, Color(0.82, 0.82, 0.80)),
		"chapel": _make_sign_mat(TEX_CHAPEL, Color(0.82, 0.82, 0.80)),
		"checkpoint": _make_sign_mat(TEX_CHECKPOINT, Color(0.84, 0.84, 0.82)),
		"paper": _make_sign_mat(TEX_MAP_FLYER, Color(0.68, 0.68, 0.66)),
	}


func _make_emissive(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.30
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


func _make_sign_mat(tex: Texture2D, tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = tint
	m.albedo_texture = tex
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	return m


func _init_surface_tools() -> void:
	_st_matte = _new_st()
	_st_metal = _new_st()
	_st_flare = _new_st()
	_st_candle = _new_st()
	_st_radio = _new_st()
	_st_glow = _new_st()
	for k: String in _sign_mats.keys():
		_st_signs[k] = _new_st()


func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _init_primitives() -> void:
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	_cache_mesh("box", bm)
	for spec: Array in [[6, 1.0], [8, 1.0], [7, 0.14], [6, 0.25], [8, 0.85]]:
		var sides: int = spec[0]
		var ratio: float = spec[1]
		var cm := CylinderMesh.new()
		cm.radial_segments = sides
		cm.rings = 0
		cm.height = 1.0
		cm.bottom_radius = 0.5
		cm.top_radius = 0.5 * ratio
		_cache_mesh("cyl_%d_%.2f" % [sides, ratio], cm)


func _cache_mesh(key: String, mesh: PrimitiveMesh) -> void:
	var arr := mesh.get_mesh_arrays()
	_prim_cache[key] = [
		arr[Mesh.ARRAY_VERTEX] as PackedVector3Array,
		arr[Mesh.ARRAY_NORMAL] as PackedVector3Array,
		arr[Mesh.ARRAY_INDEX] as PackedInt32Array,
	]


func _process(delta: float) -> void:
	_clock = fmod(_clock + delta, 1000.0)
	var wm := get_tree().root.get_node_or_null("WeatherManager")
	var target_storm := clampf(float(wm.get("storm_intensity")), 0.0, 1.0) if wm else 0.5
	# Keep road flares & vigil candles lively even in Calm, swelling gently in Downpour.
	_storm = move_toward(_storm, lerpf(0.55, 1.0, target_storm), delta * 0.5)
	if _glow_mat:
		_glow_mat.set_shader_parameter("clock", _clock)
		_glow_mat.set_shader_parameter("storm", _storm)
	if _flare_mat:
		var fl := 0.84 + 0.16 * sin(_clock * 16.5) + 0.11 * sin(_clock * 33.7 + 0.8) + 0.06 * sin(_clock * 53.1)
		_flare_mat.emission_energy_multiplier = 3.3 * clampf(fl, 0.58, 1.24)
	if _candle_mat:
		var c := 0.84 + 0.12 * sin(_clock * 6.9 + 0.5) + 0.07 * sin(_clock * 15.3)
		_candle_mat.emission_energy_multiplier = 2.4 * clampf(c, 0.60, 1.12)
	if _radio_mat:
		var pulse := 1.0 if fmod(_clock * 0.85, 1.0) < 0.72 else 0.25
		_radio_mat.emission_energy_multiplier = 2.0 * pulse


func _commit_all() -> void:
	_commit_st(_st_matte, _matte_mat, "StoryMatte")
	_commit_st(_st_metal, _metal_mat, "StoryMetal")
	_commit_st(_st_flare, _flare_mat, "StoryFlareEmissive")
	_commit_st(_st_candle, _candle_mat, "StoryCandleEmissive")
	_commit_st(_st_radio, _radio_mat, "StoryRadioEmissive")
	_commit_st(_st_glow, _glow_mat, "StoryGlowHalos", true)
	for k: String in _st_signs.keys():
		_commit_st(_st_signs[k] as SurfaceTool, _sign_mats[k] as Material, "StoryTex_" + k)


func _commit_st(st: SurfaceTool, mat: Material, node_name: String, is_glow := false) -> void:
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if is_glow:
		mi.extra_cull_margin = 2.2
	add_child(mi)


# ==============================================================================
# LOW-LEVEL GEOMETRY & TRANSFORM HELPERS
# ==============================================================================

func _append_prim(st: SurfaceTool, prim_key: String, xform: Transform3D, color: Color, colored := true) -> void:
	var data: Array = _prim_cache[prim_key]
	var verts: PackedVector3Array = data[0]
	var norms: PackedVector3Array = data[1]
	var idx: PackedInt32Array = data[2]
	var nb := xform.basis.inverse().transposed()
	for i in idx:
		st.set_normal((nb * norms[i]).normalized())
		if colored:
			st.set_color(color)
		st.add_vertex(xform * verts[i])


func _box(pos: Vector3, size: Vector3, hex: String, rot_deg := Vector3.ZERO, metal := false) -> void:
	var b := Basis.from_euler(rot_deg * PI / 180.0).scaled_local(size)
	_append_prim(_st_metal if metal else _st_matte, "box", Transform3D(b, pos), Color(hex), true)


func _box_st(st: SurfaceTool, pos: Vector3, size: Vector3, rot_deg := Vector3.ZERO) -> void:
	var b := Basis.from_euler(rot_deg * PI / 180.0).scaled_local(size)
	_append_prim(st, "box", Transform3D(b, pos), Color.WHITE, false)


func _ensure_cyl(sides: int, top_ratio: float) -> String:
	var key := "cyl_%d_%.2f" % [sides, top_ratio]
	if not _prim_cache.has(key):
		var cm := CylinderMesh.new()
		cm.radial_segments = sides
		cm.rings = 0
		cm.height = 1.0
		cm.bottom_radius = 0.5
		cm.top_radius = 0.5 * top_ratio
		_cache_mesh(key, cm)
	return key


func _cyl(pos: Vector3, radius: float, height: float, hex: String, rot_deg := Vector3.ZERO,
		sides := 8, top_ratio := 1.0, metal := false) -> void:
	var key := _ensure_cyl(sides, top_ratio)
	var b := Basis.from_euler(rot_deg * PI / 180.0).scaled_local(Vector3(radius * 2.0, height, radius * 2.0))
	_append_prim(_st_metal if metal else _st_matte, key, Transform3D(b, pos), Color(hex), true)


func _cyl_st(st: SurfaceTool, pos: Vector3, radius: float, height: float, rot_deg := Vector3.ZERO,
		sides := 6, top_ratio := 1.0) -> void:
	var key := _ensure_cyl(sides, top_ratio)
	var b := Basis.from_euler(rot_deg * PI / 180.0).scaled_local(Vector3(radius * 2.0, height, radius * 2.0))
	_append_prim(st, key, Transform3D(b, pos), Color.WHITE, false)


func _beam(a: Vector3, b: Vector3, thickness: float, hex: String, metal := false) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.002:
		return
	var dir := d / length
	var q := Quaternion(Vector3.UP, dir)
	if dir.y < -0.999:
		q = Quaternion(Vector3.RIGHT, PI)
	var basis := Basis(q) * Basis.from_scale(Vector3(thickness, length, thickness))
	_append_prim(_st_metal if metal else _st_matte, "box", Transform3D(basis, (a + b) * 0.5), Color(hex), true)


func _uv_quad(st: SurfaceTool, c: Vector3, r: Vector3, u: Vector3, n: Vector3,
		uv_min := Vector2.ZERO, uv_max := Vector2.ONE) -> void:
	var corners := [c - r + u, c + r + u, c + r - u, c - r - u]
	var uvs := [
		Vector2(uv_min.x, uv_min.y),
		Vector2(uv_max.x, uv_min.y),
		Vector2(uv_max.x, uv_max.y),
		Vector2(uv_min.x, uv_max.y),
	]
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(n)
		st.set_uv(uvs[i])
		st.add_vertex(corners[i])


func _glow_quad(c: Vector3, r: Vector3, u: Vector3, n: Vector3, tint: Color, fseed: float, billboard := false) -> void:
	var corners := [c - r + u, c + r + u, c + r - u, c - r - u]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var offs := [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]
	var col := Color(tint.r, tint.g, tint.b, fseed)
	for i: int in [0, 1, 2, 0, 2, 3]:
		_st_glow.set_normal(n)
		_st_glow.set_color(col)
		_st_glow.set_uv(uvs[i])
		_st_glow.set_uv2(offs[i] * r.length() if billboard else Vector2.ZERO)
		_st_glow.add_vertex(c if billboard else corners[i])


func _local_pt(origin: Vector3, yaw_deg: float, local: Vector3) -> Vector3:
	return origin + Basis(Vector3.UP, deg_to_rad(yaw_deg)) * local


func _axes(yaw_deg: float) -> Array[Vector3]:
	var r := deg_to_rad(yaw_deg)
	var fwd := Vector3(sin(r), 0.0, cos(r))
	var right := Vector3(cos(r), 0.0, -sin(r))
	return [right, fwd]


# ==============================================================================
# REUSABLE 1987 FORESTRY / CIVIL DEFENSE / CAMPING STORY PROPS
# ==============================================================================

func _sawhorse_barricade(pos: Vector3, yaw := 0.0, sign_kind := "") -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	var rot := Vector3(0.0, yaw, 0.0)
	# Weathered timber A-frame legs + steel gussets
	for sx: float in [-0.74, 0.74]:
		_box(pos + right * sx + fwd * 0.19 + Vector3(0.0, 0.44, 0.0), Vector3(0.085, 0.92, 0.085), "#6c533c", Vector3(-16.0, yaw, 0.0))
		_box(pos + right * sx - fwd * 0.19 + Vector3(0.0, 0.44, 0.0), Vector3(0.085, 0.92, 0.085), "#6c533c", Vector3(16.0, yaw, 0.0))
		_box(pos + right * sx + Vector3(0.0, 0.30, 0.0), Vector3(0.07, 0.07, 0.46), "#4f3e2e", rot)
		_box(pos + right * sx + Vector3(0.0, 0.85, 0.0), Vector3(0.11, 0.12, 0.14), "#3c434a", rot, true)
	# Striped top plank
	_box(pos + Vector3(0.0, 0.76, 0.0), Vector3(1.92, 0.24, 0.08), "#dfae30", rot)
	for i in 4:
		_box(pos + right * (-0.60 + float(i) * 0.40) + Vector3(0.0, 0.76, 0.0), Vector3(0.15, 0.25, 0.095), "#1c2024", Vector3(0.0, yaw, 22.0))
	# Lower secondary timber rail
	_box(pos + Vector3(0.0, 0.42, 0.0), Vector3(1.62, 0.12, 0.06), "#7a6148", rot)
	if not sign_kind.is_empty():
		_sign_board_only(pos + fwd * 0.095 + Vector3(0.0, 0.84, 0.0), yaw, sign_kind, 1.24, 0.62)


func _sandbag_berm(pos: Vector3, yaw := 0.0, cols := 3, rows := 2) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	for r in rows:
		var count := cols - (r % 2)
		for i in count:
			var offset := (float(i) - float(count - 1) * 0.5) * 0.56
			var p := pos + right * offset + Vector3(0.0, 0.11 + float(r) * 0.20, 0.0)
			var hex := "#9a886b" if (i + r) % 2 == 0 else "#817056"
			var jitter := float((i * 11 + r * 5) % 9 - 4)
			_box(p, Vector3(0.54, 0.21, 0.34), hex, Vector3(0.0, yaw + jitter, 0.0))


func _traffic_cone(pos: Vector3, yaw := 0.0, knocked := false) -> void:
	if not knocked:
		_box(pos + Vector3(0.0, 0.025, 0.0), Vector3(0.36, 0.05, 0.36), "#23262b", Vector3(0.0, yaw, 0.0))
		_cyl(pos + Vector3(0.0, 0.34, 0.0), 0.145, 0.62, "#e85a24", Vector3(0.0, yaw, 0.0), 7, 0.14, true)
		_cyl(pos + Vector3(0.0, 0.44, 0.0), 0.095, 0.13, "#eae4d6", Vector3(0.0, yaw, 0.0), 7, 0.85, false)
	else:
		var ax := _axes(yaw)
		var fwd := ax[1]
		var rot := Vector3(81.0, yaw, 0.0)
		_box(pos + Vector3(0.0, 0.17, 0.0) - fwd * 0.18, Vector3(0.36, 0.05, 0.36), "#23262b", rot)
		_cyl(pos + Vector3(0.0, 0.12, 0.0) + fwd * 0.12, 0.145, 0.62, "#e85a24", rot, 7, 0.14, true)
		_cyl(pos + Vector3(0.0, 0.11, 0.0) + fwd * 0.22, 0.095, 0.13, "#eae4d6", rot, 7, 0.85, false)


func _wooden_stake(pos: Vector3, height := 1.06, yaw := 0.0) -> void:
	var rot := Vector3(0.0, yaw, 0.0)
	_box(pos + Vector3(0.0, height * 0.5, 0.0), Vector3(0.085, height, 0.085), "#654d39", rot)
	_box(pos + Vector3(0.0, height - 0.12, 0.0), Vector3(0.10, 0.09, 0.10), "#e86428", rot)


func _cordon_tape(a: Vector3, b: Vector3, sag := 0.20, torn_near_b := false) -> void:
	var segs := 5 if _web else 8
	var end_i := segs - 1 if torn_near_b else segs
	var prev := a
	for i in range(1, end_i + 1):
		var t := float(i) / float(segs)
		var p := a.lerp(b, t)
		p.y -= 4.0 * sag * t * (1.0 - t)
		var d := p - prev
		var mid := (prev + p) * 0.5
		var yaw := rad_to_deg(atan2(d.x, d.z)) + 90.0
		var hex := "#f2c62c" if i % 2 == 0 else "#1c2024"
		_box(mid, Vector3(d.length() + 0.015, 0.08, 0.014), hex, Vector3(0.0, yaw, 0.0))
		prev = p
	if torn_near_b:
		# Snapped limp ribbon tail drooping down from the break and from post b
		var drop_a := prev + Vector3(0.0, -0.46, 0.0)
		_box((prev + drop_a) * 0.5, Vector3(0.08, 0.48, 0.014), "#f2c62c", Vector3(6.0, 24.0, 10.0))
		var drop_b := b + Vector3(0.0, -0.34, 0.0)
		_box((b + drop_b) * 0.5, Vector3(0.08, 0.36, 0.014), "#1c2024", Vector3(-8.0, -18.0, -8.0))


func _road_flare(pos: Vector3, yaw := 0.0, fseed := 0.18) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	# Wire bipod stand legs resting on ground
	_box(pos + fwd * 0.08 + right * 0.06 + Vector3(0.0, 0.035, 0.0), Vector3(0.018, 0.08, 0.018), "#2c3138", Vector3(0.0, yaw, -22.0), true)
	_box(pos + fwd * 0.08 - right * 0.06 + Vector3(0.0, 0.035, 0.0), Vector3(0.018, 0.08, 0.018), "#2c3138", Vector3(0.0, yaw, 22.0), true)
	# Red cardboard flare body resting on ground at back, tilted gently up at burning tip
	var body_c := pos + Vector3(0.0, 0.055, 0.0)
	_cyl(body_c, 0.028, 0.34, "#ba322a", Vector3(80.0, yaw, 0.0), 6, 1.0, false)
	_cyl(body_c - fwd * 0.14, 0.030, 0.05, "#dfd2b4", Vector3(80.0, yaw, 0.0), 6, 1.0, false)
	# Flickering white-hot / red-orange burning tip
	var tip := pos + fwd * 0.18 + Vector3(0.0, 0.095, 0.0)
	_cyl_st(_st_flare, tip, 0.040, 0.095, Vector3(72.0, yaw, 0.0), 6, 0.25)
	# Camera-facing fiery red-orange halo + soft crimson ground light pool (1 draw call via StoryGlowHalos)
	_glow_quad(tip + Vector3(0.0, 0.04, 0.0), Vector3.RIGHT * 0.42, Vector3.UP * 0.42, Vector3.BACK, Color(0.42, 0.08, 0.02), fseed, true)
	_glow_quad(pos + Vector3(0.0, 0.032, 0.0), Vector3.RIGHT * 1.85, Vector3.FORWARD * 1.85, Vector3.UP, Color(0.32, 0.055, 0.018), fseed, false)


func _sign_board_only(center: Vector3, yaw: float, kind: String, width := 1.36, height := 0.68) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	var rot := Vector3(0.0, yaw, 0.0)
	# Generous 0.05m separation between backing plank and sign face prevents PS1 vertex-snap Z-fighting.
	_box(center - fwd * 0.045, Vector3(width + 0.06, height + 0.06, 0.045), "#544132", rot)
	var st := _st_signs[kind] as SurfaceTool
	_uv_quad(st, center + fwd * 0.025, right * (width * 0.5), Vector3.UP * (height * 0.5), fwd)


func _stencil_sign_post(pos: Vector3, yaw: float, kind: String, post_h := 1.68, width := 1.44, height := 0.72) -> void:
	var ax := _axes(yaw)
	var fwd := ax[1]
	var rot := Vector3(0.0, yaw, 0.0)
	_box(pos + Vector3(0.0, post_h * 0.5, 0.0), Vector3(0.11, post_h, 0.11), "#584434", rot)
	# Small diagonal foot brace
	_box(pos - fwd * 0.12 + Vector3(0.0, 0.26, 0.0), Vector3(0.08, 0.56, 0.08), "#4c3b2d", Vector3(24.0, yaw, 0.0))
	_sign_board_only(pos + fwd * 0.08 + Vector3(0.0, post_h - height * 0.46, 0.0), yaw, kind, width, height)


func _evac_flyer(pos: Vector3, yaw := 0.0) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	var st := _st_signs["paper"] as SurfaceTool
	_uv_quad(st, pos + Vector3(0.0, 0.008, 0.0), right * 0.16, fwd * 0.21, Vector3.UP, Vector2(0.0, 0.52), Vector2(1.0, 1.0))


func _checkpoint_table(pos: Vector3, yaw := 0.0) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	var rot := Vector3(0.0, yaw, 0.0)
	var th := 0.76
	# Folding steel legs + cross braces
	for sx: float in [-0.66, 0.66]:
		for sz: float in [-0.30, 0.30]:
			_box(pos + right * sx + fwd * sz + Vector3(0.0, th * 0.5, 0.0), Vector3(0.04, th, 0.04), "#36403a", rot, true)
		_box(pos + right * sx + Vector3(0.0, 0.26, 0.0), Vector3(0.03, 0.03, 0.60), "#36403a", rot, true)
	# Weathered plywood folding tabletop
	_box(pos + Vector3(0.0, th, 0.0), Vector3(1.56, 0.045, 0.78), "#84694c", rot)
	var top_y := th + 0.025
	# Unfolded 1987 Maple Hollow contour topo map (UV top half of map_flyer.png)
	var map_c := pos - right * 0.22 + fwd * 0.02 + Vector3(0.0, top_y + 0.006, 0.0)
	var map_ax := _axes(yaw + 6.0)
	_uv_quad(_st_signs["paper"] as SurfaceTool, map_c, map_ax[0] * 0.34, map_ax[1] * 0.24, Vector3.UP, Vector2(0.0, 0.0), Vector2(1.0, 0.49))
	# Stone paperweight & brass compass on map corner
	_box(map_c + map_ax[0] * 0.22 + map_ax[1] * 0.14 + Vector3(0.0, 0.03, 0.0), Vector3(0.09, 0.06, 0.08), "#6c7076", Vector3(0.0, yaw + 30.0, 0.0))
	# Wooden clipboard with evacuation roster sheet
	var cb_p := pos - right * 0.56 - fwd * 0.16 + Vector3(0.0, top_y + 0.01, 0.0)
	var cb_ax := _axes(yaw - 18.0)
	_box(cb_p, Vector3(0.24, 0.016, 0.33), "#63462d", Vector3(0.0, yaw - 18.0, 0.0))
	_uv_quad(_st_signs["paper"] as SurfaceTool, cb_p + Vector3(0.0, 0.012, 0.0), cb_ax[0] * 0.10, cb_ax[1] * 0.13, Vector3.UP, Vector2(0.0, 0.52), Vector2(1.0, 1.0))
	_box(cb_p + cb_ax[1] * 0.14 + Vector3(0.0, 0.018, 0.0), Vector3(0.09, 0.016, 0.035), "#9ea6ac", Vector3(0.0, yaw - 18.0, 0.0), true)
	# Abandoned Forestry field-radio pack with handset & angled whip antenna
	var rad_p := pos + right * 0.44 + fwd * 0.06 + Vector3(0.0, top_y, 0.0)
	_field_radio(rad_p, yaw - 24.0)
	# Tipped thermos & metal camp mug on front corner
	var th_p := pos + right * 0.14 - fwd * 0.24 + Vector3(0.0, top_y + 0.045, 0.0)
	_cyl(th_p, 0.042, 0.26, "#b83c34", Vector3(90.0, yaw + 34.0, 0.0), 6, 1.0, true)
	_cyl(th_p + right * 0.13, 0.045, 0.055, "#d8d4c8", Vector3(90.0, yaw + 34.0, 0.0), 6, 1.0, true)
	_cyl(pos - right * 0.05 - fwd * 0.26 + Vector3(0.0, top_y + 0.045, 0.0), 0.042, 0.09, "#4d7874", Vector3.ZERO, 6, 1.0, true)


func _field_radio(pos: Vector3, yaw := 0.0) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	var rot := Vector3(0.0, yaw, 0.0)
	# Olive-drab steel transceiver body
	_box(pos + Vector3(0.0, 0.14, 0.0), Vector3(0.36, 0.28, 0.22), "#475845", rot, true)
	# Front recessed control face + glowing telemetry dial LED
	_box(pos + fwd * 0.112 + Vector3(0.0, 0.16, 0.0), Vector3(0.28, 0.18, 0.02), "#242a26", rot, true)
	_box_st(_st_radio, pos + fwd * 0.125 + right * 0.05 + Vector3(0.0, 0.18, 0.0), Vector3(0.08, 0.045, 0.015), rot)
	# Dials & speaker grille
	_cyl(pos + fwd * 0.13 - right * 0.07 + Vector3(0.0, 0.16, 0.0), 0.026, 0.025, "#1a1e20", Vector3(90.0, yaw, 0.0), 6, 1.0, true)
	# Dropped handset resting beside radio
	_box(pos - right * 0.26 + fwd * 0.08 + Vector3(0.0, 0.03, 0.0), Vector3(0.20, 0.045, 0.055), "#1d2124", Vector3(0.0, yaw + 28.0, 0.0))
	# Angled black whip antenna rising 1.38m into the misty air
	var ant_base := pos + right * 0.12 - fwd * 0.04 + Vector3(0.0, 0.28, 0.0)
	var ant_tip := ant_base + right * 0.24 - fwd * 0.12 + Vector3(0.0, 1.32, 0.0)
	_beam(ant_base, ant_tip, 0.016, "#1f2428", true)
	_glow_quad(pos + fwd * 0.14 + Vector3(0.0, 0.18, 0.0), Vector3.RIGHT * 0.16, Vector3.UP * 0.16, Vector3.BACK, Color(0.06, 0.28, 0.16), 0.22, true)


func _knocked_tripod_worklamp(pos: Vector3, yaw := 0.0, fseed := 0.68) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	# Fallen central yellow mast lying across the gravel
	var mast_a := pos - fwd * 0.55 + Vector3(0.0, 0.22, 0.0)
	var mast_b := pos + fwd * 0.62 + Vector3(0.0, 0.14, 0.0)
	_beam(mast_a, mast_b, 0.042, "#e0ac28", true)
	# Splayed tripod legs resting on the ground at rear
	_beam(mast_a, pos - fwd * 1.05 + right * 0.36 + Vector3(0.0, 0.02, 0.0), 0.032, "#2a2f34", true)
	_beam(mast_a, pos - fwd * 1.02 - right * 0.34 + Vector3(0.0, 0.02, 0.0), 0.032, "#2a2f34", true)
	_beam(mast_a, pos - fwd * 0.85 + Vector3(0.0, 0.42, 0.0), 0.032, "#2a2f34", true)
	# Twin halogen lamp heads at front end, one still stuttering on!
	var head_c := mast_b + fwd * 0.08
	_box(head_c, Vector3(0.46, 0.05, 0.05), "#262b30", Vector3(0.0, yaw, 0.0), true)
	_box(head_c - right * 0.18 + Vector3(0.0, 0.06, 0.0), Vector3(0.22, 0.18, 0.16), "#d6a428", Vector3(-6.0, yaw - 10.0, 14.0), true)
	_box(head_c + right * 0.18 + Vector3(0.0, 0.05, 0.0), Vector3(0.22, 0.18, 0.16), "#d6a428", Vector3(4.0, yaw + 12.0, -8.0), true)
	_box_st(_st_candle, head_c + right * 0.18 + fwd * 0.085 + Vector3(0.0, 0.05, 0.0), Vector3(0.17, 0.12, 0.025), Vector3(4.0, yaw + 12.0, -8.0))
	# Stuttery pale-warm halogen halo + directional spill pool along the ground
	_glow_quad(head_c + right * 0.18 + fwd * 0.12 + Vector3(0.0, 0.07, 0.0), Vector3.RIGHT * 0.38, Vector3.UP * 0.38, Vector3.BACK, Color(0.26, 0.21, 0.12), fseed, true)
	_glow_quad(head_c + fwd * 1.55 + Vector3(0.0, 0.035, 0.0), right * 1.25, fwd * 1.75, Vector3.UP, Color(0.24, 0.20, 0.11), fseed, false)


func _decon_drums(pos: Vector3, yaw := 0.0, include_tipped := true) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	# Upright yellow Civil Defense water drum with black center hazard band
	_cyl(pos + Vector3(0.0, 0.44, 0.0), 0.29, 0.88, "#d4a42c", Vector3.ZERO, 8, 1.0, true)
	_cyl(pos + Vector3(0.0, 0.44, 0.0), 0.296, 0.20, "#22262b", Vector3.ZERO, 8, 1.0, true)
	_cyl(pos + Vector3(0.0, 0.885, 0.0), 0.27, 0.03, "#4e565e", Vector3.ZERO, 8, 1.0, true)
	if include_tipped:
		var tp := pos + right * 0.78 + fwd * 0.22 + Vector3(0.0, 0.29, 0.0)
		var rot := Vector3(0.0, yaw + 28.0, 90.0)
		_cyl(tp, 0.29, 0.88, "#cca02a", rot, 8, 1.0, true)
		_cyl(tp, 0.296, 0.20, "#22262b", rot, 8, 1.0, true)


func _overturned_camp_chair(pos: Vector3, yaw := 0.0, fabric_hex := "#3e6a82") -> void:
	# Tipped backwards 1987 folding aluminum webbing camp chair resting cleanly on ground
	var tilt := Vector3(-78.0, yaw, 8.0)
	var b := Basis.from_euler(tilt * PI / 180.0)
	var base := pos + Vector3(0.0, 0.26, 0.0)
	# Tubular aluminum frame rails
	for sx: float in [-0.26, 0.26]:
		_box(base + b * Vector3(sx, -0.18, 0.16), Vector3(0.032, 0.44, 0.032), "#b8c2c8", tilt, true)
		_box(base + b * Vector3(sx, -0.18, -0.18), Vector3(0.032, 0.44, 0.032), "#b8c2c8", tilt, true)
		_box(base + b * Vector3(sx, 0.30, -0.22), Vector3(0.032, 0.54, 0.032), "#b8c2c8", tilt, true)
		_box(base + b * Vector3(sx, 0.18, -0.02), Vector3(0.045, 0.032, 0.44), "#ded8c8", tilt)
	# Seat & backrest canvas panels with vintage 1987 cream accent stripe
	_box(base + b * Vector3(0.0, 0.03, -0.01), Vector3(0.50, 0.03, 0.42), fabric_hex, tilt)
	_box(base + b * Vector3(0.0, 0.32, -0.22), Vector3(0.50, 0.44, 0.03), fabric_hex, tilt)
	_box(base + b * Vector3(0.0, 0.32, -0.205), Vector3(0.46, 0.10, 0.034), "#e8dab6", tilt)


func _backpack(pos: Vector3, yaw := 0.0, hex := "#4f6644", dropped_flat := false) -> void:
	if dropped_flat:
		var rot := Vector3(84.0, yaw, 10.0)
		var b := Basis.from_euler(rot * PI / 180.0)
		var c := pos + Vector3(0.0, 0.13, 0.0)
		_box(c, Vector3(0.40, 0.54, 0.22), hex, rot)
		_box(c + b * Vector3(0.0, 0.22, 0.02), Vector3(0.44, 0.12, 0.24), "#c86832", rot)
		_box(c + b * Vector3(0.0, -0.02, 0.12), Vector3(0.28, 0.24, 0.08), "#3e5036", rot)
	else:
		var rot := Vector3(-12.0, yaw, 0.0)
		var b := Basis.from_euler(rot * PI / 180.0)
		var c := pos + Vector3(0.0, 0.28, 0.0)
		_box(c, Vector3(0.40, 0.54, 0.22), hex, rot)
		_box(c + b * Vector3(0.0, 0.30, 0.0), Vector3(0.46, 0.13, 0.22), "#c86832", rot)
		_box(c + b * Vector3(0.0, -0.02, 0.12), Vector3(0.28, 0.24, 0.08), "#3e5036", rot)
		# Aluminum external pack frame bars on back
		for sx: float in [-0.18, 0.18]:
			_box(c + b * Vector3(sx, 0.02, -0.12), Vector3(0.025, 0.62, 0.025), "#aeb8be", rot, true)


func _suitcase(pos: Vector3, yaw := 0.0, hex := "#7e553c") -> void:
	var ax := _axes(yaw)
	var fwd := ax[1]
	var rot := Vector3(0.0, yaw, 0.0)
	_box(pos + Vector3(0.0, 0.10, 0.0), Vector3(0.60, 0.19, 0.42), hex, rot)
	_box(pos + Vector3(0.0, 0.10, 0.0), Vector3(0.61, 0.03, 0.43), "#4d3424", rot)
	_box(pos + fwd * 0.23 + Vector3(0.0, 0.10, 0.0), Vector3(0.18, 0.04, 0.05), "#3b281c", rot)
	for sx: float in [-0.18, 0.18]:
		_box(pos + ax[0] * sx + fwd * 0.215 + Vector3(0.0, 0.10, 0.0), Vector3(0.05, 0.05, 0.02), "#c2a86c", rot, true)


func _tipped_cooler(pos: Vector3, yaw := 0.0) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	var rot := Vector3(0.0, yaw, 82.0)
	_box(pos + Vector3(0.0, 0.19, 0.0), Vector3(0.56, 0.36, 0.36), "#c4443a", rot, true)
	# Cracked-open white lid resting slightly askew
	_box(pos + right * 0.22 + Vector3(0.0, 0.18, 0.0), Vector3(0.58, 0.07, 0.38), "#ebe3d2", Vector3(0.0, yaw + 10.0, 68.0))
	# Rolled silver/red thermos nearby
	var tp := pos + right * 0.56 + fwd * 0.28 + Vector3(0.0, 0.045, 0.0)
	_cyl(tp, 0.044, 0.28, "#b23a34", Vector3(90.0, yaw - 35.0, 0.0), 6, 1.0, true)
	_cyl(tp + fwd * 0.12, 0.048, 0.06, "#dfd8c8", Vector3(90.0, yaw - 35.0, 0.0), 6, 1.0, true)


func _tarp_crates(pos: Vector3, yaw := 0.0, tarp_hex := "#dc6428") -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	var rot := Vector3(0.0, yaw, 0.0)
	# Two wooden/olive supply crates underneath
	_box(pos + Vector3(0.0, 0.31, 0.0), Vector3(0.86, 0.62, 0.64), "#7e6146", rot)
	_box(pos + right * 0.68 + fwd * 0.10 + Vector3(0.0, 0.24, 0.0), Vector3(0.54, 0.48, 0.54), "#50604c", Vector3(0.0, yaw + 12.0, 0.0))
	# Draped emergency tarp sheet over top and sloping cleanly down two sides to the ground
	_box(pos + right * 0.26 + Vector3(0.0, 0.64, 0.0), Vector3(1.42, 0.045, 0.72), tarp_hex, Vector3(2.0, yaw + 3.0, -4.0))
	_box(pos + right * 0.26 + fwd * 0.44 + Vector3(0.0, 0.32, 0.0), Vector3(1.36, 0.64, 0.04), tarp_hex, Vector3(-16.0, yaw + 3.0, 0.0))
	_box(pos - right * 0.50 + Vector3(0.0, 0.31, 0.0), Vector3(0.04, 0.64, 0.68), tarp_hex, Vector3(0.0, yaw + 3.0, 14.0))
	# Folded tarp skirt resting on ground
	_box(pos + right * 0.24 + fwd * 0.64 + Vector3(0.0, 0.025, 0.0), Vector3(1.24, 0.04, 0.26), tarp_hex, Vector3(0.0, yaw + 6.0, 0.0))


func _cd_water_and_med_crate(pos: Vector3, yaw := 0.0) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	var rot := Vector3(0.0, yaw, 0.0)
	# Medical/supply wooden crate with crisp red cross on front & top
	_box(pos + Vector3(0.0, 0.20, 0.0), Vector3(0.58, 0.40, 0.42), "#d8cfb8", rot)
	_box(pos + Vector3(0.0, 0.405, 0.0), Vector3(0.22, 0.015, 0.06), "#bd342e", rot)
	_box(pos + Vector3(0.0, 0.405, 0.0), Vector3(0.06, 0.015, 0.22), "#bd342e", rot)
	_box(pos + fwd * 0.215 + Vector3(0.0, 0.20, 0.0), Vector3(0.20, 0.055, 0.015), "#bd342e", rot)
	_box(pos + fwd * 0.215 + Vector3(0.0, 0.20, 0.0), Vector3(0.055, 0.20, 0.015), "#bd342e", rot)
	# Two Civil Defense metal water jerrycans beside crate (olive & yellow)
	for i in 2:
		var cp := pos + right * (0.44 + float(i) * 0.24) + fwd * (float(i) * 0.06 - 0.03)
		var can_hex := "#52664a" if i == 0 else "#d4a42e"
		var cyaw := yaw + (6.0 if i == 0 else -12.0)
		_box(cp + Vector3(0.0, 0.22, 0.0), Vector3(0.18, 0.44, 0.30), can_hex, Vector3(0.0, cyaw, 0.0), true)
		_box(cp + Vector3(0.0, 0.46, 0.0), Vector3(0.05, 0.06, 0.16), "#2e3530", Vector3(0.0, cyaw, 0.0), true)


func _vigil_candles(pos: Vector3, yaw := 0.0, fseed := 0.24, count := 4) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	var specs := [
		[0.0, 0.0, 0.25, 0.044],
		[0.14, 0.08, 0.17, 0.038],
		[-0.13, 0.09, 0.20, 0.040],
		[0.03, -0.12, 0.14, 0.036],
	]
	var n := mini(count, specs.size())
	for i in n:
		var s: Array = specs[i]
		var p := pos + right * float(s[0]) + fwd * float(s[1])
		var h: float = s[2]
		var r: float = s[3]
		_cyl(p + Vector3(0.0, h * 0.5, 0.0), r, h, "#e6dcc4", Vector3.ZERO, 6, 0.85, false)
		_cyl_st(_st_candle, p + Vector3(0.0, h + 0.045, 0.0), r * 0.55, 0.085, Vector3.ZERO, 6, 0.25)
	_glow_quad(pos + Vector3(0.0, 0.27, 0.0), Vector3.RIGHT * 0.32, Vector3.UP * 0.32, Vector3.BACK, Color(0.30, 0.17, 0.05), fseed, true)
	_glow_quad(pos + Vector3(0.0, 0.025, 0.0), Vector3.RIGHT * 1.35, Vector3.FORWARD * 1.35, Vector3.UP, Color(0.24, 0.13, 0.035), fseed, false)


func _camp_lantern(pos: Vector3, yaw := 0.0, fseed := 0.32, hex := "#b83c32") -> void:
	_cyl(pos + Vector3(0.0, 0.06, 0.0), 0.095, 0.12, hex, Vector3.ZERO, 8, 0.85, true)
	_cyl_st(_st_candle, pos + Vector3(0.0, 0.19, 0.0), 0.068, 0.15, Vector3.ZERO, 6, 1.0)
	_cyl(pos + Vector3(0.0, 0.29, 0.0), 0.105, 0.05, hex, Vector3.ZERO, 8, 0.85, true)
	# Wire guard struts
	for k in 3:
		var a := deg_to_rad(yaw + float(k) * 120.0)
		_box(pos + Vector3(cos(a) * 0.075, 0.19, sin(a) * 0.075), Vector3(0.015, 0.16, 0.015), "#262c30", Vector3.ZERO, true)
	_glow_quad(pos + Vector3(0.0, 0.20, 0.0), Vector3.RIGHT * 0.36, Vector3.UP * 0.36, Vector3.BACK, Color(0.32, 0.20, 0.07), fseed, true)
	_glow_quad(pos + Vector3(0.0, 0.03, 0.0), Vector3.RIGHT * 1.65, Vector3.FORWARD * 1.65, Vector3.UP, Color(0.26, 0.15, 0.045), fseed, false)


func _dropped_flashlight(pos: Vector3, yaw := 0.0, fseed := 0.42) -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	_cyl(pos + Vector3(0.0, 0.036, 0.0), 0.028, 0.24, "#dca828", Vector3(90.0, yaw, 0.0), 6, 1.0, true)
	_cyl(pos + fwd * 0.12 + Vector3(0.0, 0.042, 0.0), 0.042, 0.055, "#23282d", Vector3(90.0, yaw, 0.0), 6, 0.85, true)
	_cyl_st(_st_candle, pos + fwd * 0.15 + Vector3(0.0, 0.042, 0.0), 0.034, 0.014, Vector3(90.0, yaw, 0.0), 6, 1.0)
	_glow_quad(pos + fwd * 0.17 + Vector3(0.0, 0.048, 0.0), Vector3.RIGHT * 0.20, Vector3.UP * 0.20, Vector3.BACK, Color(0.28, 0.24, 0.14), fseed, true)
	_glow_quad(pos + fwd * 1.15 + Vector3(0.0, 0.028, 0.0), right * 0.56, fwd * 1.12, Vector3.UP, Color(0.20, 0.17, 0.09), fseed, false)


func _window_protection(center: Vector3, yaw: float, width: float, height: float, mode := "boards") -> void:
	var ax := _axes(yaw)
	var right := ax[0]
	var fwd := ax[1]
	if mode == "xtape" or mode == "both":
		var diag := Vector2(width * 0.92, height * 0.88).length()
		var ang := rad_to_deg(atan2(height * 0.88, width * 0.92))
		_box(center + fwd * 0.018, Vector3(diag, 0.085, 0.014), "#d6ccb4", Vector3(0.0, yaw, ang))
		_box(center + fwd * 0.024, Vector3(diag, 0.085, 0.014), "#cec4ac", Vector3(0.0, yaw, -ang))
	if mode == "boards" or mode == "both":
		var planks := [
			[-height * 0.28, 3.5, "#87694a"],
			[-height * 0.02, -4.5, "#7b5e41"],
			[height * 0.22, 2.2, "#8c6d4e"],
		]
		var count := 2 if mode == "both" else 3
		for i in count:
			var pl: Array = planks[i]
			var py: float = pl[0]
			var tilt: float = pl[1]
			var hex: String = pl[2]
			var p := center + fwd * (0.04 + float(i) * 0.008) + Vector3(0.0, py, 0.0)
			_box(p, Vector3(width + 0.36, 0.24, 0.042), hex, Vector3(0.0, yaw, tilt))
			# Dark iron nail heads at both ends
			for sx: float in [-width * 0.46, width * 0.46]:
				_box(p + right * sx + fwd * 0.024, Vector3(0.035, 0.035, 0.018), "#22262a", Vector3(0.0, yaw, 0.0), true)


# ==============================================================================
# VIGNETTE PLACEMENTS (verified against probed terrain, porches & colliders)
# ==============================================================================

func _build_trailhead_checkpoint() -> void:
	# Abandoned Ranger checkpoint table facing north toward logging road (clear of porch & spawns)
	_checkpoint_table(Vector3(-10.8, 0.045, 36.4), 168.0)
	# Knocked-over tripod worklamp beside checkpoint table casting stuttery beam across gravel
	_knocked_tripod_worklamp(Vector3(-9.0, 0.045, 35.6), 124.0, 0.72)

	# Ranger sawhorse barricade with weathered "RANGER CHECKPOINT" stencil sign + cones
	_sawhorse_barricade(Vector3(-4.8, 0.045, 35.8), 170.0, "checkpoint")
	_traffic_cone(Vector3(-3.1, 0.045, 35.2), 12.0, false)
	_traffic_cone(Vector3(-6.4, 0.045, 35.1), 54.0, true)

	# Tipped yellow Civil Defense decon water drums near Ranger Decon / sandbag line
	_decon_drums(Vector3(-17.8, 0.045, 36.2), 145.0, true)

	# Burning red-orange road flares along the trailhead shoulder
	_road_flare(Vector3(-3.5, 0.046, 34.4), 155.0, 0.14)
	_road_flare(Vector3(-15.2, 0.046, 35.4), -130.0, 0.29)
	_road_flare(Vector3(3.6, 0.046, 36.2), 172.0, 0.41)

	# Cordon tape from Welcome Sign east post (7.0, 39.2) to temporary stake + Chapel directional sign
	_wooden_stake(Vector3(10.2, 0.045, 37.8), 1.06, 18.0)
	_cordon_tape(Vector3(7.0, 0.94, 39.2), Vector3(10.2, 0.92, 37.8), 0.22, true)
	_stencil_sign_post(Vector3(9.4, 0.045, 35.2), -145.0, "chapel", 1.72, 1.48, 0.74)

	# Dry Ranger Station porch (y = 0.24): scattered evac flyers & dropped glowing flashlight (west end, clear of spawns)
	_evac_flyer(Vector3(-17.4, 0.24, 40.6), 22.0)
	_evac_flyer(Vector3(-16.1, 0.24, 41.3), -40.0)
	_evac_flyer(Vector3(-18.6, 0.24, 41.4), 65.0)
	_dropped_flashlight(Vector3(-18.2, 0.24, 39.6), 195.0, 0.35)


func _build_south_culvert_and_west_roadblock() -> void:
	# Culvert road shoulders (top deck y=0.055, parapets at z=28.28 & 35.72, top y=0.81)
	_sawhorse_barricade(Vector3(-42.0, 0.046, 34.9), 152.0)
	_sawhorse_barricade(Vector3(-52.4, 0.046, 29.0), 26.0)
	_sandbag_berm(Vector3(-42.6, 0.046, 28.9), 8.0, 3, 2)
	_sandbag_berm(Vector3(-51.8, 0.046, 35.1), -10.0, 3, 2)

	# Weathered "FOREST CLOSED - ACID FALLOUT" sign facing east down the logging road
	_stencil_sign_post(Vector3(-51.8, 0.046, 28.5), 76.0, "closed", 1.76, 1.52, 0.76)

	# Quarantine cordon tape strung along BOTH culvert rails & tied into west utility pole (-54.0, 36.2)
	_wooden_stake(Vector3(-53.8, 0.046, 28.4), 1.08, -12.0)
	_wooden_stake(Vector3(-42.2, 0.046, 28.2), 1.06, 8.0)
	_cordon_tape(Vector3(-42.2, 0.96, 28.2), Vector3(-46.75, 0.90, 28.28), 0.16, false)
	_cordon_tape(Vector3(-46.75, 0.90, 28.28), Vector3(-51.2, 0.94, 28.28), 0.18, true)
	_cordon_tape(Vector3(-51.2, 0.94, 28.28), Vector3(-53.8, 0.96, 28.4), 0.16, false)

	_cordon_tape(Vector3(-42.0, 0.84, 34.9), Vector3(-46.75, 0.90, 35.72), 0.18, false)
	_cordon_tape(Vector3(-46.75, 0.90, 35.72), Vector3(-51.2, 0.92, 35.72), 0.16, false)
	_cordon_tape(Vector3(-51.2, 0.92, 35.72), Vector3(-54.0, 1.05, 36.2), 0.22, false)

	# Upright & knocked-over orange cones along culvert & roadblock approach
	_traffic_cone(Vector3(-43.2, 0.055, 34.4), 20.0, false)
	_traffic_cone(Vector3(-45.6, 0.055, 34.2), 118.0, true)
	_traffic_cone(Vector3(-50.4, 0.055, 29.6), -15.0, false)
	_traffic_cone(Vector3(-54.6, 0.046, 33.8), 64.0, true)

	# Dramatic fiery line of burning road flares across culvert toward West Roadblock
	_road_flare(Vector3(-43.6, 0.055, 29.3), 105.0, 0.11)
	_road_flare(Vector3(-49.6, 0.055, 34.5), 72.0, 0.23)
	_road_flare(Vector3(-55.4, 0.046, 30.2), 115.0, 0.37)
	_road_flare(Vector3(-58.2, 0.046, 33.3), 80.0, 0.45)

	# Tipped yellow Civil Defense decon drums & glowing abandoned lantern by west culvert shoulder
	_decon_drums(Vector3(-54.6, 0.046, 35.2), 42.0, true)
	_camp_lantern(Vector3(-51.6, 0.046, 34.3), 18.0, 0.19, "#3d6c52")


func _build_chapel_sanctuary() -> void:
	# Wayside Chapel at (24.0, 0.0, -47.0), rot 0. Porch deck y=0.24, lower step y=0.12.
	# 1. Storm-boarded & X-taped chapel windows!
	# Front rose window above porch roof (z = -36.96)
	_window_protection(Vector3(24.0, 5.15, -36.93), 0.0, 1.15, 1.15, "xtape")
	# West wall windows (x = 18.28, facing -X -> yaw = -90)
	_window_protection(Vector3(18.28, 3.65, -41.3), -90.0, 1.32, 2.55, "boards")
	_window_protection(Vector3(18.28, 3.65, -45.1), -90.0, 1.32, 2.55, "xtape")
	_window_protection(Vector3(18.28, 3.65, -48.9), -90.0, 1.32, 2.55, "both")
	# East wall windows (x = 29.72, facing +X -> yaw = 90)
	_window_protection(Vector3(29.72, 3.65, -41.3), 90.0, 1.32, 2.55, "both")
	_window_protection(Vector3(29.72, 3.65, -45.1), 90.0, 1.32, 2.55, "xtape")

	# 2. Stacked Civil Defense water cans & medical/supply crates on Chapel porch (clear of door & CrateStation at 24.0, -36.5)
	_cd_water_and_med_crate(Vector3(22.05, 0.24, -36.45), 16.0)
	# East porch supply cans & leaning backpack against front tower wall
	_box(Vector3(25.95, 0.44, -36.55), Vector3(0.56, 0.40, 0.42), "#58684e", Vector3(0.0, -14.0, 0.0))
	_box(Vector3(25.92, 0.78, -36.55), Vector3(0.42, 0.28, 0.34), "#d4a42c", Vector3(0.0, -6.0, 0.0), true)
	_backpack(Vector3(25.55, 0.24, -36.75), -24.0, "#66503c", false)

	# 3. Tarp-draped supply crates, sandbag collar & dropped suitcase just off west porch corner
	_tarp_crates(Vector3(19.9, 0.04, -35.8), 12.0, "#d86428")
	_sandbag_berm(Vector3(20.1, 0.04, -34.1), 16.0, 3, 2)
	_suitcase(Vector3(21.0, 0.04, -33.3), 38.0, "#7b5139")
	_camp_lantern(Vector3(19.95, 0.70, -35.8), 25.0, 0.28, "#b83c32")

	# 4. Clustered flickering vigil candles giving a quiet lived-in sanctuary mood
	_vigil_candles(Vector3(22.15, 0.12, -33.95), 14.0, 0.16, 4)
	_vigil_candles(Vector3(25.85, 0.12, -33.95), -22.0, 0.31, 4)
	_vigil_candles(Vector3(22.45, 0.24, -35.40), 8.0, 0.42, 3)
	_vigil_candles(Vector3(25.55, 0.24, -35.45), -18.0, 0.12, 3)
	_vigil_candles(Vector3(17.1, 0.04, -30.9), 20.0, 0.36, 3)

	# 5. Weathered "PROCEED TO CHAPEL SHELTER" sign on Chapel yard edge + scattered dry-porch flyers
	_stencil_sign_post(Vector3(19.6, 0.044, -29.2), -24.0, "chapel", 1.66, 1.44, 0.72)
	_evac_flyer(Vector3(22.75, 0.24, -35.0), 18.0)
	_evac_flyer(Vector3(25.15, 0.24, -35.15), -32.0)
	_evac_flyer(Vector3(23.5, 0.12, -34.05), 42.0)
	# Abandoned suitcase near parked van in Chapel lot
	_suitcase(Vector3(25.3, 0.044, -17.6), -35.0, "#5e6a56")
	_traffic_cone(Vector3(18.6, 0.044, -28.8), 85.0, true)


func _build_cemetery_gates() -> void:
	# South Gate (44.0, 0.0, 4.2): wide open center, cordoned drainage & warning flanks
	_sawhorse_barricade(Vector3(39.6, 0.042, 6.2), 18.0)
	_wooden_stake(Vector3(37.2, 0.042, 6.9), 1.06, -15.0)
	_cordon_tape(Vector3(37.2, 0.92, 6.9), Vector3(39.6, 0.84, 6.2), 0.16, false)
	_cordon_tape(Vector3(39.6, 0.84, 6.2), Vector3(40.3, 0.96, 4.2), 0.18, true)

	_stencil_sign_post(Vector3(48.3, 0.042, 5.8), -20.0, "closed", 1.70, 1.44, 0.72)
	_sandbag_berm(Vector3(47.8, 0.042, 6.5), -14.0, 3, 2)
	_decon_drums(Vector3(49.2, 0.042, 5.1), -38.0, false)
	_traffic_cone(Vector3(41.0, 0.042, 5.5), 10.0, false)
	_traffic_cone(Vector3(46.8, 0.042, 6.6), 130.0, true)

	# Road flares & vigil candles flanking the South Gate pillars
	_road_flare(Vector3(41.4, 0.042, 6.9), 22.0, 0.17)
	_road_flare(Vector3(46.8, 0.042, 5.3), -26.0, 0.34)
	_vigil_candles(Vector3(40.9, 0.024, 2.6), 25.0, 0.21, 3)
	_vigil_candles(Vector3(47.1, 0.042, 4.9), -18.0, 0.39, 3)

	# West Gate (31.8, 0.0, -21.8): subtle flank barricade & flare leaving full 6.5m opening clear
	_sawhorse_barricade(Vector3(30.4, 0.04, -18.2), -78.0)
	_cordon_tape(Vector3(30.4, 0.84, -18.2), Vector3(31.8, 0.95, -18.2), 0.12, false)
	_road_flare(Vector3(30.6, 0.04, -19.4), -84.0, 0.27)
	_vigil_candles(Vector3(31.1, 0.04, -24.7), -90.0, 0.15, 3)


func _build_campground_leanto1_cabin1() -> void:
	# 1. Lean-To #1 at (-28.0, 0.0, -46.0), rot 40 deg, floor y=0.24
	var lt1 := Vector3(-28.0, 0.0, -46.0)
	var lt1_yaw := 40.0
	# Rolled olive emergency mat inside dry floor
	var mat_p := _local_pt(lt1, lt1_yaw, Vector3(-0.95, 0.24, -0.45))
	_box(mat_p + Vector3(0.0, 0.025, 0.0), Vector3(0.84, 0.04, 1.65), "#4c6248", Vector3(0.0, lt1_yaw + 6.0, 0.0))
	_cyl(_local_pt(lt1, lt1_yaw, Vector3(-0.95, 0.33, -1.18)), 0.10, 0.80, "#5c7054", Vector3(0.0, lt1_yaw + 6.0, 90.0), 6, 1.0, false)
	# Dropped backpack, supply crate + glowing lantern, and scattered flyers inside Lean-To #1
	_backpack(_local_pt(lt1, lt1_yaw, Vector3(0.85, 0.24, -0.92)), lt1_yaw - 14.0, "#586b48", false)
	var cr1 := _local_pt(lt1, lt1_yaw, Vector3(-1.68, 0.24, 0.72))
	_box(cr1 + Vector3(0.0, 0.21, 0.0), Vector3(0.56, 0.42, 0.48), "#7a5e44", Vector3(0.0, lt1_yaw + 10.0, 0.0))
	_camp_lantern(cr1 + Vector3(0.0, 0.42, 0.0), lt1_yaw, 0.22, "#c24436")
	_evac_flyer(_local_pt(lt1, lt1_yaw, Vector3(-0.05, 0.24, 0.25)), lt1_yaw + 22.0)
	_evac_flyer(_local_pt(lt1, lt1_yaw, Vector3(0.60, 0.24, 0.72)), lt1_yaw - 34.0)

	# Hastily abandoned camp gear outside Lean-To #1 on meadow (y = 0.022)
	_overturned_camp_chair(_local_pt(lt1, lt1_yaw, Vector3(1.45, 0.022, 2.35)), lt1_yaw + 26.0, "#3e6a84")
	_tipped_cooler(_local_pt(lt1, lt1_yaw, Vector3(-0.95, 0.022, 2.55)), lt1_yaw - 18.0)
	_suitcase(_local_pt(lt1, lt1_yaw, Vector3(0.35, 0.022, 3.35)), lt1_yaw + 44.0, "#82583d")
	_tarp_crates(_local_pt(lt1, lt1_yaw, Vector3(-3.35, 0.022, 0.75)), lt1_yaw + 14.0, "#d86428")
	_road_flare(_local_pt(lt1, lt1_yaw, Vector3(-2.6, 0.025, 3.65)), lt1_yaw + 15.0, 0.40)

	# 2. Campground Pavilion dry floor flyers + campfire overturned chair + Chapel route sign
	_evac_flyer(Vector3(-14.2, 0.06, -36.6), 14.0)
	_evac_flyer(Vector3(-9.5, 0.06, -39.2), -28.0)
	_overturned_camp_chair(Vector3(-6.2, 0.022, -28.6), -42.0, "#b86434")
	_backpack(Vector3(-2.1, 0.022, -27.2), 120.0, "#4e6046", true)
	_stencil_sign_post(Vector3(-4.8, 0.04, -35.8), -65.0, "chapel", 1.66, 1.42, 0.71)

	# 3. Pine Cabin #1 at (2.0, 0.0, -51.0), rot 8 deg, porch y = 0.20
	var cb1 := Vector3(2.0, 0.0, -51.0)
	var cb1_yaw := 8.0
	_window_protection(_local_pt(cb1, cb1_yaw, Vector3(1.5, 1.95, 2.18)), cb1_yaw, 1.42, 1.02, "xtape")
	_cd_water_and_med_crate(_local_pt(cb1, cb1_yaw, Vector3(2.45, 0.20, 2.65)), cb1_yaw - 12.0)
	_suitcase(_local_pt(cb1, cb1_yaw, Vector3(-2.45, 0.20, 2.75)), cb1_yaw + 18.0, "#6d4c3b")
	_camp_lantern(_local_pt(cb1, cb1_yaw, Vector3(-2.65, 0.20, 3.85)), cb1_yaw, 0.14, "#b83c32")
	_overturned_camp_chair(_local_pt(cb1, cb1_yaw, Vector3(1.75, 0.022, 5.25)), cb1_yaw - 35.0, "#4a6c58")


func _build_creek_crossing_and_north_culvert() -> void:
	# Mill Creek Footbridge (-46.75, 0.04, -2.0), deck y=0.080, rails z=-3.72 and -0.28
	# Flooded creek edge burning road flares
	_road_flare(Vector3(-41.5, 0.04, -4.5), 112.0, 0.16)
	_road_flare(Vector3(-52.2, 0.04, 0.8), -65.0, 0.33)
	_road_flare(Vector3(-42.4, 0.02, -7.8), 140.0, 0.46)

	# Quarantine cordon tape along north bridge railing & continuing to east bank stake (torn tail!)
	_wooden_stake(Vector3(-40.3, 0.04, -6.2), 1.06, 22.0)
	_cordon_tape(Vector3(-40.3, 0.94, -6.2), Vector3(-41.95, 1.02, -3.72), 0.18, true)
	_cordon_tape(Vector3(-41.95, 1.02, -3.72), Vector3(-46.75, 0.96, -3.72), 0.16, false)
	_cordon_tape(Vector3(-46.75, 0.96, -3.72), Vector3(-51.55, 1.02, -3.72), 0.18, false)

	# Ranger checkpoint sign + sandbags + tipped drum + cone on east crossing shoulder
	_stencil_sign_post(Vector3(-41.2, 0.04, -5.2), 62.0, "checkpoint", 1.68, 1.42, 0.71)
	_sandbag_berm(Vector3(-40.1, 0.04, -5.8), -28.0, 3, 2)
	_decon_drums(Vector3(-40.8, 0.04, 0.65), 132.0, false)
	_traffic_cone(Vector3(-41.6, 0.04, 0.25), 55.0, true)

	# Abandoned hiker pack & dropped glowing flashlight right on the footbridge planks (y = 0.080)
	_backpack(Vector3(-44.6, 0.08, -0.78), 162.0, "#466074", true)
	_dropped_flashlight(Vector3(-45.4, 0.08, -0.92), -105.0, 0.26)
	_evac_flyer(Vector3(-43.6, 0.08, -1.25), 48.0)

	# North Culvert (-46.75, -34.0) cohesive cordon & flares
	_cordon_tape(Vector3(-42.4, 0.92, -30.28), Vector3(-51.1, 0.92, -30.28), 0.20, false)
	_road_flare(Vector3(-43.4, 0.055, -31.1), 100.0, 0.21)
	_road_flare(Vector3(-50.2, 0.055, -36.8), -80.0, 0.38)
	_sawhorse_barricade(Vector3(-52.4, 0.045, -31.2), 18.0)


func _build_cabin2_and_leanto2() -> void:
	# 1. Creek Cabin #2 at (-28.0, 0.0, 21.0), rot 172 deg, porch y = 0.20 (faces north toward Lean-To #2)
	var cb2 := Vector3(-28.0, 0.0, 21.0)
	var cb2_yaw := 172.0
	_window_protection(_local_pt(cb2, cb2_yaw, Vector3(1.5, 1.95, 2.18)), cb2_yaw, 1.42, 1.02, "both")
	_cd_water_and_med_crate(_local_pt(cb2, cb2_yaw, Vector3(-2.05, 0.20, 2.75)), cb2_yaw + 14.0)
	_vigil_candles(_local_pt(cb2, cb2_yaw, Vector3(-2.90, 0.20, 3.65)), cb2_yaw, 0.18, 3)
	_camp_lantern(_local_pt(cb2, cb2_yaw, Vector3(0.45, 0.20, 3.85)), cb2_yaw, 0.31, "#b83c32")
	_evac_flyer(_local_pt(cb2, cb2_yaw, Vector3(-0.45, 0.20, 3.05)), cb2_yaw + 15.0)
	_evac_flyer(_local_pt(cb2, cb2_yaw, Vector3(1.15, 0.20, 3.35)), cb2_yaw - 28.0)

	# Abandoned camp gear in the yard between Cabin #2 and Lean-To #2
	_overturned_camp_chair(_local_pt(cb2, cb2_yaw, Vector3(-1.65, 0.022, 5.25)), cb2_yaw + 38.0, "#3e6a84")
	_tipped_cooler(_local_pt(cb2, cb2_yaw, Vector3(0.85, 0.022, 5.15)), cb2_yaw - 22.0)
	_suitcase(_local_pt(cb2, cb2_yaw, Vector3(-0.20, 0.022, 5.95)), cb2_yaw + 16.0, "#7a523a")

	# 2. Lean-To #2 at (-30.0, 0.0, 12.0), rot 95 deg, floor y = 0.24 (faces east)
	var lt2 := Vector3(-30.0, 0.0, 12.0)
	var lt2_yaw := 95.0
	_tarp_crates(_local_pt(lt2, lt2_yaw, Vector3(-1.45, 0.24, -0.42)), lt2_yaw + 6.0, "#506444")
	_backpack(_local_pt(lt2, lt2_yaw, Vector3(0.72, 0.24, -0.94)), lt2_yaw - 10.0, "#8c4a36", false)
	_camp_lantern(_local_pt(lt2, lt2_yaw, Vector3(1.55, 0.24, 0.65)), lt2_yaw, 0.25, "#c44438")
	_evac_flyer(_local_pt(lt2, lt2_yaw, Vector3(-0.15, 0.24, 0.42)), lt2_yaw - 18.0)
	# Outside Lean-To #2 front
	_overturned_camp_chair(_local_pt(lt2, lt2_yaw, Vector3(1.15, 0.022, 2.45)), lt2_yaw - 28.0, "#c26c34")
	_dropped_flashlight(_local_pt(lt2, lt2_yaw, Vector3(-0.85, 0.022, 2.25)), lt2_yaw + 16.0, 0.44)


func _build_east_roadblock_and_tower() -> void:
	# East Roadblock (63.0, 0.0, 15.0): complementary ranger cordon, cones, flares & abandoned radio crate
	_sawhorse_barricade(Vector3(57.8, 0.046, 12.2), -74.0)
	_sandbag_berm(Vector3(58.4, 0.046, 11.3), -68.0, 3, 2)
	_cordon_tape(Vector3(57.8, 0.84, 12.2), Vector3(62.8, 1.04, 11.2), 0.18, true)
	_cordon_tape(Vector3(58.5, 0.84, 17.8), Vector3(58.0, 1.06, 19.5), 0.14, false)

	_stencil_sign_post(Vector3(55.6, 0.046, 12.0), -74.0, "closed", 1.72, 1.48, 0.74)
	_traffic_cone(Vector3(55.3, 0.046, 13.7), 12.0, false)
	_traffic_cone(Vector3(56.6, 0.046, 17.3), -22.0, false)
	_traffic_cone(Vector3(54.1, 0.046, 15.8), 110.0, true)

	# Field radio resting on supply crate beside floodlight + tipped yellow decon drum
	_box(Vector3(59.2, 0.31, 19.1), Vector3(0.76, 0.62, 0.58), "#5a684e", Vector3(0.0, -35.0, 0.0))
	_field_radio(Vector3(59.2, 0.62, 19.1), -108.0)
	_decon_drums(Vector3(56.8, 0.046, 18.8), -110.0, true)

	# Burning red-orange road flares along east approach
	_road_flare(Vector3(54.8, 0.046, 13.0), -82.0, 0.13)
	_road_flare(Vector3(56.5, 0.046, 16.5), -102.0, 0.28)
	_road_flare(Vector3(60.1, 0.046, 14.3), -68.0, 0.43)

	# Fire Tower junction trail sign & footing gear
	_sign_board_only(Vector3(-4.8, 1.38, 2.08), -125.0, "chapel", 1.24, 0.62)
	_backpack(Vector3(-14.6, 0.04, -1.8), 64.0, "#4c6244", false)
	_camp_lantern(Vector3(-14.1, 0.04, -1.4), 12.0, 0.33, "#3c6852")
	_tarp_crates(Vector3(-14.8, 0.04, -6.2), 34.0, "#d86428")
