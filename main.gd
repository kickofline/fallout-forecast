extends Node3D
## Run entry point.
##
## Load the district before setting up the player or any marker-driven systems.
## In a session every peer builds the same Players/P_<peer id> nodes from
## Net.roster and gives each one to its owner.
##
## Also puts the level's decon showers in play and starts the run on the host.

const DeconShower := preload("res://props/decon_shower.gd")
const EnvSupplies := preload("res://game/env_supplies.gd")
const PlayerScene := preload("res://player/player.tscn")
const PlayerModel := preload("res://player/player_model.gd")
const WarmUp := preload("res://game/warmup.gd")

var map_id := ""
var map_scene: PackedScene
## True until the map, players and warm-up are ready; SceneLoader keeps its card up meanwhile.
var loading_map: bool = true:
	set(value):
		loading_map = value
		if not value: SceneLoader.map_ready()
var _level: Node3D
## Web: the camera only sees the warm-up swatches until they have compiled
## every shader the level needs (see reveal_world and game/warmup.gd).
var _hidden_camera: Camera3D
var _hidden_mask: int = 0
var _finishing: bool = false


## Map to build: set by the caller, handed off by SceneLoader, or the run/solo pick.
func _resolve_map() -> void:
	if map_id.is_empty() and map_scene == null and SceneLoader.run_map_scene:
		map_id = SceneLoader.run_map_id; map_scene = SceneLoader.run_map_scene; SceneLoader.run_map_scene = null
	if map_id.is_empty():
		map_id = Net.run_map_id if Net.is_online() else Maps.fallback(Settings.solo_map_id)
	var entry := Maps.entry(map_id)
	if map_scene == null and entry.has("scene"):
		map_scene = load(entry.scene) as PackedScene


func _ready() -> void:
	_resolve_map()
	var inst_started := Time.get_ticks_usec()
	var level_root: Node = map_scene.instantiate() if map_scene else null
	_level = level_root as Node3D
	if _level == null:
		if level_root:
			level_root.free()
		push_error("Could not instantiate map " + map_id)
		loading_map = false
		if Net.dedicated:
			get_tree().quit(1)
		else:
			_leave_to_title.call_deferred()
		return
	_level.name = "Level"
	preload("res://props/radio_tower.gd").install(_level, map_id)
	# Web: fold the level's materials into a few shared shader programs
	# before anything draws, then keep folding whatever spawns later.
	var web_materials := WebMaterials.enabled() and not Net.dedicated
	if web_materials:
		WebMaterials.reset_level()
		WebMaterials.apply_tree(_level)
	$WeatherFX.configure_level(_level, map_id)
	add_child(_level)
	preload("res://props/tree_shelter.gd").install(_level)
	# Fallout Shelter signs and warm light pools at every shelter (visual only).
	ShelterBeacons.install(_level)
	if web_materials:
		WebMaterials.install(get_tree())
	Perf.mark("map %s inst %.1f ms" % [map_id, (Time.get_ticks_usec() - inst_started) / 1000.0])
	GameManager.map_id = map_id
	if not Net.is_host():
		# The existing run sync sends the charge count. Derive the HUD cap from the starting roster.
		GameManager.decon_max = GameManager.DECON_CHARGES[Net.peer_count()]
	Telemetry.run_started(map_id)
	_setup_decon_showers()
	var loot := RunLoot.new()
	loot.name = "RunLoot"
	add_child(loot)
	_setup_players()
	if web_materials:
		WebMaterials.apply_tree(self)
		if DisplayServer.get_name() != "headless":
			_hide_world()

	if OS.has_feature("web"):
		Engine.max_physics_steps_per_frame = 2
	Sound.start_run()
	var pause_menu := preload("res://ui/pause_menu.gd").new()
	add_child(pause_menu)
	if not Net.dedicated:
		# Screen-level juice: trailing bars, suit breach, downed view, rain
		# drips, wave cards, popup ticker.
		var juice_hud := CanvasLayer.new()
		juice_hud.name = "JuiceHud"
		juice_hud.set_script(preload("res://ui/juice_hud.gd"))
		add_child(juice_hud)
		# Red arcs pointing at whatever just hurt you.
		var hits := CanvasLayer.new()
		hits.name = "HitIndicator"
		hits.set_script(preload("res://ui/hit_indicator.gd"))
		add_child(hits)
		# Follow-cam on a teammate while you're OUT.
		var spectator := Node3D.new()
		spectator.name = "Spectator"
		spectator.set_script(preload("res://ui/spectator.gd"))
		add_child(spectator)
	# Teammate nameplates and off-screen pointers, visible through walls.
	if not Net.dedicated:
		var markers := CanvasLayer.new()
		markers.name = "TeammateMarkers"
		markers.set_script(preload("res://ui/teammate_markers.gd"))
		add_child(markers)
	if OS.is_debug_build():
		var dev_menu := CanvasLayer.new()
		dev_menu.set_script(preload("res://ui/dev_menu.gd"))
		add_child(dev_menu)
	var pings := PingSystem.new()
	pings.name = "Pings"
	add_child(pings)
	if not Net.dedicated:
		# First-run training beats (siren, cover and decon blips, radio cues).
		var onboarding := Node.new()
		onboarding.name = "Onboarding"
		onboarding.set_script(preload("res://game/onboarding.gd"))
		add_child(onboarding)
	if not Net.dedicated:
		var ping_hud := preload("res://ui/ping_hud.gd").new()
		ping_hud.system = pings
		$HUD.add_child(ping_hud)
		var starter_picker := preload("res://ui/starter_picker.gd").new()
		starter_picker.loot = loot
		$HUD.add_child(starter_picker)
		# Live loadout, drag-and-drop hotbar and active mutations.
		# Added after the pause and dev menus so its _input sees ESC first.
		var inventory := InventoryMenu.new()
		inventory.name = "InventoryMenu"
		inventory.starter_picker = starter_picker
		add_child(inventory)
		if OS.has_feature("web"):
			var touch_layer := preload("res://ui/touch_controls.tscn").instantiate()
			var controls := touch_layer.get_node("Controls")
			controls.pause_menu = pause_menu
			controls.inventory = inventory
			controls.starter_picker = starter_picker
			controls.hotbar = $HUD.hotbar()
			add_child(touch_layer)
	Net.roster_changed.connect(_sync_players)
	Net.server_closed.connect(_leave_to_title)
	GameManager.run_finished.connect(_on_run_finished)
	_prepare_navigation.call_deferred()


