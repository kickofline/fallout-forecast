class_name LobbyBay3D
extends SubViewportContainer
## 3D Decon Bay 04 — 4-Locker Squad Ready-Room for the Cloud Play Lobby.
## Shows up to 4 live PlayerModel hazmat survivors in their actual suit colors
## and skins, standing before numbered metal decon lockers with visual ready
## indicators (acid-green vs amber overhead beacons, floor status rings, locker
## doors opening/closing, and ready-stance vs relaxed gear-check body language).

const SurvivorModel := preload("res://player/player_model.gd")
const SLOT_COUNT := 4
const BAY_X := [-1.74, -0.58, 0.58, 1.74]
const BAY_Z := [-1.42, -1.72, -1.72, -1.42]
const BAY_YAW := [0.18, 0.06, -0.06, -0.18]

var _viewport: SubViewport
var _camera: Camera3D
var _key_light: OmniLight3D
var _bays: Array[Dictionary] = []
var _mats := {}
var _box_mesh := BoxMesh.new()
var _cyl_mesh := CylinderMesh.new()

var _focus_slot := -1
var _local_slot := 0
var _local_spin := 0.0
var _cam_pos := Vector3(0.0, 1.38, 3.35)
var _cam_target := Vector3(0.0, 0.82, -1.65)
var _cam_fov := 39.0
var _t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Run after PlayerModel._process so ready/idle posture overrides stick cleanly.
	process_priority = 10
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		set_process(false)
		return

	_cyl_mesh.top_radius = 0.5
	_cyl_mesh.bottom_radius = 0.5
	_cyl_mesh.height = 1.0
	_cyl_mesh.radial_segments = 12
	_cyl_mesh.rings = 0

	_viewport = SubViewport.new()
	_viewport.size = Vector2i(960, 720)
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED if WebMaterials.enabled() or OS.has_feature("web") else Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_viewport)

	_build_bay_world()
	_apply_camera(true)


## Sync the 4 locker bays to an ordered array of squad slot dicts:
## {"occupied": bool, "peer_id": int, "local": bool, "ready": bool, "color": int, "skin": int, "locked_preview": bool}
func update_squad(slots: Array[Dictionary]) -> void:
	if _bays.is_empty():
		return
	for i in SLOT_COUNT:
		var bay := _bays[i]
		var info: Dictionary = slots[i] if i < slots.size() else {"occupied": false}
		var occupied := bool(info.get("occupied", false))
		var ready := bool(info.get("ready", false))
		var is_local := bool(info.get("local", false))
		if is_local:
			_local_slot = i
		bay.occupied = occupied
		bay.ready = ready
		bay.local = is_local
		var model := bay.model as Node3D
		if occupied:
			var col_idx := int(info.get("color", i))
			var skin_idx := int(info.get("skin", 0))
			var locked := bool(info.get("locked_preview", false))
			var col := Cosmetics.color(col_idx)
			if locked:
				col = col.darkened(0.45)
			if model == null:
				model = SurvivorModel.new()
				model.suit_color = col
				model.skin = Cosmetics.wrap_skin(skin_idx)
				(bay.model_pivot as Node3D).add_child(model)
				_disable_shadows(model)
				bay.model = model
			else:
				model.visible = true
				model.set_look(col, skin_idx)
				_disable_shadows(model)
		elif model != null:
			model.visible = false
		_update_bay_lights(bay)


func set_suit_focus(enabled: bool, slot_idx := -1) -> void:
	if enabled:
		_focus_slot = slot_idx if slot_idx >= 0 and slot_idx < SLOT_COUNT else _local_slot
	else:
		_focus_slot = -1
		_local_spin = 0.0


func spin_focused(delta_rad: float) -> void:
	_local_spin += delta_rad


## Normalized screen coordinate (0..1, 0..1) of a bay's anchor in the SubViewport.
func get_bay_screen_uv(slot_idx: int, world_y := 0.02) -> Vector2:
	if _camera == null or slot_idx < 0 or slot_idx >= SLOT_COUNT:
		return Vector2((float(slot_idx) + 0.5) / float(SLOT_COUNT), 0.55)
	var world_pt := Vector3(BAY_X[slot_idx], world_y, BAY_Z[slot_idx] + 0.34)
	if _camera.is_position_behind(world_pt):
		return Vector2(-1.0, -1.0)
	var px := _camera.unproject_position(world_pt)
	var vs := Vector2(_viewport.size)
	if vs.x <= 1.0 or vs.y <= 1.0:
		return Vector2(0.5, 0.55)
	return Vector2(px.x / vs.x, px.y / vs.y)


