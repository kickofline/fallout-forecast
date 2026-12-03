extends "res://enemies/infected_model.gd"
## Forecast specialists share the rigid joints, mutation trim and corpse path.

static var _shard: CylinderMesh
static var _pipe: CylinderMesh
static var _smog_process: ParticleProcessMaterial
static var _smog_quad: QuadMesh

var charge_amount := 0.0
var _sparks: Node3D
var _spark_offset := 0.0


func _build_model() -> void:
	if _shard == null:
		_shard = CylinderMesh.new()
		_shard.top_radius = 0.0
		_shard.bottom_radius = .5
		_shard.height = 1.0
		_shard.radial_segments = 4
		_shard.rings = 0
	if _pipe == null:
		_pipe = CylinderMesh.new()
		_pipe.top_radius = .5
		_pipe.bottom_radius = .5
		_pipe.height = 1.0
		_pipe.radial_segments = 6
		_pipe.rings = 0
	_body.add_child(_head)
	match _kind:
		"sleet": _sleet()
		"hailstone": _hailstone()
		"undertow": _undertow()
		"static": _static_infected()
		"smog": _smog()
		"thunderhead": _thunderhead()


func _sleet() -> void:
	var ice := Color("#a6def1")
	var blue := Color("#4586a3")
	var glint := Color("#e3ffef")
	_reach = .65
	_stance = .37
	_hull(_body, Profile.PLATE, Vector3(0, .68, .10), Vector3(.37, .37, .92), blue, Grain.SLICK)
	for i in 4:
		var spike := _shape(_body, _shard, Vector3((i % 2 - .5) * .25, .91, .39 - i * .17), Vector3(.25, .48 - i * .05, .32), ice)
		spike.rotation = Vector3(.53, i * .7, (-1 if i % 2 else 1) * .21)
	_head.position = Vector3(0, .79, -.48)
	_hull(_head, Profile.PLATE, Vector3(0, .025, -.026), Vector3(.43, .35, .52), ice, Grain.METAL)
	_piece(_head, Vector3(0, .014, -.271), Vector3(.310, .113, .049), Color("#1d405b"))
	_eyes(.103, .043, -.304, glint, .059)
	_shape(_head, _shard, Vector3(0, -.102, -.207), Vector3(.21, .16, .18), blue).rotation.x = PI
	_build_limbs(.25, .74, .48, .34, .35, .128, ice, blue, Grain.SLICK)
	for claw in _elbows:
		_shape(claw, _shard, Vector3(.014, -.42, -.05), Vector3(.125, .28, .15), glint).rotation.x = PI + .22


func _hailstone() -> void:
	var snow := Color("#d4e6e5")
	var granite := Color("#587886")
	var core := Color("#ff7647")
	_reach = .29
	_stance = .08
	_hull(_body, Profile.PLATE, Vector3(0, 1.38, 0), Vector3(1.39, 1.39, 1.02), granite, Grain.SLICK)
	for side in [-1.0, 1.0]:
		var mantle := _hull(_body, Profile.PLATE, Vector3(side * .56, 1.69 + side * .048, -.18), Vector3(.95, .78, .83), snow, Grain.METAL)
		mantle.rotation = Vector3(.19, side * .30, side * -.55)
		var plate := _hull(_body, Profile.PLATE, Vector3(side * .27, 1.38, -.47), Vector3(.58, .67, .41), snow.darkened(.21), Grain.METAL)
		plate.rotation = Vector3(.11, -side * .30, side * .31)
		_piece(_body, Vector3(side * .24, 1.43, -.672), Vector3(.039, .265, .025), granite.darkened(.11)).rotation.z = side * .59
		_shape(_body, _shard, Vector3(side * .70, 1.95 + side * .055, .075), Vector3(.33, .40, .31), snow.lightened(.15)).rotation.z = -side * .58
	_hull(_body, Profile.CHAMFER, Vector3(0, 1.44, .504), Vector3(.58, .79, .34), Color("#333344"), Grain.METAL)
	_piece(_body, Vector3(0, 1.43, .686), Vector3(.32, .41, .04), core, true)
	_piece(_body, Vector3(0, 1.43, .717), Vector3(.092, .30, .025), Color("#ffe2a4"), true)
	_head.position = Vector3(0, 2.00, -.24)
	_hull(_head, Profile.PLATE, Vector3(0, .046, 0), Vector3(.66, .50, .56), snow, Grain.METAL)
	_piece(_head, Vector3(0, -.035, -.252), Vector3(.467, .155, .10), Color("#314255"))
	_eyes(.143, -.042, -.308, core, .072)
	_build_limbs(.74, 1.63, .90, .60, .53, .37, snow, granite, Grain.METAL)
	for i in _elbows.size():
		var side := float(i * 2 - 1)
		_hull(_elbows[i], Profile.PLATE, Vector3(side * .06, -.29, -.16), Vector3(.40, .48, .25), snow.darkened(.13), Grain.SLICK).rotation.z = side * .21


