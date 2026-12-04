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

		# --- Authentic jagged hairline polycarbonate crack in outer upper-right corner on suit breach ---
		if breach > 0.08:
			var ca := clampf(breach, 0.0, 1.0) * 0.72
			var o := Vector2(w - 14.0 + px * 0.65, 28.0 + py * 0.65)
			var main_crack := PackedVector2Array([
				o, o + Vector2(-24, 18), o + Vector2(-46, 29), o + Vector2(-78, 56), o + Vector2(-104, 72)
			])
			var branch_a := PackedVector2Array([
				o + Vector2(-24, 18), o + Vector2(-38, 44), o + Vector2(-48, 70)
			])
			var branch_b := PackedVector2Array([
				o + Vector2(-46, 29), o + Vector2(-82, 24), o + Vector2(-112, 34)
			])
			for line_pts in [main_crack, branch_a, branch_b]:
				draw_polyline(line_pts, Color(BroadcastUI.HELMET_RIM, ca * 0.75), 2.2, true)
				draw_polyline(line_pts, Color(BroadcastUI.HELMET_PAPER, ca * 0.85), 1.0, true)

		# --- Subtle inner optical curved brow line (faint projected visor registration arc) ---
		var reg_col := Color(accent, 0.16 if not downed else 0.30)
		var reg_pts := PackedVector2Array()
		for i in range(13):
			var u := (float(i) / 12.0) * 2.0 - 1.0
			var rx := w * 0.5 + u * (w * 0.34) + px * 0.85
			var ry := 12.0 + 7.0 * u * u + py * 0.85
			reg_pts.append(Vector2(rx, ry))
		draw_polyline(reg_pts, reg_col, 1.0, true)


var visor_offset := Vector2.ZERO

var _glass: ColorRect
var _glass_mat: ShaderMaterial
var _frame: VisorFrame
var _acid := 0.0
## Acid drops on the glass: density, slide-off progress (0 = none, then up to
## 1 over DROP_CLEAR_TIME), their own clock (slower with Reduced Flash),
## and the Acid Storm tint.
const DROP_CLEAR_TIME := 0.5
var _drops := 0.0
var _drop_wipe := 0.0
var _drop_time := 0.0
var _drop_acid := 0.0
var _head_wet := false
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


func trigger_hurt(intensity := 0.85) -> void:
	_hurt = maxf(_hurt, clampf(intensity, 0.0, 1.0))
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


## Rain on the helmet: drops keep landing while the head is out in the rain
## (more of them as the storm builds); once under cover they slide off as a
## sheet and the glass is clear about half a second later.
func _update_drops(delta: float, head_exposed: bool) -> void:
	var steady := BroadcastUI.reduced_flash()
	if not head_exposed:
		_head_wet = false
		if _drops > 0.0:
			# Hold the last wet frame's beads while they run off the glass.
			_drop_wipe = minf(1.0, _drop_wipe + delta / DROP_CLEAR_TIME)
			if _drop_wipe >= 1.0:
				_drops = 0.0
		return
	if not _head_wet:
		_head_wet = true
		if _drops <= 0.0:
			_drop_time = 0.0
			_drop_wipe = 0.0
			_drop_acid = float(WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM)
	_drop_wipe = move_toward(_drop_wipe, 0.0, delta / DROP_CLEAR_TIME)
	_drop_time += delta * (0.6 if steady else 1.0)
	var acid_storm := WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM
	_drop_acid = move_toward(_drop_acid, float(acid_storm), delta * 0.8)
	var goal := clampf(0.3 + WeatherManager.storm_intensity * 0.7, 0.0, 1.0)
	_drops = move_toward(_drops, goal, delta * 1.5)
