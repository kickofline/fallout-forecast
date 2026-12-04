class_name HelmetVisorShell
extends CanvasLayer
## Physical 1987 hazmat helmet visor frame + glass surface layer (layer 3).
## Draws the curved rubber/polycarbonate visor aperture, brow & respirator chin
## silhouette, thin metallic inner bevel, slotted corner bezel screws, and
## drives visor_glass.gdshader (rain beads, breath fog, smudge, breach glow).
## Also computes subtle inertia/head-bob parallax (`visor_offset`) shared by
## the layer-6 phosphor HUD clusters.

const GLASS_SHADER := preload("res://ui/helmet/visor_glass.gdshader")


class VisorFrame extends Control:
	var accent := BroadcastUI.HELMET_CYAN
	var rim_glow := 0.25
	var parallax := Vector2.ZERO
	var breach := 0.0
	var downed := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 64.0 or h < 64.0:
			return
		var px := parallax.x
		var py := parallax.y
		var rim_col := BroadcastUI.HELMET_RIM
		var bezel_col := BroadcastUI.HELMET_BEZEL
		var lip_col := Color(accent, clampf(rim_glow, 0.12, 0.78))
		var steps := 20

		# --- Top arched brow gasket (sculpted corner gussets tapering to thin center brow) ---
		var top_poly := PackedVector2Array()
		var top_edge := PackedVector2Array()
		top_poly.append(Vector2(-24.0, -24.0))
		for i in range(steps + 1):
			var t := float(i) / float(steps)
			var u := t * 2.0 - 1.0
			var x := t * (w + 48.0) - 24.0 + px * 0.45
			var arch := 5.0 + 38.0 * pow(absf(u), 2.8)
			var y := arch + py * 0.45
			top_poly.append(Vector2(x, y))
			top_edge.append(Vector2(x, y))
		top_poly.append(Vector2(w + 24.0, -24.0))
		draw_colored_polygon(top_poly, Color(rim_col, 0.96))
		draw_polyline(top_edge, bezel_col, 3.4, true)
		draw_polyline(top_edge, lip_col, 1.0, true)

		# --- Bottom sculpted respirator chin housing (corner cheek-pads + subtle nose-bridge ridge) ---
		var bot_poly := PackedVector2Array()
		var bot_edge := PackedVector2Array()
		bot_poly.append(Vector2(-24.0, h + 24.0))
		for i in range(steps + 1):
			var t := float(i) / float(steps)
			var u := t * 2.0 - 1.0
			var x := t * (w + 48.0) - 24.0 + px * 0.45
			var cheek := 6.0 + 40.0 * pow(absf(u), 2.8)
			var chin_bump := 8.0 * exp(-pow(u * 4.8, 2.0))
			var y := h - cheek - chin_bump + py * 0.45
			bot_poly.append(Vector2(x, y))
			bot_edge.append(Vector2(x, y))
		bot_poly.append(Vector2(w + 24.0, h + 24.0))
		draw_colored_polygon(bot_poly, Color(rim_col, 0.97))
		draw_polyline(bot_edge, bezel_col, 3.4, true)
		draw_polyline(bot_edge, Color(lip_col, lip_col.a * 0.85), 1.0, true)

		# --- Left & right curved temple gaskets ---
		var side_steps := 14
		for side in [-1.0, 1.0]:
			var poly := PackedVector2Array()
			var edge := PackedVector2Array()
			var outer_x := -24.0 if side < 0.0 else w + 24.0
			poly.append(Vector2(outer_x, -24.0))
			for i in range(side_steps + 1):
				var t := float(i) / float(side_steps)
				var v := t * 2.0 - 1.0
				var inset := 5.0 + 32.0 * pow(absf(v), 2.6)
				var x := (inset if side < 0.0 else w - inset) + px * 0.45
				var y := t * (h + 48.0) - 24.0 + py * 0.45
				poly.append(Vector2(x, y))
				edge.append(Vector2(x, y))
			poly.append(Vector2(outer_x, h + 24.0))
			draw_colored_polygon(poly, Color(rim_col, 0.96))
			draw_polyline(edge, bezel_col, 3.0, true)
			draw_polyline(edge, Color(lip_col, lip_col.a * 0.78), 1.0, true)

		# --- Subtle optical pitch reference hairlines along left & right visor glass edges ---
		var tick_col := Color(BroadcastUI.HELMET_CYAN, 0.24)
		for side in [-1.0, 1.0]:
			var x_base := (14.0 if side < 0.0 else w - 14.0) + px * 0.7
			var inward := 1.0 if side < 0.0 else -1.0
			for k in range(-2, 3):
				var ty := h * 0.5 + float(k) * 34.0 + py * 0.7
				var tlen := 8.0 if k == 0 else 4.5
				draw_line(Vector2(x_base, ty), Vector2(x_base + inward * tlen, ty), tick_col, 1.0, true)

		# --- Corner gusset slotted bezel screws (1987 civil-defense hardware detail) ---
		var screw_positions := [
			Vector2(14.0 + px * 0.45, 16.0 + py * 0.45),
			Vector2(w - 14.0 + px * 0.45, 16.0 + py * 0.45),
			Vector2(14.0 + px * 0.45, h - 16.0 + py * 0.45),
			Vector2(w - 14.0 + px * 0.45, h - 16.0 + py * 0.45),
		]
		var angles := [0.45, 1.9, 2.5, 0.85]
		for i in 4:
			BroadcastUI.helmet_draw_screw(self, screw_positions[i], 4.2, bezel_col.lightened(0.12), angles[i])

		# --- Tiny stamped civil-defense visor serial in upper-left gasket ---
		var serial_col := Color(BroadcastUI.HELMET_AMBER_DIM, 0.72)
		draw_string(BroadcastUI.FONT, Vector2(28.0 + px * 0.45, 22.0 + py * 0.45), "M87-CD",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, serial_col)

		# --- Subtle inner optical curved brow line (faint projected visor registration arc) ---
		var reg_col := Color(accent, 0.16 if not downed else 0.30)
		var reg_pts := PackedVector2Array()
		for i in range(13):
			var u := (float(i) / 12.0) * 2.0 - 1.0
			var rx := w * 0.5 + u * (w * 0.34) + px * 0.85
			var ry := 12.0 + 7.0 * u * u + py * 0.85
			reg_pts.append(Vector2(rx, ry))
		draw_polyline(reg_pts, reg_col, 1.0, true)


