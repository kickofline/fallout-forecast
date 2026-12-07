class_name ItemStatCard
extends PanelContainer
## Shared 1987 visor-glass item readout for HUD targeting overlays & Loadout inspector.

enum Layout { TALL, ROW }

const AMMO_BOX := "ammo_box"
const STAT_ROWS := 4
const COMPACT_WIDTH := 236.0
const UPGRADE_WIDTH := 284.0
const BAR_HEIGHT := 7
const STAT_FONT := 15
const SUPPLY_TINT := RunTheme.CYAN
const CURSED_TINT := Color(1.0, 0.482, 0.761)
const EMPTY_TEXT := "EMPTY RACK SLOT"
const ITEM_MAX_DAMAGE := 150.0
const ITEM_MAX_RADIUS := 8.0
const ITEM_MAX_TIME := 90.0

const ROLE_TAGS: Dictionary[String, String] = {
	"service_revolver": "SIDEARM", "pump_shotgun": "SHOTGUN", "spray_rifle": "CARBINE",
	"nail_driver": "NAILER", "hunting_rifle": "SNIPER", "pressure_washer": "SUPPORT",
	"rock_salt": "SHOTGUN", "battery_zapper": "ARC", "flare_launcher": "FLARE",
	"harpoon": "WINCH", "leaf_blower": "BLOWER", "disruptor": "EMP",
	"leaky_nailgun": "NAILER", "boombox_launcher": "ROCKET",
	"lucky_penny_revolver": "SIDEARM", AMMO_BOX: "SUPPLY",
}
const MECHANIC_TRAITS: Dictionary[String, String] = {
	"pin": "WALL PIN", "salt": "STAGGER + STUN", "zap": "WET ARC", "reel": "REEL + SURFACE",
	"wash": "DRENCH + REPAIR", "gust": "PUSH + CLEAR", "burn": "BURN + DRY", "suppress": "EMP STRIP",
}
const _ITEM_TRAITS: Dictionary[String, String] = {
	"umbrella": "DRY CANOPY · +2.5%/S SUIT", "bleach_bomb": "CLEARS ACID · +SUIT",
	"bait_radio": "HORDE LURE", "sandbag": "BARRICADE", "lightning_rod": "SQUAD-SAFE · STUN",
	"med_tin": "INSTANT HEAL", "suit_patch": "INSTANT SEAL",
}

class StatSpec extends RefCounted:
	var name: String
	var ratio: float
	var value: String
	var color: Color
	func _init(n: String, r: float, v: String, c: Color) -> void:
		name = n
		ratio = r
		value = v
		color = c

class StatRow extends RefCounted:
	var row: HBoxContainer
	var label: Label
	var bar: RunTheme.SegmentedBar
	var value: Label

class GunNums extends RefCounted:
	var damage: float
	var pellets: int
	var power: float
	var rate: float
	var reload: float
	var max_range: float
	var mag: int

class GunMaxima extends RefCounted:
	var power := 1.0
	var rate := 0.1
	var max_range := 10.0
	var mag := 1.0

static var _cached_maxima: GunMaxima

var layout := Layout.TALL
var compact := false
var item_id := ""
var item_tier := 0
var _accent := RunTheme.CYAN
var _empty := true

var content: VBoxContainer
var badge: PanelContainer
var badge_label: Label
var role_label: Label
var icon_well: PanelContainer
var name_label: Label
var trait_label: Label

var _header: HBoxContainer
var _icon_tex: TextureRect
var _icon_glyph: GameIcon
var _icon_fallback: Label
var _divider: ColorRect
var _rows: Array[StatRow] = []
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
	var bg := Color(0.018, 0.030, 0.042, 0.72) if _empty else (Color(0.020, 0.034, 0.046, 0.84) if compact else Color(0.022, 0.036, 0.048, 0.80))
	RunTheme.draw_visor_glass(self, Rect2(Vector2.ZERO, size), _accent, not _empty and compact, bg, 9.0 if compact else 11.0)
	if not _empty:
		draw_rect(Rect2(1.0, 2.0, 3.0, size.y - 4.0), _accent)


