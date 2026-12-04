class_name HarborStory
extends Node3D
## Visual-only 1987 Halloween environmental storytelling for Harbor Point:
## "Aborted Evacuation, Locked Tide Gate & Cordoned Docks".
##
## - Adds ZERO collision shapes, ZERO navmesh edits, ZERO dynamic lights.
## - Batches all static geometry into <= 11 shared-material ArrayMeshes
##   (2 vertex-colored opaque meshes, 4 nearest-filtered weathered stencil/chart
##   textures, 4 lightweight emissive accent meshes, and 1 additive light-pool
##   mesh reusing res://props/shelter_glow.gdshader).
## - No-ops completely on headless dedicated servers.

const TEX_QUARANTINE := preload("res://assets/textures/story_harbor_quarantine.png")
const TEX_VESSELS := preload("res://assets/textures/story_harbor_vessels.png")
const TEX_BIOHAZARD := preload("res://assets/textures/story_harbor_biohazard.png")
const TEX_CHART := preload("res://assets/textures/story_harbor_chart.png")
const GLOW_SHADER := preload("res://props/shelter_glow.gdshader")

var _web := false
var _t := 0.0
var _storm := 0.0

var _st_matte: SurfaceTool
var _st_metal: SurfaceTool
var _st_quarantine: SurfaceTool
var _st_vessels: SurfaceTool
var _st_biohazard: SurfaceTool
var _st_chart: SurfaceTool
var _st_strobe: SurfaceTool
var _st_flare: SurfaceTool
var _st_worklamp: SurfaceTool
var _st_crt: SurfaceTool
var _st_glow: SurfaceTool

var _strobe_mat: StandardMaterial3D
var _flare_mat: StandardMaterial3D
var _worklamp_mat: StandardMaterial3D
var _crt_mat: StandardMaterial3D
var _glow_mat: ShaderMaterial

var _box_arrays: Array
var _cyl_arrays := {}  # "sides|top_ratio" -> Array


static func install(level: Node3D) -> void:
	if level == null or DisplayServer.get_name() == "headless":
		return
	var tree := level.get_tree()
	if tree:
		var net := tree.root.get_node_or_null("Net")
		if net and net.get("dedicated"):
			return
	if level.has_node("HarborStory"):
		return
	var node := HarborStory.new()
	node.name = "HarborStory"
	level.add_child(node)
	node._build()


func _build() -> void:
	_web = OS.has_feature("web") or WebMaterials.enabled()
	var b := BoxMesh.new()
	b.size = Vector3.ONE
	_box_arrays = b.get_mesh_arrays()

	_st_matte = _new_st()
	_st_metal = _new_st()
	_st_quarantine = _new_st()
	_st_vessels = _new_st()
	_st_biohazard = _new_st()
	_st_chart = _new_st()
	_st_strobe = _new_st()
	_st_flare = _new_st()
	_st_worklamp = _new_st()
	_st_crt = _new_st()
	_st_glow = _new_st()

	_build_harbor_patrol_vignette()
	_build_cannery_row_vignettes()
	_build_container_alley_vignettes()
	_build_signal_walk_vignettes()
	_build_bridge_and_fish_exchange_vignettes()
	_build_west_and_rescue_pier_vignettes()
	_build_tide_lock_and_bait_vignettes()
	_build_outer_wharf_and_harbor_master_vignettes()

	_commit_all()


func _process(delta: float) -> void:
	_t = fmod(_t + delta, 1000.0)
	if _strobe_mat:
		# Sharp 1.25 Hz marine hazard beacon flash.
		var pulse := 1.0 if fmod(_t * 1.25, 1.0) < 0.36 else 0.14
		_strobe_mat.emission_energy_multiplier = 2.9 * pulse
	if _flare_mat:
		# Sputtering crimson emergency road flare flicker.
		var sp := 0.82 + 0.14 * sin(_t * 15.3) + 0.09 * sin(_t * 31.7 + 0.8) + 0.05 * sin(_t * 47.1)
		_flare_mat.emission_energy_multiplier = 2.85 * clampf(sp, 0.58, 1.22)
	if _crt_mat:
		# Subtle 1987 CRT phosphor refresh hum.
		var hum := 0.91 + 0.07 * sin(_t * 11.9) + 0.04 * sin(_t * 35.1)
		_crt_mat.emission_energy_multiplier = 1.75 * hum
	if _glow_mat:
		var wm := get_tree().root.get_node_or_null("WeatherManager")
		var target := clampf(float(wm.get("storm_intensity")), 0.0, 1.0) if wm else 0.7
		_storm = move_toward(_storm, target, delta * 0.5)
		_glow_mat.set_shader_parameter("storm", _storm)
		_glow_mat.set_shader_parameter("clock", _t)


# ==============================================================================
# BATCHING & LOW-LEVEL GEOMETRY HELPERS
# ==============================================================================

func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _cyl_mesh_arrays(sides: int, top_ratio: float) -> Array:
	var key := "%d|%.2f" % [sides, top_ratio]
	if not _cyl_arrays.has(key):
		var c := CylinderMesh.new()
		c.radial_segments = sides
		c.rings = 0
		c.height = 1.0
		c.bottom_radius = 0.5
		c.top_radius = 0.5 * top_ratio
		_cyl_arrays[key] = c.get_mesh_arrays()
	return _cyl_arrays[key]


func _emit_arrays(st: SurfaceTool, arrays: Array, xf: Transform3D, color: Color) -> void:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var nb := xf.basis.inverse().transposed()
	for i: int in idx:
		st.set_normal((nb * norms[i]).normalized())
		st.set_color(color)
		st.set_uv(uvs[i])
		st.add_vertex(xf * verts[i])


func _box(st: SurfaceTool, pos: Vector3, size: Vector3, color: Color, rot_deg := Vector3.ZERO) -> void:
	var basis := Basis.from_euler(rot_deg * PI / 180.0).scaled_local(size)
	_emit_arrays(st, _box_arrays, Transform3D(basis, pos), color)


func _box_xf(st: SurfaceTool, xf: Transform3D, size: Vector3, color: Color) -> void:
	_emit_arrays(st, _box_arrays, Transform3D(xf.basis.scaled_local(size), xf.origin), color)


func _cyl(st: SurfaceTool, pos: Vector3, radius: float, height: float, color: Color,
		top_ratio := 1.0, rot_deg := Vector3.ZERO, sides := 8) -> void:
	var s := maxi(5, sides - 2) if _web and sides > 6 else sides
	var basis := Basis.from_euler(rot_deg * PI / 180.0).scaled_local(Vector3(radius * 2.0, height, radius * 2.0))
	_emit_arrays(st, _cyl_mesh_arrays(s, top_ratio), Transform3D(basis, pos), color)


func _cyl_xf(st: SurfaceTool, xf: Transform3D, radius: float, height: float, color: Color,
		top_ratio := 1.0, sides := 8) -> void:
	var s := maxi(5, sides - 2) if _web and sides > 6 else sides
	var basis := xf.basis.scaled_local(Vector3(radius * 2.0, height, radius * 2.0))
	_emit_arrays(st, _cyl_mesh_arrays(s, top_ratio), Transform3D(basis, xf.origin), color)


func _beam(st: SurfaceTool, a: Vector3, b: Vector3, thickness: float, color: Color) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.002:
		return
	var dir := d / length
	var q := Quaternion(Vector3.UP, dir)
	if dir.y < -0.999:
		q = Quaternion(Vector3.RIGHT, PI)
	var basis := Basis(q).scaled_local(Vector3(thickness, length, thickness))
	_emit_arrays(st, _box_arrays, Transform3D(basis, (a + b) * 0.5), color)


