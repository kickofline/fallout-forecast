class_name ItemStatCard
extends PanelContainer
## Shared 1987 visor-glass item readout: used by the HUD targeting overlay
## (vending bays & ground pickups) and the Loadout inventory inspector.
##
## Build once with ItemStatCard.new(layout, compact), then call set_item()
## (or configure()) whenever the item changes. Nodes are created up front and
## only their values change, so updating never churns the scene tree.
##
## opts / info keys (all optional):
##   badge: String       custom header badge text
##   source: String      "vending", "pickup" or "inventory" footer context
##   count: int          loaded rounds (guns) or stack size (everything else)
##   reserve, reserve_cap: int   carried reserve ammo (inventory guns)
##   price: int, affordable: bool, pouch_full: bool, swap: bool
##   max_power, max_rate, max_range, max_mag: float   custom gun bar normalization

enum Layout { TALL, ROW }

const AMMO_BOX := "ammo_box"
const STAT_ROWS := 4
## HUD overlay width (compact mode).
const COMPACT_WIDTH := 236.0
## Wider compact card for workbench upgrade comparison deltas.
const UPGRADE_WIDTH := 284.0
const BAR_HEIGHT := 7
const STAT_FONT := 15
const SUPPLY_TINT := RunTheme.CYAN
const CURSED_TINT := Color("#ff7bc2")
const EMPTY_TEXT := "EMPTY RACK SLOT"

const TAGLINES := {
	"service_revolver": "Tight hip & ADS sidearm",
	"pump_shotgun": "8-pellet buckshot · shell reload",
	"spray_rifle": "Full-auto carbine · reflex dot",
	"nail_driver": "Auto nailer · wall pins",
	"hunting_rifle": "4x bolt rifle · 3-pierce",
	"pressure_washer": "Drenches foes · clears acid",
	"rock_salt": "Double-barrel stagger blast",
	"battery_zapper": "Chains lightning in puddles",
	"flare_launcher": "Ignites foes · dries rain",
	"harpoon": "Reels foes · yanks Undertows",
	"leaf_blower": "Cone push · clears clouds",
	"disruptor": "EMP field strips mutations",
	"leaky_nailgun": "3-pierce · -2%/s suit curse",
	"boombox_launcher": "110-dmg rockets · pulls foes",
	"lucky_penny_revolver": "25% lethal · 10% jam curse",
	"frag": "Belt grenade · 90-dmg blast",
	"shield_dome": "Belt shelter · blocks rain",
	"umbrella": "35s canopy · repairs suits",
	"bleach_bomb": "Scours acid · repairs suits",
	"bait_radio": "20m horde lure · 18s",
	"sandbag": "90s waist barricade",
	"lightning_rod": "Calls lightning · squad-safe",
	"med_tin": "Instant +45 health",
	"suit_patch": "Instant +55% suit seal",
	AMMO_BOX: "Refills all carried reserves",
}

## Short live-HUD action/mechanic cues shown under the equipped weapon name.
const HUD_HINTS := {
	"nail_driver": "PINS FOES TO WALLS",
	"hunting_rifle": "PIERCE 3 · 2.4x CRIT",
	"pressure_washer": "SPRAY ALLY: REPAIR SUIT · CLEARS ACID",
	"rock_salt": "HEAVY STAGGER · STUNS STATICS",
	"battery_zapper": "CHAINS FURTHER IN PUDDLES",
	"flare_launcher": "BURNS FOES · WARM DRY ZONE -75%",
	"harpoon": "REELS FOES · YANKS UNDERTOWS",
	"leaf_blower": "CONE PUSH · CLEARS ALL CLOUDS",
	"disruptor": "HOLD FIRE TO CHARGE · STRIPS MUTATIONS",
	"leaky_nailgun": "CURSE: -2%/S SUIT DRAIN WHILE HELD",
	"boombox_launcher": "CURSE: BLASTS PULL FOES TOWARD YOU",
	"lucky_penny_revolver": "25% LETHAL · 10% JAM",
	"umbrella": "THROW: 35S DRY CANOPY + SUIT REPAIR",
	"bleach_bomb": "THROW: CLEARS ACID + REPAIRS SUIT",
	"bait_radio": "THROW: 20M HORDE LURE (18S)",
	"sandbag": "LMB: PLACE 90S BARRICADE",
	"lightning_rod": "LMB: CALL LIGHTNING (SQUAD-SAFE)",
	"med_tin": "LMB: HEAL +45 HP",
	"suit_patch": "LMB: REPAIR +55% SUIT",
}

