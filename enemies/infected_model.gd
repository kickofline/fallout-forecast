extends Node3D
## Rigid joints keep the silhouette and pose readable at camcorder resolution.
const CharacterMesh := preload("res://enemies/models/character_mesh.gd")
const Profile := CharacterMesh.Profile
const Grain := CharacterMesh.Grain

var limbs: Array[Node3D] = []
var _clock := 0.0
var _hurt := 0.0
var _hurt_side := 0.0
var _attack := 0.0
var _body: Node3D
var _enemy: EnemyBase
var _head := Node3D.new()
var _head_kick := 0.0
var _anticipation := 0.0
var _tell_left := 0.0
var _tell_duration := 0.0
var _walk := 0.0
var _speed := 0.0
var _mutation_root := Node3D.new()
var _spore_sacs: Array[MeshInstance3D] = []
var _molt_plates: Array[Node3D] = []
var _miniboss_halo: MeshInstance3D
var _miniboss_ground_ring: MeshInstance3D
var _miniboss_nodes: Array[MeshInstance3D] = []

## Outfits a Drip can spawn in: [shirt, pants, accent]. Picked per instance
## so a horde isn't a row of clones.
const OUTFITS := [
	[Color("#337c87"), Color("#273143"), Color("#c9d6df")],  # office: teal shirt, tie
	[Color("#c9a227"), Color("#3a3f4b"), Color("#f2e6c4")],  # yellow raincoat
	[Color("#a8434f"), Color("#2b2f3a"), Color("#f1f1f1")],  # jogger
	[Color("#5b6e3a"), Color("#3b3328"), Color("#d0c9a8")],  # parka
	[Color("#7d8a96"), Color("#22303c"), Color("#ff7aa8")],  # mall worker
]
const FLESH := [Color("#b5df68"), Color("#a6cf6a"), Color("#c3e07a"), Color("#9cc76a")]

var _elbows: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _jaw: Node3D
var _reach := 1.15  # resting shoulder angle: arms out in front
var _kind := "drip"
var _art_variant := ""
var _flaps: Array[Node3D] = []
var _stance := 0.04
static var _baked_rigs := {}


