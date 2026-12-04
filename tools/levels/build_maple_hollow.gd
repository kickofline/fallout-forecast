extends "res://tools/levels/level_builder.gd"
## Maple Hollow: misty 1987 woodland around Wayside Chapel and Lowell Cemetery.
## Dense pine/oak/maple forest, Mill Creek with culverts and a footbridge,
## Ranger Station trailhead, Fire Lookout Tower, Campground, Cabins,
## and a Collapsed Logging Shed.

var _clear_rects: Array[Rect2] = []
var _clear_circles: Array[Vector3] = [] # x, z, radius
var _trail_segments: Array[Array] = [] # [Vector2 a, Vector2 b, float half_width]
var _mat_batches: Dictionary = {} # parent Node3D -> { key: [Material, bool cast_shadow, Array[[Mesh, Transform3D]]] }
var _cast_shadow := true
var _foliage := {}


func add_visual(kind: String, center: Vector3, size: Vector3, material: Material, rot: Vector3) -> void:
	# Merge ALL primitives sharing the same Material (and shadow setting) in a section
	# into a single ArrayMesh, keeping draw calls super low in Compatibility / WebGL2!
	if not _mat_batches.has(part):
		_mat_batches[part] = {}
	var bucket: Dictionary = _mat_batches[part]
	var key := "%d_%d" % [material.get_instance_id(), 1 if _cast_shadow else 0]
	if not bucket.has(key):
		bucket[key] = [material, _cast_shadow, []]
	var basis := Basis.from_euler(rot * PI / 180.0).scaled_local(size)
	var entries: Array = bucket[key][2]
	entries.append([primitive(kind), Transform3D(basis, center)])


func flush() -> void:
	for parent_key: Variant in _mat_batches:
		var parent := parent_key as Node3D
		var bucket: Dictionary = _mat_batches[parent]
		for data: Array in bucket.values():
			var mat := data[0] as Material
			var shadows: bool = data[1]
			var items: Array = data[2]
			var mi := add(parent, MeshInstance3D.new(), "Finish") as MeshInstance3D
			if items.size() == 1:
				var item0: Array = items[0]
				mi.mesh = item0[0] as Mesh
				mi.transform = item0[1] as Transform3D
			else:
				var st := SurfaceTool.new()
				for entry: Array in items:
					st.append_from(entry[0] as Mesh, 0, entry[1] as Transform3D)
				mi.mesh = st.commit()
			mi.material_override = mat
			if not shadows:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat_batches.clear()
	batches.clear()


## Leaves and needles that sway in the storm wind on desktop. The PS1 shader
## bends the vertices by height (see ps1.gdshader `foliage`), so merged
## forest batches sway without splitting into per-tree nodes. `sway` scales
## the bend; low ferns need more to read.
func foliage(color: String, sway := 1.0) -> Material:
	var key := "%s/%s" % [color, sway]
	if not _foliage.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(color)
		m.set_meta(&"wind_foliage", sway)
		_foliage[key] = m
	return _foliage[key]


func start_scene(title: String) -> void:
	super.start_scene(title)
	_mat_batches.clear()
	_cast_shadow = true


func build() -> void:
	district = "maple_hollow"
	_clear_rects.clear()
	_clear_circles.clear()
	_trail_segments.clear()

	# Reusable procedural props under props/maple_hollow/
	water_tower()
	mausoleum()
	church()
	october_maple()
	fire_tower()
	ranger_station()
	camp_shelter()
	lean_to()
	woodland_cabin()
	logging_shed()
	footbridge()
	fallen_log()
	rock_outcrop()

	# District edge set pieces + visual-only backdrop under props/borders/maple_hollow/
	ranger_roadblock()
	creek_culvert()
	trail_blowdown()
	edge_backdrop()

	if "--props-only" in OS.get_cmdline_user_args():
		print("maple_hollow: rebuilt prop scenes only")
		quit()
		return

	# Build level scene
	begin_map("MapleHollow", false)
	forest_environment()
	register_clearances()
	terrain_and_trails()
	creek()
	chapel_and_cemetery()
	ranger_trailhead()
	tower_clearing()
	campground_and_cabins()
	logging_yard()
	forest_trees_and_undergrowth()
	fog_pockets()
	outlying_forest()
	district_edge()
	markers()
	boundary()
	bake_map()


func forest_environment() -> void:
	# Moody forest twilight with purple/teal fog and cool moonlight dusk.
	var world_env := scene.get_node("WorldEnvironment") as WorldEnvironment
	var env := world_env.environment
	var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
	sky_mat.sky_top_color = Color("#11172b")
	sky_mat.sky_horizon_color = Color("#544972")
	sky_mat.ground_horizon_color = Color("#1f2a38")
	sky_mat.ground_bottom_color = Color("#0d131e")
	sky_mat.sky_curve = 0.22
	sky_mat.sun_angle_max = 12.0

	env.ambient_light_color = Color("#768da3")
	env.ambient_light_energy = 0.74
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color("#3b4c62")
	env.fog_density = 0.0085
	env.fog_sky_affect = 0.42
	env.glow_intensity = 0.55
	env.glow_bloom = 0.05

	var sun := scene.get_node("Sun") as DirectionalLight3D
	sun.rotation_degrees = Vector3(-24.0, -38.0, 0.0)
	sun.light_color = Color("#c4d2e8")
	sun.light_energy = 0.78
	sun.shadow_enabled = true
	# 2 splits keeps crisp forest shadows while halving Compatibility shadow draw calls.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 82.0


func _reserve_rect(cx: float, cz: float, sx: float, sz: float) -> void:
	_clear_rects.append(Rect2(cx - sx * 0.5, cz - sz * 0.5, sx, sz))


func _reserve_circle(cx: float, cz: float, r: float) -> void:
	_clear_circles.append(Vector3(cx, cz, r))


func _reserve_trail(a: Vector2, b: Vector2, half_width: float) -> void:
	_trail_segments.append([a, b, half_width])


func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _is_clear_for_tree(p: Vector2, extra_margin: float = 0.0) -> bool:
	if p.x > -52.5 - extra_margin and p.x < -40.5 + extra_margin:
		return false
	for r: Rect2 in _clear_rects:
		if r.grow(extra_margin).has_point(p):
			return false
	for c: Vector3 in _clear_circles:
		if p.distance_to(Vector2(c.x, c.y)) < c.z + extra_margin:
			return false
	for seg: Array in _trail_segments:
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var hw: float = seg[2]
		if _dist_to_segment(p, a, b) < hw + extra_margin:
			return false
	return true


func register_clearances() -> void:
	# Landmarks & clearings
	_reserve_rect(24.0, -45.0, 18.0, 24.0)      # Wayside Chapel + steps
	_reserve_rect(20.0, -22.0, 20.0, 18.0)      # Chapel dirt parking lot
	_reserve_rect(46.5, -24.0, 32.0, 56.0)      # Lowell Cemetery + Mausoleum boss arena
	_reserve_rect(-14.0, 44.0, 20.0, 16.0)      # Ranger Station + porch + parked SUV
	_reserve_circle(-4.0, 35.0, 10.5)           # Player spawn trailhead clearing
	_reserve_circle(-12.0, -4.0, 12.0)          # Fire Lookout Tower clearing
	_reserve_circle(-39.0, -1.0, 7.5)           # Footbridge East approach sightline
	_reserve_circle(-54.0, -2.0, 6.5)           # Footbridge West approach sightline
	_reserve_rect(-12.0, -38.0, 26.0, 20.0)     # Campground clearing
	_reserve_circle(-28.0, -46.0, 6.5)          # Lean-To #1
	_reserve_circle(-30.0, 12.0, 6.5)           # Lean-To #2
	_reserve_rect(2.0, -51.0, 13.0, 13.0)       # Pine Cabin #1
	_reserve_rect(-28.0, 21.0, 13.0, 13.0)      # Creek Cabin #2
	_reserve_rect(35.0, 33.0, 24.0, 18.0)       # Collapsed Logging Shed + yard
	_reserve_circle(-56.5, -47.0, 8.5)          # Municipal Water Tower

	# Main Gravel Logging Road
	_reserve_trail(Vector2(-64, 32), Vector2(-30, 32), 5.2)
	_reserve_trail(Vector2(-30, 32), Vector2(-4, 33), 5.4)
	_reserve_trail(Vector2(-4, 33), Vector2(16, 29), 5.2)
	_reserve_trail(Vector2(16, 29), Vector2(40, 21), 5.0)
	_reserve_trail(Vector2(40, 21), Vector2(64, 15), 5.0)

	# Chapel Spur Road
	_reserve_trail(Vector2(12, 29), Vector2(18, 6), 4.6)
	_reserve_trail(Vector2(18, 6), Vector2(20, -16), 4.8)

	# Central Spine Dirt Trail (Trailhead -> Fire Tower -> Campground)
	_reserve_trail(Vector2(-5, 33), Vector2(-9, 14), 4.4)
	_reserve_trail(Vector2(-9, 14), Vector2(-12, -4), 4.4)
	_reserve_trail(Vector2(-12, -4), Vector2(-12, -36), 4.4)

	# East-West Cross Trails
	_reserve_trail(Vector2(-56.5, -2), Vector2(-12, -4), 4.4)    # Footbridge -> Fire Tower
	_reserve_trail(Vector2(-12, -4), Vector2(16, -20), 4.2)      # Fire Tower -> Chapel Lot
	_reserve_trail(Vector2(-56.5, -34), Vector2(-12, -38), 4.4)  # North Culvert -> Campground
	_reserve_trail(Vector2(-8, -38), Vector2(22, -33), 4.2)      # Campground -> Chapel Steps
	_reserve_trail(Vector2(44, 19), Vector2(44, 2), 4.5)         # East Road -> Cemetery South Gate

	# West Bank Footpath
	_reserve_trail(Vector2(-56.5, -60), Vector2(-56.5, 60), 3.6)

	# East-bank cuts down into Mill Creek and the log crossings over its tails
	for cut_z: float in BANK_CUTS:
		_reserve_rect(BANK_CUT_TOP - 3.0, cut_z, 10.0, BANK_CUT_HALF * 2.0 + 4.0)
	for log_z: float in LOG_CROSSINGS:
		_reserve_rect(-38.5, log_z, 8.0, 5.0)


