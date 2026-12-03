extends Node3D
## Articulated third-person hazmat suit for teammates and the roster preview.
## The owning camera excludes render layer 2.

const CharacterMesh := preload("res://enemies/models/character_mesh.gd")
const Profile := CharacterMesh.Profile
const Grain := CharacterMesh.Grain
const LAYER := 1 << 1
const RUBBER := Color("#292b35")
const HARDWARE := Color("#626e76")
const TAPE := Color("#dae7b9")

var player: CharacterBody3D
var suit_color := Color(1.0, .85, .20)
## Index into Cosmetics.SKINS.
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
static var _colors := {}
static var _turned_overlay: StandardMaterial3D


func _ready() -> void:
	player = get_parent() as CharacterBody3D
	if player and player.get("suit_color") != null:
		suit_color = player.suit_color
		skin = int(player.get("skin"))
	weapon_mount.name = "WeaponMount"
	add_child(weapon_mount)
	if Net.dedicated:
		set_process(false)
		return
	_build()
	_clock = randf() * TAU


## Rebuild the outfit while preserving the live weapon mount.
func set_look(color: Color, new_skin: int) -> void:
	new_skin = Cosmetics.wrap_skin(new_skin)
	if color == suit_color and new_skin == skin and _hips != null:
		return
	suit_color = color
	skin = new_skin
	if _hips == null:
		return
	remove_child(_hips)
	_hips.queue_free()
	for joints in [_arms, _forearms, _legs, _shins, _boots]:
		joints.clear()
	_turned_shown = false
	_build()


func _build() -> void:
	skin = Cosmetics.wrap_skin(skin)
	var suit := suit_color
	var seam := suit.darkened(.35)
	_hips = _joint(self, Vector3(0, .90, 0))
	_shell(_hips, Profile.CHAMFER, Vector3(0, .02, 0), Vector3(.437, .212, .294), seam)
	_shell(_hips, Profile.CHAMFER, Vector3(0, .082, 0), Vector3(.447, .055, .311), RUBBER)
	_part(_hips, Vector3(.022, .09, -.167), Vector3(.086, .049, .028), HARDWARE)
	_torso = _joint(_hips, Vector3(0, .103, 0))
	_shell(_torso, Profile.CLOTH, Vector3(0, .267, 0), Vector3(.529, .535, .353), suit)
	_shell(_torso, Profile.CHAMFER, Vector3(0, .509, 0), Vector3(.303, .100, .292), seam)
	_head = _joint(_torso, Vector3(0, .546, -.036))
	_pack = _joint(_torso, Vector3(0, .43, .14))
	_tag = _joint(_hips, Vector3(.174, .057, -.151))
	_part(_tag, Vector3(.029, -.07, 0), Vector3(.051, .153, .017), seam).rotation.z = .35
	for side: float in [-1.0, 1.0]:
		_build_arm(side, suit, seam)
		_build_leg(side, suit, seam)
	match skin:
		1: _dress_gas_mask(suit, seam)
		2: _dress_firefighter(suit, seam)
		3: _dress_biotech(suit, seam)
		4: _dress_ion_rig(suit, seam)
		_: _dress_standard(suit, seam)
	var folded := WebMaterials.enabled()
	var layer := LAYER if player and player.is_multiplayer_authority() else 1
	for joint: Node3D in [_hips, _torso, _head, _pack, _tag] + _arms + _forearms + _legs + _shins + _boots:
		CharacterMesh.bake(joint, not folded)
		for mesh: MeshInstance3D in joint.find_children("Shell", "MeshInstance3D", false, false):
			mesh.layers = layer
	if not folded and DisplayServer.get_name() != "headless":
		CharacterMesh.register_wet_shell.call_deferred(_torso)