func _process(delta: float) -> void:
	if _camera == null:
		return
	_t += delta
	_apply_camera(false, delta)

	for i in _bays.size():
		var bay := _bays[i]
		var k := 1.0 - exp(-7.5 * delta)
		# Swing locker door open when bay is occupied
		var door_goal := -1.85 if bay.occupied else 0.0
		var door := bay.door_hinge as Node3D
		door.rotation.y = lerpf(door.rotation.y, door_goal, k)

		# Step forward slightly when READY + subtle turntable when inspecting own suit
		var pivot := bay.model_pivot as Node3D
		var z_goal := 0.34 if bay.ready else 0.16
		pivot.position.z = lerpf(pivot.position.z, z_goal, k)
		var yaw_goal := PI + (0.0 if bay.ready else (0.20 if i % 2 == 0 else -0.20))
		if _focus_slot == i:
			if not Settings.reduced_flash:
				_local_spin += delta * 0.45
			yaw_goal = PI + _local_spin
		pivot.rotation.y = lerp_angle(pivot.rotation.y, yaw_goal, k)

		# Expressive 3D body language for READY vs STANDBY
		var model := bay.model as Node3D
		if model != null and model.visible:
			_apply_ready_pose(model, bay.ready, i)

		# Subtle pulse on unready amber beacons
		var beacon_mat := bay.beacon_mat as StandardMaterial3D
		if bay.occupied and not bay.ready and not Settings.reduced_flash:
			beacon_mat.emission_energy_multiplier = 1.25 + 0.45 * sin(_t * 3.4 + float(i))


func _apply_ready_pose(model: Node3D, ready: bool, slot: int) -> void:
	var hips := model.get("_hips") as Node3D
	var torso := model.get("_torso") as Node3D
	var head := model.get("_head") as Node3D
	var arms: Variant = model.get("_arms")
	var forearms: Variant = model.get("_forearms")
	if hips == null or torso == null or head == null or not (arms is Array) or (arms as Array).size() < 2:
		return
	var arm_l := arms[0] as Node3D
	var arm_r := arms[1] as Node3D
	var fore_l := forearms[0] as Node3D
	var fore_r := forearms[1] as Node3D
	var breath := sin(_t * 2.2 + float(slot) * 1.3) * 0.025
	if ready:
		# Heroic upright "sealed & ready" stance: squared chest, alert head, right hand on chest radio/strap
		torso.rotation = Vector3(-0.03 + breath * 0.4, 0.0, 0.0)
		head.rotation = Vector3(-0.05, sin(_t * 0.65 + float(slot)) * 0.05, 0.0)
		arm_l.rotation = Vector3(0.14 + breath, 0.14, 0.26)
		fore_l.rotation.x = 0.42
		arm_r.rotation = Vector3(0.46 + breath * 0.5, -0.44, -0.22)
		fore_r.rotation.x = 0.96
	else:
		# Relaxed standby gear-check pose: casual angle, head glancing down/sideways at gear
		torso.rotation = Vector3(0.06 + breath, 0.16 if slot % 2 == 0 else -0.16, 0.02)
		head.rotation = Vector3(0.18, sin(_t * 0.55 + float(slot) * 1.9) * 0.24, -0.05)
		arm_l.rotation = Vector3(0.14 + breath, 0.06, 0.14)
		fore_l.rotation.x = 0.24
		arm_r.rotation = Vector3(0.10 - breath, -0.08, -0.16)
		fore_r.rotation.x = 0.30


func _apply_camera(instant := false, delta := 0.016) -> void:
	var aspect := maxf(size.x / maxf(size.y, 1.0), 1.0)
	var wide_pull := 0.0 if aspect >= 1.55 else 1.25
	var goal_pos := Vector3(0.0, 1.44, 3.80 + wide_pull)
	var goal_target := Vector3(0.0, 0.92, -1.62)
	var goal_fov := 40.0
	if _focus_slot >= 0 and _focus_slot < SLOT_COUNT:
		var bx: float = BAY_X[_focus_slot]
		var bz: float = BAY_Z[_focus_slot]
		# Frame full head-to-toe hazmat suit cleanly to the right of the Suit Locker drawer
		var suit_pull := 0.0 if aspect >= 1.55 else 0.45
		goal_pos = Vector3(bx - 0.64, 1.26, bz + 3.45 + suit_pull)
		goal_target = Vector3(bx - 0.38, 0.94, bz + 0.15)
		goal_fov = 38.0
	if instant:
		_cam_pos = goal_pos
		_cam_target = goal_target
		_cam_fov = goal_fov
	else:
		var k := 1.0 - exp(-6.0 * delta)
		_cam_pos = _cam_pos.lerp(goal_pos, k)
		_cam_target = _cam_target.lerp(goal_target, k)
		_cam_fov = lerpf(_cam_fov, goal_fov, k)
	var sway := Vector3.ZERO
	if not Settings.reduced_flash:
		sway = Vector3(sin(_t * 0.35) * 0.02, cos(_t * 0.28) * 0.01, 0.0)
	_camera.fov = _cam_fov
	_camera.transform = Transform3D(Basis(), _cam_pos + sway).looking_at(_cam_target, Vector3.UP)
	if _key_light:
		var light_goal := Vector3(BAY_X[_focus_slot], 2.5, 0.2) if _focus_slot >= 0 else Vector3(0.0, 2.75, 0.65)
		_key_light.position = light_goal if instant else _key_light.position.lerp(light_goal, 1.0 - exp(-5.0 * delta))