func _quad(st: SurfaceTool, center: Vector3, right: Vector3, up: Vector3, normal: Vector3,
		color := Color.WHITE, uv2 := false) -> void:
	var corners := [center - right + up, center + right + up, center + right - up, center - right - up]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var offs := [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(normal)
		st.set_color(color)
		st.set_uv(uvs[i])
		if uv2:
			st.set_uv2(offs[i] * right.length())
		else:
			st.set_uv2(Vector2.ZERO)
		st.add_vertex(center if uv2 else corners[i])


func _sign_st(kind: String) -> SurfaceTool:
	match kind:
		"quarantine":
			return _st_quarantine
		"vessels":
			return _st_vessels
		"biohazard":
			return _st_biohazard
		"chart":
			return _st_chart
	return _st_quarantine


func _make_vertex_mat(roughness: float, metallic: float, wet := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.WHITE
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = roughness
	m.metallic = metallic
	if wet:
		m.set_meta("storm_wet_surface", true)
	return m


func _make_sign_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = tex
	m.albedo_color = Color(0.76, 0.78, 0.74)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	return m


func _make_emissive_mat(hex: String, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var c := Color(hex)
	m.albedo_color = c
	m.roughness = 0.32
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


func _commit_one(st: SurfaceTool, mat: Material, node_name: String, extra_margin := 0.0) -> void:
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if extra_margin > 0.0:
		mi.extra_cull_margin = extra_margin
	add_child(mi)


func _commit_all() -> void:
	_strobe_mat = _make_emissive_mat("#ff9c24", 2.8)
	_flare_mat = _make_emissive_mat("#ff3c2c", 2.8)
	_worklamp_mat = _make_emissive_mat("#ffdc96", 2.35)
	_crt_mat = _make_emissive_mat("#5ce8e6", 1.75)

	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = GLOW_SHADER
	_glow_mat.set_shader_parameter("energy", 2.1)
	_glow_mat.set_shader_parameter("storm", 0.7)

	_commit_one(_st_matte, _make_vertex_mat(0.88, 0.0, false), "StoryMatte")
	_commit_one(_st_metal, _make_vertex_mat(0.42, 0.35, true), "StoryMetal")
	_commit_one(_st_quarantine, _make_sign_mat(TEX_QUARANTINE), "SignQuarantine")
	_commit_one(_st_vessels, _make_sign_mat(TEX_VESSELS), "SignVessels")
	_commit_one(_st_biohazard, _make_sign_mat(TEX_BIOHAZARD), "SignBiohazard")
	_commit_one(_st_chart, _make_sign_mat(TEX_CHART), "SignChart")
	_commit_one(_st_strobe, _strobe_mat, "StrobeAmber")
	_commit_one(_st_flare, _flare_mat, "FlareRed")
	_commit_one(_st_worklamp, _worklamp_mat, "WorklampWarm")
	_commit_one(_st_crt, _crt_mat, "CrtCyan")
	_commit_one(_st_glow, _glow_mat, "LightPools", 2.0)


# ==============================================================================
# STORYTELLING PROP PRIMITIVES
# ==============================================================================

func _quarantine_tape(a: Vector3, b: Vector3, sag := 0.22, snapped := false) -> void:
	var yellow := Color("#f2c62c")
	var dark := Color("#1c2024")
	if snapped:
		# Two torn ribbons drooping toward the deck from each anchor, leaving center open.
		var span := b - a
		var dir := span.normalized()
		var len_each := clampf(span.length() * 0.27, 0.65, 1.45)
		for side in 2:
			var start := a if side == 0 else b
			var step_dir := dir if side == 0 else -dir
			var segs := 4 if _web else 6
			var prev := start
			for i in range(1, segs + 1):
				var t := float(i) / float(segs)
				var p := start + step_dir * (len_each * t)
				p.y = maxf(0.05, start.y - (start.y - 0.10) * pow(t, 1.45))
				var d := p - prev
				var mid := (prev + p) * 0.5
				var yaw := rad_to_deg(atan2(d.x, d.z)) + 90.0
				var pitch := -rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length()))
				_box(_st_matte, mid, Vector3(d.length() + 0.02, 0.09, 0.015),
					yellow if (i + side) % 2 == 0 else dark, Vector3(0.0, yaw, pitch))
				prev = p
		return
	var segs := 6 if _web else 10
	var prev := a
	for i in range(1, segs + 1):
		var t := float(i) / float(segs)
		var p := a.lerp(b, t)
		p.y -= 4.0 * sag * t * (1.0 - t)
		var d := p - prev
		var mid := (prev + p) * 0.5
		var yaw := rad_to_deg(atan2(d.x, d.z)) + 90.0
		_box(_st_matte, mid, Vector3(d.length() + 0.025, 0.09, 0.015),
			yellow if i % 2 == 0 else dark, Vector3(0.0, yaw, 0.0))
		prev = p


func _sawhorse_barricade(pos: Vector3, yaw := 0.0, knocked := false, with_life_ring := false, sign_kind := "") -> void:
	var wood := Color("#7d6247")
	var yellow := Color("#edb932")
	var dark := Color("#23282e")
	var iron := Color("#364047")

	var base_xf := Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(yaw), 0.0)), pos)
	if knocked:
		# Tipped forward flat on the dock so legs & hazard rail rest cleanly on y >= 0.
		base_xf = Transform3D(
			Basis.from_euler(Vector3(deg_to_rad(80.0), deg_to_rad(yaw), deg_to_rad(5.0))),
			pos + Vector3(0.0, 0.22, 0.0)
		)

	# A-frame legs.
	for sx: float in [-0.74, 0.74]:
		var leg_a := base_xf * Transform3D(Basis.from_euler(Vector3(deg_to_rad(-16.0), 0.0, 0.0)), Vector3(sx, 0.47, 0.17))
		var leg_b := base_xf * Transform3D(Basis.from_euler(Vector3(deg_to_rad(16.0), 0.0, 0.0)), Vector3(sx, 0.47, -0.17))
		_box_xf(_st_matte, leg_a, Vector3(0.09, 0.98, 0.09), wood)
		_box_xf(_st_matte, leg_b, Vector3(0.09, 0.98, 0.09), wood)
		# Lower tie-brace.
		_box_xf(_st_matte, base_xf * Transform3D(Basis.IDENTITY, Vector3(sx, 0.28, 0.0)), Vector3(0.06, 0.07, 0.42), wood)

	# Upper hazard plank with diagonal dark stripes + lower stabilizer rail.
	_box_xf(_st_matte, base_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.78, 0.0)), Vector3(1.88, 0.26, 0.09), yellow)
	_box_xf(_st_matte, base_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.42, 0.0)), Vector3(1.62, 0.11, 0.06), wood)
	for i in 4:
		var sx := -0.57 + float(i) * 0.38
		var stripe_xf := base_xf * Transform3D(Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(22.0))), Vector3(sx, 0.78, 0.0))
		_box_xf(_st_matte, stripe_xf, Vector3(0.16, 0.27, 0.105), dark)

	# Top amber strobe lamp housing (only lit when upright or partially propped).
	_box_xf(_st_metal, base_xf * Transform3D(Basis.IDENTITY, Vector3(0.68, 0.97, 0.0)), Vector3(0.14, 0.14, 0.12), iron)
	_box_xf(_st_strobe, base_xf * Transform3D(Basis.IDENTITY, Vector3(0.68, 1.10, 0.0)), Vector3(0.15, 0.15, 0.11), Color.WHITE)

	if with_life_ring:
		var ring_offset := Vector3(-0.88, 0.72, 0.08) if not sign_kind.is_empty() else Vector3(-0.62, 0.72, 0.24)
		var ring_xf := base_xf * Transform3D(
			Basis.from_euler(Vector3(deg_to_rad(14.0), deg_to_rad(36.0 if not sign_kind.is_empty() else 22.0), deg_to_rad(10.0))),
			ring_offset
		)
		_life_ring_xf(ring_xf)

	if not sign_kind.is_empty():
		# Weathered 1987 stencil board bolted to the front of the barricade.
		var s_w := 1.24
		var s_h := 0.62
		var board_xf := base_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.56, 0.10))
		_box_xf(_st_matte, board_xf, Vector3(s_w + 0.06, s_h + 0.06, 0.04), Color("#2a3236"))
		var n := (board_xf.basis * Vector3.BACK).normalized()
		var r := (board_xf.basis * Vector3.RIGHT).normalized() * (s_w * 0.5)
		var u := (board_xf.basis * Vector3.UP).normalized() * (s_h * 0.5)
		_quad(_sign_st(sign_kind), board_xf.origin + n * 0.025, r, u, n)


