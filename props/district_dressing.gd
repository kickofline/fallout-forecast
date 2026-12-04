class_name DistrictDressing
extends Node3D
## Procedural, visual-only Halloween 1987 set dressing for all three districts
## (Pinecrest, Harbor Point, Maple Hollow).
##
## - Adds ZERO collision shapes, ZERO navmesh edits, ZERO dynamic lights.
## - Merges all static props per shared material into a small number of
##   ArrayMeshes so desktop (PS1 vertex-snap via RetroScreen) and web
##   (WebMaterials + StaticBatcher) stay fast with minimal draw calls.
## - Animates shared flickering emissive materials (jack-o'-lantern candles,
##   barricade hazard flashers, CRT forecast screens, campfire flames) from a
##   single lightweight _process loop.
## - No-ops completely on headless dedicated servers.

var _web := false
var _candle_mat: StandardMaterial3D
var _hazard_mat: StandardMaterial3D
var _crt_mat: StandardMaterial3D
var _flame_mat: StandardMaterial3D
var _t := 0.0

var _mats := {}
var _batches := {}  # material instance_id -> [Material, bool cast_shadow, SurfaceTool]
var _box_mesh: BoxMesh
var _cyl_meshes := {}  # "seg_top" -> CylinderMesh


static func install(level: Node3D) -> void:
	if level == null or DisplayServer.get_name() == "headless":
		return
	var tree := level.get_tree()
	if tree:
		var net := tree.root.get_node_or_null("Net")
		if net and net.get("dedicated"):
			return
	if level.has_node("DistrictDressing"):
		return
	var node := DistrictDressing.new()
	node.name = "DistrictDressing"
	level.add_child(node)
	node._build_for(level)


func _build_for(level: Node3D) -> void:
	_web = OS.has_feature("web")
	_box_mesh = BoxMesh.new()
	_box_mesh.size = Vector3.ONE
	_init_shared_materials()

	var root_name := level.name
	if root_name == "LevelPinecrest" or level.has_node("Geometry/Downtown"):
		_dress_pinecrest()
	elif root_name == "HarborPoint" or level.has_node("Geometry/TidalBasin"):
		_dress_harbor()
	elif root_name == "MapleHollow" or level.has_node("Geometry/MillCreek"):
		_dress_maple_hollow()
	else:
		set_process(false)
		return

	_commit_batches()


func _init_shared_materials() -> void:
	_candle_mat = _make_emissive(Color("#ffbc48"), 2.1)
	_hazard_mat = _make_emissive(Color("#ff9d24"), 2.6)
	_crt_mat = _make_emissive(Color("#5ce8e6"), 1.65)
	_flame_mat = _make_emissive(Color("#ff8e36"), 2.35)


func _process(delta: float) -> void:
	_t += delta
	if _candle_mat:
		# Organic multi-harmonic candle flicker for jack-o'-lanterns & grave candles.
		var c := 0.80 + 0.14 * sin(_t * 7.3) + 0.08 * sin(_t * 17.9 + 1.1) + 0.05 * sin(_t * 29.4)
		_candle_mat.emission_energy_multiplier = 2.15 * clampf(c, 0.52, 1.15)
	if _hazard_mat:
		# Classic 1.2 Hz construction barricade amber flasher.
		var pulse := 1.0 if fmod(_t * 1.15, 1.0) < 0.42 else 0.12
		_hazard_mat.emission_energy_multiplier = 2.8 * pulse
	if _crt_mat:
		# Subtle 1987 CRT phosphor refresh hum & broadcast scan pulse.
		var s := 0.90 + 0.10 * sin(_t * 11.7) + 0.06 * sin(_t * 37.3)
		_crt_mat.emission_energy_multiplier = 1.65 * s
	if _flame_mat:
		# Lively campfire & mausoleum brazier flame dance.
		var f := 0.82 + 0.18 * sin(_t * 9.8 + 0.4) + 0.10 * sin(_t * 21.3)
		_flame_mat.emission_energy_multiplier = 2.4 * clampf(f, 0.55, 1.25)


# ==============================================================================
# MATERIAL & BATCH HELPERS
# ==============================================================================