func _build_arm(side: float, suit: Color, seam: Color) -> void:
	var arm := _joint(_torso, Vector3(side * .265, .455, .015))
	_shell(arm, Profile.BONE, Vector3(side * .02, -.125, 0), Vector3(.195, .327, .209), suit)
	_shell(arm, Profile.CHAMFER, Vector3(side * .053, -.055, -.009), Vector3(.139, .156, .182), suit.lightened(.11))
	var fore := _joint(arm, Vector3(0, -.265, -.026))
	_shell(fore, Profile.CLOTH, Vector3(0, -.106, 0), Vector3(.150, .246, .162), suit)
	_shell(fore, Profile.CHAMFER, Vector3(0, -.206, 0), Vector3(.151, .054, .165), seam)
	_shell(fore, Profile.CHAMFER, Vector3(0, -.265, 0), Vector3(.126, .122, .131), RUBBER)
	_part(fore, Vector3(-side * .048, -.274, -.049), Vector3(.052, .082, .047), RUBBER.lightened(.15)).rotation.z = side * .23
	_arms.append(arm)
	_forearms.append(fore)


func _build_leg(side: float, suit: Color, seam: Color) -> void:
	var leg := _joint(_hips, Vector3(side * .128, -.060, .005))
	_shell(leg, Profile.CLOTH, Vector3(0, -.158, -.003), Vector3(.238, .425, .250), suit)
	_shell(leg, Profile.CHAMFER, Vector3(0, -.295, -.097), Vector3(.147, .122, .067), seam).rotation.x = -.19
	var shin := _joint(leg, Vector3(0, -.385, -.017))
	_shell(shin, Profile.BONE, Vector3(0, -.125, 0), Vector3(.193, .318, .224), suit)
	_shell(shin, Profile.CHAMFER, Vector3(0, -.230, -.002), Vector3(.174, .064, .20), TAPE.darkened(.24))
	var boot := _joint(shin, Vector3(0, -.316, .017))
	_shell(boot, Profile.CHAMFER, Vector3(0, -.038, -.067), Vector3(.190, .153, .325), RUBBER)
	_shell(boot, Profile.CHAMFER, Vector3(0, -.108, -.066), Vector3(.189, .053, .331), Color("#424c54"), Grain.METAL)
	_legs.append(leg)
	_shins.append(shin)
	_boots.append(boot)


func _dress_standard(suit: Color, seam: Color) -> void:
	_chest(seam)
	_harness(seam)
	_pack_frame(Vector3(.37, .39, .131), seam)
	_air_tank(Vector3(.015, -.132, .215), .208, .477, Color("#b9b6a0"), seam)
	_part(_torso, Vector3(.186, .449, -.176), Vector3(.088, .072, .073), RUBBER)
	_part(_torso, Vector3(.186, .449, -.223), Vector3(.054, .043, .015), Color("#fff4bd"), true)
	_hood(suit, seam)
	_visor(Vector3(0, .148, -.162), Vector3(.279, .174, .121), Color("#4b8290"))
	_mask_seal()
	for side: float in [-1.0, 1.0]:
		_filter(side, Color("#657462"))


func _dress_gas_mask(suit: Color, seam: Color) -> void:
	_chest(seam)
	_strap(Vector3(-.017, .28, -.184), Vector3(.067, .51, .026), -.70, RUBBER)
	_shell(_hips, Profile.CLOTH, Vector3(-.26, .013, .072), Vector3(.215, .254, .242), seam)
	_part(_hips, Vector3(-.26, .04, -.055), Vector3(.156, .032, .027), HARDWARE)
	_pack_frame(Vector3(.30, .30, .116), seam)
	_hood(suit, seam)
	_shell(_head, Profile.HOOD, Vector3(0, .097, -.142), Vector3(.283, .278, .179), RUBBER, Grain.METAL)
	for side: float in [-1.0, 1.0]:
		var lens := Vector3(side * .073, .168, -.205)
		_visor(lens, Vector3(.117, .105, .074), Color("#b48553"))
		_part(_head, Vector3(side * .143, .12, -.030), Vector3(.027, .039, .239), RUBBER)
	_can(_head, Vector3(.008, -.015, -.229), Vector3(.139, .13, .135), Color("#68765d")).rotation.x = PI * .5
	_can(_head, Vector3(.008, -.015, -.302), Vector3(.104, .032, .104), RUBBER).rotation.x = PI * .5
	_part(_head, Vector3(.008, -.015, -.324), Vector3(.052, .019, .012), HARDWARE)


