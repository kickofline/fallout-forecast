class_name ItemHotbar
extends Control
## Five item slots tucked into the lower hazmat visor chin curve.
## Etched phosphor corner brackets (no opaque boxes or floating text prompts),
## tier underline, consumable stack count, belt pouches (Frag / Shield Dome),
## scrap counter, and a compact [TAB]+[pack] icon cue for the loadout menu.

const FONT := preload("res://assets/fonts/VT323-Regular.ttf")
const CELL := Vector2(68, 64)
const GAP := 5
## Whole hotbar: 5 cells and 4 gaps (360 x 64 px in the 960x720 viewport).
const SIZE := Vector2(CELL.x * 5 + GAP * 4, CELL.y)
const TOUCH_SIZE := Vector2(CELL.x * 7 + GAP * 6, CELL.y)
## Touch: every cell's hit column is at least this many CSS px wide.
const TOUCH_PITCH_CSS := 44.0
## Gap between the hotbar's bottom edge and the bottom of the viewport.
const BOTTOM_GAP := 32.0
## Touch sits lower (its hit columns run to the screen edge anyway), leaving
## room above the bigger cells for radio subtitles and prompts.
const TOUCH_BOTTOM_GAP := 12.0
## Touch hit columns reach this far above the cells (viewport units at scale 1).
const TOUCH_REACH := 14.0
const INK := Color(0.03, 0.055, 0.075, 0.88)
## Pouch rows right of the slots: [key] icon count/cap.
const POUCHES := ["frag", "shield_dome"]
const POUCH_COLORS := {"frag": BroadcastUI.HELMET_AMBER, "shield_dome": BroadcastUI.HELMET_CYAN}
const POUCH_ROW := 21.0
const POUCH_ICON := 18.0
const MUTED := Color("#6a848d")

var _state: Array = []
var _flash := 0.0
var _pouch: Array = []
var _active_pouch := ""
var _touch_layout := false
var _pouch_flash: Dictionary = {"frag": 0.0, "shield_dome": 0.0}
var _scrap_icon := GameIcon.new()
var _show_loadout_cue := false
var _loadout_key := "TAB"


func _ready() -> void:
	_scrap_icon.kind = "scrap"
	_scrap_icon.color = BroadcastUI.HELMET_AMBER
	_scrap_icon.size = Vector2(14, 14)
	_scrap_icon.position = Vector2(SIZE.x + 8, CELL.y - 17)
	add_child(_scrap_icon)


func set_touch_layout(enabled: bool) -> void:
	_touch_layout = enabled
	var width := TOUCH_SIZE.x if enabled else SIZE.x
	_scrap_icon.position.x = width + 8
	queue_redraw()


func set_loadout_cue(can_open: bool, key: String) -> void:
	var short_key := key.split("/")[0].strip_edges()
	if _show_loadout_cue != can_open or _loadout_key != short_key:
		_show_loadout_cue = can_open
		_loadout_key = short_key
		queue_redraw()


## Touch layout scale: big enough that each cell's hit column is
## TOUCH_PITCH_CSS wide, never smaller than the desktop hotbar.
static func touch_scale(units_per_css: float) -> float:
	return maxf(1.0, TOUCH_PITCH_CSS * units_per_css / (CELL.x + GAP))


## Viewport rect the touch hotbar's hit columns cover: the seven cells, their
## gaps, a little above them and everything below them to the screen edge.
static func touch_band(view_size: Vector2, units_per_css: float) -> Rect2:
	var s := touch_scale(units_per_css)
	var width := (TOUCH_SIZE.x + GAP) * s
	var top := view_size.y - TOUCH_BOTTOM_GAP - (CELL.y + TOUCH_REACH) * s
	return Rect2(view_size.x * 0.5 - width * 0.5, top, width, view_size.y - top)


func touch_cell_at(viewport_position: Vector2) -> int:
	if not _touch_layout or not is_visible_in_tree() or _state.is_empty():
		return -1
	var to_local := get_global_transform().affine_inverse()
	var at := to_local * viewport_position
	# Hit columns run from just above the cells to the bottom of the screen.
	var bottom := (to_local * Vector2(viewport_position.x, get_viewport_rect().size.y)).y
	for i in WeaponHolder.SLOT_COUNT + POUCHES.size():
		var column := Rect2(Vector2(i * (CELL.x + GAP) - GAP * 0.5, -TOUCH_REACH), Vector2(CELL.x + GAP, bottom + TOUCH_REACH))
		if column.has_point(at):
			return i
	return -1


func select_touch_cell(index: int, holder: WeaponHolder) -> void:
	if holder == null:
		return
	if index < WeaponHolder.SLOT_COUNT:
		holder.select_slot(index)
	else:
		holder.select_pouch(POUCHES[index - WeaponHolder.SLOT_COUNT])