## Polycarbonate fracture web on the visor glass, drawn under the gasket frame
## so fractures emerge from beneath the bezel. Geometry is generated once in
## 960x720 reference space from fixed seeds and clipped to the outer corners
## (the centre sightline and top/bottom readouts never get a crack). `level`
## grows it stage by stage: 1 unit per 20% suit lost below 75%, so
## 0..1 upper-right hairline, 1..2 lower-left cluster, 2..3 upper-left cluster
## + craze struts + prism glints, 3..3.75 lower-right web + breach edge-light.
## Below 10% suit, `leak` > 0 and green acid seeps in through the fractures as
## beads that swell on a crack, then run down the inside of the glass.
class VisorCracks extends Control:
	const REF := Vector2(960.0, 720.0)
	const MAX_LEVEL := 3.75

	var level := 0.0
	var pulse := 0.0
	var parallax := Vector2.ZERO
	var bleed_col := BroadcastUI.HELMET_RED
	var clock := 0.0
	var reduced := false
	var leak := 0.0

	## Acid beads seeping through the cracks: pos/start (reference space), age,
	## life, speed, radius, wobble seed.
	var _drips: Array[Dictionary] = []
	var _drip_rng := RandomNumberGenerator.new()
	var _drip_acc := 0.0

	## Each line: pts, cum (arc length per point), grow (level -> drawn fraction),
	## weight (1 main, 0.7 radial, 0.45 splinter/strut), prism, glint.
	var _lines: Array[Dictionary] = []
	## Chipped facets at impact hubs: tri, grow, lit.
	var _facets: Array[Dictionary] = []
	## Impact hubs: p, grow.
	var _hubs: Array[Dictionary] = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_build()

	## Fraction of each corner cluster grown (UR, LL, UL, LR) for the glass shader.
	func corner_growth() -> Vector4:
		return Vector4(
			clampf(level / 1.1, 0.0, 1.0),
			clampf((level - 0.9) / 1.2, 0.0, 1.0),
			clampf((level - 1.9) / 1.1, 0.0, 1.0),
			clampf((level - 2.8) / 0.95, 0.0, 1.0))

	# ---------------------------------------------------------------- acid leak
	func step_leak(delta: float, rate_scale := 1.0) -> void:
		var i := _drips.size() - 1
		while i >= 0:
			var d: Dictionary = _drips[i]
			d.age += delta
			if d.age > 0.7:
				# Swell first, then run down, slowing as the bead thins out.
				var run_t: float = d.age - 0.7
				var v: float = d.speed * (1.0 / (1.0 + run_t * 0.6))
				d.pos += Vector2(sin(d.age * 2.3 + d.seed) * 4.0, v) * delta
			var q: Vector2 = ((d.pos as Vector2) - REF * 0.5) / (REF * 0.5)
			if d.age >= d.life or q.y > 1.05 or absf(q.x) < 0.5:
				_drips.remove_at(i)
			i -= 1
		if leak <= 0.001 or _lines.is_empty():
			return
		_drip_acc += delta * lerpf(1.6, 5.0, leak) * rate_scale
		while _drip_acc >= 1.0 and _drips.size() < 24:
			_drip_acc -= 1.0
			_spawn_drip()
		_drip_acc = minf(_drip_acc, 1.0)

	func _spawn_drip() -> void:
		for _attempt in 6:
			var ln: Dictionary = _lines[_drip_rng.randi_range(0, _lines.size() - 1)]
			var f := _eval(ln.grow, level)
			if f < 0.2 or ln.weight < 0.55:
				continue
			var cum: PackedFloat32Array = ln.cum
			var at := _point_at(ln.pts, cum, cum[cum.size() - 1] * f * _drip_rng.randf_range(0.15, 0.95))
			if not _allowed(at):
				continue
			_drips.append({"pos": at, "start": at, "age": 0.0,
				"life": _drip_rng.randf_range(2.6, 4.8), "speed": _drip_rng.randf_range(16.0, 42.0),
				"r": _drip_rng.randf_range(3.0, 5.4), "seed": _drip_rng.randf() * TAU})
			return

	func _draw_drips(xf: Transform2D, sc: float) -> void:
		var acid := BroadcastUI.HELMET_ACID
		for d in _drips:
			var age: float = d.age
			var fade := clampf(age / 0.25, 0.0, 1.0) * (1.0 - smoothstep(d.life - 0.8, d.life, age))
			var p: Vector2 = xf * (d.pos as Vector2)
			var st: Vector2 = xf * (d.start as Vector2)
			var r: float = d.r * sc * lerpf(0.4, 1.0, clampf(age / 0.7, 0.0, 1.0))
			# Wet trail where the bead has run.
			if p.distance_to(st) > 1.5:
				draw_polyline_colors(PackedVector2Array([st, p]),
					PackedColorArray([Color(acid, 0.08 * fade), Color(acid, 0.45 * fade)]), maxf(1.0, r * 0.75), true)
			# Seep stain on the crack where it came through.
			draw_circle(st, r * 0.9, Color(acid.darkened(0.35), 0.22 * fade))
			# Bead: dark meniscus, sickly see-through body, lit lower crescent, glint.
			draw_circle(p + Vector2(0.0, 0.6) * sc, r + 0.8 * sc, Color(0.0, 0.05, 0.01, 0.5 * fade))
			draw_circle(p, r, Color(acid.darkened(0.2), 0.62 * fade))
			draw_circle(p + Vector2(0.0, r * 0.35), r * 0.55, Color(acid.lightened(0.25), 0.5 * fade))
			draw_circle(p - Vector2(r * 0.38, r * 0.42), maxf(0.7, r * 0.28), Color(0.96, 1.0, 0.86, 0.85 * fade))

	# ---------------------------------------------------------------- geometry
	static func _allowed(p: Vector2) -> bool:
		var q := (p - REF * 0.5) / (REF * 0.5)
		if absf(q.x) > 1.04 or absf(q.y) > 1.04:
			return false
		# Outer 25% horizontally AND outer 27% vertically AND beyond the
		# sightline ellipse: corners only, never the middle of any edge.
		return absf(q.x) >= 0.5 and absf(q.y) >= 0.46 and q.length() >= 0.9

	static func _keys(a: float, b: float, a2 := INF, b2 := INF, mid := 1.0) -> PackedVector2Array:
		# Grows 0 -> `mid` over level a..b, then (optionally) mid -> 1 over a2..b2.
		if a2 == INF:
			return PackedVector2Array([Vector2(a, 0.0), Vector2(b, 1.0)])
		return PackedVector2Array([Vector2(a, 0.0), Vector2(b, mid), Vector2(a2, mid), Vector2(b2, 1.0)])

	static func _eval(keys: PackedVector2Array, l: float) -> float:
		if l <= keys[0].x:
			return keys[0].y
		for i in range(1, keys.size()):
			if l <= keys[i].x:
				var k0 := keys[i - 1]
				var k1 := keys[i]
				var t := (l - k0.x) / maxf(k1.x - k0.x, 0.0001)
				return lerpf(k0.y, k1.y, t * t * (3.0 - 2.0 * t))
		return keys[keys.size() - 1].y

	## Near-straight fracture with small kinks (how polycarbonate splits).
	static func _walk(rng: RandomNumberGenerator, from: Vector2, ang: float, length: float,
			seg: float, jitter: float) -> PackedVector2Array:
		var pts := PackedVector2Array([from])
		var p := from
		var a := ang
		var travelled := 0.0
		var started := _allowed(from)
		while travelled < length:
			var step := seg * rng.randf_range(0.6, 1.4)
			a = lerp_angle(a + rng.randf_range(-jitter, jitter), ang, 0.3)
			var np := p + Vector2.from_angle(a) * step
			var ok := _allowed(np)
			if not ok and started:
				break
			started = started or ok
			pts.append(np)
			p = np
			travelled += step
		return pts

	func _add_line(pts: PackedVector2Array, keys: PackedVector2Array, weight: float,
			prism := false, glint := false) -> void:
		if pts.size() < 2:
			return
		var cum := PackedFloat32Array([0.0])
		for i in range(1, pts.size()):
			cum.append(cum[i - 1] + pts[i].distance_to(pts[i - 1]))
		_lines.append({"pts": pts, "cum": cum, "grow": keys, "weight": weight, "prism": prism, "glint": glint})

	static func _point_at(pts: PackedVector2Array, cum: PackedFloat32Array, d: float) -> Vector2:
		for i in range(1, pts.size()):
			if d <= cum[i]:
				var t := (d - cum[i - 1]) / maxf(cum[i] - cum[i - 1], 0.0001)
				return pts[i - 1].lerp(pts[i], t)
		return pts[pts.size() - 1]

	## One fracture cluster: a star of radials from `hub` fanned around
	## `toward`, micro-splinters, branches, concentric craze struts between
	## neighbouring radials, and chipped facets at the hub.
	## `t` holds the level windows: [radials a, b], [extend a, b], [branch a, b],
	## [craze a, b].
	func _cluster(seed_val: int, hub: Vector2, toward: float, spread: float, reach: float,
			radials: int, early: int, t: Dictionary) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var rad_lines: Array[Dictionary] = []
		for i in radials:
			var f := (float(i) / float(maxi(radials - 1, 1))) * 2.0 - 1.0
			var ang := toward + f * spread * 0.5 + rng.randf_range(-0.12, 0.12)
			var centre_i := floori(radials * 0.5)
			var is_main := i == centre_i
			var length := reach * (1.0 if is_main else rng.randf_range(0.45, 0.85))
			var pts := _walk(rng, hub, ang, length, rng.randf_range(11.0, 17.0), 0.22)
			# Early radials appear first; later ones split off when the cluster deepens.
			var order := absi(i - centre_i)
			var keys: PackedVector2Array
			if order < early:
				var a: float = t.rad[0] + float(order) * 0.12
				keys = _keys(a, t.rad[1] + float(order) * 0.1, t.ext[0], t.ext[1], 0.68 if is_main else 0.5)
			else:
				var a: float = t.ext[0] + float(order - early) * 0.14
				keys = _keys(a, t.ext[1] + float(order - early) * 0.08)
			_add_line(pts, keys, 1.0 if is_main else 0.72, is_main or order == 1, is_main)
			rad_lines.append({"pts": pts, "ang": ang})
			# Micro-splinters hugging the radial.
			var n_spl := rng.randi_range(1, 3)
			for _s in n_spl:
				if pts.size() < 3:
					break
				var idx := rng.randi_range(1, pts.size() - 2)
				var side := -1.0 if rng.randf() < 0.5 else 1.0
				var sa := ang + side * rng.randf_range(0.55, 1.15)
				var spl := _walk(rng, pts[idx], sa, rng.randf_range(6.0, 16.0), rng.randf_range(3.5, 6.0), 0.55)
				var frac := float(idx) / float(pts.size() - 1)
				var a0: float = keys[0].x + (keys[1].x - keys[0].x) * frac
				_add_line(spl, _keys(a0 + 0.05, a0 + 0.35), 0.4)
			# Longer forked branches as the web deepens.
			if pts.size() >= 4:
				var bidx := rng.randi_range(2, pts.size() - 2)
				var side2 := -1.0 if rng.randf() < 0.5 else 1.0
				var ba := ang + side2 * rng.randf_range(0.4, 0.8)
				var br := _walk(rng, pts[bidx], ba, length * rng.randf_range(0.3, 0.55), 10.0, 0.3)
				_add_line(br, _keys(t.br[0] + rng.randf_range(0.0, 0.25), t.br[1] + rng.randf_range(0.0, 0.2)), 0.58)
		# Short stubs back toward the bezel so the hub reads as a full star.
		for k in 2:
			var back := toward + PI + (-0.5 if k == 0 else 0.6) + rng.randf_range(-0.2, 0.2)
			_add_line(_walk(rng, hub, back, rng.randf_range(16.0, 30.0), 8.0, 0.3), _keys(t.rad[0], t.rad[1]), 0.7)
		# Concentric craze struts between neighbouring radials (spiderweb).
		for i in range(rad_lines.size() - 1):
			var la: PackedVector2Array = rad_lines[i].pts
			var lb: PackedVector2Array = rad_lines[i + 1].pts
			for ring: float in [0.28, 0.5, 0.74]:
				var da := _polylen(la) * ring * rng.randf_range(0.85, 1.15)
				var db := _polylen(lb) * ring * rng.randf_range(0.85, 1.15)
				if da < 14.0 or db < 14.0 or rng.randf() < 0.22:
					continue
				var pa := _point_at(la, _cum(la), minf(da, _polylen(la)))
				var pb := _point_at(lb, _cum(lb), minf(db, _polylen(lb)))
				var mid := pa.lerp(pb, rng.randf_range(0.4, 0.6))
				mid = mid.lerp(hub, rng.randf_range(0.04, 0.1))
				var strut := PackedVector2Array([pa, mid, pb])
				if not (_allowed(pa) and _allowed(mid) and _allowed(pb)):
					continue
				var ca: float = t.craze[0] + ring * 0.4 + rng.randf_range(0.0, 0.2)
				_add_line(strut, _keys(ca, ca + 0.45), 0.42)
		# Chipped facets / stress-halo triangles at the hub.
		for i in range(rad_lines.size() - 1):
			var la: PackedVector2Array = rad_lines[i].pts
			var lb: PackedVector2Array = rad_lines[i + 1].pts
			var ra := rng.randf_range(9.0, 22.0)
			var rb := rng.randf_range(9.0, 22.0)
			var tri := PackedVector2Array([hub,
				_point_at(la, _cum(la), minf(ra, _polylen(la))),
				_point_at(lb, _cum(lb), minf(rb, _polylen(lb)))])
			var fa: float = t.rad[0] + 0.15 + float(i % 2) * 0.25
			_facets.append({"tri": tri, "grow": _keys(fa, fa + 0.3), "lit": i % 2 == 0})
		_hubs.append({"p": hub, "grow": _keys(t.rad[0], t.rad[0] + 0.2)})

	static func _cum(pts: PackedVector2Array) -> PackedFloat32Array:
		var cum := PackedFloat32Array([0.0])
		for i in range(1, pts.size()):
			cum.append(cum[i - 1] + pts[i].distance_to(pts[i - 1]))
		return cum

	static func _polylen(pts: PackedVector2Array) -> float:
		var c := _cum(pts)
		return c[c.size() - 1]

	func _build() -> void:
		_lines.clear()
		_facets.clear()
		_hubs.clear()
		var c := REF * 0.5
		# Stage 1 (75 -> 55% suit): upper-right hairline from the bezel screw;
		# stage 2 deepens and branches it, stage 3 crazes it.
		var ur := Vector2(902.0, 56.0)
		_cluster(8711, ur, (c - ur).angle(), 2.1, 250.0, 7, 2,
			{"rad": [-0.2, 0.4], "ext": [0.95, 1.8], "br": [1.05, 1.7], "craze": [2.0]})
		# Stage 2 (55 -> 35%): lower-left, by the left gusset screw.
		var ll := Vector2(54.0, 668.0)
		_cluster(1987, ll, (c - ll).angle(), 1.9, 225.0, 6, 2,
			{"rad": [0.95, 1.4], "ext": [1.85, 2.6], "br": [2.0, 2.7], "craze": [2.25]})
		# Stage 3 (35 -> 15%): upper-left.
		var ul := Vector2(56.0, 58.0)
		_cluster(3103, ul, (c - ul).angle(), 1.8, 210.0, 6, 3,
			{"rad": [1.95, 2.4], "ext": [2.6, 3.2], "br": [2.7, 3.3], "craze": [2.9]})
		# Stage 4 (< 15% / breach): lower-right peripheral web.
		var lr := Vector2(906.0, 666.0)
		_cluster(1031, lr, (c - lr).angle(), 1.8, 200.0, 6, 3,
			{"rad": [2.8, 3.25], "ext": [3.25, 3.7], "br": [3.35, 3.72], "craze": [3.3]})

	# ---------------------------------------------------------------- drawing
	static func _partial(pts: PackedVector2Array, cum: PackedFloat32Array, d: float) -> PackedVector2Array:
		var out := PackedVector2Array([pts[0]])
		for i in range(1, pts.size()):
			if cum[i] <= d:
				out.append(pts[i])
			else:
				var t := (d - cum[i - 1]) / maxf(cum[i] - cum[i - 1], 0.0001)
				out.append(pts[i - 1].lerp(pts[i], t))
				break
		return out

	func _draw() -> void:
		if level <= 0.001 and _drips.is_empty():
			return
		var s := size / REF
		var sc := minf(s.x, s.y)
		var shift := parallax * 0.65
		var xf := Transform2D(0.0, s, 0.0, shift)
		var prism_amt := 0.3 + 0.7 * smoothstep(1.9, 2.7, level)
		var deep := smoothstep(2.9, 3.6, level)
		var bleed := deep * (0.75 if reduced else 0.75 + 0.25 * sin(clock * 5.2))
		var glow := pulse
		# Prism catchlights split along the visor curve and slide with look inertia.
		var prism_off := (Vector2(0.9, -0.55) * sc + parallax * 0.07)

		# Visible (grown) part of every line, in screen space.
		var vis: Array[Dictionary] = []
		for ln in _lines:
			var f := _eval(ln.grow, level)
			if f <= 0.01:
				continue
			var cum: PackedFloat32Array = ln.cum
			var total := cum[cum.size() - 1]
			var part := _partial(ln.pts, cum, total * f)
			vis.append({"pts": xf * part, "w": ln.weight, "prism": ln.prism, "glint": ln.glint, "len": total * f * sc})
		if vis.is_empty():
			if not _drips.is_empty():
				_draw_drips(xf, sc)
			return

		# 1. Chipped facets: very low alpha crisp bevel triangles at the hubs.
		for fc in _facets:
			var fa := _eval(fc.grow, level)
			if fa <= 0.01:
				continue
			var tri: PackedVector2Array = xf * (fc.tri as PackedVector2Array)
			var fill := Color(0.82, 0.95, 1.0, 0.07 * fa) if fc.lit else Color(0.0, 0.03, 0.04, 0.16 * fa)
			draw_colored_polygon(tri, fill)
			# Bevel: one bright edge, one dark edge.
			draw_line(tri[1], tri[2], Color(0.9, 1.0, 1.0, (0.22 + 0.3 * glow) * fa), 1.0, true)
			draw_line(tri[0], tri[1], Color(0.0, 0.02, 0.03, 0.3 * fa), 1.0, true)

		# 2. Breach edge-light bleeding along the cracks (stage 4).
		if bleed > 0.01:
			for v in vis:
				draw_polyline(v.pts, Color(bleed_col, 0.13 * bleed * v.w), 5.5 * sc * v.w, true)

		# 3. Dark occlusion groove: the split polycarbonate face, offset down-right.
		var groove_off := Vector2(0.9, 1.1) * sc
		var groove_a := 0.5 + 0.3 * deep
		for v in vis:
			var gp: PackedVector2Array = v.pts
			var moved := PackedVector2Array()
			for p in gp:
				moved.append(p + groove_off)
			draw_polyline_colors(moved, _fade(gp.size(), Color(0.0, 0.015, 0.025, groove_a)),
				(2.2 + deep * 0.8) * sc * v.w, true)

		# 4. Refracted split body.
		for v in vis:
			draw_polyline_colors(v.pts, _fade(v.pts.size(), Color(0.32, 0.46, 0.5, 0.42)),
				maxf(1.0, 1.25 * sc * v.w), true)

		# 5. Prism / chromatic catchlights (cyan & amber-pink offset hairlines).
		for v in vis:
			if not v.prism and v.w < 0.7:
				continue
			var cy := PackedVector2Array()
			var am := PackedVector2Array()
			for p in v.pts:
				cy.append(p + prism_off)
				am.append(p - prism_off)
			draw_polyline_colors(cy, _fade(cy.size(), Color(0.35, 0.95, 1.0, 0.24 * prism_amt * v.w)), 1.0, true)
			draw_polyline_colors(am, _fade(am.size(), Color(1.0, 0.6, 0.52, 0.2 * prism_amt * v.w)), 1.0, true)

		# 6. Crisp specular ridge: the light-catching edge, offset up-left.
		var ridge_off := Vector2(-0.45, -0.55) * sc
		var ridge := Color(0.86, 0.97, 1.0, minf(0.62 + 0.18 * deep + 0.3 * glow, 1.0))
		for v in vis:
			var rp := PackedVector2Array()
			for p in v.pts:
				rp.append(p + ridge_off)
			draw_polyline_colors(rp, _fade(rp.size(), Color(ridge, ridge.a * (0.55 + 0.45 * v.w))), 1.0, true)
			if glow > 0.02:
				draw_polyline_colors(rp, _fade(rp.size(), Color(0.92, 1.0, 1.0, 0.28 * glow * v.w)),
					2.6 * sc * v.w, true)

		# 7. Impact hubs: a tight bright chip at each origin.
		for hb in _hubs:
			var ha := _eval(hb.grow, level)
			if ha <= 0.01:
				continue
			var hp: Vector2 = xf * (hb.p as Vector2)
			draw_circle(hp + groove_off, 2.4 * sc, Color(0.0, 0.02, 0.03, 0.5 * ha))
			draw_circle(hp, 1.4 * sc, Color(0.92, 1.0, 1.0, (0.55 + 0.4 * glow) * ha))

		# 8. Stress-spread glint racing outward along the main fractures.
		if glow > 0.04 and not reduced:
			var travel := 1.0 - glow
			for v in vis:
				if not v.glint:
					continue
				var gpts: PackedVector2Array = v.pts
				var gp := _point_at(gpts, _cum(gpts), v.len * travel)
				var arm := (2.0 + 4.5 * glow) * sc
				var gc := Color(1.0, 1.0, 0.96, 0.85 * glow)
				draw_line(gp - Vector2(arm, 0.0), gp + Vector2(arm, 0.0), gc, 1.0, true)
				draw_line(gp - Vector2(0.0, arm), gp + Vector2(0.0, arm), gc, 1.0, true)

		# 9. Acid seeping in through the fractures (below 10% suit).
		if not _drips.is_empty():
			_draw_drips(xf, sc)

	## Per-point colors fading toward the growing tip (hairline taper).
	static func _fade(n: int, col: Color) -> PackedColorArray:
		var out := PackedColorArray()
		out.resize(n)
		for i in n:
			var t := float(i) / float(maxi(n - 1, 1))
			out[i] = Color(col, col.a * lerpf(1.0, 0.25, t * t))
		return out


