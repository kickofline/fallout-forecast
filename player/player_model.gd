extends Node3D
## Articulated third-person hazmat suit for teammates and the roster preview.
## The owning camera excludes render layer 2.

const CharacterMesh := preload("res://enemies/models/character_mesh.gd")
const Profile := CharacterMesh.Profile
const Grain := CharacterMesh.Grain
const LAYER := 1 << 1
const RUBBER := Color("292b35")
const HARDWARE := Color("626e76")
const TAPE := Color("dae7b9")

var player: Player
var suit_color := Color(1.0, .85, .20)
var skin := 0
var weapon_mount := Node3D.new()
var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _pack: Node3D
var _tag: Node3D
var _arms: Array[Node3D] = []
var _forearms: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _shins: Array[Node3D] = []
var _boots: Array[Node3D] = []
var _clock := 0.0
var _stride_phase := 0.0
var _down_blend := 0.0
var _crouch_blend := 0.0
var _sprint_blend := 0.0
var _speed_smooth := 0.0
var _turned_shown := false
static var _unit_box: BoxMesh
static var _can_mesh: CylinderMesh
static var _colors: Dictionary[Vector2i, StandardMaterial3D] = {}
static var _turned_overlay: StandardMaterial3D

func _ready() -> void:
	player = get_parent() as Player
	if player:
		suit_color = player.suit_color
		skin = player.skin
	weapon_mount.name = "WeaponMount"
	add_child(weapon_mount)
	if Net.dedicated:
		set_process(false)
		return
	_build()
	_clock = randf() * TAU

func set_look(color: Color, new_skin: int) -> void:
	new_skin = Cosmetics.wrap_skin(new_skin)
	var same := int(color == suit_color) * int(new_skin == skin)
	suit_color = color
	skin = new_skin
	if _hips == null or same != 0: return
	remove_child(_hips)
	_hips.queue_free()
	for joints: Array[Node3D] in [_arms, _forearms, _legs, _shins, _boots]: joints.clear()
	_turned_shown = false
	_build()

func _build() -> void:
	skin = Cosmetics.wrap_skin(skin)
	var suit := suit_color
	var seam := suit.darkened(.35)
	_hips = _joint(self, Vector3(0, .90, 0))
	_torso = _joint(_hips, Vector3(0, .103, 0))
	_head = _joint(_torso, Vector3(0, .546, -.036))
	_pack = _joint(_torso, Vector3(0, .43, .14))
	_tag = _joint(_hips, Vector3(.174, .057, -.151))
	_shells(_hips, [[Profile.CHAMFER, Vector3(0, .02, 0), Vector3(.437, .212, .294), seam, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(0, .082, 0), Vector3(.447, .055, .311), RUBBER, Grain.FABRIC, 0.0]])
	_part(_hips, Vector3(.022, .09, -.167), Vector3(.086, .049, .028), HARDWARE)
	_part(_tag, Vector3(.029, -.07, 0), Vector3(.051, .153, .017), seam).rotation.z = .35
	_shells(_torso, [[Profile.CLOTH, Vector3(0, .267, 0), Vector3(.529, .535, .353), suit, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(0, .509, 0), Vector3(.303, .100, .292), seam, Grain.FABRIC, 0.0]])
	_parts(_torso, [[Vector3(0, .266, -.18), Vector3(.027, .354, .021), seam, false, 0.0], [Vector3(0, .404, -.197), Vector3(.028, .048, .016), HARDWARE, false, 0.0],
		[Vector3(-.103, .351, -.187), Vector3(.097, .046, .021), TAPE, false, 0.0], [Vector3(-.104, .357, -.199), Vector3(.066, .011, .008), Color("6f775a"), false, 0.0],
		[Vector3(.133, .234, -.188), Vector3(.108, .095, .021), seam, false, -.095]])
	for s: float in [-1.0, 1.0]: _build_limbs(s, suit, seam)
	var hc: Color = [suit, suit.darkened(.19)][int(skin == 2)]
	_shells(_head, [[Profile.HOOD, Vector3(0, .118, .028), Vector3(.321, .334, .334), hc, Grain.FABRIC, 0.0],
		[Profile.CHAMFER, Vector3(0, -.027, .02), Vector3(.273, .069, .268), seam, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(0, .180, .117), Vector3(.069, .174, .111), hc.lightened(.13), Grain.FABRIC, 0.0]])
	var pack_sz: Array[Vector3] = [Vector3(.37, .39, .131), Vector3(.30, .30, .116), Vector3(.31, .35, .12), Vector3(.38, .39, .124), Vector3(.408, .507, .231)]
	var pack_col: Array[Color] = [seam, seam, RUBBER, RUBBER, Color("4c5862")]
	_shell(_pack, Profile.CLOTH, Vector3(0, -.139, .059), pack_sz[skin], pack_col[skin], Grain.METAL)
	_part(_pack, Vector3(0, -.297, .117), Vector3(pack_sz[skin].x * .86, .051, .107), RUBBER)
	([_dress_standard, _dress_gas_mask, _dress_firefighter, _dress_biotech, _dress_ion_rig][skin] as Callable).call(suit, seam)
	var folded := WebMaterials.enabled()
	var layer := 1
	if player: layer = [1, LAYER][int(player.is_multiplayer_authority())]
	for j: Node3D in [_hips, _torso, _head, _pack, _tag] + _arms + _forearms + _legs + _shins + _boots:
		CharacterMesh.bake(j, not folded)
		for m: Node in j.find_children("Shell", "MeshInstance3D", false, false): (m as MeshInstance3D).layers = layer
	if int(not folded) * int(DisplayServer.get_name() != "headless") != 0: CharacterMesh.register_wet_shell.call_deferred(_torso)