func _ready() -> void:
	_enemy = get_parent() as EnemyBase
	_kind = _enemy.data.display_name.to_lower()
	_body = Node3D.new()
	add_child(_body)
	_build_model()
	if _enemy.miniboss_wave > 0:
		_build_miniboss_trappings(_enemy.miniboss_wave)
	_bake_rig()
	if not _web_model and DisplayServer.get_name() != "headless":
		CharacterMesh.register_wet_shell.call_deferred(_body)
	scale *= randf_range(0.97, 1.03)
	if _enemy.miniboss_wave > 0:
		_build_miniboss_mantle()
	_body.add_child(_mutation_root)
	_apply_mutations()
	if GameManager.mutations:
		GameManager.mutations.mutations_changed.connect(_on_mutations_changed)
	_enemy.winding_up.connect(_begin_tell)
	_enemy.staggered.connect(func(): _hurt = 1.0)
	_enemy.impact_reaction.connect(func(direction: Vector3, critical: bool):
		_hurt = 1.0
		_hurt_side = clampf(direction.dot(_enemy.global_basis.x), -1.0, 1.0)
		if critical:
			_head_kick = 1.0)
	_enemy.molted.connect(_on_molted)
	_enemy.attacked.connect(func(_target, _amount):
		_attack = 1.0
		_tell_left = 0.0)
	var standing_scale := scale
	scale = standing_scale * Vector3(.78, .60, .78)
	create_tween().tween_property(self, "scale", standing_scale, .3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_enemy.damaged.connect(func(_amount, _health):
		_hurt = 1.0
		if _enemy._bullet_critical:
			_head_kick = 1.0)


func _bake_rig() -> void:
	var key := "%s:%s:%d" % [_kind, _art_variant, _enemy.miniboss_wave]
	var cached: Array = _baked_rigs.get(key, [])
	var joints := [_body, _head, _jaw] + limbs + _elbows + _knees + _flaps
	if cached.is_empty():
		for joint in joints:
			cached.append(CharacterMesh.bake(joint, not _web_model) if joint else null)
		_baked_rigs[key] = cached
	else:
		for i in joints.size():
			if joints[i]:
				CharacterMesh.bake(joints[i], not _web_model, cached[i])


func _begin_tell() -> void:
	_tell_duration = maxf(_enemy._attack_flash_left, .01)
	_tell_left = _tell_duration


func _build_model() -> void:
	var outfit_index := randi_range(0, OUTFITS.size() - 1)
	var flesh_index := randi_range(0, FLESH.size() - 1)
	var outfit: Array = OUTFITS[outfit_index]
	var skin: Color = FLESH[flesh_index]
	var shirt: Color = outfit[0]
	var pants: Color = outfit[1]
	var accent: Color = outfit[2]
	var gutter := _kind == "gutter"
	var mister := _kind == "mister"
	if gutter:
		skin = Color("#a6b35f")
		shirt = Color("#a64631")
		pants = Color("#2e3030")
		accent = Color("#cadd60")
		_reach = .48
	elif mister:
		skin = Color("#d4acca")
		shirt = Color("#625178")
		pants = Color("#342e45")
		accent = Color("#d6ed77")
		_reach = .59
	else:
		_art_variant = "%d:%d" % [outfit_index, flesh_index]
		_reach = .87
	var cloth := Profile.CLOTH
	var flash := Color("#ffdc69") if not mister else Color("#e1fb86")
	var dark := Color("#292634")
	_hull(_body, Profile.CHAMFER, Vector3(0, .80, .03), Vector3(.43, .24, .31), pants)
	_hull(_body, cloth, Vector3(0, 1.13, -.03), Vector3(.56, .64, .38), shirt)
	_hull(_body, Profile.BONE, Vector3(0, 1.47, -.07), Vector3(.21, .26, .22), skin.darkened(.28), Grain.SKIN)
	_body.add_child(_head)
	_head.position = Vector3(0, 1.58, -.12)
	if gutter:
		_head.position = Vector3(0, 1.34, -.31)
		_hull(_body, Profile.PLATE, Vector3(0, 1.34, .08), Vector3(.69, .36, .49), shirt.darkened(.14))
		_hull(_body, Profile.BONE, Vector3(0, 1.51, .19), Vector3(.19, .31, .25), skin.darkened(.15), Grain.SKIN).rotation.x = .55
		_piece(_body, Vector3(.11, 1.13, -.224), Vector3(.10, .24, .025), accent.darkened(.36)).rotation.z = -.52
	elif mister:
		_mister_growths(shirt, skin, accent)
	else:
		_drip_clothes(shirt, skin, accent, outfit_index)
	_classic_face(skin, flash, dark, gutter, mister)
	_classic_limbs(shirt, pants, skin, accent, gutter, mister)


func _drip_clothes(shirt: Color, skin: Color, accent: Color, outfit: int) -> void:
	var collar := _hull(_body, Profile.CHAMFER, Vector3(-.036, 1.36, .07), Vector3(.56, .19, .38), shirt.lightened(.17))
	collar.rotation.z = -.17
	var tear := _hull(_body, Profile.PLATE, Vector3(.115, 1.16, -.211), Vector3(.25, .40, .045), Color("#613936"), Grain.SKIN)
	tear.rotation.z = -.19
	if not _web_model:
		for i in 3:
			_piece(_body, Vector3(.097, 1.09 + i * .081, -.239), Vector3(.16 + i * .02, .023, .018), skin.lightened(.42)).rotation.z = .23
	_flaps.append(_joint(_body, Vector3(-.096, 1.37, -.233)))
	var tab_size := Vector3(.065, .33, .027) if outfit == 0 else Vector3(.103, .22, .03)
	_hull(_flaps.back(), Profile.BONE, Vector3(0, -tab_size.y * .50, 0), tab_size, accent.darkened(.14))
	_piece(_body, Vector3(-.196, 1.155, -.189), Vector3(.092, .071, .032), shirt.darkened(.27))
	_piece(_body, Vector3(-.15, .96, -.176), Vector3(.044, .122, .025), Color("#aacd63"), true).rotation.z = .16


func _mister_growths(shirt: Color, skin: Color, accent: Color) -> void:
	_body.position.z = -.08
	_hull(_body, Profile.SAC, Vector3(0, 1.04, -.124), Vector3(.78, .69, .65), skin.darkened(.39), Grain.SLICK)
	_hull(_body, Profile.CLOTH, Vector3(.18, .95, -.28), Vector3(.42, .43, .35), shirt)
	_flaps.append(_joint(_body, Vector3(0, 1.44, .19)))
	var mantle: Node3D = _flaps.back()
	for side in [-1.0, 1.0]:
		var sac := _hull(mantle, Profile.SAC, Vector3(side * .32, .04 + side * .07, .06), Vector3(.51, .72, .56), Color("#7f9258"), Grain.SLICK)
		sac.rotation.z = -side * .39
		_hull(mantle, Profile.CHAMFER, Vector3(side * .40, .22 + side * .07, -.075), Vector3(.24, .25, .26), accent.darkened(.16), Grain.SLICK)
		_piece(mantle, Vector3(side * .433, .254 + side * .07, -.192), Vector3(.093, .09, .032), accent, true)
	_hull(mantle, Profile.SAC, Vector3(.08, .35, .235), Vector3(.41, .57, .42), Color("#8b8463"), Grain.SLICK)
	_head.position = Vector3(0, 1.61, -.34)
	scale = Vector3(1.12, 1.06, 1.10)


func _classic_face(skin: Color, flash: Color, dark: Color, gutter: bool, mister: bool) -> void:
	var face_size := Vector3(.37, .37, .38) if not gutter else Vector3(.43, .32, .46)
	_hull(_head, Profile.HOOD, Vector3(0, .09, -.005), face_size, skin, Grain.SKIN)
	var hair := Color("#322c30") if not mister else Color("#543c65")
	_hull(_head, Profile.PLATE, Vector3(-.024, .222, .047), Vector3(.40, .168, .37), hair)
	_piece(_head, Vector3(.015, .077, -.182 if not gutter else -.222), Vector3(.295, .102, .048), dark).rotation.z = .08
	for side in [-1.0, 1.0]:
		var x: float = side * .092
		var z := -.213 if not gutter else -.253
		_piece(_head, Vector3(x, .079 + side * .011, z), Vector3(.052 if not gutter else .072, .036, .027), flash, true).rotation.z = side * .20
	_piece(_head, Vector3(0, -.021, -.164 if not gutter else -.225), Vector3(.235, .108, .08), Color("#412831"))
	_jaw = _joint(_head, Vector3(0, -.035, .024))
	_hull(_jaw, Profile.CHAMFER, Vector3(0, -.069, -.106), Vector3(.28 if not gutter else .36, .12, .29), skin.darkened(.26), Grain.SKIN)
	var tooth := Color("#d9cda5")
	_piece(_head, Vector3(0, -.041, -.202 if not gutter else -.273), Vector3(.19 if not gutter else .26, .035, .025), tooth)
	_piece(_jaw, Vector3(-.027, -.049, -.238), Vector3(.16, .036, .028), tooth)
	if gutter:
		for side in [-1.0, 1.0]:
			_piece(_jaw, Vector3(side * .13, -.008, -.215), Vector3(.046, .079, .054), tooth).rotation.z = side * .13
	elif mister:
		_hull(_head, Profile.BONE, Vector3(.115, -.092, -.147), Vector3(.13, .25, .10), Color("#464052"), Grain.METAL).rotation.z = -.48
	else:
		_piece(_jaw, Vector3(.080, -.107, -.268), Vector3(.043, .190, .037), Color("#bded6c"), true).rotation.z = .12


func _classic_limbs(shirt: Color, pants: Color, skin: Color, accent: Color, gutter: bool, mister: bool) -> void:
	for side: float in [-1.0, 1.0]:
		var width := .35 if not mister else .44
		var arm := _joint(_body, Vector3(side * width, (1.34 if not mister else 1.40) + side * .035, .026))
		var upper := .39 if not gutter else .51
		var fore := .33 if not gutter else .45
		var girth := .19 if not mister else .23
		_hull(arm, Profile.BONE, Vector3(0, -upper * .49, 0), Vector3(girth, upper * 1.12, girth), shirt.lightened(.07))
		var elbow := _joint(arm, Vector3(0, -upper, 0))
		var sleeve := not gutter and side < 0
		_hull(elbow, Profile.BONE, Vector3(.022 * side, -fore * .42, -.026), Vector3(girth * .79, fore * 1.10, girth * .84), shirt if sleeve else skin.darkened(.22), Grain.FABRIC if sleeve else Grain.SKIN)
		_hull(elbow, Profile.CHAMFER, Vector3(0, -fore, -.026), Vector3(.164 if not gutter else .21, .15, .14), skin, Grain.SKIN)
		_piece(elbow, Vector3(side * .036, -fore - .106, -.025), Vector3(.074, .15 if gutter else .095, .063), skin.darkened(.17)).rotation.z = side * -.18
		if gutter or not _web_model:
			_piece(elbow, Vector3(-side * .063, -fore - .083, -.018), Vector3(.044, .16 if gutter else .082, .052), accent.darkened(.29) if gutter else skin.darkened(.13)).rotation.z = side * -.27
		limbs.append(arm)
		_elbows.append(elbow)
		var leg := _joint(_body, Vector3(side * (.159 if not mister else .223), .738, .027))
		_hull(leg, Profile.BONE, Vector3(0, -.172, 0), Vector3(.202 if not mister else .254, .39, .231), pants)
		var knee := _joint(leg, Vector3(0, -.347, .019))
		_hull(knee, Profile.BONE, Vector3(0, -.15, 0), Vector3(.183, .33, .204), pants.lightened(.08))
		_hull(knee, Profile.CHAMFER, Vector3(0, -.329, -.063), Vector3(.21, .11, .32), Color("#262634"), Grain.METAL)
		if side < 0 and not _web_model:
			_piece(knee, Vector3(.016, -.051, -.098), Vector3(.114, .072, .028), skin.darkened(.30)).rotation.z = -.37
		limbs.append(leg)
		_knees.append(knee)


func _joint(parent: Node3D, offset: Vector3) -> Node3D:
	var joint := Node3D.new()
	joint.position = offset
	parent.add_child(joint)
	return joint


func _hull(parent: Node3D, profile: CharacterMesh.Profile, at: Vector3, size: Vector3, color: Color, grain := Grain.FABRIC) -> MeshInstance3D:
	var result := _shape(parent, CharacterMesh.hull(profile), at, size, color)
	result.set_meta(&"grain", grain)
	return result



func _exit_tree() -> void:
	if GameManager.mutations and GameManager.mutations.mutations_changed.is_connected(_on_mutations_changed):
		GameManager.mutations.mutations_changed.disconnect(_on_mutations_changed)


func _on_mutations_changed(_active: Array) -> void:
	_apply_mutations()


func _on_molted() -> void:
	for plate in _molt_plates:
		if is_instance_valid(plate):
			plate.visible = false
	_molt_plates.clear()


func _apply_mutations() -> void:
	for child in _mutation_root.get_children():
		_mutation_root.remove_child(child)
		child.queue_free()
	_spore_sacs.clear()
	_molt_plates.clear()
	if GameManager.has_mutation("armor"):
		# Front metallic chest plate, visor brow and shoulder pauldrons matching the Armor shield card.
		var plate := Color("#7b90a3")
		var trim := Color("#c6d6e2")
		_piece(_mutation_root, Vector3(0, 1.06, -0.21), Vector3(0.68, 0.58, 0.12), plate, false, 0.65)
		_piece(_mutation_root, Vector3(0, 1.06, -0.28), Vector3(0.14, 0.48, 0.05), trim, true, 0.7)
		for side in [-1.0, 1.0]:
			_piece(_mutation_root, Vector3(side * 0.44, 1.36, -0.05), Vector3(0.28, 0.24, 0.34), plate, false, 0.65)
		_piece(_mutation_root, Vector3(0, 1.72, -0.26), Vector3(0.46, 0.12, 0.12), plate, false, 0.65)
	if GameManager.has_mutation("spores"):
		# Swollen glowing spore sacs clustered on shoulders and upper back.
		for spec in [
			[Vector3(-0.28, 1.44, 0.2), 0.19],
			[Vector3(0.26, 1.38, 0.22), 0.22],
			[Vector3(0.0, 1.24, 0.28), 0.25],
			[Vector3(0.0, 1.56, 0.16), 0.15],
		]:
			var sac := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = spec[1]
			sphere.height = spec[1] * 1.85
			sphere.radial_segments = 8
			sphere.rings = 5
			sac.mesh = sphere
			sac.position = spec[0]
			if _sac_material == null:
				_sac_material = StandardMaterial3D.new()
				_sac_material.albedo_color = Color("#b8f259")
				_sac_material.emission_enabled = true
				_sac_material.emission = Color("#9ee838")
				_sac_material.emission_energy_multiplier = 1.4
			sac.material_override = _sac_material
			_mutation_root.add_child(sac)
			_spore_sacs.append(sac)
	if GameManager.has_mutation("splitters") and not _enemy.is_small:
		# Glowing vertical split seam and twin side-buds matching the forked Splitters card.
		_piece(_mutation_root, Vector3(0, 1.05, 0.0), Vector3(0.1, 0.78, 0.42), Color("#ff5689"), true)
		_piece(_mutation_root, Vector3(0, 1.63, -0.04), Vector3(0.08, 0.5, 0.46), Color("#ff5689"), true)
		for side in [-1.0, 1.0]:
			_piece(_mutation_root, Vector3(side * 0.38, 1.52, 0.05), Vector3(0.22, 0.24, 0.22), Color("#ff8f5c"), true)
	if GameManager.has_mutation("conductors"):
		# Twin glowing cyan lightning prongs rising off the shoulders.
		for side in [-1.0, 1.0]:
			_piece(_mutation_root, Vector3(side * 0.36, 1.72, 0.08), Vector3(0.06, 0.52, 0.06), Color("#5ce8ff"), true, 0.6)
			_piece(_mutation_root, Vector3(side * 0.36, 1.98, 0.08), Vector3(0.12, 0.08, 0.12), Color("#c6f8ff"), true)
	if GameManager.has_mutation("molting") and not _enemy._molted:
		# Amber chitin carapace plates that pop off on the first hit.
		var shell := Node3D.new()
		_mutation_root.add_child(shell)
		_piece(shell, Vector3(0, 1.24, 0.22), Vector3(0.64, 0.54, 0.14), Color("#e8a238"), false, 0.3)
		for side in [-1.0, 1.0]:
			_piece(shell, Vector3(side * 0.42, 1.42, 0.06), Vector3(0.24, 0.24, 0.28), Color("#d48628"), false, 0.3)
		_molt_plates.append(shell)
	if GameManager.has_mutation("pressure_front"):
		# Dense indigo pressure bands strapped around the torso.
		for y in [0.95, 1.15, 1.35]:
			_piece(_mutation_root, Vector3(0, y, 0.0), Vector3(0.66, 0.07, 0.4), Color("#6a73d9"), false, 0.7)
	if _enemy.is_elite:
		# Twin amber bars above the silhouette identify elites through the rain.
		for side in [-1.0, 1.0]:
			_piece(_mutation_root, Vector3(side * 0.19, elite_crest_height(), -0.02), Vector3(0.23, 0.085, 0.18), Color("#ffc76f"), true)
	_mesh_merge_mutation_trim()


func elite_crest_height() -> float:
	return 2.02


func _mesh_merge_mutation_trim() -> void:
	if _web_model:
		MeshMerge.merge_children(_mutation_root, false)


## One material per color/glow/metal combo, shared by every infected, so the
## RetroScreen material cache stays bounded over a long run.
static var _materials := {}
static var _sac_material: StandardMaterial3D


static func _shared_material(color: Color, glow: bool, metallic: float) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [color.to_html(), glow, metallic]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.35 if metallic > 0.0 else 0.9
		material.metallic = metallic
		material.emission_enabled = glow
		material.emission = color
		material.emission_energy_multiplier = .7
		_materials[key] = material
	return _materials[key]


static var _unit_box: BoxMesh
static var _web_model := WebMaterials.enabled()
static var _miniboss_halo_mesh: TorusMesh
static var _miniboss_ground_mesh: TorusMesh
static var _miniboss_node_mesh: SphereMesh
static var _miniboss_halo_material: StandardMaterial3D
static var _miniboss_ground_material: StandardMaterial3D
static var _miniboss_node_material: StandardMaterial3D


func _build_miniboss_mantle() -> void:
	if _miniboss_halo_mesh == null:
		_miniboss_halo_mesh = TorusMesh.new()
		_miniboss_halo_mesh.inner_radius = 0.48
		_miniboss_halo_mesh.outer_radius = 0.62
		_miniboss_halo_mesh.rings = 24
		_miniboss_halo_mesh.ring_segments = 8
	if _miniboss_halo_material == null:
		_miniboss_halo_material = StandardMaterial3D.new()
		_miniboss_halo_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_miniboss_halo_material.albedo_color = Color(1.0, 0.36, 0.14)
		_miniboss_halo_material.emission_enabled = true
		_miniboss_halo_material.emission = Color(1.0, 0.24, 0.12)
		_miniboss_halo_material.emission_energy_multiplier = 2.6
	if _miniboss_node_mesh == null:
		_miniboss_node_mesh = SphereMesh.new()
		_miniboss_node_mesh.radius = 1.0
		_miniboss_node_mesh.height = 1.9
		_miniboss_node_mesh.radial_segments = 10
		_miniboss_node_mesh.rings = 6
	if _miniboss_node_material == null:
		_miniboss_node_material = StandardMaterial3D.new()
		_miniboss_node_material.albedo_color = Color(1.0, 0.48, 0.18)
		_miniboss_node_material.emission_enabled = true
		_miniboss_node_material.emission = Color(1.0, 0.28, 0.12)
		_miniboss_node_material.emission_energy_multiplier = 2.4
	if _miniboss_ground_mesh == null:
		_miniboss_ground_mesh = TorusMesh.new()
		_miniboss_ground_mesh.inner_radius = 0.92
		_miniboss_ground_mesh.outer_radius = 1.16
		_miniboss_ground_mesh.rings = 28
		_miniboss_ground_mesh.ring_segments = 6
	if _miniboss_ground_material == null:
		_miniboss_ground_material = StandardMaterial3D.new()
		_miniboss_ground_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_miniboss_ground_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_miniboss_ground_material.albedo_color = Color(1.0, 0.22, 0.12, 0.62)

	var crown := Node3D.new()
	crown.name = "MinibossMantle"
	_body.add_child(crown)

	_miniboss_halo = MeshInstance3D.new()
	_miniboss_halo.name = "MinibossHalo"
	_miniboss_halo.mesh = _miniboss_halo_mesh
	_miniboss_halo.material_override = _miniboss_halo_material
	_miniboss_halo.position = Vector3(0.0, 2.15, 0.0)
	_miniboss_halo.rotation = Vector3(0.28, 0.0, 0.14)
	if _web_model:
		_miniboss_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	crown.add_child(_miniboss_halo)

	_miniboss_nodes.clear()
	for spec in [
		[Vector3(-0.34, 1.58, 0.28), 0.16],
		[Vector3(0.34, 1.58, 0.28), 0.16],
		[Vector3(0.0, 1.72, 0.32), 0.2],
		[Vector3(0.0, 1.32, 0.34), 0.18],
	]:
		var node_mesh := MeshInstance3D.new()
		node_mesh.mesh = _miniboss_node_mesh
		node_mesh.material_override = _miniboss_node_material
		node_mesh.position = spec[0]
		node_mesh.scale = Vector3.ONE * float(spec[1])
		node_mesh.set_meta("base_scale", float(spec[1]))
		if _web_model:
			node_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		crown.add_child(node_mesh)
		_miniboss_nodes.append(node_mesh)

	_miniboss_ground_ring = MeshInstance3D.new()
	_miniboss_ground_ring.name = "MinibossGroundAura"
	_miniboss_ground_ring.mesh = _miniboss_ground_mesh
	_miniboss_ground_ring.material_override = _miniboss_ground_material
	_miniboss_ground_ring.position = Vector3(0.0, 0.06, 0.0)
	if _web_model:
		_miniboss_ground_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_miniboss_ground_ring)