var visor_offset := Vector2.ZERO

var _glass: ColorRect
var _glass_mat: ShaderMaterial
var _frame: VisorFrame
var _cracks: VisorCracks
## Visor crack progression (see VisorCracks): shown level eases toward the
## suit-driven goal (spreads fast, clears slower after Decon / Suit Patch);
## stage index and the stress-glint pulse fired when a stage is crossed or a
## hit lands on already-cracked glass.
var _crack_level := 0.0
var _crack_stage := 0
var _crack_pulse := 0.0
var _acid := 0.0
## Acid drops on the glass: density, slide-off progress (0 = none, then up to
## 1 over DROP_CLEAR_TIME), their own clock (slower with Reduced Flash),
## and the Acid Storm tint.
const DROP_CLEAR_TIME := 0.5
var _drops := 0.0
var _drop_wipe := 0.0
var _drop_time := 0.0
var _drop_acid := 0.0
var _breath := 0.12
var _breath_phase := 0.0
var _breach := 0.0
var _hurt := 0.0
var _last_yaw := 0.0
var _last_pitch := 0.0
var _has_cam := false
var _vel_offset := Vector2.ZERO
var _bob_phase := 0.0
var _warming := false


func _ready() -> void:
	layer = 3
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		hide()
		set_process(false)
		return
	_glass_mat = ShaderMaterial.new()
	_glass_mat.shader = GLASS_SHADER
	_glass = ColorRect.new()
	_glass.name = "VisorGlass"
	_glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glass.material = _glass_mat
	add_child(_glass)

	# Cracks sit on the glass, under the gasket frame.
	_cracks = VisorCracks.new()
	_cracks.name = "VisorCracks"
	add_child(_cracks)

	_frame = VisorFrame.new()
	_frame.name = "VisorFrame"
	add_child(_frame)