const ROLE_TAGS := {
	"service_revolver": "SIDEARM",
	"pump_shotgun": "SHOTGUN",
	"spray_rifle": "CARBINE",
	"nail_driver": "NAILER",
	"hunting_rifle": "SNIPER",
	"pressure_washer": "SUPPORT",
	"rock_salt": "SHOTGUN",
	"battery_zapper": "ARC",
	"flare_launcher": "FLARE",
	"harpoon": "WINCH",
	"leaf_blower": "BLOWER",
	"disruptor": "EMP",
	"leaky_nailgun": "NAILER",
	"boombox_launcher": "ROCKET",
	"lucky_penny_revolver": "SIDEARM",
	AMMO_BOX: "SUPPLY",
}

const MECHANIC_TRAITS := {
	"pin": "WALL PIN",
	"salt": "STAGGER + STUN",
	"zap": "WET ARC",
	"reel": "REEL + SURFACE",
	"wash": "DRENCH + REPAIR",
	"gust": "PUSH + CLEAR",
	"burn": "BURN + DRY",
	"suppress": "EMP STRIP",
}

## Non-gun bar maxima (damage, radius in m, duration in s).
const ITEM_MAX_DAMAGE := 150.0
const ITEM_MAX_RADIUS := 8.0
const ITEM_MAX_TIME := 90.0

static var _gun_maxima: Dictionary = {}

var layout := Layout.TALL
var compact := false
var item_id := ""
var item_tier := 0
var _accent := RunTheme.CYAN
var _empty := true

## Public references for callers.
var content: VBoxContainer
var badge: PanelContainer
var badge_label: Label
var role_label: Label
var icon_well: PanelContainer
var name_label: Label
var tagline_label: Label
var trait_label: Label

var _header: HBoxContainer
var _icon_tex: TextureRect
var _icon_glyph: GameIcon
var _icon_fallback: Label
var _divider: ColorRect
var _rows: Array[Dictionary] = []
var _footer: HBoxContainer
var _meta_label: Label
var _price_box: PanelContainer
var _price_gear: GameIcon
var _price_label: Label
var _empty_label: Label
var _item_nodes: Array[Control] = []


func _init(card_layout := Layout.TALL, is_compact := false) -> void:
	layout = card_layout
	compact = is_compact
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	if compact:
		custom_minimum_size.x = COMPACT_WIDTH
	_build()
	clear()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var bg := Color(0.018, 0.030, 0.042, 0.72) if _empty else (Color(0.020, 0.034, 0.046, 0.84) if compact else Color(0.022, 0.036, 0.048, 0.80))
	RunTheme.draw_visor_glass(self, rect, _accent, not _empty and compact, bg, 9.0 if compact else 11.0)
	if not _empty:
		draw_rect(Rect2(1.0, 2.0, 3.0, size.y - 4.0), _accent)


# ------------------------------------------------------------------ static metadata
static func tagline(id: String) -> String:
	return str(TAGLINES.get(id, ""))


static func role_tag(id: String) -> String:
	if ROLE_TAGS.has(id):
		return str(ROLE_TAGS[id])
	var definition := ItemCatalog.definition(id)
	if definition == null:
		return "ITEM"
	match definition.kind:
		ItemDefinition.Kind.THROWABLE:
			return "THROW"
		ItemDefinition.Kind.DEPLOYABLE:
			return "DEPLOY"
		ItemDefinition.Kind.CONSUMABLE:
			return "MED/SEAL"
	return "WEAPON"


static func display_name(id: String) -> String:
	if id == AMMO_BOX:
		return "AMMO REFILL"
	var definition := ItemCatalog.definition(id)
	return (definition.display_name if definition else id.replace("_", " ")).to_upper()


static func badge_text(id: String, tier: int) -> String:
	if id == AMMO_BOX or ItemCatalog.definition(id) == null:
		return "SUPPLY"
	return ItemCatalog.tier_name(id, clampi(tier, 0, ItemCatalog.TIER_NAMES.size() - 1))


static func accent_color(id: String, tier: int) -> Color:
	var definition := ItemCatalog.definition(id)
	if definition == null:
		return SUPPLY_TINT
	if definition.legendary:
		return RunTheme.AMBER
	return ItemCatalog.tier_color(id, clampi(tier, 0, ItemCatalog.TIER_COLORS.size() - 1))