static func role_tag(id: String) -> String:
	if ROLE_TAGS.has(id):
		return ROLE_TAGS[id]
	var d := ItemCatalog.definition(id)
	if d == null:
		return "ITEM"
	match d.kind:
		ItemDefinition.Kind.THROWABLE: return "THROW"
		ItemDefinition.Kind.DEPLOYABLE: return "DEPLOY"
		ItemDefinition.Kind.CONSUMABLE: return "MED/SEAL"
		ItemDefinition.Kind.GUN: return "WEAPON"
	return "WEAPON"


static func display_name(id: String) -> String:
	if id == AMMO_BOX:
		return "AMMO REFILL"
	var d := ItemCatalog.definition(id)
	return (d.display_name if d else id.replace("_", " ")).to_upper()


static func badge_text(id: String, tier: int) -> String:
	if id == AMMO_BOX or ItemCatalog.definition(id) == null:
		return "SUPPLY"
	return ItemCatalog.tier_name(id, clampi(tier, 0, ItemCatalog.TIER_NAMES.size() - 1))


static func accent_color(id: String, tier: int) -> Color:
	var d := ItemCatalog.definition(id)
	if d == null:
		return SUPPLY_TINT
	return RunTheme.AMBER if d.legendary else ItemCatalog.tier_color(id, clampi(tier, 0, ItemCatalog.TIER_COLORS.size() - 1))


static func name_color(id: String, tier: int) -> Color:
	var d := ItemCatalog.definition(id)
	if d == null or (tier <= 0 and not d.is_cursed() and not d.legendary):
		return RunTheme.PAPER
	return accent_color(id, tier)


static func gun_numbers(data: WeaponData, tier := 0) -> GunNums:
	var t := ItemCatalog.clamp_tier(tier)
	var n := GunNums.new()
	n.pellets = maxi(1, data.pellets)
	n.damage = data.damage * ItemCatalog.damage_scale(t)
	n.power = n.damage * float(n.pellets)
	n.rate = 1.0 / maxf(ItemCatalog.fire_interval_for(data, t), 0.01)
	n.reload = maxf(ItemCatalog.reload_time_for(data, t), 0.01)
	n.max_range = maxf(data.max_range, 1.0)
	n.mag = ItemCatalog.effective_mag_for_weapon(data, t)
	return n


static func gun_maxima(ids: PackedStringArray = PackedStringArray(), tier := -1) -> GunMaxima:
	var all := ids.is_empty()
	if all and _cached_maxima != null:
		return _cached_maxima
	var scan: Array[String] = []
	if all:
		for k: String in ItemCatalog.GUNS:
			scan.append(k)
	else:
		for k: String in ids:
			scan.append(k)
	var top := ItemCatalog.DAMAGE_SCALE.size() - 1 if tier < 0 else tier
	var r := GunMaxima.new()
	for id: String in scan:
		var d := ItemCatalog.definition(id)
		if d == null or d.weapon == null or d.kind != ItemDefinition.Kind.GUN:
			continue
		var n := gun_numbers(d.weapon, top)
		r.power = maxf(r.power, n.power)
		r.rate = maxf(r.rate, n.rate)
		r.max_range = maxf(r.max_range, n.max_range)
		r.mag = maxf(r.mag, float(n.mag))
	if all:
		_cached_maxima = r
	return r


static func stat_rows(id: String, tier := 0, opts: Dictionary = {}, maxima: GunMaxima = null) -> Array[StatSpec]:
	if id == AMMO_BOX:
		return [StatSpec.new("FILL", 1.0, "100%", RunTheme.AMBER), StatSpec.new("SCOPE", 1.0, "ALL GUNS", RunTheme.CYAN)]
	var d := ItemCatalog.definition(id)
	if d == null or d.weapon == null:
		return []
	if d.kind == ItemDefinition.Kind.GUN:
		return _gun_stat_rows(d, tier, opts, maxima if maxima != null else gun_maxima())
	return _item_stat_rows(id, d, opts)


static func _dmg_str(n: GunNums) -> String:
	return "%dx%d" % [roundi(n.damage), n.pellets] if n.pellets > 1 else "%d" % roundi(n.damage)


static func _delta_f(a: float, b: float, suffix := "") -> String:
	var fmt := "%.2f→%.2f%s" if ("%.1f" % a == "%.1f" % b) else "%.1f→%.1f%s"
	return fmt % [a, b, suffix]


