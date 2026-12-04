class_name SupplyStation
extends Node3D
## Station cabinet or parachute pallet. State changes come from CrateManager.

const CYAN := Color("#64e4de")
const AMBER := Color("#ffc365")
const DESCENT := 2.4
const OFFER_PADS := ["offer_1", "offer_2", "offer_3", "offer_4"]
const BAY_CENTERS := [-0.705, -0.235, 0.235, 0.705]
const BAY_LABELS := ["STANDARD", "SPECIAL", "GEAR", "HEALS"]
## Always-stocked ammo refill and weapon upgrade workbench on every vending cabinet.
const AMMO_PRICE := 5
const AMMO_PAD := Vector3(-0.68, 0.56, -0.58)
const UPGRADE_PAD := Vector3(0.68, 0.56, -0.58)
const CABINET_BODY := Vector3(2.02, 2.02, 0.80)
# Bounds of the closed pallet model in ItemModels._airdrop(), without the chute.
const PALLET_BODY := Vector3(1.40, 1.40, 1.44)
const PALLET_CENTER := Vector3(0, 0.70, 0.025)
const AIRDROP_PAD := Vector3(0, 1.46, -0.78)
var key: String
var is_drop := false
var offers: Array = []
var descent_left := 0.0
var opened := false
var _frame: Node3D
var _body_shape: CollisionShape3D
var _chute: Node3D
var _lid: Node3D
var _display: Label3D
var _spin_root: Node3D
var _beacon_beam: MeshInstance3D
var _beacon_ring: MeshInstance3D
var _beacon_inner: MeshInstance3D
var _beacon_mat: StandardMaterial3D
var _beacon_ring_mat: StandardMaterial3D
var _beacon_clock := 0.0
var _smoke_left := 0.0
var _show_clock := 0.0
var _show_queue: Array[Array] = []
var _active: Array = []
var _chute_sway_time := 0.0
var _offer_titles: Array[Label3D] = []
var _offer_prices: Array[Label3D] = []
var _offer_items: Array[Node3D] = []
var _offer_rims: Array[StandardMaterial3D] = []
var _offer_lights: Array[StandardMaterial3D] = []
var _ammo_rim: StandardMaterial3D
var _upgrade_rim: StandardMaterial3D
var _upgrade_back: StandardMaterial3D
var _upgrade_readout: Label3D
var _upgrade_pips: Array[StandardMaterial3D] = []
var _upgrade_readout_key := ""
var _upgrade_targeted := false
var _upgrade_flash := 0.0
var _bay_clock := 0.0

func _ready() -> void:
	add_to_group("compass_marker")
	add_to_group("crates")  # Team pings mark stations and the drop as "crate".
	set_meta("compass_color", AMBER if is_drop else CYAN)
	set_meta("compass_label", "SUPPLY DROP" if is_drop else "STATION")
	set_meta("compass_icon", "drop" if is_drop else "station")
	_frame = Node3D.new()
	add_child(_frame)
	if is_drop:
		_frame.position.y = 5.8 * descent_left
		_add_collision(PALLET_BODY, PALLET_CENTER, descent_left > 0.0)
	else:
		# The pads at z = -0.58 sit in front of the body face at z = -0.40.
		_add_collision(CABINET_BODY, Vector3.UP * CABINET_BODY.y * 0.5)
	if not Net.dedicated:
		if is_drop:
			var custom := ItemCatalog.prop_model("airdrop")
			if custom:
				_frame.add_child(custom)
				_chute = custom.get_node_or_null("Parachute") as Node3D
				_lid = custom.get_node_or_null("Lid") as Node3D
				_display = _label("SUPPLY", Vector3(0.0, 1.05, -0.63), Color("#fff0d9"), 48)
				_display.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			else:
				_build_pallet()
			_build_drop_beacon()
		else:
			_build_station()
		_spin_root = Node3D.new()
		_spin_root.position = Vector3(0.0, 1.35 if is_drop else 0.42, -0.58)
		_frame.add_child(_spin_root)
	if is_drop:
		_add_pad("airdrop", AIRDROP_PAD)
	else:
		for i in OFFER_PADS.size():
			_add_pad(OFFER_PADS[i], Vector3(BAY_CENTERS[i], 1.25, -0.58))
		_add_pad("ammo", AMMO_PAD)
		_add_pad("upgrade", UPGRADE_PAD)