static func name_color(id: String, tier: int) -> Color:
	var definition := ItemCatalog.definition(id)
	if definition == null or (tier <= 0 and not definition.is_cursed() and not definition.legendary):
		return RunTheme.PAPER
	return accent_color(id, tier)


## Raw gun numbers with tier damage, fire rate, reload speed, and mag scaling applied.
static func gun_numbers(data: WeaponData, tier := 0) -> Dictionary:
	var t := ItemCatalog.clamp_tier(tier)
	var scale := ItemCatalog.damage_scale(t)
	var pellets := maxi(1, data.pellets)
	var damage := data.damage * scale
	var interval := maxf(ItemCatalog.fire_interval_for(data, t), 0.01)
	var reload := maxf(ItemCatalog.reload_time_for(data, t), 0.01)
	return {
		"damage": damage,
		"pellets": pellets,
		"power": damage * float(pellets),
		"rate": 1.0 / interval,
		"reload": reload,
		"range": maxf(data.max_range, 1.0),
		"mag": ItemCatalog.effective_mag_for_weapon(data, t),
	}


## Bar maxima across `ids` (all guns by default, at the top tier) so cards
## compare apples to apples.
static func gun_maxima(ids: Array = [], tier := -1) -> Dictionary:
	var everything := ids.is_empty()
	if everything and not _gun_maxima.is_empty():
		return _gun_maxima
	if everything:
		ids = ItemCatalog.GUNS.keys()
	var top := ItemCatalog.DAMAGE_SCALE.size() - 1 if tier < 0 else tier
	var result := {"max_power": 1.0, "max_rate": 0.1, "max_range": 10.0, "max_mag": 1.0}
	for id in ids:
		var definition := ItemCatalog.definition(str(id))
		if definition == null or definition.weapon == null or definition.kind != ItemDefinition.Kind.GUN:
			continue
		var numbers := gun_numbers(definition.weapon, top)
		result.max_power = maxf(result.max_power, numbers.power)
		result.max_rate = maxf(result.max_rate, numbers.rate)
		result.max_range = maxf(result.max_range, numbers.range)
		result.max_mag = maxf(result.max_mag, float(numbers.mag))
	if everything:
		_gun_maxima = result
	return result