func _build_limbs(s: float, suit: Color, seam: Color) -> void:
	var arm := _joint(_torso, Vector3(s * .265, .455, .015))
	var fore := _joint(arm, Vector3(0, -.265, -.026))
	_shells(arm, [[Profile.BONE, Vector3(s * .02, -.125, 0), Vector3(.195, .327, .209), suit, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(s * .053, -.055, -.009), Vector3(.139, .156, .182), suit.lightened(.11), Grain.FABRIC, 0.0]])
	_shells(fore, [[Profile.CLOTH, Vector3(0, -.106, 0), Vector3(.150, .246, .162), suit, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(0, -.206, 0), Vector3(.151, .054, .165), seam, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(0, -.265, 0), Vector3(.126, .122, .131), RUBBER, Grain.FABRIC, 0.0]])
	_part(fore, Vector3(-s * .048, -.274, -.049), Vector3(.052, .082, .047), RUBBER.lightened(.15)).rotation.z = s * .23
	var leg := _joint(_hips, Vector3(s * .128, -.060, .005))
	var shin := _joint(leg, Vector3(0, -.385, -.017))
	var boot := _joint(shin, Vector3(0, -.316, .017))
	_shells(leg, [[Profile.CLOTH, Vector3(0, -.158, -.003), Vector3(.238, .425, .250), suit, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(0, -.295, -.097), Vector3(.147, .122, .067), seam, Grain.FABRIC, -.19]])
	_shells(shin, [[Profile.BONE, Vector3(0, -.125, 0), Vector3(.193, .318, .224), suit, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(0, -.230, -.002), Vector3(.174, .064, .20), TAPE.darkened(.24), Grain.FABRIC, 0.0]])
	_shells(boot, [[Profile.CHAMFER, Vector3(0, -.038, -.067), Vector3(.190, .153, .325), RUBBER, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(0, -.108, -.066), Vector3(.189, .053, .331), Color("424c54"), Grain.METAL, 0.0]])
	_arms.append(arm)
	_forearms.append(fore)
	_legs.append(leg)
	_shins.append(shin)
	_boots.append(boot)

