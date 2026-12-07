extends Node3D
## Shader / pipeline warm-up at the start of a run, behind SceneLoader's card
## while main.gd's loading_map is true. WebGL (and D3D12 pipelines) compile a
## shader the first time something draws with it, so this spreads that across
## small per-stage batches, freeing each stage before the next and reporting
## progress. On web main.gd hides the world from the camera until "surfaces"
## has drawn one swatch per distinct shader key (plus a lit copy inside a
## temporary omni light); web warms one key per frame.
signal finished
## The level's shaders have compiled: main.gd may show the world.
signal world_ready
const Spawner := preload("res://enemies/enemy_spawner.gd")
const SporeProjectile := preload("res://enemies/mister/spore_projectile.gd")
const SporeCloud := preload("res://enemies/mister/spore_cloud.gd")
const BossScene := preload("res://enemies/boss/boss_cumulus.tscn")
const BossCumulus := preload("res://enemies/boss/boss_cumulus.gd")
const WeatherFX := preload("res://weather/weather_fx.gd")
const JuiceHud := preload("res://ui/juice_hud.gd")
const AmmoDrop := preload("res://weapons/ammo_drop.gd")
const DamageNumbers := preload("res://weapons/damage_number.gd")
## Render layer the swatches use while the world is hidden from the camera.
const WARM_LAYER := 1 << 19
## World props from ItemCatalog.prop_model (stations, airdrops, deployables).
const PROPS: Array[String] = ["crate_station", "airdrop", "sandbag_wall", "umbrella_open", "harpoon_bolt", "road_flare"]
const STAGES: Array[String] = ["surfaces", "district", "classic_infected", "weather_infected_a", "weather_infected_b",
	"enemy_hazards", "boss", "guns_a", "guns_b", "combat_fx"]
const LABEL_PROPS: Array[StringName] = [&"shaded", &"double_sided", &"no_depth_test", &"fixed_size", &"alpha_cut", &"billboard", &"texture_filter", &"alpha_antialiasing_mode"]
## One distinct shader key to draw: a material on a mesh or multimesh, or a Label3D's settings.
class Swatch:
	var kind: String
	var material: Material
	var multimesh: MultiMesh
	var label: Label3D
	var lit: bool = true
var _overlay: CanvasLayer
var _label: Label
var _holder: Node3D = Node3D.new()
var _undertow: EnemyBase
var _stage: int = -1
var _hold: int = 0
var _started_us: int = 0
var _stage_us: int = 0
var _web: bool = OS.has_feature("web")
var _done: bool = false
var _surface_queue: Array[Swatch] = []
var _surface_total: int = 0
var _swatch_box: BoxMesh
var _keys_drawn: Dictionary[String, bool] = {}
func _ready() -> void:
	set_process(false)
	add_child(_holder)
	# Entered via SceneLoader: its card shows progress. Direct runs get a fallback card.
	if not SceneLoader.visible:
		_overlay = CanvasLayer.new()
		_overlay.layer = 100
		var black := ColorRect.new()
		black.color = Color(0.02, 0.02, 0.04)
		black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_overlay.add_child(black)
		_label = Label.new()
		_label.text = "TUNING IN"; _label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		BroadcastUI.text(_label, 34, BroadcastUI.CYAN)
		_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		_label.offset_left = -200; _label.offset_right = 200; _label.offset_top = -20
		_overlay.add_child(_label)
		add_child(_overlay)
	_begin.call_deferred()
func _begin() -> void:
	if get_viewport().get_camera_3d() == null: _complete(); return
	_started_us = Time.get_ticks_usec()
	Perf.mark("warm-up start")
	_advance_stage()
	set_process(true)
func _process(_delta: float) -> void:
	if _done: return
	_hold -= 1
	if _stage == 3 and _hold == 1 and is_instance_valid(_undertow): _undertow.play_tell("undertow_emerge", 0.6, -80.0)
	if _hold > 0: return
	_clear_holder()
	if _stage == 0 and not _surface_queue.is_empty(): _draw_surface_batch(); return
	var stage_ms := (Time.get_ticks_usec() - _stage_us) / 1000.0
	if stage_ms >= 100.0: Perf.mark("warm-up %s %.0f ms" % [STAGES[_stage], stage_ms])
	if _stage == 1: _screen_warm(false)
	_advance_stage()
