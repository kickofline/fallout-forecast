class_name HelmetVisorAlert
extends Control
## Two minimal diegetic visor channels:
## 1. Top-center compact instrument alert (distills GameManager.banner strings
##    into [glyph] + short 1-2 word code between thin 1px phosphor hairlines).
## 2. Center-bottom etched interact / reload / bite prompt ([key-cap] [glyph]
##    + crisp 1-2 word noun — never a floating sentence).

const ALERT_SIZE := Vector2(360.0, 32.0)

var _alert_glyph := ""
var _alert_tag := ""
var _alert_color := BroadcastUI.HELMET_AMBER
var _alert_left := 0.0
var _alert_alpha := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = ALERT_SIZE
	size = ALERT_SIZE
	hide()


func show_banner(raw_message: String, color: Color, seconds: float) -> void:
	if raw_message.is_empty():
		return
	var parsed := _distill_banner(raw_message, color)
	_alert_glyph = parsed[0]
	_alert_tag = parsed[1]
	_alert_color = parsed[2]
	_alert_left = minf(seconds, 2.8)
	_alert_alpha = 0.0
	show()
	queue_redraw()


func _process(delta: float) -> void:
	if _alert_left <= 0.0:
		if visible:
			hide()
		return
	_alert_left = maxf(0.0, _alert_left - delta)
	_alert_alpha = minf(minf(1.0, _alert_alpha + delta * 7.0), _alert_left * 2.6)
	if _alert_left <= 0.0:
		hide()
	queue_redraw()