## The bar rows for an item: [[name, ratio, value_text, color], ...].
static func stat_rows(id: String, tier := 0, opts := {}) -> Array:
	if id == AMMO_BOX:
		return [
			["FILL", 1.0, "100%", RunTheme.AMBER],
			["SCOPE", 1.0, "ALL GUNS", RunTheme.CYAN],
		]
	var definition := ItemCatalog.definition(id)
	if definition == null or definition.weapon == null:
		return []
	var data := definition.weapon
	if definition.kind == ItemDefinition.Kind.GUN:
		var maxima := gun_maxima()
		var max_power := float(opts.get("max_power", maxima.max_power))
		var max_rate := float(opts.get("max_rate", maxima.max_rate))
		var max_range := float(opts.get("max_range", maxima.max_range))
		var max_mag := float(opts.get("max_mag", maxima.max_mag))
		var disposable := definition.ammo_type.is_empty()
		if str(opts.get("source", "")) == "upgrade":
			var n0 := gun_numbers(data, tier)
			var max_tier := bool(opts.get("max_tier", tier >= ItemCatalog.MAX_TIER))
			var next_tier := int(opts.get("next_tier", mini(tier + 1, ItemCatalog.MAX_TIER)))
			if max_tier or next_tier <= tier:
				var dmg_max := "%dx%d" % [roundi(n0.damage), n0.pellets] if n0.pellets > 1 else "%d" % roundi(n0.damage)
				var rld_ratio := clampf(1.0 - n0.reload / 3.5, 0.16, 1.0)
				return [
					["DMG", clampf(sqrt(n0.power / maxf(max_power, 0.01)), 0.14, 1.0), dmg_max, RunTheme.AMBER],
					["ROF", clampf(sqrt(n0.rate / maxf(max_rate, 0.01)), 0.14, 1.0), "%.1f/S" % n0.rate, RunTheme.CYAN],
					["RLD", 1.0 if disposable else rld_ratio, "NONE" if disposable else "%.1fS" % n0.reload, RunTheme.PAPER],
					["USE" if disposable else "MAG", clampf(float(n0.mag) / maxf(max_mag, 1.0), 0.14, 1.0), str(n0.mag), RunTheme.ACID],
				]
			var n1 := gun_numbers(data, next_tier)
			var dmg0 := "%dx%d" % [roundi(n0.damage), n0.pellets] if n0.pellets > 1 else "%d" % roundi(n0.damage)
			var dmg1 := "%dx%d" % [roundi(n1.damage), n1.pellets] if n1.pellets > 1 else "%d" % roundi(n1.damage)
			var rof_txt := ("%.2f→%.2f" if ("%.1f" % n0.rate == "%.1f" % n1.rate) else "%.1f→%.1f") % [n0.rate, n1.rate]
			var rld_txt := "NONE" if disposable else (("%.2f→%.2fs" if ("%.1f" % n0.reload == "%.1f" % n1.reload) else "%.1f→%.1fs") % [n0.reload, n1.reload])
			var rld_ratio1 := clampf(1.0 - n1.reload / 3.5, 0.16, 1.0)
			return [
				["DMG", clampf(sqrt(n1.power / maxf(max_power, 0.01)), 0.14, 1.0), "%s→%s" % [dmg0, dmg1], RunTheme.AMBER],
				["ROF", clampf(sqrt(n1.rate / maxf(max_rate, 0.01)), 0.14, 1.0), rof_txt, RunTheme.CYAN],
				["RLD", 1.0 if disposable else rld_ratio1, rld_txt, RunTheme.PAPER],
				["USE" if disposable else "MAG", clampf(float(n1.mag) / maxf(max_mag, 1.0), 0.14, 1.0), "%d→%d" % [n0.mag, n1.mag], RunTheme.ACID],
			]
		var n := gun_numbers(data, tier)
		var dmg_text := "%dx%d" % [roundi(n.damage), n.pellets] if n.pellets > 1 else "%d" % roundi(n.damage)
		var rounds := int(opts.get("count", n.mag)) if disposable else int(n.mag)
		var capacity := float(n.mag) if disposable else max_mag
		return [
			["DMG", clampf(sqrt(n.power / maxf(max_power, 0.01)), 0.14, 1.0), dmg_text, RunTheme.AMBER],
			["ROF", clampf(sqrt(n.rate / maxf(max_rate, 0.01)), 0.14, 1.0), "%.1f/S" % n.rate, RunTheme.CYAN],
			["RNG", clampf(n.range / maxf(max_range, 1.0), 0.16, 1.0), "%dM" % roundi(n.range), RunTheme.PAPER],
			["USE" if disposable else "MAG", clampf(float(rounds) / maxf(capacity, 1.0), 0.14, 1.0), str(rounds), RunTheme.ACID],
		]
	var rows: Array = []
	match id:
		"med_tin":
			rows.append(["HEAL", clampf(data.damage / 100.0, 0.14, 1.0), "+%d HP" % roundi(data.damage), RunTheme.DANGER])
		"suit_patch":
			rows.append(["SEAL", clampf(data.damage / 100.0, 0.14, 1.0), "+%d%%" % roundi(data.damage), RunTheme.CYAN])
		"shield_dome", "umbrella", "sandbag":
			var cover := data.effect_radius
			rows.append(["AREA", clampf(cover / ITEM_MAX_RADIUS, 0.14, 1.0) if cover > 0.0 else 0.55,
				"%.1fM" % cover if cover > 0.0 else "WALL", RunTheme.CYAN])
			rows.append(["DUR", clampf(data.effect_time / ITEM_MAX_TIME, 0.14, 1.0), "%dS" % roundi(data.effect_time), RunTheme.AMBER])
		"bait_radio":
			rows.append(["LURE", clampf(data.effect_radius / ITEM_MAX_RADIUS, 0.14, 1.0), "%dM" % roundi(data.effect_radius), RunTheme.CYAN])
			rows.append(["DUR", clampf(data.effect_time / ITEM_MAX_TIME, 0.14, 1.0), "%dS" % roundi(data.effect_time), RunTheme.AMBER])
		_:
			rows.append(["DMG", clampf(sqrt(data.damage / ITEM_MAX_DAMAGE), 0.14, 1.0), "%d" % roundi(data.damage), RunTheme.AMBER])
			rows.append(["RAD", clampf(data.effect_radius / ITEM_MAX_RADIUS, 0.14, 1.0), "%.1fM" % data.effect_radius, RunTheme.CYAN])
	var cap := ItemCatalog.pouch_cap(id) if ItemCatalog.is_pouch(id) else definition.stack_cap
	var count := int(opts.get("count", definition.spawn_count))
	rows.append(["QTY", clampf(float(count) / maxf(float(cap), 1.0), 0.14, 1.0), "%d/%d" % [count, cap], RunTheme.ACID])
	return rows.slice(0, STAT_ROWS)