func _prepare_navigation() -> void:
	# CSG updates its collision on a deferred turn. Parse scene geometry on
	# the main thread and let Godot bake it on a worker where supported.
	await get_tree().physics_frame
	for region: NavigationRegion3D in _level.find_children("*", "NavigationRegion3D", true, false):
		var mesh := region.navigation_mesh
		if mesh and mesh.get_polygon_count() > 0:
			continue
		if mesh == null:
			mesh = NavigationMesh.new()
			mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
			mesh.agent_height = 1.75
		else:
			mesh = mesh.duplicate() as NavigationMesh
		region.navigation_mesh = mesh
		# A region without an authored source group bakes its own subtree by
		# default. Include sibling geometry in the level as well.
		var whole_level := mesh.geometry_source_geometry_mode == NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
		var bake_group := "map_bake_%d" % _level.get_instance_id()
		if whole_level:
			_level.add_to_group(bake_group)
			mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
			mesh.geometry_source_group_name = bake_group
		region.bake_navigation_mesh(not OS.has_feature("web"))
		if region.is_baking():
			await region.bake_finished
		if whole_level:
			_level.remove_from_group(bake_group)
			mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
			mesh.geometry_source_group_name = &""
		if region.navigation_mesh.get_polygon_count() == 0:
			push_warning("No walkable navigation geometry for %s in %s" % [region.name, map_id])
	# Dress Pinecrest facades & neon signs behind the loading card (visual only).
	if map_id == Maps.DEFAULT_ID and not Net.dedicated and DisplayServer.get_name() != "headless" and is_instance_valid(_level):
		SceneLoader.set_stage("LOADING TAPE", 0.46)
		await get_tree().process_frame
		if _finishing or not is_inside_tree():
			return
		var restyle_started := Time.get_ticks_usec()
		preload("res://props/building_restyle.gd").apply(_level)
		var signs := Node.new()
		signs.set_script(preload("res://props/map_signs.gd"))
		_level.add_child(signs)
		Perf.mark("restyle+signs %.1f ms" % ((Time.get_ticks_usec() - restyle_started) / 1000.0))
		await get_tree().process_frame
		if _finishing or not is_inside_tree():
			return
	# Incremental static batching on web behind the loading card.
	if OS.has_feature("web") and not Net.dedicated and is_instance_valid(_level):
		Perf.mark("static batch start")
		var job := StaticBatcher.begin(_level)
		SceneLoader.set_stage("LOADING TAPE", 0.45)
		while not job.step(8.0):
			if _finishing or not is_inside_tree():
				return
			SceneLoader.set_stage("LOADING TAPE", 0.45 + job.progress() * 0.15)
			await get_tree().process_frame
		Perf.mark("static batch merged %d meshes (%d reads) in %.1f ms (%d frames)" % [job.merged_count, job.unique_reads, job.total_ms(), job.slices])
		$WeatherFX.refresh_wet_surfaces(_level)
	# Time-sliced shader warm-up behind the loading card so the first fight
	# doesn't stall ANGLE/D3D11 or spike draw calls.
	if DisplayServer.get_name() != "headless" and not Net.dedicated and not _finishing and is_inside_tree():
		var warm := WarmUp.new()
		warm.name = "WarmUp"
		warm.world_ready.connect(reveal_world)
		add_child(warm)
		await warm.finished
	# NavigationServer syncs region changes on a physics tick.
	if _finishing or not is_inside_tree():
		return
	await get_tree().physics_frame
	await get_tree().process_frame
	if _finishing or not is_inside_tree():
		return
	loading_map = false
	if Net.is_host():
		GameManager.start_run()
		if EnvSupplies.SITES.has(map_id):
			var supplies := EnvSupplies.new()
			supplies.name = "EnvSupplies"
			supplies.setup(RunLoot.find(get_tree()), _level, map_id)
			add_child(supplies)
		if Net.is_online():
			Net.accept_run_peers()
	else:
		Net.report_in_run(true)