func warm_shaders(active: bool) -> void:
	_warming = active
	if _glass_mat:
		_glass_mat.set_shader_parameter("rain_amount", 0.0)
		_glass_mat.set_shader_parameter("breath_amount", 0.0)
		_glass_mat.set_shader_parameter("breach_amount", 0.0)
		_glass_mat.set_shader_parameter("hurt_amount", 0.0)
		_glass_mat.set_shader_parameter("crack_corners", Vector4.ZERO)
		_glass_mat.set_shader_parameter("crack_deep", 0.0)
		_glass_mat.set_shader_parameter("crack_pulse", 0.0)


func trigger_hurt(intensity := 0.85) -> void:
	_hurt = maxf(_hurt, clampf(intensity, 0.0, 1.0))
	if _crack_level > 0.05:
		_crack_pulse = maxf(_crack_pulse, 0.35 + 0.4 * clampf(intensity, 0.0, 1.0))
	if not Settings.reduced_flash:
		_vel_offset += Vector2(randf_range(-6.0, 6.0), 5.0)


func trigger_recoil(kick := 2.4) -> void:
	if not Settings.reduced_flash:
		_vel_offset.y = clampf(_vel_offset.y + kick, -12.0, 12.0)


func _process(delta: float) -> void:
	if _warming:
		return
	var player := get_tree().get_first_node_in_group("local_player") as Player
	if player == null:
		return
	var cam := get_viewport().get_camera_3d()
	var state := player.state
	var is_spectating := state == "out" and SpectatorView.has_target(get_tree(), player)
	visible = not is_spectating
	if not visible:
		visor_offset = Vector2.ZERO
		return

	# --- Parallax from camera turn velocity + footsteps ---
	if cam != null:
		var fwd := -cam.global_basis.z
		var yaw := atan2(fwd.x, fwd.z)
		var pitch := asin(clampf(fwd.y, -1.0, 1.0))
		if _has_cam and not Settings.reduced_flash:
			var dyaw := wrapf(yaw - _last_yaw, -PI, PI)
			var dpitch := pitch - _last_pitch
			_vel_offset.x = clampf(_vel_offset.x - dyaw * 34.0, -14.0, 14.0)
			_vel_offset.y = clampf(_vel_offset.y + dpitch * 28.0, -10.0, 10.0)
		_last_yaw = yaw
		_last_pitch = pitch
		_has_cam = true
	var horiz_speed := Vector2(player.velocity.x, player.velocity.z).length()
	var moving := horiz_speed > 0.35 and state == "ok" and player.is_on_floor()
	var sprinting := moving and player.is_sprinting
	var bob := Vector2.ZERO
	if moving and not Settings.reduced_flash:
		_bob_phase += delta * (11.5 if sprinting else 7.2)
		var amp := 2.6 if sprinting else 1.2
		bob = Vector2(sin(_bob_phase * 0.5) * amp, absf(cos(_bob_phase)) * amp * 0.85)
	_vel_offset = _vel_offset.lerp(Vector2.ZERO, 1.0 - exp(-9.5 * delta))
	var target_offset := Vector2.ZERO if Settings.reduced_flash else (_vel_offset + bob).clamp(Vector2(-14, -10), Vector2(14, 10))
	visor_offset = visor_offset.lerp(target_offset, 1.0 - exp(-14.0 * delta))

	# --- Environmental glass state: rain beads, breath fog, acid, breach ---
	var hazard: String = player.acid_hazard() if state in ["ok", "downed"] else ""
	var exposed_rain := hazard == "rain"
	var exposed_puddle := hazard == "puddle"
	_update_drops(delta, exposed_rain or (exposed_puddle and not player.sheltered))

	var acid_goal := 1.0 if WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM else (0.55 if exposed_rain or exposed_puddle else 0.0)
	_acid = move_toward(_acid, acid_goal, delta * 0.8)

	var hp_frac := clampf(player.health / maxf(player.max_health, 1.0), 0.0, 1.0)
	var exertion := (0.62 if sprinting else (0.22 if moving else 0.08))
	var stress := (1.0 - hp_frac) * 0.65 + (0.28 if exposed_rain or exposed_puddle else 0.0)
	var breath_goal := clampf(exertion + stress, 0.08, 1.0)
	if state == "downed":
		breath_goal = 0.85
	_breath = move_toward(_breath, breath_goal, delta * 0.65)
	var breath_speed := lerpf(1.9, 4.8, clampf((0.65 if sprinting else 0.0) + (1.0 - hp_frac), 0.0, 1.0))
	_breath_phase = fmod(_breath_phase + delta * breath_speed, TAU)

	var breach_goal := 1.0 if (state == "ok" and player.suit_integrity < 25.0 and (exposed_rain or exposed_puddle or player.holding_leaky)) else 0.0
	_breach = move_toward(_breach, breach_goal, delta * 3.0)
	_hurt = maxf(0.0, _hurt - delta * 2.1)
	_update_cracks(delta, player, hp_frac, exposed_rain or exposed_puddle)

	# --- Update shader uniforms ---
	var view_size := get_viewport().get_visible_rect().size
	var uv_shift := Vector2(visor_offset.x / maxf(view_size.x, 1.0), visor_offset.y / maxf(view_size.y, 1.0)) * 0.55
	_glass_mat.set_shader_parameter("rain_amount", _drops)
	_glass_mat.set_shader_parameter("rain_wipe", _drop_wipe)
	_glass_mat.set_shader_parameter("rain_time", _drop_time)
	_glass_mat.set_shader_parameter("rain_acid", _drop_acid)
	_glass_mat.set_shader_parameter("acid_amount", _acid)
	_glass_mat.set_shader_parameter("breath_amount", _breath)
	_glass_mat.set_shader_parameter("breath_phase", _breath_phase)
	_glass_mat.set_shader_parameter("breach_amount", _breach)
	_glass_mat.set_shader_parameter("hurt_amount", _hurt * Settings.flash_scale())
	_glass_mat.set_shader_parameter("reduced_flash", float(BroadcastUI.reduced_flash()))
	_glass_mat.set_shader_parameter("visor_shift", uv_shift)
	_glass_mat.set_shader_parameter("crack_corners", _cracks.corner_growth())
	_glass_mat.set_shader_parameter("crack_deep", smoothstep(2.9, 3.6, _crack_level))
	_glass_mat.set_shader_parameter("crack_pulse", _cracks.pulse)

	# --- Update helmet rim bezel color & parallax ---
	var rim_accent := BroadcastUI.HELMET_CYAN
	var glow := 0.24
	if state == "downed" or _breach > 0.2 or _hurt > 0.25:
		rim_accent = BroadcastUI.HELMET_RED
		glow = 0.56
	elif state == "turned":
		rim_accent = BroadcastUI.HELMET_ACID
		glow = 0.50
	elif exposed_rain or exposed_puddle:
		rim_accent = BroadcastUI.HELMET_ACID
		glow = 0.36
	elif hazard == "shelter":
		rim_accent = BroadcastUI.HELMET_CYAN
		glow = 0.30
	else:
		rim_accent = BroadcastUI.HELMET_AMBER
		glow = 0.22
	_frame.accent = rim_accent
	_frame.rim_glow = glow
	_frame.parallax = visor_offset
	_frame.breach = _breach
	_frame.downed = state == "downed"
	_frame.queue_redraw()


