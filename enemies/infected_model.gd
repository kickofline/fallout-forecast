extends Node3D
## Rigid joints keep silhouette and pose readable at camcorder resolution.
const CharacterMesh := preload("res://enemies/models/character_mesh.gd")
const Profile := CharacterMesh.Profile
const Grain := CharacterMesh.Grain

class RigCache:
	var meshes: Array[ArrayMesh] = []

const OUTFITS: Array[PackedColorArray] = [[Color("337c87"), Color("273143"), Color("c9d6df")], [Color("c9a227"), Color("3a3f4b"), Color("f2e6c4")], [Color("a8434f"), Color("2b2f3a"), Color("f1f1f1")], [Color("5b6e3a"), Color("3b3328"), Color("d0c9a8")], [Color("7d8a96"), Color("22303c"), Color("ff7aa8")]]
const FLESH: PackedColorArray = [Color("b5df68"), Color("a6cf6a"), Color("c3e07a"), Color("9cc76a")]
const GAITS: Dictionary[String, PackedFloat32Array] = {"gutter": [2.9, 2.2, 0.82, 0.68, 0.045, 0.045, -0.24], "mister": [1.9, 1.6, 0.27, 0.36, 0.07, 0.10, -0.09], "drip": [2.0, 1.9, 0.54, 0.49, 0.045, 0.07, -0.16]}
const SPORE_SPECS: Array[Vector4] = [Vector4(-0.28, 1.44, 0.2, 0.19), Vector4(0.26, 1.38, 0.22, 0.22), Vector4(0.0, 1.24, 0.28, 0.25), Vector4(0.0, 1.56, 0.16, 0.15)]
const MANTLE_SPECS: Array[Vector4] = [Vector4(-0.34, 1.58, 0.28, 0.16), Vector4(0.34, 1.58, 0.28, 0.16), Vector4(0.0, 1.72, 0.32, 0.2), Vector4(0.0, 1.32, 0.34, 0.18)]

var limbs: Array[Node3D] = []
var _elbows: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _flaps: Array[Node3D] = []
var _clock := 0.0
var _hurt := 0.0
var _hurt_side := 0.0
var _attack := 0.0
var _head_kick := 0.0
var _anticipation := 0.0
var _tell_left := 0.0
var _tell_duration := 0.0
var _walk := 0.0
var _speed := 0.0
var _body: Node3D
var _enemy: EnemyBase
var _head := Node3D.new()
var _jaw: Node3D
var _reach := 1.15
var _kind := "drip"
var _art_variant := ""
var _stance := 0.04
var _mutation_root := Node3D.new()
var _spore_sacs: Array[MeshInstance3D] = []
var _molt_plates: Array[Node3D] = []
var _miniboss_halo: MeshInstance3D
var _miniboss_ground_ring: MeshInstance3D
var _miniboss_nodes: Array[MeshInstance3D] = []
var _miniboss_scales := PackedFloat32Array()
var _gait: Dictionary[String, float] = {}
static var _baked_rigs: Dictionary[String, RigCache] = {}
static var _materials: Dictionary[String, StandardMaterial3D] = {}
static var _sac_material: StandardMaterial3D
static var _unit_box: BoxMesh
static var _web_model := WebMaterials.enabled()
static var _mb_meshes: Array[Mesh] = []
static var _mb_mats: Array[StandardMaterial3D] = []