func _add_collision(size: Vector3, center: Vector3, disabled := false) -> void:
	var body := StaticBody3D.new()
	body.name = "SolidBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = size
	_body_shape = CollisionShape3D.new()
	_body_shape.shape = box
	_body_shape.position = center
	_body_shape.disabled = disabled
	body.add_child(_body_shape)
	add_child(body)

func _add_pad(mode: String, at: Vector3) -> void:
	var pad := SupplyInteract.new()
	pad.name = mode
	pad.mode = mode
	pad.position = at
	add_child(pad)

func can_ping() -> bool:
	return not is_queued_for_deletion() and (not is_drop or not opened)

func available(mode: String) -> bool:
	if is_queued_for_deletion():
		return false
	if mode == "airdrop":
		return descent_left <= 0.0 and not opened
	if mode == "ammo" or mode == "upgrade":
		return not is_drop
	return not is_drop and not offer_for(mode).is_empty()

func offer_for(mode: String) -> Array:
	if mode == "ammo":
		return ["ammo_box", 0, AMMO_PRICE, 0]
	var index := OFFER_PADS.find(mode)
	return offers[index] if index >= 0 and index < offers.size() else []

func set_offers(next: Array) -> void:
	var previous := offers
	offers = next
	if Net.dedicated:
		return
	for i in offers.size():
		if i < previous.size() and previous[i] == offers[i]:
			continue
		var offer: Array = offers[i]
		var id: String = offer[0]
		var tint := ItemCatalog.tier_color(id, offer[1])
		var title := ItemCatalog.definition(id).display_name.to_upper()
		_offer_titles[i].text = "\n".join(title.split(" ", false))
		_offer_titles[i].modulate = tint
		_offer_prices[i].text = "%02d" % int(offer[2])
		var mount := _offer_items[i]
		for child in mount.get_children():
			mount.remove_child(child)
			child.queue_free()
		var item := ItemCatalog.model(id, true)
		item.scale *= 0.40
		item.rotation_degrees = Vector3(0.0, -75.0, 6.0)
		mount.add_child(item)

func highlight_offer(mode: String, active: bool) -> void:
	if mode == "ammo":
		if _ammo_rim:
			_ammo_rim.albedo_color = AMBER if active else AMBER.darkened(0.55)
		return
	if mode == "upgrade":
		_upgrade_targeted = active
		if _upgrade_rim and _upgrade_flash <= 0.0:
			_upgrade_rim.albedo_color = AMBER if active else CYAN.darkened(0.45)
		if _upgrade_back:
			_upgrade_back.albedo_color = Color("#284e56") if active else Color("#12262c")
		return
	var index := OFFER_PADS.find(mode)
	if index >= 0 and index < _offer_rims.size():
		_offer_rims[index].albedo_color = AMBER if active else CYAN.darkened(0.57)
	if index >= 0 and index < _offer_lights.size():
		_offer_lights[index].albedo_color = Color("#314d52") if active else Color("#182f35")

func _process(delta: float) -> void:
	if is_drop:
		var airborne := descent_left > 0.0
		descent_left = maxf(0.0, descent_left - delta)
		_frame.position.y = 5.8 * descent_left
		if airborne and descent_left == 0.0:
			_body_shape.set_deferred("disabled", false)
		if not Net.dedicated:
			_tick_drop_beacon(delta)
			if airborne and descent_left == 0.0:
				Sound.play_at("airdrop_land", global_position, -4.0)
				ShotFX.puff(self, global_position + Vector3.UP * 0.25,
					Color(0.67, 0.50, 0.35, 0.76), 0.95, 0.7)
				if not Settings.reduced_flash:
					create_tween().tween_method(_compass_tint, 1.0, 0.0, 0.6)
			if _chute and descent_left <= 0.0:
				_chute_sway_time += delta
				_chute.rotation.x = sin(_chute_sway_time * 1.15) * 0.024
				_chute.rotation.z = sin(_chute_sway_time * 0.84) * 0.032
			_smoke_left -= delta
			if _smoke_left <= 0.0 and not opened:
				_smoke_left = 0.4 if OS.has_feature("web") else 0.2
				ShotFX.puff(self, global_position + Vector3.UP * (_frame.position.y + 0.8),
					Color(1.0, 0.47, 0.23, 0.68), 0.25, 1.3)
	if not Net.dedicated:
		_tick_reveal(delta)
		if not is_drop:
			_tick_upgrade_panel(delta)
			if not Settings.reduced_flash:
				_bay_clock += delta
				for i in _offer_items.size():
					var m := _offer_items[i]
					m.position.y = 1.24 + sin(_bay_clock * 2.0 + float(i) * 1.4) * 0.018
					m.rotation.y = sin(_bay_clock * 0.9 + float(i) * 1.2) * 0.22

