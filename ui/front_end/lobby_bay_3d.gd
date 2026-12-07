class_name LobbyBay3D
extends SubViewportContainer
## 3D Decon Bay 04 — 4-Locker Squad Ready-Room for the Cloud Play Lobby.

const SurvivorModel := preload("res://player/player_model.gd")
const SLOT_COUNT := 4
const BAY_X: PackedFloat32Array = [-1.74, -0.58, 0.58, 1.74]
const BAY_Z: PackedFloat32Array = [-1.42, -1.72, -1.72, -1.42]
const BAY_YAW: PackedFloat32Array = [0.18, 0.06, -0.06, -0.18]
const _CONCRETE := Color(0.098, 0.129, 0.165)
const _DARK_STEEL := Color(0.137, 0.169, 0.204)
const _OLIVE := Color(0.173, 0.220, 0.208)
const _TRIM := Color(0.231, 0.278, 0.322)
const _AMBER_PAINT := Color(0.776, 0.525, 0.165)

class _Bay extends RefCounted:
	var door_hinge: Node3D
	var model_pivot: Node3D
	var model: SurvivorModel
	var beacon_mat: StandardMaterial3D
	var strip_mat: StandardMaterial3D
	var occupied := false
	var ready := false
	var local := false

var _kit := SceneMeshKit.new()
var _viewport: SubViewport
var _camera: Camera3D
var _key_light: OmniLight3D
var _bays: Array[_Bay] = []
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
	process_priority = 10
	if RunTheme.is_server_only():
		set_process(false)
		return
	_viewport = SceneMeshKit.make_viewport(self, Vector2i(960, 720))
	_build_bay_world()
	_apply_camera(true)


func update_squad(slots: Array[Dictionary]) -> void:
	if _bays.is_empty():
		return
	for i: int in SLOT_COUNT:
		var bay := _bays[i]
		var info: Variant = slots[i] if i < slots.size() else null
		bay.occupied = info != null and info.has("occupied") and bool(info["occupied"])
		bay.ready = info != null and info.has("ready") and bool(info["ready"])
		bay.local = info != null and info.has("local") and bool(info["local"])
		if bay.local:
			_local_slot = i
		if bay.occupied:
			var col := Cosmetics.color(int(info["color"]) if info.has("color") else i)
			var skin_idx := int(info["skin"]) if info.has("skin") else 0
			if bay.model == null:
				bay.model = SurvivorModel.new()
				bay.model.suit_color = col
				bay.model.skin = Cosmetics.wrap_skin(skin_idx)
				bay.model_pivot.add_child(bay.model)
			else:
				bay.model.visible = true
				bay.model.set_look(col, skin_idx)
			SceneMeshKit.disable_shadows(bay.model)
		elif bay.model != null:
			bay.model.visible = false
		_update_bay_lights(bay)


func set_suit_focus(enabled: bool, slot_idx := -1) -> void:
	if enabled:
		_focus_slot = slot_idx if slot_idx >= 0 and slot_idx < SLOT_COUNT else _local_slot
	else:
		_focus_slot = -1
		_local_spin = 0.0


func spin_focused(delta_rad: float) -> void:
	_local_spin += delta_rad


func get_bay_screen_uv(slot_idx: int, world_y := 0.02) -> Vector2:
	if _camera == null or slot_idx < 0 or slot_idx >= SLOT_COUNT:
		return Vector2((float(slot_idx) + 0.5) / float(SLOT_COUNT), 0.55)
	var world_pt := Vector3(BAY_X[slot_idx], world_y, BAY_Z[slot_idx] + 0.34)
	if _camera.is_position_behind(world_pt):
		return Vector2(-1.0, -1.0)
	var vs := Vector2(_viewport.size)
	if vs.x <= 1.0 or vs.y <= 1.0:
		return Vector2(0.5, 0.55)
	return _camera.unproject_position(world_pt) / vs


func _process(delta: float) -> void:
	if _camera == null:
		return
	_t += delta
	_apply_camera(false, delta)
	var k := 1.0 - exp(-7.5 * delta)
	for i: int in _bays.size():
		var bay := _bays[i]
		bay.door_hinge.rotation.y = lerpf(bay.door_hinge.rotation.y, -1.85 if bay.occupied else 0.0, k)
		bay.model_pivot.position.z = lerpf(bay.model_pivot.position.z, 0.34 if bay.ready else 0.16, k)
		var yaw := PI + (0.0 if bay.ready else (0.20 if i % 2 == 0 else -0.20))
		if _focus_slot == i:
			if not Settings.reduced_flash:
				_local_spin += delta * 0.45
			yaw = PI + _local_spin
		bay.model_pivot.rotation.y = lerp_angle(bay.model_pivot.rotation.y, yaw, k)
		if bay.model != null and bay.model.visible:
			_apply_ready_pose(bay.model, bay.ready, i)
		if bay.occupied and not bay.ready and not Settings.reduced_flash:
			bay.beacon_mat.emission_energy_multiplier = 1.25 + 0.45 * sin(_t * 3.4 + float(i))