static func hud_hint(id: String) -> String:
	return str(HUD_HINTS.get(id, ""))


## Compact mechanics stamp ("PIERCE 3 · CRIT x2.4").
static func traits(id: String) -> String:
	var definition := ItemCatalog.definition(id)
	if definition == null or definition.weapon == null:
		return ""
	var data := definition.weapon
	var parts := PackedStringArray()
	if definition.is_cursed():
		parts.append("CURSED")
	if definition.kind == ItemDefinition.Kind.GUN:
		if data.charge_time > 0.0:
			parts.append("CHARGE")
		if MECHANIC_TRAITS.has(data.mechanic):
			parts.append(MECHANIC_TRAITS[data.mechanic])
		if data.pierce > 0:
			parts.append("PIERCE %d" % data.pierce)
		if data.critical_bonus > 1.0:
			parts.append("CRIT x%.1f" % data.critical_bonus)
		if data.pull_radius > 0.0:
			parts.append("PULLS FOES")
		if data.held_suit_drain > 0.0:
			parts.append("-2%/S SUIT")
		if data.lucky_kill_chance > 0.0:
			parts.append("%d%% LETHAL" % roundi(data.lucky_kill_chance * 100.0))
		if data.jam_chance > 0.0:
			parts.append("%d%% JAM" % roundi(data.jam_chance * 100.0))
		if data.shell_reload:
			parts.append("SHELL LOAD")
		elif data.automatic and parts.size() < 2:
			parts.append("AUTO")
		elif id == "service_revolver":
			parts.append("TIGHT ADS")
	elif ItemCatalog.is_pouch(id):
		if FrontEndTheme.touch_glyphs():
			parts.append("BELT POUCH")
		else:
			parts.append("[%s] POUCH" % BroadcastUI.input_hint(str(ItemCatalog.POUCH_ACTIONS.get(id, "use_item"))))
		if id == "shield_dome":
			parts.append("DRY · REPELS")
		elif id == "frag":
			parts.append("6M BLAST")
	else:
		match id:
			"umbrella":
				parts.append("DRY CANOPY")
				parts.append("+2.5%/S SUIT")
			"bleach_bomb":
				parts.append("CLEARS ACID")
				parts.append("+SUIT")
			"bait_radio":
				parts.append("HORDE LURE")
			"sandbag":
				parts.append("BARRICADE")
			"lightning_rod":
				parts.append("SQUAD-SAFE")
				parts.append("STUN")
			"med_tin":
				parts.append("INSTANT HEAL")
			"suit_patch":
				parts.append("INSTANT SEAL")
	return " · ".join(parts.slice(0, 3))


## One labelled segmented LED bar row, shared across cards and pickers.
static func build_stat_row(parent: Control, stat_name: String, ratio: float, value_text: String,
		color: Color, font_size := STAT_FONT, segments := 10) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = stat_name
	lbl.custom_minimum_size = Vector2(32, 0)
	BroadcastUI.text(lbl, font_size, RunTheme.MUTED)
	row.add_child(lbl)

	var bar := RunTheme.SegmentedBar.new()
	bar.max_value = 1.0
	bar.value = ratio
	bar.color = color
	bar.segments = segments
	bar.custom_minimum_size = Vector2(0, BAR_HEIGHT)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)

	var val := Label.new()
	val.text = value_text
	val.custom_minimum_size = Vector2(44, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	BroadcastUI.text(val, font_size, RunTheme.PAPER)
	row.add_child(val)
	return {"row": row, "label": lbl, "bar": bar, "value": val}


static func apply_stat_row(parts: Dictionary, stat_name: String, ratio: float, value_text: String, color: Color) -> void:
	parts.label.text = stat_name
	parts.bar.value = ratio
	parts.bar.color = color
	parts.value.text = value_text
	parts.row.visible = true


static func card_style(_accent: Color, is_compact := false) -> StyleBoxEmpty:
	var style := StyleBoxEmpty.new()
	var pad := 9 if is_compact else 11
	style.content_margin_left = pad + 4
	style.content_margin_right = pad
	style.content_margin_top = pad - 2
	style.content_margin_bottom = pad - 2
	return style


static func badge_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color.r, color.g, color.b, 0.22)
	style.border_color = color
	style.border_width_left = 2
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 0
	style.content_margin_bottom = 0
	return style