func _life_ring_xf(xf: Transform3D) -> void:
	var orange := Color("#eb5a2e")
	var white := Color("#efe6d2")
	var rope := Color("#cbb082")
	var r_xf := xf * Transform3D(Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), Vector3.ZERO)
	_cyl_xf(_st_matte, r_xf, 0.34, 0.11, orange, 1.0, 8)
	_cyl_xf(_st_matte, r_xf, 0.17, 0.13, Color("#1f282e"), 1.0, 7)
	for a_deg: float in [0.0, 90.0, 180.0, 270.0]:
		var a := deg_to_rad(a_deg)
		var band_xf := xf * Transform3D(Basis.from_euler(Vector3(0.0, 0.0, a)), Vector3(cos(a) * 0.26, sin(a) * 0.26, 0.0))
		_box_xf(_st_matte, band_xf, Vector3(0.16, 0.09, 0.125), white)
	_box_xf(_st_matte, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.34, 0.0)), Vector3(0.14, 0.05, 0.05), rope)


func _sandbag_cluster(pos: Vector3, yaw := 0.0, length_bags := 3, rows := 2) -> void:
	var bag_a := Color("#a28f70")
	var bag_b := Color("#877558")
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	for r in rows:
		var count := length_bags - (r % 2)
		for i in count:
			var offset := (float(i) - float(count - 1) * 0.5) * 0.58
			var p := pos + right * offset + Vector3(0.0, 0.11 + float(r) * 0.20, 0.0)
			var jitter := float((i * 11 + r * 5) % 9 - 4)
			_box(_st_matte, p, Vector3(0.56, 0.22, 0.34), bag_a if (i + r) % 2 == 0 else bag_b,
				Vector3(0.0, yaw + jitter, 0.0))


func _hazard_cone(pos: Vector3, yaw := 0.0, tipped := false, beacon := "") -> void:
	var orange := Color("#ee6426")
	var white := Color("#ece6d4")
	var rubber := Color("#23272c")
	var xf := Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(yaw), 0.0)), pos)
	if tipped:
		xf = Transform3D(Basis.from_euler(Vector3(deg_to_rad(78.0), deg_to_rad(yaw), 0.0)), pos + Vector3(0.0, 0.14, 0.0))
	_box_xf(_st_matte, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.03, 0.0)), Vector3(0.38, 0.06, 0.38), rubber)
	_cyl_xf(_st_matte, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.34, 0.0)), 0.17, 0.58, orange, 0.24, 7)
	_cyl_xf(_st_matte, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.42, 0.0)), 0.115, 0.14, white, 0.78, 7)
	if beacon == "amber":
		_cyl_xf(_st_strobe, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.68, 0.0)), 0.06, 0.12, Color.WHITE, 0.9, 6)
	elif beacon == "red":
		_cyl_xf(_st_flare, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.68, 0.0)), 0.06, 0.12, Color.WHITE, 0.9, 6)


func _road_flare(pos: Vector3, yaw := 0.0, seed_f := 0.22) -> void:
	var body := Color("#a82c26")
	var wire := Color("#3a4248")
	var rad := deg_to_rad(yaw)
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	# Flare tube lying low on wet asphalt on a tiny wire bipod stand.
	_cyl(_st_matte, pos + Vector3(0.0, 0.042, 0.0), 0.030, 0.38, body, 1.0, Vector3(84.0, yaw, 0.0), 6)
	_box(_st_metal, pos + Vector3(0.0, 0.025, 0.0) - fwd * 0.08, Vector3(0.11, 0.05, 0.02), wire, Vector3(0.0, yaw, 0.0))
	var tip := pos + fwd * 0.19 + Vector3(0.0, 0.062, 0.0)
	_cyl(_st_flare, tip, 0.044, 0.075, Color.WHITE, 0.65, Vector3(84.0, yaw, 0.0), 6)
	# Subtle crimson halo + wet ground reflection pool (reuses ShelterBeacons shader, zero OmniLight3D).
	var tint := Color(1.0, 0.22, 0.14)
	_quad(_st_glow, tip + Vector3.UP * 0.04, Vector3.RIGHT * 0.34, Vector3.UP * 0.34, Vector3.BACK, Color(tint * 0.24, seed_f), true)
	_quad(_st_glow, pos + Vector3(0.0, 0.045, 0.0), Vector3.RIGHT * 1.45, Vector3.BACK * 1.45, Vector3.UP, Color(tint * 0.16, seed_f))


func _suitcase(pos: Vector3, yaw := 0.0, color_hex := "#7e3d40", lying := false) -> void:
	var shell := Color(color_hex)
	var trim := Color("#2c2a28")
	var brass := Color("#cbb068")
	var xf := Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(yaw), 0.0)), pos)
	if lying:
		xf = Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(yaw), deg_to_rad(90.0))), pos + Vector3(0.0, 0.12, 0.0))
		_box_xf(_st_matte, xf, Vector3(0.22, 0.66, 0.46), shell)
		_box_xf(_st_matte, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.0)), Vector3(0.24, 0.05, 0.48), trim)
		_box_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.35, 0.0)), Vector3(0.06, 0.07, 0.16), trim)
		for sz: float in [-0.15, 0.15]:
			_box_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(0.11, 0.28, sz)), Vector3(0.03, 0.06, 0.06), brass)
	else:
		_box_xf(_st_matte, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.24, 0.0)), Vector3(0.66, 0.46, 0.22), shell)
		_box_xf(_st_matte, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.24, 0.0)), Vector3(0.68, 0.48, 0.05), trim)
		_box_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.50, 0.0)), Vector3(0.18, 0.06, 0.06), trim)
		for sx: float in [-0.18, 0.18]:
			_box_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(sx, 0.46, 0.11)), Vector3(0.06, 0.05, 0.03), brass)


func _duffle_bag(pos: Vector3, yaw := 0.0, color_hex := "#6b7050") -> void:
	var canvas := Color(color_hex)
	var strap := Color("#2a2c26")
	_cyl(_st_matte, pos + Vector3(0.0, 0.16, 0.0), 0.17, 0.68, canvas, 0.94, Vector3(0.0, yaw, 90.0), 7)
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	for sx: float in [-0.16, 0.16]:
		_cyl(_st_matte, pos + right * sx + Vector3(0.0, 0.16, 0.0), 0.18, 0.05, strap, 1.0, Vector3(0.0, yaw, 90.0), 7)


