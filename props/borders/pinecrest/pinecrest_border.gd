@tool
extends Node3D
## Pinecrest's edge of the world: a National Guard quarantine perimeter around
## the play space and the rest of the town continuing beyond it.
##
## Collision (built on every peer, dedicated server and editor included):
## - A 3.8 m screened quarantine fence on the old boundary line (|x|,|z| = 65).
##   Its collision is exactly the visible fence, top rail included.
## - Two stacked shipping containers (5.2 m) across each Main Street exit, tall
##   enough that the police cars parked there can't be used as a launch pad.
## - A two-storey neighbour's workshop behind the Pinecrest Lane carport, whose
##   roof overhangs the boundary line.
## - Low (<= 1.9 m) yard and staging props in the strips between the last
##   buildings and the fence. Nothing climbable sits close enough to the fence
##   to jump over it.
## The level's NavigationMesh was baked with this collision in place (this is
## a @tool script so the editor's "Bake NavigationMesh" sees it too).
##
## Visuals (skipped on headless/dedicated): everything is merged into one
## ArrayMesh per material, never casts shadows, has no collision past the
## fence line and adds no dynamic lights. Beyond the fence: backyards, houses,
## downtown blocks continuing along Main Street, a church, rail line and grain
## elevator, woods and a ring of fogged hills. Infected "breaches" (dug-out
## fence footings, an open manhole, a hole in the workshop wall) mark where
## the enemy spawns come in.

const L := 65.0
const FENCE_H := 3.8
const FENCE_T := 0.3
const CHECKPOINT_HALF := 12.0
const CONTAINER_H := 2.6
const CONTAINER_D := 2.55
const GARAGE_X := Vector2(-17.5, -3.5)
const GARAGE_D := 6.5
const GARAGE_H := 5.0
## Town Hall closes the west side of the square. It is tall because the
## gazebo roof (reachable from the downtown rooftop deck) is 6.5 m away.
const HALL_Z := Vector2(12.0, 44.0)
const HALL_D := 10.0
const HALL_H := 7.2

const TEXTURES := {
	"brick": preload("res://props/brick.png"),
	"stucco": preload("res://props/stucco.png"),
	"siding": preload("res://assets/textures/siding.png"),
	"shingles": preload("res://assets/textures/shingles_teal.png"),
	"wood": preload("res://assets/textures/wood.png"),
}

# Palette (1987 Halloween storm: muted, a little purple in the shadows).
const POST := "7b8288"
const WIRE := "3d4146"
const SCREEN_A := "2c3829"
const SCREEN_B := "323f2d"
const SCREEN_C := "3a4433"
const SANDBAG := "8a7a58"
const SANDBAG_DK := "6f6247"
const CONCRETE := "9a958b"
const OLIVE := "4c5636"
const OLIVE_DK := "3a4229"
const CANVAS := "7d7552"
const TIRE := "1d1c1e"
const NIGHT_GLASS := "1c2733"
const WINDOW_LIT := "ffc777/lit/0.85"
const WINDOW_TV := "6fd8e6/lit/0.7"
const LAMP := "ffe2a6/lit/2.4"
const FLOOD := "fff1c9/lit/3.4"
const SLUDGE := "52c25d/lit/0.55"
const MUD := "3b2e22"
const DIRT := "4a3828"
const HOLE := "070807"
const PINE := ["1d3529", "203a2c", "18302a", "243d33"]
const MAPLE := ["7c3a20", "8e5326", "6a3324", "86662a", "5b3324", "735a28"]
const TRUNK := "3e2c22"
const HILL := ["1b2626", "1f2a2b", "222832", "1d2424"]

class Batch:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()

static var _units := {}

var _built := false
var _visuals := true
var _web := false
var _rng := RandomNumberGenerator.new()
var _body: StaticBody3D
var _frame := Transform3D.IDENTITY
var _acc := {}  # material key -> Batch
var _mats := {}  # material key -> Material
var _beacon_mat: StandardMaterial3D
var _t := 0.0


func _ready() -> void:
	if _built:
		return
	_built = true
	var started := Time.get_ticks_usec()
	var net := get_node_or_null("/root/Net")
	_visuals = DisplayServer.get_name() != "headless" and not (net != null and net.get("dedicated"))
	_web = OS.has_feature("web") or (not Engine.is_editor_hint() and WebMaterials.enabled())
	_rng.seed = 1987
	_body = StaticBody3D.new()
	_body.name = "BorderCollision"
	add_child(_body)
	if _visuals:
		_init_materials()
	_build_perimeter()
	_build_checkpoint(-1.0)
	_build_checkpoint(1.0)
	_build_workshop()
	_build_town_hall()
	_build_fill()
	# Own RNG draw so the seeded scenery built after it stays identical.
	var rng_state := _rng.state
	_build_combat_cover()
	_rng.state = rng_state
	if _visuals:
		_build_breaches()
		_build_ground_beyond()
		_build_north()
		_build_west()
		_build_east()
		_build_south()
		_build_horizon()
		_guard_tank(Vector3(70.0, 0.02, 7.5), -105.0)
		_commit()
		var perf := get_node_or_null("/root/Perf")
		if perf and perf.has_method("mark"):
			perf.mark("pinecrest border %.1f ms" % ((Time.get_ticks_usec() - started) / 1000.0))
	set_process(_visuals and not Engine.is_editor_hint())


func _process(delta: float) -> void:
	_t += delta
	if _beacon_mat:
		_beacon_mat.emission_energy_multiplier = 3.2 if fmod(_t * 0.8, 1.0) < 0.35 else 0.15


# ==============================================================================
# MESH + COLLISION HELPERS
# ==============================================================================

func _init_materials() -> void:
	var ground := get_node_or_null("../Ground")
	if ground:
		for pair: Array in [["@grass", "Grass"], ["@asphalt", "MainStreet"], ["@sidewalk", "SidewalkNorth"]]:
			var csg := ground.get_node_or_null(pair[1]) as CSGShape3D
			if csg and csg.get("material"):
				_mats[pair[0]] = csg.get("material")
	if not _mats.has("@grass"):
		_mats["@grass"] = _m("2f4a2a")
	if not _mats.has("@asphalt"):
		_mats["@asphalt"] = _m("2a2a30")
	if not _mats.has("@sidewalk"):
		_mats["@sidewalk"] = _m("8e8a84")
	_beacon_mat = _m("ff2b1c/lit/3.0")


## "hex", "hex/texture", "hex/lit/energy" or "hex/metal".
func _m(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var fields := key.split("/")
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(fields[0])
	mat.roughness = 0.86
	if fields.size() > 1 and fields[1] == "lit":
		mat.emission_enabled = true
		mat.emission = mat.albedo_color
		mat.emission_energy_multiplier = float(fields[2]) if fields.size() > 2 else 1.0
	elif fields.size() > 1 and fields[1] == "metal":
		mat.metallic = 0.5
		mat.roughness = 0.5
	elif fields.size() > 1 and TEXTURES.has(fields[1]):
		mat.albedo_texture = TEXTURES[fields[1]]
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3.ONE * 0.52
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_mats[key] = mat
	return mat


static func _face(v: PackedVector3Array, n: PackedVector3Array, pts: Array, outward: Vector3) -> void:
	var normal: Vector3 = (pts[2] - pts[0]).cross(pts[1] - pts[0]).normalized()
	if normal.dot(outward) < 0.0:
		pts.reverse()
		normal = -normal
	for i in range(1, pts.size() - 1):
		for p: Vector3 in [pts[0], pts[i], pts[i + 1]]:
			v.append(p)
			n.append(normal)


## Unit shapes: "box" (centred cube), "prism" (gable, base at y 0, ridge along
## X at y 1) and "cyl:<sides>:<top ratio>" (base at y 0, top at y 1, r 0.5).
static func _unit(kind: String) -> Array:
	if _units.has(kind):
		return _units[kind]
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	if kind == "box":
		var c: Array[Vector3] = []
		for p in 8:
			c.append(Vector3(0.5 if p & 1 else -0.5, 0.5 if p & 2 else -0.5, 0.5 if p & 4 else -0.5))
		_face(v, n, [c[4], c[5], c[7], c[6]], Vector3.BACK)
		_face(v, n, [c[0], c[1], c[3], c[2]], Vector3.FORWARD)
		_face(v, n, [c[0], c[4], c[6], c[2]], Vector3.LEFT)
		_face(v, n, [c[1], c[5], c[7], c[3]], Vector3.RIGHT)
		_face(v, n, [c[2], c[3], c[7], c[6]], Vector3.UP)
		_face(v, n, [c[0], c[1], c[5], c[4]], Vector3.DOWN)
	elif kind == "prism":
		var a := Vector3(-0.5, 0, 0.5)
		var b := Vector3(0.5, 0, 0.5)
		var c2 := Vector3(0.5, 0, -0.5)
		var d := Vector3(-0.5, 0, -0.5)
		var r1 := Vector3(-0.5, 1, 0)
		var r2 := Vector3(0.5, 1, 0)
		_face(v, n, [a, b, r2, r1], Vector3(0, 1, 1))
		_face(v, n, [c2, d, r1, r2], Vector3(0, 1, -1))
		_face(v, n, [d, a, r1], Vector3.LEFT)
		_face(v, n, [b, c2, r2], Vector3.RIGHT)
		_face(v, n, [a, b, c2, d], Vector3.DOWN)
	else:
		var parts := kind.split(":")
		var sides := int(parts[1])
		var ratio := float(parts[2])
		var bottom: Array = []
		var top: Array = []
		for i in sides:
			var ang := TAU * i / sides
			var dir := Vector3(cos(ang), 0, sin(ang)) * 0.5
			bottom.append(dir)
			top.append(dir * ratio + Vector3.UP)
		for i in sides:
			var j := (i + 1) % sides
			var mid: Vector3 = (bottom[i] + bottom[j]) * 0.5
			if ratio <= 0.001:
				_face(v, n, [bottom[i], bottom[j], Vector3.UP], mid)
			else:
				_face(v, n, [bottom[i], bottom[j], top[j], top[i]], mid)
		if ratio > 0.001:
			_face(v, n, top.duplicate(), Vector3.UP)
		_face(v, n, bottom.duplicate(), Vector3.DOWN)
	_units[kind] = [v, n]
	return _units[kind]


func _emit(key: String, kind: String, xf: Transform3D) -> void:
	if not _visuals:
		return
	var u := _unit(kind)
	var batch: Batch = _acc.get(key)
	if batch == null:
		batch = Batch.new()
		_acc[key] = batch
	var world := _frame * xf
	batch.verts.append_array(world * (u[0] as PackedVector3Array))
	batch.normals.append_array(Transform3D(world.basis.orthonormalized(), Vector3.ZERO) * (u[1] as PackedVector3Array))


static func _rot(rot_deg: Vector3) -> Basis:
	return Basis.from_euler(rot_deg * (PI / 180.0))


func _box(key: String, center: Vector3, size: Vector3, rot_deg := Vector3.ZERO) -> void:
	_emit(key, "box", Transform3D(_rot(rot_deg).scaled_local(size), center))


func _cyl(key: String, base: Vector3, radius: float, height: float, sides := 6, ratio := 1.0, rot_deg := Vector3.ZERO) -> void:
	_emit(key, "cyl:%d:%.2f" % [sides, ratio], Transform3D(_rot(rot_deg).scaled_local(Vector3(radius * 2.0, height, radius * 2.0)), base))


func _disc(key: String, center: Vector3, rx: float, rz: float, yaw := 0.0, h := 0.02, sides := 7) -> void:
	_emit(key, "cyl:%d:1.00" % sides, Transform3D(_rot(Vector3(0, yaw, 0)).scaled_local(Vector3(rx * 2.0, h, rz * 2.0)), center))


func _roof(key: String, base: Vector3, w: float, d: float, rise: float, yaw := 0.0) -> void:
	_emit(key, "prism", Transform3D(_rot(Vector3(0, yaw, 0)).scaled_local(Vector3(w, rise, d)), base))


func _beam(key: String, a: Vector3, b: Vector3, thick: float) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.002:
		return
	var dir := d / length
	var q := Quaternion(Vector3.UP, dir) if dir.y > -0.999 else Quaternion(Vector3.RIGHT, PI)
	_emit(key, "box", Transform3D(Basis(q).scaled_local(Vector3(thick, length, thick)), (a + b) * 0.5))


## Flat strip on the ground from a to b (ruts, kerbs).
func _strip(key: String, a: Vector3, b: Vector3, width: float, h: float) -> void:
	var d := b - a
	var yaw := rad_to_deg(atan2(d.x, d.z))
	_box(key, (a + b) * 0.5, Vector3(width, h, d.length()), Vector3(0, yaw, 0))


## A collision box in the current frame. Matches a visual box of the same size.
func _solid(center: Vector3, size: Vector3, yaw_deg := 0.0) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.transform = _frame * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), center)
	_body.add_child(cs)


