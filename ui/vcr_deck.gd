class_name VcrDeck
extends Control
## The title intro's 1987 Civil Defense CRT & VCR rack, drawn from primitives.
## Centers dynamically on any canvas aspect ratio (4:3 or widescreen).
## The title drives it via tape_depth (-84 above slot -> CASSETTE.y fully inside),
## shake, display, play_lit, and reel_angle.

const BASE := Vector2(960.0, 720.0)
const SLOT_Y := 472.0
const DECK := Rect2(50, 428, 860, 224)
const SLOT := Rect2(246, 460, 468, 24)
const CASSETTE := Vector2(404, 236)
const INK := Color("1d2b60")
const VFD := Color("#5ce1e6")
const VFD_AMBER := Color("#ffb347")
const FONT := BroadcastUI.FONT

var tape_depth := -800.0:
	set(v):
		tape_depth = v
		queue_redraw()
var shake := 0.0:
	set(v):
		shake = v
		queue_redraw()
var display := "--:--":
	set(v):
		if v != display:
			display = v
			queue_redraw()
var play_lit := false:
	set(v):
		if v != play_lit:
			play_lit = v
			queue_redraw()
var reel_angle := 0.0:
	set(v):
		reel_angle = v
		queue_redraw()

var _shell := StyleBoxFlat.new()
var _hand: FontVariation


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hand = FontVariation.new()
	_hand.base_font = BroadcastUI.FONT
	_hand.variation_embolden = 0.6
	_hand.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.28, 1), Vector2.ZERO)
	_hand.spacing_glyph = 1
	_shell.bg_color = Color("#13151a")
	_shell.border_color = Color("#2d323b")
	_shell.set_border_width_all(4)
	_shell.set_corner_radius_all(6)


func _draw() -> void:
	var origin := Vector2((size.x - BASE.x) * 0.5, (size.y - BASE.y) * 0.5)
	var jolt := Vector2(sin(shake * 37.0) * shake, absf(shake) * 0.55)

	# Full-width bunker desk shelf beneath the VCR deck (spans widescreen cleanly)
	var shelf_y := origin.y + DECK.end.y - 2.0
	draw_rect(Rect2(0.0, shelf_y, size.x, maxf(size.y - shelf_y, 120.0)), Color("#0c0f13"))
	draw_line(Vector2(0.0, shelf_y), Vector2(size.x, shelf_y), Color("#2c333c"), 2.0)

	# Upper CRT monitor resting on the shelf behind/above the VCR
	draw_set_transform(origin)
	_crt_monitor_frame()

	# Contact shadow on the desk shelf
	draw_rect(Rect2(DECK.position + Vector2(12, DECK.size.y), Vector2(DECK.size.x - 24, 14)), Color(0, 0, 0, 0.7))

	# VCR top plate
	draw_set_transform(origin + jolt)
	_face_top()

	# Cassette sits in front of the top strip and slides cleanly behind the bottom faceplate
	if tape_depth < CASSETTE.y:
		var top_left := Vector2(480.0 - CASSETTE.x * 0.5, SLOT_Y + tape_depth - CASSETTE.y)
		_cassette(top_left, origin + jolt)

	# VCR bottom faceplate & desk mask so inserted cassette never pokes out below
	draw_set_transform(origin + jolt)
	_face_bottom()
	draw_set_transform(Vector2.ZERO)
	draw_rect(Rect2(0.0, shelf_y + 12.0, size.x, maxf(size.y - shelf_y, 120.0)), Color("#0b0e12"))