func _build_drop_beacon() -> void:
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beacon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beacon_mat.no_depth_test = false
	_beacon_mat.albedo_color = Color(AMBER.r, AMBER.g, AMBER.b, 0.22)

	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.14
	beam_mesh.bottom_radius = 0.42
	beam_mesh.height = 28.0
	beam_mesh.radial_segments = 14
	beam_mesh.cap_top = false
	beam_mesh.cap_bottom = false
	_beacon_beam = MeshInstance3D.new()
	_beacon_beam.mesh = beam_mesh
	_beacon_beam.material_override = _beacon_mat
	_beacon_beam.position.y = 14.0
	_beacon_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beacon_beam)

	_beacon_ring_mat = StandardMaterial3D.new()
	_beacon_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_ring_mat.albedo_color = Color(AMBER.r, AMBER.g, AMBER.b, 0.82)

	var outer := TorusMesh.new()
	outer.inner_radius = 1.48
	outer.outer_radius = 1.72
	outer.rings = 28
	outer.ring_segments = 6
	_beacon_ring = MeshInstance3D.new()
	_beacon_ring.mesh = outer
	_beacon_ring.material_override = _beacon_ring_mat
	_beacon_ring.position.y = 0.07
	_beacon_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beacon_ring)

	var inner := TorusMesh.new()
	inner.inner_radius = 0.88
	inner.outer_radius = 1.04
	inner.rings = 24
	inner.ring_segments = 6
	_beacon_inner = MeshInstance3D.new()
	_beacon_inner.mesh = inner
	_beacon_inner.material_override = _beacon_ring_mat
	_beacon_inner.position.y = 0.08
	_beacon_inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beacon_inner)

func _tick_drop_beacon(delta: float) -> void:
	if _beacon_beam == null:
		return
	var active := not opened
	_beacon_beam.visible = active
	_beacon_ring.visible = active
	_beacon_inner.visible = active
	if not active:
		return
	_beacon_clock += delta
	var pulse := 0.5 if Settings.reduced_flash else 0.5 + 0.5 * sin(_beacon_clock * 4.5)
	var airborne := descent_left > 0.0
	_beacon_mat.albedo_color.a = lerpf(0.16, 0.30, pulse) if airborne else lerpf(0.09, 0.17, pulse)
	_beacon_ring_mat.albedo_color.a = lerpf(0.65, 0.95, pulse) if airborne else lerpf(0.45, 0.72, pulse)
	if airborne:
		var t := clampf(descent_left / DESCENT, 0.0, 1.0)
		var s := lerpf(0.55, 1.55, t)
		_beacon_inner.scale = Vector3(s, 1.0, s)
	else:
		var s := 1.0 + 0.08 * pulse
		_beacon_inner.scale = Vector3(s, 1.0, s)

func _compass_tint(amount: float) -> void:
	set_meta("compass_color", AMBER.lerp(BroadcastUI.PAPER, amount))