static func icon_well_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.014, 0.024, 0.034, 0.85)
	style.border_color = Color(RunTheme.MUTED, 0.24)
	style.set_border_width_all(1)
	style.set_content_margin_all(3)
	return style


# ------------------------------------------------------------------ public API
func configure(info: Dictionary) -> void:
	var id := str(info.get("id", ""))
	if id.is_empty():
		clear()
		return
	set_item(id, int(info.get("tier", 0)), info)


func set_item(id: String, tier := 0, opts := {}) -> void:
	item_id = id
	item_tier = tier
	var definition := ItemCatalog.definition(id)
	if definition == null and id != AMMO_BOX:
		clear("UNKNOWN ITEM")
		return
	_empty = false
	for node in _item_nodes:
		node.visible = true
	_empty_label.visible = false
	var is_upgrade := str(opts.get("source", "")) == "upgrade"
	var max_tier := bool(opts.get("max_tier", tier >= ItemCatalog.MAX_TIER))
	var next_tier := int(opts.get("next_tier", mini(tier + 1, ItemCatalog.MAX_TIER)))
	var display_tier := next_tier if (is_upgrade and not max_tier) else tier
	if compact:
		custom_minimum_size.x = UPGRADE_WIDTH if is_upgrade else COMPACT_WIDTH
	_accent = accent_color(id, display_tier)
	add_theme_stylebox_override("panel", card_style(_accent, compact))

	if is_upgrade:
		if max_tier:
			badge_label.text = "MAX · %s" % badge_text(id, tier)
			role_label.text = "BENCH"
		else:
			badge_label.text = "%s → %s" % [badge_text(id, tier), badge_text(id, next_tier)]
			role_label.text = ""
	else:
		badge_label.text = str(opts.get("badge", badge_text(id, tier)))
		role_label.text = role_tag(id)
	badge_label.add_theme_color_override("font_color", _accent)
	badge.add_theme_stylebox_override("panel", badge_style(_accent))
	role_label.add_theme_color_override("font_color", RunTheme.MUTED)
	role_label.visible = not role_label.text.is_empty()

	_icon_tex.visible = false
	_icon_glyph.visible = false
	_icon_fallback.visible = false
	if id == AMMO_BOX:
		_icon_glyph.kind = "ammo"
		_icon_glyph.color = RunTheme.AMBER
		_icon_glyph.visible = true
	elif definition.icon:
		_icon_tex.texture = definition.icon
		_icon_tex.visible = true
	else:
		_icon_fallback.text = id.left(3).to_upper()
		_icon_fallback.visible = true

	name_label.text = display_name(id)
	name_label.add_theme_color_override("font_color", name_color(id, display_tier))
	# Keep tagline hidden so cards show bars + crisp trait stamps without clipped prose.
	tagline_label.text = tagline(id)
	tagline_label.visible = false

	var val_width := 76.0 if (is_upgrade and not max_tier) else 44.0
	var rows := stat_rows(id, tier, opts)
	for i in _rows.size():
		_rows[i].value.custom_minimum_size.x = val_width
		if i < rows.size():
			var spec: Array = rows[i]
			apply_stat_row(_rows[i], spec[0], spec[1], spec[2], spec[3])
		else:
			_rows[i].row.visible = false

	if is_upgrade and not max_tier and definition and definition.kind == ItemDefinition.Kind.GUN:
		var next_mag := ItemCatalog.effective_mag_for_weapon(definition.weapon, next_tier)
		trait_label.text = "+ FREE MAG REFILL (%d RDS)" % next_mag
		trait_label.add_theme_color_override("font_color", RunTheme.ACID)
	else:
		trait_label.text = traits(id)
		trait_label.add_theme_color_override("font_color", CURSED_TINT if definition and definition.is_cursed() else RunTheme.CYAN)
	trait_label.visible = not trait_label.text.is_empty()
	_apply_footer(id, definition, opts)
	queue_redraw()


func clear(message := EMPTY_TEXT) -> void:
	item_id = ""
	item_tier = 0
	_empty = true
	_accent = Color(RunTheme.MUTED, 0.45)
	for node in _item_nodes:
		node.visible = false
	_empty_label.text = message
	_empty_label.visible = true
	add_theme_stylebox_override("panel", card_style(_accent, compact))
	queue_redraw()