## Painted text as a flat TextMesh. (Not Label3D: map_signs.gd turns every
## Label3D in the level into a neon tube sign.) key is a material key.
func _label(text: String, pos: Vector3, facing: Vector3, pixel := 0.009, key := "1a1714", size := 48) -> void:
	if not _visuals:
		return
	var mesh := TextMesh.new()
	mesh.text = text
	mesh.font_size = size
	mesh.pixel_size = pixel
	mesh.depth = 0.0
	mesh.curve_step = 2.0
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _m(key)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(Basis.looking_at(-facing, Vector3.UP), pos)
	add_child(mi)


func _commit() -> void:
	var idx := 0
	for key: String in _acc:
		var batch: Batch = _acc[key]
		if batch.verts.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = batch.verts
		arrays[Mesh.ARRAY_NORMAL] = batch.normals
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.name = "Border_%d" % idx
		mi.mesh = mesh
		mi.material_override = _m(key)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(mi)
		idx += 1
	_acc.clear()


func _pick(list: Array) -> String:
	return list[_rng.randi() % list.size()]


func _near_any(p: Vector3, points: Array, radius: float) -> bool:
	for q: Vector3 in points:
		if Vector2(p.x - q.x, p.z - q.z).length() < radius:
			return true
	return false


# ==============================================================================
# THE PERIMETER (collision == visuals)
# ==============================================================================

func _build_perimeter() -> void:
	var n := Vector3(0, 0, -1)
	var s := Vector3(0, 0, 1)
	var w := Vector3(-1, 0, 0)
	var e := Vector3(1, 0, 0)
	_fence_run(Vector3(-L, 0, -L), Vector3(GARAGE_X.x, 0, -L), n)
	_fence_run(Vector3(GARAGE_X.y, 0, -L), Vector3(L, 0, -L), n)
	_fence_run(Vector3(-L, 0, L), Vector3(L, 0, L), s)
	_fence_run(Vector3(-L, 0, -L), Vector3(-L, 0, -CHECKPOINT_HALF), w)
	_fence_run(Vector3(-L, 0, HALL_Z.y), Vector3(-L, 0, L), w)
	_fence_run(Vector3(L, 0, -L), Vector3(L, 0, -CHECKPOINT_HALF), e)
	_fence_run(Vector3(L, 0, CHECKPOINT_HALF), Vector3(L, 0, L), e)
	# Heavier corner posts with sandbag skirts (visual, inside the fence footprint).
	for cx: float in [-L, L]:
		for cz: float in [-L, L]:
			_box(POST, Vector3(cx, (FENCE_H + 0.4) * 0.5, cz), Vector3(0.22, FENCE_H + 0.4, 0.22))
	# Floodlight masts just outside the fence, lamps aimed back into town.
	var masts := [
		[Vector3(-46, 0, -L - 1.4), n], [Vector3(-26, 0, -L - 1.4), n], [Vector3(14, 0, -L - 1.4), n],
		[Vector3(38, 0, -L - 1.4), n], [Vector3(58, 0, -L - 1.4), n],
		[Vector3(-50, 0, L + 1.4), s], [Vector3(-22, 0, L + 1.4), s], [Vector3(6, 0, L + 1.4), s],
		[Vector3(34, 0, L + 1.4), s], [Vector3(56, 0, L + 1.4), s],
		[Vector3(-L - 1.4, 0, -44), w], [Vector3(-L - 1.4, 0, -22), w], [Vector3(-L - 1.4, 0, 52), w],
		[Vector3(L + 1.4, 0, -44), e], [Vector3(L + 1.4, 0, -24), e], [Vector3(L + 1.4, 0, 30), e], [Vector3(L + 1.4, 0, 52), e],
	]
	for m: Array in masts:
		_flood_mast(m[0], -(m[1] as Vector3), 7.4)
	for c: Vector3 in [Vector3(-L - 4.5, 0, -L - 4.5), Vector3(L + 4.5, 0, -L - 4.5), Vector3(-L - 4.5, 0, L + 4.5), Vector3(L + 4.5, 0, L + 4.5)]:
		_guard_tower(c)


## One straight run of quarantine fence from a to b; out points away from town.
func _fence_run(a: Vector3, b: Vector3, out: Vector3) -> void:
	var length := a.distance_to(b)
	var dir := (b - a) / length
	var along := Vector3(absf(dir.x), 0, absf(dir.z))
	var across := Vector3(absf(out.x), 0, absf(out.z))
	var mid := (a + b) * 0.5
	_solid(mid + Vector3.UP * FENCE_H * 0.5, along * (length + FENCE_T) + across * FENCE_T + Vector3.UP * FENCE_H)
	if not _visuals:
		return
	var bays := maxi(1, ceili(length / 3.0))
	var bay := length / bays
	var tilt_axis := along  # screens lean around the run axis
	for i in bays + 1:
		var p := a + dir * (bay * i)
		_box(POST, p + Vector3.UP * (FENCE_H + 0.05) * 0.5, Vector3(0.11, FENCE_H + 0.05, 0.11))
		_beam(WIRE, p + Vector3.UP * FENCE_H, p + Vector3.UP * (FENCE_H + 0.48) + out * 0.46, 0.05)
		if i == bays:
			break
		var c := a + dir * (bay * (i + 0.5)) - out * 0.07
		var lean := _rng.randf_range(-1.6, 1.6)
		var shade := SCREEN_A if i % 2 == 0 else SCREEN_B
		if _rng.randf() < 0.12:
			shade = SCREEN_C
		_box(shade, c + Vector3.UP * (0.12 + (FENCE_H - 0.3) * 0.5), along * (bay - 0.05) + across * 0.04 + Vector3.UP * (FENCE_H - 0.3), tilt_axis * lean)
		# Sun-bleached stencil band every few bays.
		if i % 5 == 2:
			_box("bdb59a", c - out * 0.03 + Vector3.UP * 2.75, along * (bay * 0.7) + across * 0.02 + Vector3.UP * 0.16)
	_box(POST, mid + Vector3.UP * FENCE_H, along * length + across * 0.07 + Vector3.UP * 0.07)
	_box(POST, mid + Vector3.UP * 0.08, along * length + across * 0.05 + Vector3.UP * 0.05)
	for k in 3:
		var off := out * (0.15 * (k + 1)) + Vector3.UP * (FENCE_H + 0.16 * (k + 1))
		_box(WIRE, mid + off, along * length + across * 0.025 + Vector3.UP * 0.025)
	# Civil-defence placards, a few with readable text.
	var t := _rng.randf_range(4.0, 10.0)
	var count := 0
	while t < length - 2.0:
		var p2 := a + dir * t - out * 0.14 + Vector3.UP * 1.75
		_box("e2c845", p2, along * 1.15 + across * 0.03 + Vector3.UP * 0.82)
		_box("b3302a", p2 + Vector3.UP * 0.29 - out * 0.026, along * 1.11 + across * 0.012 + Vector3.UP * 0.18)
		_box("17150f", p2 - Vector3.UP * 0.1 - out * 0.026, along * 0.26 + across * 0.012 + Vector3.UP * 0.26, across * 45.0)
		if count % 3 == 1:
			# Printed notice under the placard (too small to read from the street).
			_box("e8e2cc", p2 - Vector3.UP * 0.62, along * 1.15 + across * 0.03 + Vector3.UP * 0.4)
			for k in 3:
				_box("3a3630", p2 - out * 0.026 - Vector3.UP * (0.52 + k * 0.1), along * (0.95 - k * 0.2) + across * 0.012 + Vector3.UP * 0.035)
		count += 1
		t += _rng.randf_range(15.0, 22.0)


func _flood_mast(base: Vector3, aim: Vector3, height: float) -> void:
	_box("5d6166", base + Vector3.UP * height * 0.5, Vector3(0.2, height, 0.2))
	var side := Vector3(aim.z, 0, -aim.x)
	var top := base + Vector3.UP * height
	_box("4a4e53", top, side * 1.7 + Vector3(absf(aim.x), 0, absf(aim.z)) * 0.12 + Vector3(0, 0.12, 0))
	for k: float in [-0.55, 0.0, 0.55]:
		var head := top + side * k + aim * 0.22 + Vector3.UP * 0.22
		_box("2e3135", head - aim * 0.08, Vector3(0.42, 0.36, 0.42))
		_box(FLOOD, head + aim * 0.14 - Vector3.UP * 0.04, (Vector3(absf(side.x), 0, absf(side.z)) * 0.34 + Vector3(absf(aim.x), 0, absf(aim.z)) * 0.05 + Vector3.UP * 0.28))


func _guard_tower(c: Vector3) -> void:
	var h := 5.6
	for dx: float in [-1.4, 1.4]:
		for dz: float in [-1.4, 1.4]:
			_beam("5b4736/wood", c + Vector3(dx * 1.25, 0, dz * 1.25), c + Vector3(dx, h, dz), 0.22)
	_box("6a533e/wood", c + Vector3.UP * h, Vector3(3.6, 0.2, 3.6))
	for side in 4:
		var yaw := side * 90.0
		var dir := _rot(Vector3(0, yaw, 0)) * Vector3(0, 0, 1.7)
		_box(SANDBAG, c + Vector3.UP * (h + 0.55) + dir, Vector3(3.5, 0.9, 0.35), Vector3(0, yaw, 0))
	for dx: float in [-1.6, 1.6]:
		for dz: float in [-1.6, 1.6]:
			_box("4b3a2c", c + Vector3(dx, h + 1.9, dz), Vector3(0.14, 2.6, 0.14))
	_roof("3c3a3e", c + Vector3.UP * (h + 3.1), 4.4, 4.4, 1.1)
	_box("2e3135", c + Vector3(0, h + 1.5, 0), Vector3(0.5, 0.45, 0.5))
	_box(FLOOD, c + Vector3(-signf(c.x) * 0.28, h + 1.5, -signf(c.z) * 0.28), Vector3(0.12, 0.34, 0.12))


# ==============================================================================
# MAIN STREET CHECKPOINTS (stacked containers; collision == visuals)
# ==============================================================================