func _apply_ready_pose(model: SurvivorModel, ready: bool, slot: int) -> void:
	if model._hips == null or model._torso == null or model._head == null or model._arms.size() < 2:
		return
	var b := sin(_t * 2.2 + float(slot) * 1.3) * 0.025
	if ready:
		model._torso.rotation = Vector3(-0.03 + b * 0.4, 0.0, 0.0)
		model._head.rotation = Vector3(-0.05, sin(_t * 0.65 + float(slot)) * 0.05, 0.0)
		model._arms[0].rotation = Vector3(0.14 + b, 0.14, 0.26)
		model._forearms[0].rotation.x = 0.42
		model._arms[1].rotation = Vector3(0.46 + b * 0.5, -0.44, -0.22)
		model._forearms[1].rotation.x = 0.96
	else:
		model._torso.rotation = Vector3(0.06 + b, 0.16 if slot % 2 == 0 else -0.16, 0.02)
		model._head.rotation = Vector3(0.18, sin(_t * 0.55 + float(slot) * 1.9) * 0.24, -0.05)
		model._arms[0].rotation = Vector3(0.14 + b, 0.06, 0.14)
		model._forearms[0].rotation.x = 0.24
		model._arms[1].rotation = Vector3(0.10 - b, -0.08, -0.16)
		model._forearms[1].rotation.x = 0.30


func _apply_camera(instant := false, delta := 0.016) -> void:
	var wide := maxf(size.x / maxf(size.y, 1.0), 1.0) >= 1.55
	var gp := Vector3(0.0, 1.44, 3.80 if wide else 5.05)
	var gt := Vector3(0.0, 0.92, -1.62)
	var gf := 40.0
	if _focus_slot >= 0 and _focus_slot < SLOT_COUNT:
		var bx := BAY_X[_focus_slot]
		var bz := BAY_Z[_focus_slot]
		gp = Vector3(bx - 0.64, 1.26, bz + (3.45 if wide else 3.90))
		gt = Vector3(bx - 0.38, 0.94, bz + 0.15)
		gf = 38.0
	var k := 1.0 if instant else (1.0 - exp(-6.0 * delta))
	_cam_pos = _cam_pos.lerp(gp, k)
	_cam_target = _cam_target.lerp(gt, k)
	_cam_fov = lerpf(_cam_fov, gf, k)
	var sway := Vector3.ZERO if Settings.reduced_flash else Vector3(sin(_t * 0.35) * 0.02, cos(_t * 0.28) * 0.01, 0.0)
	_camera.fov = _cam_fov
	_camera.transform = Transform3D(Basis(), _cam_pos + sway).looking_at(_cam_target, Vector3.UP)
	if _key_light:
		var lg := Vector3(BAY_X[_focus_slot], 2.5, 0.2) if _focus_slot >= 0 else Vector3(0.0, 2.75, 0.65)
		_key_light.position = lg if instant else _key_light.position.lerp(lg, 1.0 - exp(-5.0 * delta))


func _update_bay_lights(bay: _Bay) -> void:
	var c := Color(0.118, 0.157, 0.188) if not bay.occupied else (Color(0.259, 0.847, 0.227) if bay.ready else Color(0.941, 0.541, 0.094))
	var em := Color(0.086, 0.125, 0.157) if not bay.occupied else (Color(0.306, 0.910, 0.220) if bay.ready else Color(1.0, 0.549, 0.102))
	var be := 0.25 if not bay.occupied else (1.45 if bay.ready else 1.25)
	var se := 0.15 if not bay.occupied else (1.35 if bay.ready else 1.05)
	bay.beacon_mat.albedo_color = c
	bay.beacon_mat.emission = em
	bay.beacon_mat.emission_energy_multiplier = be
	bay.strip_mat.albedo_color = c
	bay.strip_mat.emission = em
	bay.strip_mat.emission_energy_multiplier = se


func _build_bay_world() -> void:
	var r := Node3D.new()
	_viewport.add_child(r)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = FrontEndTheme.INK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.302, 0.412, 0.490)
	env.ambient_light_energy = 0.78
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	r.add_child(we)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-34, -22, 0)
	fill.light_color = Color(0.580, 0.831, 0.902)
	fill.light_energy = 1.05
	r.add_child(fill)
	_key_light = OmniLight3D.new()
	_key_light.position = Vector3(0.0, 2.75, 0.65)
	_key_light.light_color = Color(1.0, 0.812, 0.541)
	_key_light.light_energy = 3.1
	_key_light.omni_range = 10.5
	r.add_child(_key_light)
	_camera = Camera3D.new()
	_camera.near = 0.1
	_camera.far = 35.0
	r.add_child(_camera)
	_build_room_shell(r)
	_bays.clear()
	for i: int in SLOT_COUNT:
		_bays.append(_build_locker_bay(r, i))
	if WebMaterials.enabled():
		WebMaterials.apply_tree(r)