static func _gun_stat_rows(d: ItemDefinition, tier: int, opts: Dictionary, mx: GunMaxima) -> Array[StatSpec]:
	var disp := d.ammo_type.is_empty()
	var n0 := gun_numbers(d.weapon, tier)
	var is_upg := str(_opt(opts, "source", "")) == "upgrade"
	var max_t := bool(_opt(opts, "max_tier", tier >= ItemCatalog.MAX_TIER))
	var next_t := int(_opt(opts, "next_tier", mini(tier + 1, ItemCatalog.MAX_TIER)))
	var mag_lbl := "USE" if disp else "MAG"
	if is_upg:
		var delta := not max_t and next_t > tier
		var n := gun_numbers(d.weapon, next_t) if delta else n0
		var rld_r := 1.0 if disp else clampf(1.0 - n.reload / 3.5, 0.16, 1.0)
		var dmg_v := "%s→%s" % [_dmg_str(n0), _dmg_str(n)] if delta else _dmg_str(n0)
		var rof_v := _delta_f(n0.rate, n.rate) if delta else "%.1f/S" % n0.rate
		var rld_v := "NONE" if disp else (_delta_f(n0.reload, n.reload, "s") if delta else "%.1fS" % n0.reload)
		var mag_v := "%d→%d" % [n0.mag, n.mag] if delta else str(n0.mag)
		return [
			StatSpec.new("DMG", clampf(sqrt(n.power / maxf(mx.power, 0.01)), 0.14, 1.0), dmg_v, RunTheme.AMBER),
			StatSpec.new("ROF", clampf(sqrt(n.rate / maxf(mx.rate, 0.01)), 0.14, 1.0), rof_v, RunTheme.CYAN),
			StatSpec.new("RLD", rld_r, rld_v, RunTheme.PAPER),
			StatSpec.new(mag_lbl, clampf(float(n.mag) / maxf(mx.mag, 1.0), 0.14, 1.0), mag_v, RunTheme.ACID),
		]
	var rds := int(_opt(opts, "count", n0.mag)) if disp else n0.mag
	var cap := float(n0.mag) if disp else mx.mag
	return [
		StatSpec.new("DMG", clampf(sqrt(n0.power / maxf(mx.power, 0.01)), 0.14, 1.0), _dmg_str(n0), RunTheme.AMBER),
		StatSpec.new("ROF", clampf(sqrt(n0.rate / maxf(mx.rate, 0.01)), 0.14, 1.0), "%.1f/S" % n0.rate, RunTheme.CYAN),
		StatSpec.new("RNG", clampf(n0.max_range / maxf(mx.max_range, 1.0), 0.16, 1.0), "%dM" % roundi(n0.max_range), RunTheme.PAPER),
		StatSpec.new(mag_lbl, clampf(float(rds) / maxf(cap, 1.0), 0.14, 1.0), str(rds), RunTheme.ACID),
	]


static func _item_stat_rows(id: String, d: ItemDefinition, opts: Dictionary) -> Array[StatSpec]:
	var w := d.weapon
	var rows: Array[StatSpec] = []
	match id:
		"med_tin":
			rows.append(StatSpec.new("HEAL", clampf(w.damage / 100.0, 0.14, 1.0), "+%d HP" % roundi(w.damage), RunTheme.DANGER))
		"suit_patch":
			rows.append(StatSpec.new("SEAL", clampf(w.damage / 100.0, 0.14, 1.0), "+%d%%" % roundi(w.damage), RunTheme.CYAN))
		"shield_dome", "umbrella", "sandbag":
			var cov := w.effect_radius
			rows.append(StatSpec.new("AREA", clampf(cov / ITEM_MAX_RADIUS, 0.14, 1.0) if cov > 0.0 else 0.55, "%.1fM" % cov if cov > 0.0 else "WALL", RunTheme.CYAN))
			rows.append(StatSpec.new("DUR", clampf(w.effect_time / ITEM_MAX_TIME, 0.14, 1.0), "%dS" % roundi(w.effect_time), RunTheme.AMBER))
		"bait_radio":
			rows.append(StatSpec.new("LURE", clampf(w.effect_radius / ITEM_MAX_RADIUS, 0.14, 1.0), "%dM" % roundi(w.effect_radius), RunTheme.CYAN))
			rows.append(StatSpec.new("DUR", clampf(w.effect_time / ITEM_MAX_TIME, 0.14, 1.0), "%dS" % roundi(w.effect_time), RunTheme.AMBER))
		_:
			rows.append(StatSpec.new("DMG", clampf(sqrt(w.damage / ITEM_MAX_DAMAGE), 0.14, 1.0), "%d" % roundi(w.damage), RunTheme.AMBER))
			rows.append(StatSpec.new("RAD", clampf(w.effect_radius / ITEM_MAX_RADIUS, 0.14, 1.0), "%.1fM" % w.effect_radius, RunTheme.CYAN))
	var cap := ItemCatalog.pouch_cap(id) if ItemCatalog.is_pouch(id) else d.stack_cap
	var cnt := int(_opt(opts, "count", d.spawn_count))
	rows.append(StatSpec.new("QTY", clampf(float(cnt) / maxf(float(cap), 1.0), 0.14, 1.0), "%d/%d" % [cnt, cap], RunTheme.ACID))
	return rows.slice(0, STAT_ROWS)


