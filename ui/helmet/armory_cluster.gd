class_name HelmetArmoryCluster
extends Control
## Bottom-right 1987 hazmat visor ordnance readout:
## - Phosphor magazine count + dim reserve digits
## - Integrated etched chamber pips + reload sweep (ui/ammo_pips.gd)
## - Brief stencil weapon callsign on switch/unlock (fades out cleanly)
## - Pure icon + key-cap tactical cue row (jam, pouch throw/stow, charge, cursed)

const SIZE := Vector2(216.0, 102.0)

var pips: Control

var _clock := 0.0
var _is_gun := true
var _count := 0
var _mag := 1
var _reserve := -1
var _reloading := false
var _reload_prog := 0.0
var _jammed := false
var _low := false
var _charging := false
var _charge_prog := 0.0
var _cursed := false
var _legendary := false
var _has_charge := false

var _weapon_name := ""
var _weapon_color := BroadcastUI.HELMET_AMBER
var _name_alpha := 0.0
var _tier := 0
var _tier_label := ""
var _tier_color := BroadcastUI.HELMET_AMBER

var _pouch_id := ""
var _fire_key := "LMB"
var _pouch_key := ""
var _reload_key := "R"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE
	pips = preload("res://ui/ammo_pips.gd").new()
	pips.position = Vector2(14.0, 74.0)
	pips.size = Vector2(SIZE.x - 24.0, 18.0)
	add_child(pips)


func update_state(delta: float, params: Dictionary) -> void:
	_clock += delta
	_is_gun = bool(params.get("is_gun", true))
	_count = int(params.get("count", 0))
	_mag = maxi(1, int(params.get("mag", 1)))
	_reserve = int(params.get("reserve", -1))
	_reloading = bool(params.get("reloading", false))
	_reload_prog = float(params.get("reload_progress", 0.0))
	_jammed = bool(params.get("jammed", false))
	_low = bool(params.get("low", false))
	_charging = bool(params.get("charging", false))
	_charge_prog = float(params.get("charge_progress", 0.0))
	_cursed = bool(params.get("cursed", false))
	_legendary = bool(params.get("legendary", false))
	_has_charge = bool(params.get("has_charge", false))
	_weapon_name = str(params.get("weapon_name", ""))
	_weapon_color = params.get("weapon_color", BroadcastUI.HELMET_AMBER)
	_name_alpha = clampf(float(params.get("name_alpha", 0.0)), 0.0, 1.0)
	_tier = int(params.get("tier", 0))
	_tier_label = str(params.get("tier_label", ""))
	_tier_color = params.get("tier_color", BroadcastUI.HELMET_AMBER)
	_pouch_id = str(params.get("pouch_id", ""))
	if FrontEndTheme.touch_glyphs():
		# Touch: FIRE throws a readied pouch, tapping its cell stows it again.
		_fire_key = "FIRE"
		_pouch_key = "TAP" if not _pouch_id.is_empty() else ""
		_reload_key = "RELOAD"
	else:
		_fire_key = BroadcastUI.input_hint("fire")
		_pouch_key = BroadcastUI.input_hint(ItemCatalog.POUCH_ACTIONS[_pouch_id]) if not _pouch_id.is_empty() and ItemCatalog.POUCH_ACTIONS.has(_pouch_id) else ""
		_reload_key = BroadcastUI.input_hint("reload")

	pips.visible = _is_gun
	pips.rounds = _count
	pips.capacity = _mag if _is_gun else 0
	pips.reload_progress = _reload_prog if _reloading else 0.0
	if pips.get("jammed") != null:
		pips.set("jammed", _jammed)
	if pips.get("low") != null:
		pips.set("low", _low)
	queue_redraw()


