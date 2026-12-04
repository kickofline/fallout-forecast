extends RefCounted
## Each row identifies the action, moving part and support-hand grip in model space.
const PROFILES := {
	"service_revolver": ["swing", "Cylinder", -0.018],
	"lucky_penny_revolver": ["swing", "Cylinder", -0.018],
	"pump_shotgun": ["tube", "Pump", -0.18],
	"spray_rifle": ["mag", "Magazine", -0.15],
	"nail_driver": ["mag", "Magazine", -0.075],
	"leaky_nailgun": ["mag", "Magazine", -0.12],
	"hunting_rifle": ["bolt", "Bolt", -0.14],
	"pressure_washer": ["hose", "Wand", -0.095],
	"rock_salt": ["break", "Barrel", -0.08],
	"battery_zapper": ["charge", "Clamps", -0.10],
	"flare_launcher": ["flare", "Barrel", -0.055],
	"harpoon": ["reel", "Spool", -0.095],
	"leaf_blower": ["fan", "Fan", -0.085],
	"disruptor": ["tune", "Dish", -0.10],
	"boombox_launcher": ["tube", "", -0.055],
	"frag": ["lob", "", -0.015],
	"shield_dome": ["toss", "", -0.016],
	"umbrella": ["lob", "Canopy", -0.07],
	"bleach_bomb": ["lob", "Cap", -0.035],
	"bait_radio": ["toss", "Antenna", -0.04],
	"sandbag": ["place", "Sack", -0.06],
	"lightning_rod": ["plant", "Spike", -0.07],
	"med_tin": ["open", "Lid", -0.045],
	"suit_patch": ["press", "Patch", -0.035],
}
const G := preload("res://weapons/gun_models.gd")
const GLOVE_WEAR := preload("res://weapons/glove_wear.gdshader")
const ExposureFX := preload("res://player/exposure_fx.gd")
const Kit := preload("res://weapons/models/model_kit.gd")
const RIGHT_GRIP := Vector3(0.026, -0.045, 0.033)
const RUBBER := Color("#333f3d")
const TAPE := Color("#8d8f86")
const SUIT := Color("#c8a245")
## Sleeve pivot (inside the gauntlet cuff, arm space) and length, model units.
const SLEEVE_PIVOT := -0.03
const SLEEVE_LENGTH := 1.6
## Shoulders in camera space: below and just behind the eye, so a sleeve aimed
## at one leaves through the bottom of the screen and is cut by the near plane
## off screen, at any pose, FOV or aspect.
const SHOULDERS := [Vector3(-0.12, -0.42, 0.12), Vector3(0.22, -0.42, 0.12)]
var support: Node3D
var part: Node3D
var rest := Transform3D.IDENTITY
var grip := Vector3.ZERO
var rounds: Array[Node3D] = []
var action: String
## Left and right sleeve pivots, aimed at SHOULDERS every pose.
var sleeves: Array[Node3D] = []
## First-person look: private gear material, wetness, look inertia, lightning.
var _material: ShaderMaterial
var _wet := 0.0
var _flash := 0.0
var _sway := Vector3.ZERO
var _last_forward := Vector3.ZERO
var _clock := 0.0
## Held first-person gloves only: acid wear overlay (scorch grows as the
## suit's integrity falls) and steam wisps while exposed.
var _wear_mat: ShaderMaterial
var _wear := 0.0
var _wear_meshes: Array[MeshInstance3D] = []
var _steam: Array[CPUParticles3D] = []