static func traits(id: String) -> String:
	var d := ItemCatalog.definition(id)
	if d == null or d.weapon == null:
		return ""
	if d.kind == ItemDefinition.Kind.GUN:
		return _gun_traits(id, d)
	if ItemCatalog.is_pouch(id):
		var act := str(ItemCatalog.POUCH_ACTIONS[id]) if ItemCatalog.POUCH_ACTIONS.has(id) else "use_item"
		var head := "BELT POUCH" if FrontEndTheme.touch_glyphs() else "[%s] POUCH" % BroadcastUI.input_hint(act)
		var extra := " · DRY · REPELS" if id == "shield_dome" else (" · 6M BLAST" if id == "frag" else "")
		return head + extra
	return _ITEM_TRAITS[id] if _ITEM_TRAITS.has(id) else ""


static func _gun_traits(id: String, d: ItemDefinition) -> String:
	var w := d.weapon
	var parts := PackedStringArray()
	if d.is_cursed(): parts.append("CURSED")
	if w.charge_time > 0.0: parts.append("CHARGE")
	if MECHANIC_TRAITS.has(w.mechanic): parts.append(MECHANIC_TRAITS[w.mechanic])
	if w.pierce > 0: parts.append("PIERCE %d" % w.pierce)
	if w.critical_bonus > 1.0: parts.append("CRIT x%.1f" % w.critical_bonus)
	if w.pull_radius > 0.0: parts.append("PULLS FOES")
	if w.held_suit_drain > 0.0: parts.append("-2%/S SUIT")
	if w.lucky_kill_chance > 0.0: parts.append("%d%% LETHAL" % roundi(w.lucky_kill_chance * 100.0))
	if w.jam_chance > 0.0: parts.append("%d%% JAM" % roundi(w.jam_chance * 100.0))
	if w.shell_reload: parts.append("SHELL LOAD")
	elif w.automatic and parts.size() < 2: parts.append("AUTO")
	elif id == "service_revolver": parts.append("TIGHT ADS")
	return " · ".join(parts.slice(0, 3))


static func build_stat_row(parent: Control, spec: StatSpec, font_size := STAT_FONT, segments := 10) -> StatRow:
	var sr := StatRow.new()
	sr.row = HBoxContainer.new()
	sr.row.add_theme_constant_override("separation", 6)
	sr.row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(sr.row)
	sr.label = FrontEndTheme.label(spec.name, font_size, RunTheme.MUTED, 0)
	sr.label.custom_minimum_size = Vector2(32, 0)
	sr.row.add_child(sr.label)
	sr.bar = RunTheme.SegmentedBar.new()
	sr.bar.max_value = 1.0
	sr.bar.value = spec.ratio
	sr.bar.color = spec.color
	sr.bar.segments = segments
	sr.bar.custom_minimum_size = Vector2(0, BAR_HEIGHT)
	sr.bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sr.bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sr.row.add_child(sr.bar)
	sr.value = FrontEndTheme.label(spec.value, font_size, RunTheme.PAPER, 0)
	sr.value.custom_minimum_size = Vector2(44, 0)
	sr.value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sr.row.add_child(sr.value)
	return sr