func _hide_world() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	_hidden_camera = camera
	_hidden_mask = camera.cull_mask
	camera.cull_mask = WarmUp.WARM_LAYER


## Called by the warm-up once every surface key has compiled.
func reveal_world() -> void:
	if is_instance_valid(_hidden_camera) and _hidden_camera.cull_mask == WarmUp.WARM_LAYER:
		_hidden_camera.cull_mask = _hidden_mask
	_hidden_camera = null


func _setup_players() -> void:
	if Net.is_online():
		_sync_players()
		return
	var player := PlayerScene.instantiate() as Player
	player.name = "Player"
	_apply_look(player, Settings.suit_color, Settings.suit_skin)
	var spawn := get_tree().get_first_node_in_group("player_spawn") as Node3D
	if spawn:
		player.transform = global_transform.affine_inverse() * spawn.global_transform
	add_child(player)


## Every peer runs this on join and on every roster change, building the same
## nodes at the same paths. Adding is index-by-sorted-roster, so a newcomer
## never moves an existing player.
func _sync_players() -> void:
	if not Net.is_online() or not is_inside_tree():
		return
	var container := _players_container()
	var spawns := get_tree().get_nodes_in_group("player_spawn")
	var ids: Array[int] = []
	ids.assign(Net.roster.keys())
	ids.sort()
	for i: int in ids.size():
		var peer_id := ids[i]
		var node_name := "P_%d" % peer_id
		var info: Dictionary = Net.roster[peer_id]  # Wire: the host always sets name, color and skin.
		var color := int(info.color)
		var skin := int(info.skin)
		var existing := container.get_node_or_null(node_name) as Player
		if existing:
			existing.display_name = _peer_name(peer_id)
			_apply_look(existing, color, skin)
			continue
		var player := PlayerScene.instantiate() as Player
		player.name = node_name
		# Before add_child, so the body model is built in this look.
		_apply_look(player, color, skin)
		# Authority before add_child: player.gd._ready() checks it to decide
		# whether to take the camera and capture the mouse.
		if Net.thin_server:
			player.thin_input = Net.thin_server.input_for(peer_id)
		# The thin slot is a roster identity. Its real authority is the server.
		player.set_multiplayer_authority(1 if player.thin_input else peer_id)
		if not spawns.is_empty():
			var spawn := spawns[i % spawns.size()] as Node3D
			player.transform = container.global_transform.affine_inverse() * spawn.global_transform
		container.add_child(player)
		player.display_name = _peer_name(peer_id)
	# Anyone who left.
	for child: Node in container.get_children():
		var peer_id := _peer_of(str(child.name))
		if peer_id < 0 or not Net.roster.has(peer_id):
			if Net.is_host() and child is Player:
				RunLoot.holder(child).spill()
			child.remove_from_group("players")
			child.remove_from_group("local_player")
			child.queue_free()


