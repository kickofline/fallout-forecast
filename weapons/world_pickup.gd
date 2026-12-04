class_name WorldPickup
extends Interactable

const Kit := preload("res://weapons/models/model_kit.gd")
const SupplyModel := preload("res://weapons/ammo_drop.gd")
const LEGENDARY_GOLD := Color("#ffd75e")
const SUPPLY_LABELS := {"decon": "Decon Charge", "ammo_box": "Ammo Box"}

var registry: Node
var pickup_id: int
var item: ItemInstance
var flavor: String
var claim_peer := 0
var visual: Node3D
var _clock := 0.0
## Rarity dressing (client visuals only): a slow-turning display pivot, a
## pulsing ground ring and, above Standard, a light beam.
var _display: Node3D
var _ring: MeshInstance3D
var _beam: MeshInstance3D
var _grounded := false

static var _ring_mesh: QuadMesh
static var _beam_mesh: CylinderMesh
static var _fx_materials: Dictionary = {}

func _ready() -> void:
	if requires_use():
		radius = 2.55
		hold_time = 0.0
		add_to_group("interactables")
	else:
		add_to_group("ammo_drops")
		if flavor == "supply":
			add_to_group("street_supplies")
	if Net.dedicated:
		return
	if item:
		_build_visual()
	else:
		var pack := SupplyModel.new()
		pack.kind = flavor
		add_child(pack)
		if SUPPLY_LABELS.has(flavor):
			_add_label(str(SUPPLY_LABELS[flavor]).to_upper(),
				SupplyModel.DECON_CYAN if flavor == "decon" else SupplyModel.AMMO_AMBER, 0.83)

func requires_use() -> bool:
	return item != null or SUPPLY_LABELS.has(flavor)

func _build_visual() -> void:
	var definition := ItemCatalog.definition(item.id)
	var rarity := rarity_color()
	_clock = randf() * TAU
	_display = Node3D.new()
	_display.name = "Display"
	add_child(_display)
	visual = ItemCatalog.model(item.id, true)
	_display.add_child(visual)
	# Small medical supplies rest flat. Other loot spins around its visual center.
	_grounded = item.id in ["med_tin", "suit_patch"]
	var bounds := _local_bounds(visual)
	if bounds.size != Vector3.ZERO:
		var pivot := bounds.get_center()
		if _grounded:
			pivot.y = bounds.position.y
		visual.position -= visual.transform.basis * pivot
	Kit.apply(visual, Kit.pickup_material(rarity))
	var special := definition.is_cursed() or definition.legendary
	var tier := 3 if special else item.tier
	_ring = MeshInstance3D.new()
	_ring.name = "RarityRing"
	_ring.mesh = _ring_quad()
	_ring.material_override = _fx_material("ring", rarity, 0.14 + 0.06 * tier)
	_ring.rotation_degrees.x = -90
	_ring.position.y = 0.03
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	if tier > 0:
		_beam = MeshInstance3D.new()
		_beam.name = "RarityBeam"
		_beam.mesh = _beam_cylinder()
		_beam.material_override = _fx_material("beam", rarity, 0.07 + 0.045 * tier)
		_beam.position.y = 1.1
		_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_beam)
		if tier >= 2 and not OS.has_feature("web") and not WebMaterials.enabled():
			var glow := OmniLight3D.new()
			glow.light_color = rarity
			glow.light_energy = 0.55
			glow.omni_range = 1.4
			glow.shadow_enabled = false
			glow.position.y = 0.35
			add_child(glow)
	_add_label(definition.display_name.to_upper(), ItemCatalog.tier_color(item.id, item.tier), 0.66)

func _add_label(text: String, color: Color, height: float) -> void:
	var marker := Label3D.new()
	marker.text = text
	marker.modulate = color
	marker.font = preload("res://assets/fonts/VT323-Regular.ttf")
	marker.font_size = 32
	marker.pixel_size = 0.003
	marker.outline_size = 6
	marker.outline_modulate = Color(0, 0, 0, 0.7)
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.position.y = height
	add_child(marker)