func _crt_monitor_frame() -> void:
	# Lower section of a 1987 Civil Defense CRT monitor stacked above the VCR deck
	var cab := Rect2(122, 34, 716, 396)
	draw_rect(cab, Color("#1b1f25"))
	draw_rect(Rect2(cab.position, Vector2(cab.size.x, 3)), Color("#39414c"))
	draw_rect(cab, Color("#0a0d11"), false, 3.0)
	# Recessed dark CRT bezel & curved smoked-glass tube
	var bezel := Rect2(154, 58, 560, 344)
	draw_rect(bezel, Color("#101419"))
	draw_rect(bezel, Color("#2f3742"), false, 2.0)
	var tube := Rect2(170, 74, 528, 312)
	draw_rect(tube, Color("#060b0f"))
	# Subtle standby phosphor reflection & scanlines on dark tube glass
	for sy in range(int(tube.position.y) + 4, int(tube.end.y), 6):
		draw_line(Vector2(tube.position.x + 2, sy), Vector2(tube.end.x - 2, sy), Color(0.36, 0.88, 0.90, 0.035), 1.0)
	var glow_alpha := 0.14 if play_lit else 0.06
	draw_rect(Rect2(tube.position + Vector2(12, 12), Vector2(tube.size.x - 24, 6)), Color(VFD_AMBER, glow_alpha))
	draw_string(FONT, Vector2(tube.position.x + 18, tube.position.y + 42), "EBS-87 // CH 03", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(VFD_AMBER, 0.35 if not play_lit else 0.78))
	draw_string(FONT, Vector2(tube.end.x - 160, tube.position.y + 42), "VIDEO IN" if play_lit else "NO SIGNAL", HORIZONTAL_ALIGNMENT_RIGHT, 142, 18, Color(VFD, 0.30 if not play_lit else 0.75))
	# Right-side rotary CRT control strip (speaker grille + VHF/UHF tuning dials)
	var strip := Rect2(730, 62, 90, 336)
	draw_rect(strip, Color("#15191f"))
	draw_rect(strip, Color("#2a313a"), false, 1.5)
	for g in 14:
		var gy := strip.position.y + 18 + g * 8
		draw_line(Vector2(strip.position.x + 12, gy), Vector2(strip.end.x - 12, gy), Color("#090c10"), 3.0)
	for dy in [176.0, 232.0]:
		var dc := Vector2(strip.position.x + strip.size.x * 0.5, strip.position.y + dy)
		draw_circle(dc, 20.0, Color("#0a0d11"))
		draw_circle(dc, 16.0, Color("#252b34"))
		draw_arc(dc, 16.0, 0.0, TAU, 16, Color("#49525e"), 1.5, true)
		draw_line(dc, dc + Vector2(0, -13), VFD_AMBER, 2.0)
	# Monitor brass nameplate
	draw_rect(Rect2(strip.position.x + 10, strip.end.y - 44, strip.size.x - 20, 24), Color("#232930"))
	draw_string(FONT, Vector2(strip.position.x + 10, strip.end.y - 27), "CD-1987", HORIZONTAL_ALIGNMENT_CENTER, strip.size.x - 20, 15, Color(VFD_AMBER, 0.75))


func _face_top() -> void:
	var top := Rect2(DECK.position, Vector2(DECK.size.x, SLOT_Y - DECK.position.y))
	draw_rect(top, Color("#262b33"))
	draw_rect(Rect2(top.position, Vector2(top.size.x, 3)), Color("#5a6270"))
	draw_rect(Rect2(SLOT.position, Vector2(SLOT.size.x, SLOT.size.y * 0.5)), Color("#050608"))
	draw_string(FONT, Vector2(SLOT.position.x, SLOT.position.y - 10), "VHS", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, VFD_AMBER)
	draw_string(FONT, Vector2(SLOT.end.x + 12, SLOT.position.y - 10), "EBS ARCHIVE", HORIZONTAL_ALIGNMENT_LEFT, 160, 13, Color("#8894a0"))