func _dress_firefighter(suit: Color, seam: Color) -> void:
	_chest(seam)
	_harness(seam)
	for y: float in [.09, .37]:
		var width := .49 if y < .2 else .526
		_shell(_torso, Profile.CHAMFER, Vector3(0, y, 0), Vector3(width, .045, .366), TAPE)
	for i in 2:
		_shell(_forearms[i], Profile.CHAMFER, Vector3(0, -.133, 0), Vector3(.162, .041, .179), TAPE)
		_shell(_shins[i], Profile.CHAMFER, Vector3(0, -.153, 0), Vector3(.193, .052, .217), TAPE)
	_pack_frame(Vector3(.31, .35, .12), RUBBER)
	_air_tank(Vector3(.01, -.119, .211), .237, .494, Color("#babec5"), seam)
	_hood(suit.darkened(.19), seam)
	_visor(Vector3(0, .124, -.155), Vector3(.294, .204, .113), Color("#6d8c94"))
	_mask_seal()
	_shell(_head, Profile.PLATE, Vector3(0, .267, .034), Vector3(.387, .222, .384), suit, Grain.METAL)
	_shell(_head, Profile.CHAMFER, Vector3(0, .221, .052), Vector3(.469, .049, .498), seam, Grain.METAL).rotation.x = -.096
	_shell(_head, Profile.CHAMFER, Vector3(0, .348, .019), Vector3(.057, .066, .291), suit.lightened(.19), Grain.METAL)
	_shell(_head, Profile.PLATE, Vector3(0, .272, -.164), Vector3(.096, .107, .047), Color("#d5b55e"), Grain.METAL)


func _dress_biotech(suit: Color, seam: Color) -> void:
	_chest(seam)
	_harness(seam)
	_pack_frame(Vector3(.38, .39, .124), RUBBER)
	for side: float in [-1.0, 1.0]:
		var color := Color("#83ae91") if side < 0 else Color("#bee1a9")
		_air_tank(Vector3(side * .105, -.123, .206), .155, .425, color, seam)
		_part(_pack, Vector3(side * .105, -.126, .283), Vector3(.037, .174, .018), Color("#7bdb95"), true)
	_part(_pack, Vector3(-.154, .21, .186), Vector3(.031, .449, .035), HARDWARE).rotation.z = .17
	_part(_pack, Vector3(-.192, .437, .186), Vector3(.043, .049, .044), Color("#ff9b66"), true)
	_shell(_forearms[0], Profile.CHAMFER, Vector3(-.059, -.113, -.012), Vector3(.112, .121, .116), RUBBER, Grain.METAL)
	_part(_forearms[0], Vector3(-.117, -.12, -.012), Vector3(.013, .073, .078), Color("#9ef4b1"), true)
	_hood(suit, seam)
	_visor(Vector3(0, .137, -.158), Vector3(.302, .221, .119), Color("#5a9297"))
	_part(_head, Vector3(0, .268, -.103), Vector3(.102, .066, .112), RUBBER)
	_part(_head, Vector3(0, .268, -.163), Vector3(.067, .038, .018), Color("#ffedab"), true)


