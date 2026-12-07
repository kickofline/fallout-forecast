class_name WeaponViewmodel
extends RefCounted
## Pure-local 1P/3P viewmodel presenter: ADS, FOV, recoil, moving parts, casings, throw arc.

const ItemPoseScript := preload("res://weapons/item_pose.gd")
const SIGHTS: Dictionary[String, Vector3] = {
	"spray_rifle": Vector3(0, 0.06, -0.016), "pump_shotgun": Vector3(0, 0.034, -0.445),
	"service_revolver": Vector3(0, 0.044, -0.12), "lucky_penny_revolver": Vector3(0, 0.044, -0.12),
	"hunting_rifle": Vector3(0, 0.065, 0.044), "rock_salt": Vector3(0, 0.039, -0.333),
}
const MUZZLES: Dictionary[String, Vector3] = {
	"spray_rifle": Vector3(0, 0, -0.455), "pump_shotgun": Vector3(0, 0.014, -0.465),
	"service_revolver": Vector3(0, 0.02, -0.14), "lucky_penny_revolver": Vector3(0, 0.02, -0.14),
	"leaky_nailgun": Vector3(0, -0.01, -0.25), "boombox_launcher": Vector3(0, 0.085, -0.2),
}
static var _casing_mesh: BoxMesh

var model: Node3D
var remote_view: Node3D
var aim: float = 0.0
var recoil: float = 0.0
var visual_heat: float = 0.0
var kick: float = 0.0
var cam_kick: Vector2 = Vector2.ZERO
var fov: Vector2 = Vector2(75.0, 0.0)
var equip_left: float = 0.0
var gesture: Vector2 = Vector2(0.0, 0.3)
var harpoon_left: float = 0.0
var remote_reload: Vector2 = Vector2(0.0, 1.0)
var _bob: float = 0.0
var _model_serial: int = -1
var _sight: Vector3 = Vector3.INF
var _base_scale: Vector3 = Vector3.ONE
var _pose: ItemPoseScript = ItemPoseScript.new()
var _arc: MeshInstance3D
var _preview_tick: float = 0.0

func sighted() -> bool:
	return _sight != Vector3.INF and aim > 0.85

func consumable_progress(data: WeaponData, active: bool) -> float:
	return 1.0 - gesture.x / gesture.y if gesture.x > 0.0 and data != null and data.kind == WeaponData.Kind.USE and active else 0.0

func start_gesture(equipped_id: String, id: String) -> void:
	if equipped_id == id:
		var d: float = clampf(ItemCatalog.definition(id).weapon.fire_interval, 0.12, 0.5)
		gesture = Vector2(d, d)

func mark_model_switch(serial: int) -> void:
	if _model_serial != serial:
		_model_serial = serial
		harpoon_left = 0.0
		equip_left = 1.0
		aim = 0.0

func muzzle_position(holder: WeaponHolder, id: String, data: WeaponData) -> Vector3:
	if model == null:
		return holder.camera.global_position
	return model.global_transform * (ItemModels.muzzle(id) if ItemModels.has(id) else (MUZZLES[id] if MUZZLES.has(id) else data.muzzle))

