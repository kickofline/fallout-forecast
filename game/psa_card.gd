extends Control
## 1987 Civil Defense PSA strip on the loading card: a CD-yellow pictogram tile,
## a verdict stamp (X, check, refill) and stencil words. Cycles through CARDS on
## its own clock; the loader never waits on it.
const SECONDS := 3.4
const INK := Color(0.082, 0.071, 0.051)
const CD_YELLOW := Color(0.89, 0.698, 0.235)
const ACID := Color(0.498, 0.761, 0.227)
const WATER := Color(0.247, 0.655, 0.788)
const NO := Color(0.839, 0.227, 0.184)
const YES := Color(0.247, 0.62, 0.278)
## Pictogram ids and their stencil words, in rotation order.
const CARDS: Array[String] = ["rain_x", "shelter_ok", "puddle_x", "decon_refill", "revive"]
const WORDS: Array[String] = ["ACID RAIN", "SEEK COVER", "STAY DRY", "DECON", "BUDDY UP"]
var card: int = -1
var _left: float = SECONDS
func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	show_card(randi() % CARDS.size())
func show_card(index: int) -> void:
	card = posmod(index, CARDS.size()); _left = SECONDS; queue_redraw()
func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	_left -= delta
	if _left <= 0.0: show_card(card + 1)
func _draw() -> void:
	var tile := Rect2(Vector2(14.0, 4.0), Vector2(170.0, size.y - 8.0))
	draw_rect(tile.grow(3.0), INK)  # Enamel plate with a heavy black rim.
	draw_rect(tile, CD_YELLOW)
	draw_rect(tile.grow(-5.0), Color(INK, 0.9), false, 2.0)
	_pictogram(CARDS[card], tile.grow(-8.0))
	# Right: CD triangle emblem, stencil words, rotation pips.
	var right := tile.end.x + 22.0
	_cd_emblem(Vector2(right + 15.0, 24.0), 14.0)
	draw_string(BroadcastUI.FONT, Vector2(right + 36.0, 31.0), "PSA %02d" % (card + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(BroadcastUI.FRONT_MUTED, 0.9))
	_stencil(WORDS[card], Vector2(right, 84.0), size.x - right - 10.0, 44)
	for i: int in CARDS.size():
		draw_rect(Rect2(Vector2(right + i * 16.0, size.y - 20.0), Vector2(9.0, 9.0)), BroadcastUI.FRONT_AMBER if i == card else Color(BroadcastUI.FRONT_AMBER, 0.22))
## Stencil lettering: each glyph gets a bridge cut through its middle.
func _stencil(text: String, at: Vector2, width: float, font_size: int) -> void:
	var font := BroadcastUI.FONT
	var px := int(font_size * minf(1.0, width / maxf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x, 1.0)))
	var x := at.x
	for ch: String in text:
		var w := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		draw_string(font, Vector2(x, at.y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, px, BroadcastUI.FRONT_AMBER_BRIGHT)
		if ch != " ": draw_rect(Rect2(Vector2(x + w * 0.5 - 1.0, at.y - px * 0.62), Vector2(2.0, px * 0.5)), BroadcastUI.FRONT_GLASS_DEEP)
		x += w
func _cd_emblem(c: Vector2, r: float) -> void:
	draw_circle(c, r, Color(0.114, 0.247, 0.561))
	draw_arc(c, r, 0.0, TAU, 24, BroadcastUI.FRONT_PAPER, 1.5)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.82), c + Vector2(r * 0.72, r * 0.42), c + Vector2(-r * 0.72, r * 0.42)]), BroadcastUI.FRONT_PAPER)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.45), c + Vector2(r * 0.4, r * 0.24), c + Vector2(-r * 0.4, r * 0.24)]), NO)
