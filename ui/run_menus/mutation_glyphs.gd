class_name MutationGlyphs
extends RefCounted
## Show-don't-tell visual metadata for all player bio-mutations and enemy storm
## mutations. Replaces multi-word prose sentences with specimen codes,
## directional stat deltas (up/down/special arrows) and gauge fills.
##
## Player mutation delta row schema:
##   {dir: +1 (up) | -1 (down/reduce) | 0 (special/trigger),
##    stat: short uppercase metric,
##    val: crisp numeric or trigger readout,
##    fill: 0..1 bar fill for the mini gauge}

const PLAYER_SPECS := {
	"acid_blood": {
		"code": "BIO-01",
		"deltas": [
			{"dir": 0, "stat": "ON HIT", "val": "ACID BURST", "fill": 0.85},
			{"dir": 1, "stat": "BURN", "val": "AOE", "fill": 0.70},
		],
	},
	"chitin_suit": {
		"code": "BIO-02",
		"deltas": [
			{"dir": 1, "stat": "MAX HP", "val": "+25", "fill": 0.80},
			{"dir": -1, "stat": "RAIN LOSS", "val": "-35%", "fill": 0.72},
		],
	},
	"adrenaline_glands": {
		"code": "BIO-03",
		"deltas": [
			{"dir": 1, "stat": "SPEED", "val": "+18%", "fill": 0.76},
			{"dir": 1, "stat": "JUMP", "val": "+20%", "fill": 0.82},
		],
	},
	"bone_piercer": {
		"code": "BIO-04",
		"deltas": [
			{"dir": 1, "stat": "CRIT", "val": "2.6x", "fill": 0.92},
			{"dir": 1, "stat": "PIERCE", "val": "+1 FOE", "fill": 0.65},
		],
	},
	"reflex_tendons": {
		"code": "BIO-05",
		"deltas": [
			{"dir": 1, "stat": "RELOAD", "val": "+35%", "fill": 0.88},
			{"dir": 1, "stat": "FIRE RATE", "val": "+20%", "fill": 0.72},
		],
	},
	"magnet_hands": {
		"code": "BIO-06",
		"deltas": [
			{"dir": 1, "stat": "PULL RNG", "val": "3.0x", "fill": 0.95},
			{"dir": 1, "stat": "SCRAP", "val": "+25%", "fill": 0.74},
		],
	},
	"voltaic_veins": {
		"code": "BIO-07",
		"deltas": [
			{"dir": 0, "stat": "4TH SHOT", "val": "ARC x2", "fill": 0.90},
			{"dir": 1, "stat": "SHOCK", "val": "CHAIN", "fill": 0.75},
		],
	},
	"vampiric_siphon": {
		"code": "BIO-08",
		"deltas": [
			{"dir": 1, "stat": "KILL HP", "val": "+5", "fill": 0.72},
			{"dir": 1, "stat": "KILL SUIT", "val": "+6%", "fill": 0.78},
		],
	},
	"blast_glands": {
		"code": "BIO-09",
		"deltas": [
			{"dir": 1, "stat": "BLAST", "val": "+30%", "fill": 0.86},
			{"dir": 0, "stat": "ON KILL", "val": "SHOCKWAVE", "fill": 0.75},
		],
	},
	"hydro_skin": {
		"code": "BIO-10",
		"deltas": [
			{"dir": 1, "stat": "RAIN HEAL", "val": "+2.5/S", "fill": 0.82},
			{"dir": 0, "stat": "UNDERTOW", "val": "RESIST", "fill": 0.70},
		],
	},
	"hyper_focus": {
		"code": "BIO-11",
		"deltas": [
			{"dir": 1, "stat": "ADS DMG", "val": "+25%", "fill": 0.85},
			{"dir": -1, "stat": "RECOIL", "val": "TIGHT", "fill": 0.78},
		],
	},
}