func _harness(seam: Color) -> void:
	_parts(_torso, [[Vector3(-.173, .329, -.17), Vector3(.049, .326, .038), RUBBER, false, .14], [Vector3(.173, .329, -.17), Vector3(.049, .326, .038), RUBBER, false, -.14],
		[Vector3(-.165, .269, -.196), Vector3(.059, .045, .021), seam.lightened(.22), false, 0.0], [Vector3(.165, .269, -.196), Vector3(.059, .045, .021), seam.lightened(.22), false, 0.0]])
func _mask_seal() -> void:
	_shell(_head, Profile.PLATE, Vector3(0, .017, -.151), Vector3(.208, .167, .167), RUBBER, Grain.METAL)
	_part(_head, Vector3(0, .002, -.224), Vector3(.105, .042, .024), HARDWARE)
func _dress_standard(_suit: Color, seam: Color) -> void:
	_harness(seam)
	_mask_seal()
	_air_tank(Vector3(.015, -.132, .215), .208, .477, Color("b9b6a0"), seam)
	_parts(_torso, [[Vector3(.186, .449, -.176), Vector3(.088, .072, .073), RUBBER, false, 0.0], [Vector3(.186, .449, -.223), Vector3(.054, .043, .015), Color("fff4bd"), true, 0.0]])
	_visor(Vector3(0, .148, -.162), Vector3(.279, .174, .121), Color("4b8290"))
	_filter(-1.0, Color("657462"))
	_filter(1.0, Color("657462"))
func _dress_gas_mask(_suit: Color, seam: Color) -> void:
	_part(_torso, Vector3(-.017, .28, -.184), Vector3(.067, .51, .026), RUBBER).rotation.z = -.70
	_shell(_hips, Profile.CLOTH, Vector3(-.26, .013, .072), Vector3(.215, .254, .242), seam)
	_part(_hips, Vector3(-.26, .04, -.055), Vector3(.156, .032, .027), HARDWARE)
	_shell(_head, Profile.HOOD, Vector3(0, .097, -.142), Vector3(.283, .278, .179), RUBBER, Grain.METAL)
	_visor(Vector3(-.073, .168, -.205), Vector3(.117, .105, .074), Color("b48553"))
	_visor(Vector3(.073, .168, -.205), Vector3(.117, .105, .074), Color("b48553"))
	_parts(_head, [[Vector3(-.143, .12, -.030), Vector3(.027, .039, .239), RUBBER, false, 0.0], [Vector3(.143, .12, -.030), Vector3(.027, .039, .239), RUBBER, false, 0.0], [Vector3(.008, -.015, -.324), Vector3(.052, .019, .012), HARDWARE, false, 0.0]])
	_can(_head, Vector3(.008, -.015, -.229), Vector3(.139, .13, .135), Color("68765d")).rotation.x = PI * .5
	_can(_head, Vector3(.008, -.015, -.302), Vector3(.104, .032, .104), RUBBER).rotation.x = PI * .5
func _dress_firefighter(suit: Color, seam: Color) -> void:
	_harness(seam)
	_mask_seal()
	_air_tank(Vector3(.01, -.119, .211), .237, .494, Color("babec5"), seam)
	_visor(Vector3(0, .124, -.155), Vector3(.294, .204, .113), Color("6d8c94"))
	_shells(_torso, [[Profile.CHAMFER, Vector3(0, .09, 0), Vector3(.49, .045, .366), TAPE, Grain.FABRIC, 0.0], [Profile.CHAMFER, Vector3(0, .37, 0), Vector3(.526, .045, .366), TAPE, Grain.FABRIC, 0.0]])
	for i: int in 2:
		_shell(_forearms[i], Profile.CHAMFER, Vector3(0, -.133, 0), Vector3(.162, .041, .179), TAPE)
		_shell(_shins[i], Profile.CHAMFER, Vector3(0, -.153, 0), Vector3(.193, .052, .217), TAPE)
	_shells(_head, [[Profile.PLATE, Vector3(0, .267, .034), Vector3(.387, .222, .384), suit, Grain.METAL, 0.0], [Profile.CHAMFER, Vector3(0, .221, .052), Vector3(.469, .049, .498), seam, Grain.METAL, -.096],
		[Profile.CHAMFER, Vector3(0, .348, .019), Vector3(.057, .066, .291), suit.lightened(.19), Grain.METAL, 0.0], [Profile.PLATE, Vector3(0, .272, -.164), Vector3(.096, .107, .047), Color("d5b55e"), Grain.METAL, 0.0]])
