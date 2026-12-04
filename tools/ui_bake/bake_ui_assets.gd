extends SceneTree
## Re-bakes assets/ui item icons and district previews from the current models.
## Usage: godot --path . -s tools/ui_bake/bake_ui_assets.gd -- icons <outdir> [256]
##        godot --path . -s tools/ui_bake/bake_ui_assets.gd -- preview <district> <outfile> <w> <h> <cam xyz> <target xyz>
## Then: python tools/ui_bake/finish_icons.py <outdir> assets/ui/items <sheet.png>
## Camera framings used (Dec 2026): pinecrest 960x720 -28 2.2 -2 -5 1.5 1 (title_street.png);
## Cards at 960x480: pinecrest -28 3 -2 -5 4 1; harbor -30 13 5 35 6 40; maple_hollow -37 17 30 -8 11 -11.
## Map cards are baked with BAKE_RETRO=1 at 960x480 and kept at that size (pinecrest.webp, harbor.webp,
## maple_hollow.webp); title_street.png stays clean because the title adds its own VHS pass.
## Run windowed with a private APPDATA so user settings stay untouched.

const ICON_IDS := ["bait_radio", "battery_zapper", "bleach_bomb", "boombox_launcher", "disruptor",
	"flare_launcher", "frag", "harpoon", "hunting_rifle", "leaf_blower", "leaky_nailgun", "lightning_rod",
	"lucky_penny_revolver", "med_tin", "nail_driver", "pressure_washer", "pump_shotgun", "rock_salt",
	"sandbag", "shield_dome", "spray_rifle", "suit_patch", "umbrella"]

func _initialize() -> void:
	_run.call_deferred()

func _window(size: Vector2i) -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(size)
	DisplayServer.window_set_position(Vector2i(-32000, -32000))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_window(Vector2i(960, 720))
	await process_frame
	if args[0] == "icons":
		await _icons(args[1], int(args[2]) if args.size() > 2 else 256)
	else:
		await _preview(args[1], args[2], Vector2i(int(args[3]), int(args[4])), args.slice(5))
	quit()

# ---------------------------------------------------------------- icons
func _icons(outdir: String, res: int) -> void:
	var catalog: GDScript = load("res://weapons/item_catalog.gd")
	var vp := SubViewport.new()
	vp.size = Vector2i(res, res)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.8, 0.95)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var key := DirectionalLight3D.new()
	key.light_energy = 1.15
	key.light_color = Color(1.0, 0.95, 0.86)
	vp.add_child(key)
	key.look_at_from_position(Vector3(-2, 3, 2.5), Vector3.ZERO)
	var rim := DirectionalLight3D.new()
	rim.light_energy = 0.45
	rim.light_color = Color(0.6, 0.85, 1.0)
	vp.add_child(rim)
	rim.look_at_from_position(Vector3(2, 1, -3), Vector3.ZERO)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	vp.add_child(cam)
	for id: String in ICON_IDS:
		var holder := Node3D.new()
		vp.add_child(holder)
		var model: Node3D = catalog.model(id, true)
		holder.add_child(model)
		# Barrel (-Z) toward screen left and slightly up; view from the gun's
		# left side and a little above, like a catalogue shot.
		holder.rotation = Vector3(deg_to_rad(24), deg_to_rad(90), 0)
		if id == "bait_radio":
			holder.rotation = Vector3(deg_to_rad(8), deg_to_rad(205), 0)
		await process_frame
		var box := _bounds(holder)
		var center := box.get_center()
		cam.position = center + Vector3(0.35, 0.55, 1.0).normalized() * 10.0
		cam.look_at(center, Vector3.UP)
		# Fit: project the AABB corners into camera space.
		var inv := cam.global_transform.affine_inverse()
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for i in 8:
			var p := inv * box.get_endpoint(i)
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
		var mid := (lo + hi) * 0.5
		cam.position += cam.global_basis.x * mid.x + cam.global_basis.y * mid.y
		cam.size = maxf(hi.x - lo.x, hi.y - lo.y) * 1.06
		for i in 6:
			await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.save_png(outdir + "/" + id + ".png")
		print("ICON ", id)
		holder.free()

func _bounds(node: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for m in node.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var b := mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box

# ---------------------------------------------------------------- previews
func _preview(district: String, outfile: String, size: Vector2i, cam_args: Array) -> void:
	var settings := root.get_node("Settings")
	await process_frame
	root.get_node("Dispatch").set_process(false)
	settings.solo_map_id = district
	# BAKE_RETRO=1 bakes the in-game PS1 + VHS look into the still (map cards).
	var retro := OS.get_environment("BAKE_RETRO") == "1"
	settings.retro_enabled = retro
	var main := (load("res://main.tscn") as PackedScene).instantiate()
	main.set("map_id", district)
	root.add_child(main)
	current_scene = main
	_window(size)
	while main.get("loading_map"):
		await process_frame
	var player := get_first_node_in_group("local_player")
	if player:
		player.set_process_unhandled_input(false)
		player.visible = false
	for n in ["HUD", "JuiceHud", "PingHud", "TeammateMarkers", "HitIndicator", "StarterPicker", "DevMenu"]:
		var c := main.get_node_or_null(n)
		if c:
			c.process_mode = Node.PROCESS_MODE_DISABLED
			if "visible" in c:
				c.visible = false
	for layer in main.find_children("*", "CanvasLayer", true, false):
		if layer.name != "RetroScreen":
			layer.visible = false
	var retro_screen := main.get_node_or_null("RetroScreen")
	if retro_screen:
		# Keep the signal look, drop the REC / timestamp OSD text.
		for label in retro_screen.find_children("*", "Label", true, false):
			label.visible = false
	var weather := root.get_node("WeatherManager")
	weather.auto_lightning = false
	main.get_node("Enemies").set_physics_process(false)
	_window(size)
	var cam := Camera3D.new()
	main.add_child(cam)
	cam.current = true
	cam.fov = float(cam_args[6]) if cam_args.size() > 6 else 60.0
	cam.position = Vector3(float(cam_args[0]), float(cam_args[1]), float(cam_args[2]))
	cam.look_at(Vector3(float(cam_args[3]), float(cam_args[4]), float(cam_args[5])))
	await create_timer(4.0).timeout
	for i in 4:
		await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	# The window can't go below the 4:3 minimum, so a wider card is cropped
	# out of the middle of the frame (never squashed) before scaling.
	var src := Vector2(img.get_size())
	var want := float(size.x) / float(size.y)
	if absf(src.x / src.y - want) > 0.01:
		var crop := Vector2i(src.x, roundi(src.x / want)) if src.x / src.y < want else Vector2i(roundi(src.y * want), src.y)
		img = img.get_region(Rect2i((Vector2i(src) - crop) / 2, crop))
	if img.get_size() != size:
		img.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	img.save_png(outfile)
	print("PREVIEW ", district, " ", img.get_size(), " -> ", outfile)
	main.queue_free()
	await process_frame