func _build_miniboss_trappings(wave: int) -> void:
	match wave:
		1:
			# THE DREDGE: hazard bulldozer pauldrons + glowing toxic furnace core.
			var armor := Color("#c89328")
			var core := Color("#a8ff3e")
			_piece(_body, Vector3(0, 1.18, -0.22), Vector3(0.76, 0.56, 0.16), armor, false, 0.7)
			_piece(_body, Vector3(0, 1.18, -0.32), Vector3(0.24, 0.24, 0.08), core, true)
			for side in [-1.0, 1.0]:
				_piece(_body, Vector3(side * 0.54, 1.46, -0.02), Vector3(0.38, 0.32, 0.44), armor, false, 0.75)
			_piece(_head, Vector3(0, 0.28, -0.06), Vector3(0.48, 0.16, 0.46), armor, false, 0.7)
		2:
			# SEWER MATRIARCH: crimson dorsal spines + glowing brood sacs.
			var spine := Color("#ff3e7a")
			var sac := Color("#d4ff4a")
			for i in 3:
				_piece(_body, Vector3(0, 1.05 + i * 0.22, 0.26 + i * 0.03), Vector3(0.14, 0.22, 0.28), spine, true)
			for side in [-1.0, 1.0]:
				_piece(_body, Vector3(side * 0.34, 1.18, 0.24), Vector3(0.28, 0.34, 0.28), sac, true)
			_piece(_head, Vector3(0, 0.24, -0.1), Vector3(0.46, 0.12, 0.12), spine, true)
		3:
			# CLOUDBURST: oversized twin toxic canisters + neon respirator visor.
			var glow := Color("#88ff3c")
			var metal := Color("#463864")
			for side in [-1.0, 1.0]:
				_piece(_body, Vector3(side * 0.46, 1.38, 0.32), Vector3(0.36, 0.68, 0.36), metal, false, 0.6)
				_piece(_body, Vector3(side * 0.46, 1.76, 0.32), Vector3(0.26, 0.22, 0.26), glow, true)
			_piece(_head, Vector3(0, 0.06, -0.26), Vector3(0.42, 0.18, 0.1), glow, true)
		_:
			# VOLT GOLIATH: twin Tesla spires + crackling cyan chest reactor.
			var volt := Color("#66f2ff")
			var plate := Color("#23334c")
			_piece(_body, Vector3(0, 1.2, -0.22), Vector3(0.78, 0.6, 0.16), plate, false, 0.75)
			_piece(_body, Vector3(0, 1.2, -0.32), Vector3(0.26, 0.34, 0.08), volt, true)
			for side in [-1.0, 1.0]:
				_piece(_body, Vector3(side * 0.48, 1.76, 0.04), Vector3(0.12, 0.72, 0.12), plate, false, 0.8)
				_piece(_body, Vector3(side * 0.48, 2.16, 0.04), Vector3(0.24, 0.24, 0.24), volt, true)
			_piece(_head, Vector3(0, 0.26, 0), Vector3(0.5, 0.12, 0.46), volt, true)