static func card_style(_accent: Color, is_compact := false) -> StyleBoxEmpty:
	var s := StyleBoxEmpty.new()
	var pad := 9 if is_compact else 11
	s.content_margin_left = pad + 4
	s.content_margin_right = pad
	s.content_margin_top = pad - 2
	s.content_margin_bottom = pad - 2
	return s


static func badge_style(color: Color) -> StyleBoxFlat:
	return BroadcastUI.box(Color(color, 0.22), color, 2, 6, 0, 1)


static func icon_well_style() -> StyleBoxFlat:
	return BroadcastUI.box(Color(0.014, 0.024, 0.034, 0.85), Color(RunTheme.MUTED, 0.24), 1, 3, 3, 1)


static func _opt(d: Dictionary, key: String, fallback: Variant) -> Variant:
	return d[key] if d.has(key) else fallback


func configure(info: Dictionary) -> void:
	var id := str(_opt(info, "id", ""))
	if id.is_empty():
		clear()
		return
	set_item(id, int(_opt(info, "tier", 0)), info)


func set_item(id: String, tier := 0, opts: Dictionary = {}) -> void:
	item_id = id
	item_tier = tier
	var d := ItemCatalog.definition(id)
	if d == null and id != AMMO_BOX:
		clear("UNKNOWN ITEM")
		return
	_empty = false
	for node: Control in _item_nodes:
		node.visible = true
	_empty_label.visible = false
	var is_upg := str(_opt(opts, "source", "")) == "upgrade"
	var max_t := bool(_opt(opts, "max_tier", tier >= ItemCatalog.MAX_TIER))
	var next_t := int(_opt(opts, "next_tier", mini(tier + 1, ItemCatalog.MAX_TIER)))
	var disp_t := next_t if (is_upg and not max_t) else tier
	if compact:
		custom_minimum_size.x = UPGRADE_WIDTH if is_upg else COMPACT_WIDTH
	_accent = accent_color(id, disp_t)
	add_theme_stylebox_override("panel", card_style(_accent, compact))
	badge_label.text = ("MAX · %s" % badge_text(id, tier) if max_t else "%s → %s" % [badge_text(id, tier), badge_text(id, next_t)]) if is_upg else str(_opt(opts, "badge", badge_text(id, tier)))
	role_label.text = ("BENCH" if max_t else "") if is_upg else role_tag(id)
	badge_label.add_theme_color_override("font_color", _accent)
	badge.add_theme_stylebox_override("panel", badge_style(_accent))
	role_label.visible = not role_label.text.is_empty()
	_apply_icon(id, d)
	name_label.text = display_name(id)
	name_label.add_theme_color_override("font_color", name_color(id, disp_t))
	var rows := stat_rows(id, tier, opts)
	var vw := 76.0 if (is_upg and not max_t) else 44.0
	for i: int in _rows.size():
		_rows[i].value.custom_minimum_size.x = vw
		_rows[i].row.visible = i < rows.size()
		if i < rows.size():
			_rows[i].label.text = rows[i].name
			_rows[i].bar.value = rows[i].ratio
			_rows[i].bar.color = rows[i].color
			_rows[i].value.text = rows[i].value
	if is_upg and not max_t and d and d.kind == ItemDefinition.Kind.GUN:
		trait_label.text = "+ FREE MAG REFILL (%d RDS)" % ItemCatalog.effective_mag_for_weapon(d.weapon, next_t)
		trait_label.add_theme_color_override("font_color", RunTheme.ACID)
	else:
		trait_label.text = traits(id)
		trait_label.add_theme_color_override("font_color", CURSED_TINT if d and d.is_cursed() else RunTheme.CYAN)
	trait_label.visible = not trait_label.text.is_empty()
	_apply_footer(d, opts)
	queue_redraw()


func clear(message := EMPTY_TEXT) -> void:
	item_id = ""
	item_tier = 0
	_empty = true
	_accent = Color(RunTheme.MUTED, 0.45)
	for node: Control in _item_nodes:
		node.visible = false
	_empty_label.text = message
	_empty_label.visible = true
	add_theme_stylebox_override("panel", card_style(_accent, compact))
	queue_redraw()