## Suit colour and skin onto a player and its body model (rebuilt if changed).
func _apply_look(player: Player, color: int, skin: int) -> void:
	player.suit_color = Cosmetics.color(color)
	player.skin = Cosmetics.wrap_skin(skin)
	var body := player.get_node_or_null("BodyModel") as PlayerModel
	if body: body.set_look(player.suit_color, player.skin)


func _players_container() -> Node3D:
	var container := get_node_or_null("Players") as Node3D
	if container == null:
		container = Node3D.new()
		container.name = "Players"
		add_child(container)
	return container


func _peer_name(peer_id: int) -> String:
	return str(Net.roster[peer_id].name) if Net.roster.has(peer_id) else "PLAYER %d" % peer_id


## "P_7" -> 7, or -1 if the node isn't a roster player.
func _peer_of(node_name: String) -> int:
	if not node_name.begins_with("P_"):
		return -1
	return int(node_name.substr(2))


func _exit_tree() -> void:
	Sound.stop_run()
	Net.report_in_run(false)


func _on_run_finished(_won: bool, _results: Dictionary) -> void:
	# The dedicated server has no results screen; game/dedicated_server.gd
	# unloads the run itself.
	if Net.dedicated or _finishing:
		return
	_finishing = true
	_play_ending(_won)
	get_tree().create_timer(4.5, true).timeout.connect(func() -> void:
		if not is_inside_tree():
			return
		MenuState.reset()
		_end()
		SceneLoader.cut_to.call_deferred("res://ui/results.tscn"))


## Local, cosmetic ending beat while the run winds down (every peer):
## victory = sparks bursting over the street; defeat = the tape loses signal.
func _play_ending(won: bool) -> void:
	var me := get_tree().get_first_node_in_group("local_player") as Node3D
	if won:
		Sound.play("reel_land", -4.0, 1.4)
		if me and not Settings.reduced_flash:
			for i: int in 9:
				get_tree().create_timer(0.35 * i).timeout.connect(func() -> void:
					if not is_inside_tree():
						return
					var at := me.global_position + Vector3(randf_range(-14, 14), randf_range(12, 20), randf_range(-14, 14))
					var color: Color = [BroadcastUI.PINK, BroadcastUI.CYAN, Color("#ffd56a")][i % 3]
					ShotFX.sparks(self, at, Vector3.UP, 12)
					ShotFX.puff(self, at, Color(color, 0.85), 0.9, 0.6)
					Sound.play_at("explosion", at, -18.0, 1.6))
		return
	# Defeat: tracking collapses, then a card.
	Sound.play("vhs_glitch", -6.0)
	var layer := CanvasLayer.new()
	layer.layer = 60
	add_child(layer)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.05, 0.0)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(shade)
	var label := Label.new()
	label.text = "SIGNAL LOST
TRACKING..."
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	BroadcastUI.text(label, 54, BroadcastUI.PINK, 3)
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.offset_left = -300
	label.offset_right = 300
	label.offset_top = -60
	label.modulate.a = 0.0
	layer.add_child(label)
	var tween := create_tween()
	tween.tween_interval(1.2)
	tween.tween_property(shade, "color:a", 0.85, 1.4)
	tween.parallel().tween_property(label, "modulate:a", 1.0, 0.6)


## The host left (or dropped us): there is no run to be in any more.
func _leave_to_title() -> void:
	if _finishing or not is_inside_tree():
		return
	_finishing = true
	MenuState.reset()
	_end()
	Net.leave()
	SceneLoader.cut_to.call_deferred("res://ui/title.tscn")


## Run bookkeeping, but leave the session up: after a finished run everyone
## goes back to the lobby to play again.
func _end() -> void:
	Net.end_run()
	GameManager.run_active = false
	GameManager.mutations.clear()
	WeatherManager.stop()


## Each decon_shower marker gets an "Interact" child (same path on every peer).
func _setup_decon_showers() -> void:
	for marker: Node in get_tree().get_nodes_in_group("decon_shower"):
		if marker.has_node("Interact"):
			continue
		var it := DeconShower.new()
		it.name = "Interact"
		marker.add_child(it)
		it.position = Vector3(0, 1.0, 0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fullscreen else DisplayServer.WINDOW_MODE_FULLSCREEN)