func _dress_ion_rig(suit: Color, seam: Color) -> void:
	_chest(seam)
	_harness(seam)
	_pack_frame(Vector3(.408, .507, .231), Color("#4c5862"))
	_shell(_pack, Profile.CHAMFER, Vector3(0, -.123, .253), Vector3(.37, .403, .081), RUBBER, Grain.METAL)
	for i in 3:
		_part(_pack, Vector3(-.055, -.052 - i * .064, .298), Vector3(.179, .026, .016), Color("#ffa050"), true)
	_part(_pack, Vector3(.107, -.117, .301), Vector3(.042, .187, .02), Color("#6de5d5"), true)
	_part(_pack, Vector3(.127, .199, .102), Vector3(.04, .164, .047), HARDWARE)
	_hose(_pack, Vector3(.138, -.31, .14), Vector3(.240, -.363, .090))
	_hose(_pack, Vector3(.240, -.363, .090), Vector3(.259, -.373, -.105))
	_hood(suit, seam)
	_visor(Vector3(0, .156, -.160), Vector3(.269, .153, .119), Color("#657e9b"))
	_mask_seal()
	_filter(-1, HARDWARE)
	_shell(_head, Profile.CHAMFER, Vector3(.158, .133, .032), Vector3(.079, .128, .136), RUBBER, Grain.METAL)
	_hose(_head, Vector3(.181, .082, -.003), Vector3(.107, .029, -.193))


func _chest(seam: Color) -> void:
	_part(_torso, Vector3(0, .266, -.18), Vector3(.027, .354, .021), seam)
	_part(_torso, Vector3(0, .404, -.197), Vector3(.028, .048, .016), HARDWARE)
	_part(_torso, Vector3(-.103, .351, -.187), Vector3(.097, .046, .021), TAPE)
	_part(_torso, Vector3(-.104, .357, -.199), Vector3(.066, .011, .008), Color("#6f775a"))
	_part(_torso, Vector3(.133, .234, -.188), Vector3(.108, .095, .021), seam).rotation.z = -.095


func _harness(seam: Color) -> void:
	for side: float in [-1.0, 1.0]:
		_strap(Vector3(side * .173, .329, -.17), Vector3(.049, .326, .038), -side * .14, RUBBER)
		_part(_torso, Vector3(side * .165, .269, -.196), Vector3(.059, .045, .021), seam.lightened(.22))


func _strap(at: Vector3, size: Vector3, angle: float, color: Color) -> void:
	_part(_torso, at, size, color).rotation.z = angle


func _pack_frame(size: Vector3, color: Color) -> void:
	_shell(_pack, Profile.CLOTH, Vector3(0, -.139, .059), size, color, Grain.METAL)
	_part(_pack, Vector3(0, -.297, .117), Vector3(size.x * .86, .051, .107), RUBBER)


func _air_tank(at: Vector3, width: float, height: float, paint: Color, strap: Color) -> void:
	_can(_pack, at, Vector3(width, height * .86, width), paint)
	_shell(_pack, Profile.SAC, at + Vector3(0, height * .40, 0), Vector3(width, height * .27, width), paint, Grain.METAL)
	_can(_pack, at + Vector3(0, height * .54, 0), Vector3(width * .47, .071, width * .47), RUBBER)
	_can(_pack, at + Vector3(0, -.066, 0), Vector3(width * 1.07, .058, width * 1.07), strap)
	_part(_pack, at + Vector3(-width * .14, .057, width * .478), Vector3(width * .42, .099, .017), TAPE)


func _hood(suit: Color, seam: Color) -> void:
	_shell(_head, Profile.HOOD, Vector3(0, .118, .028), Vector3(.321, .334, .334), suit)
	_shell(_head, Profile.CHAMFER, Vector3(0, -.027, .02), Vector3(.273, .069, .268), seam)
	_shell(_head, Profile.CHAMFER, Vector3(0, .180, .117), Vector3(.069, .174, .111), suit.lightened(.13))


func _visor(at: Vector3, size: Vector3, tint: Color) -> void:
	_shell(_head, Profile.CHAMFER, at, size, RUBBER, Grain.METAL)
	var lens := _shell(_head, Profile.CHAMFER, at + Vector3(0, .007, -size.z * .37), size * Vector3(.84, .72, .43), tint, Grain.SLICK)
	lens.rotation.x = -.10
	_part(_head, at + Vector3(-size.x * .116, size.y * .203, -size.z * .609),
		Vector3(size.x * .49, size.y * .154, .017), tint.lightened(.53)).rotation.z = .23
	_part(_head, at + Vector3(size.x * .236, -size.y * .145, -size.z * .573),
		Vector3(size.x * .166, size.y * .085, .013), tint.lightened(.30)).rotation.z = .23