func _apply_icon(id: String, d: ItemDefinition) -> void:
	_icon_tex.visible = id != AMMO_BOX and d != null and d.icon != null
	_icon_glyph.visible = id == AMMO_BOX
	_icon_fallback.visible = not _icon_tex.visible and not _icon_glyph.visible
	if _icon_glyph.visible:
		_icon_glyph.kind = "ammo"
		_icon_glyph.color = RunTheme.AMBER
	elif _icon_tex.visible:
		_icon_tex.texture = d.icon
	else:
		_icon_fallback.text = id.left(3).to_upper()


func _show_price(price: int, tint: Color) -> void:
	_price_gear.color = tint
	_price_label.text = str(price)
	_price_label.add_theme_color_override("font_color", tint)
	_price_box.add_theme_stylebox_override("panel", badge_style(tint))
	_price_box.visible = true


func _apply_footer(d: ItemDefinition, opts: Dictionary) -> void:
	var src := str(_opt(opts, "source", ""))
	var meta := ""
	var col := RunTheme.MUTED
	var is_gun := d != null and d.kind == ItemDefinition.Kind.GUN
	_price_box.visible = false
	match src:
		"vending":
			var price := int(_opt(opts, "price", 0))
			var aff := bool(_opt(opts, "affordable", true))
			var full := bool(_opt(opts, "pouch_full", false))
			_show_price(price, RunTheme.AMBER if (aff and not full) else RunTheme.DANGER)
			if full or not aff:
				meta = "FULL" if full else "SHORT"
				col = RunTheme.DANGER
			elif bool(_opt(opts, "swap", false)):
				meta = "SWAP"
				col = RunTheme.AMBER
			else:
				meta = "x%d" % d.spawn_count if (d and d.spawn_count > 1 and not is_gun) else "BUY"
				col = RunTheme.ACID
		"pickup":
			if bool(_opt(opts, "pouch_full", false)):
				meta = "POUCH FULL"
				col = RunTheme.DANGER
			else:
				var verb := "SWAP" if bool(_opt(opts, "swap", false)) else "TAKE"
				col = RunTheme.AMBER if verb == "SWAP" else RunTheme.ACID
				meta = verb if (is_gun and d.ammo_type.is_empty()) else ("%s · %d RDS" % [verb, int(_opt(opts, "count", 0))] if is_gun else "%s x%d" % [verb, int(_opt(opts, "count", 1))])
		"upgrade":
			if bool(_opt(opts, "max_tier", item_tier >= ItemCatalog.MAX_TIER)):
				meta = "FULLY UPGRADED"
				col = RunTheme.CYAN
			else:
				var price := int(_opt(opts, "price", 0))
				var scrap := int(_opt(opts, "scrap", 0))
				var aff := bool(_opt(opts, "affordable", scrap >= price))
				_show_price(price, RunTheme.AMBER if aff else RunTheme.DANGER)
				meta = "READY TO UPGRADE" if aff else "SHORT %d SCRAP" % maxi(1, price - scrap)
				col = RunTheme.ACID if aff else RunTheme.DANGER
		"inventory":
			if is_gun and not d.ammo_type.is_empty():
				var res := int(_opt(opts, "reserve", 0))
				var cap := int(_opt(opts, "reserve_cap", ItemCatalog.CAPS[d.ammo_type] if ItemCatalog.CAPS.has(d.ammo_type) else 0))
				var ld := int(_opt(opts, "count", 0))
				meta = "MAG %d/%d  ·  RES %d/%d" % [ld, ItemCatalog.effective_mag_for_weapon(d.weapon, item_tier), res, cap]
				col = RunTheme.DANGER if res <= 0 and ld <= 0 else RunTheme.PAPER
			elif d and not is_gun:
				meta = "QTY x%d" % int(_opt(opts, "count", 1))
				col = RunTheme.PAPER
	_meta_label.text = meta
	_meta_label.add_theme_color_override("font_color", col)
	_footer.visible = not meta.is_empty() or _price_box.visible