func bind(model: Node3D, id: String) -> void:
	var row: Array = PROFILES[id]
	action = row[0]
	part = model.get_node_or_null(NodePath(row[1])) if row[1] != "" else null
	if part:
		rest = part.transform
	rounds.clear()
	if action == "flare":
		for index in 3:
			var round_mesh := G._box(model, Vector3(0.009, 0.009, 0.014), Vector3(-0.023, 0.013, -0.02 - index * 0.02), Color("#ffe893"))
			round_mesh.name = "Round%d" % index
			rounds.append(round_mesh)
	var holder := model.get_parent()
	var player: Variant = holder.get("player") if holder else null
	var suit := SUIT
	if player is Node and player.get("suit_color") is Color:
		suit = (player.get("suit_color") as Color).darkened(0.18)
	sleeves.clear()
	for side in [-1, 1]:
		var hand := Node3D.new()
		hand.name = "GloveL" if side < 0 else "GloveR"
		model.add_child(hand)
		hand.position = Vector3(-RIGHT_GRIP.x, RIGHT_GRIP.y, row[2]) if side < 0 else RIGHT_GRIP
		if side < 0:
			support = hand
			grip = hand.position
		_glove(hand, side, suit)
		sleeves.append(hand.get_node("Sleeve"))
	Kit.finish(model)
	_material = Kit.viewmodel_material()
	Kit.apply(model, _material)
	_bind_glove_fx(holder)
	for dot in model.find_children("*", "MeshInstance3D", true, false):
		if dot.has_meta(&"sight_dot"):
			(dot as MeshInstance3D).material_override = G.dot_material(dot.get_meta(&"sight_dot"), true)
	var weather := _autoload("WeatherManager")
	if weather and not weather.is_connected("lightning_struck", _on_lightning):
		weather.connect("lightning_struck", _on_lightning)
	_last_forward = Vector3.ZERO
	_sway = Vector3.ZERO

## Hazmat glove in hand space: rubber gauntlet with knuckle folds, curled
## fingers on the grip side, a taped cuff and the suit sleeve behind it.
static func _glove(hand: Node3D, side: int, suit: Color) -> void:
	var light := RUBBER.lightened(0.12)
	var dark := RUBBER.darkened(0.3)
	# Palm block and the raised back-of-hand plate with two folds.
	_rubber(G._box(hand, Vector3(0.04, 0.04, 0.058), Vector3(0, -0.001, 0.002), RUBBER))
	_rubber(G._box(hand, Vector3(0.03, 0.006, 0.038), Vector3(side * 0.002, 0.021, 0.004), light))
	for i in 2:
		_rubber(G._box(hand, Vector3(0.032, 0.004, 0.004), Vector3(side * 0.002, 0.0245, 0.0 + i * 0.012), dark))
	# Knuckle ridge across the top of the fingers.
	_rubber(G._box(hand, Vector3(0.044, 0.01, 0.012), Vector3(-side * 0.002, 0.017, -0.024), light))
	# Four fingers wrap over the grip side, two segments each, curling down.
	for finger in 4:
		var z := -0.027 + finger * 0.0118
		var length := 0.95 if finger in [1, 2] else 0.85
		_rubber(G._box(hand, Vector3(0.016 * length, 0.012, 0.0105), Vector3(-side * 0.021, 0.012, z), RUBBER.lightened(0.06)))
		_rubber(G._box(hand, Vector3(0.008, 0.016 * length, 0.0098), Vector3(-side * 0.031, 0.0, z), RUBBER, 0, Vector3(0, 0, side * 12)))
		_rubber(G._box(hand, Vector3(0.0035, 0.002, 0.0098), Vector3(-side * 0.026, 0.0185, z), dark))
	# Thumb lies along the opposite side, toward the muzzle.
	_rubber(G._box(hand, Vector3(0.012, 0.012, 0.034), Vector3(side * 0.016, 0.014, -0.025), light, 0, Vector3(-8, side * 18, 0)))
	_rubber(G._box(hand, Vector3(0.0125, 0.004, 0.006), Vector3(side * 0.019, 0.0195, -0.036), dark, 0, Vector3(-8, side * 18, 0)))
	# Gauntlet cuff flares over the sleeve; two wraps of duct tape seal it.
	var arm := Transform3D(Basis.from_euler(Vector3(deg_to_rad(16), deg_to_rad(side * 10), 0)), Vector3(side * 0.009, -0.018, 0.073))
	_place(_rubber(G._cylinder(hand, 0.03, 0.03, Vector3(0, 0.0, -0.03), RUBBER, 0, Vector3(90, 0, 0))), arm)
	_place(_rubber(G._cylinder(hand, 0.0315, 0.006, Vector3(0, 0.0, -0.043), light, 0, Vector3(90, 0, 0))), arm)
	for i in 2:
		_place(Kit.tag(G._cylinder(hand, 0.0322 - i * 0.0006, 0.0085, Vector3(0, 0, -0.012 + i * 0.011), TAPE, 0, Vector3(90, 7 * (1 - 2 * i), 0)), Kit.Kind.FABRIC), arm)
	_place(Kit.tag(G._box(hand, Vector3(0.01, 0.0025, 0.012), Vector3(side * 0.028, -0.014, -0.005), TAPE, 0, Vector3(0, 0, side * 35)), Kit.Kind.FABRIC), arm)
	# Suit sleeve: coated fabric with fold rings and a reflective band. It
	# pivots inside the gauntlet cuff and runs a whole arm's length back, so
	# `_aim_sleeves` can always swing it off screen toward the shoulder.
	var sleeve := Node3D.new()
	sleeve.name = "Sleeve"
	hand.add_child(sleeve)
	sleeve.transform = arm * Transform3D(Basis.IDENTITY, Vector3(0, 0, SLEEVE_PIVOT))
	Kit.tag(G._box(sleeve, Vector3(0.056, 0.055, 0.1), Vector3(0, 0, 0.03), suit), Kit.Kind.FABRIC)
	for i in 3:
		var fold := Vector3(0.0595, 0.0585, 0.0065) * (1.0 - 0.01 * i)
		Kit.tag(G._box(sleeve, fold, Vector3(0, 0, 0.042 + i * 0.019), suit.darkened(0.22)), Kit.Kind.FABRIC)
	G._box(sleeve, Vector3(0.0575, 0.0565, 0.009), Vector3(0, 0, 0.068), suit.lightened(0.35))
	Kit.tag(G._box(sleeve, Vector3(0.062, 0.06, SLEEVE_LENGTH - 0.075), Vector3(0, 0, 0.075 + (SLEEVE_LENGTH - 0.075) * 0.5), suit), Kit.Kind.FABRIC)
	for i in 2:
		Kit.tag(G._box(sleeve, Vector3(0.065, 0.063, 0.008), Vector3(0, 0, 0.15 + i * 0.09), suit.darkened(0.22)), Kit.Kind.FABRIC)