func refresh(holder: WeaponHolder) -> void:
	var data: Array = [holder.current, holder.scrap, holder.active_pouch]
	for item: ItemInstance in holder.slots:
		data.append([item.id, item.tier, item.count] if item else [])
	if _state != data:
		_state = data
		_active_pouch = holder.active_pouch
		queue_redraw()
	var pouch: Array = []
	for id: String in POUCHES:
		pouch.append(holder.pouch_count(id))
	if _pouch != pouch:
		if _pouch.size() == pouch.size():
			for i in POUCHES.size():
				if pouch[i] != _pouch[i]:
					_pouch_flash[POUCHES[i]] = 0.9 if pouch[i] > _pouch[i] else 0.35
		_pouch = pouch
		queue_redraw()


## Belt pouch counts, so the HUD can wake the hotbar when they change.
func pouch_key() -> Array:
	return _pouch


## Slot contents without the selection or scrap, so the HUD can tell a pickup
## or swap apart from ammo ticking down.
func state_key() -> Array:
	return _state.slice(3).map(func(item): return item.slice(0, 2) if item is Array and not item.is_empty() else [])


## Pulse the selected cell (unlocks, pickups).
func flash() -> void:
	_flash = 1.2


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		queue_redraw()
	for id: String in POUCHES:
		if _pouch_flash[id] > 0.0:
			_pouch_flash[id] = maxf(0.0, _pouch_flash[id] - delta)
			queue_redraw()


func _draw() -> void:
	if _state.is_empty():
		return
	# Subtle curved visor hairline beneath the rack.
	var total_w := TOUCH_SIZE.x if _touch_layout else SIZE.x
	draw_line(Vector2(0.0, CELL.y + 4.0), Vector2(total_w, CELL.y + 4.0), Color(BroadcastUI.HELMET_CYAN, 0.24), 1.0)

	# Scrap readout at right end.
	var scrap_text := str(_state[1])
	var scrap_at := _scrap_icon.position + Vector2(18.0, 12.0)
	BroadcastUI.helmet_draw_text(self, scrap_at, scrap_text, 19, BroadcastUI.HELMET_AMBER, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.22)

	if _touch_layout:
		_draw_touch_pouches()
	else:
		_draw_pouches()

	# Compact [TAB] + pack glyph tucked neatly at bottom-left when loadout can open (no floating sentence!).
	if _show_loadout_cue and not _touch_layout:
		var cap_col := Color(BroadcastUI.HELMET_CYAN, 0.72)
		var kw := BroadcastUI.helmet_draw_key_cap(self, Vector2(0.0, CELL.y + 8.0), _loadout_key, 12, cap_col)
		GameIcon.helmet_draw_glyph(self, Vector2(kw + 10.0, CELL.y + 15.0), "pack", cap_col, 13.0)

	for i in WeaponHolder.SLOT_COUNT:
		var selected: bool = _active_pouch.is_empty() and _state[0] == i
		# Gentle parabolic visor curvature along the 5 slots (outer slots sit 2px higher).
		var u := (float(i) - 2.0) / 2.0
		var curve_y := -2.5 * u * u
		var at := Vector2(float(i) * (CELL.x + GAP), (-4.0 if selected else 0.0) + curve_y)
		var rect := Rect2(at, CELL)
		var item: Array = _state[i + 3]
		var color := MUTED if item.is_empty() else ItemCatalog.tier_color(item[0], item[1])

		if selected:
			draw_rect(rect, Color(color, 0.12))
			var outline := BroadcastUI.HELMET_AMBER.lerp(BroadcastUI.HELMET_CYAN, 1.0 - _flash / 1.2) if _flash > 0.0 else BroadcastUI.HELMET_AMBER
			draw_rect(rect, Color(outline, 0.45), false, 1.0)
			BroadcastUI.helmet_draw_brackets(self, rect, outline, 10.0, 1.8)
			# Small active visor lock pip centered on top edge.
			var mid_x := at.x + CELL.x * 0.5
			draw_colored_polygon(PackedVector2Array([
				Vector2(mid_x - 3.5, at.y - 4.0),
				Vector2(mid_x + 3.5, at.y - 4.0),
				Vector2(mid_x, at.y - 0.5),
			]), outline)
		else:
			draw_rect(rect, Color(BroadcastUI.HELMET_RIM, 0.16))
			BroadcastUI.helmet_draw_brackets(self, rect, Color(BroadcastUI.HELMET_CYAN_DIM, 0.58), 6.0, 1.0)

		# Tiny etched slot numeral in upper-left.
		var num_col := BroadcastUI.HELMET_AMBER if selected else Color(BroadcastUI.HELMET_CYAN, 0.52)
		BroadcastUI.helmet_draw_text(self, at + Vector2(5.0, 14.0), str(i + 1), 13, num_col, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.12)

		if item.is_empty():
			draw_line(at + Vector2(26.0, 32.0), at + Vector2(42.0, 32.0), Color(BroadcastUI.HELMET_CYAN_DIM, 0.4), 1.0)
			continue

		# Crisp tier bar at bottom of cell + tier pips in upper-right for upgraded guns.
		draw_rect(Rect2(at + Vector2(6.0, CELL.y - 5.0), Vector2(CELL.x - 12.0, 2.0)), color)
		var tier_val := int(item[1])
		if tier_val > 0:
			var pip_col: Color = ItemCatalog.TIER_COLORS[ItemCatalog.clamp_tier(tier_val)]
			for p in mini(tier_val, ItemCatalog.MAX_TIER):
				var px := at.x + CELL.x - 8.0 - float(p) * 5.0
				draw_rect(Rect2(px, at.y + 5.0, 3.0, 4.0), pip_col)
		var definition := ItemCatalog.definition(item[0])
		var alpha := 1.0 if selected else 0.72
		if definition.icon:
			draw_texture_rect(definition.icon, Rect2(at + Vector2(14.0, 8.0), Vector2(40.0, 40.0)), false, Color(1, 1, 1, alpha))
		else:
			var initials := ""
			for word in definition.display_name.split(" "):
				initials += word.left(1)
			BroadcastUI.helmet_draw_text(self, at + Vector2(15.0, 36.0), initials.to_upper(), 22, Color(color, alpha), HORIZONTAL_ALIGNMENT_CENTER, 38.0, 0.15)
		if definition.ammo_type.is_empty():
			BroadcastUI.helmet_draw_text(self, at + Vector2(CELL.x - 28.0, CELL.y - 10.0), str(item[2]), 18, color, HORIZONTAL_ALIGNMENT_RIGHT, 22.0, 0.18)