func _draw() -> void:
	if _alert_left <= 0.0 or _alert_alpha <= 0.01:
		return
	var col := Color(_alert_color, _alert_alpha)
	var font := BroadcastUI.FONT
	var fsize := 22
	var tw := font.get_string_size(_alert_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var icon_w := 24.0 if not _alert_glyph.is_empty() else 0.0
	var total_w := icon_w + tw
	var cx := size.x * 0.5
	var x0 := cx - total_w * 0.5
	var line_w := maxf(total_w + 32.0, 120.0)
	var lx0 := cx - line_w * 0.5
	var lx1 := cx + line_w * 0.5

	# Subtle etched phosphor hairlines above and below (no opaque box!).
	draw_line(Vector2(lx0, 3.0), Vector2(lx1, 3.0), Color(col, _alert_alpha * 0.55), 1.0)
	draw_line(Vector2(lx0, size.y - 3.0), Vector2(lx1, size.y - 3.0), Color(col, _alert_alpha * 0.55), 1.0)
	# Tiny corner ticks.
	for sx in [lx0, lx1]:
		draw_line(Vector2(sx, 1.0), Vector2(sx, 6.0), Color(col, _alert_alpha * 0.8), 1.0)
		draw_line(Vector2(sx, size.y - 6.0), Vector2(sx, size.y - 1.0), Color(col, _alert_alpha * 0.8), 1.0)

	if not _alert_glyph.is_empty():
		GameIcon.helmet_draw_glyph(self, Vector2(x0 + 9.0, size.y * 0.5), _alert_glyph, col, 16.0)
	BroadcastUI.helmet_draw_text(self, Vector2(x0 + icon_w, size.y * 0.5 + 7.0), _alert_tag, fsize, col, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.3)


static func _distill_banner(raw: String, color: Color) -> Array:
	var up := raw.strip_edges().to_upper()
	if up.contains("SUPPLY DROP"):
		var grade := up.replace("SUPPLY DROP INBOUND", "").replace("SUPPLY DROP", "").strip_edges()
		var label := (grade + " DROP").strip_edges() if not grade.is_empty() else "DROP"
		return ["drop", label, BroadcastUI.HELMET_AMBER if color == BroadcastUI.PAPER else color]
	if up.contains("CUMULUS"):
		return ["boss", "CUMULUS", BroadcastUI.HELMET_ACID]
	if up.contains("STORM CLEARED"):
		return ["shelter", "CLEAR", BroadcastUI.HELMET_CYAN]
	if up.begins_with("WAVE ") and up.contains("CLEAR"):
		var num := up.replace("WAVE ", "").replace("CLEAR", "").strip_edges()
		return ["ready", "W-0%s CLEAR" % num, BroadcastUI.HELMET_CYAN]
	return ["geiger", up, color]


## Compact diegetic interact prompt drawn beneath the reticle:
## [KEY CAP]  [GLYPH]  SHORT NOUN
class InteractPrompt extends Control:
	var key := ""
	var glyph := ""
	var noun := ""
	var color := BroadcastUI.HELMET_AMBER

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func show_raw(new_key: String, raw_text: String, new_color := BroadcastUI.HELMET_AMBER) -> void:
		var parsed := _distill_prompt(raw_text)
		show_glyph(new_key, parsed[0], parsed[1], new_color)

	func show_glyph(new_key: String, new_glyph: String, new_noun: String, new_color := BroadcastUI.HELMET_AMBER) -> void:
		if new_key != key or new_glyph != glyph or new_noun != noun or new_color != color:
			key = new_key
			glyph = new_glyph
			noun = new_noun
			color = new_color
			queue_redraw()

	func _draw() -> void:
		var font := BroadcastUI.FONT
		var fsize := 18
		var cap_size := 15
		var cap_w := 0.0
		if not key.is_empty():
			cap_w = maxf(font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, cap_size).x + 9.0, float(cap_size) + 3.0) + 7.0
		var icon_w := 20.0 if not glyph.is_empty() else 0.0
		var noun_w := font.get_string_size(noun, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x if not noun.is_empty() else 0.0
		var total_w := cap_w + icon_w + noun_w
		var x := (size.x - total_w) * 0.5
		var cy := size.y * 0.5

		if not key.is_empty():
			BroadcastUI.helmet_draw_key_cap(self, Vector2(x, cy - float(cap_size) * 0.5 - 1.5), key, cap_size, color)
			x += cap_w
		if not glyph.is_empty():
			GameIcon.helmet_draw_glyph(self, Vector2(x + 7.0, cy), glyph, color, 15.0)
			x += icon_w
		if not noun.is_empty():
			BroadcastUI.helmet_draw_text(self, Vector2(x, cy + 6.0), noun, fsize, color, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 0.25)

	static func _distill_prompt(raw: String) -> Array:
		var up := raw.strip_edges().to_upper()
		if up.contains("REVIVE"):
			return ["revive", "REVIVE"]
		if up.contains("DECON") or up.contains("SHOWER"):
			return ["shower", "DECON"]
		if up.contains("SUPPLY") or up.contains("STATION") or up.contains("VEND"):
			return ["supply", "SUPPLY"]
		if up.contains("DROP") or up.contains("CRATE"):
			return ["drop", "DROP"]
		if up.contains("AMMO"):
			return ["ammo", "AMMO"]
		if up.contains("RELOAD"):
			return ["reload", ""]
		if up.contains("ATTACK") or up.contains("BITE"):
			return ["bite", ""]
		if up == "HOLD A GUN":
			return ["jam", "HOLD A GUN"]
		if up == "MAX TIER":
			return ["ready", "MAX TIER"]
		if up.begins_with("UPGRADE"):
			return ["scrap", up]
		if up.begins_with("SHORT"):
			return ["scrap", up]
		if up.contains("FULL"):
			return ["jam", "FULL"]
		if up.begins_with("TAKE ") or up.begins_with("BUY ") or up.begins_with("SWAP "):
			# Strip leading verb; item stat card already shows full item details.
			var parts := up.split(" ", false)
			var short := " ".join(parts.slice(1, mini(parts.size(), 3)))
			return ["supply", short]
		if up.begins_with("HOLD "):
			var parts2 := up.split(" ", false)
			return ["ready", " ".join(parts2.slice(1, mini(parts2.size(), 3)))]
		return ["ready", up.left(14)]