func _build_station() -> void:
	# 1987 Civil-Defense Surplus Dispenser cabinet: dark gunmetal enamel housing,
	# recessed illuminated specimen bays, and mechanical amber price readouts.
	_box(_frame, Vector3.UP * CABINET_BODY.y * 0.5, CABINET_BODY, Color("#18242a"))
	_box(_frame, Vector3(0, 0.16, 0), Vector3(2.10, 0.28, 0.92), Color("#36454d"))
	_box(_frame, Vector3(0, 1.92, -0.02), Vector3(2.08, 0.28, 0.88), Color("#101b20"))
	_box(_frame, Vector3(0, 1.76, -0.43), Vector3(2.00, 0.026, 0.06), AMBER)
	_box(_frame, Vector3(0, 0.49, -0.42), Vector3(1.26, 0.28, 0.09), Color("#0b1014"))
	_label("CD-87 // SURPLUS", Vector3(0, 1.92, -0.48), AMBER, 42)
	_display = _label("", Vector3(0, 0.69, -0.49), CYAN, 28)
	for i in BAY_CENTERS.size():
		var x: float = BAY_CENTERS[i]
		# Outer steel bay bezel & recessed lit showcase backplate.
		_box(_frame, Vector3(x, 1.23, -0.42), Vector3(0.445, 0.90, 0.052), Color("#0c1418"))
		var back := _box(_frame, Vector3(x, 1.25, -0.452), Vector3(0.40, 0.46, 0.036), Color("#182f35"))
		var back_mat := StandardMaterial3D.new()
		back_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		back_mat.albedo_color = Color("#182f35")
		back.material_override = back_mat
		_offer_lights.append(back_mat)
		# Subtle horizontal display shelf inside each bay.
		_box(_frame, Vector3(x, 1.04, -0.475), Vector3(0.39, 0.02, 0.08), Color("#2c3b42"))
		# Recessed dark price counter window + glowing amber LED price strip.
		_box(_frame, Vector3(x, 0.91, -0.462), Vector3(0.32, 0.14, 0.024), Color("#070b0e"))
		var rim := _box(_frame, Vector3(x, 0.80, -0.468), Vector3(0.445, 0.028, 0.032), CYAN)
		var strip := StandardMaterial3D.new()
		strip.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		strip.albedo_color = CYAN.darkened(0.57)
		rim.material_override = strip
		_offer_rims.append(strip)
		_label(BAY_LABELS[i], Vector3(x, 1.65, -0.49), CYAN, 25)
		var title := _label("", Vector3(x, 1.56, -0.49), Color.WHITE, 36)
		title.pixel_size = 0.0022
		title.line_spacing = -8.0
		title.outline_size = 3
		_offer_titles.append(title)
		# Small 3D amber scrap indicator pip on the left of the price digits (station faces -Z).
		var coin := _box(_frame, Vector3(x + 0.095, 0.91, -0.482), Vector3(0.052, 0.052, 0.018), AMBER)
		coin.rotation_degrees.z = 45.0
		var tag := _label("", Vector3(x - 0.035, 0.91, -0.49), AMBER, 44)
		tag.pixel_size = 0.0026
		tag.outline_size = 3
		_offer_prices.append(tag)
		var mount := Node3D.new()
		mount.position = Vector3(x, 1.24, -0.50)
		_frame.add_child(mount)
		_offer_items.append(mount)
	_build_ammo_panel()
	_build_upgrade_panel()

func _build_ammo_panel() -> void:
	# Lower-left ammo dispenser with a steel housing and glowing amber rim.
	var x := AMMO_PAD.x - 0.02
	_box(_frame, Vector3(x, 0.56, -0.45), Vector3(0.30, 0.34, 0.12), Color("#1e262b"))
	_box(_frame, Vector3(x, 0.56, -0.512), Vector3(0.26, 0.28, 0.014), Color("#0c1317"))
	_box(_frame, Vector3(x, 0.685, -0.53), Vector3(0.11, 0.045, 0.035), Color("#3c4b39"))
	_box(_frame, Vector3(x, 0.71, -0.53), Vector3(0.115, 0.012, 0.038), AMBER)
	var rim := _box(_frame, Vector3(x, 0.41, -0.52), Vector3(0.30, 0.026, 0.032), AMBER)
	_ammo_rim = StandardMaterial3D.new()
	_ammo_rim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ammo_rim.albedo_color = AMBER.darkened(0.55)
	rim.material_override = _ammo_rim
	var caption := _label("AMMO\n%02d" % AMMO_PRICE, Vector3(x, 0.55, -0.525), AMBER, 30)
	caption.line_spacing = -8.0
	caption.outline_size = 3