func apply_equip(holder: WeaponHolder, previous: String, id: String, tier: int, upgraded: bool) -> void:
	if upgraded and holder.player.is_multiplayer_authority():
		equip_left = maxf(equip_left, 0.55)
		kick = maxf(kick, 0.65)
		cam_kick.x = minf(cam_kick.x + deg_to_rad(1.4), deg_to_rad(5.0))
		Juice.popup(ItemCatalog.tier_name(id, tier), ItemCatalog.tier_color(id, tier))
	_retire_models(previous)
	_sight = SIGHTS[id] if SIGHTS.has(id) else Vector3.INF
	if ItemCatalog.definition(id) == null or holder.player.thin_input != null:
		return
	if holder.player.is_multiplayer_authority():
		model = ItemCatalog.model(id)
		holder.add_child(model)
		_pose.bind(model, id)
		_base_scale = model.scale
		for mesh: Node in ([model] if model is GeometryInstance3D else []) + model.find_children("*", "MeshInstance3D", true, false):
			(mesh as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif holder.player.is_node_ready():
		_mount_remote(holder, id)
	else:
		holder.player.ready.connect(_mount_remote.bind(holder, id), CONNECT_ONE_SHOT)

func _retire_models(previous: String) -> void:
	if model != null:
		var out: Node3D = model
		if gesture.x > 0.0 and (ItemCatalog.STACKS.has(previous) or previous == "flare_launcher"):
			if previous == "flare_launcher":
				_pose.show_rounds(0)
			var tw: Tween = out.create_tween()
			tw.tween_property(out, "rotation:x", out.rotation.x + 0.30, 0.07)
			tw.tween_property(out, "position:y", out.position.y - 0.24, 0.14)
			tw.tween_callback(out.queue_free)
		else:
			out.queue_free()
		gesture.x = 0.0
		model = null
	if remote_view != null:
		remote_view.queue_free()
		remote_view = null

func _mount_remote(holder: WeaponHolder, id: String) -> void:
	var mount: Node3D = holder.player.get_node_or_null("BodyModel/WeaponMount") as Node3D
	if id != holder.equipped_id or remote_view != null or mount == null:
		return
	equip_left = 1.0
	remote_view = ItemCatalog.model(id)
	remote_view.scale *= 1.6
	remote_view.position = -(remote_view.basis * _pose.RIGHT_GRIP)
	mount.add_child(remote_view)

func on_shot_motion(holder: WeaponHolder, id: String, data: WeaponData, ads: bool, interval: float) -> void:
	var mech: WeaponData.Mechanic = data.mechanic_kind()
	kick = 1.0
	visual_heat = minf(1.0, visual_heat + 0.24)
	recoil = minf(recoil + (0.28 if data.pellets > 1 or mech == WeaponData.Mechanic.REEL else 0.10), 0.55)
	harpoon_left = ShotFX.HARPOON_DURATION if mech == WeaponData.Mechanic.REEL and holder.equipped_id == id else harpoon_left
	cam_kick.x = minf(cam_kick.x + deg_to_rad(data.recoil_degrees) * ((0.50 if GameManager.has_player_mutation("hyper_focus") else 0.65) if ads else 1.0), deg_to_rad(5.0))
	_shot_juice(holder, id, data, mech)
	holder.fired.emit(data)
	if id == "pump_shotgun":
		holder.get_tree().create_timer(interval * 0.2).timeout.connect(func() -> void:
			if holder.equipped_id == id:
				Sound.play("shotgun_pump", -11.0))

func _shot_juice(holder: WeaponHolder, id: String, data: WeaponData, mech: WeaponData.Mechanic) -> void:
	if mech == WeaponData.Mechanic.REEL:
		cam_kick.y += deg_to_rad(1.65)
		Juice.shake(0.36)
		return
	if data.kind != WeaponData.Kind.HITSCAN or model == null or OS.has_feature("web") or not (mech in [WeaponData.Mechanic.NONE, WeaponData.Mechanic.PIN, WeaponData.Mechanic.HUNT, WeaponData.Mechanic.SALT]):
		return
	var big: bool = data.pellets > 1
	cam_kick.y += deg_to_rad(randf_range(1.2, 2.2) if big else randf_range(0.2, 0.5)) * (1.0 if randf() < 0.5 else -1.0)
	Juice.shake(0.28 if big else 0.05)
	ShotFX.puff(holder.player.get_parent(), muzzle_position(holder, id, data) - holder.camera.global_basis.z * 0.35 + Vector3.UP * 0.03, Color(0.75, 0.75, 0.72, 0.16), 0.04 if big else 0.022, 0.45)
	if _casing_mesh == null:
		_casing_mesh = BoxMesh.new()
		_casing_mesh.size = Vector3(0.012, 0.012, 0.03)
	var c: MeshInstance3D = MeshInstance3D.new()
	c.mesh = _casing_mesh
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.loot.add_child(c)
	c.global_position = model.global_transform * Vector3(0.03, 0.03, -0.05)
	var land: Vector3 = holder.player.global_position + holder.camera.global_basis.x * randf_range(0.5, 0.9) + Vector3.UP * 0.02
	var tw: Tween = c.create_tween()
	tw.tween_property(c, "global_position", c.global_position + holder.camera.global_basis.x * 0.25 + Vector3.UP * 0.22, 0.12)
	tw.tween_property(c, "global_position", land, 0.28)
	tw.tween_callback(func() -> void: Sound.play_at("casing_%d" % randi_range(0, 2), land, -20.0, randf_range(0.9, 1.15)))
	tw.tween_interval(2.0)
	tw.tween_callback(c.queue_free)

func tick_remote(delta: float, equipped_id: String, host_left: float, host_total: float) -> void:
	gesture.x = maxf(0.0, gesture.x - delta)
	harpoon_left = maxf(0.0, harpoon_left - delta)
	remote_reload.x = maxf(0.0, remote_reload.x - delta)
	if remote_view == null:
		return
	equip_left = move_toward(equip_left, 0.0, delta * 4.0)
	var left: float = host_left if Net.is_host() else remote_reload.x
	var total: float = host_total if Net.is_host() else remote_reload.y
	remote_view.rotation_degrees = _pose.gesture_angles(str(_pose.PROFILES[equipped_id][0])) * sin(PI * gesture.x / gesture.y) + Vector3(-24.0 * equip_left, 0.0, -38.0 * sin(PI * clampf(left / maxf(total, 0.01), 0.0, 1.0)) if left > 0.0 else 0.0)
	remote_view.position = -(remote_view.basis * _pose.RIGHT_GRIP)

func tick_aim(holder: WeaponHolder, delta: float, data: WeaponData, reload_left: float, pad: bool) -> bool:
	var thin: bool = holder.player.thin_input != null
	if data == null or (model == null and not thin):
		holder.player.aiming = false if thin else holder.player.aiming
		return false
	var aiming: bool = holder.can_act() and reload_left <= 0.0 and not InventoryMenu.is_open() and (thin or TouchInput.combat_pointer_active() or pad) and holder.player.action_pressed("aim")
	if holder.player.is_multiplayer_authority():
		holder.player.aiming = aiming
	aim = lerpf(aim, 1.0 if aiming else 0.0, 1.0 - exp(-14.0 * delta))
	return not thin

func tick_local(holder: WeaponHolder, delta: float, data: WeaponData, raise_frac: float, cooldown: float, interval: float, reload_left: float, reload_total: float, charge_prog: float, pad: bool) -> void:
	gesture.x = maxf(0.0, gesture.x - delta)
	harpoon_left = maxf(0.0, harpoon_left - delta)
	cam_kick = Vector2(move_toward(cam_kick.x, 0.0, delta * deg_to_rad(8.0)), move_toward(cam_kick.y, 0.0, delta * deg_to_rad(20.0)))
	holder.camera.rotation.x = cam_kick.x
	holder.camera.rotation.z = cam_kick.y
	recoil = move_toward(recoil, 0.0, delta * 2.8)
	kick = move_toward(kick, 0.0, delta * 6.0)
	visual_heat = move_toward(visual_heat, 0.0, delta * 1.6)
	if tick_aim(holder, delta, data, reload_left, pad):
		_animate_model(holder, delta, data, raise_frac, cooldown, interval, reload_left, reload_total, charge_prog)
	_update_throw_preview(holder, delta, data)

func _animate_model(holder: WeaponHolder, delta: float, data: WeaponData, raise_frac: float, cooldown: float, interval: float, reload_left: float, reload_total: float, charge_prog: float) -> void:
	fov.y = lerpf(fov.y, 6.0 if holder.player.is_sprinting else 0.0, 1.0 - exp(-6.0 * delta))
	holder.camera.fov = lerpf(fov.x + fov.y, data.ads_fov, aim)
	var speed: float = Vector2(holder.player.velocity.x, holder.player.velocity.z).length()
	_bob += delta * speed * 1.6
	equip_left = move_toward(equip_left, 0.0, delta * 4.0)
	var t: float = clampf(1.0 - reload_left / maxf(reload_total, 0.01), 0.0, 1.0) if reload_left > 0.0 else 0.0
	var s: float = sin(minf(t / 0.75, 1.0) * PI)
	var r: Vector3 = Vector3.ZERO if reload_left <= 0.0 else (Vector3(0.35, 28.0, sin(t * PI) * 0.05) if data.shell_reload else (Vector3(1.25 * sin(minf(t / 0.8, 1.0) * PI * 0.5) * (1.0 if t < 0.85 else (1.0 - t) / 0.15), 0.0, 0.0) if data.kind == WeaponData.Kind.FLARE else (Vector3(0.42 * sin(PI * t), 15.0 * sin(PI * t), 0.0) if data.mechanic_kind() == WeaponData.Mechanic.REEL else Vector3(s * 0.8, -32.0 * s, sin((t - 0.8) / 0.2 * PI) * 0.07 if t > 0.8 else 0.0))))
	var ads_pos: Vector3 = Vector3(0.0, -0.12, data.view_position.z - 0.08) if _sight == Vector3.INF else Vector3(0.0, 0.0, -data.ads_eye_relief) - Basis.from_euler(data.view_rotation_degrees * PI / 180.0).scaled(Vector3.ONE * data.view_scale) * _sight
	model.position = data.view_position.lerp(ads_pos, aim) + Vector3(sin(_bob) * 0.012, absf(cos(_bob)) * 0.014, 0.0) * (minf(speed, 6.0) / 6.0) * (1.0 - aim * 0.85) + Vector3(0.0, -0.12 * r.x - 0.35 * equip_left - 0.06 * raise_frac, 0.08 * kick + r.z)
	model.rotation_degrees = data.view_rotation_degrees + Vector3(6.0 * kick + recoil * 8.0 - 35.0 * r.x - 14.0 * raise_frac, 12.0 * raise_frac, sin(_bob) * kick * 1.5 + r.y) + _pose.equip_angles() * equip_left
	model.scale = _base_scale * data.view_scale
	_animate_parts(holder, delta, data, cooldown, interval, reload_left, t, r.x)
	_pose.pose(model, t, sin(PI * gesture.x / gesture.y), charge_prog, delta)

func _animate_parts(holder: WeaponHolder, delta: float, data: WeaponData, cooldown: float, interval: float, reload_left: float, prog: float, dip: float) -> void:
	var pump: Node3D = model.get_node_or_null("Pump") as Node3D
	if pump != null:
		pump.position.z = 0.055 * sin(clampf((1.0 - clampf(cooldown / maxf(interval, 0.01), 0.0, 1.0) - 0.15) / 0.6, 0.0, 1.0) * PI)
	var barrel: Node3D = model.get_node_or_null("Barrel") as Node3D
	if barrel != null and data.kind == WeaponData.Kind.FLARE:
		barrel.rotation.x = -deg_to_rad(42.0) * clampf(dip / 1.25, 0.0, 1.0)
	if data.mechanic_kind() == WeaponData.Mechanic.REEL:
		var spear: Node3D = model.get_node("Harpoon") as Node3D
		var loaded: bool = holder.selected() != null and holder.selected().count > 0 and harpoon_left <= 0.0
		spear.visible = loaded or prog > 0.65
		spear.position.z = -0.17 + (0.24 * (1.0 - smoothstep(0.65, 1.0, prog)) if not loaded else 0.0)
		(model.get_node("Spool") as Node3D).rotate_x((-38.0 if harpoon_left > ShotFX.HARPOON_HOLD + ShotFX.HARPOON_REEL else (31.0 if harpoon_left > 0.0 and harpoon_left <= ShotFX.HARPOON_REEL else (8.0 if reload_left > 0.0 else 0.0))) * delta)
	if holder.equipped_id == "flare_launcher":
		_pose.show_rounds(holder.active_count())

func _update_throw_preview(holder: WeaponHolder, delta: float, data: WeaponData) -> void:
	if data == null or not holder.can_act() or holder.active_count() <= 0 or not (data.kind in [WeaponData.Kind.GRENADE, WeaponData.Kind.FLARE]):
		if _arc != null:
			_arc.hide()
		return
	_preview_tick -= delta
	if _preview_tick > 0.0:
		return
	_preview_tick = 0.075
	if _arc == null:
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.disable_fog = true
		_arc = MeshInstance3D.new()
		_arc.mesh = ImmediateMesh.new()
		_arc.material_override = mat
		_arc.top_level = true
		_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(_arc)
		_arc.global_transform = Transform3D.IDENTITY
	(_arc.material_override as StandardMaterial3D).albedo_color = Color(data.tracer_color, lerpf(0.4, 0.9, aim))
	var dir: Vector3 = -holder.camera.global_basis.z
	var arc: WeaponCombat.ArcResult = WeaponCombat.trace_throw_arc(holder.get_world_3d(), data, WeaponCombat.throw_origin(holder.get_world_3d(), holder.camera.global_position, dir), dir, [holder.player.get_rid()], 40)
	var im: ImmediateMesh = _arc.mesh as ImmediateMesh
	im.clear_surfaces()
	if arc.points.size() >= 2:
		im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for pt: Vector3 in arc.points:
			im.surface_add_vertex(pt)
		im.surface_end()
	if arc.touched or data.kind == WeaponData.Kind.GRENADE:
		var rad: float = data.effect_radius * (GameManager.explosive_radius_scale() if holder.equipped_id == "frag" else 1.0)
		im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for i: int in 25:
			im.surface_add_vertex(arc.end + Vector3(cos(i * TAU / 24.0) * rad, 0.05, sin(i * TAU / 24.0) * rad))
		im.surface_end()
	_arc.show()