func _ign(c: Control) -> Control:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _build() -> void:
	var tall := layout == Layout.TALL
	var ms := 15 if compact else 16
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 6 if tall else 4)
	add_child(_ign(content))
	_header = HBoxContainer.new()
	_header.add_theme_constant_override("separation", 6)
	badge = PanelContainer.new()
	badge.custom_minimum_size = Vector2(28, 0)
	_header.add_child(_ign(badge))
	badge_label = FrontEndTheme.label("", 16 if tall else ms, RunTheme.AMBER, 0)
	badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(badge_label)
	role_label = FrontEndTheme.label("", ms, RunTheme.MUTED, 0)
	role_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	role_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	role_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	role_label.clip_text = true
	_header.add_child(role_label)
	_build_icon_well(60.0 if tall else (40.0 if compact else 48.0), tall)
	name_label = FrontEndTheme.label("", 25 if tall else (21 if compact else 24), RunTheme.PAPER, 2)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var top_node := _mount_header(tall, 60.0 if tall else (40.0 if compact else 48.0))
	_divider = FrontEndTheme.hairline(Color(RunTheme.MUTED, 0.22), 1.0)
	content.add_child(_divider)
	var stats := VBoxContainer.new()
	stats.add_theme_constant_override("separation", 4 if tall else 2)
	content.add_child(_ign(stats))
	var dummy := StatSpec.new("-", 0.5, "-", RunTheme.CYAN)
	for _i: int in STAT_ROWS:
		_rows.append(build_stat_row(stats, dummy, ms, 10 if compact else 12))
	trait_label = FrontEndTheme.label("", ms, RunTheme.CYAN, 0)
	trait_label.clip_text = true
	trait_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	trait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if tall else HORIZONTAL_ALIGNMENT_LEFT
	content.add_child(trait_label)
	_build_footer(ms)
	_empty_label = FrontEndTheme.label("", 18, Color(RunTheme.MUTED, 0.6), 0)
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_label.custom_minimum_size = Vector2(COMPACT_WIDTH - 40.0, 0)
	content.add_child(_empty_label)
	if tall:
		_item_nodes = [_header, icon_well, name_label, _divider, stats, trait_label, _footer]
	else:
		_divider.visible = false
		_item_nodes = [top_node, stats, trait_label, _footer]


func _build_icon_well(side: float, tall: bool) -> void:
	icon_well = PanelContainer.new()
	icon_well.add_theme_stylebox_override("panel", icon_well_style())
	var center := CenterContainer.new()
	icon_well.add_child(_ign(center))
	_icon_tex = TextureRect.new()
	_icon_tex.custom_minimum_size = Vector2(side, side)
	_icon_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	center.add_child(_ign(_icon_tex))
	_icon_glyph = GameIcon.new()
	_icon_glyph.custom_minimum_size = Vector2(side, side) * 0.78
	center.add_child(_ign(_icon_glyph))
	_icon_fallback = FrontEndTheme.label("", 24 if tall else 20, RunTheme.CYAN, 0)
	center.add_child(_icon_fallback)


func _mount_header(tall: bool, side: float) -> Control:
	if tall:
		content.add_child(_ign(_header))
		icon_well.custom_minimum_size = Vector2(0, 78)
		content.add_child(_ign(icon_well))
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		content.add_child(name_label)
		return _header
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	content.add_child(_ign(row))
	icon_well.custom_minimum_size = Vector2(side + 8.0, side + 8.0)
	icon_well.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_ign(icon_well))
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 1)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_ign(words))
	words.add_child(_ign(_header))
	words.add_child(name_label)
	return row


func _build_footer(ms: int) -> void:
	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override("separation", 6)
	content.add_child(_ign(_footer))
	_meta_label = FrontEndTheme.label("", ms + 1, RunTheme.MUTED, 0)
	_meta_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_meta_label.clip_text = true
	_meta_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_meta_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_footer.add_child(_meta_label)
	_price_box = PanelContainer.new()
	_footer.add_child(_ign(_price_box))
	var pr := HBoxContainer.new()
	pr.add_theme_constant_override("separation", 4)
	_price_box.add_child(_ign(pr))
	_price_gear = GameIcon.new()
	_price_gear.kind = "scrap"
	_price_gear.color = RunTheme.AMBER
	_price_gear.custom_minimum_size = Vector2(15, 15)
	_price_gear.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pr.add_child(_ign(_price_gear))
	_price_label = FrontEndTheme.label("", ms + 2, RunTheme.AMBER, 0)
	pr.add_child(_price_label)