func _build_upgrade_panel() -> void:
	# Lower-right gun upgrade workbench bay matching the cabinet's Civil Defense look.
	var x := UPGRADE_PAD.x + 0.02
	_box(_frame, Vector3(x, 0.56, -0.45), Vector3(0.32, 0.34, 0.12), Color("#1e262b"))
	var back := _box(_frame, Vector3(x, 0.56, -0.512), Vector3(0.28, 0.28, 0.014), Color("#12262c"))
	_upgrade_back = StandardMaterial3D.new()
	_upgrade_back.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_upgrade_back.albedo_color = Color("#12262c")
	back.material_override = _upgrade_back
	# Compact workbench clamp bar & 3 tier indicator LEDs along the top bezel.
	_box(_frame, Vector3(x, 0.688, -0.526), Vector3(0.24, 0.032, 0.034), Color("#2c3b42"))
	for side: float in [-0.105, 0.105]:
		_box(_frame, Vector3(x + side, 0.688, -0.538), Vector3(0.03, 0.044, 0.03), Color("#3c4c54"))
	_upgrade_pips.clear()
	for i in ItemCatalog.MAX_TIER:
		var px := x + (1.0 - float(i)) * 0.056
		var pip := _box(_frame, Vector3(px, 0.688, -0.545), Vector3(0.036, 0.016, 0.012), CYAN)
		var pip_mat := StandardMaterial3D.new()
		pip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pip_mat.albedo_color = Color("#18333a")
		pip.material_override = pip_mat
		_upgrade_pips.append(pip_mat)
	# Bottom highlight trim strip (illuminates amber when targeted or bright on upgrade).
	var rim := _box(_frame, Vector3(x, 0.41, -0.52), Vector3(0.32, 0.026, 0.032), CYAN)
	_upgrade_rim = StandardMaterial3D.new()
	_upgrade_rim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_upgrade_rim.albedo_color = CYAN.darkened(0.45)
	rim.material_override = _upgrade_rim
	# Recessed dark readout window + header & live price/status label.
	_box(_frame, Vector3(x, 0.495, -0.52), Vector3(0.22, 0.10, 0.014), Color("#070c0f"))
	var header := _label("UPGRADE", Vector3(x, 0.612, -0.526), CYAN, 26)
	header.pixel_size = 0.0024
	header.outline_size = 3
	_upgrade_readout = _label("BENCH", Vector3(x, 0.496, -0.530), AMBER, 32)
	_upgrade_readout.pixel_size = 0.0025
	_upgrade_readout.outline_size = 3

func _tick_upgrade_panel(delta: float) -> void:
	if _upgrade_flash > 0.0:
		_upgrade_flash = maxf(0.0, _upgrade_flash - delta)
		if _upgrade_rim:
			var t := clampf(_upgrade_flash / 0.55, 0.0, 1.0)
			var base_col := AMBER if _upgrade_targeted else CYAN.darkened(0.45)
			_upgrade_rim.albedo_color = base_col.lerp(ItemCatalog.TIER_COLORS[ItemCatalog.MAX_TIER] as Color, t)
	if _upgrade_readout == null:
		return
	var player := get_tree().get_first_node_in_group("local_player")
	var holder := RunLoot.holder(player) if player else null
	var held: ItemInstance = holder.selected() if holder and holder.active_pouch.is_empty() else null
	var def := ItemCatalog.definition(held.id) if held else null
	var is_gun := def != null and def.kind == ItemDefinition.Kind.GUN
	var tier := held.tier if is_gun else -1
	var cost := ItemCatalog.upgrade_cost(tier) if is_gun and tier < ItemCatalog.MAX_TIER else -1
	var afford := holder != null and cost >= 0 and holder.scrap >= cost
	var key := "%d|%d|%s|%s" % [tier, cost, afford, held.id if is_gun else ""]
	if key == _upgrade_readout_key:
		return
	_upgrade_readout_key = key
	if not is_gun:
		_upgrade_readout.text = "BENCH"
		_upgrade_readout.modulate = CYAN.darkened(0.1)
	elif tier >= ItemCatalog.MAX_TIER:
		_upgrade_readout.text = "MAX"
		_upgrade_readout.modulate = ItemCatalog.TIER_COLORS[ItemCatalog.MAX_TIER] as Color
	else:
		_upgrade_readout.text = "%02d" % cost
		_upgrade_readout.modulate = AMBER if afford else Color("#ff6b6b")
	for i in _upgrade_pips.size():
		if is_gun and i < tier:
			_upgrade_pips[i].albedo_color = ItemCatalog.tier_color(held.id, i + 1)
		elif is_gun and i == tier and tier < ItemCatalog.MAX_TIER:
			_upgrade_pips[i].albedo_color = (AMBER if afford else Color("#5e2828")).darkened(0.2)
		else:
			_upgrade_pips[i].albedo_color = Color("#18333a")

