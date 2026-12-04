class_name GunTurntable
extends Control
## Tiny, on-demand 3D weapon turntable for the Starter Gun Picker.
## Renders the actual 3D firearm model from GunModels / ItemModels inside a
## small own_world_3d SubViewport that ONLY exists while `active` is true, so
## zero GPU / draw-call cost lingers during gameplay.
##
## Web (Compatibility renderer / weak GPUs): uses a smaller render target,
## MSAA_DISABLED, and throttled frame updates (~18 Hz) while keeping the real
## 3D silhouette rotating cleanly.

const DESKTOP_SIZE := Vector2i(204, 128)
const WEB_SIZE := Vector2i(144, 92)
const WEB_STEP := 1.0 / 18.0
const CAMERA_FOV := 30.0

var item_id := ""
var accent := RunTheme.AMBER:
	set(v):
		if accent != v:
			accent = v
			queue_redraw()
var highlighted := false:
	set(v):
		if highlighted != v:
			highlighted = v
			queue_redraw()

var _active := false
var _web := false
var _angle := -0.24
var _web_accum := 0.0
var _vp_container: SubViewportContainer
var _viewport: SubViewport
var _pivot: Node3D
var _camera: Camera3D
var _rim_light: OmniLight3D


func _init(weapon_id := "") -> void:
	item_id = weapon_id
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(204, 128)
	_web = OS.has_feature("web") or WebMaterials.emulate_web_look()


func _ready() -> void:
	set_process(false)


func _exit_tree() -> void:
	_teardown_viewport()


func set_weapon(weapon_id: String) -> void:
	if item_id == weapon_id and _viewport != null:
		return
	item_id = weapon_id
	if _active:
		_teardown_viewport()
		_build_viewport()


## Spin up the tiny SubViewport when the picker opens; free it on close.
func set_active(on: bool) -> void:
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		on = false
	if _active == on:
		return
	_active = on
	if _active:
		_build_viewport()
		set_process(true)
	else:
		set_process(false)
		_teardown_viewport()
	queue_redraw()


func _process(delta: float) -> void:
	if not _active or _pivot == null:
		return
	var speed := 0.0 if Settings.reduced_flash else (0.95 if highlighted else 0.38)
	_angle = fmod(_angle + delta * speed, TAU)
	_pivot.rotation.y = _angle
	if _rim_light:
		_rim_light.light_color = accent
		_rim_light.light_energy = 1.9 if highlighted else 1.0
	if _web and _viewport:
		_web_accum += delta
		if _web_accum >= WEB_STEP:
			_web_accum = 0.0
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()


func _build_viewport() -> void:
	if _viewport != null or item_id.is_empty():
		return
	var vp_size := WEB_SIZE if _web else DESKTOP_SIZE
	_vp_container = SubViewportContainer.new()
	_vp_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp_container.stretch = true
	_vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vp_container)

	_viewport = SubViewport.new()
	_viewport.size = vp_size
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED if _web else Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if _web else SubViewport.UPDATE_ALWAYS
	_vp_container.add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#89a2b8")
	env.ambient_light_energy = 0.95
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-36.0, 32.0, 0.0)
	key.light_color = Color("#fff4df")
	key.light_energy = 1.55
	_viewport.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(22.0, -145.0, 0.0)
	fill.light_color = Color("#6be5ea")
	fill.light_energy = 0.65
	_viewport.add_child(fill)

	if not _web:
		_rim_light = OmniLight3D.new()
		_rim_light.position = Vector3(-0.35, 0.25, 0.45)
		_rim_light.light_color = accent
		_rim_light.light_energy = 1.5
		_rim_light.omni_range = 2.4
		_viewport.add_child(_rim_light)

	_pivot = Node3D.new()
	_viewport.add_child(_pivot)

	var holder := Node3D.new()
	_pivot.add_child(holder)

	var model := ItemCatalog.model(item_id, false)
	if model == null:
		model = ItemCatalog.model(item_id, true)
	var camera_distance := 1.40
	if model:
		# Rotate so the gun's side profile (-Z barrel) faces across the viewport X axis.
		model.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		holder.add_child(model)
		_disable_shadows(model)
		var bounds := _compute_bounds(holder)
		var center := bounds.get_center()
		var extent := bounds.size
		# Fit aspect-aware (turntable viewport is ~1.6:1 wide): long guns fill the
		# width heroically while taller items stay cleanly inside vertical bounds.
		var fit_dim := maxf(maxf(extent.x, extent.z), maxf(extent.y * 1.55, 0.12))
		var norm := 1.08 / fit_dim
		model.position = -center * norm
		model.scale *= norm
		# Slight heroic tilt so top rail, sights and barrel all read clearly.
		holder.rotation_degrees = Vector3(7.0, 0.0, -4.0)
		camera_distance = _fit_orbit(bounds, norm, holder.basis, vp_size)
		if WebMaterials.enabled():
			WebMaterials.apply_tree(model)

	_pivot.rotation.y = _angle

	_camera = Camera3D.new()
	_camera.fov = CAMERA_FOV
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.near = 0.05
	_camera.far = 12.0
	_camera.position.z = camera_distance
	_viewport.add_child(_camera)