func _dress_biotech(_suit: Color, seam: Color) -> void:
	_harness(seam)
	_air_tank(Vector3(-.105, -.123, .206), .155, .425, Color("83ae91"), seam)
	_air_tank(Vector3(.105, -.123, .206), .155, .425, Color("bee1a9"), seam)
	_parts(_pack, [[Vector3(-.105, -.126, .283), Vector3(.037, .174, .018), Color("7bdb95"), true, 0.0], [Vector3(.105, -.126, .283), Vector3(.037, .174, .018), Color("7bdb95"), true, 0.0],
		[Vector3(-.154, .21, .186), Vector3(.031, .449, .035), HARDWARE, false, .17], [Vector3(-.192, .437, .186), Vector3(.043, .049, .044), Color("ff9b66"), true, 0.0]])
	_shell(_forearms[0], Profile.CHAMFER, Vector3(-.059, -.113, -.012), Vector3(.112, .121, .116), RUBBER, Grain.METAL)
	_part(_forearms[0], Vector3(-.117, -.12, -.012), Vector3(.013, .073, .078), Color("9ef4b1"), true)
	_visor(Vector3(0, .137, -.158), Vector3(.302, .221, .119), Color("5a9297"))
	_parts(_head, [[Vector3(0, .268, -.103), Vector3(.102, .066, .112), RUBBER, false, 0.0], [Vector3(0, .268, -.163), Vector3(.067, .038, .018), Color("ffedab"), true, 0.0]])
func _dress_ion_rig(_suit: Color, seam: Color) -> void:
	_harness(seam)
	_mask_seal()
	_shell(_pack, Profile.CHAMFER, Vector3(0, -.123, .253), Vector3(.37, .403, .081), RUBBER, Grain.METAL)
	_parts(_pack, [[Vector3(-.055, -.052, .298), Vector3(.179, .026, .016), Color("ffa050"), true, 0.0], [Vector3(-.055, -.116, .298), Vector3(.179, .026, .016), Color("ffa050"), true, 0.0],
		[Vector3(-.055, -.180, .298), Vector3(.179, .026, .016), Color("ffa050"), true, 0.0], [Vector3(.107, -.117, .301), Vector3(.042, .187, .02), Color("6de5d5"), true, 0.0], [Vector3(.127, .199, .102), Vector3(.04, .164, .047), HARDWARE, false, 0.0]])
	_hose(_pack, Vector3(.138, -.31, .14), Vector3(.240, -.363, .090))
	_hose(_pack, Vector3(.240, -.363, .090), Vector3(.259, -.373, -.105))
	_visor(Vector3(0, .156, -.160), Vector3(.269, .153, .119), Color("657e9b"))
	_filter(-1.0, HARDWARE)
	_shell(_head, Profile.CHAMFER, Vector3(.158, .133, .032), Vector3(.079, .128, .136), RUBBER, Grain.METAL)
	_hose(_head, Vector3(.181, .082, -.003), Vector3(.107, .029, -.193))

func _air_tank(at: Vector3, w: float, h: float, paint: Color, strap: Color) -> void:
	_can(_pack, at, Vector3(w, h * .86, w), paint)
	_shell(_pack, Profile.SAC, at + Vector3(0, h * .40, 0), Vector3(w, h * .27, w), paint, Grain.METAL)
	_can(_pack, at + Vector3(0, h * .54, 0), Vector3(w * .47, .071, w * .47), RUBBER)
	_can(_pack, at + Vector3(0, -.066, 0), Vector3(w * 1.07, .058, w * 1.07), strap)
	_part(_pack, at + Vector3(-w * .14, .057, w * .478), Vector3(w * .42, .099, .017), TAPE)