func _mask_seal() -> void:
	_shell(_head, Profile.PLATE, Vector3(0, .017, -.151), Vector3(.208, .167, .167), RUBBER, Grain.METAL)
	_part(_head, Vector3(0, .002, -.224), Vector3(.105, .042, .024), HARDWARE)


func _filter(side: float, color: Color) -> void:
	var filter := _can(_head, Vector3(side * .102, .019, -.204), Vector3(.107, .103, .112), color)
	filter.rotation = Vector3(PI * .5, side * .26, .15 * side)
	var ring := _can(_head, Vector3(side * .118, .019, -.260), Vector3(.104, .025, .104), RUBBER)
	ring.rotation = filter.rotation
	_part(_head, Vector3(side * .119, .019, -.272), Vector3(.056, .018, .015), HARDWARE)


func _hose(parent: Node3D, from: Vector3, to: Vector3) -> void:
	var end := to - from
	var hose := _can(parent, (from + to) * .5, Vector3(.043, end.length() + .030, .043), RUBBER)
	hose.basis = Basis(Quaternion(Vector3.UP, end.normalized())) * hose.basis


func _process(delta: float) -> void:
	if _hips == null:
		return
	var state := str(player.get("state")) if player else "ok"
	var velocity := player.velocity if player else Vector3.ZERO
	var planar_speed := Vector2(velocity.x, velocity.z).length()
	var local_velocity := player.global_basis.inverse() * velocity if player else Vector3.ZERO
	var backstep := -1.0 if local_velocity.z > .45 else 1.0
	var crouching := player != null and bool(player.get("is_crouching")) and state == "ok"
	var smoothing := 1.0 - exp(-11.0 * delta)
	_speed_smooth = lerpf(_speed_smooth, planar_speed, smoothing)
	var sprint := smoothstep(5.8, 7.5, _speed_smooth) if state == "ok" and not crouching else 0.0
	_sprint_blend = lerpf(_sprint_blend, sprint, smoothing)
	_crouch_blend = move_toward(_crouch_blend, float(crouching), delta * 5.0)
	var crouch := smoothstep(0.0, 1.0, _crouch_blend)
	_down_blend = move_toward(_down_blend, float(state == "downed"), delta * 3.0)
	_clock += delta * 2.6
	_stride_phase += delta * (2.0 + _speed_smooth * 1.60)
	var stride := clampf(_speed_smooth / 5.3, 0.0, 1.22)
	var strafe := clampf(local_velocity.x / 5.0, -1.0, 1.0)
	var sway := sin(_stride_phase) * stride
	var bob := absf(sway) * .042
	var breath := sin(_clock) * .021
	var head_node := player.get_node_or_null("Head") as Node3D if player else null
	var pitch := head_node.rotation.x if head_node else 0.0
	var aim := pitch * (1.0 - _sprint_blend * .67)
	_hips.position = Vector3(sway * .018, .90 + bob, 0.0)
	_hips.rotation = Vector3(0.0, sway * .055, sway * .042 + strafe * -.10)
	_torso.rotation = Vector3(aim * .26 - .08 - .25 * _sprint_blend - .38 * crouch + breath,
		-sway * .11 - .08, .016 - sway * .067)
	_head.rotation = Vector3(aim * .71 + .11 * _sprint_blend + .33 * crouch - breath, sway * .052 + .08, sway * .058)
	for i in 2:
		var side := float(i * 2 - 1)
		var phase := _stride_phase + float(i) * PI
		var step := sin(phase) * stride
		var shin := -maxf(0, -sin(phase - .16)) * .95 * stride - .05
		_legs[i].rotation = Vector3(step * .64 * backstep, strafe * -.19, side * .035 + strafe * -.12)
		_shins[i].rotation.x = shin
		_boots[i].rotation = Vector3(-(shin + _legs[i].rotation.x) * .60, 0.0, 0.0)
		_arms[i].rotation = Vector3(lerpf(1.23, .54 + step * .39, _sprint_blend) + aim * .52 + .26 * crouch,
			-side * .21 - .09, -side * lerpf(.28, .20, _sprint_blend))
		_forearms[i].rotation.x = lerpf(.42 + side * -.16, 1.12, _sprint_blend)
	_pack.rotation.x = (absf(sin(_stride_phase - .53)) - .45) * stride * .11 + breath * .7
	_tag.rotation = Vector3(-.11 - .37 * _sprint_blend + sway * .22, sway * .2, sin(_stride_phase - .3) * stride * .28)
	if crouch > 0.0:
		_pose_crouch(crouch, local_velocity)
	if player == null:
		_arms[0].rotation = Vector3(.22 + breath, .12, .20)
		_arms[1].rotation = Vector3(.06 - breath, -.08, -.21)
		_forearms[0].rotation.x = .24
		_forearms[1].rotation.x = .33
	_set_turned(state == "turned")
	if state == "turned":
		_pose_turned(sway)
	if _down_blend > .001:
		_pose_downed()
	# Sample the glove afterwards so rebuilding a suit cannot detach the weapon.
	weapon_mount.global_position = _forearms[1].to_global(Vector3(0, -.29, 0))
	var port_arms := Vector3(-.24, .29, .29)
	weapon_mount.global_basis = _torso.global_basis * Basis.from_euler(Vector3(aim * .74 + .33 * crouch, .08, 0).lerp(port_arms, _sprint_blend))
	weapon_mount.visible = state == "ok"