func _undertow() -> void:
	var skin := Color("#468f8f")
	var wet := Color("#244858")
	var foam := Color("#81ffe5")
	_reach = .32
	_stance = .15
	_hull(_body, Profile.CLOTH, Vector3(0, 1.10, 0), Vector3(.61, .78, .40), wet, Grain.SLICK)
	_hull(_body, Profile.PLATE, Vector3(0, 1.35, -.02), Vector3(.74, .49, .47), skin.darkened(.13), Grain.SLICK)
	for side in [-1.0, 1.0]:
		for i in 2:
			_piece(_body, Vector3(side * (.18 - i * .022), 1.28 - i * .08, -.247), Vector3(.137, .023, .034), Color("#9ccbaf")).rotation.z = side * .43
	_head.position = Vector3(0, 1.49, -.20)
	_hull(_head, Profile.HOOD, Vector3(0, .12, -.02), Vector3(.47, .62, .44), wet, Grain.SLICK)
	for i in 3:
		var fin := _shape(_head, _shard, Vector3(0, .29 - .09 * i, .11 + .07 * i), Vector3(.19, .37 - i * .05, .29), skin.lightened(i * .05))
		fin.rotation.x = .83 + i * .28
	for side in [-1.0, 1.0]:
		var fin := _shape(_head, _shard, Vector3(side * .232, .037, .015), Vector3(.25, .32, .14), skin)
		fin.rotation = Vector3(.20, -side * .26, -side * 1.27)
	_piece(_head, Vector3(0, .13, -.217), Vector3(.326, .105, .049), Color("#172d3c"))
	_eyes(.117, .14, -.249, foam, .067)
	_piece(_head, Vector3(0, -.025, -.215), Vector3(.241, .080, .042), Color("#172d3c"))
	_build_limbs(.34, 1.40, .69, .57, .59, .155, wet, skin, Grain.SLICK)
	for claw in _elbows:
		var fingers := 2 if _web_model else 3
		for finger in fingers:
			var offset := float(finger) - (fingers - 1) * .5
			_shape(claw, _shard, Vector3(offset * .089, -.715, -.035), Vector3(.103, .32 - absf(offset) * .06, .10), skin.lightened(.34)).rotation = Vector3(PI + .14, 0, offset * -.24)