func _piece(parent: Node3D, at: Vector3, size: Vector3, color: Color, glow := false, metallic := 0.0) -> MeshInstance3D:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	return _shape(parent, _unit_box, at, size, color, glow, metallic)


func _shape(parent: Node3D, shape: Mesh, at: Vector3, size: Vector3, color: Color, glow := false, metallic := 0.0) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = shape
	mesh.position = at
	mesh.scale = size
	if _web_model:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.material_override = _shared_material(color, glow, metallic)
	parent.add_child(mesh)
	return mesh

var _gait := {}


## Distinct gaits per archetype, with a random start so a crowd doesn't march
## in lockstep.
func _setup_gait() -> void:
	_clock = randf() * TAU
	var kind := str(_enemy.data.display_name).to_lower() if _enemy and _enemy.data else "drip"
	match kind:
		"gutter":
			_gait = {"freq": 2.9, "freq_per_speed": 2.2, "arm": 0.82, "leg": 0.68, "bounce": 0.045, "sway": 0.045, "lean": -0.24}
		"mister":
			_gait = {"freq": 1.9, "freq_per_speed": 1.6, "arm": 0.27, "leg": 0.36, "bounce": 0.07, "sway": 0.10, "lean": -0.09}
		_:
			_gait = {"freq": 2.0, "freq_per_speed": 1.9, "arm": 0.54, "leg": 0.49, "bounce": 0.045, "sway": 0.07, "lean": -0.16}