# ------------------------------------------------------------------ internals
func _apply_footer(_id: String, definition: ItemDefinition, opts: Dictionary) -> void:
	var source := str(opts.get("source", ""))
	var meta := ""
	var meta_color := RunTheme.MUTED
	var is_gun := definition != null and definition.kind == ItemDefinition.Kind.GUN
	_price_box.visible = false
	match source:
		"vending":
			var price := int(opts.get("price", 0))
			var affordable := bool(opts.get("affordable", true))
			var pouch_full := bool(opts.get("pouch_full", false))
			var tint := RunTheme.AMBER if (affordable and not pouch_full) else RunTheme.DANGER
			_price_gear.color = tint
			_price_label.text = str(price)
			_price_label.add_theme_color_override("font_color", tint)
			_price_box.add_theme_stylebox_override("panel", badge_style(tint))
			_price_box.visible = true
			if pouch_full:
				meta = "FULL"
				meta_color = RunTheme.DANGER
			elif not affordable:
				meta = "SHORT"
				meta_color = RunTheme.DANGER
			elif bool(opts.get("swap", false)):
				meta = "SWAP"
				meta_color = RunTheme.AMBER
			elif definition and definition.spawn_count > 1 and not is_gun:
				meta = "x%d" % definition.spawn_count
				meta_color = RunTheme.ACID
			else:
				meta = "BUY"
				meta_color = RunTheme.ACID
		"pickup":
			if bool(opts.get("pouch_full", false)):
				meta = "POUCH FULL"
				meta_color = RunTheme.DANGER
			else:
				var verb := "SWAP" if bool(opts.get("swap", false)) else "TAKE"
				meta_color = RunTheme.AMBER if verb == "SWAP" else RunTheme.ACID
				if is_gun and definition.ammo_type.is_empty():
					meta = verb
				elif is_gun:
					meta = "%s · %d RDS" % [verb, int(opts.get("count", 0))]
				else:
					meta = "%s x%d" % [verb, int(opts.get("count", 1))]
		"upgrade":
			var max_tier := bool(opts.get("max_tier", item_tier >= ItemCatalog.MAX_TIER))
			if max_tier:
				meta = "FULLY UPGRADED"
				meta_color = RunTheme.CYAN
			else:
				var price := int(opts.get("price", 0))
				var scrap := int(opts.get("scrap", 0))
				var affordable := bool(opts.get("affordable", scrap >= price))
				var tint := RunTheme.AMBER if affordable else RunTheme.DANGER
				_price_gear.color = tint
				_price_label.text = str(price)
				_price_label.add_theme_color_override("font_color", tint)
				_price_box.add_theme_stylebox_override("panel", badge_style(tint))
				_price_box.visible = true
				if affordable:
					meta = "READY TO UPGRADE"
					meta_color = RunTheme.ACID
				else:
					meta = "SHORT %d SCRAP" % maxi(1, price - scrap)
					meta_color = RunTheme.DANGER
		"inventory":
			if is_gun and not definition.ammo_type.is_empty():
				var reserve := int(opts.get("reserve", 0))
				var cap := int(opts.get("reserve_cap", ItemCatalog.CAPS.get(definition.ammo_type, 0)))
				var loaded := int(opts.get("count", 0))
				var mag := ItemCatalog.effective_mag_for_weapon(definition.weapon, item_tier)
				meta = "MAG %d/%d  ·  RES %d/%d" % [loaded, mag, reserve, cap]
				meta_color = RunTheme.DANGER if reserve <= 0 and loaded <= 0 else RunTheme.PAPER
			elif definition and not is_gun:
				meta = "QTY x%d" % int(opts.get("count", 1))
				meta_color = RunTheme.PAPER
	_meta_label.text = meta
	_meta_label.add_theme_color_override("font_color", meta_color)
	_footer.visible = not meta.is_empty() or _price_box.visible


func _ignore(control: Control) -> Control:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return control