const ENEMY_TAGS := {
	"spores": ["DEATH -> ACID CLOUD", "KEEP DISTANCE"],
	"armor": ["FRONT DMG -50%", "FLANK / HEAD"],
	"swarm": ["COUNT x2", "HP 50%"],
	"runners": ["SPEED +40%", "FAST PACK"],
	"splitters": ["DEATH -> SPLIT x2", "SWARM RISK"],
	"conductors": ["ARC LIGHTNING", "CHAINS FOES"],
	"molting": ["HIT 1 -> SHED", "SPEED BURST"],
	"undertow": ["PUDDLES PULL", "STAY DRY"],
	"static_charge": ["SPRINT CHARGE", "SHOCK MELEE"],
	"pressure_front": ["BULLET RESIST", "BLAST WEAK"],
	"false_clearing": ["FAKE CALM", "MARKED ELITE"],
}


static func player_code(id: String) -> String:
	return str(PLAYER_SPECS.get(id, {}).get("code", "BIO-00"))


static func player_deltas(id: String) -> Array:
	return PLAYER_SPECS.get(id, {}).get("deltas", [])


static func enemy_tags(id: String) -> Array:
	return ENEMY_TAGS.get(id, [])


static func compact_summary(id: String, is_enemy := false) -> String:
	if is_enemy:
		var tags := enemy_tags(id)
		return " · ".join(tags) if not tags.is_empty() else ""
	var deltas := player_deltas(id)
	var parts := PackedStringArray()
	for d: Dictionary in deltas:
		var arrow := "▲" if int(d.dir) > 0 else ("▼" if int(d.dir) < 0 else "◆")
		parts.append("%s %s %s" % [arrow, str(d.stat), str(d.val)])
	return "  ".join(parts)


## Draw one compact directional stat-delta gauge row inside `rect`.
static func draw_delta_row(canvas: CanvasItem, rect: Rect2, delta: Dictionary, accent: Color,
		compact := false) -> void:
	if rect.size.x < 40.0 or rect.size.y < 14.0:
		return
	var dir := int(delta.get("dir", 1))
	var stat := str(delta.get("stat", ""))
	var val := str(delta.get("val", ""))
	var fill := float(delta.get("fill", 0.75))

	# Recessed instrument row backing.
	canvas.draw_rect(rect, Color(0.018, 0.030, 0.042, 0.78))
	canvas.draw_rect(Rect2(rect.position, Vector2(2.5, rect.size.y)), accent)

	var x := rect.position.x + 8.0
	var cy := rect.get_center().y
	# Crisp directional geometric arrow (up triangle, down triangle, or diamond bolt).
	if dir > 0:
		var tri := PackedVector2Array([Vector2(x + 4.5, cy - 4.5), Vector2(x + 9.0, cy + 3.5), Vector2(x, cy + 3.5)])
		canvas.draw_colored_polygon(tri, accent)
	elif dir < 0:
		var tri := PackedVector2Array([Vector2(x, cy - 3.5), Vector2(x + 9.0, cy - 3.5), Vector2(x + 4.5, cy + 4.5)])
		canvas.draw_colored_polygon(tri, RunTheme.CYAN)
	else:
		var dia := PackedVector2Array([Vector2(x + 4.5, cy - 5.0), Vector2(x + 9.0, cy), Vector2(x + 4.5, cy + 5.0), Vector2(x, cy)])
		canvas.draw_colored_polygon(dia, RunTheme.AMBER)

	var font_sz := 15 if compact else 17
	var text_y := rect.position.y + rect.size.y * 0.5 + float(font_sz) * 0.28
	var stat_x := x + 14.0
	canvas.draw_string(RunTheme.FONT, Vector2(stat_x, text_y), stat, HORIZONTAL_ALIGNMENT_LEFT, -1, font_sz, RunTheme.MUTED)
	canvas.draw_string(RunTheme.FONT, Vector2(rect.position.x, text_y), val,
		HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 7.0, font_sz + 1, RunTheme.PAPER)

	# Bottom micro-gauge showing relative magnitude.
	var bar_h := 3.0
	var bar_rect := Rect2(rect.position.x + 6.0, rect.end.y - bar_h - 2.0, rect.size.x - 12.0, bar_h)
	RunTheme.draw_segmented_bar(canvas, bar_rect, fill, accent, 10, 1.5)