func _visor(at: Vector3, sz: Vector3, tint: Color) -> void:
	_shell(_head, Profile.CHAMFER, at, sz, RUBBER, Grain.METAL)
	_shell(_head, Profile.CHAMFER, at + Vector3(0, .007, -sz.z * .37), sz * Vector3(.84, .72, .43), tint, Grain.SLICK).rotation.x = -.10
	_parts(_head, [[at + Vector3(-sz.x * .116, sz.y * .203, -sz.z * .609), Vector3(sz.x * .49, sz.y * .154, .017), tint.lightened(.53), false, .23],
		[at + Vector3(sz.x * .236, -sz.y * .145, -sz.z * .573), Vector3(sz.x * .166, sz.y * .085, .013), tint.lightened(.30), false, .23]])
func _filter(s: float, col: Color) -> void:
	var rot := Vector3(PI * .5, s * .26, .15 * s)
	_can(_head, Vector3(s * .102, .019, -.204), Vector3(.107, .103, .112), col).rotation = rot
	_can(_head, Vector3(s * .118, .019, -.260), Vector3(.104, .025, .104), RUBBER).rotation = rot
	_part(_head, Vector3(s * .119, .019, -.272), Vector3(.056, .018, .015), HARDWARE)
func _hose(parent: Node3D, from: Vector3, to: Vector3) -> void:
	var end := to - from
	var h := _can(parent, (from + to) * .5, Vector3(.043, end.length() + .030, .043), RUBBER)
	h.basis = Basis(Quaternion(Vector3.UP, end.normalized())) * h.basis

func _process(delta: float) -> void:
	if _hips == null: return
	var state := "ok"
	var vel := Vector3.ZERO
	var lvel := Vector3.ZERO
	var crouching := false
	var pitch := 0.0
	if player:
		state = player.state
		vel = player.velocity
		lvel = player.global_basis.inverse() * vel
		crouching = int(player.is_crouching) * int(state == "ok") != 0
		var hn := player.get_node_or_null("Head") as Node3D
		if hn: pitch = hn.rotation.x
	var sm := 1.0 - exp(-11.0 * delta)
	_speed_smooth = lerpf(_speed_smooth, Vector2(vel.x, vel.z).length(), sm)
	_sprint_blend = lerpf(_sprint_blend, smoothstep(5.8, 7.5, _speed_smooth) * float(state == "ok") * float(not crouching), sm)
	_crouch_blend = move_toward(_crouch_blend, float(crouching), delta * 5.0)
	var crouch := smoothstep(0.0, 1.0, _crouch_blend)
	_down_blend = move_toward(_down_blend, float(state == "downed"), delta * 3.0)
	_clock += delta * 2.6
	_stride_phase += delta * (2.0 + _speed_smooth * 1.60)
	var stride := clampf(_speed_smooth / 5.3, 0.0, 1.22)
	var strafe := clampf(lvel.x / 5.0, -1.0, 1.0)
	var sway := sin(_stride_phase) * stride
	var breath := sin(_clock) * .021
	var aim := pitch * (1.0 - _sprint_blend * .67)
	var backstep := 1.0 - 2.0 * float(lvel.z > .45)
	_hips.position = Vector3(sway * .018, .90 + absf(sway) * .042, 0.0)
	_hips.rotation = Vector3(0.0, sway * .055, sway * .042 + strafe * -.10)
	_torso.rotation = Vector3(aim * .26 - .08 - .25 * _sprint_blend - .38 * crouch + breath, -sway * .11 - .08, .016 - sway * .067)
	_head.rotation = Vector3(aim * .71 + .11 * _sprint_blend + .33 * crouch - breath, sway * .052 + .08, sway * .058)
	for i: int in 2:
		var s := float(i * 2 - 1)
		var ph := _stride_phase + float(i) * PI
		var st := sin(ph) * stride
		var shin := -maxf(0, -sin(ph - .16)) * .95 * stride - .05
		_legs[i].rotation = Vector3(st * .64 * backstep, strafe * -.19, s * .035 + strafe * -.12)
		_shins[i].rotation.x = shin
		_boots[i].rotation = Vector3(-(shin + _legs[i].rotation.x) * .60, 0.0, 0.0)
		_arms[i].rotation = Vector3(lerpf(1.23, .54 + st * .39, _sprint_blend) + aim * .52 + .26 * crouch, -s * .21 - .09, -s * lerpf(.28, .20, _sprint_blend))
		_forearms[i].rotation.x = lerpf(.42 - s * .16, 1.12, _sprint_blend)
	_pack.rotation.x = (absf(sin(_stride_phase - .53)) - .45) * stride * .11 + breath * .7
	_tag.rotation = Vector3(-.11 - .37 * _sprint_blend + sway * .22, sway * .2, sin(_stride_phase - .3) * stride * .28)
	if crouch > 0.0: _pose_crouch(crouch, lvel)
	if player == null:
		_arms[0].rotation = Vector3(.22 + breath, .12, .20)
		_arms[1].rotation = Vector3(.06 - breath, -.08, -.21)
		_forearms[0].rotation.x = .24
		_forearms[1].rotation.x = .33
	_set_turned(state == "turned")
	if state == "turned": _pose_turned(sway)
	if _down_blend > .001: _pose_downed()
	weapon_mount.global_position = _forearms[1].to_global(Vector3(0, -.29, 0))
	weapon_mount.global_basis = _torso.global_basis * Basis.from_euler(Vector3(aim * .74 + .33 * crouch, .08, 0).lerp(Vector3(-.24, .29, .29), _sprint_blend))
	weapon_mount.visible = state == "ok"