func _build_pallet() -> void:
	_box(_frame, Vector3(0, 0.20, 0), Vector3(1.70, 0.40, 1.38), Color("#354b53"))
	_box(_frame, Vector3(0, 0.63, 0), Vector3(1.54, 0.57, 1.20), Color("#d67b4c"))
	for x: float in [-0.52, 0.52]:
		_box(_frame, Vector3(x, 0.52, 0), Vector3(0.11, 0.78, 1.24), Color("#332a2b"))
	_box(_frame, Vector3(0, 0.94, 0), Vector3(1.66, 0.08, 1.26), AMBER)
	_display = _label("SUPPLY", Vector3(0.0, 0.64, -0.63), Color("#fff0d9"), 48)
	_display.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_chute = Node3D.new()
	_frame.add_child(_chute)
	var canopy := MeshInstance3D.new()
	var dome := SphereMesh.new()
	dome.is_hemisphere = true
	dome.radius = 2.25
	dome.height = 1.4
	dome.radial_segments = 12
	dome.rings = 6
	canopy.mesh = dome
	var canopy_style := ItemCatalog.placeholder(AMBER)
	canopy.material_override = canopy_style.material_override
	canopy_style.free()
	canopy.position.y = 3.8
	_chute.add_child(canopy)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var low := Vector3(x * 0.65, 0.95, z * 0.5)
			var high := Vector3(x * 1.55, 3.8, z * 1.48)
			var cord := _box(_chute, (low + high) / 2.0, Vector3(0.028, 0.028, low.distance_to(high)), Color("#eee2c1"))
			cord.rotation = Basis.looking_at(high - low).get_euler()

func _box(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var result := ItemCatalog.placeholder(color)
	result.position = at
	result.scale = size
	parent.add_child(result)
	return result

func _label(caption: String, at: Vector3, color: Color, size: int) -> Label3D:
	var label := Label3D.new()
	label.text = caption
	label.font = preload("res://assets/fonts/VT323-Regular.ttf")
	label.font_size = size
	label.pixel_size = 0.0027
	label.modulate = color
	label.outline_size = 0
	label.shaded = false
	label.position = at
	label.rotation.y = PI
	_frame.add_child(label)
	return label

func reveal(id: String, tier: int, caption: String) -> void:
	if Net.dedicated:
		return
	var is_upgrade := caption.begins_with("UPGRADED")
	if is_upgrade:
		_play_upgrade_fx(id, tier)
		_show_queue.append([id, tier, ItemCatalog.tier_name(id, tier), true])
	else:
		_show_queue.append([id, tier, caption, false])

func _play_upgrade_fx(id: String, tier: int) -> void:
	var pad_world := to_global(UPGRADE_PAD)
	var outward := (-global_basis.z + Vector3.UP * 0.45).normalized()
	Sound.play_at("gun_upgrade", pad_world, -2.0)
	ShotFX.sparks(self, pad_world, outward, 10, AMBER)
	ShotFX.sparks(self, pad_world, outward, 8, ItemCatalog.tier_color(id, tier))
	_upgrade_flash = 0.55

func _tick_reveal(delta: float) -> void:
	if _active.is_empty():
		if _show_queue.is_empty():
			return
		_active.assign(_show_queue.pop_front())
		var instant := _active.size() > 3 and bool(_active[3])
		_show_clock = 0.64 if instant else 0.0
		if not instant:
			Sound.play_at("crate_open", global_position, -8.0)
	var before := _show_clock
	_show_clock += delta
	if _show_clock < 0.65:
		_display.text = ["···", "◇ · ◇", "◆ ◇ ◆", "◇ ◆ ◇"][int(_show_clock * 18.0) % 4]
		return
	if before < 0.65:
		_display.text = _active[2]
		_display.modulate = ItemCatalog.tier_color(_active[0], _active[1])
		var item := ItemCatalog.model(_active[0], true)
		_spin_root.add_child(item)
		var target := item.scale
		item.scale *= 0.12
		item.create_tween().tween_property(item, "scale", target, 0.25)
		if not (_active.size() > 3 and bool(_active[3])):
			Sound.play_at("reel_land", global_position, -10.0)
	_spin_root.rotate_y(delta * 2.4)
	if _show_clock >= 1.45:
		for item: Node in _spin_root.get_children():
			item.queue_free()
		_display.modulate = AMBER if is_drop else CYAN
		_display.text = "SUPPLY" if is_drop else ""
		_active.clear()