func _sea_bag(pos: Vector3, yaw := 0.0, upright := true) -> void:
	var canvas := Color("#d4c9b2")
	var cord := Color("#9a7d52")
	if upright:
		_cyl(_st_matte, pos + Vector3(0.0, 0.34, 0.0), 0.21, 0.68, canvas, 0.72, Vector3(4.0, yaw, -3.0), 7)
		_cyl(_st_matte, pos + Vector3(0.0, 0.60, 0.0), 0.16, 0.06, cord, 1.0, Vector3(4.0, yaw, -3.0), 7)
	else:
		_cyl(_st_matte, pos + Vector3(0.0, 0.17, 0.0), 0.19, 0.70, canvas, 0.76, Vector3(0.0, yaw, 88.0), 7)
		var rad := deg_to_rad(yaw)
		var right := Vector3(cos(rad), 0.0, -sin(rad))
		_cyl(_st_matte, pos + right * 0.24 + Vector3(0.0, 0.17, 0.0), 0.16, 0.06, cord, 1.0, Vector3(0.0, yaw, 88.0), 7)


func _evac_luggage_cluster(pos: Vector3, yaw := 0.0, variant := 0) -> void:
	var palette := ["#873d40", "#425870", "#b88e3e", "#566848"]
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	var c1: String = palette[variant % palette.size()]
	var c2: String = palette[(variant + 2) % palette.size()]
	if variant % 3 == 0:
		_suitcase(pos, yaw + 6.0, c1, false)
		_sea_bag(pos + right * 0.52 + fwd * 0.10, yaw - 18.0, true)
		_duffle_bag(pos - right * 0.42 + fwd * 0.28, yaw + 34.0, "#6d7454")
	elif variant % 3 == 1:
		_suitcase(pos, yaw - 12.0, c2, true)
		_suitcase(pos + Vector3(0.0, 0.22, 0.0) + right * 0.06, yaw + 14.0, c1, true)
		_sea_bag(pos + right * 0.58 - fwd * 0.12, yaw + 25.0, false)
	else:
		_sea_bag(pos, yaw + 10.0, true)
		_suitcase(pos + right * 0.46 + fwd * 0.12, yaw - 8.0, c1, false)
		_duffle_bag(pos + right * 0.24 - fwd * 0.36, yaw + 72.0, "#948462")


func _clipboard(pos: Vector3, yaw := 0.0) -> void:
	var board := Color("#785236")
	var paper := Color("#e4dcc4")
	var clip := Color("#8a9498")
	_box(_st_matte, pos + Vector3(0.0, 0.012, 0.0), Vector3(0.24, 0.018, 0.33), board, Vector3(0.0, yaw, 0.0))
	_box(_st_matte, pos + Vector3(0.0, 0.023, 0.0), Vector3(0.20, 0.008, 0.27), paper, Vector3(0.0, yaw, 0.0))
	var rad := deg_to_rad(yaw)
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	_box(_st_metal, pos + fwd * 0.13 + Vector3(0.0, 0.028, 0.0), Vector3(0.10, 0.02, 0.04), clip, Vector3(0.0, yaw, 0.0))


func _crt_weather_radio(pos: Vector3, yaw := 0.0, tilted := false) -> void:
	var chassis := Color("#3b4440")
	var bezel := Color("#1c2226")
	var knob := Color("#d4b464")
	var xf := Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(yaw), 0.0)), pos)
	if tilted:
		xf = Transform3D(Basis.from_euler(Vector3(deg_to_rad(14.0), deg_to_rad(yaw), deg_to_rad(-24.0))), pos + Vector3(0.0, 0.18, 0.0))
	else:
		xf = Transform3D(xf.basis, pos + Vector3(0.0, 0.22, 0.0))
	_box_xf(_st_metal, xf, Vector3(0.56, 0.42, 0.44), chassis)
	_box_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(-0.04, 0.02, 0.22)), Vector3(0.42, 0.32, 0.04), bezel)
	_box_xf(_st_crt, xf * Transform3D(Basis.IDENTITY, Vector3(-0.04, 0.02, 0.245)), Vector3(0.35, 0.25, 0.025), Color.WHITE)
	# Tuning dials on right bezel + short whip stub on top.
	for dy: float in [-0.08, 0.04]:
		_cyl_xf(_st_metal, xf * Transform3D(Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), Vector3(0.21, dy, 0.23)), 0.032, 0.04, knob, 1.0, 6)
	_cyl_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(0.18, 0.42, -0.10)), 0.014, 0.46, Color("#9aa6a8"), 0.6, 5)


func _staging_table(pos: Vector3, yaw := 0.0, overturned := false) -> void:
	var top_col := Color("#8e8878")
	var rim_col := Color("#465054")
	var leg_col := Color("#687478")
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var fwd := Vector3(sin(rad), 0.0, cos(rad))

	if overturned:
		# Folding table knocked onto its long side, legs splayed into the air.
		var xf := Transform3D(
			Basis.from_euler(Vector3(deg_to_rad(78.0), deg_to_rad(yaw), deg_to_rad(6.0))),
			pos + Vector3(0.0, 0.42, 0.0)
		)
		_box_xf(_st_matte, xf, Vector3(1.86, 0.07, 0.82), top_col)
		_box_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, -0.04, 0.0)), Vector3(1.80, 0.04, 0.76), rim_col)
		for sx: float in [-0.76, 0.76]:
			for sz: float in [-0.30, 0.30]:
				_cyl_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(sx, -0.40, sz)), 0.024, 0.74, leg_col, 1.0, 5)
		# Spilled chart, clipboards, and humming cyan CRT radio tumbled onto the apron beside it.
		var chart_c := pos + fwd * 0.85 - right * 0.25 + Vector3(0.0, 0.022, 0.0)
		_box(_st_matte, chart_c - Vector3(0.0, 0.008, 0.0), Vector3(0.86, 0.012, 0.58), Color("#cfc6ac"), Vector3(0.0, yaw + 18.0, 0.0))
		var cr := Basis.from_euler(Vector3(0.0, deg_to_rad(yaw + 18.0), 0.0))
		_quad(_st_chart, chart_c, cr * Vector3(0.42, 0.0, 0.0), cr * Vector3(0.0, 0.0, -0.28), Vector3.UP)
		_clipboard(pos + fwd * 0.62 + right * 0.58, yaw - 35.0)
		_clipboard(pos + fwd * 1.10 + right * 0.25, yaw + 48.0)
		_crt_weather_radio(pos + fwd * 0.55 + right * 0.92, yaw - 32.0, true)
		return

	# Upright Coast Guard / Civil Defense folding table.
	var top_y := 0.78
	_box(_st_matte, pos + Vector3(0.0, top_y, 0.0), Vector3(1.86, 0.07, 0.82), top_col, Vector3(0.0, yaw, 0.0))
	_box(_st_metal, pos + Vector3(0.0, top_y - 0.045, 0.0), Vector3(1.80, 0.04, 0.76), rim_col, Vector3(0.0, yaw, 0.0))
	for sx: float in [-0.76, 0.76]:
		for sz: float in [-0.30, 0.30]:
			var lp := pos + right * sx + fwd * sz + Vector3(0.0, top_y * 0.5 - 0.02, 0.0)
			_cyl(_st_metal, lp, 0.024, top_y - 0.04, leg_col, 1.0, Vector3.ZERO, 5)
		_beam(_st_metal, pos + right * sx + fwd * -0.30 + Vector3(0.0, 0.24, 0.0),
			pos + right * sx + fwd * 0.30 + Vector3(0.0, 0.24, 0.0), 0.025, leg_col)

	# Nautical chart laid flat on the left half of the table.
	var chart_pos := pos - right * 0.36 + Vector3(0.0, top_y + 0.042, 0.0)
	var cr := Basis.from_euler(Vector3(0.0, deg_to_rad(yaw - 6.0), 0.0))
	_quad(_st_chart, chart_pos, cr * Vector3(0.45, 0.0, 0.0), cr * Vector3(0.0, 0.0, -0.30), Vector3.UP)
	# Glowing cyan CRT weather-radio terminal on right half.
	_crt_weather_radio(pos + right * 0.46 - fwd * 0.08 + Vector3(0.0, top_y + 0.035, 0.0), yaw - 18.0, false)
	# Clipboards on table edge & dropped on floor beside it.
	_clipboard(pos + right * 0.06 + fwd * 0.20 + Vector3(0.0, top_y + 0.035, 0.0), yaw + 24.0)
	_clipboard(pos - right * 0.65 + fwd * 0.62, yaw - 42.0)