func _advance_stage() -> void:
	_stage += 1
	var camera := get_viewport().get_camera_3d()
	if _stage >= STAGES.size() or camera == null: _complete(); return
	_stage_us = Time.get_ticks_usec()
	SceneLoader.set_stage("TUNING IN", 0.60 + float(_stage) / STAGES.size() * 0.38)
	if _label: _label.text = "TUNING IN"
	var forward := -camera.global_basis.z
	var right := camera.global_basis.x
	var up := camera.global_basis.y
	var base := camera.global_position + forward * 7.0
	_holder.global_position = Vector3.ZERO
	_undertow = null
	_hold = 2 if _web else 1
	var spawner := get_parent().get_node_or_null("Enemies") as Spawner
	match STAGES[_stage]:
		"surfaces":
			_warm_puddle_and_bolt(base, right, up)
			_screen_warm(true)
			_queue_surfaces()
		"district":
			world_ready.emit()  # Everything the world uses has compiled: let it draw.
			_hold = 2
		"classic_infected":
			if spawner: _spawn_enemies([spawner.drip_scene, spawner.gutter_scene, spawner.mister_scene], base, forward, right, up, 0)
		"weather_infected_a":
			_spawn_enemies(Spawner.WEATHER_SCENES.slice(0, 3), base, forward, right, up, 3)
			_hold = 2  # Undertow draws both lurk and emerge.
		"weather_infected_b": _spawn_enemies(Spawner.WEATHER_SCENES.slice(3, 6), base, forward, right, up, 6)
		"enemy_hazards": _warm_enemy_hazards(base, right, up)
		"boss":
			var boss := BossScene.instantiate() as BossCumulus
			boss.preview_only = true; boss.position = base + up * 1.1; boss.scale = Vector3.ONE * 0.19
			_holder.add_child(boss)
			boss.set_process(false)
		"guns_a":
			_warm_items(_item_ids().slice(0, 12), base, right)
			var dome := _mesh(_sphere(), _material(Color(0.35, 0.95, 1.0, 0.2), false, true), base + right * 2.2)
			(dome.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
		"guns_b":
			_warm_items(_item_ids().slice(12) + PROPS, base, right)
			# Emissive lit swatch (crate rewards/trim, player skins) and decon mist.
			var emissive := _material(Color("#66dfda"), true)
			emissive.roughness = 0.55; emissive.emission_enabled = true; emissive.emission = Color("#66dfda"); emissive.emission_energy_multiplier = 0.9
			_mesh(_box(0.25), emissive, base + right * -1.2 + up * -0.4)
			_mesh(_box(0.25), _material(Color(0.55, 0.96, 1.0, 0.35), false), base + right * 1.2 + up * -0.4)
		"combat_fx": _warm_combat_fx(base, right, up)
## Rain and screen shaders draw while the surfaces warm, then switch off.
func _screen_warm(active: bool) -> void:
	var weather := get_parent().get_node_or_null("WeatherFX") as WeatherFX
	var juice := get_parent().get_node_or_null("JuiceHud") as JuiceHud
	if weather: weather.warm_rain(active)
	if juice: juice.warm_shaders(active)
func _clear_holder() -> void:
	for child: Node in _holder.get_children(): _holder.remove_child(child); child.queue_free()
func _material(color: Color, lit: bool, no_fog: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color; mat.disable_fog = no_fog
	if not lit: mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0: mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat
func _box(edge: float) -> BoxMesh:
	var box := BoxMesh.new(); box.size = Vector3.ONE * edge
	return box
func _sphere() -> SphereMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 12; sphere.rings = 6; sphere.is_hemisphere = true; sphere.radius = 0.8; sphere.height = 0.8
	return sphere
func _mesh(mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh; node.material_override = material
	_holder.add_child(node)
	node.global_position = at
	return node
func _spawn_enemies(scenes: Array[PackedScene], base: Vector3, forward: Vector3, right: Vector3, up: Vector3, slot_offset: int) -> void:
	for i: int in scenes.size():
		var scene := scenes[i] as PackedScene
		if scene == null: continue
		var enemy := scene.instantiate() as EnemyBase
		enemy.position = base + right * (i - 1) * 1.65 + up * -1.1
		_holder.add_child(enemy)
		enemy.remove_from_group("enemies")
		enemy.set_physics_process(false)
		enemy.look_at(enemy.global_position - forward)
		_warm_enemy.call_deferred(enemy, slot_offset + i)
func _warm_enemy(enemy: EnemyBase, slot: int) -> void:
	if not is_instance_valid(enemy): return
	match slot % 4:
		0: enemy.hit_flash()
		1: enemy.reveal(0.6)
		2: enemy.attack_flash(0.6)
	match enemy.data.display_name:
		"Hailstone": enemy.play_tell("hailstone_charge", 0.6, -80.0)
		"Undertow": _undertow = enemy; enemy.play_tell("undertow_lurk", 0.0, -80.0)
		"Static": enemy.play_tell("static_power", 0.0, -80.0); enemy.play_tell("static_shock", 0.6, -80.0)
		"Thunderhead": enemy.play_tell("thunderhead_fuse", 0.6, -80.0)
func _warm_enemy_hazards(base: Vector3, right: Vector3, up: Vector3) -> void:
	for acid: bool in [false, true]:
		var spot := base + right * (-2.0 if acid else 2.0) + up * -0.55
		var spore := SporeProjectile.new()
		spore.acid = acid
		_holder.add_child(spore)
		spore.launch(spot + up, spot, 1.0)
		spore.set_physics_process(false)
		spore.remove_from_group("enemy_hazards")
		var pool := SporeCloud.new()
		pool.acid = acid; pool.settle_on_floor = false; pool.radius = 0.48; pool.position = spot
		_holder.add_child(pool)
		pool.set_physics_process(false)
		pool.remove_from_group("spore_clouds"); pool.remove_from_group("enemy_hazards")
	# Weather enemy warning ring (unshaded alpha).
	var torus := TorusMesh.new()
	torus.inner_radius = 0.45; torus.outer_radius = 0.55; torus.rings = 16; torus.ring_segments = 4
	_mesh(torus, _material(Color(1.0, 0.9, 0.3, 0.7), false), base + up * -0.8)
## Every loot item: held model, world pickup and thrown/fired round.
func _item_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(ItemCatalog.GUNS.keys() + ItemCatalog.STACKS.keys())
	return ids
func _warm_items(ids: Array[String], base: Vector3, right: Vector3) -> void:
	var step := 3.2 / maxf(1.0, ids.size() - 1)
	for i: int in ids.size():
		var id := ids[i]
		var stocked := ItemCatalog.GUNS.has(id) or ItemCatalog.STACKS.has(id)
		var models: Array[Node3D] = []
		if stocked: models.append(ItemCatalog.model(id)); models.append(ItemCatalog.model(id, true))
		models.append(ItemCatalog.prop_model(id))
		var y := 0.85
		for model: Node3D in models:
			if model == null: continue
			_holder.add_child(model)
			model.global_position = base + right * (-1.6 + step * i) + Vector3.UP * y
			y -= 0.45
func _warm_puddle_and_bolt(base: Vector3, right: Vector3, up: Vector3) -> void:
	# Lit transparent puddle water (puddles start hidden at growth 0 in Calm).
	var disc := CylinderMesh.new()
	disc.top_radius = 0.35; disc.bottom_radius = 0.35; disc.height = 0.02; disc.radial_segments = 12
	var water := _material(Color(0.18, 0.3, 0.38, 0.72), true)
	water.roughness = 0.08; water.metallic = 0.25
	_mesh(disc, water, base + right * -1.4 + up * -1.2)
	# Unshaded no-fog bolt / objective beam.
	var bolt := BoxMesh.new()
	bolt.size = Vector3(0.12, 0.9, 0.12)
	_mesh(bolt, _material(Color(0.9, 0.95, 1.0), false, true), base + right * 1.4 + up * -0.9)
func _warm_combat_fx(base: Vector3, right: Vector3, up: Vector3) -> void:
	ShotFX.tracer(_holder, base + right * -1.0, base + right * 1.0, Color(1, 0.82, 0.5), 0.5)
	ShotFX.flash(_holder, base, Color(1.0, 0.7, 0.4), 2.0, 0.3)
	ShotFX.puff(_holder, base + up * 0.5, Color(1.0, 0.6, 0.2, 0.8), 0.3, 0.4)
	ShotFX.sparks(_holder, base + up * 0.4, Vector3.UP, 4)
	CombatFX.warm(_holder, base, right, up)
	var numbers := DamageNumbers.new()
	_holder.add_child(numbers)
	numbers.add_hit(base + up - right * 0.5, 12, false)
	numbers.add_hit(base + up + right * 0.5, 24, true)
	for kind: String in ["ammo", "health", "suit", "supply"]:
		var drop := AmmoDrop.new()
		drop.kind = kind
		_holder.add_child(drop)
		drop.global_position = base + right * (randf() - 0.5) * 2.0 - up * 0.5
	# Turned player: metallic lit base plus an unshaded alpha overlay.
	var suit := _material(Color("#e0a830"), true)
	suit.metallic = 0.5; suit.roughness = 0.4
	_mesh(_box(0.3), suit, base + right * 1.8 + up * 0.2).material_overlay = _material(Color(0.55, 0.9, 0.3, 0.55), false)
## One swatch per distinct shader key the run can draw so far (level, players,
## held guns, HUD 3D bits), including hidden nodes that switch on later. Hidden CSG is collision only.
func _queue_surfaces() -> void:
	_surface_queue.clear()
	_keys_drawn.clear()
	for gi: GeometryInstance3D in get_parent().find_children("*", "GeometryInstance3D", true, false):
		if is_ancestor_of(gi) or (gi is CSGShape3D and not gi.is_visible_in_tree()) or gi is GPUParticles3D or gi is CPUParticles3D:
			continue  # Rain particles: WeatherFX.warm_rain draws them.
		if gi is Label3D:
			_queue_label(gi as Label3D); continue
		var multimesh: MultiMesh = (gi as MultiMeshInstance3D).multimesh if gi is MultiMeshInstance3D else null
		for material: Material in [gi.material_overlay, gi.material_override]: _queue_material(material, multimesh)
		if gi.material_override: continue
		var mesh: Mesh = (gi as MeshInstance3D).mesh if gi is MeshInstance3D else (multimesh.mesh if multimesh else null)
		if gi is CSGShape3D and (gi as CSGShape3D).is_root_shape():
			var meshes := (gi as CSGShape3D).get_meshes()
			mesh = meshes[1] if meshes.size() > 1 else null
		for i: int in mesh.get_surface_count() if mesh else 0:
			_queue_material((gi as MeshInstance3D).get_active_material(i) if gi is MeshInstance3D else mesh.surface_get_material(i), multimesh)
	_surface_total = _surface_queue.size()
	Perf.mark("warm-up %d surface keys" % _surface_total)
	if _web:
		_set_holder_layers(); _hold = 1  # Draw the HUD, puddle and bolt samples before the first batch.
	else:
		_draw_surface_batch()
func _queue_label(label: Label3D) -> void:
	if label.material_override: _queue_material(label.material_override, null); return
	var swatch := Swatch.new()
	swatch.kind = "label"; swatch.label = label; swatch.lit = label.shaded
	_queue("label:%s|%s|%s|%s|%s|%s|%s" % [label.shaded, label.double_sided, label.no_depth_test, label.fixed_size, label.alpha_cut, label.billboard, label.texture_filter], swatch)
func _queue_material(material: Material, multimesh: MultiMesh) -> void:
	for guard: int in 4:  # A material and up to three next passes.
		if material == null: return
		var swatch := Swatch.new()
		swatch.kind = "instanced" if multimesh else "mesh"; swatch.material = material; swatch.multimesh = multimesh
		swatch.lit = not (material is BaseMaterial3D and (material as BaseMaterial3D).shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED)
		_queue(swatch.kind + ":" + WebMaterials.shader_key(material), swatch)
		material = material.next_pass
func _queue(key: String, swatch: Swatch) -> void:
	if not _keys_drawn.has(key): _keys_drawn[key] = true; _surface_queue.append(swatch)
## A few swatches per frame so no single frame compiles everything. Each lit key
## also draws inside a small temporary omni light (street lamps give the level's
## lit shaders an omni-light variant).
func _draw_surface_batch() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null: _surface_queue.clear(); return
	var forward := -camera.global_basis.z
	var right := camera.global_basis.x
	var up := camera.global_basis.y
	var base := camera.global_position + forward * 4.0
	var count := mini(1 if _web else 8, _surface_queue.size())
	var light := OmniLight3D.new()
	light.omni_range = 0.9; light.light_energy = 1.0; light.shadow_enabled = false
	_holder.add_child(light)
	light.global_position = base + up * -0.7 - forward * 0.3
	for i: int in count:
		var swatch: Swatch = _surface_queue.pop_front()
		var x := (float(i) - (count - 1) * 0.5) * 0.45
		_add_swatch(swatch, base + right * x + up * 1.0)
		if swatch.lit: _add_swatch(swatch, base + right * x * 0.4 + up * -0.7)
	_set_holder_layers()
	var done := _surface_total - _surface_queue.size()
	SceneLoader.set_stage("TUNING IN...", 0.60 + 0.38 * (float(done) / maxf(1.0, _surface_total)) / STAGES.size(), "SURFACES %d / %d" % [done, _surface_total])
	if _label: _label.text = "TUNING IN...  SURFACES %d / %d" % [done, _surface_total]
	_hold = 1
func _add_swatch(swatch: Swatch, at: Vector3) -> void:
	if _swatch_box == null: _swatch_box = _box(0.2)
	var node: GeometryInstance3D
	match swatch.kind:
		"label":
			if not is_instance_valid(swatch.label): return
			var label := Label3D.new()
			label.text = "A"; label.font = swatch.label.font; label.font_size = 24; label.pixel_size = 0.01
			for property: StringName in LABEL_PROPS: label.set(property, swatch.label.get(property))
			node = label
		"instanced":
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = swatch.multimesh.use_colors; mm.use_custom_data = swatch.multimesh.use_custom_data
			mm.mesh = _swatch_box; mm.instance_count = 1
			mm.set_instance_transform(0, Transform3D.IDENTITY)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm; mmi.material_override = swatch.material
			node = mmi
		_:
			var mi := MeshInstance3D.new()
			mi.mesh = _swatch_box; mi.material_override = swatch.material
			node = mi
	_holder.add_child(node)
	node.global_position = at
## While the world is hidden the camera only renders WARM_LAYER.
func _set_holder_layers() -> void:
	for node: VisualInstance3D in _holder.find_children("*", "VisualInstance3D", true, false):
		if not node is Light3D: node.layers = WARM_LAYER
func _complete() -> void:
	if _done: return
	_done = true
	set_process(false)
	_screen_warm(false)
	world_ready.emit()
	_clear_holder()
	SceneLoader.set_stage("TUNING IN...", 1.0, "READY")
	Perf.mark("warm-up end %.1f ms (%d stages)" % [(Time.get_ticks_usec() - _started_us) / 1000.0, STAGES.size()] if _started_us > 0 else "warm-up end")
	finished.emit()
	if not _overlay: queue_free(); return
	var tween := create_tween()
	for child: Node in _overlay.get_children(): tween.parallel().tween_property(child, "modulate:a", 0.0, 0.2)
	tween.tween_callback(queue_free)