func _draw() -> void:
	var pulse := 1.0 if Settings.reduced_flash else 0.55 + 0.45 * sin(_clock * 10.0)
	var right_x := SIZE.x - 10.0
	var accent := BroadcastUI.HELMET_RED if _jammed else (BroadcastUI.HELMET_AMBER if _low else BroadcastUI.HELMET_CYAN)

	# Thin right-edge visor registration bracket (no opaque box!).
	draw_line(Vector2(SIZE.x - 1.0, 10.0), Vector2(SIZE.x - 1.0, SIZE.y - 6.0), Color(accent, 0.65), 1.0, true)
	draw_line(Vector2(SIZE.x - 11.0, 10.0), Vector2(SIZE.x - 1.0, 10.0), Color(accent, 0.65), 1.0, true)
	draw_line(Vector2(SIZE.x - 11.0, SIZE.y - 6.0), Vector2(SIZE.x - 1.0, SIZE.y - 6.0), Color(accent, 0.65), 1.0, true)

	# --- Row 1 (top): Weapon tier stamp (left) + tactical cue (right) ---
	var cue_y := 6.0
	if _is_gun and _pouch_id.is_empty() and not _tier_label.is_empty() and (_tier > 0 or _cursed or _legendary):
		var t_alpha := 0.96 if (_tier > 0 or _cursed or _legendary) else 0.55
		var tcol := Color(_tier_color, t_alpha)
		var tw := BroadcastUI.FONT.get_string_size(_tier_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var pill := Rect2(14.0, cue_y + 1.0, tw + 12.0, 15.0)
		draw_rect(pill, Color(tcol, 0.16))
		draw_rect(Rect2(pill.position.x, pill.position.y, 2.0, pill.size.y), tcol)
		draw_rect(pill, Color(tcol, 0.45), false, 1.0)
		BroadcastUI.helmet_draw_text(self, Vector2(pill.position.x + 6.0, cue_y + 13.0), _tier_label, 14, tcol, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.22)
	var touch_caps := FrontEndTheme.touch_glyphs()
	if _jammed and touch_caps:
		# Word caps are wider than key letters: lay them out right to left.
		var jcol := Color(BroadcastUI.HELMET_RED, pulse)
		var x := right_x - _cap_width(_reload_key, 14)
		BroadcastUI.helmet_draw_key_cap(self, Vector2(x, cue_y), _reload_key, 14, jcol)
		GameIcon.helmet_draw_glyph(self, Vector2(x - 12.0, cue_y + 8.0), "jam", jcol, 14.0)
	elif not _pouch_id.is_empty() and touch_caps:
		var pcol := BroadcastUI.HELMET_CYAN
		var x := right_x - _cap_width(_pouch_key, 13)
		BroadcastUI.helmet_draw_key_cap(self, Vector2(x, cue_y), _pouch_key, 13, BroadcastUI.HELMET_AMBER_DIM)
		GameIcon.helmet_draw_glyph(self, Vector2(x - 10.0, cue_y + 8.0), "drop_arrow", BroadcastUI.HELMET_AMBER_DIM, 11.0)
		x -= 22.0 + _cap_width(_fire_key, 13)
		BroadcastUI.helmet_draw_key_cap(self, Vector2(x, cue_y), _fire_key, 13, pcol)
		GameIcon.helmet_draw_glyph(self, Vector2(x - 10.0, cue_y + 8.0), "ready", pcol, 10.0)
	elif _jammed:
		var jcol := Color(BroadcastUI.HELMET_RED, pulse)
		var kw := BroadcastUI.helmet_draw_key_cap(self, Vector2(right_x - 24.0, cue_y), _reload_key, 14, jcol)
		GameIcon.helmet_draw_glyph(self, Vector2(right_x - kw - 18.0, cue_y + 8.0), "jam", jcol, 14.0)
	elif not _pouch_id.is_empty():
		var pcol := BroadcastUI.HELMET_CYAN
		var kw2 := BroadcastUI.helmet_draw_key_cap(self, Vector2(right_x - 22.0, cue_y), _pouch_key, 13, BroadcastUI.HELMET_AMBER_DIM)
		GameIcon.helmet_draw_glyph(self, Vector2(right_x - kw2 - 14.0, cue_y + 8.0), "drop_arrow", BroadcastUI.HELMET_AMBER_DIM, 11.0)
		var kw1 := BroadcastUI.helmet_draw_key_cap(self, Vector2(right_x - kw2 - 58.0, cue_y), _fire_key, 13, pcol)
		GameIcon.helmet_draw_glyph(self, Vector2(right_x - kw2 - kw1 - 46.0, cue_y + 8.0), "ready", pcol, 10.0)
	elif _has_charge:
		# Compact capacitor charge bar + lightning glyph.
		var bar_w := 54.0
		var bx := right_x - bar_w
		var ccol := BroadcastUI.HELMET_AMBER if _charge_prog >= 1.0 else BroadcastUI.HELMET_CYAN
		draw_rect(Rect2(bx, cue_y + 5.0, bar_w, 5.0), Color(BroadcastUI.HELMET_RIM, 0.5))
		draw_rect(Rect2(bx, cue_y + 5.0, bar_w * clampf(_charge_prog, 0.0, 1.0), 5.0), ccol)
		draw_rect(Rect2(bx, cue_y + 5.0, bar_w, 5.0), Color(ccol, 0.6), false, 1.0)
		GameIcon.helmet_draw_glyph(self, Vector2(bx - 10.0, cue_y + 7.5), "static", ccol, 13.0)
	elif _cursed:
		# Cursed suit-leak warning icon pip only.
		GameIcon.helmet_draw_glyph(self, Vector2(right_x - 8.0, cue_y + 8.0), "leak", Color(BroadcastUI.HELMET_RED, pulse), 14.0)

	# --- Row 2: Transient stencil weapon callsign (visible only briefly on switch/unlock) ---
	if _name_alpha > 0.01 and not _weapon_name.is_empty():
		var nc := Color(_weapon_color, _name_alpha)
		BroadcastUI.helmet_draw_text(self, Vector2(8.0, 34.0), _weapon_name, 17, nc, HORIZONTAL_ALIGNMENT_RIGHT, right_x - 8.0, 0.22)
		# Thin tier underline under callsign.
		draw_line(Vector2(right_x - 88.0, 37.0), Vector2(right_x, 37.0), Color(_weapon_color, _name_alpha * 0.55), 1.0)

	# --- Row 3: Primary phosphor magazine readout + reserve ---
	var ammo_col := BroadcastUI.HELMET_RED if _jammed else (BroadcastUI.HELMET_AMBER if _low else BroadcastUI.HELMET_PAPER)
	var main_str := str(_count) if _is_gun else "x%d" % _count
	var res_str := "/%d" % _reserve if _reserve >= 0 else ""

	var res_w := BroadcastUI.FONT.get_string_size(res_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x if not res_str.is_empty() else 0.0
	var main_w := BroadcastUI.FONT.get_string_size(main_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 42).x
	var res_x := right_x - res_w
	var main_x := res_x - main_w - (6.0 if not res_str.is_empty() else 0.0)

	# Small cartridge / reload icon to the left of the digits.
	var icon_x := main_x - 16.0
	if _reloading:
		GameIcon.helmet_draw_glyph(self, Vector2(icon_x, 56.0), "reload", BroadcastUI.HELMET_CYAN, 16.0)
	elif _is_gun:
		GameIcon.helmet_draw_glyph(self, Vector2(icon_x, 56.0), "ammo", Color(ammo_col, 0.8), 15.0)

	BroadcastUI.helmet_draw_text(self, Vector2(main_x, 68.0), main_str, 42, ammo_col, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.34)
	if not res_str.is_empty():
		BroadcastUI.helmet_draw_text(self, Vector2(res_x, 66.0), res_str, 20, Color(BroadcastUI.HELMET_AMBER, 0.72), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.16)


## Width helmet_draw_key_cap() gives `glyph` at `font_size`.
static func _cap_width(glyph: String, font_size: int) -> float:
	var h := float(font_size) + 3.0
	return maxf(BroadcastUI.FONT.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 9.0, h)