func _whip_antenna_tripod(pos: Vector3, yaw := 0.0, fallen := false) -> void:
	var olive := Color("#4e5a46")
	var steel := Color("#8b989a")
	var xf := Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(yaw), 0.0)), pos)
	if fallen:
		xf = Transform3D(
			Basis.from_euler(Vector3(deg_to_rad(82.0), deg_to_rad(yaw), deg_to_rad(10.0))),
			pos + Vector3(0.0, 0.16, 0.0)
		)
	# 3 splayed tripod legs meeting at hub y = 0.82.
	var hub := xf * Vector3(0.0, 0.82, 0.0)
	for i in 3:
		var a := float(i) * TAU / 3.0
		var foot := xf * Vector3(cos(a) * 0.46, 0.0, sin(a) * 0.46)
		_beam(_st_metal, foot, hub, 0.032, olive)
	# Olive VHF radio pack clamped to hub + slender segmented whip mast.
	_box_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.86, 0.0)), Vector3(0.24, 0.26, 0.18), olive)
	_cyl_xf(_st_metal, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.88, 0.0)), 0.018, 1.85, steel, 0.35, 5)
	_cyl_xf(_st_strobe, xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 2.82, 0.0)), 0.04, 0.07, Color.WHITE, 1.0, 5)


func _decon_spill(pos: Vector3, yaw := 0.0) -> void:
	var cd_yellow := Color("#ebb828")
	var drum_rim := Color("#2c3438")
	var drum_blue := Color("#35667a")
	var boom_orange := Color("#ec6824")
	var boom_yellow := Color("#e8b62c")
	var spill_col := Color("#3a4d32")
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var fwd := Vector3(sin(rad), 0.0, cos(rad))

	# Tipped Civil Defense yellow decon barrel lying on its side.
	var tip_p := pos + Vector3(0.0, 0.29, 0.0)
	_cyl(_st_metal, tip_p, 0.29, 0.92, cd_yellow, 1.0, Vector3(0.0, yaw, 90.0), 8)
	for ox: float in [-0.26, 0.26]:
		_cyl(_st_metal, tip_p + right * ox, 0.305, 0.055, drum_rim, 1.0, Vector3(0.0, yaw, 90.0), 8)
	# Glossy chemical leak sheen spreading from tipped barrel mouth.
	_cyl(_st_metal, pos + right * 0.62 + Vector3(0.0, 0.014, 0.0), 0.58, 0.014, spill_col, 1.0, Vector3.ZERO, 8)
	_cyl(_st_metal, pos + right * 0.92 + fwd * 0.18 + Vector3(0.0, 0.016, 0.0), 0.36, 0.014, Color("#6e7e34"), 1.0, Vector3.ZERO, 7)

	# Standing chemical drum behind it.
	var stand_p := pos - right * 0.45 - fwd * 0.48 + Vector3(0.0, 0.46, 0.0)
	_cyl(_st_metal, stand_p, 0.28, 0.92, drum_blue, 1.0, Vector3.ZERO, 8)
	_cyl(_st_metal, stand_p + Vector3(0.0, 0.24, 0.0), 0.295, 0.05, drum_rim, 1.0, Vector3.ZERO, 8)
	_cyl(_st_metal, stand_p + Vector3(0.0, -0.22, 0.0), 0.295, 0.05, drum_rim, 1.0, Vector3.ZERO, 8)

	# Coiled orange/yellow floating hazmat containment boom beside the drums.
	var boom_c := pos + fwd * 0.68 - right * 0.22 + Vector3(0.0, 0.11, 0.0)
	var segs := 8
	for i in segs:
		var a0 := float(i) * TAU / float(segs)
		var a1 := float(i + 1) * TAU / float(segs)
		var p0 := boom_c + Vector3(cos(a0) * 0.46, 0.0, sin(a0) * 0.46)
		var p1 := boom_c + Vector3(cos(a1) * 0.46, 0.0, sin(a1) * 0.46)
		_beam(_st_matte, p0, p1, 0.17, boom_orange if i % 2 == 0 else boom_yellow)


func _spilled_fish_crates(pos: Vector3, yaw := 0.0) -> void:
	var wood_a := Color("#b68152")
	var wood_b := Color("#8c603c")
	var fish_col := Color("#95b4bc")
	var rope_col := Color("#cab082")
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var fwd := Vector3(sin(rad), 0.0, cos(rad))

	# Upright slatted wooden fish crate.
	_box(_st_matte, pos + Vector3(0.0, 0.26, 0.0), Vector3(0.84, 0.52, 0.58), wood_a, Vector3(0.0, yaw, 0.0))
	_box(_st_matte, pos + Vector3(0.0, 0.53, 0.0), Vector3(0.76, 0.04, 0.50), Color("#36444a"), Vector3(0.0, yaw, 0.0))
	# Tumbled second crate spilled open on its side.
	var spill_c := pos + right * 0.72 + fwd * 0.18
	_box(_st_matte, spill_c + Vector3(0.0, 0.24, 0.0), Vector3(0.78, 0.48, 0.54), wood_b, Vector3(14.0, yaw + 28.0, 76.0))
	# Spilled pale catch / ice blocks tumbling out.
	for i in 4:
		var fp := spill_c + fwd * (0.34 + float(i) * 0.11) + right * (float(i % 2) * 0.24 - 0.08)
		_box(_st_matte, fp + Vector3(0.0, 0.04, 0.0), Vector3(0.24, 0.07, 0.10), fish_col, Vector3(0.0, yaw + float(i) * 41.0, 0.0))
	# Coiled hemp mooring rope loop resting beside the crates.
	var rope_c := pos - right * 0.62 + fwd * 0.32 + Vector3(0.0, 0.06, 0.0)
	for i in 7:
		var a0 := float(i) * TAU / 7.0
		var a1 := float(i + 1) * TAU / 7.0
		_beam(_st_matte, rope_c + Vector3(cos(a0) * 0.34, 0.0, sin(a0) * 0.34),
			rope_c + Vector3(cos(a1) * 0.34, 0.0, sin(a1) * 0.34), 0.09, rope_col)