func _build_checkpoint(s: float) -> void:
	# Inner face sits on the boundary line; containers stack two high.
	var x_in := s * L
	var cx := s * (L + CONTAINER_D * 0.5)
	_solid(Vector3(cx, CONTAINER_H, 0), Vector3(CONTAINER_D, CONTAINER_H * 2.0, CHECKPOINT_HALF * 2.0 + FENCE_T))
	# Sandbag revetment against the containers, clear of the parked police car.
	for span: Vector2 in [Vector2(-10.5, -6.0), Vector2(3.2, 10.0)]:
		var zc := (span.x + span.y) * 0.5
		var len := span.y - span.x
		_solid(Vector3(s * (L - 0.45), 0.5, zc), Vector3(0.9, 1.0, len))
		_sandbag_visual(Vector3(s * (L - 0.45), 0, zc), Vector3(0, 0, 1), len, 1.0, 0.9)
	if not _visuals:
		return
	var colors := [["7b3328", "2f4f66"], ["56603d", "8f5a2a"]]
	for row in 2:
		for half in 2:
			var z0 := -CHECKPOINT_HALF if half == 0 else 0.0
			_container(Vector3(s * (L + 0.05 + (CONTAINER_D - 0.05) * 0.5), row * CONTAINER_H, z0 + CHECKPOINT_HALF * 0.5), s, colors[row][half])
	# Razor wire coil along the top.
	var steps := 8
	var pitch := 0.5
	var coil_x := s * (L + 0.75)
	var prev := Vector3.ZERO
	var z := -CHECKPOINT_HALF
	var k := 0
	while z <= CHECKPOINT_HALF:
		var ang := TAU * k / steps
		var p := Vector3(coil_x + cos(ang) * 0.34, CONTAINER_H * 2.0 + 0.36 + sin(ang) * 0.34, z)
		if k > 0:
			_beam(WIRE, prev, p, 0.028)
		prev = p
		z += pitch / steps
		k += 1
	# Painted plywood notice on the inner face.
	var board := Vector3(x_in - s * 0.06, 3.75, 0)
	_box("e6dec4", board, Vector3(0.08, 1.9, 7.6))
	_box("b52f28", board + Vector3(-s * 0.01, 0.82, 0), Vector3(0.08, 0.26, 7.6))
	_box("b52f28", board + Vector3(-s * 0.01, -0.82, 0), Vector3(0.08, 0.26, 7.6))
	_label("QUARANTINE CHECKPOINT 2\nROAD CLOSED  -  NO EXIT\nBY ORDER OF THE GOVERNOR", board + Vector3(-s * 0.06, 0, 0), Vector3(-s, 0, 0), 0.0085, "171412", 52)
	for zz: float in [-9.0, 9.0]:
		var mast := Vector3(s * (L + 1.6), CONTAINER_H * 2.0, zz)
		_flood_mast(mast, Vector3(-s, 0, 0), 3.6)
	# Outside: the Guard's side of the roadblock.
	_army_truck(Vector3(s * (L + 9.0), 0, -4.2), 90.0 + (0.0 if s < 0 else 180.0) + 8.0 * s)
	_army_truck(Vector3(s * (L + 10.5), 0, 5.4), 90.0 + (0.0 if s < 0 else 180.0) - 6.0 * s)
	_tent(Vector3(s * (L + 19.0), 0, 15.5), 90.0)
	_tent(Vector3(s * (L + 19.0), 0, -16.0), 90.0)
	for i in 6:
		_jersey_visual(Vector3(s * (L + 5.0), 0, -9.0 + i * 3.6), 90.0)
	_cyl("e86d25", Vector3(s * (L + 6.5), 0, -11.0), 0.25, 0.75, 6, 0.2)
	_cyl("e86d25", Vector3(s * (L + 6.5), 0, 11.5), 0.25, 0.75, 6, 0.2)


func _container(c: Vector3, s: float, color: String) -> void:
	var len := CHECKPOINT_HALF - 0.08
	var d := CONTAINER_D - 0.05
	_box(color, c + Vector3.UP * CONTAINER_H * 0.5, Vector3(d, CONTAINER_H - 0.04, len))
	var dark := Color(color).darkened(0.35).to_html(false)
	var face_x := c.x - s * (d * 0.5 + 0.025)
	var z := c.z - len * 0.5 + 0.3
	while z < c.z + len * 0.5 - 0.2:
		_box(dark, Vector3(face_x, c.y + CONTAINER_H * 0.5, z), Vector3(0.05, CONTAINER_H - 0.3, 0.13))
		z += 0.55
	for y: float in [0.1, CONTAINER_H - 0.1]:
		_box(dark, Vector3(c.x, c.y + y, c.z), Vector3(d + 0.06, 0.16, len + 0.02))
	for end: float in [-1.0, 1.0]:
		for bar: float in [-0.75, -0.25, 0.25, 0.75]:
			_box(dark, Vector3(c.x + bar, c.y + CONTAINER_H * 0.5, c.z + end * (len * 0.5 + 0.02)), Vector3(0.06, CONTAINER_H - 0.25, 0.06))
	# Stencilled ID panel.
	_box("d8d0bb", Vector3(face_x - s * 0.04, c.y + CONTAINER_H - 0.55, c.z - len * 0.3), Vector3(0.02, 0.34, 1.9))


# ==============================================================================
# NEIGHBOUR'S WORKSHOP behind the carport (collision == visuals)
# ==============================================================================

func _build_workshop() -> void:
	var x0 := GARAGE_X.x
	var x1 := GARAGE_X.y
	var w := x1 - x0
	var cx := (x0 + x1) * 0.5
	var cz := -L - GARAGE_D * 0.5
	_solid(Vector3(cx, GARAGE_H * 0.5, cz), Vector3(w, GARAGE_H, GARAGE_D))
	if not _visuals:
		return
	_box("a49d92/brick", Vector3(cx, 1.5, cz), Vector3(w, 3.0, GARAGE_D))
	_box("8d7766/siding", Vector3(cx, 4.0, cz), Vector3(w, 2.0, GARAGE_D))
	_box("d9cfb8", Vector3(cx, 3.02, cz), Vector3(w + 0.1, 0.1, GARAGE_D + 0.1))
	_roof("4a4552/shingles", Vector3(cx, GARAGE_H, cz), w + 0.7, GARAGE_D + 0.8, 2.3)
	_roof("8d7766/siding", Vector3(cx, GARAGE_H - 0.01, cz), w - 0.02, GARAGE_D - 0.02, 2.2)
	_box("5a4f4a/brick", Vector3(cx - 4.5, GARAGE_H + 2.0, cz - 1.2), Vector3(0.8, 2.6, 0.8))
	var face := -L + 0.03
	# Boarded upper windows facing the cul-de-sac.
	for wx: float in [-14.6, -10.5, -6.4]:
		_box("d9cfb8", Vector3(wx, 4.05, face), Vector3(1.4, 1.2, 0.06))
		_box("a38556/wood", Vector3(wx, 4.05, face + 0.04), Vector3(1.2, 1.0, 0.05))
		_box("8a6f47/wood", Vector3(wx, 4.05, face + 0.07), Vector3(1.4, 0.18, 0.04), Vector3(0, 0, 18))
	# Condemned notice and a dead porch light.
	_box("ece7d6", Vector3(-12.6, 1.8, face + 0.02), Vector3(0.55, 0.7, 0.02))
	_box("b3302a", Vector3(-12.6, 2.05, face + 0.03), Vector3(0.55, 0.12, 0.02))
	# Far (north) side: roll-up door facing the alley beyond.
	_box("b7b3a8", Vector3(cx, 1.4, -L - GARAGE_D - 0.03), Vector3(5.0, 2.8, 0.06))
	for i in 7:
		_box("8f8b82", Vector3(cx, 0.3 + i * 0.4, -L - GARAGE_D - 0.07), Vector3(5.0, 0.05, 0.04))


# ==============================================================================
# PINECREST TOWN HALL on the west side of the square (collision == visuals)
# ==============================================================================

func _build_town_hall() -> void:
	var z0 := HALL_Z.x
	var z1 := HALL_Z.y
	var len := z1 - z0
	var cz := (z0 + z1) * 0.5
	var cx := -L - HALL_D * 0.5
	_solid(Vector3(cx, HALL_H * 0.5, cz), Vector3(HALL_D, HALL_H, len))
	# Doors chained shut behind a sandbag sill.
	_sandbag_wall(Vector3(-L + 0.45, 0, cz - 2.6), Vector3(-L + 0.45, 0, cz + 2.6))
	if not _visuals:
		return
	var face := -L + 0.02
	_box("8e4b3c/brick", Vector3(cx, 3.3, cz), Vector3(HALL_D, 6.6, len))
	_box("d6ccb4", Vector3(cx, 6.9, cz), Vector3(HALL_D + 0.2, 0.6, len + 0.2))
	_box("d6ccb4", Vector3(cx, 0.3, cz), Vector3(HALL_D + 0.04, 0.6, len + 0.04))
	_box("d6ccb4", Vector3(face, 3.45, cz), Vector3(0.04, 0.22, len))
	# Shallow portico: flush pilasters, pediment above the doors.
	for k: float in [-2.6, -0.9, 0.9, 2.6]:
		_box("e6dfcc", Vector3(face, 3.3, cz + k), Vector3(0.05, 6.0, 0.55))
	_box("e6dfcc", Vector3(face, 6.55, cz), Vector3(0.06, 0.5, 6.4))
	_emit("d6ccb4", "prism", Transform3D(Basis(Vector3.UP, PI * 0.5).scaled_local(Vector3(6.6, 1.5, 0.5)), Vector3(-L - 0.2, HALL_H, cz)))
	_box("4a2f2a", Vector3(face + 0.01, 1.35, cz), Vector3(0.04, 2.7, 2.2))
	_box("2c2a2c", Vector3(face + 0.03, 1.35, cz), Vector3(0.03, 2.7, 0.06))
	_beam("8d9095", Vector3(face + 0.06, 1.6, cz - 0.9), Vector3(face + 0.06, 1.2, cz + 0.9), 0.03)
	_box("ece7d6", Vector3(face + 0.05, 1.9, cz + 0.55), Vector3(0.02, 0.6, 0.45))
	_box("b3302a", Vector3(face + 0.06, 2.1, cz + 0.55), Vector3(0.02, 0.12, 0.45))
	_label("PINECREST TOWN HALL", Vector3(face + 0.06, 5.0, cz), Vector3(1, 0, 0), 0.012, "ebe0c7", 48)
	# Two floors of tall windows; the Civil Defense office upstairs is still lit.
	var z := z0 + 1.6
	while z < z1 - 1.0:
		if absf(z - cz) > 3.3:
			for f in 2:
				var wy := 1.9 + f * 3.1
				var key := NIGHT_GLASS
				if f == 1 and z > cz and _rng.randf() < 0.6:
					key = WINDOW_LIT
				_box("e6dfcc", Vector3(face, wy, z), Vector3(0.05, 1.9, 1.25))
				_box(key, Vector3(face + 0.02, wy, z), Vector3(0.04, 1.65, 1.0))
				if f == 0 and _rng.randf() < 0.5:
					_box("a38556/wood", Vector3(face + 0.05, wy, z), Vector3(0.03, 1.5, 1.1), Vector3(_rng.randf_range(-20, 20), 0, 0))
		z += 2.2
	# Clock tower, stopped at 11:47.
	var tower := Vector3(cx + 1.0, HALL_H, cz)
	_box("8e4b3c/brick", tower + Vector3.UP * 3.0, Vector3(4.0, 6.0, 4.0))
	_box("d6ccb4", tower + Vector3.UP * 6.1, Vector3(4.4, 0.3, 4.4))
	_cyl("2f2c36", tower + Vector3.UP * 6.2, 3.0, 4.2, 4, 0.0, Vector3(0, 45, 0))
	_cyl("efe3b8/lit/0.55", tower + Vector3(2.02, 3.6, 0), 0.9, 0.04, 12, 1.0, Vector3(0, 0, 90))
	_beam("1d1c1e", tower + Vector3(2.06, 3.6, 0), tower + Vector3(2.06, 4.05, -0.18), 0.06)
	_beam("1d1c1e", tower + Vector3(2.06, 3.6, 0), tower + Vector3(2.06, 3.82, 0.5), 0.05)
	# Roof and rooftop clutter seen from the square.
	_box("4a4552", Vector3(cx, HALL_H + 0.05, cz), Vector3(HALL_D - 0.4, 0.1, len - 0.4))
	for zz: float in [z0 + 4.0, z1 - 4.0]:
		_flood_mast(Vector3(-L - 0.8, HALL_H, zz), Vector3(1, 0, 0), 2.2)
	_box("e6dfcc", Vector3(-L - 0.3, HALL_H + 2.2, cz - 6.0), Vector3(0.1, 0.1, 0.1))


# ==============================================================================
# EDGE FILL inside the fence (low, collidable; navmesh baked around them)
# ==============================================================================