## Cursed pink, legendary gold, otherwise the tier colour.
func rarity_color() -> Color:
	var definition := ItemCatalog.definition(item.id)
	if definition and definition.legendary and not definition.is_cursed():
		return LEGENDARY_GOLD
	return ItemCatalog.tier_color(item.id, item.tier)

func _process(delta: float) -> void:
	if _display:
		_clock += delta
		# Eased bob with a slow turn and a slight lean, like a store display.
		if not _grounded:
			_display.position.y = 0.27 + sin(_clock * 2.1) * 0.05
			_display.rotation.y += delta * 0.9
			_display.rotation.z = sin(_clock * 1.05) * 0.06
		if _ring:
			var pulse := 1.0 + 0.08 * sin(_clock * 2.1 + 1.2)
			_ring.scale = Vector3(pulse, pulse, 1.0)

## Bounds of every mesh under `root`, in root's own (unscaled) space.
func _local_bounds(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		var xform := mesh.transform
		var parent := mesh.get_parent() as Node3D
		while parent and parent != root:
			xform = parent.transform * xform
			parent = parent.get_parent() as Node3D
		var box: AABB = xform * mesh.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out

static func _ring_quad() -> QuadMesh:
	if _ring_mesh == null:
		_ring_mesh = QuadMesh.new()
		_ring_mesh.size = Vector2(0.8, 0.8)
	return _ring_mesh

static func _beam_cylinder() -> CylinderMesh:
	if _beam_mesh == null:
		_beam_mesh = CylinderMesh.new()
		_beam_mesh.top_radius = 0.025
		_beam_mesh.bottom_radius = 0.06
		_beam_mesh.height = 2.2
		_beam_mesh.radial_segments = 8
		_beam_mesh.rings = 1
		_beam_mesh.cap_top = false
		_beam_mesh.cap_bottom = false
	return _beam_mesh

## Additive, unshaded, fog-free sprites shared per kind and colour.
static func _fx_material(kind: String, color: Color, strength: float) -> StandardMaterial3D:
	var key := "%s|%s|%.2f" % [kind, color.to_html(), strength]
	if not _fx_materials.has(key):
		var gradient := Gradient.new()
		var texture := GradientTexture2D.new()
		texture.gradient = gradient
		texture.width = 32
		texture.height = 32
		if kind == "ring":
			# Soft disc with a brighter rim, in coarse retro steps.
			gradient.offsets = PackedFloat32Array([0.0, 0.55, 0.82, 0.9, 1.0])
			gradient.colors = PackedColorArray([Color(1, 1, 1, 0.18), Color(1, 1, 1, 0.3), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)])
			texture.fill = GradientTexture2D.FILL_RADIAL
			texture.fill_from = Vector2(0.5, 0.5)
			texture.fill_to = Vector2(1.0, 0.5)
		else:
			gradient.offsets = PackedFloat32Array([0.0, 0.85, 1.0])
			gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.7), Color(1, 1, 1, 1)])
			texture.fill_from = Vector2(0.5, 0.0)
			texture.fill_to = Vector2(0.5, 1.0)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.disable_fog = true
		material.disable_receive_shadows = true
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		material.albedo_texture = texture
		material.albedo_color = Color(color, strength)
		_fx_materials[key] = material
	return _fx_materials[key]

func can_interact(player: Node) -> bool:
	return not is_queued_for_deletion() and requires_use() and player.state == "ok" \
			and (claim_peer == 0 or claim_peer == player.peer_id())

func interact_point() -> Vector3:
	return global_position + Vector3.UP * 0.28

func get_prompt(player: Node) -> String:
	if item == null:
		if flavor == "decon" and GameManager.decon_charges >= GameManager.decon_max:
			return "Decon Full"
		return "Take %s" % SUPPLY_LABELS[flavor]
	var holder := player.get_node("Head/Camera3D/WeaponHolder") as WeaponHolder
	var action := "Swap" if holder.needs_swap(item) else "Take"
	return "%s %s" % [action, ItemCatalog.definition(item.id).display_name]

func request(player: Node) -> void:
	var holder := player.get_node("Head/Camera3D/WeaponHolder") as WeaponHolder
	registry.request_claim(pickup_id, holder.selected_serial(), holder.current, player)