func _static_infected() -> void:
	var rubber := Color("#4d3e55")
	var copper := Color("#ad704b")
	var volt := Color("#fff087")
	_reach = .63
	_hull(_body, Profile.CLOTH, Vector3(0, 1.12, 0), Vector3(.57, .80, .44), rubber)
	_hull(_body, Profile.CHAMFER, Vector3(0, 1.27, -.209), Vector3(.41, .41, .15), Color("#564044"), Grain.METAL)
	_piece(_body, Vector3(0, 1.28, -.288), Vector3(.24, .116, .036), Color("#281f2c"))
	_piece(_body, Vector3(.02, 1.28, -.310), Vector3(.13, .038, .026), volt, true)
	for side in [-1.0, 1.0]:
		var antenna := _shape(_body, _pipe, Vector3(side * .38, 1.77 + side * .11, .08), Vector3(.084, .78, .084), copper)
		antenna.rotation.z = -side * .51
		_hull(_body, Profile.CHAMFER, Vector3(side * .53, 2.08 + side * .11, .08), Vector3(.19, .22, .21), copper, Grain.METAL)
		_piece(_body, Vector3(side * .54, 2.12 + side * .11, .08), Vector3(.08, .31, .09), volt, true).rotation.z = -side * .49
		_hull(_body, Profile.CHAMFER, Vector3(side * .32, 1.48, .062), Vector3(.27, .30, .44), copper, Grain.METAL).rotation.z = -side * .35
	_head.position = Vector3(0, 1.69, -.087)
	_hull(_head, Profile.HOOD, Vector3(0, .012, 0), Vector3(.44, .51, .43), rubber)
	_hull(_head, Profile.CHAMFER, Vector3(0, .047, -.190), Vector3(.35, .14, .11), Color("#302a36"), Grain.METAL)
	_eyes(.095, .047, -.252, volt, .067)
	_build_limbs(.35, 1.42, .74, .35, .32, .166, rubber, copper, Grain.METAL)
	_sparks = _joint(_body, Vector3(0, 1.77, -.25))
	var points := [Vector2(-.37, -.04), Vector2(-.105, .095), Vector2(.02, -.055), Vector2(.102, .168), Vector2(.37, .07)]
	for i in points.size() - 1:
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var mid := (a + b) * .5
		_piece(_sparks, Vector3(mid.x, mid.y, 0), Vector3(a.distance_to(b) + .012, .023, .022), volt, true).rotation.z = (b - a).angle()
	MeshMerge.merge_children(_sparks, false)
	if not _web_model:
		_sparks.hide()


func _smog() -> void:
	var soot := Color("#51464a")
	var ash := Color("#8b7470")
	var sour := Color("#dfef88")
	_reach = .36
	_stance = .09
	_hull(_body, Profile.CLOTH, Vector3(0, 1.11, -.04), Vector3(1.10, 1.34, .86), soot)
	_hull(_body, Profile.PLATE, Vector3(.016, .99, -.34), Vector3(.91, .81, .64), ash.darkened(.14), Grain.METAL)
	for side in [-1.0, 1.0]:
		var y: float = 1.60 + side * .12
		var tube := _shape(_body, _pipe, Vector3(side * .39, y, .32), Vector3(.28, .99, .34), soot.darkened(.13))
		tube.rotation.z = -side * .22
		_shape(_body, _pipe, Vector3(side * .484, y + .46, .32), Vector3(.366, .20, .40), ash).rotation.z = tube.rotation.z
		_piece(_body, Vector3(side * .485, y + .558, .32), Vector3(.151, .037, .18), sour, true)
	_head.position = Vector3(0, 1.51, -.42)
	_hull(_head, Profile.HOOD, Vector3(0, .038, 0), Vector3(.67, .52, .45), soot)
	_piece(_head, Vector3(0, .115, -.199), Vector3(.441, .121, .069), Color("#282934"))
	_eyes(.155, .119, -.242, Color("#ffb85a"), .063)
	_shape(_head, _pipe, Vector3(0, -.062, -.248), Vector3(.408, .30, .31), ash).rotation.x = PI * .5
	for i in 3:
		_piece(_head, Vector3((i - 1) * .096, -.064, -.404), Vector3(.037, .14 - absf(i - 1) * .03, .026), sour, true)
	_build_limbs(.51, 1.37, .65, .38, .41, .209, soot, ash, Grain.FABRIC)
	if not _web_model and DisplayServer.get_name() != "headless":
		_add_smog_trail()