func _draw_touch_pouches() -> void:
	if _pouch.size() != POUCHES.size():
		return
	for i in POUCHES.size():
		var id: String = POUCHES[i]
		var at := Vector2(float(WeaponHolder.SLOT_COUNT + i) * (CELL.x + GAP), 0.0)
		var rect := Rect2(at, CELL)
		var held := id == _active_pouch
		var color: Color = POUCH_COLORS[id] if _pouch[i] > 0 else MUTED
		draw_rect(rect, Color(BroadcastUI.HELMET_RIM, 0.55))
		draw_rect(rect, Color(color, 0.65 if held else 0.35), false, 1.0)
		BroadcastUI.helmet_draw_brackets(self, rect, Color(color, 0.95 if held else 0.65), 8.0, 1.8 if held else 1.0)
		var icon := ItemCatalog.definition(id).icon
		if icon:
			draw_texture_rect(icon, Rect2(at + Vector2(13.0, 7.0), Vector2(42.0, 42.0)), false, Color(1, 1, 1, 1.0 if _pouch[i] > 0 else 0.45))
		BroadcastUI.helmet_draw_text(self, at + Vector2(0.0, 58.0), str(_pouch[i]), 19, color, HORIZONTAL_ALIGNMENT_CENTER, CELL.x, 0.15)


func _draw_pouches() -> void:
	if _pouch.size() != POUCHES.size():
		return
	for i in POUCHES.size():
		var id: String = POUCHES[i]
		var count: int = _pouch[i]
		var cap := ItemCatalog.pouch_cap(id)
		var stocked := count > 0
		var held := _active_pouch == id
		var pulse: float = _pouch_flash[id]
		var accent: Color = POUCH_COLORS[id]
		var color := accent.lerp(BroadcastUI.HELMET_PAPER, clampf(pulse, 0.0, 1.0) * 0.6) if stocked else MUTED
		var alpha := 1.0 if stocked else 0.42
		var x := SIZE.x + 8.0
		var y := float(i) * POUCH_ROW
		if held:
			var row_rect := Rect2(Vector2(x - 3.0, y), Vector2(82.0, POUCH_ROW - 1.0))
			draw_rect(row_rect, Color(accent, 0.16))
			BroadcastUI.helmet_draw_brackets(self, row_rect, BroadcastUI.HELMET_AMBER, 5.0, 1.2)
		var key := BroadcastUI.input_hint(ItemCatalog.POUCH_ACTIONS[id])
		var key_col := BroadcastUI.HELMET_AMBER if held else Color(BroadcastUI.HELMET_CYAN, 0.85 if stocked else 0.4)
		var kw := BroadcastUI.helmet_draw_key_cap(self, Vector2(x, y + 1.0), key, 12, key_col)
		x += kw + 4.0
		var icon_rect := Rect2(Vector2(x, y + (POUCH_ROW - POUCH_ICON) * 0.5 - 1.0), Vector2.ONE * POUCH_ICON)
		if pulse > 0.0:
			draw_rect(icon_rect.grow(2.0), Color(accent, 0.4 * clampf(pulse, 0.0, 1.0)), false, 1.0)
		var definition := ItemCatalog.definition(id)
		if definition and definition.icon:
			draw_texture_rect(definition.icon, icon_rect, false, Color(1, 1, 1, alpha) if stocked else Color(0.6, 0.66, 0.68, alpha))
		else:
			draw_rect(icon_rect.grow(-4.0), Color(color, alpha))
		x += POUCH_ICON + 4.0
		var count_text := str(count)
		BroadcastUI.helmet_draw_text(self, Vector2(x, y + 15.0), count_text, 17, color, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.18)
		x += FONT.get_string_size(count_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		var cap_text := "/%d" % cap
		BroadcastUI.helmet_draw_text(self, Vector2(x, y + 15.0), cap_text, 13, Color(MUTED, 0.85 if stocked else 0.45), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.0)