func _pose_crouch(blend: float, lvel: Vector3) -> void:
	var ankles: Array[Vector3] = [to_local(_boots[0].global_position), to_local(_boots[1].global_position)]
	var motion := smoothstep(.10, 2.5, _speed_smooth)
	var travel := Vector3(lvel.x, 0.0, lvel.z).limit_length(2.5) * .10
	var ws := lerpf(sin(_clock * .65) * .022, sin(_stride_phase) * .033, motion)
	_hips.position = _hips.position.lerp(Vector3(ws, .54 + (1.0 - absf(cos(_stride_phase))) * .031 * motion, .14), blend)
	_hips.rotation.z += ws * blend * 1.3
	_torso.rotation.z -= ws * blend * 2.6
	for i: int in 2:
		var th := _legs[i]
		var sh := _shins[i]
		var bt := _boots[i]
		var ph := _stride_phase + float(i) * PI
		var sw := maxf(0.0, cos(ph))
		var target := _hips.to_local(to_global(ankles[i].lerp(Vector3(th.position.x * 1.13, .135 + sw * .10 * motion, 0.0) + travel * sin(ph), blend))) - th.position
		var down := Vector2(target.x, target.y).length()
		var up := sh.position.length()
		var lo := bt.position.length()
		var reach := clampf(Vector2(down, target.z).length(), absf(up - lo) + .001, up + lo - .001)
		var knee := acos(clampf((reach * reach - up * up - lo * lo) / (2.0 * up * lo), -1.0, 1.0))
		var uo := atan2(-sh.position.z, -sh.position.y)
		var lo_off := atan2(-bt.position.z, -bt.position.y)
		var bb := bt.global_basis.slerp(global_basis * Basis(Vector3.RIGHT, sw * .19 * motion), blend)
		th.basis = Basis(Vector3.BACK, atan2(target.x, -target.y)) * Basis(Vector3.RIGHT, atan2(-target.z, down) + atan2(lo * sin(knee), up + lo * cos(knee)) - uo)
		sh.rotation.x = -knee + uo - lo_off
		bt.global_basis = bb