static func _rubber(mesh: MeshInstance3D) -> MeshInstance3D:
	return Kit.tag(mesh, Kit.Kind.RUBBER)

static func _place(mesh: MeshInstance3D, base: Transform3D) -> void:
	mesh.transform = base * mesh.transform

func show_rounds(count: int) -> void:
	for index in rounds.size():
		rounds[index].visible = index < count

func pose(model: Node3D, reload_phase: float, pulse: float, charge: float, delta: float) -> void:
	_ambient(model, delta)
	var reach := sin(PI * reload_phase)
	var target := Vector3(-0.045, -0.10, 0.005)
	match action:
		"swing": target = Vector3(-0.064, 0.010, 0.012)
		"tube", "reel": target = Vector3(-0.015, -0.042, -0.045)
		"bolt", "break": target = Vector3(0.032, 0.015, 0.036)
		"charge", "tune": target = Vector3(-0.046, 0.049, -0.087)
	support.position = grip.lerp(target, reach)
	model.rotation_degrees += gesture_angles(action) * pulse + Vector3(-4, 0, -8) * charge
	match action:
		"open", "press":
			model.position += Vector3(-0.09, 0.04, 0.05) * pulse
			support.position += Vector3(0.015, 0.05, -0.01) * pulse
		"plant", "place":
			model.position += Vector3(-0.025, -0.055, -0.11) * pulse
		"lob", "toss":
			model.position += Vector3(-0.045, 0.06, -0.095) * pulse
	_aim_sleeves(model)
	if not part:
		return
	if action == "fan":
		part.rotate_x(delta * (pulse * 42 + reach * 5))
		return
	if action in ["tube", "reel"]:
		return # Existing pump and reel motion follows their firing cycles.
	part.transform = rest
	match action:
		"swing":
			part.position.x -= reach * 0.048
			part.rotate_object_local(Vector3.UP, pulse * PI / 3 + reach * PI)
		"mag": part.position.y -= reach * 0.095
		"bolt": part.position.z += 0.045 * maxf(reach, pulse)
		"break": part.rotation.x -= reach * 0.72
		"hose": part.rotation.x += pulse * 0.09 - reach * 0.16
		"flare": part.rotation.x += pulse * 0.09
		"charge": part.rotation.z += pulse * 0.32 + reach * 0.4
		"tune": part.rotation.y += pulse * 0.5 + reach * PI + charge * 0.65
		"open": part.rotation.x -= pulse * 1.4
		"lob", "toss", "plant", "press": part.position.y += pulse * 0.022