func _pose_crouch(blend: float, local_velocity: Vector3) -> void:
	var left_ankle := to_local(_boots[0].global_position)
	var right_ankle := to_local(_boots[1].global_position)
	var motion := smoothstep(.10, 2.5, _speed_smooth)
	var travel := Vector3(local_velocity.x, 0.0, local_velocity.z).limit_length(2.5) * .10
	var weight_shift := lerpf(sin(_clock * .65) * .022, sin(_stride_phase) * .033, motion)
	var bob := (1.0 - absf(cos(_stride_phase))) * .031 * motion
	_hips.position = _hips.position.lerp(Vector3(weight_shift, .54 + bob, .14), blend)
	_hips.rotation.z += weight_shift * blend * 1.3
	_torso.rotation.z -= weight_shift * blend * 2.6
	_pose_crouch_leg(0, left_ankle, travel, _stride_phase, motion, blend)
	_pose_crouch_leg(1, right_ankle, travel, _stride_phase + PI, motion, blend)


func _pose_crouch_leg(index: int, ankle: Vector3, travel: Vector3, phase: float, motion: float, blend: float) -> void:
	var thigh := _legs[index]
	var shin := _shins[index]
	var boot := _boots[index]
	var swing := maxf(0.0, cos(phase))
	var step := Vector3(thigh.position.x * 1.13, .135 + swing * .10 * motion, 0.0) + travel * sin(phase)
	var target := _hips.to_local(to_global(ankle.lerp(step, blend))) - thigh.position
	var down := Vector2(target.x, target.y).length()
	var roll := atan2(target.x, -target.y)
	# Solve the knee against the ankle target so a planted foot stays on the
	# floor through the stance change and each low, alternating step.
	var upper := shin.position.length()
	var lower := boot.position.length()
	var reach := clampf(Vector2(down, target.z).length(), absf(upper - lower) + .001, upper + lower - .001)
	var knee := acos(clampf((reach * reach - upper * upper - lower * lower) / (2.0 * upper * lower), -1.0, 1.0))
	var hip := atan2(-target.z, down) + atan2(lower * sin(knee), upper + lower * cos(knee))
	var upper_offset := atan2(-shin.position.z, -shin.position.y)
	var lower_offset := atan2(-boot.position.z, -boot.position.y)
	var swing_basis := global_basis * Basis(Vector3.RIGHT, swing * .19 * motion)
	var boot_basis := boot.global_basis.slerp(swing_basis, blend)
	thigh.basis = Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, hip - upper_offset)
	shin.rotation.x = -knee + upper_offset - lower_offset
	boot.global_basis = boot_basis