func _tripod_worklamp(pos: Vector3, yaw := 0.0, pool_dist := 2.6, pool_radius := 2.9, seed_f := 0.18) -> void:
	var yellow := Color("#eab228")
	var dark := Color("#262d32")
	var rad := deg_to_rad(yaw)
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	var right := Vector3(cos(rad), 0.0, -sin(rad))

	# Tripod legs + vertical yellow telescoping mast.
	var collar := pos + Vector3(0.0, 0.62, 0.0)
	for i in 3:
		var a := float(i) * TAU / 3.0 + rad
		var foot := pos + Vector3(cos(a) * 0.44, 0.0, sin(a) * 0.44)
		_beam(_st_metal, foot, collar, 0.036, yellow)
	_cyl(_st_metal, pos + Vector3(0.0, 1.18, 0.0), 0.028, 1.22, dark, 0.88, Vector3.ZERO, 6)
	# Crossbar + twin angled halogen worklamp heads.
	var top := pos + Vector3(0.0, 1.78, 0.0)
	_box(_st_metal, top, Vector3(0.68, 0.055, 0.055), yellow, Vector3(0.0, yaw, 0.0))
	for sx: float in [-0.22, 0.22]:
		var hp := top + right * sx + Vector3(0.0, 0.11, 0.0)
		_box(_st_metal, hp, Vector3(0.24, 0.20, 0.14), yellow, Vector3(18.0, yaw, 0.0))
		_box(_st_worklamp, hp + fwd * 0.075 - Vector3(0.0, 0.02, 0.0), Vector3(0.19, 0.14, 0.035), Color.WHITE, Vector3(18.0, yaw, 0.0))

	# Warm additive halo + cheap ground light-pool quad (zero dynamic OmniLight3D!).
	var warm := Color(1.0, 0.64, 0.28)
	_quad(_st_glow, top + fwd * 0.12 + Vector3(0.0, 0.10, 0.0),
		Vector3.RIGHT * 0.58, Vector3.UP * 0.58, Vector3.BACK, Color(warm * 0.20, seed_f), true)
	var pool_center := pos + fwd * pool_dist + Vector3(0.0, 0.05, 0.0)
	_quad(_st_glow, pool_center, right * pool_radius, fwd * (pool_radius * 1.12), Vector3.UP, Color(warm * 0.22, seed_f))


func _stencil_sign_wall(pos: Vector3, normal: Vector3, width: float, height: float, sign_kind: String) -> void:
	var n := normal.normalized()
	var right := Vector3.UP.cross(n).normalized()
	var up := Vector3.UP
	var basis := Basis(right, up, n)
	# Thin steel backing frame flush against wall/container.
	_box_xf(_st_metal, Transform3D(basis, pos + n * 0.02), Vector3(width + 0.08, height + 0.08, 0.04), Color("#2c3438"))
	_quad(_sign_st(sign_kind), pos + n * 0.046, right * (width * 0.5), up * (height * 0.5), n)


func _boarded_window(pos: Vector3, normal: Vector3, width: float, height: float, mode := "plywood") -> void:
	var n := normal.normalized()
	var right := Vector3.UP.cross(n).normalized()
	var up := Vector3.UP
	var basis := Basis(right, up, n)
	var frame_col := Color("#283a42")
	var glass_col := Color("#1c2d34")
	var ply_a := Color("#c69660")
	var ply_b := Color("#a67948")
	var tape_col := Color("#e4dcc6")

	# Window frame & dark storm glass backing.
	_box_xf(_st_metal, Transform3D(basis, pos + n * 0.025), Vector3(width + 0.14, height + 0.14, 0.05), frame_col)
	_box_xf(_st_metal, Transform3D(basis, pos + n * 0.045), Vector3(width, height, 0.025), glass_col)

	if mode == "plywood":
		# 3 weathered plywood storm planks nailed across the glass (with slight crooked hand-nailed tilt).
		var plank_h := height * 0.28
		var offsets := [
			[-height * 0.28, 1.8, ply_a, 1.04],
			[0.02, -2.4, ply_b, 1.06],
			[height * 0.29, 1.2, ply_a, 1.02],
		]
		for spec: Array in offsets:
			var rot_b := basis * Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(float(spec[1]))))
			_box_xf(_st_matte, Transform3D(rot_b, pos + up * float(spec[0]) + n * 0.085),
				Vector3(width * float(spec[3]), plank_h, 0.045), spec[2])
		# One diagonal storm brace plank.
		var diag_rot := basis * Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(24.0)))
		_box_xf(_st_matte, Transform3D(diag_rot, pos + n * 0.125),
			Vector3(width * 0.92, plank_h * 0.72, 0.038), ply_b)
	else:
		# Classic 1987 storm X-taped glass (criss-cross masking tape + center horizontal tape).
		var diag_len := sqrt(width * width + height * height) * 0.88
		var ang := atan2(height, width)
		for sgn: float in [-1.0, 1.0]:
			var tb := basis * Basis.from_euler(Vector3(0.0, 0.0, sgn * ang))
			_box_xf(_st_matte, Transform3D(tb, pos + n * 0.068), Vector3(diag_len, 0.095, 0.015), tape_col)
		_box_xf(_st_matte, Transform3D(basis, pos + n * 0.072), Vector3(width * 0.86, 0.075, 0.015), tape_col)


# ==============================================================================
# HARBOR POINT MICRO-VIGNETTES
# ==============================================================================

func _build_harbor_patrol_vignette() -> void:
	# 1. Abandoned Coast Guard / Civil Defense command table tucked inside Harbor Patrol NW corner
	#    (player spawns are at x=-39.3..-36.8, z=3.7..6.0 — completely clear!).
	_staging_table(Vector3(-40.95, 0.032, 2.25), 86.0, false)
	_whip_antenna_tripod(Vector3(-41.2, 0.032, 0.85), 140.0, true)
	_tripod_worklamp(Vector3(-42.0, 0.032, 3.65), 72.0, 1.9, 2.5, 0.14)

	# 2. Prominent 1987 stencil board bolted proud of FreightBox13 south ribs facing spawn!
	_stencil_sign_wall(Vector3(-41.35, 1.80, -0.80), Vector3(0.0, 0.0, 1.0), 2.1, 1.05, "quarantine")

	# 3. Breached quarantine tape & knocked barricade with hooked life-ring on east patrol flank.
	_quarantine_tape(Vector3(-33.36, 1.08, 0.76), Vector3(-40.0, 1.08, -1.0), 0.18, true)
	_sawhorse_barricade(Vector3(-31.8, 0.0, 1.5), -34.0, true, true)
	_hazard_cone(Vector3(-30.9, 0.0, 2.5), 15.0, false, "amber")
	_road_flare(Vector3(-32.2, 0.0, 2.8), 42.0, 0.21)
	_evac_luggage_cluster(Vector3(-37.8, 0.032, 7.6), 175.0, 2)