func _add_smog_trail() -> void:
	if _smog_process == null:
		_smog_process = ParticleProcessMaterial.new()
		_smog_process.direction = Vector3(0, 1.0, .40)
		_smog_process.spread = 34.0
		_smog_process.initial_velocity_min = .46
		_smog_process.initial_velocity_max = .92
		_smog_process.gravity = Vector3(0, .085, .15)
		_smog_process.scale_min = .68
		_smog_process.scale_max = 1.19
		var fade := Gradient.new()
		fade.offsets = PackedFloat32Array([0, .22, 1])
		fade.colors = PackedColorArray([Color(.52, .57, .35, 0), Color(.50, .51, .35, .37), Color(.34, .38, .32, 0)])
		var ramp := GradientTexture1D.new()
		ramp.gradient = fade
		_smog_process.color_ramp = ramp
		var image := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				var distance := Vector2(x - 7.5, y - 7.5).length()
				var scatter := posmod(x * 11 + y * 7 + x * y, 7) * .16
				var opacity := floorf(clampf(1.25 - (distance + scatter) * .14, 0, 1) * 4) / 4
				image.set_pixel(x, y, Color(1, 1, 1, opacity))
		var tint := StandardMaterial3D.new()
		tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tint.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		tint.vertex_color_use_as_albedo = true
		tint.albedo_texture = ImageTexture.create_from_image(image)
		tint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		_smog_quad = QuadMesh.new()
		_smog_quad.material = tint
		_smog_quad.size = Vector2(.79, .74)
	var smoke := GPUParticles3D.new()
	smoke.amount = 9
	smoke.lifetime = 1.18
	smoke.position = Vector3(.49, 2.19, .36)
	smoke.visibility_aabb = AABB(Vector3(-5, -1, -5), Vector3(10, 4, 10))
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.process_material = _smog_process
	smoke.draw_pass_1 = _smog_quad
	_body.add_child(smoke)
	tree_exiting.connect(_stop_smog.bind(smoke), CONNECT_ONE_SHOT)


func _stop_smog(smoke: GPUParticles3D) -> void:
	smoke.emitting = false


func _thunderhead() -> void:
	var cloud := Color("#606581")
	var shadow := Color("#33364f")
	var flash := Color("#ff9f60")
	_reach = .43
	_stance = .10
	_hull(_body, Profile.SAC, Vector3(0, 1.06, .01), Vector3(1.26, 1.18, 1.04), shadow, Grain.SLICK)
	_hull(_body, Profile.PLATE, Vector3(0, 1.03, -.367), Vector3(.80, .70, .39), cloud.darkened(.25), Grain.SLICK)
	for side in [-1.0, 1.0]:
		var shelf := _hull(_body, Profile.SAC, Vector3(side * .48, 1.51 + side * .07, .14), Vector3(.94, .94, .98), cloud, Grain.SLICK)
		shelf.rotation = Vector3(.11, side * .46, side * -.42)
		_hull(_body, Profile.CHAMFER, Vector3(side * .54, 1.28, -.31), Vector3(.60, .48, .46), cloud.darkened(.17), Grain.SLICK).rotation.z = side * .33
	_head.position = Vector3(0, 1.50, -.47)
	_hull(_head, Profile.SAC, Vector3(-.13, .39, .34), Vector3(.94, .95, .99), cloud.lightened(.13), Grain.SLICK).rotation.z = -.31
	_hull(_head, Profile.SAC, Vector3(.29, .29, .22), Vector3(.76, .68, .75), cloud.lightened(.07), Grain.SLICK).rotation.z = .41
	_hull(_head, Profile.PLATE, Vector3(0, -.074, -.075), Vector3(.69, .47, .52), shadow, Grain.SLICK)
	_piece(_head, Vector3(0, -.056, -.319), Vector3(.436, .144, .071), Color("#232736"))
	_eyes(.145, -.042, -.363, flash, .076)
	_piece(_body, Vector3(.020, 1.16, -.578), Vector3(.098, .28, .045), flash, true).rotation.z = -.43
	_piece(_body, Vector3(.019, .965, -.553), Vector3(.175, .060, .045), flash, true).rotation.z = .15
	_piece(_body, Vector3(-.050, .858, -.514), Vector3(.064, .21, .040), flash, true).rotation.z = -.43
	_build_limbs(.63, 1.29, .59, .30, .35, .20, cloud, shadow, Grain.SLICK)