func _build_room_shell(r: Node3D) -> void:
	_kit.box(r, Vector3(0, -0.05, -0.3), Vector3(11.0, 0.10, 8.0), Color(0.075, 0.094, 0.118))
	_kit.box(r, Vector3(0, 1.9, -2.95), Vector3(11.0, 4.2, 0.2), _CONCRETE)
	_kit.box(r, Vector3(-4.6, 1.9, -0.3), Vector3(0.2, 4.2, 8.0), _CONCRETE.darkened(0.12))
	_kit.box(r, Vector3(4.6, 1.9, -0.3), Vector3(0.2, 4.2, 8.0), _CONCRETE.darkened(0.12))
	for px: float in [-3.4, -1.42, 0.0, 1.42, 3.4]:
		_kit.box(r, Vector3(px, 1.7, -2.76), Vector3(0.18, 3.4, 0.22), _DARK_STEEL)
	_kit.box(r, Vector3(0, 3.02, -2.25), Vector3(10.0, 0.26, 0.34), _DARK_STEEL)
	_kit.cyl(r, Vector3(0, 2.80, -2.55), Vector3(0.09, 9.6, 0.09), _TRIM, Vector3(0, 0, PI * 0.5))
	_kit.cyl(r, Vector3(0, 2.64, -2.58), Vector3(0.06, 9.6, 0.06), _AMBER_PAINT.darkened(0.25), Vector3(0, 0, PI * 0.5))
	_kit.box(r, Vector3(0, 2.52, -2.84), Vector3(6.8, 0.22, 0.04), Color(0.149, 0.286, 0.361), Vector3.ZERO, 0.85)
	for h: int in 18:
		_kit.box(r, Vector3(-3.2 + float(h) * 0.38, 0.008, -0.52), Vector3(0.36, 0.016, 0.14),
			_AMBER_PAINT if h % 2 == 0 else Color(0.063, 0.078, 0.098))


func _build_locker_bay(r: Node3D, i: int) -> _Bay:
	var br := Node3D.new()
	br.position = Vector3(BAY_X[i], 0.0, BAY_Z[i])
	br.rotation.y = BAY_YAW[i]
	r.add_child(br)
	_kit.box(br, Vector3(0, 0.025, 0.22), Vector3(1.12, 0.05, 1.02), Color(0.125, 0.157, 0.188))
	_kit.box(br, Vector3(0, 0.052, 0.22), Vector3(0.96, 0.015, 0.86), Color(0.165, 0.200, 0.239))
	var strip_mat := _emissive_mat()
	_kit.box(br, Vector3(0, 0.058, 0.66), Vector3(0.92, 0.024, 0.06), Color(0.11, 0.14, 0.17)).material_override = strip_mat
	_kit.box(br, Vector3(0, 1.08, -0.46), Vector3(1.06, 2.16, 0.10), _OLIVE)
	_kit.box(br, Vector3(-0.50, 1.08, -0.18), Vector3(0.08, 2.16, 0.62), _OLIVE.darkened(0.14))
	_kit.box(br, Vector3(0.50, 1.08, -0.18), Vector3(0.08, 2.16, 0.62), _OLIVE.darkened(0.14))
	_kit.box(br, Vector3(0, 2.14, -0.16), Vector3(1.10, 0.10, 0.70), _DARK_STEEL)
	_kit.box(br, Vector3(0, 1.84, -0.26), Vector3(0.92, 0.04, 0.34), _TRIM)
	_kit.cyl(br, Vector3(-0.26, 1.98, -0.28), Vector3(0.13, 0.22, 0.13), Color(0.706, 0.694, 0.608))
	var hinge := Node3D.new()
	hinge.position = Vector3(-0.46, 1.06, 0.12)
	br.add_child(hinge)
	_kit.box(hinge, Vector3(0.45, 0.0, 0.0), Vector3(0.90, 2.04, 0.05), _OLIVE.lightened(0.05))
	_kit.box(hinge, Vector3(0.80, 0.04, 0.04), Vector3(0.05, 0.22, 0.04), _TRIM)
	for v: int in 3:
		_kit.box(hinge, Vector3(0.45, 0.56 - float(v) * 0.11, 0.03), Vector3(0.54, 0.04, 0.02), Color(0.082, 0.110, 0.133))
	_kit.box(br, Vector3(0, 2.25, 0.10), Vector3(0.78, 0.13, 0.18), _DARK_STEEL)
	var beacon_mat := _emissive_mat()
	_kit.box(br, Vector3(0, 2.23, 0.19), Vector3(0.66, 0.075, 0.05), Color(0.12, 0.16, 0.19)).material_override = beacon_mat
	var pivot := Node3D.new()
	pivot.position = Vector3(0.0, 0.06, 0.18)
	pivot.rotation.y = PI
	br.add_child(pivot)
	var bay := _Bay.new()
	bay.door_hinge = hinge
	bay.model_pivot = pivot
	bay.beacon_mat = beacon_mat
	bay.strip_mat = strip_mat
	_update_bay_lights(bay)
	return bay


static func _emissive_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.emission_enabled = true
	return m