func _build_cannery_row_vignettes() -> void:
	# CanneryBay1 (NORTH STAR / ICE, x=-50..-20, front wall z=-38.9, DeconShower @ (-48, -35)):
	# Hazmat decon barrel spill + containment boom + worklamp + biohazard barricade.
	_decon_spill(Vector3(-39.6, 0.0, -37.0), 22.0)
	_tripod_worklamp(Vector3(-37.6, 0.0, -37.6), -32.0, 2.3, 2.9, 0.25)
	_sawhorse_barricade(Vector3(-41.6, 0.0, -34.2), 28.0, false, false, "biohazard")
	_hazard_cone(Vector3(-42.9, 0.0, -33.7), 10.0, false, "amber")
	_hazard_cone(Vector3(-40.0, 0.0, -33.6), -24.0, true, "")
	_road_flare(Vector3(-41.2, 0.0, -33.1), 15.0, 0.31)
	_quarantine_tape(Vector3(-42.5, 0.92, -34.2), Vector3(-48.8, 0.92, -33.4), 0.18, true)
	_stencil_sign_wall(Vector3(-26.0, 1.90, -38.72), Vector3(0.0, 0.0, 1.0), 2.1, 1.05, "biohazard")

	# Storm-boarded & X-taped cannery windows on solid wall bays (keeping signs & shelter glow clear).
	_boarded_window(Vector3(-39.5, 2.55, -38.88), Vector3(0.0, 0.0, 1.0), 2.0, 1.18, "plywood")
	_boarded_window(Vector3(-30.5, 2.55, -38.88), Vector3(0.0, 0.0, 1.0), 2.0, 1.18, "xtape")
	_boarded_window(Vector3(-44.0, 5.75, -38.88), Vector3(0.0, 0.0, 1.0), 2.6, 1.05, "plywood")
	_boarded_window(Vector3(-26.0, 5.75, -38.88), Vector3(0.0, 0.0, 1.0), 2.6, 1.05, "xtape")

	# CanneryBay2 (HARBOR POINT CANNING CO., open Packing Floor center clear!):
	_stencil_sign_wall(Vector3(-10.0, 1.95, -38.72), Vector3(0.0, 0.0, 1.0), 2.2, 1.10, "quarantine")
	_boarded_window(Vector3(-10.0, 5.75, -38.88), Vector3(0.0, 0.0, 1.0), 2.6, 1.05, "xtape")
	_boarded_window(Vector3(8.0, 5.75, -38.88), Vector3(0.0, 0.0, 1.0), 2.6, 1.05, "plywood")

	# CanneryBay3 (PIER 3 / COLD STORE, x=24..54) — Overturned Civil Defense staging & checkpoint!
	_staging_table(Vector3(29.8, 0.0, -35.8), -16.0, true)
	_whip_antenna_tripod(Vector3(27.9, 0.0, -37.1), 52.0, true)
	_tripod_worklamp(Vector3(27.5, 0.0, -34.2), 68.0, 2.4, 3.0, 0.34)
	_sandbag_cluster(Vector3(32.8, 0.0, -33.4), 14.0, 3, 2)
	_sawhorse_barricade(Vector3(35.4, 0.0, -32.8), -16.0, true, true)
	_hazard_cone(Vector3(34.2, 0.0, -31.9), 20.0, false, "red")
	_hazard_cone(Vector3(36.4, 0.0, -32.1), -12.0, false, "amber")
	_road_flare(Vector3(33.4, 0.0, -31.8), -45.0, 0.38)
	_decon_spill(Vector3(44.2, 0.0, -37.2), -38.0)
	_stencil_sign_wall(Vector3(48.0, 1.90, -38.72), Vector3(0.0, 0.0, 1.0), 2.1, 1.05, "vessels")
	_boarded_window(Vector3(34.5, 2.55, -38.88), Vector3(0.0, 0.0, 1.0), 2.0, 1.18, "plywood")
	_boarded_window(Vector3(43.5, 2.55, -38.88), Vector3(0.0, 0.0, 1.0), 2.0, 1.18, "xtape")
	_boarded_window(Vector3(30.0, 5.75, -38.88), Vector3(0.0, 0.0, 1.0), 2.6, 1.05, "plywood")
	_boarded_window(Vector3(48.0, 5.75, -38.88), Vector3(0.0, 0.0, 1.0), 2.6, 1.05, "xtape")


func _build_container_alley_vignettes() -> void:
	# Alley A: Central corridor between FreightBox7 (x=5..9) and FreightBox8 (x=13..17), z=-17..-7.
	_quarantine_tape(Vector3(9.08, 2.55, -7.15), Vector3(12.92, 2.55, -7.15), 0.16, false)
	_quarantine_tape(Vector3(9.08, 1.08, -7.20), Vector3(12.92, 1.08, -7.20), 0.16, true)
	_stencil_sign_wall(Vector3(12.80, 1.78, -12.2), Vector3(-1.0, 0.0, 0.0), 2.0, 1.0, "biohazard")
	_decon_spill(Vector3(9.75, 0.0, -13.2), 18.0)
	_tripod_worklamp(Vector3(12.25, 0.0, -8.8), -135.0, 2.3, 2.6, 0.42)
	_hazard_cone(Vector3(9.65, 0.0, -8.0), 32.0, true, "")
	_road_flare(Vector3(10.1, 0.0, -8.5), 160.0, 0.45)

	# Alley B: West container lane beside FreightBox3 (x=-40..-36, z=-17..-7).
	_sawhorse_barricade(Vector3(-34.7, 0.0, -11.4), 84.0, true, false)
	_hazard_cone(Vector3(-35.2, 0.0, -9.8), 12.0, false, "amber")
	_road_flare(Vector3(-34.6, 0.0, -9.2), -20.0, 0.19)
	_quarantine_tape(Vector3(-35.92, 1.05, -7.1), Vector3(-40.0, 1.05, -5.0), 0.18, true)

	# Alley C: East container lane between FreightBox10 (x=38..42) and FreightBox12 (x=48..52).
	_quarantine_tape(Vector3(42.08, 2.55, -7.2), Vector3(47.92, 2.55, -7.2), 0.22, false)
	_quarantine_tape(Vector3(42.08, 1.05, -7.2), Vector3(47.92, 1.05, -7.2), 0.18, true)
	_stencil_sign_wall(Vector3(42.20, 1.78, -11.2), Vector3(1.0, 0.0, 0.0), 2.0, 1.0, "quarantine")
	_sandbag_cluster(Vector3(47.2, 0.0, -9.8), 90.0, 3, 2)
	_hazard_cone(Vector3(46.8, 0.0, -7.6), -22.0, false, "amber")


func _build_signal_walk_vignettes() -> void:
	# West ramp shoulders (ramp sits at x=-8..2.2, z=-2.5..+2.5 — keep ramp 100% clear!).
	_sawhorse_barricade(Vector3(-9.4, 0.0, -3.7), 18.0, true, true)
	_hazard_cone(Vector3(-8.4, 0.0, -3.2), 0.0, false, "amber")
	_hazard_cone(Vector3(-10.5, 0.0, -3.2), 34.0, false, "red")
	_road_flare(Vector3(-9.1, 0.0, -2.95), 78.0, 0.27)
	_hazard_cone(Vector3(-8.6, 0.0, 3.35), -18.0, false, "amber")
	_hazard_cone(Vector3(-9.8, 0.0, 3.65), 40.0, true, "")
	# Weathered stencil board on FreightBox6 north flank facing players approaching Signal Walk.
	_stencil_sign_wall(Vector3(-13.6, 1.78, 1.80), Vector3(0.0, 0.0, -1.0), 2.1, 1.05, "vessels")

	# Shadowed Signal Walk underpass (tucked beside north support column at x=12.8, z=-2.32).
	_tripod_worklamp(Vector3(11.8, 0.0, -3.25), -38.0, 2.2, 2.8, 0.36)
	_decon_spill(Vector3(13.8, 0.0, -3.35), 12.0)

	# Elevated Signal Walk deck (y=2.85, hugged against north rail east of ShelterBeacon).
	_whip_antenna_tripod(Vector3(15.6, 2.85, -1.85), 160.0, false)
	_clipboard(Vector3(14.8, 2.85, -1.92), 32.0)

	# East ramp north shoulder (clear of Puddle9 at (34, 0)).
	_sawhorse_barricade(Vector3(34.4, 0.0, -3.85), -16.0, false, false, "quarantine")
	_road_flare(Vector3(33.2, 0.0, -3.15), -65.0, 0.44)