func _ready() -> void:
	_enemy = get_parent() as EnemyBase
	_kind = _enemy.data.display_name.to_lower()
	_body = Node3D.new()
	add_child(_body)
	_build_model()
	if _enemy.miniboss_wave > 0: _build_miniboss_trappings(_enemy.miniboss_wave)
	_bake_rig()
	if int(not _web_model) * int(DisplayServer.get_name() != "headless") == 1: CharacterMesh.register_wet_shell.call_deferred(_body)
	scale *= randf_range(0.97, 1.03)
	if _enemy.miniboss_wave > 0: _build_miniboss_mantle()
	_body.add_child(_mutation_root)
	_apply_mutations()
	if GameManager.mutations: GameManager.mutations.mutations_changed.connect(_on_mutations_changed)
	_enemy.winding_up.connect(_begin_tell)
	_enemy.staggered.connect(_on_staggered)
	_enemy.impact_reaction.connect(_on_impact)
	_enemy.molted.connect(_on_molted)
	_enemy.attacked.connect(_on_attacked)
	_enemy.damaged.connect(_on_damaged)
	var standing := scale
	scale = standing * Vector3(.78, .60, .78)
	create_tween().tween_property(self, "scale", standing, .3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _begin_tell() -> void:
	_tell_duration = maxf(_enemy._attack_flash_left, .01)
	_tell_left = _tell_duration
func _on_staggered() -> void: _hurt = 1.0
func _on_attacked(_target: Variant, _amount: Variant) -> void:
	_attack = 1.0
	_tell_left = 0.0
func _on_damaged(_amount: Variant, _health: Variant) -> void:
	_hurt = 1.0
	_head_kick = maxf(_head_kick, float(_enemy._bullet_critical))
func _on_impact(direction: Vector3, critical: bool) -> void:
	_hurt = 1.0
	_hurt_side = clampf(direction.dot(_enemy.global_basis.x), -1.0, 1.0)
	_head_kick = maxf(_head_kick, float(critical))
func _exit_tree() -> void:
	if GameManager.mutations and GameManager.mutations.mutations_changed.is_connected(_on_mutations_changed):
		GameManager.mutations.mutations_changed.disconnect(_on_mutations_changed)
func _on_mutations_changed(_active: Variant) -> void: _apply_mutations()
func _on_molted() -> void:
	for plate: Node3D in _molt_plates:
		if is_instance_valid(plate): plate.visible = false
	_molt_plates.clear()

func _bake_rig() -> void:
	var key := "%s:%s:%d" % [_kind, _art_variant, _enemy.miniboss_wave]
	var joints: Array[Node3D] = [_body, _head, _jaw]
	joints.append_array(limbs)
	joints.append_array(_elbows)
	joints.append_array(_knees)
	joints.append_array(_flaps)
	if not _baked_rigs.has(key):
		var cache := RigCache.new()
		for j: Node3D in joints: cache.meshes.append(CharacterMesh.bake(j, not _web_model) if j else null)
		_baked_rigs[key] = cache
	else:
		var meshes := _baked_rigs[key].meshes
		for i: int in joints.size():
			if joints[i]: CharacterMesh.bake(joints[i], not _web_model, meshes[i])

func _build_model() -> void:
	var oi := randi_range(0, OUTFITS.size() - 1)
	var fi := randi_range(0, FLESH.size() - 1)
	var gutter := _kind == "gutter"
	var mister := _kind == "mister"
	var arch := int(gutter) + 2 * int(mister)
	var pals: Array[PackedColorArray] = [PackedColorArray([FLESH[fi], OUTFITS[oi][0], OUTFITS[oi][1], OUTFITS[oi][2]]), PackedColorArray([Color("a6b35f"), Color("a64631"), Color("2e3030"), Color("cadd60")]), PackedColorArray([Color("d4acca"), Color("625178"), Color("342e45"), Color("d6ed77")])]
	var pal := pals[arch]
	var skin := pal[0]
	var shirt := pal[1]
	var pants := pal[2]
	var accent := pal[3]
	_reach = [.87, .48, .59][arch]
	if arch == 0: _art_variant = "%d:%d" % [oi, fi]
	_hulls(_body, [[Profile.CHAMFER, Vector3(0, .80, .03), Vector3(.43, .24, .31), pants, Grain.FABRIC, Vector3.ZERO],
		[Profile.CLOTH, Vector3(0, 1.13, -.03), Vector3(.56, .64, .38), shirt, Grain.FABRIC, Vector3.ZERO],
		[Profile.BONE, Vector3(0, 1.47, -.07), Vector3(.21, .26, .22), skin.darkened(.28), Grain.SKIN, Vector3.ZERO]])
	_body.add_child(_head)
	_head.position = [Vector3(0, 1.58, -.12), Vector3(0, 1.34, -.31)][int(gutter)]
	[_drip_clothes.bind(shirt, skin, accent, oi), _gutter_back.bind(shirt, skin, accent), _mister_growths.bind(shirt, skin, accent)][arch].call()
	_classic_face(skin, [Color("ffdc69"), Color("e1fb86")][int(mister)], Color("292634"), arch)
	_classic_limbs(shirt, pants, skin, accent, gutter, mister)

func _gutter_back(shirt: Color, skin: Color, accent: Color) -> void:
	_hulls(_body, [[Profile.PLATE, Vector3(0, 1.34, .08), Vector3(.69, .36, .49), shirt.darkened(.14), Grain.FABRIC, Vector3.ZERO],
		[Profile.BONE, Vector3(0, 1.51, .19), Vector3(.19, .31, .25), skin.darkened(.15), Grain.SKIN, Vector3(.55, 0, 0)]])
	_piece(_body, Vector3(.11, 1.13, -.224), Vector3(.10, .24, .025), accent.darkened(.36)).rotation.z = -.52

func _drip_clothes(shirt: Color, skin: Color, accent: Color, outfit: int) -> void:
	_hulls(_body, [[Profile.CHAMFER, Vector3(-.036, 1.36, .07), Vector3(.56, .19, .38), shirt.lightened(.17), Grain.FABRIC, Vector3(0, 0, -.17)],
		[Profile.PLATE, Vector3(.115, 1.16, -.211), Vector3(.25, .40, .045), Color("613936"), Grain.SKIN, Vector3(0, 0, -.19)]])
	if not _web_model:
		for i: int in 3: _piece(_body, Vector3(.097, 1.09 + i * .081, -.239), Vector3(.16 + i * .02, .023, .018), skin.lightened(.42)).rotation.z = .23
	var flap := _joint(_body, Vector3(-.096, 1.37, -.233))
	_flaps.append(flap)
	var ts: Vector3 = [Vector3(.103, .22, .03), Vector3(.065, .33, .027)][int(outfit == 0)]
	_hull(flap, Profile.BONE, Vector3(0, -ts.y * .5, 0), ts, accent.darkened(.14))
	_piece(_body, Vector3(-.196, 1.155, -.189), Vector3(.092, .071, .032), shirt.darkened(.27))
	_piece(_body, Vector3(-.15, .96, -.176), Vector3(.044, .122, .025), Color("aacd63"), true).rotation.z = .16

func _mister_growths(shirt: Color, skin: Color, accent: Color) -> void:
	_body.position.z = -.08
	_hulls(_body, [[Profile.SAC, Vector3(0, 1.04, -.124), Vector3(.78, .69, .65), skin.darkened(.39), Grain.SLICK, Vector3.ZERO],
		[Profile.CLOTH, Vector3(.18, .95, -.28), Vector3(.42, .43, .35), shirt, Grain.FABRIC, Vector3.ZERO]])
	var mantle := _joint(_body, Vector3(0, 1.44, .19))
	_flaps.append(mantle)
	for s: float in [-1.0, 1.0]:
		_hull(mantle, Profile.SAC, Vector3(s * .32, .04 + s * .07, .06), Vector3(.51, .72, .56), Color("7f9258"), Grain.SLICK).rotation.z = -s * .39
		_hull(mantle, Profile.CHAMFER, Vector3(s * .40, .22 + s * .07, -.075), Vector3(.24, .25, .26), accent.darkened(.16), Grain.SLICK)
		_piece(mantle, Vector3(s * .433, .254 + s * .07, -.192), Vector3(.093, .09, .032), accent, true)
	_hull(mantle, Profile.SAC, Vector3(.08, .35, .235), Vector3(.41, .57, .42), Color("8b8463"), Grain.SLICK)
	_head.position = Vector3(0, 1.61, -.34)
	scale = Vector3(1.12, 1.06, 1.10)

func _classic_face(skin: Color, flash: Color, dark: Color, arch: int) -> void:
	var g := int(arch == 1)
	var tooth := Color("d9cda5")
	_hulls(_head, [[Profile.HOOD, Vector3(0, .09, -.005), [Vector3(.37, .37, .38), Vector3(.43, .32, .46)][g], skin, Grain.SKIN, Vector3.ZERO],
		[Profile.PLATE, Vector3(-.024, .222, .047), Vector3(.40, .168, .37), [Color("322c30"), Color("543c65")][int(arch == 2)], Grain.FABRIC, Vector3.ZERO]])
	_jaw = _joint(_head, Vector3(0, -.035, .024))
	_hull(_jaw, Profile.CHAMFER, Vector3(0, -.069, -.106), Vector3([.28, .36][g], .12, .29), skin.darkened(.26), Grain.SKIN)
	_piece(_head, Vector3(.015, .077, [-.182, -.222][g]), Vector3(.295, .102, .048), dark).rotation.z = .08
	_piece(_head, Vector3(0, -.021, [-.164, -.225][g]), Vector3(.235, .108, .08), Color("412831"))
	_piece(_head, Vector3(0, -.041, [-.202, -.273][g]), Vector3([.19, .26][g], .035, .025), tooth)
	for s: float in [-1.0, 1.0]: _piece(_head, Vector3(s * .092, .079 + s * .011, [-.213, -.253][g]), Vector3([.052, .072][g], .036, .027), flash, true).rotation.z = s * .20
	_piece(_jaw, Vector3(-.027, -.049, -.238), Vector3(.16, .036, .028), tooth)
	[func() -> void: _piece(_jaw, Vector3(.080, -.107, -.268), Vector3(.043, .190, .037), Color("bded6c"), true).rotation.z = .12,
		func() -> void:
			for s: float in [-1.0, 1.0]: _piece(_jaw, Vector3(s * .13, -.008, -.215), Vector3(.046, .079, .054), tooth).rotation.z = s * .13,
		func() -> void: _hull(_head, Profile.BONE, Vector3(.115, -.092, -.147), Vector3(.13, .25, .10), Color("464052"), Grain.METAL).rotation.z = -.48][arch].call()

func _classic_limbs(shirt: Color, pants: Color, skin: Color, accent: Color, gutter: bool, mister: bool) -> void:
	var g := int(gutter)
	var m := int(mister)
	var upper: float = [.39, .51][g]
	var fore: float = [.33, .45][g]
	var girth: float = [.19, .23][m]
	for s: float in [-1.0, 1.0]:
		var arm := _joint(_body, Vector3(s * [.35, .44][m], [1.34, 1.40][m] + s * .035, .026))
		_hull(arm, Profile.BONE, Vector3(0, -upper * .49, 0), Vector3(girth, upper * 1.12, girth), shirt.lightened(.07))
		var elbow := _joint(arm, Vector3(0, -upper, 0))
		var slv := int(not gutter) * int(s < 0)
		_hulls(elbow, [[Profile.BONE, Vector3(.022 * s, -fore * .42, -.026), Vector3(girth * .79, fore * 1.10, girth * .84), [skin.darkened(.22), shirt][slv], [Grain.SKIN, Grain.FABRIC][slv], Vector3.ZERO],
			[Profile.CHAMFER, Vector3(0, -fore, -.026), Vector3([.164, .21][g], .15, .14), skin, Grain.SKIN, Vector3.ZERO]])
		_piece(elbow, Vector3(s * .036, -fore - .106, -.025), Vector3(.074, [.095, .15][g], .063), skin.darkened(.17)).rotation.z = s * -.18
		if int(gutter) + int(not _web_model) > 0:
			_piece(elbow, Vector3(-s * .063, -fore - .083, -.018), Vector3(.044, [.082, .16][g], .052), [skin.darkened(.13), accent.darkened(.29)][g]).rotation.z = s * -.27
		var leg := _joint(_body, Vector3(s * [.159, .223][m], .738, .027))
		_hull(leg, Profile.BONE, Vector3(0, -.172, 0), Vector3([.202, .254][m], .39, .231), pants)
		var knee := _joint(leg, Vector3(0, -.347, .019))
		_hulls(knee, [[Profile.BONE, Vector3(0, -.15, 0), Vector3(.183, .33, .204), pants.lightened(.08), Grain.FABRIC, Vector3.ZERO],
			[Profile.CHAMFER, Vector3(0, -.329, -.063), Vector3(.21, .11, .32), Color("262634"), Grain.METAL, Vector3.ZERO]])
		if int(s < 0) * int(not _web_model) == 1: _piece(knee, Vector3(.016, -.051, -.098), Vector3(.114, .072, .028), skin.darkened(.30)).rotation.z = -.37
		limbs.append(arm)
		limbs.append(leg)
		_elbows.append(elbow)
		_knees.append(knee)

func _apply_mutations() -> void:
	for child: Node in _mutation_root.get_children():
		_mutation_root.remove_child(child)
		child.queue_free()
	_spore_sacs.clear()
	_molt_plates.clear()
	var pl := Color("7b90a3")
	var table: Dictionary[String, Array] = {
		"armor": [[Vector3(0, 1.06, -0.21), Vector3(0.68, 0.58, 0.12), pl, false, 0.65, false], [Vector3(0, 1.06, -0.28), Vector3(0.14, 0.48, 0.05), Color("c6d6e2"), true, 0.7, false], [Vector3(0.44, 1.36, -0.05), Vector3(0.28, 0.24, 0.34), pl, false, 0.65, true], [Vector3(0, 1.72, -0.26), Vector3(0.46, 0.12, 0.12), pl, false, 0.65, false]],
		"conductors": [[Vector3(0.36, 1.72, 0.08), Vector3(0.06, 0.52, 0.06), Color("5ce8ff"), true, 0.6, true], [Vector3(0.36, 1.98, 0.08), Vector3(0.12, 0.08, 0.12), Color("c6f8ff"), true, 0.0, true]],
		"pressure_front": [[Vector3(0, 0.95, 0), Vector3(0.66, 0.07, 0.4), Color("6a73d9"), false, 0.7, false], [Vector3(0, 1.15, 0), Vector3(0.66, 0.07, 0.4), Color("6a73d9"), false, 0.7, false], [Vector3(0, 1.35, 0), Vector3(0.66, 0.07, 0.4), Color("6a73d9"), false, 0.7, false]],
	}
	for k: String in table:
		if GameManager.has_mutation(k): _pieces(_mutation_root, table[k])
	if int(GameManager.has_mutation("splitters")) * int(not _enemy.is_small) == 1:
		_pieces(_mutation_root, [[Vector3(0, 1.05, 0), Vector3(0.1, 0.78, 0.42), Color("ff5689"), true, 0.0, false], [Vector3(0, 1.63, -0.04), Vector3(0.08, 0.5, 0.46), Color("ff5689"), true, 0.0, false], [Vector3(0.38, 1.52, 0.05), Vector3(0.22, 0.24, 0.22), Color("ff8f5c"), true, 0.0, true]])
	if _enemy.is_elite: _pieces(_mutation_root, [[Vector3(0.19, elite_crest_height(), -0.02), Vector3(0.23, 0.085, 0.18), Color("ffc76f"), true, 0.0, true]])
	if GameManager.has_mutation("spores"): _build_spores()
	if int(GameManager.has_mutation("molting")) * int(not _enemy._molted) == 1:
		var shell := Node3D.new()
		_mutation_root.add_child(shell)
		_molt_plates.append(shell)
		_pieces(shell, [[Vector3(0, 1.24, 0.22), Vector3(0.64, 0.54, 0.14), Color("e8a238"), false, 0.3, false], [Vector3(0.42, 1.42, 0.06), Vector3(0.24, 0.24, 0.28), Color("d48628"), false, 0.3, true]])
	if _web_model: MeshMerge.merge_children(_mutation_root, false)

func _build_spores() -> void:
	if _sac_material == null:
		_sac_material = StandardMaterial3D.new()
		_sac_material.albedo_color = Color("b8f259")
		_sac_material.emission_enabled = true
		_sac_material.emission = Color("9ee838")
		_sac_material.emission_energy_multiplier = 1.4
	for sp: Vector4 in SPORE_SPECS:
		var sac := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = sp.w
		sph.height = sp.w * 1.85
		sph.radial_segments = 8
		sph.rings = 5
		sac.mesh = sph
		sac.position = Vector3(sp.x, sp.y, sp.z)
		sac.material_override = _sac_material
		_mutation_root.add_child(sac)
		_spore_sacs.append(sac)

func elite_crest_height() -> float: return 2.02
func _build_miniboss_mantle() -> void:
	if _mb_meshes.is_empty():
		var hm := TorusMesh.new()
		hm.inner_radius = 0.48
		hm.outer_radius = 0.62
		hm.rings = 24
		hm.ring_segments = 8
		var nm := SphereMesh.new()
		nm.radius = 1.0
		nm.height = 1.9
		nm.radial_segments = 10
		nm.rings = 6
		var gm := TorusMesh.new()
		gm.inner_radius = 0.92
		gm.outer_radius = 1.16
		gm.rings = 28
		gm.ring_segments = 6
		var m0 := StandardMaterial3D.new()
		m0.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m0.albedo_color = Color(1.0, 0.36, 0.14)
		m0.emission_enabled = true
		m0.emission = Color(1.0, 0.24, 0.12)
		m0.emission_energy_multiplier = 2.6
		var m1 := StandardMaterial3D.new()
		m1.albedo_color = Color(1.0, 0.48, 0.18)
		m1.emission_enabled = true
		m1.emission = Color(1.0, 0.28, 0.12)
		m1.emission_energy_multiplier = 2.4
		var m2 := StandardMaterial3D.new()
		m2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m2.albedo_color = Color(1.0, 0.22, 0.12, 0.62)
		_mb_meshes = [hm, nm, gm]
		_mb_mats = [m0, m1, m2]
	var crown := Node3D.new()
	crown.name = "MinibossMantle"
	_body.add_child(crown)
	_miniboss_halo = _mb_part(crown, "MinibossHalo", 0, Vector3(0, 2.15, 0), Vector3.ONE, Vector3(0.28, 0, 0.14))
	_miniboss_nodes.clear()
	_miniboss_scales.clear()
	for sp: Vector4 in MANTLE_SPECS:
		_miniboss_nodes.append(_mb_part(crown, "", 1, Vector3(sp.x, sp.y, sp.z), Vector3.ONE * sp.w))
		_miniboss_scales.append(sp.w)
	_miniboss_ground_ring = _mb_part(self, "MinibossGroundAura", 2, Vector3(0, 0.06, 0), Vector3.ONE)
func _mb_part(parent: Node3D, label: String, idx: int, pos: Vector3, scl: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = _mb_meshes[idx]
	m.material_override = _mb_mats[idx]
	m.position = pos
	m.scale = scl
	m.rotation = rot
	if not label.is_empty(): m.name = label
	if _web_model: m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m

func _build_miniboss_trappings(wave: int) -> void:
	var ar := Color("c89328")
	var sp := Color("ff3e7a")
	var gl := Color("88ff3c")
	var v := Color("66f2ff")
	var pl := Color("23334c")
	var bodies: Array[Array] = [
		[[Vector3(0, 1.18, -0.22), Vector3(0.76, 0.56, 0.16), ar, false, 0.7, false], [Vector3(0, 1.18, -0.32), Vector3(0.24, 0.24, 0.08), Color("a8ff3e"), true, 0.0, false], [Vector3(0.54, 1.46, -0.02), Vector3(0.38, 0.32, 0.44), ar, false, 0.75, true]],
		[[Vector3(0, 1.05, 0.26), Vector3(0.14, 0.22, 0.28), sp, true, 0.0, false], [Vector3(0, 1.27, 0.29), Vector3(0.14, 0.22, 0.28), sp, true, 0.0, false], [Vector3(0, 1.49, 0.32), Vector3(0.14, 0.22, 0.28), sp, true, 0.0, false], [Vector3(0.34, 1.18, 0.24), Vector3(0.28, 0.34, 0.28), Color("d4ff4a"), true, 0.0, true]],
		[[Vector3(0.46, 1.38, 0.32), Vector3(0.36, 0.68, 0.36), Color("463864"), false, 0.6, true], [Vector3(0.46, 1.76, 0.32), Vector3(0.26, 0.22, 0.26), gl, true, 0.0, true]],
		[[Vector3(0, 1.2, -0.22), Vector3(0.78, 0.6, 0.16), pl, false, 0.75, false], [Vector3(0, 1.2, -0.32), Vector3(0.26, 0.34, 0.08), v, true, 0.0, false], [Vector3(0.48, 1.76, 0.04), Vector3(0.12, 0.72, 0.12), pl, false, 0.8, true], [Vector3(0.48, 2.16, 0.04), Vector3(0.24, 0.24, 0.24), v, true, 0.0, true]],
	]
	var heads: Array[Array] = [
		[[Vector3(0, 0.28, -0.06), Vector3(0.48, 0.16, 0.46), ar, false, 0.7, false]], [[Vector3(0, 0.24, -0.1), Vector3(0.46, 0.12, 0.12), sp, true, 0.0, false]],
		[[Vector3(0, 0.06, -0.26), Vector3(0.42, 0.18, 0.1), gl, true, 0.0, false]], [[Vector3(0, 0.26, 0), Vector3(0.5, 0.12, 0.46), v, true, 0.0, false]],
	]
	var idx := clampi(wave, 1, 4) - 1
	_pieces(_body, bodies[idx])
	_pieces(_head, heads[idx])

func _joint(parent: Node3D, offset: Vector3) -> Node3D:
	var j := Node3D.new()
	j.position = offset
	parent.add_child(j)
	return j
func _hull(parent: Node3D, profile: CharacterMesh.Profile, at: Vector3, size: Vector3, color: Color, grain := Grain.FABRIC) -> MeshInstance3D:
	var r := _shape(parent, CharacterMesh.hull(profile), at, size, color)
	r.set_meta(&"grain", grain)
	return r
func _hulls(parent: Node3D, rows: Array[Array]) -> void:
	for r: Variant in rows: _hull(parent, r[0], r[1], r[2], r[3], r[4]).rotation = r[5]
const SIDES: Array[PackedFloat32Array] = [[1.0], [-1.0, 1.0]]
func _pieces(parent: Node3D, rows: Array[Variant]) -> void:
	for r: Variant in rows:
		var p: Vector3 = r[0]
		for s: float in SIDES[int(r[5])]: _piece(parent, Vector3(p.x * s, p.y, p.z), r[1], r[2], r[3], float(r[4]))
func _piece(parent: Node3D, at: Vector3, size: Vector3, color: Color, glow := false, metallic := 0.0) -> MeshInstance3D:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	return _shape(parent, _unit_box, at, size, color, glow, metallic)
func _shape(parent: Node3D, shape: Mesh, at: Vector3, size: Vector3, color: Color, glow := false, metallic := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = shape
	m.position = at
	m.scale = size
	if _web_model: m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.material_override = _shared_material(color, glow, metallic)
	parent.add_child(m)
	return m
static func _shared_material(color: Color, glow: bool, metallic: float) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [color.to_html(), glow, metallic]
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = lerpf(0.9, 0.35, float(metallic > 0.0))
		m.metallic = metallic
		m.emission_enabled = glow
		m.emission = color
		m.emission_energy_multiplier = .7
		_materials[key] = m
	return _materials[key]

func _setup_gait() -> void:
	_clock = randf() * TAU
	var g: PackedFloat32Array = GAITS.get(_kind, GAITS["drip"])
	_gait = {"freq": g[0], "freq_per_speed": g[1], "arm": g[2], "leg": g[3], "bounce": g[4], "sway": g[5], "lean": g[6]}

func _process(delta: float) -> void:
	if _gait.is_empty(): _setup_gait()
	_speed = lerpf(_speed, Vector2(_enemy.velocity.x, _enemy.velocity.z).length(), 1.0 - exp(-12.0 * delta))
	_clock += delta * _gait["freq"]
	_walk += delta * (2.0 + _speed * _gait["freq_per_speed"])
	_hurt = move_toward(_hurt, 0.0, delta * 5.0)
	_head_kick = move_toward(_head_kick, 0.0, delta * 4.0)
	_tell_left = move_toward(_tell_left, 0.0, delta)
	_anticipation = move_toward(_anticipation, smoothstep(0.0, .75, 1.0 - _tell_left / maxf(_tell_duration, .01)) * float(_tell_left > 0.0), delta * 7.0)
	var strike := _attack * _attack
	_attack = move_toward(_attack, 0.0, delta * 3.0)
	var g := int(_kind == "gutter")
	var pounce := smoothstep(4.3, 7.6, _speed) * float(g)
	var stride := clampf(_speed / 3.5, 0.0, 1.17)
	_head.rotation = Vector3(_head_kick * .7 + .07 * sin(_clock - .6) + _anticipation * .22 - strike * .24, sin(_clock * .42) * .13 + _hurt_side * _hurt * .14, sin(_clock * .59 - .6) * .09)
	if _jaw: _jaw.rotation.x = -.10 - .08 * absf(sin(_clock * 3.1)) - _anticipation * .43 - strike * .31
	for i: int in _elbows.size():
		var s := float(i * 2 - 1)
		var ph := _walk + PI * i
		var st := sin(ph)
		limbs[i * 2].rotation.x = _reach + s * .14 - st * _gait["arm"] * stride * .52 + _anticipation * [1.17, 0.8][g] + pounce * .72 - strike * .84 - _hurt * .63
		limbs[i * 2].rotation.z = s * (_stance + .12 * _anticipation) + .048 * sin(_clock + s)
		_elbows[i].rotation.x = .21 + .14 * sin(ph - .8) * stride + _anticipation * .40 + strike * .51
		limbs[i * 2 + 1].rotation.x = st * _gait["leg"] * stride + _anticipation * .29 + pounce * .35
		_knees[i].rotation.x = -maxf(0.0, -sin(ph - .22)) * .76 * stride - .08 - _anticipation * .54
	var sway := sin(_walk) * stride
	_body.position.y = absf(sin(_walk)) * _gait["bounce"] * stride + sin(_clock) * .022 - _anticipation * [.065, .13][g]
	_body.rotation = Vector3(_gait["lean"] + _hurt * .33 + _anticipation * [.27, .18][g] - strike * .28 - pounce * .23, sway * .055 + strike * .16, sway * _gait["sway"] + sin(_clock * .53) * .026 + _hurt * .22 * _hurt_side)
	for flap: Node3D in _flaps: flap.rotation = Vector3(sin(_clock * 1.3 - .9) * .10 + sin(_walk - 1.0) * stride * .13 - strike * .38, 0, sin(_walk * .50 - .7) * stride * .10 + _hurt * _hurt_side * .19)
	for i: int in _spore_sacs.size(): _spore_sacs[i].scale = Vector3.ONE * (1.0 + 0.14 * sin(_clock * 1.4 + i * 1.3))
	if is_instance_valid(_miniboss_halo):
		_miniboss_halo.rotation.y += delta * 2.4
		_miniboss_halo.rotation.z = 0.14 + sin(_clock * 1.1) * 0.15
		_miniboss_halo.scale = Vector3.ONE * (1.0 + 0.1 * sin(_clock * 1.8))
		for i: int in _miniboss_nodes.size(): _miniboss_nodes[i].scale = Vector3.ONE * (_miniboss_scales[i] * (1.0 + 0.18 * sin(_clock * 2.0 + i * 1.4)))
		_miniboss_ground_ring.rotation.y -= delta * 0.9
		var ap := 1.0 + 0.08 * sin(_clock * 1.5)
		_miniboss_ground_ring.scale = Vector3(ap, 1.0, ap)