## Breathing, look inertia, rain on the gear and lightning on its edges.
## Only on a model held by a WeaponHolder; fixtures and previews stay still.
func _ambient(model: Node3D, delta: float) -> void:
	var holder := model.get_parent()
	if holder == null or not holder.has_method("selected_weapon"):
		return
	_clock += delta
	var aim := float(holder.get("_aim"))
	var calm := 1.0 - 0.85 * aim
	var t := _clock
	model.position += Vector3(sin(t * 0.83) * 0.0014, sin(t * 1.66) * 0.002, sin(t * 0.61) * 0.001) * calm
	model.rotation_degrees += Vector3(sin(t * 1.66 + 0.7) * 0.3, sin(t * 0.83 + 0.2) * 0.28, sin(t * 0.52) * 0.35) * calm
	var camera := holder.get_parent() as Node3D
	if camera and delta > 0.0:
		var forward := -camera.global_basis.z
		var turn := Vector3.ZERO
		if _last_forward != Vector3.ZERO:
			var seen := camera.global_basis.inverse() * _last_forward
			turn = Vector3(seen.x, seen.y, 0) / delta
		_last_forward = forward
		_sway = _sway.lerp(turn.limit_length(9.0), 1.0 - exp(-9.0 * delta))
		var weight := 1.0 - 0.7 * aim
		model.rotation_degrees += Vector3(clampf(_sway.y * 1.1, -4, 4), clampf(-_sway.x * 1.3, -5, 5), clampf(-_sway.x * 0.9, -4, 4)) * weight
		model.position += Vector3(clampf(_sway.x * 0.0035, -0.012, 0.012), clampf(_sway.y * 0.003, -0.01, 0.01), 0) * weight
	if _material == null:
		return
	var weather := _autoload("WeatherManager")
	var storm := float(weather.get("storm_intensity")) if weather else 0.0
	var raining: bool = weather != null and weather.call("is_raining")
	var player: Variant = holder.get("player")
	var exposed: bool = player is Node and player.get("exposed") == true
	var target := clampf(0.35 + storm, 0.0, 1.0) if raining and exposed else 0.0
	_wet = move_toward(_wet, target, delta * (0.5 if target > _wet else 0.06))
	_flash = maxf(0.0, _flash - delta * 3.2)
	var acid := Color(0.62, 0.74, 0.92).lerp(Color(0.6, 0.95, 0.62), storm * 0.45)
	_material.set_shader_parameter("wet", _wet)
	_material.set_shader_parameter("flash", _flash * _flash)
	_material.set_shader_parameter("rim_color", acid.lerp(Color(0.85, 0.9, 1.0), _flash))
	_material.set_shader_parameter("rim", 0.3 + 0.15 * storm)
	_material.set_shader_parameter("snap", Kit.snap_value())
	_glove_fx(player, weather, storm, delta)