## Suit integrity wears the visor polycarbonate down: a hairline appears at
## 75% suit and the web spreads one stage per 20% lost (heavy health damage adds
## a little stress). Healing clears it back out.
func _update_cracks(delta: float, player: Player, hp_frac: float, exposed: bool) -> void:
	var hp_stress := clampf((0.5 - hp_frac) / 0.5, 0.0, 1.0) * 8.0
	var effective := player.suit_integrity - hp_stress
	var goal := clampf((75.0 - effective) / 20.0, 0.0, VisorCracks.MAX_LEVEL)
	var stage := 0 if goal <= 0.0 else mini(int(goal) + 1, 4)
	if stage > _crack_stage:
		_crack_pulse = 1.0
	_crack_stage = stage
	_crack_level = move_toward(_crack_level, goal, delta * (2.4 if goal > _crack_level else 0.8))
	_crack_pulse = maxf(0.0, _crack_pulse - delta * 1.5)
	var reduced := BroadcastUI.reduced_flash()
	_cracks.level = _crack_level
	_cracks.pulse = _crack_pulse * (0.3 if reduced else 1.0)
	_cracks.reduced = reduced
	_cracks.parallax = visor_offset
	_cracks.clock += delta
	# Under 10% suit acid seeps in through the cracks (faster when out in it).
	var leak_goal := 0.0 if player.suit_integrity >= 10.0 else 0.35 + 0.65 * (10.0 - player.suit_integrity) / 10.0
	_cracks.leak = move_toward(_cracks.leak, leak_goal, delta * 0.8)
	_cracks.step_leak(delta, 1.6 if exposed else 1.0)
	var acid_lit := exposed or _cracks.leak > 0.05 or WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM
	_cracks.bleed_col = BroadcastUI.HELMET_ACID.lerp(BroadcastUI.HELMET_RED, 0.35) if acid_lit else BroadcastUI.HELMET_RED
	_cracks.queue_redraw()


## Rain on the helmet: drops keep landing while the head is out in the rain
## (more of them as the storm builds). Once under cover they slide off as a
## sheet, finishing the same downward motion even if exposure resumes.
func _update_drops(delta: float, head_exposed: bool) -> void:
	if _drops > 0.0 and (not head_exposed or _drop_wipe > 0.0):
		var runoff_left := (1.0 - _drop_wipe) * DROP_CLEAR_TIME
		if delta < runoff_left:
			# Keep the current beads fixed relative to the sliding sheet.
			_drop_wipe += delta / DROP_CLEAR_TIME
			return
		delta -= runoff_left
		_drops = 0.0
		_drop_wipe = 0.0
		_drop_time = 0.0
	if not head_exposed:
		return
	var acid_storm := WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM
	if _drops <= 0.0:
		_drop_acid = float(acid_storm)
	_drop_time += delta * (0.6 if BroadcastUI.reduced_flash() else 1.0)
	_drop_acid = move_toward(_drop_acid, float(acid_storm), delta * 0.8)
	var goal := clampf(0.3 + WeatherManager.storm_intensity * 0.7, 0.0, 1.0)
	_drops = move_toward(_drops, goal, delta * 1.5)