func _face_bottom() -> void:
	var y := SLOT_Y
	var face := Rect2(DECK.position.x, y, DECK.size.x, DECK.end.y - y)
	draw_rect(face, Color("#1f232a"))
	# Brushed gunmetal grain
	for i in range(0, int(face.size.y), 5):
		draw_line(Vector2(face.position.x, y + i), Vector2(face.end.x, y + i), Color(1, 1, 1, 0.022), 1.0)
	draw_rect(Rect2(face.position.x, face.end.y - 4, face.size.x, 4), Color("#101318"))
	draw_rect(face, Color("#3a424d"), false, 1.5)
	# Corner rack bolts
	for b in [
		Vector2(DECK.position.x + 16, y + 16),
		Vector2(DECK.end.x - 16, y + 16),
		Vector2(DECK.position.x + 16, DECK.end.y - 18),
		Vector2(DECK.end.x - 16, DECK.end.y - 18),
	]:
		draw_circle(b, 4.5, Color("#10141a"))
		draw_circle(b, 3.0, Color("#49525e"))
		draw_line(b - Vector2(2, 0), b + Vector2(2, 0), Color("#10141a"), 1.2)

	# Recessed cassette slot lip and spring flap
	draw_rect(Rect2(SLOT.position.x, y, SLOT.size.x, SLOT.size.y * 0.5), Color("#07090c"))
	draw_rect(Rect2(SLOT.position.x - 4, y + SLOT.size.y * 0.5, SLOT.size.x + 8, 4), Color("#464f5b"))
	var flap := 0.55 if tape_depth > 0.0 and tape_depth < CASSETTE.y else 0.18
	draw_rect(Rect2(SLOT.position.x + 6, y + 1, SLOT.size.x - 12, 8), Color(0.11, 0.13, 0.16, 1.0 - flap))

	# Brand plate (left)
	draw_string(FONT, Vector2(86, 536), "PINECREST", HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color("#e4dfd0"))
	draw_string(FONT, Vector2(88, 558), "4-HEAD  EBS  DECK", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(VFD_AMBER, 0.85))
	# Recessed Power LED
	draw_circle(Vector2(98, 608), 7.5, Color("#0a0d11"))
	draw_circle(Vector2(98, 608), 5.0, Color("#ff4757"))
	draw_circle(Vector2(98, 608), 10.0, Color(1.0, 0.25, 0.28, 0.25))
	draw_string(FONT, Vector2(114, 613), "POWER", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#96a2ae"))

	# Mechanical transport keys under slot
	var labels := ["EJECT", "REW", "PLAY", "F.FWD", "STOP", "REC"]
	for i in labels.size():
		var r := Rect2(262 + i * 74, 536, 62, 26)
		draw_rect(Rect2(r.position + Vector2(0, 3), r.size), Color("#0b0e12"))
		draw_rect(r, Color("#2f353f"))
		draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), Color("#5a6270"))
		draw_rect(r, Color("#12161b"), false, 1.0)
		if labels[i] == "PLAY" and play_lit:
			draw_rect(Rect2(r.position + Vector2(21, 9), Vector2(20, 6)), Color("#9be04a"))
			draw_rect(Rect2(r.position + Vector2(19, 7), Vector2(24, 10)), Color(0.61, 0.88, 0.29, 0.25))
		elif labels[i] == "REC":
			draw_circle(r.position + Vector2(r.size.x * 0.5, 12), 3.2, Color("#7c242c"))
		draw_string(FONT, Vector2(r.position.x, r.end.y + 17), labels[i], HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 13, Color("#a0acb8"))

	# Fluorescent VFD display + VU level strip (right)
	var vfd := Rect2(716, 510, 172, 66)
	draw_rect(vfd, Color("#050f10"))
	draw_rect(vfd, Color("#3a434e"), false, 2.0)
	var text_pos := Vector2(vfd.position.x + 12, vfd.position.y + 39)
	if play_lit:
		_triangle(Vector2(vfd.position.x + 20, vfd.position.y + 27), 9.5, VFD)
		text_pos.x += 26
	draw_string_outline(FONT, text_pos, display, HORIZONTAL_ALIGNMENT_LEFT, -1, 32, 4, Color(VFD, 0.16))
	draw_string(FONT, text_pos, display, HORIZONTAL_ALIGNMENT_LEFT, -1, 32, VFD)
	# Miniature amber VU meter bars along bottom of VFD
	var vu_lit := 9 if play_lit else (4 if display == "LOAD" else 1)
	for v in 12:
		var vr := Rect2(vfd.position.x + 12 + v * 12.2, vfd.end.y - 12, 9.5, 5.0)
		var col := (VFD_AMBER if v < 9 else Color("#ff4757")) if v < vu_lit else Color(0.10, 0.18, 0.19, 0.6)
		draw_rect(vr, col)
	draw_string(FONT, Vector2(vfd.position.x, vfd.end.y + 17), "SP   CH 03   HI-FI", HORIZONTAL_ALIGNMENT_CENTER, vfd.size.x, 13, Color("#8894a0"))