func _build_fill() -> void:
	# North park: Guard sandbag nest against the fence, picnic table, bin.
	_sandbag_nest(Vector3(-55.0, 0, -L), Vector3(0, 0, 1), 6.0, 2.8)
	_crate(Vector3(-55.0, 0, -63.6), 0.0, Vector3(0.9, 0.5, 0.6), OLIVE)
	_picnic_table(Vector3(-32.0, 0, -60.8), 12.0)
	_barrel(Vector3(-46.5, 0, -56.6), "3d4b3b")
	_barrel(Vector3(-24.0, 0, -62.8), "4a3f36")
	# Backyards behind the north houses.
	_bbq(Vector3(19.0, 0, -63.2), 8.0)
	_privacy_fence(Vector3(26.0, 0, -L + FENCE_T * 0.5), Vector3(26.0, 0, -59.5))
	_privacy_fence(Vector3(54.0, 0, -L + FENCE_T * 0.5), Vector3(54.0, 0, -58.5))
	_swing_set(Vector3(32.0, 0, -61.6))
	_kiddie_pool(Vector3(36.4, 0, -59.6))
	_doghouse(Vector3(47.2, 0, -63.0), 180.0)
	_woodpile(Vector3(53.0, 0, -62.2), 90.0, 3.0)
	# East: sandbag nest, tyres, drums behind the gas station.
	_sandbag_nest(Vector3(L, 0, -43.0), Vector3(-1, 0, 0), 6.0, 2.6)
	_tyre_stack(Vector3(61.2, 0, -18.0), 3)
	_tyre_stack(Vector3(62.2, 0, -16.9), 2)
	for p: Vector3 in [Vector3(58.4, 0, 46.2), Vector3(59.3, 0, 46.9), Vector3(58.9, 0, 45.1)]:
		_barrel(p, "4b5866")
	for p: Vector3 in [Vector3(62.0, 0, 54.0), Vector3(62.8, 0, 54.8), Vector3(61.4, 0, 55.3)]:
		_barrel(p, "c9a227", true)
	_tyre_stack(Vector3(56.6, 0, 60.4), 4)
	# South verge: abandoned evacuation queue and the Guard's staging line.
	_car_wreck(Vector3(-42.0, 0, 56.2), 75.0, "7a2f2f")
	_car_wreck(Vector3(-10.0, 0, 55.6), 100.0, "3f5f7a")
	_car_wreck(Vector3(8.0, 0, 57.0), 80.0, "c9b58a")
	_car_wreck(Vector3(36.0, 0, 55.4), 62.0, "4f6b4a")
	_car_wreck(Vector3(50.0, 0, 57.4), -20.0, "e6e3da", true, true)
	_sandbag_wall(Vector3(-14.0, 0, 61.2), Vector3(-6.0, 0, 61.2))
	_jersey(Vector3(-32.0, 0, 57.4), 20.0)
	_jersey(Vector3(-29.3, 0, 58.4), 20.0)
	_jersey(Vector3(27.2, 0, 57.0), -15.0)
	_jersey(Vector3(30.1, 0, 57.8), -15.0)
	for p: Vector3 in [Vector3(4.0, 0, 60.6), Vector3(4.8, 0, 61.3), Vector3(3.3, 0, 61.4)]:
		_barrel(p, "c9a227", true)
	for p: Vector3 in [Vector3(-55.0, 0, 59.2), Vector3(-55.8, 0, 59.9)]:
		_barrel(p, "4b5866")
	_light_trailer(Vector3(-2.0, 0, 62.3), Vector3(0, 0, -1))
	_hedge(Vector3(-62.0, 0, 52.8), Vector3(-51.6, 0, 52.8))
	_hedge(Vector3(14.0, 0, 52.6), Vector3(22.0, 0, 52.6))
	# South-east lawn behind the gas station: Guard supply point.
	_sandbag_nest(Vector3(44.0, 0, L), Vector3(0, 0, -1), 6.0, 2.6)
	_crate(Vector3(33.6, 0, 61.6), 8.0, Vector3(1.2, 1.1, 1.2), OLIVE)
	_crate(Vector3(35.0, 0, 61.9), -5.0, Vector3(1.2, 0.6, 1.2), OLIVE)
	_crate(Vector3(34.3, 0, 60.3), 20.0, Vector3(1.0, 0.55, 0.8), "6b5a3a")
	# Swung clear of the barrels so the corner behind GasBack isn't a pocket.
	_car_wreck(Vector3(50.0, 0, 49.0), 75.0, "4a5233")
	_jersey(Vector3(40.0, 0, 49.6), 5.0)
	_jersey(Vector3(43.1, 0, 49.9), 5.0)
	# North park: second table and a Guard supply stack.
	_picnic_table(Vector3(-50.5, 0, -57.4), -20.0)
	_crate(Vector3(-62.4, 0, -20.0), 0.0, Vector3(1.2, 1.0, 1.2), OLIVE)
	_crate(Vector3(-62.5, 0, -18.6), 12.0, Vector3(1.0, 0.6, 0.9), "6b5a3a")
	_tyre_stack(Vector3(62.0, 0, -56.0), 3)
	# West: nest on the fence, tyres, planters along the town square.
	_sandbag_nest(Vector3(-L, 0, -29.0), Vector3(1, 0, 0), 6.0, 2.6)
	_tyre_stack(Vector3(-60.5, 0, -38.2), 3)
	for z: float in [16.0, 24.0, 31.8]:
		_planter(Vector3(-62.5, 0, z))
	_jersey(Vector3(-60.2, 0, 47.0), 80.0)
	_barrel(Vector3(-58.2, 0, 57.4), "3d4b3b")
	# Visual-only ground wear so the verges don't read as untouched lawn.
	if _visuals:
		_ground_wear()


## Interior cover from the level-design pass. Same batched helpers and
## palette as the fill, so it adds collision on every peer but no materials,
## draw calls or lights. Vans (1.9 m) block head-height sight; jerseys,
## sandbags, hedges and tables are crouch cover. Every piece leaves at least
## 2 m of walkable gap to its neighbours.
func _build_combat_cover() -> void:
	# Main Street: two jackknifed vans split the 130 m street so neither
	# checkpoint has a straight line to the spawn awning. The north sidewalk
	# (z -5..-8) stays clear end to end as the deliberate rifle lane.
	_car_wreck(Vector3(-14.5, 0, -1.4), 62.0, "3f5f7a", true)
	_car_wreck(Vector3(31.5, 0, 3.0), 116.0, "e6e3da", true)
	_car_wreck(Vector3(-45.5, 0, 2.2), 100.0, "7a2f2f")
	# CD supply pallets past each awning end cut the south sidewalk lane, so
	# the spawn awning sees ~25 m along the shopfronts, not the whole street.
	_supply_stack(Vector3(-47.0, 0, 7.3), 8.0)
	_supply_stack(Vector3(25.6, 0, 7.3), -6.0)
	_sandbag_wall(Vector3(-48.0, 0, -11.6), Vector3(-43.0, 0, -11.6))
	# Pinecrest Lane mouth: the Guard's real line behind the story sawhorses.
	# Cover for the Crate2 drop without closing the lane.
	_jersey(Vector3(-6.4, 0, -14.0), 70.0)
	_jersey(Vector3(6.6, 0, -14.6), -65.0)
	_sandbag_wall(Vector3(-3.0, 0, -16.2), Vector3(1.0, 0, -16.2))
	# North park lawn: hedge row and tables so the Crate9 drop is contestable.
	_hedge(Vector3(-51.0, 0, -40.0), Vector3(-43.0, 0, -40.0))
	_picnic_table(Vector3(-37.5, 0, -45.5), 20.0)
	_picnic_table(Vector3(-52.5, 0, -33.5), -15.0)
	# North-east backyards: crouch cover around the Crate10 drop.
	_hedge(Vector3(47.0, 0, -31.0), Vector3(53.0, 0, -31.0))
	_picnic_table(Vector3(37.5, 0, -31.5), 10.0)
	# South lots: cover around the Crate5 / Crate6 drops.
	_car_wreck(Vector3(24.0, 0, 40.5), 35.0, "4f6b4a", true)
	_jersey(Vector3(30.0, 0, 35.0), 90.0)
	_jersey(Vector3(-17.0, 0, 33.0), 90.0)
	_crate(Vector3(-11.5, 0, 35.5), 15.0, Vector3(1.2, 1.1, 1.2), OLIVE)
	_crate(Vector3(-11.0, 0, 36.9), -8.0, Vector3(1.0, 0.6, 0.9), "6b5a3a")


## Two-high Civil Defense pallet (1.8 m): blocks head-height sight.
func _supply_stack(c: Vector3, yaw: float) -> void:
	_crate(c, yaw, Vector3(1.2, 1.0, 1.2), OLIVE)
	_solid(c + Vector3.UP * 1.4, Vector3(1.0, 0.8, 1.0), yaw + 9.0)
	_box("6b5a3a", c + Vector3.UP * 1.4, Vector3(1.0, 0.8, 1.0), Vector3(0, yaw + 9.0, 0))
	_box(OLIVE_DK, c + Vector3.UP * 1.81, Vector3(0.9, 0.02, 0.3), Vector3(0, yaw + 9.0, 0))


func _sandbag_visual(c: Vector3, along: Vector3, length: float, height: float, depth: float) -> void:
	if not _visuals:
		return
	var across := Vector3(absf(along.z), 0, absf(along.x))
	var rows := maxi(1, int(round(height / 0.25)))
	var bag := 0.62
	for r in rows:
		var n := int(floor(length / bag))
		var offset := (bag * 0.5) if r % 2 == 1 else 0.0
		for i in n:
			var t := -length * 0.5 + bag * 0.5 + i * bag + offset
			if t > length * 0.5 - bag * 0.3:
				continue
			var key := SANDBAG if (i + r) % 3 != 0 else SANDBAG_DK
			var sz := along.abs() * (bag - 0.04) + across * depth + Vector3.UP * 0.24
			_box(key, c + along * t + Vector3.UP * (0.13 + r * 0.25), sz, Vector3(0, 0, 0))


func _sandbag_wall(a: Vector3, b: Vector3, height := 1.0) -> void:
	var length := a.distance_to(b)
	var along := (b - a) / length
	var c := (a + b) * 0.5
	var yaw := rad_to_deg(atan2(along.x, along.z))
	_solid(c + Vector3.UP * height * 0.5, Vector3(0.9, height, length), yaw)
	if _visuals:
		var saved := _frame
		_frame = _frame * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), c)
		_sandbag_visual(Vector3.ZERO, Vector3(0, 0, 1), length, height, 0.9)
		_frame = saved


## U-shaped nest with its back to the fence; inward points into town.
func _sandbag_nest(fence_point: Vector3, inward: Vector3, width: float, depth: float) -> void:
	var side := Vector3(absf(inward.z), 0, absf(inward.x))
	var back := fence_point + inward * (FENCE_T * 0.5 + 0.45)
	_sandbag_wall(back - side * width * 0.5, back + side * width * 0.5)
	for k: float in [-1.0, 1.0]:
		var a := fence_point + inward * (FENCE_T * 0.5 + 0.9) + side * (width * 0.5 - 0.45) * k
		_sandbag_wall(a, a + inward * (depth - 0.9))


func _crate(c: Vector3, yaw: float, size: Vector3, color: String) -> void:
	_solid(c + Vector3.UP * size.y * 0.5, size, yaw)
	_box(color, c + Vector3.UP * size.y * 0.5, size, Vector3(0, yaw, 0))
	_box(OLIVE_DK, c + Vector3.UP * (size.y + 0.01), Vector3(size.x * 0.9, 0.02, size.z * 0.3), Vector3(0, yaw, 0))


func _barrel(c: Vector3, color: String, hazmat := false) -> void:
	_solid(c + Vector3.UP * 0.45, Vector3(0.6, 0.9, 0.6))
	_cyl(color, c, 0.3, 0.9, 8)
	var band := "2a2a2c" if not hazmat else "17150f"
	for y: float in [0.28, 0.62]:
		_cyl(band, c + Vector3.UP * y, 0.305, 0.04, 8)
	if hazmat:
		_box("17150f", c + Vector3(0, 0.45, 0.29), Vector3(0.2, 0.2, 0.02), Vector3(0, 0, 45))
	_cyl(Color(color).darkened(0.25).to_html(false), c + Vector3.UP * 0.9, 0.27, 0.02, 8)


func _picnic_table(c: Vector3, yaw: float) -> void:
	_solid(c + Vector3.UP * 0.39, Vector3(1.9, 0.78, 1.6), yaw)
	var saved := _frame
	_frame = _frame * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), c)
	_box("7a5a3c/wood", Vector3(0, 0.76, 0), Vector3(1.9, 0.06, 0.8))
	for z: float in [-0.65, 0.65]:
		_box("7a5a3c/wood", Vector3(0, 0.44, z), Vector3(1.9, 0.05, 0.3))
	for x: float in [-0.75, 0.75]:
		_box("5f452e/wood", Vector3(x, 0.38, 0), Vector3(0.08, 0.76, 1.5), Vector3(0, 0, 0))
	_frame = saved