## Steam while the rain is on you; wear tracks lost suit integrity.
func _glove_fx(player: Variant, weather: Node, storm: float, delta: float) -> void:
	if _wear_mat == null or not player is Node:
		return
	var acid := float(weather != null and weather.get("storm_state") == 3)
	var hazard: String = player.call("acid_hazard")
	var steaming: bool = hazard == "rain" or (hazard == "puddle" and not player.get("sheltered"))
	for steam in _steam:
		if steam.emitting != steaming:
			steam.emitting = steaming
		if steaming:
			steam.color = Color(0.85, 0.95, 0.8).lerp(Color(0.72, 1.0, 0.5), acid) * Color(1, 1, 1, lerpf(0.5, 1.0, storm))
	var goal := clampf(1.0 - float(player.get("suit_integrity")) / 100.0, 0.0, 1.0)
	_wear = move_toward(_wear, goal, delta * (0.25 if goal > _wear else 0.6))
	_wear_mat.set_shader_parameter("wear", _wear)
	_wear_mat.set_shader_parameter("acid", acid)
	_wear_mat.set_shader_parameter("snap", Kit.snap_value())
	# Skip the overlay pass entirely on a fresh suit.
	var overlay: Material = _wear_mat if _wear > 0.02 else null
	for mesh in _wear_meshes:
		if mesh.material_overlay != overlay:
			mesh.material_overlay = overlay

## Wear overlay and steam emitters for gloves in a camera's WeaponHolder.
func _bind_glove_fx(holder: Node) -> void:
	_wear_meshes.clear()
	_steam.clear()
	_wear_mat = null
	if holder == null or not holder.has_method("selected_weapon") or DisplayServer.get_name() == "headless":
		return
	var player: Node = holder.get("player")
	_wear = clampf(1.0 - float(player.get("suit_integrity")) / 100.0, 0.0, 1.0) if player else 0.0
	_wear_mat = ShaderMaterial.new()
	_wear_mat.shader = GLOVE_WEAR
	_wear_mat.set_shader_parameter("detail", Kit.detail_texture())
	_wear_mat.set_shader_parameter("snap", Kit.snap_value())
	for sleeve in sleeves:
		var hand := sleeve.get_parent() as Node3D
		for mesh in hand.find_children("*", "MeshInstance3D", true, false):
			if (mesh as MeshInstance3D).material_override == _material:
				_wear_meshes.append(mesh)
		var steam := ExposureFX.make_steam(8, 0.045, Vector3(0.022, 0.012, 0.03), 0.85)
		steam.position = Vector3(0, 0.036, 0)
		hand.add_child(steam)
		_steam.append(steam)

## Swing each sleeve from its glove cuff toward a shoulder behind the camera,
## so the arm always leaves the screen whatever the pose, FOV or aspect.
## Only on a model held by a camera's WeaponHolder.
func _aim_sleeves(model: Node3D) -> void:
	var holder := model.get_parent()
	var camera := holder.get_parent() as Camera3D if holder and holder.has_method("selected_weapon") else null
	if camera == null:
		return
	for side in sleeves.size():
		var sleeve := sleeves[side]
		var hand := sleeve.get_parent() as Node3D
		var to_hand := hand.global_transform.affine_inverse()
		var shoulder := to_hand * (camera.global_transform * (SHOULDERS[side] as Vector3))
		var back := shoulder - sleeve.position
		if back.length_squared() < 1e-6:
			continue
		var up := (to_hand.basis * camera.global_basis.y).normalized()
		sleeve.basis = Basis.looking_at(-back, up)

func _on_lightning(_at: Vector3, _seed: int) -> void:
	_flash = 1.0

static func _autoload(node_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(node_name) if tree and tree.root else null

func equip_angles() -> Vector3:
	match action:
		"lob", "toss": return Vector3(-15, 16, 22)
		"open", "press": return Vector3(16, -24, -15)
		"plant", "place": return Vector3(-26, -8, 5)
		"swing", "flare": return Vector3(-30, 12, 14)
		_: return Vector3(-16, 9, -12)

static func gesture_angles(style: String) -> Vector3:
	match style:
		"lob": return Vector3(38, -12, 20)
		"toss": return Vector3(-25, 15, -18)
		"plant": return Vector3(-48, 0, 8)
		"place": return Vector3(-22, 3, 9)
		"open": return Vector3(22, -32, -18)
		"press": return Vector3(-8, -30, 30)
		"flare": return Vector3(18, 0, -9)
		"tube", "reel": return Vector3(9, 0, -3)
		"hose", "fan": return Vector3(2, 1, -2)
		_: return Vector3(5, 0, -3)