func _pose_turned(sway: float) -> void:
	_torso.rotation.x = -.30 + sway * .19
	_head.rotation = Vector3(.17, .12, -.26 + sway * .14)
	_arms[0].rotation = Vector3(1.27 + sway * .23, 0, .12)
	_arms[1].rotation = Vector3(.90 - sway * .36, .12, -.14)
	_forearms[0].rotation.x = .22
	_forearms[1].rotation.x = .33


func _pose_downed() -> void:
	var reach := sin(_clock * 1.35)
	_hips.position = _hips.position.lerp(Vector3(0.0, .19, 0.0), _down_blend)
	_hips.rotation = _hips.rotation.lerp(Vector3(.04, .03, 1.31), _down_blend)
	_torso.rotation = _torso.rotation.lerp(Vector3(-.42, .03, .10), _down_blend)
	_head.rotation = _head.rotation.lerp(Vector3(.26, -.15, -.33), _down_blend)
	_arms[0].rotation = _arms[0].rotation.lerp(Vector3(2.18 + reach * .19, .17, .08), _down_blend)
	_arms[1].rotation = _arms[1].rotation.lerp(Vector3(1.25 - reach * .27, -.29, -.25), _down_blend)
	_forearms[1].rotation.x = lerpf(_forearms[1].rotation.x, .93, _down_blend)
	_legs[0].rotation.x = lerpf(_legs[0].rotation.x, .47 - reach * .08, _down_blend)
	_shins[0].rotation.x = lerpf(_shins[0].rotation.x, -.64, _down_blend)
	_legs[1].rotation.x = lerpf(_legs[1].rotation.x, -.22, _down_blend)


func _set_turned(value: bool) -> void:
	if value == _turned_shown:
		return
	_turned_shown = value
	if _turned_overlay == null:
		_turned_overlay = StandardMaterial3D.new()
		_turned_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_turned_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_turned_overlay.albedo_color = Color(.55, .9, .3, .55)
	for mesh: MeshInstance3D in _hips.find_children("*", "MeshInstance3D", true, false):
		mesh.material_overlay = _turned_overlay if value else null


func _joint(parent: Node3D, at: Vector3) -> Node3D:
	var joint := Node3D.new()
	joint.position = at
	parent.add_child(joint)
	return joint


func _shell(parent: Node3D, profile: CharacterMesh.Profile, at: Vector3, size: Vector3, color: Color, grain := Grain.FABRIC) -> MeshInstance3D:
	return _shape(parent, CharacterMesh.hull(profile), at, size, color, grain)


func _part(parent: Node3D, at: Vector3, size: Vector3, color: Color, glow := false) -> MeshInstance3D:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
	return _shape(parent, _unit_box, at, size, color, Grain.FABRIC, glow)


func _can(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	if _can_mesh == null:
		_can_mesh = CylinderMesh.new()
		_can_mesh.top_radius = .5
		_can_mesh.bottom_radius = .5
		_can_mesh.height = 1.0
		_can_mesh.radial_segments = 8
		_can_mesh.rings = 0
	return _shape(parent, _can_mesh, at, size, color, Grain.METAL)


func _shape(parent: Node3D, shape: Mesh, at: Vector3, size: Vector3, color: Color, grain: CharacterMesh.Grain, glow := false) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = shape
	mesh.position = at
	mesh.scale = size
	var key := Vector2i(color.to_rgba32(), int(glow))
	if not _colors.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.emission_enabled = glow
		_colors[key] = material
	mesh.material_override = _colors[key]
	mesh.set_meta(&"grain", grain)
	parent.add_child(mesh)
	return mesh