func _bbq(c: Vector3, yaw: float) -> void:
	_solid(c + Vector3.UP * 0.52, Vector3(0.7, 1.05, 0.55), yaw)
	_cyl("1f1f22", c + Vector3.UP * 0.55, 0.32, 0.45, 8, 0.75)
	for k: float in [-0.22, 0.22]:
		_beam("39393c", c + Vector3(k, 0, k * 0.5), c + Vector3(k * 0.6, 0.6, k * 0.3), 0.04)
	_box("39393c", c + Vector3.UP * 0.5, Vector3(0.68, 0.03, 0.5), Vector3(0, yaw, 0))


func _privacy_fence(a: Vector3, b: Vector3, height := 1.8) -> void:
	var length := a.distance_to(b)
	var along := (b - a) / length
	var c := (a + b) * 0.5
	var size := Vector3(absf(along.x) * length + absf(along.z) * 0.14, height, absf(along.z) * length + absf(along.x) * 0.14)
	_solid(c + Vector3.UP * height * 0.5, size)
	if not _visuals:
		return
	var n := int(ceil(length / 0.16))
	for i in n:
		var p := a + along * (0.08 + i * (length / n))
		var h := height - (0.05 if i % 2 == 0 else 0.0) - _rng.randf_range(0.0, 0.04)
		var key := "8a6a48/wood" if i % 7 != 3 else "6f553a/wood"
		_box(key, p + Vector3.UP * h * 0.5, Vector3(0.15, h, 0.15) * Vector3(1, 1, 1) - Vector3(absf(along.z), 0, absf(along.x)) * 0.05)
	for y: float in [0.35, 1.4]:
		_box("5e4630/wood", c + Vector3.UP * y + Vector3(absf(along.z), 0, absf(along.x)) * 0.09, size * Vector3(1, 0, 1) * 0.999 + Vector3.UP * 0.09 - Vector3(absf(along.z), 0, absf(along.x)) * 0.09)


func _swing_set(c: Vector3) -> void:
	var h := 1.9
	for x: float in [-1.6, 1.6]:
		_solid(c + Vector3(x, h * 0.5, 0), Vector3(0.18, h, 1.4))
		_beam("b8463c", c + Vector3(x, 0, -0.7), c + Vector3(x, h, 0), 0.07)
		_beam("b8463c", c + Vector3(x, 0, 0.7), c + Vector3(x, h, 0), 0.07)
	_box("b8463c", c + Vector3(0, h, 0), Vector3(3.3, 0.08, 0.08))
	for x: float in [-0.65, 0.65]:
		var sway := 0.12 if x < 0.0 else -0.05
		_beam("8d9095", c + Vector3(x - 0.18, h, 0), c + Vector3(x - 0.18, 0.5, sway), 0.015)
		_beam("8d9095", c + Vector3(x + 0.18, h, 0), c + Vector3(x + 0.18, 0.5, sway), 0.015)
		_box("2c4f6e", c + Vector3(x, 0.48, sway), Vector3(0.48, 0.04, 0.2))


func _kiddie_pool(c: Vector3) -> void:
	_cyl("3f84b5", c, 1.15, 0.12, 10)
	_cyl("2e4b4c", c + Vector3.UP * 0.02, 1.02, 0.11, 10)
	_disc("6e7f45", c + Vector3(0.4, 0.135, 0.2), 0.32, 0.18, 30.0, 0.01)


func _doghouse(c: Vector3, yaw: float) -> void:
	_solid(c + Vector3.UP * 0.55, Vector3(1.0, 1.1, 1.3), yaw)
	var saved := _frame
	_frame = _frame * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), c)
	_box("a3553d/wood", Vector3(0, 0.38, 0), Vector3(1.0, 0.76, 1.3))
	_roof("3e3a3c", Vector3(0, 0.76, 0), 1.12, 1.4, 0.34, 90.0)
	_box(HOLE, Vector3(0, 0.3, 0.655), Vector3(0.42, 0.5, 0.02))
	_frame = saved


func _woodpile(c: Vector3, yaw: float, length: float) -> void:
	_solid(c + Vector3.UP * 0.5, Vector3(0.8, 1.0, length), yaw)
	var saved := _frame
	_frame = _frame * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), c)
	for r in 4:
		for i in int(length / 0.24):
			var z := -length * 0.5 + 0.12 + i * 0.24 + (0.12 if r % 2 else 0.0)
			if z > length * 0.5 - 0.1:
				continue
			_cyl("6b4b32" if (i + r) % 3 else "8a6b4a", Vector3(-0.4, 0.13 + r * 0.24, z), 0.12, 0.8, 5, 1.0, Vector3(0, 0, -90))
	_frame = saved


func _tyre_stack(c: Vector3, count: int) -> void:
	_solid(c + Vector3.UP * count * 0.13, Vector3(0.9, count * 0.26, 0.9))
	for i in count:
		_cyl(TIRE, c + Vector3(_rng.randf_range(-0.04, 0.04), i * 0.26, _rng.randf_range(-0.04, 0.04)), 0.45, 0.25, 8)
		_cyl("0c0c0d", c + Vector3(0, i * 0.26 + 0.002, 0), 0.22, 0.252, 8)


func _jersey_visual(c: Vector3, yaw: float) -> void:
	_box(CONCRETE, c + Vector3.UP * 0.18, Vector3(0.62, 0.36, 3.0), Vector3(0, yaw, 0))
	_box(CONCRETE, c + Vector3.UP * 0.58, Vector3(0.28, 0.44, 3.0), Vector3(0, yaw, 0))
	_box("c9a227", c + Vector3.UP * 0.62, Vector3(0.3, 0.1, 2.9), Vector3(0, yaw, 0))


func _jersey(c: Vector3, yaw: float) -> void:
	_solid(c + Vector3.UP * 0.4, Vector3(0.62, 0.8, 3.0), yaw)
	_jersey_visual(c, yaw)


func _planter(c: Vector3) -> void:
	_solid(c + Vector3.UP * 0.4, Vector3(1.2, 0.8, 1.2))
	_box(CONCRETE, c + Vector3.UP * 0.4, Vector3(1.2, 0.8, 1.2))
	_box(DIRT, c + Vector3.UP * 0.79, Vector3(1.0, 0.04, 1.0))
	_cyl("5a2f2a", c + Vector3.UP * 0.8, 0.35, 0.45, 6, 0.5)


func _hedge(a: Vector3, b: Vector3, height := 1.1) -> void:
	var length := a.distance_to(b)
	var along := (b - a) / length
	var across := Vector3(absf(along.z), 0, absf(along.x))
	var c := (a + b) * 0.5
	_solid(c + Vector3.UP * height * 0.5, along.abs() * length + across * 0.9 + Vector3.UP * height)
	if not _visuals:
		return
	var n := int(ceil(length / 1.2))
	for i in n:
		var p := a + along * ((i + 0.5) * length / n)
		var h := height + _rng.randf_range(-0.06, 0.08)
		_box(_pick(["263f24", "2b4627", "223a22"]), p + Vector3.UP * h * 0.5, along.abs() * (length / n + 0.08) + across * _rng.randf_range(0.86, 0.98) + Vector3.UP * h)


func _light_trailer(c: Vector3, aim: Vector3) -> void:
	_solid(c + Vector3.UP * 0.45, Vector3(2.2, 0.9, 1.2))
	_solid(c + Vector3.UP * 3.0, Vector3(0.18, 6.0, 0.18))
	_box("c9a227", c + Vector3.UP * 0.55, Vector3(2.2, 0.7, 1.2))
	_box("2a2a2c", c + Vector3.UP * 0.12, Vector3(2.3, 0.24, 1.3))
	for x: float in [-0.7, 0.7]:
		_cyl(TIRE, c + Vector3(x, 0.3, 0.62), 0.3, 0.12, 8, 1.0, Vector3(90, 0, 0))
	_box("6d7076", c + Vector3.UP * 3.0, Vector3(0.16, 6.0, 0.16))
	_box("3a3d42", c + Vector3.UP * 6.0, Vector3(1.7, 0.12, 0.12))
	for x: float in [-0.6, 0.0, 0.6]:
		_box("2e3135", c + Vector3(x, 6.3, 0) - aim * 0.05, Vector3(0.44, 0.38, 0.3))
		_box(FLOOD, c + Vector3(x, 6.28, 0) + aim * 0.13, Vector3(0.36, 0.3, 0.05))


## The cover footprints stay the same when the visual model changes.
func _car_wreck(c: Vector3, yaw: float, paint: String, van := false, ambulance := false) -> void:
	var length := 5.2 if van else 4.6
	var height := 1.9 if van else 1.5
	_solid(c + Vector3.UP * height * 0.5, Vector3(1.9, height, length), yaw)
	if not _visuals:
		return
	var asset: PackedScene = preload("res://assets/kenney/cars/sedan.glb")
	var bounds := Vector3(1.5, 1.3, 2.55)
	var center_z := -0.025
	if van:
		asset = preload("res://assets/kenney/cars/van.glb")
		bounds = Vector3(1.5, 1.35, 2.75)
		center_z = -0.025
	if ambulance:
		asset = preload("res://assets/kenney/cars/ambulance.glb")
		bounds = Vector3(1.5, 1.8, 3.25)
		center_z = -0.025
	var model := asset.instantiate() as Node3D
	model.scale = Vector3(1.9, height, length) / bounds
	model.rotation.y = deg_to_rad(yaw)
	model.position = c - model.basis.z * center_z
	model.set_script(preload("res://props/model_style.gd"))
	model.set("tint", Color.WHITE.lerp(Color(paint), 0.42))
	model.set("texture", preload("res://assets/kenney/cars/Textures/colormap.png"))
	add_child(model)


func _guard_tank(c: Vector3, yaw: float) -> void:
	var saved := _frame
	_frame = _frame * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), c)
	for side: float in [-1.0, 1.0]:
		_box(TIRE, Vector3(side * 1.18, 0.48, 0), Vector3(0.64, 0.9, 4.4))
		for z: float in [-1.65, -0.82, 0.0, 0.82, 1.65]:
			_cyl("4c5141", Vector3(side * 1.51, 0.45, z), 0.35, 0.13, 10, 1.0, Vector3(0, 0, 90))
		_box("66734d", Vector3(side * 1.2, 0.92, 0), Vector3(0.68, 0.16, 4.55))
	_box(OLIVE, Vector3(0, 0.99, 0), Vector3(2.45, 0.82, 4.35))
	_box("66734d", Vector3(0, 1.09, 2.0), Vector3(2.4, 0.53, 0.9), Vector3(-23, 0, 0))
	_cyl(OLIVE, Vector3(0, 1.65, 0.15), 1.06, 0.67, 8, 1.0)
	_cyl("4c5141", Vector3(0, 1.72, 1.82), 0.14, 1.9, 10, 1.0, Vector3(90, 0, 0))
	_cyl("66734d", Vector3(0.35, 2.02, -0.12), 0.32, 0.12, 8, 1.0)
	_frame = saved