func _no_shadow_model(kit: String, id: String, at: Vector3, length: float, yaw: float = 0.0, block: bool = true, tint: String = "") -> Node3D:
	var holder := model(kit, id, at, length, yaw, block, tint)
	for mi_node: Node in holder.find_children("*", "MeshInstance3D", true, false):
		(mi_node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return holder


# ==============================================================================
# PROCEDURAL PROPS (saved under res://props/maple_hollow/)
# ==============================================================================

func water_tower() -> void:
	start_scene("MunicipalTank")
	var iron := paint("#4a5361")
	var enamel := surface("#719e9b", "siding", 0.23)
	var stripe := paint("#c88965")
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			beam(Vector3(3.1 * x, 0.0, 3.1 * z), Vector3(2.15 * x, 12.0, 2.15 * z), 0.39, iron)
			beam(Vector3(2.98 * x, 1.4, 2.98 * z), Vector3(-2.55 * x, 7.3, 2.55 * z), 0.14, iron)
			beam(Vector3(2.98 * x, 1.4, 2.98 * z), Vector3(2.55 * x, 7.3, -2.55 * z), 0.14, iron)
			# Round footings and upright lower hulls keep agents from catching
			# on the corners and tilted collision seams around the legs.
			tube(Vector3(3.1 * x, 0.24, 3.1 * z), 0.54, 0.48, paint("#8c8a86"), 1.0, true)
			collider(Vector3(2.98 * x, 1.42, 2.98 * z), Vector3(0.52, 2.05, 0.52), Vector3.ZERO, true)
	tube(Vector3(0.0, 5.4, 0.0), 0.4, 10.8, iron, 1.0, true)
	tube(Vector3(0.0, 12.1, 0.0), 1.05, 3.5, enamel, 4.5)
	tube(Vector3(0.0, 16.15, 0.0), 4.72, 4.7, enamel)
	collider(Vector3(0.0, 16.15, 0.0), Vector3(9.44, 4.7, 9.44), Vector3.ZERO, true)
	tube(Vector3(0.0, 14.28, 0.0), 4.77, 0.56, stripe)
	tube(Vector3(0.0, 18.43, 0.0), 4.85, 0.2, iron)
	tube(Vector3(0.0, 19.24, 0.0), 4.85, 1.55, enamel, 0.09)
	tube(Vector3(0.0, 20.58, 0.0), 0.14, 1.35, iron)
	tube(Vector3(0.0, 21.3, 0.0), 0.17, 0.26, lit("#ff7e5f"))
	label("MAPLE", Vector3(0.0, 16.75, 4.76), 1.10, "#243b47")
	label("FOREST DIST.", Vector3(0.0, 15.6, 4.78), 0.46, "#2c3d4c")
	_cast_shadow = false
	for x: float in [-0.34, 0.34]:
		box(Vector3(x, 8.0, -4.78), Vector3(0.08, 16.0, 0.08), iron, false)
	for i: int in 30:
		box(Vector3(0.0, 0.4 + float(i) * 0.51, -4.78), Vector3(0.75, 0.06, 0.09), iron, false)
	_cast_shadow = true
	shelter("TankUnderside", Vector3(0.0, 4.9, 0.0), Vector3(6.5, 9.8, 6.5))
	finish_prop("municipal_tank")


func _add_pumpkin(at: Vector3, scale_f := 1.0, yaw := 0.0) -> void:
	var rind := paint("#df6c24")
	var stem := paint("#465d38")
	var glow := lit("#ffcf5e")
	var prev_shadow := _cast_shadow
	_cast_shadow = false
	tube(at + Vector3(0.0, 0.20 * scale_f, 0.0), 0.24 * scale_f, 0.36 * scale_f, rind, 0.92, false, Vector3(0.0, yaw, 0.0))
	tube(at + Vector3(0.0, 0.42 * scale_f, 0.0), 0.04 * scale_f, 0.14 * scale_f, stem, 0.65, false, Vector3(8.0, yaw, 0.0))
	var fwd := Vector3(sin(deg_to_rad(yaw)), 0.0, cos(deg_to_rad(yaw)))
	var side := Vector3(cos(deg_to_rad(yaw)), 0.0, -sin(deg_to_rad(yaw)))
	for sx: float in [-0.075, 0.075]:
		box(at + Vector3(0.0, 0.25 * scale_f, 0.0) + fwd * (0.22 * scale_f) + side * (sx * scale_f),
			Vector3(0.065 * scale_f, 0.065 * scale_f, 0.04 * scale_f), glow, false, Vector3(0.0, yaw, 0.0))
	box(at + Vector3(0.0, 0.13 * scale_f, 0.0) + fwd * (0.22 * scale_f),
		Vector3(0.17 * scale_f, 0.055 * scale_f, 0.04 * scale_f), glow, false, Vector3(0.0, yaw, 0.0))
	_cast_shadow = prev_shadow


func mausoleum() -> void:
	start_scene("LowellVault")
	var marble := surface("#afb2bc", "sidewalk", 0.35)
	var dark := paint("#4c4c5c")
	var bronze := paint("#69867a")
	var iron := paint("#242830")
	var moss := surface("#4c6449", "forest_floor", 0.38)
	box(Vector3(0.0, 2.8, -1.3), Vector3(12.2, 5.6, 7.8), marble)
	box(Vector3(0.0, 0.38, -1.3), Vector3(12.5, 0.76, 8.05), dark)
	box(Vector3(0.0, 5.65, 0.8), Vector3(13.6, 0.65, 12.5), dark)
	box(Vector3(0.0, 6.15, 0.8), Vector3(13.0, 0.48, 12.0), marble)
	for i: int in 6:
		box(Vector3(0.0, 6.48 + float(i) * 0.22, 0.8), Vector3(12.2 - float(i) * 1.9, 0.24, 11.7), marble, false)
	# Weathered moss ledge strips along the upper cornice & roof crest finial.
	_cast_shadow = false
	box(Vector3(0.0, 6.42, 6.85), Vector3(12.6, 0.12, 0.35), moss, false)
	box(Vector3(0.0, 7.95, 6.2), Vector3(0.28, 0.95, 0.28), dark, false)
	box(Vector3(0.0, 8.12, 6.2), Vector3(0.85, 0.22, 0.22), dark, false)
	_cast_shadow = true
	for x: float in [-5.45, -3.5, 3.5, 5.45]:
		box(Vector3(x, 0.26, 5.95), Vector3(1.05, 0.52, 1.05), dark)
		tube(Vector3(x, 2.83, 5.95), 0.37, 4.84, marble, 0.84, true)
		box(Vector3(x, 5.15, 5.95), Vector3(0.98, 0.4, 0.98), marble, false)
	box(Vector3(0.0, 2.2, 2.68), Vector3(3.4, 4.4, 0.32), dark, false)
	for x: float in [-0.66, 0.66]:
		box(Vector3(x, 1.75, 2.88), Vector3(1.26, 3.45, 0.18), bronze, false)
		for y: float in [0.95, 2.45]:
			box(Vector3(x, y, 3.0), Vector3(0.85, 0.85, 0.07), dark, false)
	# Wrought-iron gate pickets and transom bars over the bronze doors + flanking candle braziers.
	_cast_shadow = false
	for ix in range(-5, 6):
		box(Vector3(float(ix) * 0.24, 1.85, 3.08), Vector3(0.05, 3.35, 0.05), iron, false)
	for bx: float in [-2.35, 2.35]:
		box(Vector3(bx, 0.48, 3.45), Vector3(0.76, 0.96, 0.76), dark, false)
		tube(Vector3(bx, 1.18, 3.45), 0.30, 0.42, iron, 1.25)
		tube(Vector3(bx, 1.46, 3.45), 0.20, 0.28, lit("#ffad4d"), 0.45)
	_add_pumpkin(Vector3(-4.45, 0.0, 5.55), 1.05, 18.0)
	_add_pumpkin(Vector3(4.45, 0.0, 5.55), 0.95, -22.0)
	_cast_shadow = true
	box(Vector3(0.0, 5.65, 7.13), Vector3(5.45, 0.85, 0.15), dark, false)
	label("L O W E L L", Vector3(0.0, 5.68, 7.23), 0.54, "#dfc9a3")
	shelter("Portico", Vector3(0.0, 2.65, 4.8), Vector3(12.7, 5.3, 4.3))
	finish_prop("lowell_mausoleum")


func church() -> void:
	start_scene("WaysideChapel")
	var wall := surface("#e6cca9", "siding", 0.38)
	var roof := surface("#6d6480", "diamond_plate", 0.25)
	var frame := paint("#4e4654")
	var stone := surface("#8b8d94", "sidewalk", 0.35)
	var iron := paint("#242830")
	box(Vector3(0.0, 3.3, 0.0), Vector3(11.0, 6.6, 17.0), wall)
	_cast_shadow = false
	box(Vector3(0.0, 0.32, 0.0), Vector3(11.24, 0.64, 17.24), stone, false)
	box(Vector3(0.0, 9.12, 0.0), Vector3(0.32, 0.28, 17.85), frame, false)
	_cast_shadow = true
	for side: float in [-1.0, 1.0]:
		box(Vector3(side * 2.92, 7.75, 0.0), Vector3(6.64, 0.38, 17.7), roof, true, Vector3(0.0, 0.0, -side * 25.0))
		for z: float in [-5.7, -1.9, 1.9, 5.7]:
			box(Vector3(side * 5.51, 3.7, z), Vector3(0.15, 3.2, 1.65), frame, false)
			box(Vector3(side * 5.62, 3.7, z), Vector3(0.07, 2.7, 1.27), lit("#dfaa7c"), false)
			# Stained-glass colored diamond accent + lancet mullions.
			box(Vector3(side * 5.68, 4.35, z), Vector3(0.05, 0.42, 0.42), lit("#c96b88"), false, Vector3(45.0, 0.0, 0.0))
			box(Vector3(side * 5.71, 3.75, z), Vector3(0.08, 2.8, 0.11), frame, false)
			box(Vector3(side * 5.71, 3.75, z), Vector3(0.08, 0.1, 1.32), frame, false)
			box(Vector3(side * 5.71, 4.55, z), Vector3(0.08, 0.09, 1.32), frame, false)
	for i: int in 7:
		box(Vector3(0.0, 6.67 + float(i) * 0.33, 0.0), Vector3(10.55 - float(i) * 1.45, 0.35, 16.98), wall, false)
	box(Vector3(0.0, 5.15, 7.4), Vector3(4.6, 10.3, 4.8), wall)
	box(Vector3(0.0, 10.25, 7.4), Vector3(5.0, 0.35, 5.2), frame)
	for x: float in [-1.65, 1.65]:
		for z: float in [5.75, 9.05]:
			box(Vector3(x, 11.65, z), Vector3(0.45, 2.65, 0.45), wall, false)
	tube(Vector3(0.0, 11.24, 7.4), 0.84, 0.95, paint("#8d775d"), 0.43)
	box(Vector3(0.0, 13.0, 7.4), Vector3(4.6, 0.4, 4.6), frame, false)
	tube(Vector3(0.0, 15.5, 7.4), 2.45, 5.0, roof, 0.035)
	box(Vector3(0.0, 18.65, 7.4), Vector3(0.17, 1.8, 0.17), wall, false)
	box(Vector3(0.0, 18.93, 7.4), Vector3(1.18, 0.16, 0.16), wall, false)
	box(Vector3(0.0, 1.76, 9.88), Vector3(2.4, 3.52, 0.22), frame, false)
	# Warm glowing rose window above the porch roof + twin wrought-iron doorway lanterns.
	_cast_shadow = false
	tube(Vector3(0.0, 5.15, 9.88), 0.72, 0.16, frame, 1.0, false, Vector3(90.0, 0.0, 0.0))
	tube(Vector3(0.0, 5.15, 9.98), 0.56, 0.08, lit("#f0b572"), 1.0, false, Vector3(90.0, 0.0, 0.0))
	box(Vector3(0.0, 5.15, 10.04), Vector3(1.12, 0.08, 0.06), frame, false)
	box(Vector3(0.0, 5.15, 10.04), Vector3(0.08, 1.12, 0.06), frame, false)
	for lx: float in [-1.62, 1.62]:
		box(Vector3(lx, 2.55, 9.95), Vector3(0.18, 0.40, 0.20), iron, false)
		box(Vector3(lx, 2.50, 10.05), Vector3(0.18, 0.28, 0.18), lit("#ffd482"), false)
	_cast_shadow = true
	# Clock face overlooking the chapel clearing.
	tube(Vector3(0.0, 7.65, 9.89), 1.16, 0.20, frame, 1.0, false, Vector3(90.0, 0.0, 0.0))
	tube(Vector3(0.0, 7.65, 10.02), 1.02, 0.07, lit("#ecc596"), 1.0, false, Vector3(90.0, 0.0, 0.0))
	beam(Vector3(0.0, 7.65, 10.10), Vector3(-0.44, 8.21, 10.10), 0.12, frame)
	beam(Vector3(0.0, 7.65, 10.10), Vector3(0.54, 7.92, 10.10), 0.11, frame)
	# Covered porch, stone chapel steps, warm porch lantern & Halloween pumpkins.
	box(Vector3(0.0, 3.95, 11.1), Vector3(5.35, 0.38, 3.2), roof)
	for x: float in [-2.4, 2.4]:
		box(Vector3(x, 1.9, 12.45), Vector3(0.22, 3.8, 0.22), wall)
	_cast_shadow = false
	box(Vector3(0.0, 0.12, 11.2), Vector3(5.2, 0.24, 2.8), stone, false)
	box(Vector3(0.0, 0.06, 12.95), Vector3(4.6, 0.12, 0.9), stone, false)
	box(Vector3(0.0, 3.45, 12.3), Vector3(0.32, 0.36, 0.32), lit("#ffd48e"), false)
	box(Vector3(0.0, 3.68, 12.3), Vector3(0.42, 0.08, 0.42), iron, false)
	_add_pumpkin(Vector3(-1.95, 0.24, 12.15), 0.95, 14.0)
	_add_pumpkin(Vector3(1.95, 0.24, 12.15), 1.05, -18.0)
	_cast_shadow = true
	shelter("ChapelPorch", Vector3(0.0, 1.84, 11.25), Vector3(5.2, 3.68, 2.85))
	finish_prop("wayside_chapel")


func october_maple() -> void:
	start_scene("OctoberMaple")
	var bark := surface("#5b4946", "wood", 0.45)
	var leaf_a := paint("#b86648")
	var leaf_b := paint("#cf8653")
	tube(Vector3(0.0, 1.95, 0.0), 0.42, 3.9, bark, 0.56, true)
	for i: int in 5:
		var a := float(i) * TAU / 5.0 + 0.4
		var tip := Vector3(2.1 * cos(a), 3.96 + 0.48 * float(i % 3), 2.1 * sin(a))
		beam(Vector3(0.0, 1.85 + 0.23 * float(i), 0.0), tip, 0.26, bark)
		var leaf := leaf_a if i % 2 == 0 else leaf_b
		tube(tip + Vector3.UP * 0.63, 0.97, 1.6, leaf, 2.12)
		tube(tip + Vector3.UP * 2.24, 2.06, 1.65, leaf, 0.34)
	tube(Vector3(0.0, 5.8, 0.0), 2.1, 2.3, leaf_b, 0.54)
	finish_prop("october_maple", true)


func fire_tower() -> void:
	start_scene("FireTower")
	var timber := surface("#755b4b", "wood", 0.36)
	var dark_wood := paint("#463936")
	var roof := surface("#486964", "shingles_teal", 0.30)
	var concrete := surface("#8f9096", "sidewalk", 0.35)
	var cab_wall := surface("#c4b299", "siding", 0.35)

	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			box(Vector3(2.65 * x, 0.25, 2.65 * z), Vector3(0.85, 0.5, 0.85), concrete)
			beam(Vector3(2.65 * x, 0.3, 2.65 * z), Vector3(1.85 * x, 12.6, 1.85 * z), 0.30, timber, true)
			for tier: int in 3:
				var y0 := 3.6 + float(tier) * 3.0
				var y1 := y0 + 3.0
				var r0 := lerpf(2.42, 1.85, (y0 - 0.3) / 12.3)
				var r1 := lerpf(2.42, 1.85, (y1 - 0.3) / 12.3)
				beam(Vector3(r0 * x, y0, r0 * z), Vector3(-r1 * x, y1, r1 * z), 0.13, dark_wood)
				beam(Vector3(r0 * x, y0, r0 * z), Vector3(r1 * x, y1, -r1 * z), 0.13, dark_wood)

	box(Vector3(0.0, 3.62, 0.0), Vector3(5.3, 0.32, 5.3), timber)
	box(Vector3(0.0, 3.82, 0.0), Vector3(5.5, 0.14, 5.5), roof, false)
	box(Vector3(0.0, 3.25, 0.0), Vector3(0.32, 0.38, 0.32), lit("#ffd18a"), false)
	# Caged ceiling lamp frame + weather station gear box tucked against a footing.
	_cast_shadow = false
	box(Vector3(0.0, 3.46, 0.0), Vector3(0.42, 0.06, 0.42), dark_wood, false)
	box(Vector3(0.0, 3.04, 0.0), Vector3(0.38, 0.05, 0.38), dark_wood, false)
	box(Vector3(2.55, 0.72, 1.95), Vector3(0.68, 0.44, 0.52), paint("#6c7c66"), false, Vector3(0.0, 18.0, 0.0))
	_add_pumpkin(Vector3(-2.15, 0.50, 2.65), 0.76, -24.0)
	_cast_shadow = true
	shelter("TowerBase", Vector3(0.0, 1.75, 0.0), Vector3(4.9, 3.45, 4.9))

	for tier: int in 3:
		var y0 := 3.8 + float(tier) * 2.9
		var dir := 1.0 if tier % 2 == 0 else -1.0
		beam(Vector3(-1.1 * dir, y0, -0.7), Vector3(1.1 * dir, y0 + 2.8, 0.7), 0.24, timber)
		box(Vector3(1.1 * dir, y0 + 2.8, 0.0), Vector3(1.2, 0.16, 2.2), dark_wood, false)

	box(Vector3(0.0, 12.65, 0.0), Vector3(5.6, 0.30, 5.6), dark_wood)
	for s: float in [-2.68, 2.68]:
		box(Vector3(s, 13.65, 0.0), Vector3(0.12, 0.12, 5.5), timber, false)
		box(Vector3(0.0, 13.65, s), Vector3(5.5, 0.12, 0.12), timber, false)
		box(Vector3(s, 13.20, 0.0), Vector3(0.10, 0.10, 5.5), timber, false)
		box(Vector3(0.0, 13.20, s), Vector3(5.5, 0.10, 0.10), timber, false)
		for p: float in [-2.68, -0.9, 0.9, 2.68]:
			box(Vector3(s, 13.15, p), Vector3(0.12, 1.0, 0.12), dark_wood, false)
			box(Vector3(p, 13.15, s), Vector3(0.12, 1.0, 0.12), dark_wood, false)

	box(Vector3(0.0, 13.45, 0.0), Vector3(3.6, 1.35, 3.6), cab_wall)
	box(Vector3(0.0, 14.65, 0.0), Vector3(3.45, 1.15, 3.45), lit("#ffc37c"), false)
	for x: float in [-1.75, 0.0, 1.75]:
		for z: float in [-1.75, 1.75]:
			box(Vector3(x, 14.65, z), Vector3(0.16, 1.25, 0.16), dark_wood, false)
			box(Vector3(z, 14.65, x), Vector3(0.16, 1.25, 0.16), dark_wood, false)
	box(Vector3(0.0, 15.35, 0.0), Vector3(4.5, 0.28, 4.5), dark_wood, false)
	tube(Vector3(0.0, 16.3, 0.0), 3.1, 1.75, roof, 0.08)
	tube(Vector3(0.0, 17.85, 0.0), 0.07, 1.6, dark_wood)
	# Roof anemometer cross-bars & cups on the lookout peak.
	_cast_shadow = false
	box(Vector3(0.0, 18.18, 0.0), Vector3(1.45, 0.05, 0.05), dark_wood, false)
	box(Vector3(0.0, 18.18, 0.0), Vector3(0.05, 0.05, 1.45), dark_wood, false)
	_cast_shadow = true
	tube(Vector3(0.0, 18.75, 0.0), 0.18, 0.28, lit("#ff5e5b"))
	label("LOOKOUT 04", Vector3(0.0, 13.35, 1.86), 0.44, "#2f3d44")
	label("LOOKOUT 04", Vector3(0.0, 13.35, -1.86), 0.44, "#2f3d44", 180.0)
	finish_prop("fire_tower")


func ranger_station() -> void:
	start_scene("RangerStation")
	var log_wall := surface("#8b6a52", "wood", 0.34)
	var trim := paint("#3e4847")
	var roof := surface("#4c746c", "shingles_teal", 0.28)
	var stone := surface("#787980", "sidewalk", 0.35)
	var deck := surface("#7b6452", "wood", 0.32)

	box(Vector3(0.0, 2.2, -1.4), Vector3(12.0, 4.4, 7.4), log_wall)
	box(Vector3(0.0, 0.25, -1.4), Vector3(12.3, 0.5, 7.7), stone, false)
	box(Vector3(-6.45, 3.2, -1.4), Vector3(1.15, 6.4, 1.6), stone)
	for side: float in [-1.0, 1.0]:
		box(Vector3(0.0, 5.15, 0.3 + side * 2.9), Vector3(13.0, 0.32, 6.5), roof, true, Vector3(side * 22.0, 0.0, 0.0))
	for i: int in 5:
		box(Vector3(0.0, 4.5 + float(i) * 0.28, -1.4), Vector3(11.9, 0.30, 7.2 - float(i) * 1.4), log_wall, false)

	box(Vector3(0.0, 1.35, 2.34), Vector3(1.5, 2.5, 0.16), trim, false)
	for x: float in [-3.6, 3.6]:
		box(Vector3(x, 2.15, 2.34), Vector3(2.2, 1.45, 0.16), trim, false)
		box(Vector3(x, 2.15, 2.42), Vector3(1.9, 1.15, 0.08), lit("#ffc67d"), false)
		box(Vector3(x, 2.15, 2.47), Vector3(0.10, 1.2, 0.08), trim, false)
		# Draped side curtains inside Ranger Station windows.
		for sx: float in [-0.74, 0.74]:
			box(Vector3(x + sx, 2.15, 2.46), Vector3(0.34, 1.12, 0.04), paint("#5c3a3e"), false)
	# CRT weather monitor glowing cyan on the right desk behind the window.
	box(Vector3(3.35, 1.86, 2.47), Vector3(0.56, 0.44, 0.04), paint("#2d3238"), false)
	box(Vector3(3.32, 1.86, 2.49), Vector3(0.42, 0.32, 0.03), lit("#66e5dc"), false)
	# Trailhead evacuation bulletin board with pinned flyers on the porch wall.
	_cast_shadow = false
	box(Vector3(-1.55, 1.85, 2.38), Vector3(1.18, 0.88, 0.10), trim, false)
	box(Vector3(-1.55, 1.85, 2.44), Vector3(1.02, 0.74, 0.04), paint("#7a5c44"), false)
	box(Vector3(-1.80, 1.96, 2.47), Vector3(0.28, 0.34, 0.02), paint("#f2df9e"), false)
	box(Vector3(-1.42, 1.92, 2.47), Vector3(0.26, 0.30, 0.02), paint("#e8c8b0"), false)
	box(Vector3(-1.60, 1.62, 2.47), Vector3(0.32, 0.22, 0.02), paint("#f2c14e"), false)
	_cast_shadow = true
	for side_x: float in [-6.05, 6.05]:
		box(Vector3(side_x, 2.15, -1.4), Vector3(0.14, 1.35, 2.2), lit("#e6a868"), false)

	box(Vector3(0.0, 0.12, 4.05), Vector3(12.0, 0.24, 3.5), deck, false)
	box(Vector3(0.0, 3.55, 4.15), Vector3(12.5, 0.28, 3.9), roof)
	for x: float in [-5.7, -2.0, 2.0, 5.7]:
		box(Vector3(x, 1.78, 5.65), Vector3(0.24, 3.56, 0.24), trim)
	for x: float in [-3.85, 3.85]:
		box(Vector3(x, 0.95, 5.65), Vector3(3.5, 0.12, 0.14), trim, false)
		box(Vector3(x, 0.45, 5.65), Vector3(3.5, 0.10, 0.12), trim, false)
	box(Vector3(1.25, 2.85, 2.55), Vector3(0.30, 0.36, 0.26), lit("#ffd898"), false)
	# Halloween jack-o'-lanterns flanking the Ranger Station porch steps + stacked firewood.
	_add_pumpkin(Vector3(-2.45, 0.24, 5.25), 0.95, 16.0)
	_add_pumpkin(Vector3(2.45, 0.24, 5.25), 0.85, -14.0)
	_add_pumpkin(Vector3(-4.4, 1.01, 5.65), 0.65, 8.0)
	_cast_shadow = false
	for row: int in 3:
		for col: int in 4:
			tube(Vector3(-6.45, 0.16 + float(row) * 0.20, 0.25 + float(col) * 0.24), 0.09, 0.72, paint("#4d3c33"), 1.0, false, Vector3(0.0, 0.0, 90.0))
	_cast_shadow = true
	box(Vector3(0.0, 3.92, 5.95), Vector3(7.4, 0.85, 0.16), trim, false)
	label("RANGER STATION", Vector3(0.0, 3.93, 6.06), 0.56, "#ffe0a8")
	tube(Vector3(4.5, 7.6, -2.2), 0.08, 4.4, trim)
	box(Vector3(4.5, 9.2, -2.2), Vector3(1.8, 0.08, 0.08), trim, false)
	box(Vector3(4.5, 8.6, -2.2), Vector3(1.2, 0.08, 0.08), trim, false)
	shelter("RangerPorch", Vector3(0.0, 1.75, 4.1), Vector3(11.4, 3.3, 3.3))
	finish_prop("ranger_station")


func camp_shelter() -> void:
	start_scene("CampShelter")
	var timber := surface("#7c604c", "wood", 0.36)
	var dark := paint("#433834")
	var roof := surface("#53756c", "shingles_teal", 0.30)
	var pad := surface("#8f8a82", "sidewalk", 0.34)
	var bench_wood := surface("#9a785c", "wood", 0.38)

	_cast_shadow = false
	box(Vector3(0.0, 0.03, 0.0), Vector3(9.4, 0.06, 6.2), pad, false)
	_cast_shadow = true
	for x: float in [-4.2, 0.0, 4.2]:
		for z: float in [-2.6, 2.6]:
			box(Vector3(x, 1.65, z), Vector3(0.28, 3.3, 0.28), timber)
	for z: float in [-2.6, 2.6]:
		box(Vector3(0.0, 3.25, z), Vector3(9.0, 0.26, 0.26), dark, false)
	for x: float in [-4.2, 0.0, 4.2]:
		box(Vector3(x, 3.25, 0.0), Vector3(0.26, 0.26, 5.5), dark, false)
	for side: float in [-1.0, 1.0]:
		box(Vector3(0.0, 3.92, side * 1.65), Vector3(9.8, 0.26, 3.7), roof, true, Vector3(side * 24.0, 0.0, 0.0))
	for x: float in [-2.1, 2.1]:
		box(Vector3(x, 0.78, 0.0), Vector3(2.2, 0.12, 0.92), bench_wood)
		for s: float in [-0.72, 0.72]:
			box(Vector3(x, 0.44, s), Vector3(2.2, 0.10, 0.34), bench_wood, false)
		for lx: float in [-0.82, 0.82]:
			box(Vector3(x + lx, 0.40, 0.0), Vector3(0.14, 0.76, 1.35), dark, false)
	# Abandoned camp cooler, glowing table lantern, carved pumpkin & eave string bulbs.
	_cast_shadow = false
	box(Vector3(-2.45, 1.05, 0.10), Vector3(0.62, 0.42, 0.40), paint("#c94c42"), false, Vector3(0.0, 12.0, 0.0))
	box(Vector3(-2.45, 1.28, 0.10), Vector3(0.66, 0.08, 0.44), paint("#ece5d5"), false, Vector3(0.0, 12.0, 0.0))
	tube(Vector3(-1.55, 1.02, -0.12), 0.11, 0.28, lit("#ffe08e"))
	tube(Vector3(-1.55, 1.20, -0.12), 0.15, 0.08, dark, 0.5)
	_add_pumpkin(Vector3(2.35, 0.84, 0.12), 0.72, -25.0)
	for gx: float in [-3.1, -1.6, 1.6, 3.1]:
		box(Vector3(gx, 3.04, 2.60), Vector3(0.14, 0.18, 0.14), lit("#ffb252"), false)
		box(Vector3(gx, 3.04, -2.60), Vector3(0.14, 0.18, 0.14), lit("#ffb252"), false)
	_cast_shadow = true
	box(Vector3(0.0, 3.05, 0.0), Vector3(0.28, 0.36, 0.28), lit("#ffd896"), false)
	shelter("PicnicPavilion", Vector3(0.0, 1.68, 0.0), Vector3(8.8, 3.3, 5.6))
	finish_prop("camp_shelter")


func lean_to() -> void:
	start_scene("LeanTo")
	var timber := surface("#775c48", "wood", 0.36)
	var dark := paint("#423632")
	var roof := surface("#5b6d62", "shingles_teal", 0.32)
	var floor_wood := surface("#8b7058", "wood", 0.36)

	box(Vector3(0.0, 0.12, 0.0), Vector3(5.2, 0.24, 3.2), floor_wood, false)
	box(Vector3(0.0, 1.05, -1.55), Vector3(5.3, 2.1, 0.22), timber)
	for sx: float in [-2.58, 2.58]:
		box(Vector3(sx, 1.25, 0.0), Vector3(0.22, 2.5, 3.2), timber)
	for sx: float in [-2.52, 2.52]:
		box(Vector3(sx, 1.55, 1.52), Vector3(0.22, 3.1, 0.22), dark)
	box(Vector3(0.0, 2.68, 0.05), Vector3(5.8, 0.24, 3.9), roof, true, Vector3(-16.0, 0.0, 0.0))
	for row: int in 3:
		for col: int in 3:
			tube(Vector3(3.15, 0.18 + float(row) * 0.24, -0.5 + float(col) * 0.26), 0.11, 0.85, dark, 1.0, false, Vector3(0.0, 0.0, 90.0))
	shelter("LeanToShelter", Vector3(0.0, 1.35, 0.05), Vector3(4.9, 2.6, 3.0))
	finish_prop("lean_to")


func woodland_cabin() -> void:
	start_scene("WoodlandCabin")
	var logs := surface("#7e5f48", "wood", 0.34)
	var trim := paint("#3c3534")
	var roof := surface("#4c6460", "shingles_teal", 0.30)
	var stone := surface("#74757c", "sidewalk", 0.35)

	box(Vector3(0.0, 2.0, -1.1), Vector3(7.4, 4.0, 6.2), logs)
	box(Vector3(3.95, 2.9, -1.1), Vector3(0.95, 5.8, 1.25), stone)
	for side: float in [-1.0, 1.0]:
		box(Vector3(side * 2.15, 4.85, 0.1), Vector3(5.1, 0.28, 9.2), roof, true, Vector3(0.0, 0.0, -side * 30.0))
	for i: int in 5:
		box(Vector3(0.0, 4.15 + float(i) * 0.34, -1.1), Vector3(7.1 - float(i) * 1.35, 0.36, 6.1), logs, false)
	box(Vector3(-1.3, 1.25, 2.04), Vector3(1.25, 2.35, 0.16), trim, false)
	box(Vector3(1.5, 1.95, 2.04), Vector3(1.65, 1.25, 0.16), trim, false)
	box(Vector3(1.5, 1.95, 2.11), Vector3(1.38, 0.98, 0.08), lit("#f0b26e"), false)
	# Cabin window curtains, porch lantern, and porch jack-o'-lantern.
	_cast_shadow = false
	for sx: float in [-0.52, 0.52]:
		box(Vector3(1.5 + sx, 1.95, 2.15), Vector3(0.28, 0.94, 0.04), paint("#5c3a3e"), false)
	box(Vector3(1.5, 1.95, 2.16), Vector3(0.08, 1.0, 0.05), trim, false)
	box(Vector3(-0.32, 2.32, 2.14), Vector3(0.22, 0.28, 0.20), lit("#ffd588"), false)
	_add_pumpkin(Vector3(2.45, 0.20, 3.95), 0.90, -18.0)
	_cast_shadow = true
	box(Vector3(0.0, 0.10, 3.3), Vector3(7.4, 0.20, 2.6), logs, false)
	box(Vector3(0.0, 3.25, 3.35), Vector3(7.8, 0.24, 2.9), roof)
	for x: float in [-3.45, 3.45]:
		box(Vector3(x, 1.62, 4.45), Vector3(0.22, 3.25, 0.22), trim)
	shelter("CabinPorch", Vector3(0.0, 1.6, 3.35), Vector3(6.9, 3.1, 2.55))
	finish_prop("woodland_cabin")


func logging_shed() -> void:
	start_scene("LoggingShed")
	var timber := surface("#715949", "wood", 0.34)
	var rusted := surface("#7c635c", "diamond_plate", 0.28)
	var bark := surface("#5b463b", "wood", 0.42)
	var dark := paint("#3c3534")

	for x: float in [-5.2, -2.4, 0.4]:
		for z: float in [-2.8, 2.8]:
			box(Vector3(x, 1.75, z), Vector3(0.28, 3.5, 0.28), timber)
	box(Vector3(-2.4, 1.75, 2.9), Vector3(5.9, 3.4, 0.20), timber)
	box(Vector3(-2.4, 3.55, 0.0), Vector3(6.4, 0.22, 6.4), rusted, true, Vector3(6.0, 0.0, 0.0))
	box(Vector3(-2.4, 3.22, -2.4), Vector3(0.32, 0.26, 0.26), lit("#ffcb82"), false)
	# Work-bay drums & mounted rusted mill sawblade (visual only).
	_cast_shadow = false
	tube(Vector3(-4.45, 0.52, 2.15), 0.30, 1.02, paint("#8b4a3e"))
	tube(Vector3(-3.72, 0.52, 2.22), 0.30, 1.02, paint("#46646e"))
	tube(Vector3(-2.4, 2.25, 2.74), 0.58, 0.05, paint("#8e979c"), 1.0, false, Vector3(90.0, 0.0, 0.0))
	_cast_shadow = true
	shelter("LoggingShedDry", Vector3(-2.4, 1.68, 0.0), Vector3(5.6, 3.3, 5.6))

	beam(Vector3(3.4, 0.0, -2.7), Vector3(4.2, 2.2, -2.5), 0.26, timber, true)
	beam(Vector3(3.4, 0.0, 2.7), Vector3(4.5, 1.6, 2.4), 0.26, timber, true)
	box(Vector3(2.9, 1.95, 0.0), Vector3(5.4, 0.22, 6.0), rusted, true, Vector3(8.0, 0.0, -28.0))
	for row: int in 3:
		var count := 4 - row
		for col: int in count:
			var z_off := (float(col) - float(count - 1) * 0.5) * 0.62
			tube(Vector3(3.4, 0.30 + float(row) * 0.50, z_off), 0.28, 4.4, bark, 0.96, false, Vector3(0.0, 0.0, 90.0))
	collider(Vector3(3.4, 0.75, 0.0), Vector3(4.4, 1.5, 2.6))
	box(Vector3(5.6, 0.14, -1.6), Vector3(2.4, 0.14, 0.45), dark, false, Vector3(0.0, 22.0, 0.0))
	finish_prop("logging_shed")


func footbridge() -> void:
	start_scene("Footbridge")
	var plank := surface("#8c6d54", "wood", 0.36)
	var beam_wood := paint("#4e3e35")
	var stone := surface("#7a7d80", "sidewalk", 0.34)
	var iron := paint("#242830")

	box(Vector3(0.0, -0.08, 0.0), Vector3(11.4, 0.24, 3.6), plank)
	for z: float in [-1.45, 0.0, 1.45]:
		box(Vector3(0.0, -0.34, z), Vector3(11.0, 0.32, 0.28), beam_wood, false)
	for x: float in [-4.8, 4.8]:
		box(Vector3(x, -1.2, 0.0), Vector3(1.2, 2.2, 4.0), stone, false)
	for z: float in [-1.72, 1.72]:
		for x: float in [-4.8, -2.4, 0.0, 2.4, 4.8]:
			box(Vector3(x, 0.58, z), Vector3(0.18, 1.25, 0.18), beam_wood, false)
		box(Vector3(0.0, 1.08, z), Vector3(10.0, 0.12, 0.14), plank, false)
		box(Vector3(0.0, 0.56, z), Vector3(10.0, 0.10, 0.12), plank, false)
		collider(Vector3(0.0, 0.55, z), Vector3(10.2, 1.1, 0.24))
	# Twin wooden bridge-entry lantern posts with wrought-iron cages & Halloween pumpkins.
	_cast_shadow = false
	for x: float in [-4.8, 4.8]:
		box(Vector3(x, 1.55, 1.72), Vector3(0.18, 1.15, 0.18), beam_wood, false)
		box(Vector3(x, 2.24, 1.72), Vector3(0.28, 0.34, 0.28), lit("#ffd28a"), false)
		box(Vector3(x, 2.48, 1.72), Vector3(0.44, 0.10, 0.44), iron, false)
		box(Vector3(x, 2.04, 1.72), Vector3(0.36, 0.06, 0.36), iron, false)
		for cx: float in [-0.15, 0.15]:
			for cz: float in [-0.15, 0.15]:
				box(Vector3(x + cx, 2.26, 1.72 + cz), Vector3(0.04, 0.38, 0.04), iron, false)
		_add_pumpkin(Vector3(x, 0.04, -1.35), 0.78, 90.0 if x < 0.0 else -90.0)
	_cast_shadow = true
	finish_prop("footbridge")


func fallen_log() -> void:
	start_scene("FallenLog")
	var bark := surface("#5b463c", "wood", 0.42)
	var moss := surface("#4c6449", "forest_floor", 0.45)
	_cast_shadow = false
	tube(Vector3(0.0, 0.42, 0.0), 0.44, 5.6, bark, 0.82, false, Vector3(0.0, 0.0, 90.0))
	tube(Vector3(-2.75, 0.55, 0.0), 0.62, 0.65, bark, 0.72, false, Vector3(0.0, 0.0, 76.0))
	beam(Vector3(0.9, 0.55, 0.15), Vector3(1.8, 1.15, 0.65), 0.18, bark)
	box(Vector3(-0.4, 0.83, 0.0), Vector3(3.6, 0.10, 0.48), moss, false)
	_cast_shadow = true
	collider(Vector3(0.0, 0.46, 0.0), Vector3(5.6, 0.92, 0.92))
	finish_prop("fallen_log")


func rock_outcrop() -> void:
	start_scene("RockOutcrop")
	var stone := surface("#666c75", "sidewalk", 0.30)
	var moss := surface("#4a624b", "forest_floor", 0.38)
	_cast_shadow = false
	box(Vector3(0.0, 0.85, 0.0), Vector3(2.8, 1.9, 2.3), stone, true, Vector3(6.0, 14.0, -8.0))
	box(Vector3(0.0, 1.78, 0.0), Vector3(2.2, 0.24, 1.8), moss, false, Vector3(6.0, 14.0, -8.0))
	box(Vector3(1.55, 0.55, 0.75), Vector3(1.8, 1.25, 1.6), stone, true, Vector3(-10.0, -24.0, 12.0))
	box(Vector3(-1.35, 0.48, -0.65), Vector3(1.6, 1.1, 1.5), stone, true, Vector3(11.0, 32.0, 7.0))
	_cast_shadow = true
	finish_prop("rock_outcrop")


# ==============================================================================
# LEVEL GEOMETRY & SECTIONS
# ==============================================================================

func _trail_ribbon(a: Vector2, b: Vector2, width: float, mat: Material, y: float = 0.025) -> void:
	var mid := (a + b) * 0.5
	var length := a.distance_to(b) + width * 0.45
	var yaw := rad_to_deg(atan2(b.x - a.x, b.y - a.y))
	box(Vector3(mid.x, y, mid.y), Vector3(width, 0.04, length), mat, false, Vector3(0.0, yaw, 0.0))


func terrain_and_trails() -> void:
	section("ForestGround")
	_cast_shadow = false
	var floor_mat := surface("#9ea492", "forest_floor", 0.20)
	# East forest floor. The strip along Mill Creek is split so each bank cut
	# is a notch in the ground, not a ramp squeezed into the creek bed.
	var main_w := 64.0 - BANK_CUT_TOP
	box(Vector3(BANK_CUT_TOP + main_w * 0.5, -1.55, 0.0), Vector3(main_w, 3.1, 128.0), floor_mat)
	var strip_w := BANK_CUT_TOP + 42.5
	var z0 := -64.0
	var cuts: Array = BANK_CUTS.duplicate()
	cuts.append(64.0 + BANK_CUT_HALF)
	for cut_z: float in cuts:
		var z1 := cut_z - BANK_CUT_HALF
		box(Vector3(-42.5 + strip_w * 0.5, -1.55, (z0 + z1) * 0.5), Vector3(strip_w, 3.1, z1 - z0), floor_mat)
		z0 = cut_z + BANK_CUT_HALF
	box(Vector3(-57.5, -1.55, 0.0), Vector3(13.0, 3.1, 128.0), floor_mat)

	# Mossy churchyard lawn (fits neatly inside the stone cemetery walls) & organic campground meadow
	var cemetery_grass := surface("#6f8268", "grass", 0.20)
	box(Vector3(46.6, 0.012, -24.0), Vector3(29.2, 0.024, 55.6), cemetery_grass, false)
	var camp_grass := surface("#77866a", "grass", 0.20)
	tube(Vector3(-12.0, 0.010, -38.0), 12.0, 0.022, camp_grass)
	tube(Vector3(-22.0, 0.010, -40.0), 8.0, 0.022, camp_grass)
	tube(Vector3(-2.0, 0.010, -36.0), 8.5, 0.022, camp_grass)

	section("TrailsAndRoads")
	var gravel := surface("#b6aca0", "dirt_trail", 0.24)
	var dirt := surface("#9a8b7b", "dirt_trail", 0.26)

	# Main Gravel Logging Road
	_trail_ribbon(Vector2(-64, 32), Vector2(-30, 32), 6.4, gravel, 0.026)
	_trail_ribbon(Vector2(-30, 32), Vector2(-4, 33), 6.8, gravel, 0.026)
	_trail_ribbon(Vector2(-4, 33), Vector2(16, 29), 6.4, gravel, 0.026)
	_trail_ribbon(Vector2(16, 29), Vector2(40, 21), 6.0, gravel, 0.026)
	_trail_ribbon(Vector2(40, 21), Vector2(64, 15), 5.8, gravel, 0.026)
	box(Vector3(-11.0, 0.024, 35.5), Vector3(22.0, 0.04, 11.5), gravel, false)

	# Chapel Spur Road & Dirt Parking Lot
	_trail_ribbon(Vector2(12, 29), Vector2(18, 6), 5.2, gravel, 0.024)
	_trail_ribbon(Vector2(18, 6), Vector2(20, -16), 5.4, gravel, 0.024)
	box(Vector3(20.0, 0.024, -22.5), Vector3(17.5, 0.04, 15.5), gravel, false)

	# Winding Dirt Woodland Trails
	_trail_ribbon(Vector2(-5, 33), Vector2(-9, 14), 4.6, dirt, 0.022)
	_trail_ribbon(Vector2(-9, 14), Vector2(-12, -4), 4.6, dirt, 0.022)
	_trail_ribbon(Vector2(-12, -4), Vector2(-12, -36), 4.6, dirt, 0.022)
	_trail_ribbon(Vector2(-56.5, -2), Vector2(-12, -4), 4.2, dirt, 0.022)
	_trail_ribbon(Vector2(-12, -4), Vector2(16, -20), 4.2, dirt, 0.022)
	_trail_ribbon(Vector2(-56.5, -34), Vector2(-12, -38), 4.6, dirt, 0.022)
	_trail_ribbon(Vector2(-8, -38), Vector2(22, -33), 4.2, dirt, 0.022)
	_trail_ribbon(Vector2(44, 19), Vector2(44, 2), 4.6, dirt, 0.022)
	_trail_ribbon(Vector2(26, -22), Vector2(36, -22), 4.4, dirt, 0.022)
	_trail_ribbon(Vector2(24, -34), Vector2(36, -34), 4.0, dirt, 0.022)
	_trail_ribbon(Vector2(-56.5, -58), Vector2(-56.5, 58), 3.6, dirt, 0.022)
	tube(Vector3(-12.0, 0.014, -4.0), 8.2, 0.028, dirt)
	box(Vector3(34.0, 0.022, 33.0), Vector3(20.0, 0.04, 14.0), dirt, false)
	_cast_shadow = true


func creek() -> void:
	section("MillCreek")
	var stone := surface("#888b92", "sidewalk", 0.32)
	var moss_stone := surface("#66766a", "sidewalk", 0.30)
	var gravel := surface("#b6aca0", "dirt_trail", 0.24)

	_cast_shadow = false
	box(Vector3(-46.75, -3.05, 0.0), Vector3(8.8, 0.4, 128.0), stone)
	box(Vector3(-46.75, -2.55, 0.0), Vector3(8.5, 0.06, 128.0), surface("#5f9ca1", "water", 0.17), false)
	# Acid creek water (puddle layer): wading the bed always exposes you. The
	# concrete aprons under the two road culverts stay dry, so the culverts
	# are real shelter with an exit up and down the bed.
	var water := add(part, Area3D.new(), "CreekWater") as Area3D
	water.collision_layer = 16
	water.collision_mask = 0
	water.monitoring = false
	var wet_from := -64.0
	var dry_spans: Array = []
	for culvert_z: float in CULVERTS:
		dry_spans.append(Vector2(culvert_z - APRON_HALF, culvert_z + APRON_HALF))
	dry_spans.append(Vector2(64.0, 64.0))
	for dry: Vector2 in dry_spans:
		if dry.x > wet_from:
			var shape := BoxShape3D.new()
			shape.size = Vector3(8.4, 0.88, dry.x - wet_from)
			var hit := add(water, CollisionShape3D.new(), "Waterline") as CollisionShape3D
			hit.shape = shape
			hit.position = Vector3(-46.75, -2.70, (wet_from + dry.x) * 0.5)
		wet_from = dry.y

	# Mossy rocky retaining banks along creek sides (east runs stop at the cuts)
	for z: float in [-50.0, -18.0, 14.0, 48.0]:
		box(Vector3(-51.1, -1.5, z), Vector3(0.45, 2.8, 18.0), moss_stone, false)
	for run: Vector2 in [Vector2(-60.0, -55.5), Vector2(-48.5, -40.0), Vector2(38.0, 46.5), Vector2(53.5, 58.0)]:
		box(Vector3(-42.4, -1.5, (run.x + run.y) * 0.5), Vector3(0.45, 2.8, run.y - run.x), moss_stone, false)
	_cast_shadow = true
	bank_cuts(stone)
	log_crossings()

	# Two stone/timber Culvert Crossings (North Z = -34, South Z = +32)
	for z: float in CULVERTS:
		box(Vector3(-46.75, -0.15, z), Vector3(9.0, 0.36, 7.8), stone)
		_cast_shadow = false
		box(Vector3(-46.75, 0.035, z), Vector3(9.0, 0.04, 6.2), gravel, false)
		_cast_shadow = true
		for s: float in [-1.0, 1.0]:
			box(Vector3(-46.75, 0.42, z + s * 3.72), Vector3(9.0, 0.78, 0.34), moss_stone)
			# Keep the piers beside the banks and the bed approaches clear.
			for x: float in [-50.6, -42.9]:
				box(Vector3(x, -1.48, z + s * 3.75), Vector3(0.58, 2.65, 0.52), stone)
		# Dry concrete apron under the deck, eased in from the bed at both ends.
		box(Vector3(-46.75, -2.75, z), Vector3(8.5, 0.6, APRON_HALF * 2.0 - 3.2), stone)
		for s: float in [-1.0, 1.0]:
			var ease_len := 1.75
			var rise := 0.4
			var ang := rad_to_deg(atan2(rise, ease_len))
			var mid_z := z + s * (APRON_HALF - 1.6 + ease_len * 0.5 - 0.05)
			box(Vector3(-46.75, -2.85 + rise * 0.5 - 0.3, mid_z), Vector3(8.5, 0.6, ease_len + 0.1), stone, true, Vector3(s * ang, 0.0, 0.0))
		shelter("Culvert", Vector3(-46.75, -1.40, z), Vector3(8.2, 2.1, 7.6))

	# Central Wooden Footbridge at Z = -2 + warm bridge lantern light
	prop("footbridge", Vector3(-46.75, 0.04, -2.0))
	lamp(Vector3(-42.5, 2.6, 0.0), "#ffbe74")


	# Distant Landmark: Municipal Water Tower on the west wooded rise
	prop("municipal_tank", Vector3(-56.5, 0.0, -47.0), 20.0)

	# Organic mossy boulders framing the creek banks and footbridge
	prop("rock_outcrop", Vector3(-41.2, -0.2, 3.2), 18.0)
	prop("rock_outcrop", Vector3(-52.6, -0.2, -7.0), -25.0)
	prop("rock_outcrop", Vector3(-52.4, -0.2, 9.5), 42.0)
	prop("rock_outcrop", Vector3(-39.5, -0.2, -45.5), -12.0)


## East-bank cuts: notches in the bank with a ~20 degree dirt ramp from the
## forest floor down to the creek bed, so the bed always has a way out within
## ~15 m and never pinches beside a wall.
func bank_cuts(stone: Material) -> void:
	var dirt := surface("#8f7f70", "dirt_trail", 0.26)
	var run := BANK_CUT_TOP + 42.5
	var theta := atan2(2.85, run)
	var bottom_x := -43.3
	var drop := 2.85 * (BANK_CUT_TOP - bottom_x) / run
	var length := Vector2(BANK_CUT_TOP - bottom_x, drop).length()
	var mid := Vector2((BANK_CUT_TOP + bottom_x) * 0.5, -drop * 0.5)
	var normal := Vector2(-sin(theta), cos(theta))
	var t := 0.7
	for cut_z: float in BANK_CUTS:
		var c := mid - normal * (t * 0.5)
		box(Vector3(c.x, c.y, cut_z), Vector3(length, t, BANK_CUT_HALF * 2.0), dirt, true, Vector3(0.0, 0.0, rad_to_deg(theta)))
		# Dry-stone walls line both edges of the cut, so its rim is a wall to
		# slide along, never a shin-high lip at the top corners.
		var wall_from := -42.5
		var wall_to := BANK_CUT_TOP + 1.2
		for s: float in [-1.0, 1.0]:
			box(Vector3((wall_from + wall_to) * 0.5, 0.35, cut_z + s * (BANK_CUT_HALF + 0.25)), Vector3(wall_to - wall_from, 1.1, 0.5), stone)


## Storm-felled pines the rangers squared off and laid across the creek's
## two tails: a second way off each west-bank strip, flush with the ground.
func log_crossings() -> void:
	var bark := surface("#5b463b", "wood", 0.42)
	var plank := surface("#8a6c52", "wood", 0.36)
	var rope := paint("#b79f74")
	for log_z: float in LOG_CROSSINGS:
		collider(Vector3(-46.75, -0.15, log_z), Vector3(10.9, 0.3, 2.4))
		_cast_shadow = false
		for s: float in [-1.0, 1.0]:
			tube(Vector3(-46.75, -0.58, log_z + s * 0.6), 0.56, 12.2, bark, 0.92, false, Vector3(0.0, 0.0, 90.0))
		for k: int in 13:
			var x := -52.0 + float(k) * 0.88
			box(Vector3(x, -0.04, log_z), Vector3(0.8, 0.08, 2.3), plank, false, Vector3(0.0, float((k * 7) % 5) - 2.0, 0.0))
		# Rope hand-line on the downstream side (posts sit outside the deck).
		for x: float in [-51.6, -46.75, -41.9]:
			box(Vector3(x, 0.45, log_z + 1.32), Vector3(0.12, 1.0, 0.12), bark, false)
		box(Vector3(-46.75, 0.9, log_z + 1.32), Vector3(9.8, 0.035, 0.035), rope, false)
		_cast_shadow = true


func chapel_and_cemetery() -> void:
	section("WaysideGrounds")
	prop("wayside_chapel", Vector3(24.0, 0.0, -47.0), 0.0)
	prop("lowell_mausoleum", Vector3(47.0, 0.0, -4.0), 180.0)

	lamp(Vector3(24.0, 3.2, -35.2), "#ffc07a")
	lamp(Vector3(47.0, 3.6, -10.0), "#ffaa68")

	var timber := surface("#6a5446", "wood", 0.35)
	_cast_shadow = false
	for z: float in [-26.0, -21.0, -16.5]:
		box(Vector3(12.2, 0.14, z), Vector3(0.32, 0.28, 3.2), timber, false)
	_cast_shadow = true
	for x: float in [15.4, 18.6]:
		box(Vector3(x, 1.25, -31.5), Vector3(0.18, 2.5, 0.18), timber)
	box(Vector3(17.0, 1.85, -31.5), Vector3(3.8, 1.25, 0.18), paint("#3f4c4f"))
	label("WAYSIDE CHAPEL", Vector3(17.0, 2.02, -31.38), 0.36, "#f4d7ab")
	label("EST. 1891", Vector3(17.0, 1.56, -31.38), 0.26, "#d9b98c")

	# Old parked cars in the chapel dirt lot
	model("cars", "sedan", Vector3(14.5, 0.0, -25.8), 4.6, 82.0, true, "#8ea4ad")
	model("cars", "truck", Vector3(14.8, 0.0, -17.5), 5.0, 96.0, true, "#b38d6f")
	model("cars", "van", Vector3(26.5, 0.0, -14.8), 5.0, -15.0, true, "#9db3a6")

	var gravel := surface("#a9a2a8", "dirt_trail", 0.28)
	_cast_shadow = false
	box(Vector3(47.0, 0.022, -30.5), Vector3(3.0, 0.04, 43.0), gravel, false)
	_cast_shadow = true

	# Mossy Stone Walls surrounding the cemetery (with generous gates for kiting!)
	var stone_wall := surface("#777e78", "sidewalk", 0.32)
	var moss_cap := surface("#536852", "forest_floor", 0.36)
	var wall_runs: Array[Array] = [
		[Vector3(31.8, 0.65, -45.0), Vector3(0.65, 1.3, 13.0)],
		[Vector3(31.8, 0.65, -28.0), Vector3(0.65, 1.3, 5.2)],
		[Vector3(31.8, 0.65, -7.5), Vector3(0.65, 1.3, 21.0)],
		# North wall, split by the back gate onto the candle walk.
		[Vector3(38.025, 0.65, -52.0), Vector3(11.95, 1.3, 0.65)],
		[Vector3(55.775, 0.65, -52.0), Vector3(11.55, 1.3, 0.65)],
		# Spur wall from the back gate to the treeline: closes the dead-end
		# strip behind the cemetery's north-east corner.
		[Vector3(50.3, 0.65, -57.65), Vector3(0.65, 1.3, 10.7)],
		[Vector3(36.0, 0.65, 4.2), Vector3(8.5, 1.3, 0.65)],
		[Vector3(54.5, 0.65, 4.2), Vector3(14.0, 1.3, 0.65)],
	]
	for run: Array in wall_runs:
		var pos: Vector3 = run[0]
		var sz: Vector3 = run[1]
		box(pos, sz, stone_wall)
		_cast_shadow = false
		box(pos + Vector3(0.0, sz.y * 0.5 + 0.06, 0.0), Vector3(sz.x + 0.14, 0.14, sz.z + 0.14), moss_cap, false)
		_cast_shadow = true
	# Join the east wall hull to the treeline barrier. Recast otherwise
	# leaves walkable slivers around the back and on top of the stone wall.
	box(Vector3(61.5, 0.65, -24.0), Vector3(0.65, 1.3, 56.0), stone_wall, false)
	_cast_shadow = false
	box(Vector3(61.5, 1.36, -24.0), Vector3(0.79, 0.14, 56.14), moss_cap, false)
	_cast_shadow = true
	collider(Vector3(61.5875, 0.65, -23.9), Vector3(0.825, 1.3, 56.85))

	for pier: Vector3 in [
		Vector3(31.8, 0.0, -38.3), Vector3(31.8, 0.0, -30.7),
		Vector3(31.8, 0.0, -25.3), Vector3(31.8, 0.0, -18.2),
		Vector3(40.3, 0.0, 4.2), Vector3(47.6, 0.0, 4.2),
		Vector3(43.7, 0.0, -52.0), Vector3(50.3, 0.0, -52.0),
	]:
		_no_shadow_model("graveyard", "pillar-square", pier, 1.25)

	# Gravestones arranged along outer edges (keeping the ~26m center wide open for Cumulus!)
	var stones: Array[String] = ["gravestone-round", "gravestone-cross", "gravestone-wide", "gravestone-bevel", "gravestone-broken", "gravestone-roof"]
	for i: int in 6:
		var z := -46.0 + float(i) * 6.8
		_no_shadow_model("graveyard", stones[i % stones.size()], Vector3(34.6, 0.0, z), 1.4, float(i) * 4.0)
		_no_shadow_model("graveyard", stones[(i + 2) % stones.size()], Vector3(58.6, 0.0, z), 1.45, -float(i) * 5.0)
	var back_row: Array[float] = [36.8, 40.8, 53.2, 56.4]
	for i: int in 4:
		_no_shadow_model("graveyard", stones[(i + 1) % stones.size()], Vector3(back_row[i], 0.0, -49.2), 1.5, float(i - 2) * 6.0)

	_no_shadow_model("graveyard", "bench", Vector3(36.0, 0.0, -12.0), 2.8, 90.0)
	_no_shadow_model("graveyard", "bench", Vector3(55.5, 0.0, -18.0), 2.8, -90.0)
	_no_shadow_model("graveyard", "lightpost-single", Vector3(40.5, 0.0, -10.5), 1.6)
	for corner: Vector3 in [Vector3(32.37, 0.0, -51.40), Vector3(60.97, 0.0, -51.40), Vector3(60.97, 0.0, 3.65)]:
		model("graveyard", "pine-crooked", corner, 4.8, corner.x * 3.0, false)
		collider(corner + Vector3(0.0, 1.6, 0.0), Vector3(0.7, 3.2, 0.7))


func ranger_trailhead() -> void:
	section("RangerTrailhead")
	prop("ranger_station", Vector3(-14.0, 0.0, 45.0), 180.0)
	lamp(Vector3(-14.0, 3.1, 40.5), "#ffb86e")

	model("cars", "suv", Vector3(-24.5, 0.0, 41.5), 4.7, 16.0, true, "#6b8576")

	# Double-sided Wooden Trailhead Welcome Sign ("MAPLE HOLLOW / STATE FOREST")
	var timber := surface("#5f4c42", "wood", 0.35)
	for x: float in [2.2, 7.0]:
		box(Vector3(x, 1.55, 39.2), Vector3(0.24, 3.1, 0.24), timber)
	box(Vector3(4.6, 2.2, 39.2), Vector3(5.8, 1.95, 0.28), paint("#384a45"))
	box(Vector3(4.6, 3.25, 39.2), Vector3(6.2, 0.22, 0.56), surface("#6c584c", "wood"), false)
	# North face (facing trailhead & logging road)
	label("MAPLE HOLLOW", Vector3(4.6, 2.48, 39.02), 0.56, "#f5d7a6", 180.0)
	label("STATE FOREST", Vector3(4.6, 1.76, 39.02), 0.36, "#d4c39d", 180.0)
	# South face (readable from behind too!)
	label("MAPLE HOLLOW", Vector3(4.6, 2.48, 39.38), 0.56, "#f5d7a6", 0.0)
	label("STATE FOREST", Vector3(4.6, 1.76, 39.38), 0.36, "#d4c39d", 0.0)

	var rail_wood := surface("#775e4b", "wood", 0.36)
	_cast_shadow = false
	for i: int in 4:
		var x := -34.0 + float(i) * 3.6
		box(Vector3(x, 0.55, 36.8), Vector3(0.18, 1.1, 0.18), rail_wood, false)
	box(Vector3(-28.6, 0.85, 36.8), Vector3(11.0, 0.12, 0.12), rail_wood, false)
	box(Vector3(-28.6, 0.42, 36.8), Vector3(11.0, 0.12, 0.12), rail_wood, false)
	_cast_shadow = true
	collider(Vector3(-28.6, 0.55, 36.8), Vector3(11.2, 1.1, 0.28))
	# The logging road's two exits are closed by ranger roadblocks (district_edge()).


func tower_clearing() -> void:
	section("FireTowerClearing")
	prop("fire_tower", Vector3(-12.0, 0.0, -4.0), 12.0)
	lamp(Vector3(-12.0, 3.1, -4.0), "#ffbc72")

	var post := paint("#5b493f")
	box(Vector3(-4.8, 1.25, 2.2), Vector3(0.18, 2.5, 0.18), post)
	box(Vector3(-4.2, 2.15, 2.2), Vector3(1.5, 0.28, 0.08), post, false, Vector3(0.0, -25.0, 0.0))
	box(Vector3(-5.4, 1.78, 2.2), Vector3(1.5, 0.28, 0.08), post, false, Vector3(0.0, 15.0, 0.0))

	prop("rock_outcrop", Vector3(-21.0, 0.0, -10.5), 25.0)
	prop("rock_outcrop", Vector3(-2.5, 0.0, -12.5), -40.0)
	prop("fallen_log", Vector3(-19.5, 0.0, 4.5), 28.0)
	prop("fallen_log", Vector3(-1.0, 0.0, 6.0), -22.0)


func campground_and_cabins() -> void:
	section("Campground")
	prop("camp_shelter", Vector3(-12.0, 0.0, -38.0), 0.0)
	lamp(Vector3(-12.0, 3.0, -38.0), "#ffbe76")

	prop("lean_to", Vector3(-28.0, 0.0, -46.0), 40.0)
	prop("lean_to", Vector3(-30.0, 0.0, 12.0), 95.0)

	prop("woodland_cabin", Vector3(2.0, 0.0, -51.0), 8.0)
	prop("woodland_cabin", Vector3(-28.0, 0.0, 21.0), 172.0)

	# Stone Campfire Ring with glowing embers & log benches at (-4, -30)
	var stone := surface("#777a80", "sidewalk", 0.35)
	var bark := surface("#5b463b", "wood", 0.42)
	_cast_shadow = false
	for i: int in 10:
		var a := float(i) * TAU / 10.0
		box(Vector3(-4.0 + cos(a) * 1.15, 0.18, -30.0 + sin(a) * 1.15), Vector3(0.42, 0.36, 0.38), stone, false, Vector3(0.0, rad_to_deg(-a), 0.0))
	tube(Vector3(-4.0, 0.12, -30.0), 0.72, 0.20, lit("#f0743d"))
	box(Vector3(-4.0, 0.22, -30.0), Vector3(0.95, 0.18, 0.18), paint("#332a28"), false, Vector3(0.0, 30.0, 0.0))
	box(Vector3(-4.0, 0.24, -30.0), Vector3(0.95, 0.18, 0.18), paint("#332a28"), false, Vector3(0.0, -40.0, 0.0))
	collider(Vector3(-4.0, 0.25, -30.0), Vector3(2.3, 0.5, 2.3), Vector3.ZERO, true)
	tube(Vector3(-4.0, 0.26, -26.8), 0.24, 2.8, bark, 1.0, false, Vector3(0.0, 0.0, 90.0))
	collider(Vector3(-4.0, 0.26, -26.8), Vector3(2.8, 0.52, 0.52))
	tube(Vector3(-0.8, 0.26, -30.0), 0.24, 2.6, bark, 1.0, false, Vector3(90.0, 0.0, 0.0))
	collider(Vector3(-0.8, 0.26, -30.0), Vector3(0.52, 0.52, 2.6))
	_cast_shadow = true


func logging_yard() -> void:
	section("LoggingYard")
	prop("logging_shed", Vector3(34.0, 0.0, 35.0), -18.0)
	lamp(Vector3(32.5, 3.0, 33.5), "#ffb86c")

	model("cars", "tractor", Vector3(45.5, 0.0, 31.0), 4.6, -42.0, true, "#c28658")
	var bark := surface("#5b463b", "wood", 0.42)
	for pile_pos: Vector3 in [Vector3(23.5, 0.0, 38.5), Vector3(41.5, 0.0, 23.0)]:
		for row: int in 3:
			var count := 4 - row
			for col: int in count:
				var off := (float(col) - float(count - 1) * 0.5) * 0.56
				tube(pile_pos + Vector3(0.0, 0.28 + float(row) * 0.46, off), 0.26, 4.2, bark, 0.96, false, Vector3(0.0, 0.0, 90.0))
		collider(pile_pos + Vector3(0.0, 0.68, 0.0), Vector3(4.2, 1.36, 2.3))

	# Scattered fallen logs & rocky outcrops in the woods (great tactical cover!)
	prop("fallen_log", Vector3(26.0, 0.0, 10.0), 34.0)
	prop("fallen_log", Vector3(10.0, 0.0, 17.0), -18.0)
	prop("fallen_log", Vector3(28.0, 0.0, -5.0), 75.0)
	prop("fallen_log", Vector3(5.0, 0.0, -28.0), 12.0)
	prop("fallen_log", Vector3(-22.0, 0.0, -26.0), -35.0)
	prop("fallen_log", Vector3(-29.5, 0.0, -15.5), 62.0)
	prop("fallen_log", Vector3(14.0, 0.0, 47.0), -8.0)
	prop("fallen_log", Vector3(-30.0, 0.0, 47.5), 40.0)

	prop("rock_outcrop", Vector3(12.0, 0.0, -4.0), 15.0)
	prop("rock_outcrop", Vector3(32.0, 0.0, 18.0), -30.0)
	prop("rock_outcrop", Vector3(-18.0, 0.0, 16.0), 50.0)
	prop("rock_outcrop", Vector3(-26.5, 0.0, -29.5), -15.0)
	prop("rock_outcrop", Vector3(4.0, 0.0, -42.0), 72.0)
	prop("rock_outcrop", Vector3(52.0, 0.0, 44.0), -55.0)


func _add_batched_pine(p: Vector3, h: float, bark: Material, crown: Material, with_collider: bool) -> void:
	tube(p + Vector3(0.0, h * 0.22, 0.0), 0.26, h * 0.44, bark, 0.65)
	tube(p + Vector3(0.0, h * 0.44, 0.0), h * 0.29, h * 0.42, crown, 0.16)
	tube(p + Vector3(0.0, h * 0.68, 0.0), h * 0.23, h * 0.38, crown, 0.14)
	tube(p + Vector3(0.0, h * 0.88, 0.0), h * 0.15, h * 0.30, crown, 0.03)
	if with_collider:
		collider(p + Vector3(0.0, 1.8, 0.0), Vector3(0.72, 3.6, 0.72), Vector3.ZERO, true)


func _add_batched_oak(p: Vector3, h: float, bark: Material, crown: Material, yaw_rad: float, with_collider: bool) -> void:
	tube(p + Vector3(0.0, h * 0.24, 0.0), 0.36, h * 0.48, bark, 0.68)
	tube(p + Vector3(0.0, h * 0.68, 0.0), h * 0.30, h * 0.36, crown, 0.55)
	for k: int in 3:
		var a := yaw_rad + float(k) * TAU / 3.0
		var off := Vector3(cos(a) * h * 0.17, h * (0.56 + 0.05 * float(k)), sin(a) * h * 0.17)
		tube(p + off, h * 0.20, h * 0.28, crown, 0.62)
	if with_collider:
		collider(p + Vector3(0.0, 1.8, 0.0), Vector3(0.84, 3.6, 0.84), Vector3.ZERO, true)


func _add_fern(p: Vector3, scale_f: float, mat: Material, yaw_deg: float) -> void:
	for k: int in 3:
		var yaw := yaw_deg + float(k) * 60.0
		var rad := deg_to_rad(yaw)
		var dir := Vector3(sin(rad), 0.0, cos(rad))
		box(p + Vector3(0.0, 0.28 * scale_f, 0.0) + dir * (0.26 * scale_f),
			Vector3(0.24 * scale_f, 0.04, 0.95 * scale_f), mat, false, Vector3(-28.0, yaw, 0.0))


## A clump of three young spruce whose needles reach the ground: it blocks
## eye-level sight (and the spawn director's hidden check) where the mature
## forest is all bare trunks. One round collider, no canopy shelter.
func _add_thicket(p: Vector2, seed_i: int, bark: Material, crown: Material, fern: Material, body_parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7781 + seed_i * 97
	var base := Vector3(p.x, 0.0, p.y)
	var spin := rng.randf() * TAU
	for k: int in 3:
		var a := spin + float(k) * TAU / 3.0
		var at := base + Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(0.45, 0.7)
		var h := rng.randf_range(3.0, 4.4)
		var w := rng.randf_range(0.9, 1.1)
		tube(at + Vector3(0.0, h * 0.2, 0.0), 0.11, h * 0.4, bark, 0.7)
		tube(at + Vector3(0.0, h * 0.27, 0.0), w, h * 0.52, crown, 0.32)
		tube(at + Vector3(0.0, h * 0.62, 0.0), w * 0.7, h * 0.42, crown, 0.12)
		tube(at + Vector3(0.0, h * 0.9, 0.0), w * 0.32, h * 0.22, crown, 0.02)
	var keep_shadow := _cast_shadow
	_cast_shadow = false
	for k: int in 3:
		var a := spin + float(k) * TAU / 3.0 + PI / 3.0
		_add_fern(base + Vector3(cos(a), 0.0, sin(a)) * 1.45 + Vector3.UP * 0.02, rng.randf_range(0.8, 1.1), fern, rad_to_deg(a))
	_cast_shadow = keep_shadow
	var keep := part
	part = body_parent
	collider(base + Vector3(0.0, 1.35, 0.0), Vector3(THICKET_RADIUS * 2.0, 2.7, THICKET_RADIUS * 2.0), Vector3.ZERO, true)
	part = keep


func forest_trees_and_undergrowth() -> void:
	var bark := surface("#4c3e3a", "wood", 0.45)
	# 2 pine shades + 2 oak shades + 1 fern shade = only 6 merged draw calls per quadrant!
	var pine_mats: Array[Material] = [
		foliage("#263d41", 0.7),
		foliage("#2f4943", 0.7),
	]
	var oak_mats: Array[Material] = [
		foliage("#3f503f", 0.8),
		foliage("#524d3f", 0.8),
	]
	var fern_mat := foliage("#3e5f45", 4.0)

	var rng := RandomNumberGenerator.new()
	rng.seed = 19871031
	var placed: Array[Vector2] = []

	var quad_names: Array[String] = ["ForestNW", "ForestNE", "ForestSW", "ForestSE"]
	var quad_trees: Array[Array] = [[], [], [], []]
	var quad_ferns: Array[Array] = [[], [], [], []]

	for gx: int in range(-60, 61, 6):
		for gz: int in range(-60, 61, 6):
			var px := float(gx) + rng.randf_range(-2.3, 2.3)
			var pz := float(gz) + rng.randf_range(-2.3, 2.3)
			var p2 := Vector2(px, pz)
			if absf(px) > 61.5 or absf(pz) > 61.5:
				continue
			if not _is_clear_for_tree(p2, 1.4):
				continue
			var too_close := false
			for other: Vector2 in placed:
				if p2.distance_squared_to(other) < 17.5:
					too_close = true
					break
			if too_close:
				continue
			placed.append(p2)
			var qi := (1 if px >= 0.0 else 0) + (2 if pz >= 0.0 else 0)
			var roll := rng.randf()
			var h := rng.randf_range(7.2, 12.2)
			quad_trees[qi].append([p2, h, roll, rng.randf() * TAU])

	for i: int in 140:
		var fx := rng.randf_range(-60.0, 60.0)
		var fz := rng.randf_range(-60.0, 60.0)
		var fp := Vector2(fx, fz)
		if fx > -51.5 and fx < -41.5:
			continue
		if _is_clear_for_tree(fp, -1.2):
			var qi := (1 if fx >= 0.0 else 0) + (2 if fz >= 0.0 else 0)
			quad_ferns[qi].append([fp, rng.randf_range(0.75, 1.35), rng.randf_range(0.0, 180.0)])

	for qi: int in 4:
		section(quad_names[qi])
		var t_list: Array = quad_trees[qi]
		for idx: int in t_list.size():
			var item: Array = t_list[idx]
			var p2: Vector2 = item[0]
			var h: float = item[1]
			var roll: float = item[2]
			var yaw_r: float = item[3]
			var p3 := Vector3(p2.x, 0.0, p2.y)
			if roll < 0.72:
				_add_batched_pine(p3, h, bark, pine_mats[idx % pine_mats.size()], true)
			else:
				_add_batched_oak(p3, h * 0.78, bark, oak_mats[idx % oak_mats.size()], yaw_r, true)
		if bodies.has(part):
			var trunks: StaticBody3D = bodies[part]
			trunks.add_to_group("tree_canopy_trunks", true)
			trunks.set_meta("canopy_radius", 1.8)
		# Young-spruce thickets in this quadrant: same materials and section as
		# the trees (no extra draw calls), their own body so they aren't canopy.
		var forest_part := part
		var thicket_body := add(forest_part, Node3D.new(), "Thickets") as Node3D
		for t_idx: int in THICKETS.size():
			var tp: Vector2 = THICKETS[t_idx]
			if (1 if tp.x >= 0.0 else 0) + (2 if tp.y >= 0.0 else 0) != qi:
				continue
			_add_thicket(tp, t_idx, bark, pine_mats[t_idx % pine_mats.size()], fern_mat, thicket_body)
		_cast_shadow = false
		var f_list: Array = quad_ferns[qi]
		for f_item: Array in f_list:
			var fp: Vector2 = f_item[0]
			var fscale: float = f_item[1]
			var fyaw: float = f_item[2]
			_add_fern(Vector3(fp.x, 0.02, fp.y), fscale, fern_mat, fyaw)
		_cast_shadow = true

	# Warm autumn October Maples as landmark accents ("Maple Hollow"!)
	section("AutumnMaples")
	var maple_spots: Array[Vector2] = [
		Vector2(8.0, -34.0),
		Vector2(31.0, -49.0),
		Vector2(10.0, -14.0),
		Vector2(-3.0, 23.0),
		Vector2(-22.0, -34.0),
		Vector2(-24.0, 2.0),
		Vector2(26.0, 24.0),
		Vector2(50.0, 12.0),
		Vector2(-56.0, 22.0),
		Vector2(-56.0, -24.0),
	]
	for mp: Vector2 in maple_spots:
		prop("october_maple", Vector3(mp.x, 0.0, mp.y), mp.x * 5.0 + mp.y * 3.0)


func fog_pockets() -> void:
	# Soft radial-feathered twilight ground mist pockets (zero hard rectangle edges!).
	# Single shared ShaderMaterial merged into 1 draw call!
	section("FogPockets")
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform vec4 mist_color : source_color = vec4(0.38, 0.52, 0.62, 0.19);

void fragment() {
	vec2 d = UV * 2.0 - vec2(1.0);
	float r = length(d);
	float soft = smoothstep(1.0, 0.15, r);
	ALBEDO = mist_color.rgb;
	ALPHA = mist_color.a * soft * soft;
}
"""
	var mist_mat := ShaderMaterial.new()
	mist_mat.shader = shader

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.orientation = PlaneMesh.FACE_Y

	var pockets: Array[Array] = [
		# Mill Creek mist blankets
		[Vector3(-46.75, -1.85, -48.0), Vector2(11.0, 24.0)],
		[Vector3(-46.75, -1.85, -16.0), Vector2(11.0, 24.0)],
		[Vector3(-46.75, -1.85, 16.0), Vector2(11.0, 24.0)],
		[Vector3(-46.75, -1.85, 48.0), Vector2(11.0, 24.0)],
		# Low forest hollow & churchyard mist patches
		[Vector3(46.0, 0.22, -26.0), Vector2(24.0, 26.0)],
		[Vector3(-12.0, 0.20, -38.0), Vector2(20.0, 16.0)],
		[Vector3(-12.0, 0.18, -4.0), Vector2(16.0, 16.0)],
		[Vector3(34.0, 0.20, 32.0), Vector2(18.0, 14.0)],
	]
	var st := SurfaceTool.new()
	for p: Array in pockets:
		var pos: Vector3 = p[0]
		var sz: Vector2 = p[1]
		st.append_from(quad, 0, Transform3D(Basis.IDENTITY.scaled(Vector3(sz.x, 1.0, sz.y)), pos))
		st.append_from(quad, 0, Transform3D(Basis.IDENTITY.scaled(Vector3(sz.x * 0.72, 1.0, sz.y * 0.72)), pos + Vector3(0.0, 0.28, 0.0)))
	var mi := add(part, MeshInstance3D.new(), "MistLayers") as MeshInstance3D
	mi.mesh = st.commit()
	mi.material_override = mist_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func outlying_forest() -> void:
	# Forest floor under the treeline and backdrop. Mill Creek runs into culverts
	# at the district edge, so the ground beyond is continuous.
	section("OutlyingWoodland")
	_cast_shadow = false
	var verge := surface("#7a8574", "forest_floor", 0.14)
	for side: int in [-1, 1]:
		box(Vector3(float(side) * 124.0, -0.16, 0.0), Vector3(120.0, 0.3, 128.0), verge, false)
		box(Vector3(0.0, -0.16, float(side) * 125.0), Vector3(368.0, 0.3, 122.0), verge, false)
	# Dark needle duff under the treeline so the brush line doesn't sit on bright ground.
	var duff := surface("#454c3f", "forest_floor", 0.18)
	for side: int in [-1, 1]:
		box(Vector3(float(side) * 78.5, 0.004, 0.0), Vector3(31.0, 0.02, 188.0), duff, false)
		box(Vector3(0.0, 0.006, float(side) * 78.5), Vector3(126.0, 0.02, 31.0), duff, false)
	_cast_shadow = true


# ==============================================================================
# GAMEPLAY MARKERS & GROUP CONTRACT
# ==============================================================================

func markers() -> void:
	# Under the Ranger Station porch roof, so nobody starts a run in the rain.
	points("PlayerSpawns", "player_spawn", [
		Vector2(-8.5, 40.2),
		Vector2(-10.5, 40.2),
		Vector2(-9.5, 41.7),
		Vector2(-12.5, 39.8),
	])

	# 14 perimeter enemy spawns (all verified clear of obstacles & gravestones!)
	points("EnemySpawns", "enemy_spawn", [
		Vector2(-60.0, 52.0),
		Vector2(-60.0, 12.0),
		Vector2(-60.0, -22.0),
		Vector2(-56.5, -59.5),
		Vector2(-36.0, -59.0),
		Vector2(-10.0, -59.0),
		Vector2(14.0, -59.0),
		Vector2(46.0, -58.0),
		Vector2(56.0, -34.0),
		Vector2(58.5, 1.0),
		Vector2(59.0, 28.0),
		Vector2(55.0, 54.0),
		Vector2(18.0, 57.0),
		Vector2(-36.0, 56.0),
	])

	points("CrateSpawns", "crate_spawn", [
		Vector2(-56.0, 20.0),
		Vector2(-56.0, -16.0),
		Vector2(-30.0, -26.0),
		Vector2(-12.0, -24.0),
		Vector2(-2.0, -42.0),
		Vector2(21.0, -22.0),
		Vector2(46.0, -34.0),
		Vector2(46.0, -16.0),
		Vector2(34.0, 12.0),
		Vector2(20.0, 28.0),
		Vector2(-4.0, 14.0),
		Vector2(-22.0, -2.0),
	])

	_cast_shadow = false
	# Drains sit >= 12 m from player spawns and roofed shelters, out of sight of
	# the spawn porch. The two creek outfalls are at the foot of a bank cut, so
	# Gutters walk straight up and out of the bed.
	drain(Vector3(-33.0, 0.06, -30.5))
	drain(Vector3(-39.0, 0.06, -2.0))
	drain(Vector3(-31.5, 0.06, 42.5))
	drain(Vector3(-46.2, -2.76, -21.0))
	drain(Vector3(-46.2, -2.76, 9.0))
	drain(Vector3(18.5, 0.06, -15.5))
	drain(Vector3(6.0, 0.06, 17.0))
	drain(Vector3(41.0, 0.06, 12.0))
	_cast_shadow = true

	shower("RangerDecon", Vector3(-21.0, 0.0, 38.5))
	shower("CampgroundDecon", Vector3(-19.5, 0.0, -35.0))
	shower("ChapelDecon", Vector3(28.5, 0.0, -35.8))

	# 3 Crate Stations (under Chapel Porch, Ranger Porch, and Campground Pavilion cover)
	directories["CrateStations"] = add(scene, Node3D.new(), "CrateStations")
	marker("CrateStations", "crate_station", "ChapelSteps", Vector3(24.0, 0.24, -36.5)).rotation_degrees.y = 180
	marker("CrateStations", "crate_station", "RangerStation", Vector3(-14.0, 0.24, 42.0)).rotation_degrees.y = 0
	marker("CrateStations", "crate_station", "Campground", Vector3(-12.0, 0.06, -39.9)).rotation_degrees.y = 180

	# 4 Street Supply Spawns at main woodland junctions
	directories["StreetSupplySpawns"] = add(scene, Node3D.new(), "StreetSupplySpawns")
	marker("StreetSupplySpawns", "street_supply_spawn", "TrailheadJunction", Vector3(6.0, 0.08, 31.5))
	marker("StreetSupplySpawns", "street_supply_spawn", "TowerClearing", Vector3(-5.0, 0.08, -4.0))
	marker("StreetSupplySpawns", "street_supply_spawn", "ChapelLot", Vector3(19.0, 0.08, -24.0))
	marker("StreetSupplySpawns", "street_supply_spawn", "CampgroundEdge", Vector3(-18.0, 0.08, -30.0))

	# Boss anchor over the open ~30m cemetery arena at hover height y = 18
	marker("", "boss_anchor", "BossAnchor", Vector3(46.0, 18.0, -26.0))

	puddles(PUDDLE_SPOTS)


# ==============================================================================
# DISTRICT EDGE: the woods close in instead of ending.
# The play space ends at a dense spruce-and-brush treeline, two ranger
# roadblocks on the logging road and two culvert headwalls where Mill Creek
# leaves the map. boundary() puts the collision exactly on that line, so the
# thicket, fence or headwall IS the wall. Every enemy spawn sits at the mouth
# of a game trail that runs a few metres into the woods to a blowdown.
# Everything past the line is a visual-only, shadowless, static backdrop
# (props/borders/maple_hollow/edge_backdrop.scn): instanced spruce, brush,
# rocks and deadfall, two ridge rings fading into the fog, a far lookout
# tower and the lights of the next valley.
# ==============================================================================

const EDGE := 63.0
## Mill Creek east-bank cuts (z centres), half width and where the ramp tops out.
const BANK_CUTS := [-52.0, -21.0, 9.0, 50.0]
const BANK_CUT_HALF := 3.0
const BANK_CUT_TOP := -34.5
## Log crossings over the creek tails, and the two road culverts.
const LOG_CROSSINGS := [-57.5, 56.5]
const CULVERTS := [-34.0, 32.0]
## Half length of the dry concrete apron under each culvert.
const APRON_HALF := 5.4
## Young-spruce thickets that break the long eye-level lanes between the
## trails (placed from a sightline probe; trails, clearings, markers and the
## cemetery arena are kept open).
const THICKET_RADIUS := 1.3
const THICKETS := [
	Vector2(2.5, 8.5), Vector2(2.5, 21.5), Vector2(-23.5, -20.5), Vector2(-33.5, -9.5),
	Vector2(24.5, 12.5), Vector2(-5.5, -17.5), Vector2(15.5, 36.5), Vector2(10.5, 7.5),
	Vector2(5.5, -21.5), Vector2(3.5, 0.5), Vector2(-21.5, 6.5), Vector2(-15.5, 23.5),
	Vector2(-1.5, -24.0), Vector2(-38.5, 22.5), Vector2(-30.5, 3.5), Vector2(8.5, 15.5),
	Vector2(22.5, 46.5), Vector2(27.5, 2.5), Vector2(15.5, 50.5), Vector2(-19.5, -50.5),
	Vector2(7.5, 56.5), Vector2(50.5, 26.5), Vector2(8.5, 42.5), Vector2(26.5, -6.5),
	Vector2(37.5, 44.5), Vector2(-32.5, 50.5), Vector2(-7.5, -50.5), Vector2(10.5, -42.5),
	Vector2(-23.5, -57.5), Vector2(9.5, -8.5),
]
## The east edge sits right behind the cemetery's back wall.
const EDGE_CEMETERY := 61.85
const CEMETERY_SPAN := Vector2(-52.3, 4.5)
const WALL_DEPTH := 3.0
const WALL_BOTTOM := -4.0
const WALL_TOP := 16.0
const TRAIL_HW := 2.0
const TRAIL_DEPTH := 6.5
## The 64 m ground is followed by a short verge under the trail notches.
## The fallback ring closes behind the farthest blowdown.
const FLOOR_EDGE := 64.0
const FALLBACK_EDGE := EDGE + TRAIL_DEPTH + 1.5
const CREEK_X := -46.75
const CREEK_HALF := 5.9
## side, along-edge centre, where the game trail starts (enemy spawn / footpath end)
const TRAIL_MOUTHS := [
	["W", 52.0, Vector2(-60.0, 52.0)],
	["W", 12.0, Vector2(-60.0, 12.0)],
	["W", -22.0, Vector2(-60.0, -22.0)],
	["N", -56.5, Vector2(-56.5, -58.0)],
	["N", -36.0, Vector2(-36.0, -59.0)],
	["N", -10.0, Vector2(-10.0, -59.0)],
	["N", 14.0, Vector2(14.0, -59.0)],
	["N", 46.0, Vector2(46.0, -58.0)],
	["E", 28.0, Vector2(59.0, 28.0)],
	["E", 54.0, Vector2(55.0, 54.0)],
	["S", 18.0, Vector2(18.0, 57.0)],
	["S", -36.0, Vector2(-36.0, 56.0)],
	["S", -56.5, Vector2(-56.5, 58.0)],
]
## side, road centre, half width, which way the road bends beyond the block
const ROAD_ENDS := [
	["W", 32.0, 3.3, -1.0],
	["E", 15.0, 3.0, 1.0],
]
## Floodlight on each roadblock, in the roadblock's local frame.
const FLOODLIGHT := Vector3(5.6, 0.0, -1.3)
const PUDDLE_SPOTS := [
	Vector3(-37.0, 2.5, 32.0),
	Vector3(-24.0, 2.2, 33.0),
	Vector3(8.0, 2.4, 30.0),
	Vector3(28.0, 2.4, 24.0),
	Vector3(44.0, 2.2, 16.0),
	Vector3(-9.0, 2.2, 16.0),
	Vector3(-11.0, 2.0, -18.0),
	Vector3(-26.0, 2.2, -34.0),
	Vector3(-37.0, 2.4, -34.0),
	Vector3(-56.5, 2.0, -14.0),
	Vector3(-56.5, 2.0, 14.0),
	Vector3(-28.0, 2.2, -3.0),
	Vector3(19.0, 2.6, -20.0),
	Vector3(39.0, 2.8, -28.0),
	Vector3(53.0, 2.5, -36.0),
	Vector3(17.0, 2.2, 8.0),
]
const NEAR_RING_R := [100.0, 120.0, 142.0, 166.0, 192.0]
const NEAR_RING_Y := [-0.08, 0.42, 1.0, 0.74, 0.25]
const FAR_RING_R := [186.0, 212.0, 240.0, 262.0]
const FAR_RING_Y := [-0.08, 0.66, 1.0, 0.6]


func _edge_of(side: String, along: float) -> float:
	if side == "E" and along > CEMETERY_SPAN.x and along < CEMETERY_SPAN.y:
		return EDGE_CEMETERY
	return EDGE


func _side_xz(side: String, along: float, dist: float) -> Vector2:
	match side:
		"W":
			return Vector2(-dist, along)
		"E":
			return Vector2(dist, along)
		"N":
			return Vector2(along, -dist)
	return Vector2(along, dist)


## Yaw that turns a border prop's local +Z to face into the district.
func _side_yaw(side: String) -> float:
	match side:
		"W":
			return 90.0
		"E":
			return -90.0
		"N":
			return 0.0
	return 180.0


func _along(side: String, p: Vector2) -> float:
	return p.y if side == "W" or side == "E" else p.x


func _out(side: String, p: Vector2) -> float:
	match side:
		"W":
			return -p.x
		"E":
			return p.x
		"N":
			return -p.y
	return p.y


## How far p lies beyond the district edge (negative = inside the play space).
func _outside(p: Vector2) -> float:
	var best := -INF
	for side: String in ["W", "E", "N", "S"]:
		best = maxf(best, _out(side, p) - _edge_of(side, _along(side, p)))
	return best


func _local_to_world(side: String, along: float, dist: float, local: Vector3) -> Vector3:
	var at := _side_xz(side, along, dist)
	return Vector3(at.x, 0.0, at.y) + Basis(Vector3.UP, deg_to_rad(_side_yaw(side))) * local


func _road_points(road: Array) -> Array[Vector2]:
	var side: String = road[0]
	var c: float = road[1]
	var bend: float = road[3]
	return [_side_xz(side, c, EDGE - 0.5), _side_xz(side, c, EDGE + 22.0), _side_xz(side, c + bend * 9.0, EDGE + 38.0)]


## True where backdrop dressing of footprint radius r would cover a trail
## notch, a closed road, a floodlight or a creek headwall.
func _edge_blocked(p: Vector2, r: float) -> bool:
	for m: Array in TRAIL_MOUTHS:
		var side: String = m[0]
		var c: float = m[1]
		var o := _out(side, p) - _edge_of(side, c)
		if absf(_along(side, p) - c) < TRAIL_HW + r + 0.25 and o - r < TRAIL_DEPTH + 0.6 and o + r > -1.0:
			return true
	for road: Array in ROAD_ENDS:
		var pts := _road_points(road)
		for i: int in pts.size() - 1:
			if _dist_to_segment(p, pts[i], pts[i + 1]) < float(road[2]) + 1.0 + r:
				return true
		var light := _local_to_world(road[0], road[1], EDGE, FLOODLIGHT)
		if p.distance_to(Vector2(light.x, light.z)) < 1.4 + r:
			return true
	if absf(p.x - CREEK_X) < CREEK_HALF + r and absf(p.y) - EDGE - r < 1.2:
		return true
	return false


func _finish_border_prop(id: String) -> void:
	var keep := district
	district = "borders/maple_hollow"
	finish_prop(id)
	district = keep


# ------------------------------------------------------------------------------
# Border set pieces (props/borders/maple_hollow/*.tscn). Local frame: +Z faces
# into the district and z = 0 is the collision line from boundary().
# ------------------------------------------------------------------------------

func ranger_roadblock() -> void:
	start_scene("RangerRoadblock")
	var concrete := surface("#a19e96", "sidewalk", 0.35)
	var stripe := paint("#d4a23c")
	var steel := paint("#5d636a")
	var wire := paint("#41474e")
	var orange := paint("#d9622a")
	var board := paint("#e4dccb")
	var yellow := paint("#c79a32")
	_cast_shadow = false
	# Jersey barriers just inside the line (they carry their own collision).
	for x: float in [-3.75, -1.25, 1.25, 3.75]:
		box(Vector3(x, 0.2, 0.45), Vector3(2.4, 0.4, 0.62), concrete, false)
		box(Vector3(x, 0.62, 0.45), Vector3(2.4, 0.46, 0.32), concrete, false)
		box(Vector3(x, 0.62, 0.625), Vector3(2.0, 0.1, 0.03), stripe, false)
		collider(Vector3(x, 0.45, 0.45), Vector3(2.4, 0.9, 0.62))
	# Chain-link quarantine fence with barbed-wire arms leaning outward.
	var fz := -0.15
	for i: int in 6:
		var px := -6.25 + float(i) * 2.5
		box(Vector3(px, 1.5, fz), Vector3(0.1, 3.0, 0.1), steel, false)
		beam(Vector3(px, 2.95, fz), Vector3(px, 3.4, fz - 0.45), 0.06, steel)
	box(Vector3(0.0, 2.92, fz), Vector3(12.6, 0.07, 0.07), steel, false)
	box(Vector3(0.0, 0.12, fz), Vector3(12.6, 0.06, 0.06), steel, false)
	for i: int in 40:
		box(Vector3(-6.2 + float(i) * 0.318, 1.5, fz), Vector3(0.022, 2.8, 0.022), wire, false)
	for j: int in 8:
		box(Vector3(0.0, 0.3 + float(j) * 0.36, fz), Vector3(12.4, 0.022, 0.022), wire, false)
	for k: int in 3:
		box(Vector3(0.0, 3.1 + float(k) * 0.15, fz - 0.15 - float(k) * 0.15), Vector3(12.6, 0.02, 0.02), wire, false)
	# Signs hung on the fence, facing the district.
	box(Vector3(-2.3, 1.75, -0.07), Vector3(2.75, 1.08, 0.03), board, false)
	box(Vector3(-2.3, 1.75, -0.04), Vector3(2.6, 0.95, 0.05), orange, false)
	label("ROAD CLOSED", Vector3(-2.3, 1.78, -0.005), 0.42, "#1d1a17")
	box(Vector3(2.3, 1.85, -0.04), Vector3(2.3, 1.35, 0.05), board, false)
	label("QUARANTINE", Vector3(2.3, 2.25, -0.005), 0.34, "#b3312a")
	label("ZONE", Vector3(2.3, 1.93, -0.005), 0.30, "#b3312a")
	label("NO ENTRY BY ORDER OF", Vector3(2.3, 1.62, -0.005), 0.16, "#2a2622")
	label("STATE FOREST SERVICE", Vector3(2.3, 1.44, -0.005), 0.16, "#2a2622")
	# Generator floodlight tower on the shoulder, aimed back down the road.
	var f := FLOODLIGHT
	box(f + Vector3(0.0, 0.45, 0.0), Vector3(1.4, 0.9, 0.9), yellow, false)
	box(f + Vector3(0.0, 0.93, 0.0), Vector3(1.3, 0.06, 0.8), steel, false)
	tube(f + Vector3(0.0, 3.3, 0.0), 0.08, 4.8, steel)
	box(f + Vector3(0.0, 5.6, 0.0), Vector3(1.6, 0.1, 0.1), steel, false)
	for lx: float in [-0.5, 0.5]:
		box(f + Vector3(lx, 5.85, 0.05), Vector3(0.62, 0.48, 0.3), steel, false, Vector3(22.0, 0.0, 0.0))
		box(f + Vector3(lx, 5.80, 0.21), Vector3(0.5, 0.36, 0.04), lit("#fff1cf"), false, Vector3(22.0, 0.0, 0.0))
	label("FOREST SVC", f + Vector3(0.0, 0.5, 0.46), 0.2, "#2a2418")
	_cast_shadow = true
	_finish_border_prop("ranger_roadblock")


func creek_culvert() -> void:
	# Mill Creek leaves the district through a culvert under the old county road.
	start_scene("CreekCulvert")
	var concrete := surface("#8d8f8c", "sidewalk", 0.32)
	var moss := surface("#55684f", "forest_floor", 0.36)
	var rust := paint("#6e4a36")
	var dark := paint("#07090b")
	var earth := surface("#5f6658", "forest_floor", 0.16)
	var steel := paint("#4a4f55")
	var asphalt := surface("#4a4b4e", "asphalt", 0.2)
	_cast_shadow = false
	box(Vector3(0.0, -0.95, -0.5), Vector3(11.6, 4.3, 1.0), concrete, false)
	box(Vector3(0.0, 1.25, -0.45), Vector3(11.8, 0.16, 1.1), moss, false)
	tube(Vector3(0.0, -1.55, 0.02), 1.3, 0.04, dark, 1.0, false, Vector3(90.0, 0.0, 0.0))
	for i: int in 16:
		var a := float(i) * TAU / 16.0
		box(Vector3(cos(a) * 1.42, -1.55 + sin(a) * 1.42, 0.08), Vector3(0.58, 0.2, 0.2), rust, false, Vector3(0.0, 0.0, rad_to_deg(a) + 90.0))
	for i: int in 9:
		box(Vector3(-1.2 + float(i) * 0.3, -1.6, 0.32), Vector3(0.07, 2.5, 0.07), steel, false)
	box(Vector3(0.0, -0.4, 0.32), Vector3(2.8, 0.09, 0.09), steel, false)
	box(Vector3(0.0, -2.3, 0.32), Vector3(2.8, 0.09, 0.09), steel, false)
	label("MILL CREEK C-7", Vector3(0.0, 0.5, 0.005), 0.34, "#d9d2b8")
	label("1962", Vector3(3.7, -0.35, 0.005), 0.28, "#c8c0a8")
	# Broken headwall chunks in the bed (solid).
	_cast_shadow = true
	box(Vector3(-3.2, -2.5, 0.75), Vector3(1.1, 0.75, 1.0), concrete, true, Vector3(8.0, 24.0, -6.0))
	box(Vector3(3.4, -2.55, 0.6), Vector3(0.9, 0.65, 0.8), concrete, true, Vector3(-5.0, -31.0, 9.0))
	_cast_shadow = false
	# Earth berm, county road and guardrail behind the headwall.
	box(Vector3(0.0, -1.0, -5.0), Vector3(22.0, 4.4, 9.0), earth, false)
	box(Vector3(0.0, 1.21, -5.0), Vector3(22.0, 0.04, 5.6), asphalt, false)
	for i: int in 11:
		box(Vector3(-10.0 + float(i) * 2.0, 1.62, -1.6), Vector3(0.14, 0.85, 0.14), steel, false)
	box(Vector3(0.0, 1.95, -1.55), Vector3(20.4, 0.3, 0.06), steel, false)
	_cast_shadow = true
	_finish_border_prop("creek_culvert")


func trail_blowdown() -> void:
	# A wind-thrown spruce and its root plate close a game trail.
	start_scene("TrailBlowdown")
	var bark := surface("#5a463b", "wood", 0.42)
	var earth := surface("#4b3d33", "forest_floor", 0.30)
	var moss := surface("#4c6449", "forest_floor", 0.40)
	var dead := paint("#6a4b30")
	var needles := surface("#2c3f3a", "forest_floor", 0.3)
	_cast_shadow = false
	tube(Vector3(-2.2, 1.35, -0.9), 1.55, 0.6, earth, 0.8, false, Vector3(90.0, 0.0, 10.0))
	for i: int in 7:
		var a := float(i) * TAU / 7.0 + 0.3
		beam(Vector3(-2.2, 1.35, -0.6), Vector3(-2.2 + cos(a) * 1.9, 1.35 + sin(a) * 1.7, -0.45), 0.12, dead)
	tube(Vector3(0.6, 0.55, -0.4), 0.42, 7.4, bark, 0.78, false, Vector3(0.0, 6.0, 90.0))
	tube(Vector3(-0.1, 1.2, -0.95), 0.34, 5.6, bark, 0.82, false, Vector3(0.0, -14.0, 84.0))
	tube(Vector3(0.9, 1.75, -1.35), 0.27, 4.4, bark, 0.8, false, Vector3(0.0, 18.0, 97.0))
	box(Vector3(0.4, 0.98, -0.4), Vector3(4.2, 0.08, 0.5), moss, false, Vector3(0.0, 6.0, 0.0))
	tube(Vector3(3.9, 1.0, -0.8), 1.15, 2.6, needles, 0.15, false, Vector3(0.0, 0.0, -78.0))
	tube(Vector3(4.6, 1.5, -1.6), 0.9, 2.0, dead, 0.12, false, Vector3(12.0, 0.0, -70.0))
	for b: Array in [
		[Vector3(1.8, 0.9, -0.3), Vector3(2.3, 1.9, -0.1)],
		[Vector3(-0.8, 0.9, -0.3), Vector3(-1.2, 2.0, -0.1)],
		[Vector3(0.2, 1.4, -0.9), Vector3(0.6, 2.6, -0.6)],
	]:
		beam(b[0], b[1], 0.09, dead)
	_cast_shadow = true
	_finish_border_prop("trail_blowdown")


# ------------------------------------------------------------------------------
# Backdrop (props/borders/maple_hollow/edge_backdrop.scn): visual only, no
# collision, no shadows, no wind. Instanced meshes keep the file and the draw
# calls small; sectors keep frustum culling useful.
# ------------------------------------------------------------------------------

func _inst_mat(texture := "", tile := 0.3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.WHITE
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 1.0
	# No sky sheen at grazing angles (the PS1 pass doesn't reach instanced
	# meshes). A value, not a specular mode, so Web keeps one shader family.
	m.metallic_specular = 0.0
	if texture:
		m.albedo_texture = load("res://assets/textures/%s.png" % texture)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * tile
	return m


func _spruce_mesh(radius: float, tier_h: float, segs: int, mat: Material) -> ArrayMesh:
	# Three skirted tiers down to the ground: no trunk gap to see the horizon through.
	var st := SurfaceTool.new()
	var base := 0.1
	var r := radius
	var h := tier_h
	for t: int in 3:
		var cone := CylinderMesh.new()
		cone.radial_segments = segs
		cone.rings = 0
		cone.top_radius = 0.0
		cone.bottom_radius = r
		cone.height = h
		cone.cap_top = false
		cone.cap_bottom = false
		st.append_from(cone, 0, Transform3D(Basis(Vector3.UP, float(t) * 0.45), Vector3(0.0, base + h * 0.5, 0.0)))
		base += h * 0.56
		r *= 0.74
		h *= 0.92
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


func _blob_mesh(blobs: Array, segs: int, rings: int, mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	for blob: Array in blobs:
		var sphere := SphereMesh.new()
		sphere.radial_segments = segs
		sphere.rings = rings
		sphere.radius = 1.0
		sphere.height = 2.0
		st.append_from(sphere, 0, Transform3D(Basis.from_scale(blob[1]), blob[0]))
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


func _log_mesh(mat: Material) -> ArrayMesh:
	var cyl := CylinderMesh.new()
	cyl.radial_segments = 6
	cyl.rings = 0
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	var st := SurfaceTool.new()
	st.append_from(cyl, 0, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3.ZERO))
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


func _fern_mesh(mat: Material) -> ArrayMesh:
	# Five single-quad fronds (two triangles each).
	var frond := PlaneMesh.new()
	frond.size = Vector2.ONE
	var st := SurfaceTool.new()
	for k: int in 5:
		var yaw := float(k) * TAU / 5.0
		var dir := Vector3(sin(yaw), 0.0, cos(yaw))
		var b := Basis.from_euler(Vector3(deg_to_rad(-26.0), yaw, 0.0)).scaled_local(Vector3(0.24, 1.0, 0.9))
		st.append_from(frond, 0, Transform3D(b, dir * 0.36 + Vector3(0.0, 0.2, 0.0)))
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


func _litter_mesh(mat: Material) -> ArrayMesh:
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	var st := SurfaceTool.new()
	st.append_from(quad, 0, Transform3D.IDENTITY)
	st.append_from(quad, 0, Transform3D(Basis(Vector3.UP, 0.7).scaled(Vector3(0.7, 1.0, 0.6)), Vector3(0.35, 0.004, 0.2)))
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


func _sector(p: Vector2, count: int) -> int:
	return int(floor((atan2(p.y, p.x) + PI) / (TAU / float(count)))) % count


func _push(buckets: Dictionary, kind: String, sectors: int, p: Vector2, xf: Transform3D, color: Color) -> void:
	if not buckets.has(kind):
		var lists: Array = []
		for i: int in sectors:
			lists.append([])
		buckets[kind] = lists
	(buckets[kind][_sector(p, sectors)] as Array).append([xf, color])


func _multimesh_node(title: String, mesh: Mesh, items: Array) -> void:
	if items.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = items.size()
	mm.mesh = mesh
	var buf := PackedFloat32Array()
	buf.resize(items.size() * 16)
	for i: int in items.size():
		var xf: Transform3D = items[i][0]
		var c: Color = items[i][1]
		var o := i * 16
		buf[o + 0] = xf.basis.x.x
		buf[o + 1] = xf.basis.y.x
		buf[o + 2] = xf.basis.z.x
		buf[o + 3] = xf.origin.x
		buf[o + 4] = xf.basis.x.y
		buf[o + 5] = xf.basis.y.y
		buf[o + 6] = xf.basis.z.y
		buf[o + 7] = xf.origin.y
		buf[o + 8] = xf.basis.x.z
		buf[o + 9] = xf.basis.y.z
		buf[o + 10] = xf.basis.z.z
		buf[o + 11] = xf.origin.z
		buf[o + 12] = c.r
		buf[o + 13] = c.g
		buf[o + 14] = c.b
		buf[o + 15] = 1.0
	mm.buffer = buf
	var mmi := add(scene, MultiMeshInstance3D.new(), title) as MultiMeshInstance3D
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _pick(rng: RandomNumberGenerator, palette: Array) -> Color:
	var c := Color(palette[rng.randi() % palette.size()])
	var v := rng.randf_range(0.9, 1.08)
	return Color(c.r * v, c.g * v, c.b * v)


func _near_ridge(a: float) -> float:
	return maxf(7.0, 17.0 + 7.0 * sin(3.0 * a + 0.7) + 4.5 * sin(7.0 * a + 2.1) + 2.5 * sin(13.0 * a + 0.4))


func _far_ridge(a: float) -> float:
	return 36.0 + 9.0 * sin(2.0 * a + 1.3) + 6.0 * sin(5.0 * a + 0.2) + 3.0 * sin(11.0 * a + 2.0)


## Ground height on a ridge ring at angle a and radius r (piecewise linear).
func _ring_y(a: float, r: float, radii: Array, ys: Array, far: bool) -> float:
	var h := _far_ridge(a) if far else _near_ridge(a)
	if r <= float(radii[0]):
		return float(ys[0]) * h
	for j: int in radii.size() - 1:
		var r0: float = radii[j]
		var r1: float = radii[j + 1]
		if r <= r1:
			return lerpf(float(ys[j]), float(ys[j + 1]), (r - r0) / (r1 - r0)) * h
	return float(ys[ys.size() - 1]) * h


func _ridge_mesh(radii: Array, ys: Array, far: bool, segs: int, mat: Material) -> ArrayMesh:
	var grid: Array = []
	for j: int in radii.size():
		var row: Array[Vector3] = []
		for i: int in segs:
			var a := TAU * float(i) / float(segs)
			var r := float(radii[j]) * (1.0 + 0.035 * sin(4.0 * a + float(j) * 1.7))
			var h := _far_ridge(a) if far else _near_ridge(a)
			row.append(Vector3(cos(a) * r, float(ys[j]) * h, sin(a) * r))
		grid.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j: int in radii.size() - 1:
		for i: int in segs:
			var a: Vector3 = grid[j][i]
			var b: Vector3 = grid[j][(i + 1) % segs]
			var c: Vector3 = grid[j + 1][i]
			var d: Vector3 = grid[j + 1][(i + 1) % segs]
			_up_tri(st, a, b, c)
			_up_tri(st, b, d, c)
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


## Flat-shaded triangle facing up, wound clockwise as seen from its front.
func _up_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.y < 0.0:
		var t := b
		b = c
		c = t
		n = -n
	n = n.normalized()
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.add_vertex(v)


func edge_backdrop() -> void:
	start_scene("EdgeBackdrop")
	_cast_shadow = false
	var rng := RandomNumberGenerator.new()
	rng.seed = 19871031 + 63

	var foliage_mat := _inst_mat("forest_floor", 0.32)
	# Every instanced material is textured + vertex-coloured, so Web folds
	# them into one shader family (one warm-up compile).
	var plain_mat := _inst_mat("forest_floor", 0.5)
	var frond_mat := _inst_mat("grass", 0.5)
	frond_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var stone_mat := _inst_mat("sidewalk", 0.35)
	var bark_mat := _inst_mat("wood", 0.42)
	var kind_meshes := {
		"spruce": _spruce_mesh(2.3, 3.7, 6, foliage_mat),
		"far": _spruce_mesh(2.2, 4.6, 5, plain_mat),
		"bush": _blob_mesh([
			[Vector3(0.0, 0.45, 0.0), Vector3(1.0, 0.75, 1.0)],
			[Vector3(0.6, 0.3, 0.35), Vector3(0.7, 0.55, 0.7)],
			[Vector3(-0.5, 0.28, -0.4), Vector3(0.65, 0.5, 0.6)],
		], 5, 2, foliage_mat),
		"rock": _blob_mesh([[Vector3(0.0, 0.25, 0.0), Vector3(1.0, 0.7, 0.85)]], 5, 2, stone_mat),
		"log": _log_mesh(bark_mat),
		"fern": _fern_mesh(frond_mat),
		"litter": _litter_mesh(plain_mat),
	}

	var spruce_pal := ["#22383a", "#2a403b", "#1f3236", "#304537", "#263b33"]
	var far_pal := ["#1c2d33", "#22353a", "#1a2a30", "#203229"]
	var bush_pal := ["#2d3f33", "#344632", "#3b4a35", "#2a3a2e"]
	var autumn_pal := ["#8a4a2c", "#9a6232", "#6e3a2a", "#7a6a34"]
	var rock_pal := ["#6a6f76", "#5d6268", "#707468"]
	var bark_pal := ["#6b5444", "#5c483b", "#77604b"]
	var b := {}

	# 1. Front row: brush, boulders and deadfall right on the collision line.
	for side: String in ["W", "E", "N", "S"]:
		var along := -66.0
		while along <= 66.0:
			var a := along + rng.randf_range(-0.35, 0.35)
			along += rng.randf_range(1.0, 1.4)
			var e := _edge_of(side, a)
			var roll := rng.randf()
			if roll < 0.10:
				var length := rng.randf_range(3.5, 5.5)
				var rad := rng.randf_range(0.32, 0.5)
				var lp := _side_xz(side, a, e + rad + 0.05)
				if _edge_blocked(lp, length * 0.5):
					continue
				var yaw := deg_to_rad(_side_yaw(side) + 90.0 + rng.randf_range(-8.0, 8.0))
				_push(b, "log", 4, lp, Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(length, rad, rad)), Vector3(lp.x, rad * 0.8, lp.y)), _pick(rng, bark_pal))
				continue
			if roll < 0.24:
				var rs := rng.randf_range(0.9, 1.6)
				var rp := _side_xz(side, a, e + rs * 0.95)
				if _edge_blocked(rp, rs):
					continue
				var rb := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(rs, rs * rng.randf_range(0.8, 1.3), rs))
				_push(b, "rock", 4, rp, Transform3D(rb, Vector3(rp.x, -0.1, rp.y)), _pick(rng, rock_pal))
				continue
			var s := rng.randf_range(0.95, 1.6)
			var p := _side_xz(side, a, e + s * 1.15 - 0.15)
			if _edge_blocked(p, s * 1.15):
				continue
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(s, s * rng.randf_range(1.0, 1.7), s))
			var col := _pick(rng, autumn_pal) if rng.randf() < 0.16 else _pick(rng, bush_pal)
			_push(b, "bush", 8, p, Transform3D(basis, Vector3(p.x, 0.0, p.y)), col)
		# Staggered second row: taller brush and young spruce close the gaps.
		along = -66.0 + rng.randf() * 0.8
		while along <= 66.0:
			var a := along + rng.randf_range(-0.4, 0.4)
			along += rng.randf_range(1.3, 1.9)
			var e := _edge_of(side, a)
			if rng.randf() < 0.3:
				var ss := rng.randf_range(0.42, 0.65)
				var sp := _side_xz(side, a, e + 2.3 * ss + 0.6 + rng.randf() * 0.8)
				if _edge_blocked(sp, 2.3 * ss):
					continue
				var sb := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(ss, ss * rng.randf_range(1.0, 1.4), ss))
				_push(b, "spruce", 8, sp, Transform3D(sb, Vector3(sp.x, 0.0, sp.y)), _pick(rng, spruce_pal))
				continue
			var bs := rng.randf_range(1.2, 1.9)
			var bp := _side_xz(side, a, e + bs * 1.15 + 0.9 + rng.randf() * 0.8)
			if _edge_blocked(bp, bs * 1.15):
				continue
			var bb := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(bs, bs * rng.randf_range(1.3, 2.0), bs))
			var bc := _pick(rng, autumn_pal) if rng.randf() < 0.12 else _pick(rng, bush_pal)
			_push(b, "bush", 8, bp, Transform3D(bb, Vector3(bp.x, 0.0, bp.y)), bc)

	# 2. Thicket: skirted spruce and brush 1-16 m deep.
	var gx := -80.0
	while gx <= 80.0:
		var gz := -80.0
		while gz <= 80.0:
			var p := Vector2(gx + rng.randf_range(-1.2, 1.2), gz + rng.randf_range(-1.2, 1.2))
			gz += 3.0
			var o := _outside(p)
			if o < 0.8 or o > 16.0:
				continue
			if o < 6.0 and rng.randf() < 0.25:
				var bs := rng.randf_range(1.1, 1.8)
				if o - bs * 1.15 < -0.1 or _edge_blocked(p, bs * 1.15):
					continue
				var bb := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(bs, bs * rng.randf_range(1.1, 1.8), bs))
				_push(b, "bush", 8, p, Transform3D(bb, Vector3(p.x, 0.0, p.y)), _pick(rng, bush_pal))
				continue
			var s := rng.randf_range(0.85, 1.5)
			var r := 2.3 * s
			if o - r < 0.15 or _edge_blocked(p, r):
				# Too close for a full spruce: a sapling still thickens the line.
				s = rng.randf_range(0.42, 0.62)
				r = 2.3 * s
				if o - r < 0.15 or _edge_blocked(p, r):
					continue
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(s, s * rng.randf_range(1.0, 1.4), s))
			var col := Color("#5a4632") if rng.randf() < 0.05 else _pick(rng, spruce_pal)
			_push(b, "spruce", 8, p, Transform3D(basis, Vector3(p.x, 0.0, p.y)), col)
		gx += 3.0

	# 3. Deep woods out to the ridges.
	gx = -118.0
	while gx <= 118.0:
		var gz := -118.0
		while gz <= 118.0:
			var p := Vector2(gx + rng.randf_range(-2.0, 2.0), gz + rng.randf_range(-2.0, 2.0))
			gz += 5.4
			if _outside(p) < 15.0 or p.length() > 132.0 or _edge_blocked(p, 2.5):
				continue
			var s := rng.randf_range(1.0, 1.8)
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(s, s * rng.randf_range(1.0, 1.35), s))
			var y := maxf(0.0, _ring_y(atan2(p.y, p.x), p.length(), NEAR_RING_R, NEAR_RING_Y, false) - 0.4)
			_push(b, "far", 8, p, Transform3D(basis, Vector3(p.x, y, p.y)), _pick(rng, far_pal))
		gx += 5.4

	# 4. Treelines along both ridge rings.
	for ring: Array in [[122.0, 5.0, 1.1, 1.7, false], [142.0, 4.2, 1.3, 2.1, false], [240.0, 7.0, 2.2, 3.0, true]]:
		var rr: float = ring[0]
		var far: bool = ring[4]
		var steps := int(TAU * rr / float(ring[1]))
		for i: int in steps:
			var a := TAU * (float(i) + rng.randf_range(-0.3, 0.3)) / float(steps)
			var r := rr + rng.randf_range(-3.0, 3.0)
			var p := Vector2(cos(a) * r, sin(a) * r)
			var y := _ring_y(a, r, FAR_RING_R if far else NEAR_RING_R, FAR_RING_Y if far else NEAR_RING_Y, far) - 0.5
			var s := rng.randf_range(float(ring[2]), float(ring[3]))
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(s, s * rng.randf_range(1.0, 1.3), s))
			_push(b, "far", 8, p, Transform3D(basis, Vector3(p.x, y, p.y)), _pick(rng, far_pal))

	# 5. Ground cover inside the play space along the edge: ferns, leaves, stones.
	var trails: Array[Array] = []
	for m: Array in TRAIL_MOUTHS:
		trails.append([m[2], _side_xz(m[0], m[1], _edge_of(m[0], m[1]) + TRAIL_DEPTH)])
	gx = -63.0
	while gx <= 63.0:
		var gz := -63.0
		while gz <= 63.0:
			var p := Vector2(gx + rng.randf_range(-0.8, 0.8), gz + rng.randf_range(-0.8, 0.8))
			gz += 1.9
			var inside := -_outside(p)
			if inside < 0.3 or inside > 17.0 or not _is_clear_for_tree(p, 0.3):
				continue
			var skip := false
			for t: Array in trails:
				if _dist_to_segment(p, t[0], t[1]) < 1.8:
					skip = true
					break
			for puddle: Vector3 in PUDDLE_SPOTS:
				if p.distance_to(Vector2(puddle.x, puddle.z)) < puddle.y + 1.2:
					skip = true
					break
			if skip:
				continue
			var roll := rng.randf()
			var yaw := rng.randf() * TAU
			if roll < 0.45:
				var fs := rng.randf_range(0.55, 1.05)
				var fc := Color("#4e4a2c") if rng.randf() < 0.2 else _pick(rng, ["#33503b", "#3c5a3c", "#2f4b37"])
				_push(b, "fern", 4, p, Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3.ONE * fs), Vector3(p.x, 0.0, p.y)), fc)
			elif roll < 0.66:
				var sz := Vector3(rng.randf_range(0.5, 1.3), 1.0, rng.randf_range(0.45, 1.1))
				_push(b, "litter", 4, p, Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(sz), Vector3(p.x, 0.045 + rng.randf() * 0.004, p.y)), _pick(rng, ["#5e3420", "#6e4424", "#4c2c1e", "#6a5428", "#523a24"]))
			elif roll < 0.72:
				var ss := rng.randf_range(0.16, 0.32)
				_push(b, "rock", 4, p, Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(ss, ss * 0.8, ss)), Vector3(p.x, -0.06, p.y)), _pick(rng, rock_pal))
		gx += 1.9

	var counts: Array[String] = []
	for kind: String in ["spruce", "far", "bush", "rock", "log", "fern", "litter"]:
		var lists: Array = b.get(kind, [])
		var total := 0
		for i: int in lists.size():
			_multimesh_node("%s%d" % [kind.capitalize(), i], kind_meshes[kind], lists[i])
			total += (lists[i] as Array).size()
		counts.append("%s %d" % [kind, total])
	print("maple_hollow edge backdrop: ", ", ".join(counts))

	# 6. Ridges fading into the fog.
	var hills := add(scene, MeshInstance3D.new(), "NearRidge") as MeshInstance3D
	hills.mesh = _ridge_mesh(NEAR_RING_R, NEAR_RING_Y, false, 96, surface("#1d272d", "forest_floor", 0.06))
	hills.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var far_hills := add(scene, MeshInstance3D.new(), "FarRidge") as MeshInstance3D
	far_hills.mesh = _ridge_mesh(FAR_RING_R, FAR_RING_Y, true, 72, paint("#232c40"))
	far_hills.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 7. Far landmarks: a manned lookout on the north ridge, a radio mast and
	# the lights of the next valley to the south-east.
	var dark := paint("#26282c")
	var amber := lit("#ffbf6e")
	var red := lit("#ff4a3a")
	var ta := atan2(-0.82, -0.57)
	var tr := 146.0
	var tb := Vector3(cos(ta) * tr, _ring_y(ta, tr, NEAR_RING_R, NEAR_RING_Y, false) - 0.5, sin(ta) * tr)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			beam(tb + Vector3(2.4 * x, 0.0, 2.4 * z), tb + Vector3(1.4 * x, 15.0, 1.4 * z), 0.3, dark)
	for y: float in [4.0, 9.0]:
		beam(tb + Vector3(-2.1, y, -2.1), tb + Vector3(1.8, y + 4.5, 1.8), 0.14, dark)
		beam(tb + Vector3(2.1, y, -2.1), tb + Vector3(-1.8, y + 4.5, 1.8), 0.14, dark)
	box(tb + Vector3(0.0, 15.3, 0.0), Vector3(3.6, 0.7, 3.6), dark, false)
	box(tb + Vector3(0.0, 16.05, 0.0), Vector3(3.3, 0.8, 3.3), amber, false)
	tube(tb + Vector3(0.0, 17.2, 0.0), 2.6, 1.4, dark, 0.05)
	box(tb + Vector3(0.0, 18.2, 0.0), Vector3(0.35, 0.35, 0.35), red, false)
	var ma := atan2(0.55, 0.83)
	var mr := 244.0
	var mb := Vector3(cos(ma) * mr, _ring_y(ma, mr, FAR_RING_R, FAR_RING_Y, true) - 1.0, sin(ma) * mr)
	for k: int in 3:
		var ka := float(k) * TAU / 3.0
		beam(mb + Vector3(cos(ka) * 1.6, 0.0, sin(ka) * 1.6), mb + Vector3(0.0, 46.0, 0.0), 0.22, dark)
	for y: float in [23.0, 46.0]:
		box(mb + Vector3(0.0, y, 0.0), Vector3(0.7, 0.7, 0.7), red, false)
	var town := ["#ffd38a", "#ffeeb0", "#ffb86a", "#9fd0ff"]
	for i: int in 34:
		var a := ma + rng.randf_range(-0.22, 0.22)
		var r := rng.randf_range(226.0, 238.0)
		var at := Vector3(cos(a) * r, _ring_y(a, r, FAR_RING_R, FAR_RING_Y, true) + 0.4, sin(a) * r)
		box(at, Vector3.ONE * rng.randf_range(0.5, 0.9), lit(town[i % town.size()]), false)

	flush()
	props["edge_backdrop"] = save("res://props/borders/maple_hollow/edge_backdrop.scn")
	scene.free()
	_cast_shadow = true


# ------------------------------------------------------------------------------
# Level placement + collision
# ------------------------------------------------------------------------------

func district_edge() -> void:
	section("DistrictEdge")
	_cast_shadow = false
	prop("edge_backdrop", Vector3.ZERO)
	var gravel := surface("#b6aca0", "dirt_trail", 0.24)
	var dirt := surface("#9a8b7b", "dirt_trail", 0.26)

	# Logging road exits: ranger roadblock on the line, the road running on
	# into the woods and bending out of sight.
	for road: Array in ROAD_ENDS:
		var side: String = road[0]
		var c: float = road[1]
		var at := _side_xz(side, c, EDGE)
		prop("ranger_roadblock", Vector3(at.x, 0.0, at.y), _side_yaw(side))
		lamp(_local_to_world(side, c, EDGE, Vector3(FLOODLIGHT.x, 4.6, 1.2)), "#dfe8ff")
		var pts := _road_points(road)
		var w := float(road[2]) * 2.0
		_trail_ribbon(pts[0], pts[1], w, gravel, 0.026)
		_trail_ribbon(pts[1], pts[2], w - 0.6, gravel, 0.026)
	# West: the ranger pickup that set the block. East: a storm-felled pine and flares.
	model("cars", "truck", _local_to_world("W", 32.0, EDGE, Vector3(-1.2, 0.0, -9.5)), 5.0, 252.0, false, "#5d7a5a")
	var bark := surface("#5b463b", "wood", 0.42)
	var crown := surface("#2a3f3b", "forest_floor", 0.3)
	var fall_yaw := _side_yaw("E") + 10.0
	var fall := _local_to_world("E", 15.0, EDGE, Vector3(0.5, 0.0, -11.0))
	tube(fall + Vector3(0.0, 0.5, 0.0), 0.5, 15.0, bark, 0.7, false, Vector3(0.0, fall_yaw, 90.0))
	var tip := _local_to_world("E", 15.0, EDGE, Vector3(-6.5, 0.0, -9.9))
	tube(tip + Vector3(0.0, 1.2, 0.0), 1.9, 4.2, crown, 0.1, false, Vector3(0.0, fall_yaw, 90.0))
	for i: int in 3:
		var flare := _local_to_world("E", 15.0, EDGE, Vector3(-1.8 + float(i) * 1.8, 0.0, -3.0 - float(i % 2) * 0.8))
		box(flare + Vector3(0.0, 0.06, 0.0), Vector3(0.32, 0.07, 0.07), lit("#ff3b2f"), false, Vector3(0.0, float(i) * 50.0, 0.0))

	# Mill Creek leaves through culverts at both ends.
	for side: String in ["N", "S"]:
		var at := _side_xz(side, CREEK_X, EDGE)
		prop("creek_culvert", Vector3(at.x, 0.0, at.y), _side_yaw(side))

	# Game trails: from each enemy spawn into the trees to a blowdown.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1031
	for m: Array in TRAIL_MOUTHS:
		var side: String = m[0]
		var c: float = m[1]
		var start: Vector2 = m[2]
		var e := _edge_of(side, c)
		var mouth := _side_xz(side, c, e - 1.0)
		_trail_ribbon(start, mouth, 2.4, dirt, 0.021)
		_trail_ribbon(mouth, _side_xz(side, c, e + TRAIL_DEPTH - 0.4), 2.1, dirt, 0.021)
		var at := _side_xz(side, c, e + TRAIL_DEPTH - 0.5)
		prop("trail_blowdown", Vector3(at.x, 0.0, at.y), _side_yaw(side) + rng.randf_range(-4.0, 4.0))
	_cast_shadow = true


## Replaces the old invisible walls: collision sits exactly on the treeline,
## roadblock fences and culvert headwalls, with a notch down each game trail
## that ends at its blowdown.
func boundary() -> void:
	section("Treeline")
	for side: String in ["W", "E", "N", "S"]:
		var gaps: Array[Vector2] = []
		for m: Array in TRAIL_MOUTHS:
			if m[0] == side:
				gaps.append(Vector2(float(m[1]) - TRAIL_HW, float(m[1]) + TRAIL_HW))
		var cuts: Array[float] = [-66.0, 66.0]
		if side == "E":
			cuts.append(CEMETERY_SPAN.x)
			cuts.append(CEMETERY_SPAN.y)
		for gap: Vector2 in gaps:
			cuts.append(gap.x)
			cuts.append(gap.y)
		cuts.sort()
		for i: int in cuts.size() - 1:
			var a0 := cuts[i]
			var a1 := cuts[i + 1]
			var mid := (a0 + a1) * 0.5
			var in_gap := false
			for gap: Vector2 in gaps:
				if mid > gap.x and mid < gap.y:
					in_gap = true
			if in_gap or a1 - a0 < 0.01:
				continue
			_wall_box(side, a0, a1, _edge_of(side, mid), EDGE + WALL_DEPTH)
	for m: Array in TRAIL_MOUTHS:
		var side: String = m[0]
		var c: float = m[1]
		var e := _edge_of(side, c)
		_wall_box(side, c - TRAIL_HW - 1.0, c - TRAIL_HW, e, e + TRAIL_DEPTH + 1.5)
		_wall_box(side, c + TRAIL_HW, c + TRAIL_HW + 1.0, e, e + TRAIL_DEPTH + 1.5)
		_wall_box(side, c - TRAIL_HW, c + TRAIL_HW, e + TRAIL_DEPTH - 0.5, e + TRAIL_DEPTH + 1.5)
	_fallback_boundary()


func _fallback_boundary() -> void:
	section("FallbackBoundary")
	var verge_width := FALLBACK_EDGE - FLOOR_EDGE
	var verge_mid := (FALLBACK_EDGE + FLOOR_EDGE) * 0.5
	var wall_size := FALLBACK_EDGE * 2.0 + WALL_DEPTH * 2.0
	var wall_mid := FALLBACK_EDGE + WALL_DEPTH * 0.5
	# Solid verge matches the existing backdrop ground. Keep it outside the
	# main floor so the creek, bank cuts and other low ground stay open.
	for side: float in [-1.0, 1.0]:
		collider(Vector3(side * verge_mid, -1.65, 0.0), Vector3(verge_width, 3.1, FLOOR_EDGE * 2.0))
		collider(Vector3(0.0, -1.65, side * verge_mid), Vector3(FALLBACK_EDGE * 2.0, 3.1, verge_width))
		collider(Vector3(side * wall_mid, 23.0, 0.0), Vector3(WALL_DEPTH, 62.0, wall_size))
		collider(Vector3(0.0, 23.0, side * wall_mid), Vector3(wall_size, 62.0, WALL_DEPTH))


func _wall_box(side: String, a0: float, a1: float, d0: float, d1: float) -> void:
	var c := _side_xz(side, (a0 + a1) * 0.5, (d0 + d1) * 0.5)
	var h := WALL_TOP - WALL_BOTTOM
	var size := Vector3(d1 - d0, h, a1 - a0) if side == "W" or side == "E" else Vector3(a1 - a0, h, d1 - d0)
	collider(Vector3(c.x, (WALL_TOP + WALL_BOTTOM) * 0.5, c.y), size)