func _make_emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.35
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func _mat(hex: String, roughness := 0.86, metallic := 0.0, emissive_energy := 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [hex, roughness, metallic, emissive_energy]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = roughness
	m.metallic = metallic
	if emissive_energy > 0.0:
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = emissive_energy
	_mats[key] = m
	return m


func _cyl(sides: int, top_ratio := 1.0) -> CylinderMesh:
	var key := "%d|%.2f" % [sides, top_ratio]
	if not _cyl_meshes.has(key):
		var c := CylinderMesh.new()
		c.radial_segments = sides
		c.rings = 0
		c.height = 1.0
		c.bottom_radius = 0.5
		c.top_radius = 0.5 * top_ratio
		_cyl_meshes[key] = c
	return _cyl_meshes[key]


func _st(material: Material, cast_shadow := false) -> SurfaceTool:
	var key := "%d|%d" % [material.get_instance_id(), 1 if cast_shadow else 0]
	if not _batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[key] = [material, cast_shadow, st]
	return _batches[key][2] as SurfaceTool


func _box(pos: Vector3, size: Vector3, material: Material, rot_deg := Vector3.ZERO, shadow := false) -> void:
	var basis := Basis.from_euler(rot_deg * PI / 180.0).scaled_local(size)
	_st(material, shadow).append_from(_box_mesh, 0, Transform3D(basis, pos))


func _tube(pos: Vector3, radius: float, height: float, material: Material, top_ratio := 1.0, rot_deg := Vector3.ZERO, sides := 8, shadow := false) -> void:
	var basis := Basis.from_euler(rot_deg * PI / 180.0).scaled_local(Vector3(radius * 2.0, height, radius * 2.0))
	_st(material, shadow).append_from(_cyl(sides, top_ratio), 0, Transform3D(basis, pos))


func _beam(a: Vector3, b: Vector3, thickness: float, material: Material, shadow := false) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.002:
		return
	var dir := d / length
	var q := Quaternion(Vector3.UP, dir)
	if dir.y < -0.999:
		q = Quaternion(Vector3.RIGHT, PI)
	var basis := Basis(q) * Basis.from_scale(Vector3(thickness, length, thickness))
	_st(material, shadow).append_from(_box_mesh, 0, Transform3D(basis, (a + b) * 0.5))


func _commit_batches() -> void:
	var idx := 0
	for entry: Array in _batches.values():
		var mat := entry[0] as Material
		var shadow: bool = entry[1]
		var st := entry[2] as SurfaceTool
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Decor_%d" % idx
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		idx += 1
	_batches.clear()


# ==============================================================================
# SHARED STORYTELLING PROP PRIMITIVES (Halloween 1987 / Quarantine / Maritime)
# ==============================================================================

func _jack_o_lantern(pos: Vector3, scale_f := 1.0, yaw := 0.0) -> void:
	var rind := _mat("#df6820", 0.78)
	var stem := _mat("#445d36", 0.90)
	_tube(pos + Vector3(0.0, 0.20 * scale_f, 0.0), 0.25 * scale_f, 0.36 * scale_f, rind, 0.88, Vector3(0.0, yaw, 0.0), 7)
	_tube(pos + Vector3(0.0, 0.42 * scale_f, 0.0), 0.045 * scale_f, 0.14 * scale_f, stem, 0.6, Vector3(10.0, yaw, 0.0), 5)
	var rad := deg_to_rad(yaw)
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var rot := Vector3(0.0, yaw, 0.0)
	# Glowing carved eyes & jagged grin backed by flickering candle emissive.
	for sx: float in [-0.078, 0.078]:
		_box(pos + Vector3(0.0, 0.25 * scale_f, 0.0) + fwd * (0.22 * scale_f) + right * (sx * scale_f),
			Vector3(0.068 * scale_f, 0.068 * scale_f, 0.045 * scale_f), _candle_mat, rot)
	_box(pos + Vector3(0.0, 0.13 * scale_f, 0.0) + fwd * (0.22 * scale_f),
		Vector3(0.18 * scale_f, 0.055 * scale_f, 0.045 * scale_f), _candle_mat, rot)
	_box(pos + Vector3(0.0, 0.19 * scale_f, 0.0) + fwd * (0.23 * scale_f),
		Vector3(0.045 * scale_f, 0.045 * scale_f, 0.04 * scale_f), _candle_mat, rot)


func _candy_bag(pos: Vector3, yaw := 0.0, pail_hex := "#e87a24") -> void:
	var sack := _mat("#b8956a", 0.92)
	var pail := _mat(pail_hex, 0.72)
	var rot := Vector3(0.0, yaw, 0.0)
	var rad := deg_to_rad(yaw)
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	# Tipped paper trick-or-treat bag + spilled candy wrappers.
	_box(pos + Vector3(0.0, 0.12, 0.0), Vector3(0.32, 0.22, 0.42), sack, Vector3(12.0, yaw, 8.0))
	_tube(pos + right * 0.34 + Vector3(0.0, 0.14, 0.0), 0.15, 0.26, pail, 1.05, rot, 7)
	var candies := ["#f25c78", "#ffcf48", "#5ad9c4", "#b774e8"]
	for i in 4:
		var cpos := pos + fwd * (0.30 + float(i) * 0.09) + right * (float(i % 2) * 0.22 - 0.11)
		_box(cpos + Vector3(0.0, 0.03, 0.0), Vector3(0.09, 0.04, 0.05), _mat(candies[i], 0.55), Vector3(0.0, yaw + float(i) * 35.0, 0.0))


func _sagging_wire(a: Vector3, b: Vector3, sag := 0.65, thickness := 0.038, segs := 6) -> void:
	var n := maxi(3, segs / 2) if _web else segs
	var wire_mat := _mat("#1b2128", 0.75)
	var prev := a
	for i in range(1, n + 1):
		var t := float(i) / float(n)
		var p := a.lerp(b, t)
		p.y -= 4.0 * sag * t * (1.0 - t)
		_beam(prev, p, thickness, wire_mat)
		prev = p


func _utility_pole(pos: Vector3, height := 7.6, yaw := 0.0, with_transformer := false) -> void:
	var wood := _mat("#544237", 0.92)
	var dark := _mat("#2a343b", 0.65)
	var ceramic := _mat("#c8d6d8", 0.45)
	_tube(pos + Vector3(0.0, height * 0.5, 0.0), 0.17, height, wood, 0.72, Vector3.ZERO, 6)
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var rot := Vector3(0.0, yaw, 0.0)
	_box(pos + Vector3(0.0, height - 0.55, 0.0), Vector3(2.1, 0.15, 0.15), wood, rot)
	_box(pos + Vector3(0.0, height - 1.15, 0.0), Vector3(1.5, 0.12, 0.12), wood, rot)
	for sx: float in [-0.88, 0.0, 0.88]:
		_tube(pos + Vector3(0.0, height - 0.40, 0.0) + right * sx, 0.06, 0.18, ceramic, 0.7, Vector3.ZERO, 5)
	if with_transformer:
		_tube(pos + Vector3(0.0, height - 2.15, 0.0) + right * 0.42, 0.34, 0.92, dark, 1.0, Vector3.ZERO, 7)


func _bunting_span(a: Vector3, b: Vector3, sag := 0.45, flags := 10, hex_a := "#e87a24", hex_b := "#6e3f8c", bulbs := false) -> void:
	var count := maxi(4, flags / 2) if _web else flags
	_sagging_wire(a, b, sag, 0.024, maxi(4, count / 2))
	var mat_a := _mat(hex_a, 0.82)
	var mat_b := _mat(hex_b, 0.82)
	var bulb_mat := _mat("#ffbe5c", 0.3, 0.0, 1.8)
	var dir := (b - a)
	dir.y = 0.0
	var yaw := rad_to_deg(atan2(dir.x, dir.z)) + 90.0
	for i in range(1, count):
		var t := float(i) / float(count)
		var p := a.lerp(b, t)
		p.y -= 4.0 * sag * t * (1.0 - t)
		_box(p + Vector3(0.0, -0.18, 0.0), Vector3(0.24, 0.28, 0.03), mat_a if i % 2 == 0 else mat_b, Vector3(0.0, yaw, 0.0))
		if bulbs and i % 2 == 0:
			_box(p + Vector3(0.0, -0.06, 0.0), Vector3(0.09, 0.11, 0.09), bulb_mat)


func _string_lights(a: Vector3, b: Vector3, sag := 0.35, count := 8, color_hex := "#ffbe58") -> void:
	var n := maxi(4, count / 2) if _web else count
	_sagging_wire(a, b, sag, 0.022, maxi(3, n / 2))
	var bulb := _mat(color_hex, 0.3, 0.0, 1.85)
	for i in range(1, n):
		var t := float(i) / float(n)
		var p := a.lerp(b, t)
		p.y -= 4.0 * sag * t * (1.0 - t)
		_box(p + Vector3(0.0, -0.07, 0.0), Vector3(0.11, 0.14, 0.11), bulb)


func _sandbag_stack(pos: Vector3, yaw := 0.0, length_bags := 3, rows := 2) -> void:
	var bag := _mat("#9c8a6c", 0.95)
	var bag_dark := _mat("#847357", 0.95)
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	for r in rows:
		var count := length_bags - (r % 2)
		for i in count:
			var offset := (float(i) - float(count - 1) * 0.5) * 0.58
			var p := pos + right * offset + Vector3(0.0, 0.12 + float(r) * 0.21, 0.0)
			_box(p, Vector3(0.56, 0.22, 0.34), bag if (i + r) % 2 == 0 else bag_dark, Vector3(0.0, yaw + float((i * 7 + r * 3) % 9 - 4), 0.0))


func _hazard_barricade(pos: Vector3, yaw := 0.0) -> void:
	var dark := _mat("#262b30", 0.78)
	var yellow := _mat("#ebb834", 0.72)
	var wood := _mat("#7c6248", 0.88)
	var rot := Vector3(0.0, yaw, 0.0)
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	for sx: float in [-0.72, 0.72]:
		_box(pos + right * sx + fwd * 0.18 + Vector3(0.0, 0.46, 0.0), Vector3(0.09, 0.96, 0.09), wood, Vector3(-16.0, yaw, 0.0))
		_box(pos + right * sx - fwd * 0.18 + Vector3(0.0, 0.46, 0.0), Vector3(0.09, 0.96, 0.09), wood, Vector3(16.0, yaw, 0.0))
	_box(pos + Vector3(0.0, 0.76, 0.0), Vector3(1.85, 0.26, 0.10), yellow, rot)
	for i in 4:
		_box(pos + right * (-0.56 + float(i) * 0.38) + Vector3(0.0, 0.76, 0.0), Vector3(0.16, 0.27, 0.115), dark, Vector3(0.0, yaw, 22.0))
	# Blinking amber flasher beacon mounted on top!
	_box(pos + Vector3(0.0, 0.96, 0.0), Vector3(0.14, 0.14, 0.12), dark, rot)
	_box(pos + Vector3(0.0, 1.09, 0.0), Vector3(0.16, 0.16, 0.12), _hazard_mat, rot)


func _hazard_tape(a: Vector3, b: Vector3, sag := 0.18) -> void:
	var yellow := _mat("#f2c830", 0.65)
	var dark := _mat("#1c2024", 0.75)
	var segs := 5 if _web else 8
	var prev := a
	for i in range(1, segs + 1):
		var t := float(i) / float(segs)
		var p := a.lerp(b, t)
		p.y -= 4.0 * sag * t * (1.0 - t)
		var d := p - prev
		var mid := (prev + p) * 0.5
		var yaw := rad_to_deg(atan2(d.x, d.z)) + 90.0
		_box(mid, Vector3(d.length() + 0.02, 0.085, 0.014), yellow if i % 2 == 0 else dark, Vector3(0.0, yaw, 0.0))
		prev = p


func _abandoned_bike(pos: Vector3, yaw := 0.0, frame_hex := "#c9444c", fallen := false) -> void:
	var tire := _mat("#1f2328", 0.85)
	var frame := _mat(frame_hex, 0.55)
	var chrome := _mat("#b5c6ca", 0.35, 0.6)
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var up := Vector3.UP
	var tilt := Vector3(0.0, yaw, 74.0 if fallen else 12.0)
	var base := pos + Vector3(0.0, 0.14 if fallen else 0.34, 0.0)
	var rot_basis := Basis.from_euler(tilt * PI / 180.0)
	for wx: float in [-0.48, 0.48]:
		var wp := base + rot_basis * Vector3(wx, 0.0, 0.0)
		_tube(wp, 0.30, 0.07, tire, 1.0, tilt + Vector3(90.0, 0.0, 0.0), 8)
		_tube(wp, 0.16, 0.08, chrome, 1.0, tilt + Vector3(90.0, 0.0, 0.0), 6)
	_box(base + rot_basis * Vector3(0.0, 0.24, 0.0), Vector3(0.86, 0.07, 0.06), frame, tilt)
	_box(base + rot_basis * Vector3(-0.18, 0.18, 0.0), Vector3(0.07, 0.54, 0.06), frame, tilt + Vector3(0.0, 0.0, 14.0))
	_box(base + rot_basis * Vector3(0.38, 0.28, 0.0), Vector3(0.07, 0.66, 0.06), frame, tilt + Vector3(0.0, 0.0, -14.0))
	_box(base + rot_basis * Vector3(0.32, 0.58, 0.0), Vector3(0.06, 0.06, 0.54), chrome, tilt)
	_box(base + rot_basis * Vector3(-0.24, 0.46, 0.0), Vector3(0.24, 0.07, 0.14), tire, tilt)
	var _unused := right + up


func _newspaper(pos: Vector3, yaw := 0.0) -> void:
	var paper := _mat("#dcd3be", 0.92)
	var ink := _mat("#2b323a", 0.90)
	_box(pos + Vector3(0.0, 0.015, 0.0), Vector3(0.42, 0.016, 0.32), paper, Vector3(0.0, yaw, 0.0))
	_box(pos + Vector3(0.0, 0.025, 0.0), Vector3(0.34, 0.008, 0.08), ink, Vector3(0.0, yaw, 0.0))


func _oil_sheen(pos: Vector3, rx := 1.15, rz := 0.85, yaw := 0.0) -> void:
	# Dark wet-asphalt oil slick sheen with subtle petrol teal/violet tint.
	var outer := _mat("#1b2530", 0.18, 0.45)
	var inner := _mat("#2d243b", 0.14, 0.55)
	_tube(pos + Vector3(0.0, 0.012, 0.0), rx, 0.014, outer, 1.0, Vector3(0.0, yaw, 0.0), 8)
	_tube(pos + Vector3(0.0, 0.017, 0.0), rz * 0.68, 0.012, inner, 1.0, Vector3(0.0, yaw + 25.0, 0.0), 7)


func _leaf_cluster(pos: Vector3, count := 6, seed_val := 1) -> void:
	var n := maxi(2, count / 2) if _web else count
	var colors := ["#c95d28", "#df9436", "#a83d2e", "#b87432"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 7919 + 1987
	for i in n:
		var ox := rng.randf_range(-1.15, 1.15)
		var oz := rng.randf_range(-1.15, 1.15)
		var sz := rng.randf_range(0.18, 0.34)
		_box(pos + Vector3(ox, 0.014, oz), Vector3(sz, 0.016, sz * 0.72), _mat(colors[i % colors.size()], 0.90), Vector3(0.0, rng.randf_range(0.0, 180.0), 0.0))


func _cargo_clutter(pos: Vector3, yaw := 0.0, maritime := true) -> void:
	var wood := _mat("#a8744e", 0.88)
	var drum_a := _mat("#3c6475" if maritime else "#46585e", 0.55)
	var drum_b := _mat("#9c4f3d", 0.65)
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	_box(pos + Vector3(0.0, 0.34, 0.0), Vector3(0.86, 0.68, 0.68), wood, Vector3(0.0, yaw, 0.0))
	_box(pos + right * 0.08 + Vector3(0.0, 0.90, 0.0), Vector3(0.64, 0.44, 0.56), wood, Vector3(0.0, yaw + 14.0, 0.0))
	_tube(pos + right * 0.82 + Vector3(0.0, 0.46, 0.0), 0.28, 0.92, drum_a, 1.0, Vector3.ZERO, 7)
	_tube(pos + right * 0.45 + fwd * 0.55 + Vector3(0.0, 0.46, 0.0), 0.28, 0.92, drum_b, 1.0, Vector3.ZERO, 7)


func _fishing_net(pos: Vector3, yaw := 0.0, width := 2.4) -> void:
	var net := _mat("#466457", 0.94)
	var cork := _mat("#d8aa72", 0.88)
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	_box(pos + Vector3(0.0, 0.14, 0.0), Vector3(width, 0.26, 1.05), net, Vector3(4.0, yaw, -3.0))
	_box(pos + fwd * 0.48 + Vector3(0.0, -0.36, 0.0), Vector3(width * 0.86, 0.92, 0.14), net, Vector3(12.0, yaw, 0.0))
	for i in 5:
		var t := (float(i) / 4.0 - 0.5) * (width * 0.82)
		_tube(pos + right * t + fwd * 0.42 + Vector3(0.0, 0.24, 0.0), 0.08, 0.12, cork, 1.0, Vector3(0.0, yaw, 90.0), 6)


func _life_ring(pos: Vector3, yaw := 0.0) -> void:
	var orange := _mat("#e85d35", 0.65)
	var white := _mat("#f0e7d4", 0.72)
	var rot := Vector3(90.0, yaw, 0.0)
	_tube(pos, 0.34, 0.10, orange, 1.0, rot, 8)
	_tube(pos, 0.18, 0.12, white, 1.0, rot, 7)


func _mooring_piling(pos: Vector3, top_y := 1.15) -> void:
	var timber := _mat("#473b35", 0.94)
	var rope := _mat("#c4a574", 0.92)
	var base_y := -2.15
	var h := top_y - base_y
	_tube(Vector3(pos.x, base_y + h * 0.5, pos.z), 0.24, h, timber, 0.92, Vector3.ZERO, 7)
	_tube(Vector3(pos.x, top_y - 0.35, pos.z), 0.28, 0.26, rope, 1.0, Vector3.ZERO, 7)


func _crt_standalone(pos: Vector3, yaw := 0.0, scale_f := 1.0) -> void:
	var case_mat := _mat("#3f332c", 0.75)
	var bezel := _mat("#1c2228", 0.65)
	var rad := deg_to_rad(yaw)
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	var rot := Vector3(0.0, yaw, 0.0)
	_box(pos + Vector3(0.0, 0.28 * scale_f, 0.0), Vector3(0.68 * scale_f, 0.54 * scale_f, 0.52 * scale_f), case_mat, rot)
	_box(pos + Vector3(0.0, 0.28 * scale_f, 0.0) + fwd * (0.26 * scale_f), Vector3(0.56 * scale_f, 0.42 * scale_f, 0.04 * scale_f), bezel, rot)
	_box(pos + Vector3(0.0, 0.28 * scale_f, 0.0) + fwd * (0.28 * scale_f), Vector3(0.46 * scale_f, 0.34 * scale_f, 0.03 * scale_f), _crt_mat, rot)


func _shepherd_lantern(pos: Vector3, yaw := 0.0) -> void:
	var iron := _mat("#22262e", 0.68)
	var rad := deg_to_rad(yaw)
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	_tube(pos + Vector3(0.0, 1.15, 0.0), 0.045, 2.3, iron, 0.85, Vector3.ZERO, 5)
	_beam(pos + Vector3(0.0, 2.25, 0.0), pos + Vector3(0.0, 2.42, 0.0) + fwd * 0.42, 0.05, iron)
	var lp := pos + Vector3(0.0, 2.12, 0.0) + fwd * 0.42
	_box(lp + Vector3(0.0, 0.16, 0.0), Vector3(0.28, 0.06, 0.28), iron)
	_box(lp, Vector3(0.18, 0.24, 0.18), _candle_mat)
	_box(lp + Vector3(0.0, -0.15, 0.0), Vector3(0.24, 0.05, 0.24), iron)


func _grave_candles(pos: Vector3, yaw := 0.0) -> void:
	var wax := _mat("#e6dcc6", 0.85)
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	for spec: Array in [[0.0, 0.0, 0.26], [0.16, 0.08, 0.18], [-0.14, 0.10, 0.21]]:
		var p: Vector3 = pos + right * float(spec[0]) + fwd * float(spec[1])
		var h: float = float(spec[2])
		_tube(p + Vector3(0.0, h * 0.5, 0.0), 0.05, h, wax, 0.92, Vector3.ZERO, 6)
		_tube(p + Vector3(0.0, h + 0.05, 0.0), 0.032, 0.09, _candle_mat, 0.25, Vector3.ZERO, 5)


func _iron_archway(pos: Vector3, width := 7.6, height := 4.4, yaw := 0.0) -> void:
	var iron := _mat("#232832", 0.65)
	var rad := deg_to_rad(yaw)
	var right := Vector3(cos(rad), 0.0, -sin(rad))
	var hw := width * 0.5
	for side: float in [-1.0, 1.0]:
		var base := pos + right * (side * hw)
		_box(base + Vector3(0.0, height * 0.5, 0.0), Vector3(0.18, height, 0.18), iron, Vector3(0.0, yaw, 0.0))
		# Hanging lantern suspended under each arch shoulder (high clearance).
		var lp := pos + right * (side * (hw - 0.55)) + Vector3(0.0, height - 0.45, 0.0)
		_box(lp + Vector3(0.0, 0.16, 0.0), Vector3(0.28, 0.06, 0.28), iron)
		_box(lp, Vector3(0.20, 0.28, 0.20), _candle_mat)
		_box(lp + Vector3(0.0, -0.16, 0.0), Vector3(0.24, 0.05, 0.24), iron)
	# Double arched top iron ribs with scrollwork finials.
	var segs := 6
	var prev := pos - right * hw + Vector3(0.0, height, 0.0)
	for i in range(1, segs + 1):
		var t := float(i) / float(segs)
		var x := lerpf(-hw, hw, t)
		var arch_y := height + sin(t * PI) * 1.15
		var cur := pos + right * x + Vector3(0.0, arch_y, 0.0)
		_beam(prev, cur, 0.11, iron)
		_beam(prev - Vector3.UP * 0.34, cur - Vector3.UP * 0.34, 0.07, iron)
		_box((prev + cur) * 0.5 - Vector3.UP * 0.17, Vector3(0.06, 0.34, 0.06), iron)
		prev = cur
	# Central wrought-iron cross finial crowning the cemetery gate.
	var apex := pos + Vector3(0.0, height + 1.55, 0.0)
	_box(apex, Vector3(0.10, 0.95, 0.10), iron, Vector3(0.0, yaw, 0.0))
	_box(apex + Vector3(0.0, 0.18, 0.0), Vector3(0.54, 0.09, 0.09), iron, Vector3(0.0, yaw, 0.0))


func _gas_price_pylon(pos: Vector3, yaw := 0.0) -> void:
	var post := _mat("#3c4a52", 0.65)
	var body := _mat("#d8cdb5", 0.72)
	var red := _mat("#c84448", 0.65)
	var led := _mat("#ff6248", 0.3, 0.0, 1.9)
	var rot := Vector3(0.0, yaw, 0.0)
	var rad := deg_to_rad(yaw)
	var fwd := Vector3(sin(rad), 0.0, cos(rad))
	_box(pos + Vector3(0.0, 2.1, 0.0), Vector3(0.26, 4.2, 0.26), post, rot)
	_box(pos + Vector3(0.0, 3.65, 0.0), Vector3(1.85, 2.25, 0.34), body, rot)
	_box(pos + Vector3(0.0, 4.55, 0.0), Vector3(1.94, 0.52, 0.38), red, rot)
	for side: float in [-1.0, 1.0]:
		for row in 3:
			var ry := 3.92 - float(row) * 0.44
			_box(pos + Vector3(0.0, ry, 0.0) + fwd * (side * 0.18), Vector3(1.48, 0.28, 0.04), _mat("#1b2126"), rot)
			_box(pos + Vector3(0.0, ry, 0.0) + fwd * (side * 0.21), Vector3(0.95, 0.16, 0.02), led, rot)


# ==============================================================================
# DISTRICT 1: PINECREST (Main Street, Houses, Gas Station, Town Square)
# ==============================================================================

func _dress_pinecrest() -> void:
	preload("res://props/story/pinecrest_story.gd").install(get_parent() as Node3D)
	# 1. Overhead 1987 power lines along Main Street & down Pinecrest Lane.
	var poles: Array[Vector3] = [
		Vector3(-56.0, 0.0, -8.8),
		Vector3(-34.0, 0.0, -8.8),
		Vector3(-12.0, 0.0, -8.8),
		Vector3(12.0, 0.0, -8.8),
		Vector3(34.0, 0.0, -8.8),
		Vector3(56.0, 0.0, -8.8),
	]
	for i in poles.size():
		_utility_pole(poles[i], 7.8, 90.0, i == 1 or i == 4)
		if i > 0:
			var a := poles[i - 1]
			var b := poles[i]
			for dz: float in [-0.82, 0.0, 0.82]:
				_sagging_wire(a + Vector3(0.0, 7.35, dz), b + Vector3(0.0, 7.35, dz), 0.72, 0.036, 7)
	# Cross-street overhead service drops anchored into storefront roofs & gas canopy (high y > 5.0m).
	_sagging_wire(Vector3(-34.0, 7.35, -8.0), Vector3(-38.0, 5.9, 10.6), 0.58, 0.032, 6)
	_sagging_wire(Vector3(-12.0, 7.35, -8.0), Vector3(-18.0, 5.8, 10.6), 0.55, 0.032, 6)
	_sagging_wire(Vector3(12.0, 7.35, -8.0), Vector3(9.0, 5.9, 10.6), 0.55, 0.032, 6)
	_sagging_wire(Vector3(34.0, 7.35, -8.0), Vector3(40.2, 5.05, 16.2), 0.62, 0.032, 6)
	# Pinecrest Lane residential power feed.
	_utility_pole(Vector3(-10.5, 0.0, -26.0), 7.5, 0.0, false)
	_utility_pole(Vector3(-10.5, 0.0, -44.0), 7.5, 0.0, true)
	_sagging_wire(Vector3(-12.0, 7.35, -8.8), Vector3(-10.5, 7.0, -26.0), 0.65, 0.034, 6)
	_sagging_wire(Vector3(-10.5, 7.0, -26.0), Vector3(-10.5, 7.0, -44.0), 0.65, 0.034, 6)
	_sagging_wire(Vector3(-10.5, 7.0, -44.0), Vector3(0.0, 6.2, -55.0), 0.55, 0.030, 5)
	_sagging_wire(Vector3(-10.5, 7.0, -44.0), Vector3(-18.0, 6.0, -39.0), 0.50, 0.030, 5)

	# 2. Halloween 1987 street bunting & Town Square / Gas Station garlands.
	# Strung cleanly along the front awning fascia (z = 7.45) so flags hang clear of the awning roof.
	_bunting_span(Vector3(-42.5, 3.18, 7.45), Vector3(-13.5, 3.18, 7.45), 0.28, 16, "#e87822", "#7c4696", true)
	_bunting_span(Vector3(-5.5, 3.18, 7.45), Vector3(23.5, 3.18, 7.45), 0.28, 16, "#e87822", "#7c4696", true)
	# Gas Station festive orange/white pennant lines.
	_bunting_span(Vector3(40.5, 4.9, 16.2), Vector3(57.5, 4.9, 16.2), 0.40, 10, "#e87822", "#f0e8d6", false)
	_bunting_span(Vector3(40.5, 4.9, 16.2), Vector3(40.5, 4.9, 27.8), 0.35, 8, "#e87822", "#f0e8d6", false)
	_bunting_span(Vector3(57.5, 4.9, 27.8), Vector3(56.5, 5.2, 34.0), 0.30, 6, "#e87822", "#f0e8d6", false)
	# Town Square Gazebo glowing Halloween string lights around the perimeter eaves!
	var gz := Vector3(-53.0, 3.35, 28.0)
	var gr := 4.45
	for i in 6:
		var a0 := float(i) * TAU / 6.0
		var a1 := float(i + 1) * TAU / 6.0
		var p0 := gz + Vector3(cos(a0) * gr, 0.0, sin(a0) * gr)
		var p1 := gz + Vector3(cos(a1) * gr, 0.0, sin(a1) * gr)
		_string_lights(p0, p1, 0.28, 5, "#ffb44d" if i % 2 == 0 else "#ff8440")
	_string_lights(Vector3(-49.2, 3.35, 25.5), Vector3(-48.0, 3.85, 22.0), 0.25, 4, "#ffb44d")

	# 3. Carved flickering jack-o'-lanterns along Main Street, Houses, Town Square & Gas Station!
	var pumpkins := [
		# Storefront entrances (facing -Z toward Main Street)
		[Vector3(-39.4, 0.055, 8.7), 0.95, 195.0],
		[Vector3(-36.6, 0.055, 8.7), 0.78, 165.0],
		[Vector3(-29.7, 0.055, 8.7), 0.90, 185.0],
		[Vector3(-26.3, 0.055, 8.7), 0.80, 170.0],
		[Vector3(-15.5, 0.055, 8.7), 0.88, 180.0],
		[Vector3(-3.3, 0.055, 8.7), 1.00, 192.0],
		[Vector3(1.8, 0.055, 8.7), 0.82, 168.0],
		[Vector3(10.6, 0.055, 8.7), 0.92, 178.0],
		[Vector3(17.5, 0.055, 8.7), 0.96, 186.0],
		# Town Square fountain rim (y = 0.70) & gazebo edge
		[Vector3(-50.2, 0.70, 15.0), 0.95, 90.0],
		[Vector3(-53.0, 0.70, 12.2), 0.88, 180.0],
		[Vector3(-55.8, 0.70, 15.0), 0.84, -90.0],
		[Vector3(-49.2, 0.10, 24.5), 0.96, 45.0],
		[Vector3(-56.8, 0.10, 24.5), 0.85, -45.0],
		# Gas Station kiosk & canopy pillar
		[Vector3(55.4, 0.08, 34.0), 0.95, -90.0],
		[Vector3(41.8, 0.08, 17.5), 0.88, -135.0],
		# Residential Cul-de-Sac & Lane houses
		[Vector3(-17.8, 0.04, -37.2), 0.95, 90.0],
		[Vector3(-12.6, 0.04, -51.4), 0.92, 45.0],
		[Vector3(-1.4, 0.04, -54.0), 1.02, 10.0],
		[Vector3(1.5, 0.04, -54.0), 0.82, -14.0],
		[Vector3(12.2, 0.04, -51.0), 0.94, -45.0],
		[Vector3(17.5, 0.04, -37.5), 0.90, -90.0],
		[Vector3(-12.6, 0.04, -18.2), 0.95, 90.0],
		[Vector3(12.6, 0.04, -19.8), 0.92, -90.0],
		[Vector3(34.5, 0.04, -12.6), 0.95, 0.0],
		[Vector3(51.2, 0.04, -12.6), 0.90, 8.0],
	]
	for p: Array in pumpkins:
		_jack_o_lantern(p[0], p[1], p[2])

	# 4. Trick-or-treat bags, spilled candy, & abandoned bicycles.
	_candy_bag(Vector3(-25.0, 0.055, 6.6), 32.0, "#eb7a24")
	_candy_bag(Vector3(-19.5, 0.06, 2.8), -45.0, "#8c4ec4")
	_candy_bag(Vector3(3.2, 0.055, 6.4), 115.0, "#eb7a24")
	_candy_bag(Vector3(-48.0, 0.10, 21.0), -20.0, "#e6a632")
	_candy_bag(Vector3(-5.2, 0.04, -27.5), 68.0, "#eb7a24")
	_abandoned_bike(Vector3(-34.2, 0.055, 7.6), 28.0, "#c84448", true)
	_abandoned_bike(Vector3(13.6, 0.055, 8.2), -82.0, "#4ea2b8", false)
	_abandoned_bike(Vector3(-8.4, 0.04, -44.2), 54.0, "#d8a244", true)

	# 5. Emergency quarantine barricades, sandbags, hazard tape & gas price pylon.
	_gas_price_pylon(Vector3(37.5, 0.05, 11.2), -20.0)
	_sandbag_stack(Vector3(-58.2, 0.06, -4.0), 90.0, 3, 2)
	_sandbag_stack(Vector3(58.2, 0.06, -4.0), 90.0, 3, 2)
	_sandbag_stack(Vector3(39.0, 0.08, 15.8), 15.0, 3, 2)
	_sandbag_stack(Vector3(-5.8, 0.04, -26.2), 35.0, 3, 2)
	_hazard_barricade(Vector3(-57.5, 0.06, 5.2), 78.0)
	_hazard_barricade(Vector3(57.5, 0.06, 5.2), -78.0)
	_hazard_barricade(Vector3(-6.2, 0.04, -24.5), 22.0)
	_hazard_barricade(Vector3(36.2, 0.08, 17.5), 88.0)
	_hazard_tape(Vector3(-57.5, 0.82, 4.4), Vector3(-58.2, 0.82, -2.5), 0.22)
	_hazard_tape(Vector3(57.5, 0.82, 4.4), Vector3(58.2, 0.82, -2.5), 0.22)
	_hazard_tape(Vector3(36.2, 0.82, 16.8), Vector3(39.0, 0.82, 15.8), 0.16)

	# 6. Storefront corner crates & alley clutter (tucked tightly against walls).
	_cargo_clutter(Vector3(-42.2, 0.055, 9.6), 8.0, false)
	_cargo_clutter(Vector3(-8.4, 0.055, 10.6), -12.0, false)
	_cargo_clutter(Vector3(23.5, 0.055, 9.6), 16.0, false)
	_cargo_clutter(Vector3(56.2, 0.08, 39.2), -90.0, false)

	# 7. Wet-street oil sheen, newspapers & drifted autumn leaves.
	for slick in [
		[Vector3(-22.5, 0.06, 2.8), 1.4, 1.0, 22.0],
		[Vector3(14.5, 0.06, -0.4), 1.3, 0.9, -15.0],
		[Vector3(44.0, 0.06, 2.6), 1.2, 0.85, 40.0],
		[Vector3(47.0, 0.08, 22.5), 1.5, 1.1, 10.0],
		[Vector3(-2.5, 0.04, -32.2), 1.35, 0.95, -28.0],
	]:
		_oil_sheen(slick[0], slick[1], slick[2], slick[3])

	for paper in [
		[Vector3(-32.0, 0.055, 5.4), 24.0],
		[Vector3(-14.5, 0.06, 3.6), -40.0],
		[Vector3(2.8, 0.055, 5.6), 65.0],
		[Vector3(16.2, 0.055, -5.6), 18.0],
		[Vector3(-48.5, 0.10, 19.2), 112.0],
		[Vector3(42.5, 0.08, 20.5), -30.0],
		[Vector3(-1.5, 0.04, -22.0), 48.0],
	]:
		_newspaper(paper[0], paper[1])

	var leaf_spots := [
		Vector3(-36.0, 0.055, 5.2), Vector3(-20.0, 0.055, 5.1), Vector3(-4.0, 0.055, 5.2),
		Vector3(12.0, 0.055, 5.2), Vector3(28.0, 0.055, 5.1), Vector3(-30.0, 0.055, -5.1),
		Vector3(-6.0, 0.055, -5.1), Vector3(22.0, 0.055, -5.2), Vector3(-50.5, 0.10, 18.5),
		Vector3(-55.5, 0.10, 22.0), Vector3(-49.0, 0.10, 31.0), Vector3(-10.0, 0.04, -24.0),
		Vector3(10.0, 0.04, -28.0), Vector3(-6.0, 0.04, -46.0), Vector3(8.0, 0.04, -48.0),
	]
	for idx in leaf_spots.size():
		_leaf_cluster(leaf_spots[idx], 7, idx + 10)


# ==============================================================================
# DISTRICT 2: HARBOR POINT (Canneries, Signal Walk, Tidal Basin, Outer Wharf)
# ==============================================================================

func _dress_harbor() -> void:
	# 1. Overhead dockyard power cables spanning canneries, Signal Walk, Lift Bridge & wharf poles.
	_utility_pole(Vector3(-50.0, 0.0, -30.0), 8.2, 0.0, true)
	_utility_pole(Vector3(-20.0, 0.0, -30.0), 8.2, 0.0, false)
	_utility_pole(Vector3(18.0, 0.0, -30.0), 8.2, 0.0, true)
	_utility_pole(Vector3(52.0, 0.0, -30.0), 8.2, 0.0, false)
	for pair in [
		[Vector3(-50.0, 7.6, -30.0), Vector3(-20.0, 7.6, -30.0)],
		[Vector3(-20.0, 7.6, -30.0), Vector3(18.0, 7.6, -30.0)],
		[Vector3(18.0, 7.6, -30.0), Vector3(52.0, 7.6, -30.0)],
		# Feeder drops into cannery roofs & down toward Signal Walk / Lift Bridge
		[Vector3(-20.0, 7.6, -30.0), Vector3(-14.0, 8.4, -39.0)],
		[Vector3(18.0, 7.6, -30.0), Vector3(14.0, 8.4, -39.0)],
		[Vector3(-20.0, 7.6, -30.0), Vector3(-34.0, 3.6, 4.4)],
		[Vector3(18.0, 7.6, -30.0), Vector3(12.7, 5.9, -2.2)],
		[Vector3(12.7, 5.9, 2.2), Vector3(3.75, 6.2, 12.6)],
		[Vector3(3.75, 6.2, 18.1), Vector3(6.5, 3.5, 21.0)],
		[Vector3(6.0, 5.1, 59.0), Vector3(43.0, 5.1, 60.0)],
		[Vector3(43.0, 5.1, 60.0), Vector3(60.0, 5.1, 30.0)],
		[Vector3(60.0, 5.1, 30.0), Vector3(56.0, 4.5, 9.8)],
	]:
		_sagging_wire(pair[0], pair[1], 0.85, 0.042, 7)

	# 2. Warm work-light string garlands under the covered halls, Cannery apron & Bait Shop!
	_string_lights(Vector3(-14.5, 4.55, -33.4), Vector3(12.5, 4.55, -33.4), 0.42, 12, "#ffd074")
	_string_lights(Vector3(-48.5, 4.55, -33.4), Vector3(-21.5, 4.55, -33.4), 0.42, 10, "#ffd074")
	_string_lights(Vector3(25.5, 4.55, -33.4), Vector3(52.5, 4.55, -33.4), 0.42, 10, "#ffd074")
	for hall in [
		[Vector3(0.0, 3.15, 24.9), Vector2(13.4, 7.8)],     # FishExchange
		[Vector3(24.0, 3.15, 44.0), Vector2(13.4, 11.2)],   # IceMarket
		[Vector3(-34.0, 3.15, 20.0), Vector2(5.0, 9.0)],    # RescueBay
		[Vector3(-52.0, 3.15, 47.0), Vector2(5.7, 8.8)],    # NetLoft
		[Vector3(47.0, 3.15, 29.0), Vector2(6.4, 6.8)],     # CustomsShed
		[Vector3(-38.0, 3.15, 4.4), Vector2(9.4, 7.4)],     # HarborPatrol
	]:
		var c: Vector3 = hall[0]
		var s: Vector2 = hall[1]
		_string_lights(c + Vector3(-s.x * 0.48, 0.0, s.y * 0.48), c + Vector3(s.x * 0.48, 0.0, s.y * 0.48), 0.25, 6, "#ffd27a")
		_string_lights(c + Vector3(-s.x * 0.48, 0.0, -s.y * 0.48), c + Vector3(s.x * 0.48, 0.0, -s.y * 0.48), 0.25, 6, "#ffd27a")
	_bunting_span(Vector3(51.5, 3.05, 11.2), Vector3(60.5, 3.05, 11.2), 0.26, 8, "#e87822", "#52b8b8", true)

	# 3. Weathered wooden dock pilings rising out of the tidal water along piers & basin edges.
	var pilings := [
		Vector3(-48.4, 0.0, 20.0), Vector3(-48.4, 0.0, 25.0), Vector3(-48.4, 0.0, 42.0),
		Vector3(-55.6, 0.0, 20.0), Vector3(-55.6, 0.0, 36.0),
		Vector3(-37.4, 0.0, 18.0), Vector3(-30.6, 0.0, 18.0), Vector3(-30.6, 0.0, 28.0),
		Vector3(-12.5, 0.0, 21.3), Vector3(-2.5, 0.0, 31.8), Vector3(13.5, 0.0, 21.5),
		Vector3(24.0, 0.0, 21.4), Vector3(38.0, 0.0, 21.4), Vector3(43.0, 0.0, 16.0),
	]
	for p: Vector3 in pilings:
		_mooring_piling(p, 1.05 + fmod(absf(p.x * 0.13 + p.z * 0.07), 0.45))

	# 4. Draped fishing nets, life preserver rings & maritime cargo clutter.
	_fishing_net(Vector3(-49.2, 0.04, 43.0), 90.0, 2.8)
	_fishing_net(Vector3(-54.6, 0.04, 34.0), -90.0, 2.4)
	_fishing_net(Vector3(-10.5, 0.04, 23.0), 180.0, 2.6)
	_fishing_net(Vector3(-7.0, 0.04, 29.5), 180.0, 2.6)
	_fishing_net(Vector3(10.5, 0.04, 21.5), 0.0, 2.4)
	_fishing_net(Vector3(-24.0, 0.04, 26.8), 180.0, 2.5)
	_fishing_net(Vector3(26.0, 0.04, 27.0), 180.0, 2.4)

	for ring in [
		[Vector3(-6.6, 1.55, 28.9), 0.0],
		[Vector3(6.6, 1.55, 20.9), 180.0],
		[Vector3(-31.5, 1.55, 24.4), 0.0],
		[Vector3(-49.2, 1.55, 51.3), 0.0],
		[Vector3(43.8, 1.55, 32.3), 0.0],
		[Vector3(51.4, 1.65, 12.8), 0.0],
	]:
		_life_ring(ring[0], ring[1])

	for cargo in [
		[Vector3(-48.5, 0.0, -35.8), 15.0],
		[Vector3(-13.5, 0.0, -35.5), -10.0],
		[Vector3(5.2, 0.0, -35.2), 18.0],
		[Vector3(25.5, 0.0, -35.8), 22.0],
		[Vector3(-41.5, 0.0, 8.2), 45.0],
		[Vector3(52.5, 0.0, 9.8), -15.0],
		[Vector3(37.5, 0.0, 35.8), -28.0],
		[Vector3(17.5, 0.0, 48.5), 30.0],
		[Vector3(48.5, 0.0, 56.5), -20.0],
		[Vector3(-10.2, 0.0, 52.5), 12.0],
	]:
		_cargo_clutter(cargo[0], cargo[1], true)

	# 5. CRT weather-forecast monitors at Bait & Tackle and Bridge Tender booth.
	_crt_standalone(Vector3(55.0, 0.65, 9.65), 0.0, 0.95)
	_crt_standalone(Vector3(9.0, 1.72, 16.0), 0.0, 0.85)

	# 6. Halloween 1987 Harbor touches (jack-o'-lanterns, sandbags, hazard barricades, oil sheen).
	for p in [
		[Vector3(-34.0, 0.0, 8.0), 0.95, 15.0],
		[Vector3(-42.0, 0.0, 8.0), 0.84, -20.0],
		[Vector3(52.8, 0.0, 12.2), 1.00, -18.0],
		[Vector3(59.2, 0.0, 12.2), 0.86, 22.0],
		[Vector3(-6.2, 0.0, 28.2), 0.92, -30.0],
		[Vector3(-8.4, 0.0, 22.2), 0.88, -110.0],
		[Vector3(38.2, 0.0, 34.4), 0.94, -140.0],
		[Vector3(18.0, 0.0, 38.8), 0.96, 180.0],
		[Vector3(48.5, 0.0, 55.2), 0.94, -140.0],
		[Vector3(-12.5, 0.0, -36.5), 0.90, 10.0],
		[Vector3(3.5, 0.0, -34.2), 0.92, -16.0],
	]:
		_jack_o_lantern(p[0], p[1], p[2])

	_sandbag_stack(Vector3(-34.2, 0.0, 0.5), 12.0, 3, 2)
	_sandbag_stack(Vector3(6.2, 0.0, -35.2), 0.0, 3, 2)
	_sandbag_stack(Vector3(47.2, 0.0, 52.2), -20.0, 3, 2)
	_hazard_barricade(Vector3(-29.5, 0.0, -2.5), 25.0)
	_hazard_barricade(Vector3(-8.2, 0.0, -33.2), 14.0)
	_hazard_barricade(Vector3(32.5, 0.0, -19.5), -18.0)
	_hazard_barricade(Vector3(24.0, 0.0, 36.2), 10.0)
	_hazard_tape(Vector3(-29.5, 0.82, -2.5), Vector3(-34.2, 0.82, 0.5), 0.22)

	for slick in [
		[Vector3(-6.0, 0.0, -28.0), 1.6, 1.1, 15.0],
		[Vector3(18.0, 0.0, -24.0), 1.45, 1.0, -22.0],
		[Vector3(-18.0, 0.0, 2.0), 1.5, 0.95, 35.0],
		[Vector3(28.0, 0.0, 48.0), 1.5, 1.1, -12.0],
		[Vector3(45.0, 0.0, 39.0), 1.35, 0.9, 28.0],
	]:
		_oil_sheen(slick[0], slick[1], slick[2], slick[3])

	for paper in [
		[Vector3(-16.0, 0.0, -26.0), 35.0],
		[Vector3(4.0, 0.0, -31.0), -24.0],
		[Vector3(-34.0, 0.0, 10.5), 72.0],
		[Vector3(22.0, 0.0, 37.5), 14.0],
		[Vector3(46.0, 0.0, 48.0), -52.0],
	]:
		_newspaper(paper[0], paper[1])

	# 7. Subtle low-lying tidal sea-fog ribbons over Harbor's water (1 draw call).
	if not _web:
		_add_harbor_mist()

	preload("res://props/story/harbor_story.gd").install(get_parent() as Node3D)


func _add_harbor_mist() -> void:
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
uniform vec4 mist_color : source_color = vec4(0.46, 0.62, 0.68, 0.16);
void fragment() {
	vec2 d = UV * 2.0 - vec2(1.0);
	float r = length(d);
	float soft = smoothstep(1.0, 0.18, r);
	ALBEDO = mist_color.rgb;
	ALPHA = mist_color.a * soft * soft;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.orientation = PlaneMesh.FACE_Y
	var st := SurfaceTool.new()
	for patch in [
		[Vector3(-42.0, -1.08, 32.0), Vector2(24.0, 26.0)],
		[Vector3(-16.0, -1.08, 22.0), Vector2(24.0, 20.0)],
		[Vector3(18.0, -1.08, 20.0), Vector2(26.0, 18.0)],
		[Vector3(34.0, -1.08, 26.0), Vector2(22.0, 18.0)],
	]:
		var p: Vector3 = patch[0]
		var s: Vector2 = patch[1]
		st.append_from(quad, 0, Transform3D(Basis.IDENTITY.scaled(Vector3(s.x, 1.0, s.y)), p))
	var mi := MeshInstance3D.new()
	mi.name = "HarborMist"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ==============================================================================
# DISTRICT 3: MAPLE HOLLOW (Chapel, Cemetery, Ranger Station, Fire Tower, Camp)
# ==============================================================================

func _dress_maple_hollow() -> void:
	# 1. Gothic wrought-iron cemetery entrance archways (high 4.4m clearance, zero collision).
	_iron_archway(Vector3(31.8, 0.0, -21.8), 7.0, 4.4, 90.0)
	_iron_archway(Vector3(44.0, 0.0, 4.2), 7.2, 4.4, 0.0)
	_iron_archway(Vector3(47.0, 0.0, -52.0), 6.0, 4.4, 0.0)

	# 2. Flickering wrought-iron shepherd's hook lanterns lining the cemetery path & chapel lot!
	for lp in [
		[Vector3(44.6, 0.0, -14.0), 90.0],
		[Vector3(49.4, 0.0, -14.0), -90.0],
		[Vector3(44.6, 0.0, -26.0), 90.0],
		[Vector3(49.4, 0.0, -26.0), -90.0],
		[Vector3(44.6, 0.0, -38.0), 90.0],
		[Vector3(49.4, 0.0, -38.0), -90.0],
		[Vector3(20.5, 0.0, -31.0), 0.0],
		[Vector3(27.5, 0.0, -31.0), 0.0],
		[Vector3(-5.0, 0.0, 38.0), 180.0],
		[Vector3(-8.2, 0.0, -2.2), -125.0],
	]:
		_shepherd_lantern(lp[0], lp[1])
	# Supply crates & lantern tucked by Fire Tower footing.
	_cargo_clutter(Vector3(-9.5, 0.0, -1.6), 28.0, false)

	# 3. Melted grave pillar candles & Halloween jack-o'-lanterns along perimeter graves!
	for i in 5:
		var z := -44.0 + float(i) * 7.0
		_grave_candles(Vector3(35.6, 0.0, z), 90.0)
		_grave_candles(Vector3(57.4, 0.0, z + 2.0), -90.0)
		if i % 2 == 0:
			_jack_o_lantern(Vector3(35.8, 0.0, z + 1.4), 0.88, 75.0)
			_jack_o_lantern(Vector3(57.2, 0.0, z - 1.2), 0.92, -85.0)
	# Extra pumpkins at cemetery gates, chapel bulletin sign, campfire & trailhead.
	for p in [
		[Vector3(32.8, 0.0, -18.8), 0.96, -90.0],
		[Vector3(32.8, 0.0, -24.8), 0.85, -80.0],
		[Vector3(41.2, 0.0, 3.2), 0.94, 15.0],
		[Vector3(46.8, 0.0, 3.2), 0.86, -15.0],
		[Vector3(15.2, 0.0, -31.0), 0.92, 10.0],
		[Vector3(18.8, 0.0, -31.0), 0.82, -12.0],
		[Vector3(2.2, 0.0, 38.4), 0.95, 180.0],
		[Vector3(7.0, 0.0, 38.4), 0.86, 172.0],
		[Vector3(-5.8, 0.0, -31.8), 0.90, 40.0],
		[Vector3(-2.6, 0.0, -28.0), 0.82, -35.0],
	]:
		_jack_o_lantern(p[0], p[1], p[2])

	# 4. 3D flickering campfire flames & glowing charcoal chunks at (-4.0, -30.0)!
	var fire := Vector3(-4.0, 0.18, -30.0)
	var coal := _mat("#2a1e1c", 0.95)
	_tube(fire + Vector3(0.0, 0.34, 0.0), 0.30, 0.72, _flame_mat, 0.06, Vector3(0.0, 15.0, 4.0), 6)
	_tube(fire + Vector3(0.18, 0.24, 0.12), 0.20, 0.50, _flame_mat, 0.08, Vector3(8.0, 0.0, -12.0), 5)
	_tube(fire + Vector3(-0.16, 0.26, -0.10), 0.22, 0.54, _flame_mat, 0.08, Vector3(-10.0, 20.0, 10.0), 5)
	for i in 5:
		var a := float(i) * TAU / 5.0
		_box(fire + Vector3(cos(a) * 0.42, 0.06, sin(a) * 0.42), Vector3(0.22, 0.14, 0.18), coal, Vector3(0.0, float(i) * 37.0, 0.0))

	# 5. Rural overhead telephone line along the main logging road & Ranger Station!
	var rpoles: Array[Vector3] = [
		Vector3(-54.0, 0.0, 36.2),
		Vector3(-26.0, 0.0, 37.2),
		Vector3(8.0, 0.0, 34.5),
		Vector3(36.0, 0.0, 25.5),
		Vector3(58.0, 0.0, 19.5),
	]
	for i in rpoles.size():
		_utility_pole(rpoles[i], 7.4, 82.0, i == 1)
		if i > 0:
			_sagging_wire(rpoles[i - 1] + Vector3(0.0, 6.85, 0.0), rpoles[i] + Vector3(0.0, 6.85, 0.0), 0.75, 0.036, 7)
			_sagging_wire(rpoles[i - 1] + Vector3(0.0, 6.30, 0.0), rpoles[i] + Vector3(0.0, 6.30, 0.0), 0.82, 0.030, 7)
	# Drop line into the Ranger Station roof!
	_sagging_wire(Vector3(-26.0, 6.85, 37.2), Vector3(-14.0, 5.4, 43.2), 0.52, 0.030, 5)
	# Festive warm camp string lights between Ranger Station porch & welcome sign.
	_string_lights(Vector3(-8.2, 3.45, 39.5), Vector3(2.2, 3.20, 39.2), 0.40, 7, "#ffbd5c")

	# 6. Emergency quarantine barricades, sandbags, trick-or-treat bags & oil slicks.
	_sandbag_stack(Vector3(-19.5, 0.0, 37.0), -12.0, 3, 2)
	_sandbag_stack(Vector3(12.0, 0.0, -30.5), 18.0, 3, 2)
	_hazard_barricade(Vector3(-58.5, 0.0, 34.8), 88.0)
	_hazard_barricade(Vector3(58.5, 0.0, 17.8), 92.0)
	_hazard_barricade(Vector3(-1.5, 0.0, 36.2), 12.0)
	_hazard_tape(Vector3(-1.5, 0.82, 36.2), Vector3(2.2, 0.82, 39.0), 0.18)
	_candy_bag(Vector3(24.5, 0.04, -17.5), 40.0, "#eb7a24")
	_candy_bag(Vector3(-7.2, 0.04, 37.8), -32.0, "#8c4ec4")
	_abandoned_bike(Vector3(-18.8, 0.04, 41.2), 68.0, "#c84c48", true)

	for slick in [
		[Vector3(-24.2, 0.04, 41.5), 1.35, 0.95, 16.0],
		[Vector3(14.6, 0.04, -25.5), 1.25, 0.85, 80.0],
		[Vector3(26.5, 0.04, -15.0), 1.30, 0.90, -15.0],
		[Vector3(45.5, 0.04, 31.0), 1.40, 1.00, -40.0],
	]:
		_oil_sheen(slick[0], slick[1], slick[2], slick[3])

	for paper in [
		[Vector3(-6.0, 0.04, 34.0), 28.0],
		[Vector3(19.5, 0.04, -23.0), -36.0],
		[Vector3(-10.0, 0.04, 1.5), 55.0],
		[Vector3(44.2, 0.04, -19.0), -18.0],
	]:
		_newspaper(paper[0], paper[1])

	# 7. Creekside cattails & reeds flanking the wooden footbridge!
	var reed := _mat("#4f6846", 0.90)
	var head := _mat("#5a3b2c", 0.92)
	for bank_x: float in [-50.4, -43.0]:
		for dz: float in [-5.8, -4.6, 2.2, 3.6]:
			for k in 3:
				var rp := Vector3(bank_x + float(k - 1) * 0.28, -1.65, -2.0 + dz + float(k % 2) * 0.25)
				_tube(rp + Vector3(0.0, 0.65, 0.0), 0.032, 1.35, reed, 0.7, Vector3(float(k - 1) * 6.0, 0.0, float(k) * 4.0), 4)
				_tube(rp + Vector3(0.0, 1.22, 0.0), 0.06, 0.26, head, 0.9, Vector3(float(k - 1) * 6.0, 0.0, float(k) * 4.0), 5)

	# 8. Rich autumn maple leaf carpets around trails, October Maples, chapel & cemetery!
	var maple_leaves := [
		Vector3(8.0, 0.03, -34.0), Vector3(24.0, 0.03, -33.0), Vector3(17.0, 0.03, -29.0),
		Vector3(38.0, 0.03, -22.0), Vector3(47.0, 0.03, -16.0), Vector3(47.0, 0.03, -34.0),
		Vector3(54.0, 0.03, -26.0), Vector3(-3.0, 0.03, 25.0), Vector3(-11.0, 0.03, 34.0),
		Vector3(2.0, 0.03, 34.0), Vector3(-12.0, 0.03, -10.0), Vector3(-6.0, 0.03, -2.0),
		Vector3(-18.0, 0.03, -36.0), Vector3(-8.0, 0.03, -34.0), Vector3(-39.5, 0.03, -1.5),
		Vector3(-53.5, 0.03, -2.5), Vector3(32.0, 0.03, 28.0),
	]
	for idx in maple_leaves.size():
		_leaf_cluster(maple_leaves[idx], 8, idx + 100)
	preload("res://props/story/maple_hollow_story.gd").install(get_parent() as Node3D)