func _ground_wear() -> void:
	# Trampled mud, tyre ruts and storm litter along every verge.
	for i in 46:
		var side := i % 4
		var t := _rng.randf_range(-60.0, 60.0)
		var depth := _rng.randf_range(1.5, 11.0)
		var p := Vector3(t, 0, -L + depth)
		if side == 1:
			p = Vector3(t, 0, L - depth)
		elif side == 2:
			p = Vector3(-L + depth, 0, t)
		elif side == 3:
			p = Vector3(L - depth, 0, t)
		if absf(p.x) < 64.0 and absf(p.z) < 64.0 and (side < 2 or absf(t) > 13.0):
			_disc(_pick([MUD, "2f3a24", "3a3524"]), p + Vector3.UP * 0.01, _rng.randf_range(0.8, 2.2), _rng.randf_range(0.6, 1.4), _rng.randf_range(0, 180), 0.016, 6)
			for k in 4:
				_box(_pick(MAPLE), p + Vector3(_rng.randf_range(-2, 2), 0.026, _rng.randf_range(-2, 2)), Vector3(0.2, 0.012, 0.15), Vector3(0, _rng.randf_range(0, 180), 0))
	var spots := [
		Vector3(-50, 0, -61), Vector3(-36, 0, -63), Vector3(-18, 0, -63), Vector3(8, 0, -63.4),
		Vector3(30, 0, -63), Vector3(44, 0, -60), Vector3(60, 0, -62), Vector3(62, 0, -34),
		Vector3(61, 0, -6), Vector3(62, 0, 18), Vector3(60, 0, 50), Vector3(44, 0, 62),
		Vector3(24, 0, 63), Vector3(-6, 0, 58), Vector3(-20, 0, 63), Vector3(-36, 0, 61),
		Vector3(-52, 0, 62), Vector3(-62, 0, 44), Vector3(-62, 0, 6), Vector3(-61, 0, -16),
		Vector3(-62, 0, -48), Vector3(14, 0, 60), Vector3(-46, 0, 55), Vector3(56, 0, -40),
	]
	for p: Vector3 in spots:
		_disc(MUD, p + Vector3.UP * 0.012, _rng.randf_range(1.2, 2.6), _rng.randf_range(0.8, 1.6), _rng.randf_range(0, 180), 0.02, 7)
		for i in 7:
			var q := p + Vector3(_rng.randf_range(-3.5, 3.5), 0.03, _rng.randf_range(-3.0, 3.0))
			_box(_pick(MAPLE), q, Vector3(0.22, 0.012, 0.16), Vector3(0, _rng.randf_range(0, 180), 0))
		if _rng.randf() < 0.5:
			_box("d9d3c2", p + Vector3(_rng.randf_range(-2, 2), 0.035, _rng.randf_range(-2, 2)), Vector3(0.45, 0.012, 0.32), Vector3(0, _rng.randf_range(0, 180), 0))
	# Tyre ruts where Guard trucks drove along the south and east verges.
	for rut: Array in [[Vector3(-60, 0, 63.0), Vector3(58, 0, 63.0)], [Vector3(63.2, 0, 60), Vector3(63.2, 0, 44)], [Vector3(-63.2, 0, -60), Vector3(-63.2, 0, -14)]]:
		var a: Vector3 = rut[0]
		var b: Vector3 = rut[1]
		var along := (b - a).normalized()
		var across := Vector3(along.z, 0, -along.x)
		for k: float in [-0.85, 0.85]:
			var seg := 6
			for i in seg:
				var p0 := a.lerp(b, float(i) / seg) + across * (k + _rng.randf_range(-0.08, 0.08))
				var p1 := a.lerp(b, float(i + 1) / seg) + across * (k + _rng.randf_range(-0.08, 0.08))
				_strip("31261c", p0 + Vector3.UP * 0.014, p1 + Vector3.UP * 0.014, 0.28, 0.012)


# ==============================================================================
# BREACHES: where the infected get in (visual only)
# ==============================================================================

func _build_breaches() -> void:
	# Dug under the fence footing (park, backyards, south verge, behind the gas station).
	_dug_breach(Vector3(-40, 0, -L), Vector3(0, 0, 1), Vector3(-40, 0, -61))
	_dug_breach(Vector3(40, 0, -L), Vector3(0, 0, 1), Vector3(40, 0, -61))
	_dug_breach(Vector3(-25, 0, L), Vector3(0, 0, -1), Vector3(-25, 0, 61))
	_dug_breach(Vector3(20, 0, L), Vector3(0, 0, -1), Vector3(20, 0, 61))
	_dug_breach(Vector3(L, 0, 41), Vector3(-1, 0, 0), Vector3(61, 0, 40))
	# Pried-open manholes under Main Street at both checkpoints.
	_manhole(Vector3(-58, 0.06, 2))
	_manhole(Vector3(58, 0.06, 2))
	# Hole knocked through the workshop wall behind the carport.
	var face := -L + 0.03
	_box(HOLE, Vector3(-8.0, 0.36, face + 0.01), Vector3(1.15, 0.72, 0.04))
	_box("6e6a62", Vector3(-8.0, 0.76, face + 0.03), Vector3(1.35, 0.12, 0.06), Vector3(0, 0, 7))
	for i in 8:
		var p := Vector3(-8.0 + _rng.randf_range(-1.1, 1.1), 0.07, -64.5 + _rng.randf_range(0.0, 0.9))
		_box(_pick(["8f897e", "7a756c", "a49d92"]), p, Vector3(0.28, 0.14, 0.2) * _rng.randf_range(0.6, 1.3), Vector3(_rng.randf_range(-20, 20), _rng.randf_range(0, 180), 0))
	_sludge_trail(Vector3(-8, 0, -64.4), Vector3(-8, 0, -61.5))


func _dug_breach(at: Vector3, inward: Vector3, spawn: Vector3) -> void:
	var along := Vector3(absf(inward.z), 0, absf(inward.x))
	var foot := at + inward * (FENCE_T * 0.5 + 0.02)
	# The visible gap is too low for anyone upright; the fence collision is unchanged.
	_box(HOLE, foot + Vector3.UP * 0.22, along * 1.3 + inward.abs() * 0.04 + Vector3.UP * 0.44)
	_disc(HOLE, foot + inward * 0.35 + Vector3.UP * 0.01, 0.8, 0.5, 0.0 if along.x > 0.5 else 90.0, 0.02, 7)
	for k: float in [-1.0, 1.0]:
		_cyl(DIRT, foot + along * (k * 1.05) + inward * 0.55, 0.62, 0.38, 6, 0.35)
	# Screen torn up from the footing and flapping inward.
	var tilt := 34.0
	var rot := Vector3(tilt * inward.z, 0, -tilt * inward.x)
	_box(SCREEN_C, foot + Vector3.UP * 0.62 + inward * 0.2, along * 1.4 + inward.abs() * 0.04 + Vector3.UP * 0.62, rot)
	_sludge_trail(foot + inward * 0.6, spawn)


func _manhole(c: Vector3) -> void:
	_cyl("454542", c, 0.62, 0.012, 10)
	_cyl(HOLE, c + Vector3.UP * 0.004, 0.48, 0.012, 10)
	_cyl("5a5a57", c + Vector3(0.95, 0.03, 0.55), 0.55, 0.05, 10, 1.0, Vector3(6, 0, -9))
	for i in 5:
		var p := c + Vector3(_rng.randf_range(-1.4, 1.4), 0.002, _rng.randf_range(-1.4, 1.4))
		_disc(SLUDGE, p, _rng.randf_range(0.15, 0.4), _rng.randf_range(0.1, 0.3), _rng.randf_range(0, 180), 0.01, 6)


func _sludge_trail(a: Vector3, b: Vector3) -> void:
	var n := maxi(3, int(a.distance_to(b) / 0.7))
	for i in n:
		var p := a.lerp(b, float(i) / (n - 1)) + Vector3(_rng.randf_range(-0.3, 0.3), 0.018, _rng.randf_range(-0.3, 0.3))
		_disc(SLUDGE, p, _rng.randf_range(0.12, 0.3), _rng.randf_range(0.08, 0.2), _rng.randf_range(0, 180), 0.01, 6)
		_disc("1c2a1b", p + Vector3(0.15, -0.004, 0.1), 0.35, 0.22, _rng.randf_range(0, 180), 0.01, 6)


# ==============================================================================
# BACKDROP (non-collidable, beyond the fence)
# ==============================================================================

func _build_ground_beyond() -> void:
	var far := 420.0
	var edge := 67.0
	var half := (far - edge) * 0.5
	_box("@grass", Vector3(0, -0.1, -(edge + half)), Vector3(far * 2.0, 0.2, far - edge))
	_box("@grass", Vector3(0, -0.1, edge + half), Vector3(far * 2.0, 0.2, far - edge))
	_box("@grass", Vector3(-(edge + half), -0.1, 0), Vector3(far - edge, 0.2, edge * 2.0))
	_box("@grass", Vector3(edge + half, -0.1, 0), Vector3(far - edge, 0.2, edge * 2.0))
	# Main Street runs on past both checkpoints; cross streets frame the blocks.
	for s: float in [-1.0, 1.0]:
		_box("@asphalt", Vector3(s * (edge + half), 0.03, 0), Vector3(far - edge, 0.06, 9.0))
		_box("@sidewalk", Vector3(s * (edge + 60.0), 0.028, -6.25), Vector3(120.0, 0.056, 3.5))
		_box("@sidewalk", Vector3(s * (edge + 60.0), 0.028, 6.25), Vector3(120.0, 0.056, 3.5))
		var x := edge + 2.0
		while x < 260.0:
			_box("e3c04a", Vector3(s * x, 0.065, 0), Vector3(2.2, 0.01, 0.16))
			x += 6.0
		_box("@asphalt", Vector3(s * 104.0, 0.025, 0), Vector3(8.0, 0.05, far * 2.0))
	_box("@asphalt", Vector3(0, 0.025, -100.0), Vector3(far * 2.0, 0.05, 8.0))
	# Flooded drainage ditch along the south fence.
	_box("2c241c", Vector3(0, 0.008, 70.2), Vector3(far * 2.0, 0.016, 5.6))
	_box("1b2a33/metal", Vector3(0, 0.022, 70.2), Vector3(far * 2.0, 0.012, 3.6))
	var x2 := -150.0
	while x2 < 150.0:
		x2 += _rng.randf_range(2.0, 5.0)
		for k in 3:
			_beam("4f5a33", Vector3(x2 + k * 0.12, 0, 68.3 + _rng.randf_range(-0.2, 0.2)), Vector3(x2 + k * 0.2 + 0.1, _rng.randf_range(0.5, 1.0), 68.1), 0.04)


func _streetlight(base: Vector3, arm_dir: Vector3) -> void:
	_box("5d6166", base + Vector3.UP * 3.6, Vector3(0.16, 7.2, 0.16))
	_beam("5d6166", base + Vector3.UP * 7.1, base + Vector3.UP * 7.3 + arm_dir * 1.8, 0.1)
	_box("2e3135", base + Vector3.UP * 7.2 + arm_dir * 1.9, Vector3(0.5, 0.18, 0.5))
	_box(LAMP, base + Vector3.UP * 7.08 + arm_dir * 1.9, Vector3(0.36, 0.06, 0.36))


func _pine(base: Vector3, h: float) -> void:
	var col := _pick(PINE)
	_cyl(TRUNK, base, h * 0.04, h * 0.25, 5)
	var r := h * 0.24
	for i in 3:
		var y := h * (0.18 + i * 0.24)
		_cyl(col, base + Vector3.UP * y, r * (1.0 - i * 0.24), h * 0.42, 6, 0.0, Vector3(0, _rng.randf_range(0, 60), 0))


func _maple(base: Vector3, h: float, bare := false) -> void:
	_cyl(TRUNK, base, h * 0.05, h * 0.5, 5)
	if bare:
		for i in 5:
			var ang := TAU * i / 5.0 + _rng.randf()
			var a := base + Vector3.UP * h * _rng.randf_range(0.4, 0.55)
			_beam(TRUNK, a, a + Vector3(cos(ang) * h * 0.28, h * 0.35, sin(ang) * h * 0.28), h * 0.025)
		return
	var col := _pick(MAPLE)
	var col2 := Color(col).darkened(0.18).to_html(false)
	var yaw := _rng.randf_range(0, 60)
	_cyl(col2, base + Vector3.UP * h * 0.42, h * 0.22, h * 0.26, 6, 1.3, Vector3(0, yaw, 0))
	_cyl(col, base + Vector3.UP * h * 0.68, h * 0.285, h * 0.26, 6, 0.4, Vector3(0, yaw + 30, 0))
	var off := Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized() * h * 0.2
	_cyl(col2, base + off + Vector3.UP * h * 0.5, h * 0.16, h * 0.26, 6, 0.5, Vector3(0, yaw + 15, 0))


func _tree(base: Vector3, h: float) -> void:
	var roll := _rng.randf()
	if roll < 0.45:
		_pine(base, h * 1.25)
	elif roll < 0.85:
		_maple(base, h)
	else:
		_maple(base, h, true)