func _update_bay_lights(bay: Dictionary) -> void:
	var beacon_mat := bay.beacon_mat as StandardMaterial3D
	var strip_mat := bay.strip_mat as StandardMaterial3D
	if not bay.occupied:
		beacon_mat.albedo_color = Color("#1e2830")
		beacon_mat.emission = Color("#162028")
		beacon_mat.emission_energy_multiplier = 0.25
		strip_mat.albedo_color = Color("#1c242b")
		strip_mat.emission = Color("#141c22")
		strip_mat.emission_energy_multiplier = 0.15
	elif bay.ready:
		beacon_mat.albedo_color = Color("#42d83a")
		beacon_mat.emission = Color("#4ee838")
		beacon_mat.emission_energy_multiplier = 1.45
		strip_mat.albedo_color = Color("#4ee838")
		strip_mat.emission = Color("#4ee838")
		strip_mat.emission_energy_multiplier = 1.35
	else:
		beacon_mat.albedo_color = Color("#f08a18")
		beacon_mat.emission = Color("#ff8c1a")
		beacon_mat.emission_energy_multiplier = 1.25
		strip_mat.albedo_color = Color("#f08a18")
		strip_mat.emission = Color("#ff8c1a")
		strip_mat.emission_energy_multiplier = 1.05


func _build_bay_world() -> void:
	var root3d := Node3D.new()
	_viewport.add_child(root3d)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#070c12")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#4d697d")
	env.ambient_light_energy = 0.78
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	root3d.add_child(we)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-34, -22, 0)
	fill.light_color = Color("#94d4e6")
	fill.light_energy = 1.05
	fill.shadow_enabled = false
	root3d.add_child(fill)

	_key_light = OmniLight3D.new()
	_key_light.position = Vector3(0.0, 2.75, 0.65)
	_key_light.light_color = Color("#ffcf8a")
	_key_light.light_energy = 3.1
	_key_light.omni_range = 10.5
	_key_light.shadow_enabled = false
	root3d.add_child(_key_light)

	_camera = Camera3D.new()
	_camera.near = 0.1
	_camera.far = 35.0
	root3d.add_child(_camera)

	# --- Decon Bay Room Architecture ---
	var concrete := Color("#19212a")
	var dark_steel := Color("#232b34")
	var olive := Color("#2c3835")
	var trim := Color("#3b4752")
	var amber := Color("#c6862a")

	_box(root3d, Vector3(0, -0.05, -0.3), Vector3(11.0, 0.10, 8.0), Color("#13181e"))
	_box(root3d, Vector3(0, 1.9, -2.95), Vector3(11.0, 4.2, 0.2), concrete)
	_box(root3d, Vector3(-4.6, 1.9, -0.3), Vector3(0.2, 4.2, 8.0), concrete.darkened(0.12))
	_box(root3d, Vector3(4.6, 1.9, -0.3), Vector3(0.2, 4.2, 8.0), concrete.darkened(0.12))
	# Structural wall columns & overhead steel girder
	for px: float in [-3.4, -1.42, 0.0, 1.42, 3.4]:
		_box(root3d, Vector3(px, 1.7, -2.76), Vector3(0.18, 3.4, 0.22), dark_steel)
	_box(root3d, Vector3(0, 3.02, -2.25), Vector3(10.0, 0.26, 0.34), dark_steel)
	# Overhead decon pipes (yellow & cyan-steel)
	_cyl(root3d, Vector3(0, 2.80, -2.55), Vector3(0.09, 9.6, 0.09), trim, Vector3(0, 0, PI * 0.5))
	_cyl(root3d, Vector3(0, 2.64, -2.58), Vector3(0.06, 9.6, 0.06), amber.darkened(0.25), Vector3(0, 0, PI * 0.5))
	# High rear storm-lit clerestory strip
	_glow_box(root3d, Vector3(0, 2.52, -2.84), Vector3(6.8, 0.22, 0.04), Color("#26495c"), 0.85)
	# Floor hazard line running across the front of the squad bays
	for h in 18:
		var col := amber if h % 2 == 0 else Color("#101419")
		_box(root3d, Vector3(-3.2 + h * 0.38, 0.008, -0.52), Vector3(0.36, 0.016, 0.14), col)

	# --- 4 Squad Decon Locker Bays ---
	_bays.clear()
	for i in SLOT_COUNT:
		var bay_root := Node3D.new()
		bay_root.position = Vector3(BAY_X[i], 0.0, BAY_Z[i])
		bay_root.rotation.y = BAY_YAW[i]
		root3d.add_child(bay_root)

		# Grated decon floor pad
		_box(bay_root, Vector3(0, 0.025, 0.22), Vector3(1.12, 0.05, 1.02), Color("#202830"))
		_box(bay_root, Vector3(0, 0.052, 0.22), Vector3(0.96, 0.015, 0.86), Color("#2a333d"))

		# Glowing front floor status strip (unique material per bay)
		var strip_mat := StandardMaterial3D.new()
		strip_mat.albedo_color = Color("#1c242b")
		strip_mat.emission_enabled = true
		strip_mat.emission = Color("#141c22")
		strip_mat.emission_energy_multiplier = 0.15
		var strip := _box(bay_root, Vector3(0, 0.058, 0.66), Vector3(0.92, 0.024, 0.06), Color("#1c242b"))
		strip.material_override = strip_mat

		# Metal Locker Shell behind the survivor (compact height so overhead beacon sits cleanly in frame)
		_box(bay_root, Vector3(0, 1.08, -0.46), Vector3(1.06, 2.16, 0.10), olive)
		_box(bay_root, Vector3(-0.50, 1.08, -0.18), Vector3(0.08, 2.16, 0.62), olive.darkened(0.14))
		_box(bay_root, Vector3(0.50, 1.08, -0.18), Vector3(0.08, 2.16, 0.62), olive.darkened(0.14))
		_box(bay_root, Vector3(0, 2.14, -0.16), Vector3(1.10, 0.10, 0.70), dark_steel)
		# Interior shelf + air bottle
		_box(bay_root, Vector3(0, 1.84, -0.26), Vector3(0.92, 0.04, 0.34), trim)
		_cyl(bay_root, Vector3(-0.26, 1.98, -0.28), Vector3(0.13, 0.22, 0.13), Color("#b4b19b"))

		# Swinging locker door (closed when empty, swings open when occupied)
		var door_hinge := Node3D.new()
		door_hinge.position = Vector3(-0.46, 1.06, 0.12)
		bay_root.add_child(door_hinge)
		_box(door_hinge, Vector3(0.45, 0.0, 0.0), Vector3(0.90, 2.04, 0.05), olive.lightened(0.05))
		_box(door_hinge, Vector3(0.80, 0.04, 0.04), Vector3(0.05, 0.22, 0.04), trim)
		for v in 3:
			_box(door_hinge, Vector3(0.45, 0.56 - v * 0.11, 0.03), Vector3(0.54, 0.04, 0.02), Color("#151c22"))

		# Overhead bay status beacon housing + bright glowing light bar directly above helmet
		_box(bay_root, Vector3(0, 2.25, 0.10), Vector3(0.78, 0.13, 0.18), dark_steel)
		var beacon_mat := StandardMaterial3D.new()
		beacon_mat.albedo_color = Color("#1e2830")
		beacon_mat.emission_enabled = true
		beacon_mat.emission = Color("#162028")
		beacon_mat.emission_energy_multiplier = 0.25
		var beacon := _box(bay_root, Vector3(0, 2.23, 0.19), Vector3(0.66, 0.075, 0.05), Color("#1e2830"))
		beacon.material_override = beacon_mat

		# Survivor mount pivot on the decon pad
		var pivot := Node3D.new()
		pivot.position = Vector3(0.0, 0.06, 0.18)
		pivot.rotation.y = PI
		bay_root.add_child(pivot)

		_bays.append({
			"root": bay_root,
			"door_hinge": door_hinge,
			"model_pivot": pivot,
			"model": null,
			"beacon_mat": beacon_mat,
			"strip_mat": strip_mat,
			"occupied": false,
			"ready": false,
			"local": false,
		})

	if WebMaterials.enabled():
		WebMaterials.apply_tree(root3d)


func _disable_shadows(node: Node) -> void:
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _mat(color: Color, glow := 0.0) -> StandardMaterial3D:
	var key := Vector2i(color.to_rgba32(), int(glow * 100.0))
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.78 if glow <= 0.0 else 0.35
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	_mats[key] = m
	return m


func _box(parent: Node3D, at: Vector3, sz: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh
	mi.position = at
	mi.scale = sz
	mi.rotation = rot
	mi.material_override = _mat(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _glow_box(parent: Node3D, at: Vector3, sz: Vector3, color: Color, energy := 1.4) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh
	mi.position = at
	mi.scale = sz
	mi.material_override = _mat(color, energy)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, at: Vector3, sz: Vector3, color: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _cyl_mesh
	mi.position = at
	mi.scale = sz
	mi.rotation = rot
	mi.material_override = _mat(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