func _fit_orbit(bounds: AABB, normalization: float, tilt: Basis, viewport_size: Vector2i) -> float:
	var aspect := float(viewport_size.x) / float(viewport_size.y)
	var vertical_tan := tan(deg_to_rad(CAMERA_FOV) * 0.5) * 0.88
	var horizontal_sin := sin(atan(vertical_tan * aspect))
	var center := bounds.get_center()
	var distance := 1.40
	for i in 8:
		var point := tilt * ((bounds.get_endpoint(i) - center) * normalization)
		var sweep_radius := Vector2(point.x, point.z).length()
		# Rotation preserves height. The near side of the sweep sets the
		# vertical fit, and the tangent to the sweep sets the horizontal fit.
		distance = maxf(distance, sweep_radius + absf(point.y) / vertical_tan)
		distance = maxf(distance, sweep_radius / horizontal_sin)
	return distance


func _teardown_viewport() -> void:
	if is_instance_valid(_vp_container):
		_vp_container.queue_free()
	_vp_container = null
	_viewport = null
	_pivot = null
	_camera = null
	_rim_light = null


func _disable_shadows(root: Node) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _compute_bounds(root: Node3D) -> AABB:
	var has_any := false
	var acc := AABB()
	var inv_root := root.transform.affine_inverse()
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		var local_aabb := mi.mesh.get_aabb()
		var rel := _relative_transform(root, mi)
		var world_box := _transform_aabb(inv_root * rel, local_aabb)
		if not has_any:
			acc = world_box
			has_any = true
		else:
			acc = acc.merge(world_box)
	return acc if has_any else AABB(Vector3(-0.2, -0.1, -0.2), Vector3(0.4, 0.2, 0.4))


func _relative_transform(ancestor: Node3D, node: Node3D) -> Transform3D:
	var xform := node.transform
	var cur := node.get_parent()
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xform = (cur as Node3D).transform * xform
		cur = cur.get_parent()
	return xform


func _transform_aabb(t: Transform3D, box: AABB) -> AABB:
	var pts := [
		Vector3(box.position.x, box.position.y, box.position.z),
		Vector3(box.end.x, box.position.y, box.position.z),
		Vector3(box.position.x, box.end.y, box.position.z),
		Vector3(box.end.x, box.end.y, box.position.z),
		Vector3(box.position.x, box.position.y, box.end.z),
		Vector3(box.end.x, box.position.y, box.end.z),
		Vector3(box.position.x, box.end.y, box.end.z),
		Vector3(box.end.x, box.end.y, box.end.z),
	]
	var out := AABB(t * pts[0], Vector3.ZERO)
	for i in range(1, pts.size()):
		out = out.expand(t * pts[i])
	return out


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 8.0:
		return
	var rect := Rect2(Vector2.ZERO, size)
	# Recessed dark optical viewer well.
	draw_rect(rect, Color(0.016, 0.028, 0.038, 0.88))

	# Subtle technical calibration crossgrid.
	var grid_col := Color(accent.r, accent.g, accent.b, 0.11 if highlighted else 0.06)
	for gx in range(1, 6):
		var x := w * float(gx) / 6.0
		draw_line(Vector2(x, 2.0), Vector2(x, h - 2.0), grid_col, 1.0)
	for gy in range(1, 4):
		var y := h * float(gy) / 4.0
		draw_line(Vector2(2.0, y), Vector2(w - 2.0, y), grid_col, 1.0)

	# Elliptical turntable stage ring beneath the 3D gun.
	var stage_center := Vector2(w * 0.5, h * 0.82)
	var ring_rx := w * 0.36
	var ring_ry := h * 0.11
	draw_set_transform(stage_center, 0.0, Vector2(1.0, ring_ry / maxf(ring_rx, 1.0)))
	draw_circle(Vector2.ZERO, ring_rx, Color(accent.r, accent.g, accent.b, 0.11 if highlighted else 0.05))
	draw_arc(Vector2.ZERO, ring_rx, 0.0, TAU, 32, Color(accent, 0.55 if highlighted else 0.24), 1.6)
	draw_arc(Vector2.ZERO, ring_rx * 0.62, 0.0, TAU, 24, Color(accent, 0.25 if highlighted else 0.12), 1.0)
	draw_set_transform(Vector2.ZERO)

	# Azimuth degree ticks along the bottom edge (shifts with turntable spin!).
	var tick_y := h - 6.0
	var deg_offset := fmod(_angle / TAU, 1.0) * 28.0
	for i in range(-1, 10):
		var tx := 14.0 + float(i) * 20.0 - fmod(deg_offset, 20.0)
		if tx > 8.0 and tx < w - 8.0:
			var tall := (i % 2) == 0
			draw_line(Vector2(tx, tick_y), Vector2(tx, tick_y - (4.5 if tall else 2.5)),
				Color(accent, 0.42 if highlighted else 0.20), 1.0)

	# Subtle corner framing brackets inside the optical well.
	var c := 8.0
	var b := Color(accent, 0.72 if highlighted else 0.30)
	draw_line(Vector2(2, 2), Vector2(2 + c, 2), b, 1.5)
	draw_line(Vector2(2, 2), Vector2(2, 2 + c), b, 1.5)
	draw_line(Vector2(w - 2, 2), Vector2(w - 2 - c, 2), b, 1.5)
	draw_line(Vector2(w - 2, 2), Vector2(w - 2, 2 + c), b, 1.5)
	draw_line(Vector2(2, h - 2), Vector2(2 + c, h - 2), b, 1.5)
	draw_line(Vector2(2, h - 2), Vector2(2, h - 2 - c), b, 1.5)
	draw_line(Vector2(w - 2, h - 2), Vector2(w - 2 - c, h - 2), b, 1.5)
	draw_line(Vector2(w - 2, h - 2), Vector2(w - 2, h - 2 - c), b, 1.5)