func _pictogram(kind: String, r: Rect2) -> void:
	var floor_y := r.end.y - 10.0
	var mid := r.get_center().x
	var top := r.position.y
	match kind:
		"rain_x":
			_rain(r, Rect2(r.position, Vector2(r.size.x, floor_y - top)))
			_person(Vector2(mid, floor_y), 1.0)
			_cross(r)
		"shelter_ok":
			_rain(r, Rect2(r.position, Vector2(22.0, floor_y - top)))
			_rain(r, Rect2(Vector2(r.end.x - 22.0, top), Vector2(22.0, floor_y - top)))
			draw_colored_polygon(PackedVector2Array([Vector2(r.position.x + 18.0, top + 44.0), Vector2(mid, top + 22.0),
				Vector2(r.end.x - 18.0, top + 44.0), Vector2(r.end.x - 18.0, top + 50.0), Vector2(r.position.x + 18.0, top + 50.0)]), INK)
			for post_x: float in [r.position.x + 24.0, r.end.x - 29.0]: draw_rect(Rect2(Vector2(post_x, top + 50.0), Vector2(5.0, floor_y - top - 50.0)), INK)
			_shelter_sign(Vector2(mid, top + 12.0), 10.0)
			_person(Vector2(mid - 8.0, floor_y), 0.82)
			_check(Vector2(r.end.x - 22.0, floor_y - 22.0))
		"puddle_x":
			_rain(r, Rect2(r.position, Vector2(r.size.x, 34.0)))
			var pc := Vector2(mid, floor_y - 6.0)
			_ellipse(pc, Vector2(52.0, 10.0), ACID)
			_ellipse(pc, Vector2(52.0, 10.0), INK, false)
			_ellipse(pc, Vector2(30.0, 5.0), Color(INK, 0.5), false)
			# Boot coming down into the water, splashes either side.
			draw_colored_polygon(PackedVector2Array([Vector2(mid - 14.0, top + 18.0), Vector2(mid + 6.0, top + 18.0), Vector2(mid + 6.0, pc.y - 22.0),
				Vector2(mid + 30.0, pc.y - 15.0), Vector2(mid + 30.0, pc.y - 3.0), Vector2(mid - 14.0, pc.y - 3.0)]), INK)
			draw_rect(Rect2(Vector2(mid - 14.0, top + 30.0), Vector2(20.0, 5.0)), CD_YELLOW)
			for side: float in [-1.0, 1.0]:
				for k: int in 2:
					var drop := pc + Vector2(side * (34.0 + k * 10.0), -16.0 - k * 9.0)
					draw_circle(drop, 4.0, INK); draw_circle(drop, 2.5, ACID)
			_cross(r)
		"decon_refill":
			var pipe_x := mid - 6.0
			draw_rect(Rect2(Vector2(r.position.x + 10.0, top + 6.0), Vector2(pipe_x - r.position.x - 4.0, 5.0)), INK)
			draw_rect(Rect2(Vector2(r.position.x + 10.0, top + 6.0), Vector2(5.0, floor_y - top - 6.0)), INK)
			draw_colored_polygon(PackedVector2Array([Vector2(pipe_x - 16.0, top + 20.0), Vector2(pipe_x + 4.0, top + 8.0), Vector2(pipe_x + 24.0, top + 20.0)]), INK)
			for i: int in 5:
				for j: int in 3:
					var dx := pipe_x - 12.0 + i * 8.0
					var dy := top + 26.0 + j * 10.0 + (i % 2) * 4.0
					draw_line(Vector2(dx, dy), Vector2(dx, dy + 5.0), WATER, 3.0)
			_person(Vector2(pipe_x + 4.0, floor_y), 0.78)
			_refill(Vector2(r.end.x - 26.0, top + 60.0), 17.0)
		"revive":
			# Downed teammate on the ground, a buddy kneeling over them.
			draw_circle(Vector2(r.position.x + 22.0, floor_y - 7.0), 7.0, INK)
			draw_line(Vector2(r.position.x + 30.0, floor_y - 6.0), Vector2(r.position.x + 70.0, floor_y - 5.0), INK, 9.0)
			draw_line(Vector2(r.position.x + 70.0, floor_y - 5.0), Vector2(r.position.x + 96.0, floor_y - 2.0), INK, 6.0)
			var knee := Vector2(r.position.x + 104.0, floor_y)
			draw_circle(knee + Vector2(6.0, -56.0), 8.0, INK)
			draw_line(knee + Vector2(6.0, -46.0), knee + Vector2(14.0, -20.0), INK, 9.0)
			for limb: Vector4 in [Vector4(14, -20, 0, -14), Vector4(0, -14, 0, 0), Vector4(14, -20, 28, -2)]:
				draw_line(knee + Vector2(limb.x, limb.y), knee + Vector2(limb.z, limb.w), INK, 6.0)
			draw_line(knee + Vector2(6.0, -40.0), knee + Vector2(-24.0, -20.0), INK, 5.0)
			var plus := Vector2(r.position.x + 52.0, top + 26.0)
			draw_circle(plus, 15.0, INK)
			draw_rect(Rect2(plus - Vector2(3.0, 10.0), Vector2(6.0, 20.0)), BroadcastUI.FRONT_PAPER)
			draw_rect(Rect2(plus - Vector2(10.0, 3.0), Vector2(20.0, 6.0)), BroadcastUI.FRONT_PAPER)