func _build() -> void:
	var tall := layout == Layout.TALL
	var meta_size := 15 if compact else 16
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 6 if tall else 4)
	add_child(_ignore(content))

	_header = HBoxContainer.new()
	_header.add_theme_constant_override("separation", 6)
	badge = PanelContainer.new()
	badge.custom_minimum_size = Vector2(28, 0)
	_header.add_child(_ignore(badge))
	badge_label = Label.new()
	badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	BroadcastUI.text(badge_label, 16 if tall else meta_size, RunTheme.AMBER)
	badge.add_child(badge_label)
	role_label = Label.new()
	role_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	role_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	role_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	role_label.clip_text = true
	BroadcastUI.text(role_label, meta_size, RunTheme.MUTED)
	_header.add_child(role_label)

	icon_well = PanelContainer.new()
	icon_well.add_theme_stylebox_override("panel", icon_well_style())
	var icon_side := 60.0 if tall else (40.0 if compact else 48.0)
	var icon_center := CenterContainer.new()
	icon_well.add_child(_ignore(icon_center))
	_icon_tex = TextureRect.new()
	_icon_tex.custom_minimum_size = Vector2(icon_side, icon_side)
	_icon_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_center.add_child(_ignore(_icon_tex))
	_icon_glyph = GameIcon.new()
	_icon_glyph.custom_minimum_size = Vector2(icon_side, icon_side) * 0.78
	icon_center.add_child(_ignore(_icon_glyph))
	_icon_fallback = Label.new()
	BroadcastUI.text(_icon_fallback, 24 if tall else 20, RunTheme.CYAN)
	icon_center.add_child(_icon_fallback)

	name_label = Label.new()
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tagline_label = Label.new()
	tagline_label.visible = false
	var top: Control
	if tall:
		content.add_child(_ignore(_header))
		icon_well.custom_minimum_size = Vector2(0, 78)
		content.add_child(_ignore(icon_well))
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		BroadcastUI.text(name_label, 25, RunTheme.PAPER, 2)
		content.add_child(name_label)
		content.add_child(tagline_label)
	else:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		content.add_child(_ignore(row))
		top = row
		icon_well.custom_minimum_size = Vector2(icon_side + 8.0, icon_side + 8.0)
		icon_well.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(_ignore(icon_well))
		var words := VBoxContainer.new()
		words.add_theme_constant_override("separation", 1)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(_ignore(words))
		words.add_child(_ignore(_header))
		BroadcastUI.text(name_label, 21 if compact else 24, RunTheme.PAPER, 2)
		words.add_child(name_label)
		words.add_child(tagline_label)

	_divider = ColorRect.new()
	_divider.custom_minimum_size = Vector2(0, 1)
	_divider.color = Color(RunTheme.MUTED, 0.22)
	content.add_child(_ignore(_divider))

	var stats := VBoxContainer.new()
	stats.add_theme_constant_override("separation", 4 if tall else 2)
	content.add_child(_ignore(stats))
	for i in STAT_ROWS:
		_rows.append(build_stat_row(stats, "-", 0.5, "-", RunTheme.CYAN, meta_size, 10 if compact else 12))

	trait_label = Label.new()
	trait_label.clip_text = true
	trait_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	trait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if tall else HORIZONTAL_ALIGNMENT_LEFT
	BroadcastUI.text(trait_label, meta_size, RunTheme.CYAN)
	content.add_child(trait_label)

	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override("separation", 6)
	content.add_child(_ignore(_footer))
	_meta_label = Label.new()
	_meta_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_meta_label.clip_text = true
	_meta_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_meta_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	BroadcastUI.text(_meta_label, meta_size + 1, RunTheme.MUTED)
	_footer.add_child(_meta_label)

	# Visual scrap-gear price badge (replaces verbose "6 SCRAP" prose).
	_price_box = PanelContainer.new()
	_footer.add_child(_ignore(_price_box))
	var price_row := HBoxContainer.new()
	price_row.add_theme_constant_override("separation", 4)
	_price_box.add_child(_ignore(price_row))
	_price_gear = GameIcon.new()
	_price_gear.kind = "scrap"
	_price_gear.color = RunTheme.AMBER
	_price_gear.custom_minimum_size = Vector2(15, 15)
	_price_gear.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	price_row.add_child(_ignore(_price_gear))
	_price_label = Label.new()
	BroadcastUI.text(_price_label, meta_size + 2, RunTheme.AMBER)
	price_row.add_child(_price_label)

	_empty_label = Label.new()
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_label.custom_minimum_size = Vector2(COMPACT_WIDTH - 40.0, 0)
	BroadcastUI.text(_empty_label, 18, Color(RunTheme.MUTED, 0.6))
	content.add_child(_empty_label)

	if tall:
		_item_nodes = [_header, icon_well, name_label, _divider, stats, trait_label, _footer]
	else:
		_divider.visible = false
		_item_nodes = [top, stats, trait_label, _footer]