func _process(delta: float) -> void:
	if _gait.is_empty():
		_setup_gait()
	var speed := Vector2(_enemy.velocity.x, _enemy.velocity.z).length()
	_speed = lerpf(_speed, speed, 1.0 - exp(-12.0 * delta))
	_clock += delta * _gait.freq
	_walk += delta * (2.0 + _speed * _gait.freq_per_speed)
	_hurt = move_toward(_hurt, 0.0, delta * 5.0)
	_head_kick = move_toward(_head_kick, 0.0, delta * 4.0)
	_tell_left = move_toward(_tell_left, 0.0, delta)
	var windup := smoothstep(0.0, .75, 1.0 - _tell_left / _tell_duration) if _tell_left > 0.0 else 0.0
	_anticipation = move_toward(_anticipation, windup, delta * 7.0)
	var strike := _attack * _attack
	var gutter := _kind == "gutter"
	var pounce := smoothstep(4.3, 7.6, _speed) if gutter else 0.0
	_head.rotation = Vector3(_head_kick * .7 + .07 * sin(_clock - .6) + _anticipation * .22 - strike * .24,
		sin(_clock * .42) * .13 + _hurt_side * _hurt * .14, sin(_clock * .59 - .6) * .09)
	if _jaw:
		_jaw.rotation.x = -.10 - .08 * absf(sin(_clock * 3.1)) - _anticipation * .43 - strike * .31
	_attack = move_toward(_attack, 0.0, delta * 3.0)
	var stride := clampf(_speed / 3.5, 0.0, 1.17)
	for i in _elbows.size():
		var side := float(i * 2 - 1)
		var phase := _walk + PI * i
		var step := sin(phase)
		var arm := limbs[i * 2]
		var recoil := _anticipation * (0.8 if gutter else 1.17)
		arm.rotation.x = _reach + side * .14 - step * _gait.arm * stride * .52 + recoil + pounce * .72 - strike * .84 - _hurt * .63
		arm.rotation.z = side * (_stance + .12 * _anticipation) + .048 * sin(_clock + side)
		_elbows[i].rotation.x = .21 + .14 * sin(phase - .8) * stride + _anticipation * .40 + strike * .51
		limbs[i * 2 + 1].rotation.x = step * _gait.leg * stride + _anticipation * .29 + pounce * .35
		_knees[i].rotation.x = -maxf(0.0, -sin(phase - .22)) * .76 * stride - .08 - _anticipation * .54
	var sway := sin(_walk) * stride
	_body.position.y = absf(sin(_walk)) * _gait.bounce * stride + sin(_clock) * .022 - _anticipation * (.13 if gutter else .065)
	_body.rotation = Vector3(_gait.lean + _hurt * .33 + _anticipation * (.18 if gutter else .27) - strike * .28 - pounce * .23,
		sway * .055 + strike * .16, sway * _gait.sway + sin(_clock * .53) * .026 + _hurt * .22 * _hurt_side)
	for flap in _flaps:
		flap.rotation = Vector3(sin(_clock * 1.3 - .9) * .10 + sin(_walk - 1.0) * stride * .13 - strike * .38,
			0, sin(_walk * .50 - .7) * stride * .10 + _hurt * _hurt_side * .19)
	for i in _spore_sacs.size():
		var pulse := 1.0 + 0.14 * sin(_clock * 1.4 + i * 1.3)
		_spore_sacs[i].scale = Vector3.ONE * pulse
	if is_instance_valid(_miniboss_halo):
		_miniboss_halo.rotation.y += delta * 2.4
		_miniboss_halo.rotation.z = 0.14 + sin(_clock * 1.1) * 0.15
		_miniboss_halo.scale = Vector3.ONE * (1.0 + 0.1 * sin(_clock * 1.8))
	for i in _miniboss_nodes.size():
		var node_mesh := _miniboss_nodes[i]
		if is_instance_valid(node_mesh):
			var base_s := float(node_mesh.get_meta("base_scale", 0.16))
			node_mesh.scale = Vector3.ONE * (base_s * (1.0 + 0.18 * sin(_clock * 2.0 + i * 1.4)))
	if is_instance_valid(_miniboss_ground_ring):
		_miniboss_ground_ring.rotation.y -= delta * 0.9
		var aura_p := 1.0 + 0.08 * sin(_clock * 1.5)
		_miniboss_ground_ring.scale = Vector3(aura_p, 1.0, aura_p)