func _cassette(at: Vector2, base_xform: Vector2) -> void:
	draw_style_box(_shell, Rect2(at, CASSETTE))
	for corner in [Vector2(16, 16), Vector2(CASSETTE.x - 16, 16), Vector2(16, CASSETTE.y - 16), Vector2(CASSETTE.x - 16, CASSETTE.y - 16)]:
		draw_circle(at + corner, 4.0, Color("#3a3f48"))
	# Aged paper sticker with 1987 amber/red civil-defense bands
	var label := Rect2(at + Vector2(30, 20), Vector2(344, 112))
	draw_rect(label, Color("#ede2c6"))
	draw_rect(Rect2(label.position, Vector2(label.size.x, 17)), Color("#c43336"))
	draw_rect(Rect2(label.position + Vector2(0, 18), Vector2(label.size.x, 4)), Color("#d68e28"))
	draw_string(FONT, label.position + Vector2(8, 14), "VHS   T-120   EBS", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#fbeed4"))
	draw_string(FONT, label.position + Vector2(label.size.x - 108, 14), "HIGH GRADE", HORIZONTAL_ALIGNMENT_RIGHT, 100, 13, Color("#fbeed4"))
	for i in 3:
		var ly := label.position.y + 52 + i * 26
		draw_line(Vector2(label.position.x + 10, ly), Vector2(label.end.x - 10, ly), Color(0.45, 0.52, 0.72, 0.34), 1.0)
	draw_set_transform(base_xform + label.position + Vector2(14, 0), -0.032)
	draw_string(_hand, Vector2(0, 58), "FALLOUT FORECAST", HORIZONTAL_ALIGNMENT_LEFT, -1, 36, INK)
	draw_string(_hand, Vector2(4, 80), "DO NOT TAPE OVER!!", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("#b3262e"))
	draw_line(Vector2(4, 85), Vector2(174, 83), Color("#b3262e"), 2.0)
	draw_string(_hand, Vector2(204, 104), "OCT 31 1987", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, INK)
	draw_set_transform(base_xform)
	# Smoked window with dual spinning reels
	var window := Rect2(at + Vector2(112, 148), Vector2(180, 56))
	draw_rect(window, Color("#191d24"))
	_reel(window.position + Vector2(40, 28), 26.0)
	_reel(window.position + Vector2(140, 28), 15.0)
	draw_rect(window, Color(0.55, 0.62, 0.70, 0.10))
	draw_rect(window, Color("#303640"), false, 2.0)
	for i in 18:
		var x := at.x + 62 + i * 16
		draw_line(Vector2(x, at.y + CASSETTE.y - 22), Vector2(x, at.y + CASSETTE.y - 10), Color("#242830"), 3.0)


func _reel(center: Vector2, pack: float) -> void:
	draw_circle(center, pack, Color("#38281e"))
	draw_circle(center, 11.0, Color("#dbd7ca"))
	for i in 6:
		var a := reel_angle + i * TAU / 6.0
		draw_line(center + Vector2.from_angle(a) * 4.0, center + Vector2.from_angle(a) * 10.0, Color("#191d24"), 2.0)
	draw_circle(center, 3.5, Color("#191d24"))


func _triangle(center: Vector2, half: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(-half * 0.8, -half), center + Vector2(half, 0), center + Vector2(-half * 0.8, half)]), color)