## Stylized hazmat figure standing with feet at `feet`.
func _person(feet: Vector2, s: float) -> void:
	var hip := feet + Vector2(0.0, -30.0 * s)
	var neck := feet + Vector2(0.0, -62.0 * s)
	draw_circle(neck + Vector2(0.0, -10.0 * s), 9.0 * s, INK)
	draw_rect(Rect2(neck + Vector2(-2.0, -16.0) * s, Vector2(10.0, 7.0) * s), Color(CD_YELLOW, 0.9))
	draw_line(neck, hip, INK, 14.0 * s)
	for side: float in [-1.0, 1.0]:
		draw_line(hip + Vector2(4.0 * side, 0.0) * s, feet + Vector2(10.0 * side, 0.0) * s, INK, 7.0 * s)
		draw_line(neck + Vector2(6.0 * side, 4.0) * s, hip + Vector2(16.0 * side, -2.0) * s, INK, 6.0 * s)
func _rain(clip: Rect2, area: Rect2) -> void:
	var y := area.position.y + 2.0
	var row := 0
	while y < area.end.y - 8.0:
		var x := area.position.x + 4.0 + (row % 2) * 6.5
		while x < area.end.x - 2.0:
			if clip.has_point(Vector2(x - 4.0, y + 9.0)): draw_line(Vector2(x, y), Vector2(x - 4.0, y + 9.0), ACID, 2.5)
			x += 13.0
		y += 15.0; row += 1
func _cross(r: Rect2) -> void:
	var inset := r.grow(-10.0)
	draw_line(inset.position, inset.end, NO, 11.0)
	draw_line(Vector2(inset.end.x, inset.position.y), Vector2(inset.position.x, inset.end.y), NO, 11.0)
func _check(c: Vector2) -> void:
	draw_circle(c, 16.0, YES)
	draw_polyline(PackedVector2Array([c + Vector2(-8.0, 0.0), c + Vector2(-2.0, 7.0), c + Vector2(9.0, -7.0)]), BroadcastUI.FRONT_PAPER, 4.5)
## Circular refill arrow around a suit-gauge bar that is filling up.
func _refill(c: Vector2, rad: float) -> void:
	draw_arc(c, rad, -PI * 0.35, PI * 1.45, 28, YES, 5.0)
	var tip := c + Vector2.from_angle(-PI * 0.35) * rad
	draw_colored_polygon(PackedVector2Array([tip + Vector2(-9.0, -5.0), tip + Vector2(6.0, -6.0), tip + Vector2(1.0, 8.0)]), YES)
	var gauge := Rect2(c - Vector2(4.0, 10.0), Vector2(8.0, 20.0))
	draw_rect(gauge, INK, false, 2.0)
	draw_rect(Rect2(gauge.position + Vector2(2.0, 8.0), Vector2(4.0, 10.0)), YES)
## Fallout-shelter sign: black disc with three yellow wedges.
func _shelter_sign(c: Vector2, rad: float) -> void:
	draw_circle(c, rad + 2.0, INK)
	for i: int in 3:
		var a := PI * 0.5 + i * TAU / 3.0
		draw_colored_polygon(PackedVector2Array([c + Vector2.from_angle(a) * rad * 0.18, c + Vector2.from_angle(a - 0.42) * rad * 0.95,
			c + Vector2.from_angle(a + 0.42) * rad * 0.95]), CD_YELLOW)
func _ellipse(c: Vector2, radii: Vector2, color: Color, filled: bool = true) -> void:
	var pts := PackedVector2Array()
	for i: int in 25: pts.append(c + Vector2(cos(TAU * i / 24.0) * radii.x, sin(TAU * i / 24.0) * radii.y))
	if filled: draw_colored_polygon(pts, color)
	else: draw_polyline(pts, color, 2.0)