func _eyes(x: float, y: float, z: float, color: Color, size: float) -> void:
	for side in [-1.0, 1.0]:
		_piece(_head, Vector3(side * x, y, z), Vector3(size * 1.32, size * .81, .033), color, true).rotation.z = side * .24


func _build_limbs(width: float, shoulder: float, hip: float, upper: float, fore: float, girth: float, outer: Color, inner: Color, grain: CharacterMesh.Grain) -> void:
	for side in [-1.0, 1.0]:
		var arm := _joint(_body, Vector3(side * width, shoulder, .024))
		_hull(arm, Profile.BONE, Vector3(0, -upper * .39, 0), Vector3(girth * 1.32, upper * 1.27, girth * 1.22), outer, grain)
		var elbow := _joint(arm, Vector3(0, -upper, 0))
		_hull(elbow, Profile.BONE, Vector3(0, -fore * .44, -.024), Vector3(girth * .92, fore, girth), inner, grain)
		_hull(elbow, Profile.CHAMFER, Vector3(0, -fore, -.037), Vector3(girth * 1.39, girth * 1.4, girth * 1.32), outer, grain)
		limbs.append(arm)
		_elbows.append(elbow)

		var leg := _joint(_body, Vector3(side * minf(width * .57, .33), hip, .08))
		_hull(leg, Profile.CHAMFER, Vector3(0, -hip * .23, .026), Vector3(girth, hip * .52, girth * 1.24), inner, grain)
		var knee := _joint(leg, Vector3(0, -hip * .47, .04))
		_hull(knee, Profile.BONE, Vector3(0, -hip * .23, 0), Vector3(girth * .91, hip * .52, girth), outer, grain)
		_hull(knee, Profile.CHAMFER, Vector3(0, -hip * .48, -.075), Vector3(girth * 1.22, .106, girth * 1.41 + .10), inner.darkened(.22), grain)
		limbs.append(leg)
		_knees.append(knee)


func elite_crest_height() -> float:
	match _kind:
		"sleet": return 1.40
		"undertow": return 2.03
		"smog", "thunderhead": return 2.35
	return 2.47


func _setup_gait() -> void:
	super._setup_gait()
	match _kind:
		"sleet": _gait.merge({"freq": 5.5, "freq_per_speed": 2.5, "leg": .74, "sway": .11, "lean": -.13}, true)
		"hailstone": _gait.merge({"freq": 1.7, "freq_per_speed": 1.1, "leg": .37, "bounce": .08, "lean": -.06}, true)
		"undertow": _gait.merge({"freq": 1.8, "arm": 1.04, "lean": -.22}, true)
		"static": _gait.merge({"freq": 5.2, "arm": .72, "sway": .12, "lean": -.08}, true)
		"smog": _gait.merge({"freq": 1.6, "bounce": .078, "sway": .13, "lean": -.095}, true)
		"thunderhead": _gait.merge({"freq": 2.7, "bounce": .09, "sway": .11, "lean": -.065}, true)


func _process(delta: float) -> void:
	super._process(delta)
	if _kind == "thunderhead":
		_body.scale = Vector3.ONE * (1.0 + charge_amount * (.53 + .035 * sin(_clock * 12.0)))
		_body.position.y += charge_amount * .10
		_head.position.y = 1.50 + .05 * sin(_clock * 1.28)
	if _sparks:
		_spark_offset += delta * (5.0 + charge_amount * 10.0)
		var firing := fmod(_spark_offset, 1.0) < (.37 + charge_amount * .38)
		_sparks.visible = firing
		_sparks.position = Vector3(.28 * sin(_spark_offset * 17.0), 1.70 + .45 * cos(_spark_offset * 13.0), -.36)
		_sparks.rotation.z = _spark_offset * 3.5