func _pose_turned(sway: float) -> void:
	_torso.rotation.x = -.30 + sway * .19
	_head.rotation = Vector3(.17, .12, -.26 + sway * .14)
	_arms[0].rotation = Vector3(1.27 + sway * .23, 0, .12)
	_arms[1].rotation = Vector3(.90 - sway * .36, .12, -.14)
	_forearms[0].rotation.x = .22
	_forearms[1].rotation.x = .33
func _pose_downed() -> void:
	var r := sin(_clock * 1.35)
	_hips.position = _hips.position.lerp(Vector3(0, .19, 0), _down_blend)
	_hips.rotation = _hips.rotation.lerp(Vector3(.04, .03, 1.31), _down_blend)
	_torso.rotation = _torso.rotation.lerp(Vector3(-.42, .03, .10), _down_blend)
	_head.rotation = _head.rotation.lerp(Vector3(.26, -.15, -.33), _down_blend)
	_arms[0].rotation = _arms[0].rotation.lerp(Vector3(2.18 + r * .19, .17, .08), _down_blend)
	_arms[1].rotation = _arms[1].rotation.lerp(Vector3(1.25 - r * .27, -.29, -.25), _down_blend)
	_forearms[1].rotation.x = lerpf(_forearms[1].rotation.x, .93, _down_blend)
	_legs[0].rotation.x = lerpf(_legs[0].rotation.x, .47 - r * .08, _down_blend)
	_shins[0].rotation.x = lerpf(_shins[0].rotation.x, -.64, _down_blend)
	_legs[1].rotation.x = lerpf(_legs[1].rotation.x, -.22, _down_blend)
func _set_turned(value: bool) -> void:
	if value == _turned_shown: return
	_turned_shown = value
	if _turned_overlay == null:
		_turned_overlay = StandardMaterial3D.new()
		_turned_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_turned_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_turned_overlay.albedo_color = Color(.55, .9, .3, .55)
	var ov: Material = [null, _turned_overlay][int(value)]
	for m: Node in _hips.find_children("*", "MeshInstance3D", true, false): (m as MeshInstance3D).material_overlay = ov

func _joint(parent: Node3D, at: Vector3) -> Node3D:
	var j := Node3D.new()
	j.position = at
	parent.add_child(j)
	return j
func _shell(parent: Node3D, profile: CharacterMesh.Profile, at: Vector3, sz: Vector3, col: Color, grain := Grain.FABRIC) -> MeshInstance3D:
	return _shape(parent, CharacterMesh.hull(profile), at, sz, col, grain)
func _shells(parent: Node3D, rows: Array[Array]) -> void:
	for r: Variant in rows: _shell(parent, r[0], r[1], r[2], r[3], r[4]).rotation.x = float(r[5])
func _parts(parent: Node3D, rows: Array[Array]) -> void:
	for r: Variant in rows: _part(parent, r[0], r[1], r[2], r[3]).rotation.z = float(r[4])
func _part(parent: Node3D, at: Vector3, sz: Vector3, col: Color, glow := false) -> MeshInstance3D:
	if _unit_box == null: _unit_box = BoxMesh.new()
	return _shape(parent, _unit_box, at, sz, col, Grain.FABRIC, glow)
func _can(parent: Node3D, at: Vector3, sz: Vector3, col: Color) -> MeshInstance3D:
	if _can_mesh == null:
		_can_mesh = CylinderMesh.new()
		_can_mesh.top_radius = .5
		_can_mesh.bottom_radius = .5
		_can_mesh.height = 1.0
		_can_mesh.radial_segments = 8
		_can_mesh.rings = 0
	return _shape(parent, _can_mesh, at, sz, col, Grain.METAL)
func _shape(parent: Node3D, shape: Mesh, at: Vector3, sz: Vector3, col: Color, grain: CharacterMesh.Grain, glow := false) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = shape
	m.position = at
	m.scale = sz
	var key := Vector2i(col.to_rgba32(), int(glow))
	if not _colors.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.emission_enabled = glow
		_colors[key] = mat
	m.material_override = _colors[key]
	m.set_meta(&"grain", grain)
	parent.add_child(m)
	return m