## Two-storey (or one-storey) frame house; local +Z is the front door side.
func _house(pos: Vector3, yaw: float, w: float, d: float, floors: int, lit := 0.3) -> void:
	var saved := _frame
	_frame = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), pos)
	var wall: String = _pick(["b8b0a0/siding", "c4a888/siding", "9fb0b2/siding", "c09a90/siding", "d0c4a4/siding", "a8705c/brick", "a7b59a/siding"])
	var trim := "d9cfb8"
	var roof: String = _pick(["3e3b46/shingles", "4b3a35/shingles", "35403f/shingles"])
	var h := 2.9 * floors + 0.4
	_box(wall, Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_box("6f675c/brick", Vector3(0, 0.25, 0), Vector3(w + 0.06, 0.5, d + 0.06))
	var rise := 3.0 if floors == 2 else 3.2
	if _rng.randf() < 0.5:
		_roof(roof, Vector3(0, h, 0), w + 0.7, d + 0.8, rise)
		_roof(wall, Vector3(0, h - 0.01, 0), w - 0.02, d - 0.02, rise - 0.1)
	else:
		_roof(roof, Vector3(0, h, 0), d + 0.8, w + 0.7, rise, 90.0)
		_roof(wall, Vector3(0, h - 0.01, 0), d - 0.02, w - 0.02, rise - 0.1, 90.0)
	_box("5a4f4a/brick", Vector3(w * 0.3, h + rise * 0.6, -d * 0.2), Vector3(0.7, rise + 1.0, 0.7))
	for face: float in [1.0, -1.0]:
		for f in floors:
			for wx: float in [-w * 0.3, w * 0.3]:
				if face > 0 and f == 0 and wx < 0:
					continue
				var key := NIGHT_GLASS
				var roll := _rng.randf()
				if roll < lit:
					key = WINDOW_LIT
				elif roll < lit + 0.06:
					key = WINDOW_TV
				var wy := 1.55 + f * 2.9
				_box(trim, Vector3(wx, wy, face * (d * 0.5 + 0.03)), Vector3(1.4, 1.35, 0.06))
				_box(key, Vector3(wx, wy, face * (d * 0.5 + 0.06)), Vector3(1.18, 1.13, 0.04))
	_box(trim, Vector3(-w * 0.3, 1.15, d * 0.5 + 0.03), Vector3(1.2, 2.3, 0.06))
	_box("5b3b33", Vector3(-w * 0.3, 1.1, d * 0.5 + 0.06), Vector3(0.95, 2.1, 0.04))
	_box("8f877a", Vector3(-w * 0.3, 0.12, d * 0.5 + 0.9), Vector3(2.2, 0.24, 1.6))
	if _rng.randf() < 0.55:
		_box(trim, Vector3(-w * 0.3, 2.55, d * 0.5 + 0.9), Vector3(2.4, 0.14, 1.8))
		for k: float in [-1.0, 1.0]:
			_box(trim, Vector3(-w * 0.3 + k * 1.05, 1.25, d * 0.5 + 1.65), Vector3(0.12, 2.5, 0.12))
	_frame = saved


func _storefront(pos: Vector3, yaw: float, w: float, d: float, floors: int) -> void:
	var saved := _frame
	_frame = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), pos)
	var wall: String = _pick(["9b5a46/brick", "8a4c3d/brick", "b08a6a/stucco", "a07a5e/brick", "7d6a5c/brick", "c2a98a/stucco"])
	var h := 4.2 + (floors - 1) * 3.2
	_box(wall, Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_box("cfc4ad", Vector3(0, h + 0.2, 0), Vector3(w + 0.3, 0.4, d + 0.3))
	_box("cfc4ad", Vector3(0, 4.15, d * 0.5 + 0.05), Vector3(w, 0.25, 0.12))
	var shop_lit := _rng.randf() < 0.35
	_box(WINDOW_LIT if shop_lit else NIGHT_GLASS, Vector3(0, 1.75, d * 0.5 + 0.04), Vector3(w - 1.4, 2.4, 0.06))
	_box("2b2a2d", Vector3(w * 0.32, 1.15, d * 0.5 + 0.07), Vector3(1.1, 2.3, 0.04))
	var awning: String = _pick(["8f2f35", "2f5f6f", "6f4a8a", "3d6b3f", "a8742c"])
	_box(awning, Vector3(0, 3.55, d * 0.5 + 0.85), Vector3(w - 0.8, 0.1, 1.7), Vector3(-16, 0, 0))
	_box(_pick(["d8c27a", "e2d6bd", "b9d2d0"]), Vector3(0, 3.9, d * 0.5 + 0.09), Vector3(w * 0.6, 0.5, 0.06))
	for f in range(1, floors):
		var count := maxi(2, int(w / 3.2))
		for i in count:
			var wx := -w * 0.5 + w * (i + 0.5) / count
			var key := WINDOW_LIT if _rng.randf() < 0.22 else NIGHT_GLASS
			_box("cfc4ad", Vector3(wx, 4.2 + (f - 1) * 3.2 + 1.6, d * 0.5 + 0.03), Vector3(1.2, 1.7, 0.06))
			_box(key, Vector3(wx, 4.2 + (f - 1) * 3.2 + 1.6, d * 0.5 + 0.06), Vector3(0.98, 1.48, 0.04))
	if _rng.randf() < 0.5:
		_box("6d7076", Vector3(-w * 0.2, h + 0.85, -d * 0.15), Vector3(1.6, 1.0, 1.2))
	_frame = saved


func _army_truck(pos: Vector3, yaw: float) -> void:
	var saved := _frame
	_frame = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), pos)
	_box(OLIVE_DK, Vector3(0, 0.75, 0), Vector3(2.3, 0.5, 7.2))
	_box(OLIVE, Vector3(0, 1.5, 2.6), Vector3(2.3, 1.4, 1.9))
	_box(OLIVE, Vector3(0, 1.0, 3.75), Vector3(2.2, 0.9, 0.7))
	_box(NIGHT_GLASS, Vector3(0, 1.95, 3.53), Vector3(2.0, 0.5, 0.05))
	_box(CANVAS, Vector3(0, 2.0, -1.2), Vector3(2.4, 2.1, 4.6))
	_roof(CANVAS, Vector3(0, 3.05, -1.2), 4.6, 2.4, 0.3, 90.0)
	_box("e6e0cf", Vector3(1.21, 1.5, 2.6), Vector3(0.02, 0.4, 0.4))
	for z: float in [2.7, -0.6, -2.2]:
		for x: float in [-1.08, 1.08]:
			_cyl(TIRE, Vector3(x, 0.52, z), 0.52, 0.34, 8, 1.0, Vector3(0, 0, 90))
	_frame = saved


func _tent(pos: Vector3, yaw: float) -> void:
	var saved := _frame
	_frame = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), pos)
	_box(OLIVE, Vector3(0, 0.9, 0), Vector3(6.0, 1.8, 4.6))
	_roof(OLIVE_DK, Vector3(0, 1.8, 0), 6.2, 4.8, 1.4)
	_box("e9e3d2", Vector3(0, 1.6, 2.32), Vector3(1.4, 1.0, 0.02))
	_box("b3302a", Vector3(0, 1.6, 2.34), Vector3(0.9, 0.22, 0.02))
	_box("b3302a", Vector3(0, 1.6, 2.34), Vector3(0.22, 0.75, 0.02))
	_box(WINDOW_LIT, Vector3(1.8, 0.9, 2.31), Vector3(1.2, 1.4, 0.02))
	_frame = saved


func _build_north() -> void:
	# Backyards beyond the fence: privacy fences, sheds, swing sets, trees.
	var x := -24.0
	while x < 128.0:
		_box("7a5c40/wood", Vector3(x, 0.9, -69.6), Vector3(0.14, 1.8, 5.6))
		x += _rng.randf_range(14.0, 18.0)
	_box("7a5c40/wood", Vector3(52.0, 0.9, -72.4), Vector3(152.0, 1.8, 0.14))
	for sx: float in [8.0, 30.0, 61.0, 92.0]:
		var p := Vector3(sx, 0, -70.0)
		_box("9b8f7a/siding", p + Vector3.UP * 1.1, Vector3(2.6, 2.2, 2.2))
		_roof("3e3b46/shingles", p + Vector3.UP * 2.2, 2.9, 2.5, 0.8)
	var houses := [-6.0, 12.0, 28.0, 44.0, 60.0, 76.0, 92.0, 108.0, 124.0]
	for hx: float in houses:
		_house(Vector3(hx + _rng.randf_range(-1.5, 1.5), 0, -79.5 + _rng.randf_range(-1.0, 1.0)), 180.0, _rng.randf_range(9.0, 11.5), _rng.randf_range(8.0, 9.0), 2 if _rng.randf() < 0.85 else 1, 0.38)
	for hx: float in [-16.0, 0.0, 16.0, 32.0, 48.0, 64.0, 80.0, 96.0, 112.0, 128.0]:
		_house(Vector3(hx + _rng.randf_range(-1.5, 1.5), 0, -114.0), 0.0, _rng.randf_range(9.0, 11.0), _rng.randf_range(8.0, 9.0), 2 if _rng.randf() < 0.5 else 1, 0.35)
	for lx: float in [-20.0, 6.0, 32.0, 58.0, 84.0, 110.0]:
		_streetlight(Vector3(lx, 0, -105.0), Vector3(0, 0, 1))
	for i in 40:
		var p := Vector3(_rng.randf_range(-22, 130), 0, _rng.randf_range(-130, -67.5))
		if absf(p.z + 100.0) < 6.0 or absf(p.x - 104.0) < 5.0 or absf(p.z + 79.5) < 6.0 or absf(p.z + 114.0) < 6.0:
			continue
		_tree(p, _rng.randf_range(6.5, 9.5))
	# Pinecrest Woods north-west of the park.
	var density := 6.5 if not _web else 8.5
	var zz := -68.0
	while zz > -170.0:
		var xx := -150.0
		while xx < -24.0:
			var p := Vector3(xx + _rng.randf_range(-2.5, 2.5), 0, zz + _rng.randf_range(-2.5, 2.5))
			if not (absf(p.z + 100.0) < 5.0 or absf(p.x + 104.0) < 5.0):
				if p.x < -36.0 or p.z < -72.0:
					_pine(p, _rng.randf_range(9.0, 15.0))
			xx += density
		zz -= density


func _build_west() -> void:
	# Downtown continues west along Main Street.
	for s: float in [-1.0, 1.0]:
		var x := -70.0
		while x > -175.0:
			var w := _rng.randf_range(9.0, 13.0)
			var d := _rng.randf_range(11.0, 15.0)
			if absf(x - w * 0.5 + 104.0) > w * 0.5 + 4.5:
				_storefront(Vector3(x - w * 0.5, 0, s * (8.0 + d * 0.5)), 0.0 if s < 0 else 180.0, w, d, _rng.randi_range(2, 3))
			x -= w + _rng.randf_range(0.0, 1.5)
	for lx: float in [-76.0, -94.0, -116.0, -136.0]:
		_streetlight(Vector3(lx, 0, -8.6), Vector3(0, 0, 1))
		_streetlight(Vector3(lx - 9.0, 0, 8.6), Vector3(0, 0, -1))
	# First Methodist across from the town square, with its churchyard.
	_church(Vector3(-90.0, 0, 38.0), 90.0)
	for i in 18:
		var p := Vector3(_rng.randf_range(-80, -74), 0, _rng.randf_range(26, 52))
		_box(_pick(["8e8b86", "77756f", "a19d95"]), p + Vector3.UP * 0.45, Vector3(0.18, 0.9, 0.6), Vector3(_rng.randf_range(-6, 6), 90, _rng.randf_range(-5, 5)))
	_box("2b2b2e", Vector3(-73.0, 0.7, 39.0), Vector3(0.06, 1.4, 26.0))
	for i in 14:
		_box("2b2b2e", Vector3(-73.0, 0.85, 26.5 + i * 1.9), Vector3(0.08, 1.7, 0.08))
	for hz: float in [56.0, 72.0]:
		for hx: float in [-84.0, -100.0, -118.0]:
			_house(Vector3(hx, 0, hz + _rng.randf_range(-1, 1)), 90.0 if hx > -110 else 0.0, 10.0, 9.0, 2, 0.25)
	for i in 30:
		var p := Vector3(_rng.randf_range(-140, -69), 0, _rng.randf_range(16, 90))
		if absf(p.x + 104.0) < 5.0 or (p.x > -100 and p.x < -80 and p.z > 28 and p.z < 48):
			continue
		_tree(p, _rng.randf_range(7.0, 11.0))
	# South-west houses behind the corner.
	for hx: float in [-30.0, -46.0, -62.0]:
		_house(Vector3(hx, 0, 84.0), 180.0, 10.0, 9.0, 2 if hx != -46.0 else 1, 0.3)