func _build_bridge_and_fish_exchange_vignettes() -> void:
	# Bridge Tender Booth ((9, 1.4, 14.3), front window z=16.15, existing CRT at (9, 1.72, 16.0)):
	# X-tape left & right panes of the booth window so the center glowing CRT stays clear!
	_boarded_window(Vector3(7.85, 2.03, 16.22), Vector3(0.0, 0.0, 1.0), 1.02, 0.68, "xtape")
	_boarded_window(Vector3(10.15, 2.03, 16.22), Vector3(0.0, 0.0, 1.0), 1.02, 0.68, "xtape")

	# Coast Guard staging post tucked beside Bridge Tender east wall on BridgeTenderPier.
	_staging_table(Vector3(12.35, 0.0, 14.4), -86.0, false)
	_whip_antenna_tripod(Vector3(12.55, 0.0, 16.55), -110.0, true)
	_tripod_worklamp(Vector3(12.75, 0.0, 12.65), -148.0, 2.3, 2.7, 0.16)

	# Abandoned dockside evacuation luggage lined up along the Bridge Tender / Fish Exchange east edge.
	_evac_luggage_cluster(Vector3(13.15, 0.0, 18.8), -88.0, 0)
	_evac_luggage_cluster(Vector3(11.6, 0.0, 20.6), -76.0, 1)

	# Fish Exchange east apron cordon & knocked barricade + life-ring (clear of DeconShower & CrateStation).
	_sawhorse_barricade(Vector3(10.8, 0.0, 25.8), -74.0, false, true, "quarantine")
	_hazard_cone(Vector3(11.2, 0.0, 27.2), 14.0, false, "amber")
	_road_flare(Vector3(10.4, 0.0, 27.6), -112.0, 0.29)

	# Spilled wooden fish crates & coiled rope on ExchangeApron SW corner and south bollards.
	_spilled_fish_crates(Vector3(-9.65, 0.0, 30.8), 16.0)
	_spilled_fish_crates(Vector3(3.1, 0.0, 29.8), -115.0)
	_quarantine_tape(Vector3(-2.4, 0.85, 29.0), Vector3(2.4, 0.85, 29.0), 0.18, true)


func _build_west_and_rescue_pier_vignettes() -> void:
	# West Pier (x=-55.25..-48.75, z=11.75..57.25): PRIMARY DOCKSIDE EVACUATION QUEUE!
	# Civilians lined up along the east rail facing the moored shrimp boat (-46.5, 37.2) that never
	# departed, starting just south of the EvacGangway landing (z 27.6..30.4).
	_evac_luggage_cluster(Vector3(-49.65, 0.0, 31.4), -94.0, 0)
	_evac_luggage_cluster(Vector3(-49.65, 0.0, 33.0), -82.0, 2)
	_evac_luggage_cluster(Vector3(-49.65, 0.0, 34.6), -98.0, 1)
	_evac_luggage_cluster(Vector3(-49.65, 0.0, 36.4), -86.0, 0)
	_evac_luggage_cluster(Vector3(-49.65, 0.0, 38.0), -78.0, 2)

	# Snapped quarantine tape tied between the West Pier mooring bollards (y=0.85, z=32).
	_quarantine_tape(Vector3(-54.4, 0.86, 32.0), Vector3(-49.6, 0.86, 32.0), 0.20, true)

	# Barricades (clear of existing DistrictDressing fishing net at (-54.6, 34.0)!), cones, flares & worklamp.
	_sawhorse_barricade(Vector3(-53.75, 0.0, 28.0), 76.0, false, false, "vessels")
	_sawhorse_barricade(Vector3(-53.6, 0.0, 30.8), 112.0, true, true)
	_tripod_worklamp(Vector3(-53.95, 0.0, 26.2), 54.0, 2.8, 3.1, 0.20)
	_hazard_cone(Vector3(-50.0, 0.0, 25.3), 18.0, false, "amber")
	_road_flare(Vector3(-50.6, 0.0, 25.6), 35.0, 0.33)
	_hazard_cone(Vector3(-50.1, 0.0, 39.6), -25.0, false, "red")
	_road_flare(Vector3(-50.8, 0.0, 40.0), -140.0, 0.41)

	# Rescue Pier south of RescueBay (x=-37..-31, bollards at (-36.4, 27) and (-31.6, 27)):
	_quarantine_tape(Vector3(-36.4, 0.86, 27.0), Vector3(-31.6, 0.86, 27.0), 0.18, true)
	_decon_spill(Vector3(-34.6, 0.0, 31.0), 30.0)
	_evac_luggage_cluster(Vector3(-32.2, 0.0, 28.8), -62.0, 1)
	_road_flare(Vector3(-32.5, 0.0, 30.1), 15.0, 0.24)


func _build_tide_lock_and_bait_vignettes() -> void:
	# Bait & Tackle front window ((54.85, 1.9, 9.55), clear of CrateStation & CRT).
	_boarded_window(Vector3(54.85, 1.90, 9.64), Vector3(0.0, 0.0, 1.0), 4.75, 1.28, "xtape")

	# Pilots Walk east rim (x=43.5..50.5, z=11.75..33.25) overlooking sealed TIDE LOCK 2!
	_quarantine_tape(Vector3(49.75, 0.88, 13.8), Vector3(48.4, 0.88, 19.0), 0.20, false)
	_quarantine_tape(Vector3(48.4, 0.88, 19.0), Vector3(49.75, 0.88, 23.6), 0.20, false)
	_sawhorse_barricade(Vector3(49.15, 0.0, 16.4), -78.0, false, true, "quarantine")
	_hazard_cone(Vector3(48.8, 0.0, 14.3), 12.0, false, "red")
	_hazard_cone(Vector3(49.2, 0.0, 21.1), -20.0, false, "amber")
	_road_flare(Vector3(48.3, 0.0, 14.8), 64.0, 0.35)
	_decon_spill(Vector3(49.0, 0.0, 22.8), -58.0)
	_tripod_worklamp(Vector3(44.45, 0.0, 17.4), 76.0, 2.9, 3.1, 0.28)
	_sandbag_cluster(Vector3(44.6, 0.0, 21.4), 84.0, 3, 2)


func _build_outer_wharf_and_harbor_master_vignettes() -> void:
	# Outer Wharf south edge below the hoisted accommodation ladder of freighter NORTHERN CROSS
	# (clear of EnemySpawn9 @ (4, 61) and existing coiled rope/net @ (14..16.4, 62.2)!).
	_evac_luggage_cluster(Vector3(9.4, 0.0, 61.5), 178.0, 0)
	_evac_luggage_cluster(Vector3(11.6, 0.0, 61.7), 168.0, 1)
	_evac_luggage_cluster(Vector3(18.2, 0.0, 61.4), -172.0, 2)

	# Knocked barricade + "VESSELS HELD" board + snapped tape to bollard (8.0, 62.9) + worklamp + flares.
	_sawhorse_barricade(Vector3(10.6, 0.0, 59.6), 164.0, false, true, "vessels")
	_quarantine_tape(Vector3(8.0, 0.86, 62.9), Vector3(9.7, 0.86, 59.6), 0.16, true)
	_tripod_worklamp(Vector3(13.1, 0.0, 59.3), -152.0, 2.2, 2.9, 0.22)
	_hazard_cone(Vector3(8.7, 0.0, 60.2), 25.0, false, "red")
	_road_flare(Vector3(8.9, 0.0, 59.5), -35.0, 0.39)
	_road_flare(Vector3(17.2, 0.0, 60.4), 48.0, 0.17)

	# Harbor Master's Office ((55, 0, 58)) — Boarded/taped north windows & Veranda Coast Guard post!
	_boarded_window(Vector3(51.4, 2.50, 54.78), Vector3(0.0, 0.0, -1.0), 1.65, 1.28, "plywood")
	_boarded_window(Vector3(53.65, 2.50, 54.78), Vector3(0.0, 0.0, -1.0), 1.65, 1.28, "xtape")
	_boarded_window(Vector3(56.0, 2.50, 54.78), Vector3(0.0, 0.0, -1.0), 1.65, 1.28, "plywood")

	# Under KeepersVeranda south half (clear of existing DistrictDressing cargo @ (48.5, 56.5) & ShelterBeacon @ (46.62, 58)):
	_staging_table(Vector3(49.05, 0.0, 59.65), -88.0, false)
	_whip_antenna_tripod(Vector3(47.4, 0.0, 60.6), -40.0, true)
	_spilled_fish_crates(Vector3(46.2, 0.0, 61.1), 130.0)