func _church(pos: Vector3, yaw: float) -> void:
	var saved := _frame
	_frame = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), pos)
	_box("d8d0bf/siding", Vector3(0, 3.5, 0), Vector3(10.0, 7.0, 18.0))
	_roof("2f2c36/shingles", Vector3(0, 7.0, 0), 18.8, 11.0, 5.0, 90.0)
	_roof("d8d0bf/siding", Vector3(0, 6.99, 0), 17.9, 9.95, 4.9, 90.0)
	_box("e0d8c6/siding", Vector3(0, 6.0, 10.2), Vector3(4.0, 12.0, 4.0))
	_box("e0d8c6/siding", Vector3(0, 13.0, 10.2), Vector3(3.0, 2.4, 3.0))
	_cyl("2f2c36", Vector3(0, 14.2, 10.2), 2.2, 9.0, 4, 0.0, Vector3(0, 45, 0))
	_box("c9b07a/lit/0.6", Vector3(0, 13.0, 11.72), Vector3(1.2, 1.2, 0.05))
	_box("5b3b33", Vector3(0, 1.4, 12.22), Vector3(1.6, 2.8, 0.05))
	for z: float in [-6.0, -2.0, 2.0, 6.0]:
		for x: float in [-5.03, 5.03]:
			var key := "b66a3a/lit/0.7" if _rng.randf() < 0.5 else "3b3446"
			_box(key, Vector3(x, 3.8, z), Vector3(0.05, 3.0, 1.0))
	_frame = saved


func _build_east() -> void:
	# Main Street east: Motor Inn, diner, billboard.
	for s: float in [-1.0, 1.0]:
		var x := 72.0
		while x < 175.0:
			var w := _rng.randf_range(10.0, 15.0)
			var d := _rng.randf_range(11.0, 15.0)
			var skip := (s > 0 and x < 112.0) or absf(x + w * 0.5 - 104.0) < w * 0.5 + 4.5
			if not skip:
				_storefront(Vector3(x + w * 0.5, 0, s * (8.0 + d * 0.5)), 0.0 if s < 0 else 180.0, w, d, _rng.randi_range(1, 2))
			x += w + _rng.randf_range(1.0, 4.0)
	for lx: float in [76.0, 94.0, 116.0, 136.0]:
		_streetlight(Vector3(lx, 0, 8.6), Vector3(0, 0, -1))
		_streetlight(Vector3(lx + 9.0, 0, -8.6), Vector3(0, 0, 1))
	# Pinecrest Motor Inn (south side of Main, facing the street).
	var inn := Vector3(84.0, 0, 30.0)
	_box("c9b79a/stucco", inn + Vector3(0, 3.0, 0), Vector3(30.0, 6.0, 9.0))
	_box("cfc4ad", inn + Vector3(0, 6.15, 0), Vector3(30.4, 0.3, 9.4))
	_box("8f2f35", inn + Vector3(0, 3.1, -5.0), Vector3(30.0, 0.15, 1.8))
	for i in 9:
		for f in 2:
			var key := WINDOW_LIT if _rng.randf() < 0.3 else NIGHT_GLASS
			_box(key, inn + Vector3(-13.0 + i * 3.25, 1.6 + f * 3.0, -4.53), Vector3(1.2, 1.1, 0.05))
			_box("6a3a3a", inn + Vector3(-12.0 + i * 3.25, 1.1 + f * 3.0, -4.53), Vector3(0.9, 2.1, 0.05))
	_box("@asphalt", Vector3(84.0, 0.02, 17.5), Vector3(30.0, 0.04, 12.0))
	var pole := Vector3(70.5, 0, 14.0)
	_box("5d6166", pole + Vector3.UP * 4.5, Vector3(0.3, 9.0, 0.3))
	_box("1d2a3a", pole + Vector3(0, 8.6, 0), Vector3(0.4, 2.6, 5.4))
	_box("ff5aa8/lit/1.6", pole + Vector3(-0.22, 8.9, 0), Vector3(0.04, 0.6, 4.6))
	_box("6fe0ff/lit/1.4", pole + Vector3(-0.22, 7.9, 0), Vector3(0.04, 0.35, 3.0))
	_label("MOTOR INN", pole + Vector3(-0.26, 8.9, 0), Vector3(-1, 0, 0), 0.03, "ffd9f2/lit/1.4", 48)
	_label("NO VACANCY", pole + Vector3(-0.26, 7.9, 0), Vector3(-1, 0, 0), 0.016, "bffaff/lit/1.2", 48)
	# Billboard on the north-east lot.
	var bb := Vector3(80.0, 0, -36.0)
	for z: float in [-3.0, 3.0]:
		_box("4a4e53", bb + Vector3(0, 3.5, z), Vector3(0.3, 7.0, 0.3))
	_box("e8e0c8", bb + Vector3(-0.2, 8.2, 0), Vector3(0.2, 3.4, 9.0))
	_box("2f5f8f", bb + Vector3(-0.32, 8.9, 0), Vector3(0.05, 1.6, 8.6))
	_label("CHANNEL 7 STORMWATCH\nFORECASTS YOU CAN TRUST", bb + Vector3(-0.36, 8.3, 0), Vector3(-1, 0, 0), 0.018, "faf2d9", 48)
	# Houses north-east and the trees between.
	for hz: float in [-26.0, -46.0]:
		for hx: float in [80.0, 96.0, 118.0, 134.0]:
			if hz == -46.0 and hx == 80.0:
				continue
			_house(Vector3(hx, 0, hz), -90.0, 10.0, 9.0, 2 if _rng.randf() < 0.6 else 1, 0.3)
	for i in 30:
		var p := Vector3(_rng.randf_range(69, 150), 0, _rng.randf_range(-66, -16))
		if absf(p.x - 104.0) < 5.0:
			continue
		_tree(p, _rng.randf_range(7.0, 10.0))
	for i in 14:
		var p := Vector3(_rng.randf_range(69, 150), 0, _rng.randf_range(40, 66))
		_tree(p, _rng.randf_range(7.0, 10.0))


func _build_south() -> void:
	# Houses backing onto the ditch on the west half, depot and rail on the east.
	for hx: float in [-26.0, -10.0, 6.0]:
		_house(Vector3(hx + _rng.randf_range(-1, 1), 0, 84.0), 180.0, _rng.randf_range(9.0, 11.0), 9.0, 2 if _rng.randf() < 0.6 else 1, 0.3)
	var x := -40.0
	while x < 12.0:
		_box("7a5c40/wood", Vector3(x, 0.9, 77.0), Vector3(0.14, 1.8, 6.0))
		x += 16.0
	_box("7a5c40/wood", Vector3(-17.0, 0.9, 74.0), Vector3(58.0, 1.8, 0.14))
	# County highway depot (east half).
	for wx: float in [30.0, 56.0]:
		var p := Vector3(wx, 0, 86.0)
		_box("8a8f8c/metal", p + Vector3.UP * 4.0, Vector3(22.0, 8.0, 14.0))
		_roof("5f6466", p + Vector3.UP * 8.0, 22.4, 14.4, 1.6)
		for i in 3:
			_box("c7b46a", p + Vector3(-7.0 + i * 7.0, 2.4, -7.03), Vector3(4.2, 4.6, 0.05))
		_box(LAMP, p + Vector3(0, 6.4, -7.06), Vector3(0.5, 0.2, 0.08))
	_box("8a8f8c", Vector3(43.0, 0.02, 76.5), Vector3(48.0, 0.04, 5.0))
	_box("2d2a28", Vector3(43.0, 0.9, 74.0), Vector3(48.0, 1.8, 0.06))
	for i in 25:
		_box("4a4e53", Vector3(19.0 + i * 2.0, 1.0, 74.0), Vector3(0.08, 2.0, 0.08))
	# Rail embankment with a stalled freight.
	_emit("5a4c40", "prism", Transform3D(Basis().scaled_local(Vector3(840.0, 1.6, 9.0)), Vector3(0, 0, 104.0)))
	for rz: float in [103.3, 104.7]:
		_box("6b6e72/metal", Vector3(0, 1.38, rz), Vector3(840.0, 0.1, 0.1))
	var cx := -120.0
	var cars := 0
	while cx < 150.0 and cars < 16:
		var col: String = _pick(["6f2f24", "7a3f2a", "3f4a5a", "5a4a3a", "8a6a2a"])
		_box(col, Vector3(cx, 3.1, 104.0), Vector3(13.0, 3.2, 3.0))
		_box(Color(col).darkened(0.3).to_html(false), Vector3(cx, 4.75, 104.0), Vector3(13.0, 0.12, 3.1))
		_box(Color(col).darkened(0.35).to_html(false), Vector3(cx, 2.9, 102.48), Vector3(2.4, 2.6, 0.05))
		_box("1d1c1e", Vector3(cx, 1.25, 104.0), Vector3(12.0, 0.5, 2.6))
		cx += 13.8
		cars += 1
	# Grain co-op elevator: the tallest thing on the southern skyline.
	var g := Vector3(52.0, 0, 128.0)
	for i in 4:
		_cyl("b8b1a3", g + Vector3(-6.0 + i * 4.1, 0, 0), 2.0, 26.0, 10)
		_cyl("9e978a", g + Vector3(-6.0 + i * 4.1, 26.0, 0), 2.0, 1.2, 10, 0.5)
	_box("a8a193", g + Vector3(10.5, 17.0, 0), Vector3(5.0, 34.0, 6.0))
	_box("8f887b", g + Vector3(10.5, 34.6, 0), Vector3(5.4, 1.2, 6.4))
	_box("e9e1c8", g + Vector3(-0.2, 20.0, -2.06), Vector3(12.0, 2.0, 0.08))
	_label("PINECREST FARMERS CO-OP", g + Vector3(-0.2, 20.0, -2.12), Vector3(0, 0, -1), 0.03, "731f1a", 48)
	_cyl("ff2b1c/lit/3.0", g + Vector3(10.5, 35.2, 0), 0.25, 0.5, 6)
	for i in 30:
		var p := Vector3(_rng.randf_range(-140, 150), 0, _rng.randf_range(110, 160))
		if absf(p.x - 52.0) < 14.0 and p.z < 140.0:
			continue
		_tree(p, _rng.randf_range(8.0, 12.0))
	for i in 12:
		var p := Vector3(_rng.randf_range(-140, -38), 0, _rng.randf_range(76, 98))
		_tree(p, _rng.randf_range(7.0, 10.0))


func _build_horizon() -> void:
	# A ring of low, fogged hills and ridgeline pines closes every view.
	var count := 22
	for i in count:
		var ang := TAU * i / count + _rng.randf_range(-0.08, 0.08)
		var dist := _rng.randf_range(250.0, 330.0)
		var c := Vector3(cos(ang) * dist, -1.0, sin(ang) * dist)
		var r := _rng.randf_range(70.0, 110.0)
		var h := _rng.randf_range(22.0, 46.0)
		_cyl(_pick(HILL), c, r, h, 7, 0.32, Vector3(0, _rng.randf_range(0, 60), 0))
		if not _web:
			for k in 9:
				var a2 := _rng.randf_range(0, TAU)
				var rr := r * 0.5 * 0.32 * _rng.randf_range(0.2, 1.0)
				_pine(c + Vector3(cos(a2) * rr, h - 0.5, sin(a2) * rr), _rng.randf_range(10.0, 16.0))
	# Distant treeline in front of the hills.
	var step := 9.0 if not _web else 14.0
	var a := 0.0
	while a < TAU:
		var dist := _rng.randf_range(175.0, 215.0)
		var p := Vector3(cos(a) * dist, 0, sin(a) * dist)
		if not (absf(p.z) < 10.0):
			_pine(p, _rng.randf_range(11.0, 18.0))
		a += step / dist
	# Radio mast on the north-west ridge with blinking aviation beacons.
	var mast := Vector3(-190.0, 0, -230.0)
	_cyl("2a2c33", mast - Vector3.UP, 34.0, 28.0, 7, 0.35)
	_beam("5a5d63", mast + Vector3(-1.2, 26, 0), mast + Vector3(0, 92, 0), 0.25)
	_beam("5a5d63", mast + Vector3(1.2, 26, 0), mast + Vector3(0, 92, 0), 0.25)
	_beam("5a5d63", mast + Vector3(0, 26, 1.2), mast + Vector3(0, 92, 0), 0.25)
	for y: float in [50.0, 71.0, 92.0]:
		_emit("ff2b1c/lit/3.0", "box", Transform3D(Basis().scaled_local(Vector3(0.9, 0.9, 0.9)), mast + Vector3(0, y, 0)))
