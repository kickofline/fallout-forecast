class_name HelmetVitalsCluster
extends Control
## Bottom-left 1987 hazmat helmet biomonitor cluster:
## - Live scrolling ECG vital-sign oscilloscope + segmented health meter
## - Suit-integrity gauge with etched ticks and a hazmat suit glyph
## - Analog Geiger / acid dosimeter semicircular dial with jittering needle
## - Pure icon utility strip (decon, static charge)
## - Active enemy/squad mutation glyph pills (no text)

const SIZE := Vector2(224.0, 116.0)
const ECG_SAMPLES := 44
const TRAIL_DELAY := 0.35
const REPAIR_TINT_TIME := 1.4

var _clock := 0.0
var _ecg_phase := 0.0
var _ecg_points := PackedFloat32Array()
var _ecg_acc := 0.0

var _hp := 100.0
var _max_hp := 100.0
var _hp_smooth := 100.0
var _hp_trail := 100.0
var _hp_hold := 0.0
var _invuln := false
var _state := "ok"

var _suit := 100.0
var _suit_color := Color.WHITE
var _suit_trail := 100.0
var _suit_hold := 0.0
var _repair_tint_left := 0.0

var _dosimeter := 0.0
var _dosimeter_needle := 0.0
var _geiger_kick := 0.0
var _geiger_timer := 0.0
## Suit gauge: the host's drain rate (integrity/s), the needle's tremble while
## draining, and how settled the sealed (sheltered) state is.
const SEALED_GREEN := Color("#52f59a")
var _drain_rate := 0.0
var _tremble := 0.0
var _sealed := 0.0
## Keeps the cluster awake for a moment after reaching cover so the sealed
## state is seen.
var _seal_show := 0.0

var _hazard_kind := ""
var _hazard_color := BroadcastUI.HELMET_CYAN
var _draining := false
var _repairing := false
var _breach := false
var _leaky := false

var _decon := 0
var _static_active := false
var _static_val := 0.0

# Mutation icon containers (positioned neatly above the ECG instrument).
var _mut_row := HBoxContainer.new()
var _enemy_icons := HBoxContainer.new()
var _squad_icons := HBoxContainer.new()
var _mut_div := ColorRect.new()
var _enemy_ids: Array = []
var _squad_ids: Array = []
var _mut_flash := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE
	_suit_color = readable_suit_color(Cosmetics.color(Settings.suit_color))
	_ecg_points.resize(ECG_SAMPLES)
	for i in ECG_SAMPLES:
		_ecg_points[i] = 0.0

	_mut_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mut_row.position = Vector2(2.0, -20.0)
	_mut_row.add_theme_constant_override("separation", 4)
	add_child(_mut_row)
	_enemy_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_enemy_icons.add_theme_constant_override("separation", 3)
	_mut_row.add_child(_enemy_icons)
	_mut_div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mut_div.custom_minimum_size = Vector2(1.0, 14.0)
	_mut_div.color = Color(BroadcastUI.HELMET_AMBER_DIM, 0.7)
	_mut_div.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_mut_row.add_child(_mut_div)
	_squad_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_squad_icons.add_theme_constant_override("separation", 3)
	_mut_row.add_child(_squad_icons)
	_mut_row.hide()


func update_mutations(delta: float) -> void:
	var roll := GameManager.mutations
	if roll == null:
		return
	var changed := false
	if roll.active != _enemy_ids:
		_enemy_ids = roll.active.duplicate()
		_clear_row(_enemy_icons)
		for id in _enemy_ids:
			var entry: MutationData = roll.table.get_entry(id)
			if entry:
				_enemy_icons.add_child(_make_icon(id, entry.color))
		changed = true
	if roll.player_mutations != _squad_ids:
		_squad_ids = roll.player_mutations.duplicate()
		_clear_row(_squad_icons)
		for id in _squad_ids:
			if GameManager.PLAYER_MUTATIONS.has(id):
				_squad_icons.add_child(_make_icon(id, GameManager.PLAYER_MUTATIONS[id].color))
		changed = true
	if changed:
		_mut_flash = 2.4
		_mut_row.visible = not _enemy_ids.is_empty() or not _squad_ids.is_empty()
		_mut_div.visible = not _enemy_ids.is_empty() and not _squad_ids.is_empty()
	_mut_flash = maxf(0.0, _mut_flash - delta)
	_mut_row.modulate.a = move_toward(_mut_row.modulate.a, 1.0 if _mut_flash > 0.0 else 0.65, delta * 3.0)


func _clear_row(row: Control) -> void:
	for c in row.get_children():
		row.remove_child(c)
		c.queue_free()


func _make_icon(kind: String, col: Color) -> GameIcon:
	var ic := GameIcon.new()
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.kind = kind
	ic.color = col
	ic.custom_minimum_size = Vector2(15.0, 15.0)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return ic


static func readable_suit_color(color: Color) -> Color:
	# Lift dark hues against the visor glass. Keep brighter palette entries exact.
	const MIN_LUMINANCE := 0.25
	var linear := color.srgb_to_linear()
	var luminance := linear.get_luminance()
	if luminance >= MIN_LUMINANCE:
		return color
	return linear.lightened((MIN_LUMINANCE - luminance) / (1.0 - luminance)).linear_to_srgb()


func update_vitals(player: Player, delta: float) -> bool:
	_clock += delta
	_state = player.state
	_max_hp = maxf(player.max_health, 1.0)
	_hp = clampf(player.health, 0.0, _max_hp)
	_hp_smooth = lerpf(_hp_smooth, _hp, 1.0 - exp(-14.0 * delta))
	_invuln = player.invulnerable

	# Damage ghost trail for health.
	if _hp >= _hp_trail:
		_hp_trail = _hp
		_hp_hold = TRAIL_DELAY
	else:
		_hp_hold -= delta
		if _hp_hold <= 0.0:
			_hp_trail = move_toward(_hp_trail, _hp, delta * 58.0)

	var suit_color := player.suit_color if player.suit_color.a > 0.0 else Cosmetics.color(Settings.suit_color)
	_suit_color = readable_suit_color(suit_color)
	var suit := clampf(player.suit_integrity, 0.0, 100.0)
	var restored := suit > _suit
	_suit = suit
	if _suit >= _suit_trail:
		_suit_trail = _suit
		_suit_hold = TRAIL_DELAY
	else:
		_suit_hold -= delta
		if _suit_hold <= 0.0:
			_suit_trail = move_toward(_suit_trail, _suit, delta * 46.0)

	# Determine diegetic exposure / filter status (no text labels!).
	var hazard: String = player.acid_hazard() if _state in ["ok", "downed"] else ""
	_leaky = _state == "ok" and player.holding_leaky
	var repairing_zone: bool = _state == "ok" and _suit < 100.0 and WeaponProjectile.repairing(player.global_position + Vector3.UP, get_tree())
	var flare_dry: bool = _state == "ok" and hazard == "rain" and WeaponProjectile.dries(player.global_position + Vector3.UP, get_tree())
	var protected := hazard == "shelter"
	_breach = _suit < 25.0
	_draining = (hazard in ["rain", "puddle"] or _leaky) and not repairing_zone
	_repair_tint_left = REPAIR_TINT_TIME if repairing_zone or restored else maxf(0.0, _repair_tint_left - delta)
	_repairing = _repair_tint_left > 0.0
	_drain_rate = player.suit_drain_rate(hazard) if _state == "ok" and _draining else 0.0
	# Sheltered in a live storm: the gauge settles into a steady sealed state.
	var sealed_now := protected and _state == "ok" and not _leaky
	if sealed_now and _sealed <= 0.0:
		_seal_show = 3.0
	_seal_show = maxf(0.0, _seal_show - delta)
	_sealed = move_toward(_sealed, 1.0 if sealed_now else 0.0, delta * 4.0)

	if _leaky:
		_hazard_kind = "leak"
		_hazard_color = BroadcastUI.HELMET_RED
	elif flare_dry:
		_hazard_kind = "flare"
		_hazard_color = BroadcastUI.HELMET_AMBER
	elif _repairing:
		_hazard_kind = "repair"
		_hazard_color = BroadcastUI.HELMET_ACID
	elif hazard == "puddle":
		_hazard_kind = "puddle"
		_hazard_color = BroadcastUI.HELMET_RED if _breach else BroadcastUI.HELMET_ACID
	elif hazard == "rain":
		_hazard_kind = "acid_rain" if WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM else "rain"
		_hazard_color = BroadcastUI.HELMET_RED if _breach else BroadcastUI.HELMET_ACID
	elif protected:
		_hazard_kind = "shelter"
		_hazard_color = BroadcastUI.HELMET_CYAN
	else:
		_hazard_kind = ""
		_hazard_color = BroadcastUI.HELMET_CYAN

	# Analog Geiger / acid dosimeter reading (0..1).
	var dose_target := 0.04
	if _state in ["ok", "downed"]:
		if hazard == "puddle":
			dose_target = clampf(0.74 + WeatherManager.storm_intensity * 0.26, 0.74, 1.0)
		elif hazard == "rain":
			dose_target = clampf(0.2 + _drain_rate / 7.5, 0.22, 0.96)
		elif _leaky:
			dose_target = 0.62
		elif WeatherManager.is_raining():
			# Faint ambient background clicks under shelter during storm.
			dose_target = 0.08 + WeatherManager.storm_intensity * 0.08
		if WeatherManager.storm_state == WeatherManager.StormState.ACID_STORM and hazard in ["rain", "puddle"]:
			dose_target = maxf(dose_target, 0.92)
	_dosimeter = move_toward(_dosimeter, dose_target, delta * 2.2)
	_geiger_timer -= delta
	if _geiger_timer <= 0.0:
		var click_rate := lerpf(0.28, 0.045, _dosimeter)
		_geiger_timer = click_rate * randf_range(0.65, 1.35)
		if not Settings.reduced_flash and not sealed_now:
			_geiger_kick = randf_range(-0.04, 0.11) * (0.2 + _dosimeter)
	_geiger_kick = move_toward(_geiger_kick, 0.0, delta * 1.4)
	# While the suit is being eaten the needle trembles with the drain rate;
	# under cover it settles.
	var tremble_goal := clampf(0.012 + _drain_rate * 0.008, 0.0, 0.06) if _drain_rate > 0.0 else 0.0
	_tremble = move_toward(_tremble, tremble_goal * (0.3 if Settings.reduced_flash else 1.0), delta * 0.5)
	var shake := (sin(_clock * 47.0) * 0.6 + sin(_clock * 71.0 + 1.3) * 0.4) * _tremble
	_dosimeter_needle = clampf(_dosimeter + _geiger_kick + shake, 0.0, 1.05)

	# Advance ECG oscilloscope waveform.
	var hp_frac := _hp / _max_hp
	var bpm_hz := 1.15
	if _state == "downed":
		bpm_hz = 2.6
	elif _state == "out":
		bpm_hz = 0.0
	else:
		bpm_hz = lerpf(2.35, 1.1, hp_frac) + (0.45 if player.is_sprinting else 0.0)
	_ecg_acc += delta
	var sample_step := 1.0 / 32.0
	while _ecg_acc >= sample_step:
		_ecg_acc -= sample_step
		_ecg_phase = fmod(_ecg_phase + sample_step * bpm_hz, 1.0)
		var sample := _sample_ecg(_ecg_phase, hp_frac)
		for i in range(ECG_SAMPLES - 1):
			_ecg_points[i] = _ecg_points[i + 1]
		_ecg_points[ECG_SAMPLES - 1] = sample

	# Utility strip state.
	_decon = GameManager.decon_charges
	_static_active = GameManager.has_mutation("static_charge") and player.static_charge > 0.01
	_static_val = player.static_charge

	queue_redraw()
	return _draining or _repairing or _seal_show > 0.0 or _hp < _max_hp * 0.55 or _suit < 55.0 or _state != "ok"


func _sample_ecg(t: float, hp_frac: float) -> float:
	if _state == "out":
		return 0.0
	if _state == "downed":
		# Weak erratic fibrillation + occasional spike.
		return sin(t * TAU * 3.0) * 0.16 + (0.55 if t > 0.46 and t < 0.52 else 0.0)
	var amp := lerpf(1.15, 0.85, hp_frac)
	# Classic P-QRS-T complex across phase 0..1.
	var v := 0.0
	if t > 0.12 and t < 0.22:
		v = 0.18 * sin((t - 0.12) / 0.10 * PI)  # P wave
	elif t >= 0.27 and t < 0.31:
		v = -0.22 * sin((t - 0.27) / 0.04 * PI)  # Q dip
	elif t >= 0.31 and t < 0.37:
		v = 1.0 * sin((t - 0.31) / 0.06 * PI)  # R sharp spike
	elif t >= 0.37 and t < 0.42:
		v = -0.34 * sin((t - 0.37) / 0.05 * PI)  # S trough
	elif t >= 0.50 and t < 0.66:
		v = 0.26 * sin((t - 0.50) / 0.16 * PI)  # T recovery wave
	return v * amp


func _draw() -> void:
	var hp_frac := clampf(_hp_smooth / _max_hp, 0.0, 1.0)
	var suit_frac := clampf(_suit / 100.0, 0.0, 1.0)
	var low_hp := (_hp / _max_hp <= 0.30 and _state == "ok") or _state == "downed"
	var pulse := 1.0 if Settings.reduced_flash else 0.58 + 0.42 * sin(_clock * 7.5)

	# Subtle etched left-side visor instrument frame line (no solid opaque box!).
	var frame_col := BroadcastUI.HELMET_RED if (_breach or low_hp) else BroadcastUI.HELMET_AMBER_DIM
	draw_line(Vector2(0.0, 6.0), Vector2(0.0, SIZE.y - 6.0), Color(frame_col, 0.65), 1.0, true)
	draw_line(Vector2(0.0, 6.0), Vector2(10.0, 6.0), Color(frame_col, 0.65), 1.0, true)
	draw_line(Vector2(0.0, SIZE.y - 6.0), Vector2(10.0, SIZE.y - 6.0), Color(frame_col, 0.65), 1.0, true)

	# =========================================================================
	# 1. TOP LEFT: ECG VITAL-SIGN OSCILLOSCOPE + SEGMENTED HEALTH BAR
	# =========================================================================
	var ecg_rect := Rect2(8.0, 6.0, 148.0, 32.0)
	var hp_col := BroadcastUI.HELMET_RED
	if low_hp:
		hp_col = Color(hp_col.lightened(0.26 * pulse), lerpf(0.78, 1.0, pulse))

	# Faint etched oscilloscope gridlines (no box fill — just faint visor tint).
	draw_rect(ecg_rect, Color(BroadcastUI.HELMET_RIM, 0.22))
	var base_y := ecg_rect.position.y + ecg_rect.size.y * 0.62
	draw_line(Vector2(ecg_rect.position.x, base_y), Vector2(ecg_rect.end.x, base_y), Color(hp_col, 0.16), 1.0)
	for gx in range(1, 5):
		var lx := ecg_rect.position.x + ecg_rect.size.x * (float(gx) / 5.0)
		draw_line(Vector2(lx, ecg_rect.position.y + 3.0), Vector2(lx, ecg_rect.end.y - 3.0), Color(hp_col, 0.10), 1.0)

	# ECG trace polyline with phosphor glow + hot leading dot.
	var trace := PackedVector2Array()
	for i in ECG_SAMPLES:
		var u := float(i) / float(ECG_SAMPLES - 1)
		var x := ecg_rect.position.x + u * ecg_rect.size.x
		var y := clampf(base_y - _ecg_points[i] * 14.0, ecg_rect.position.y + 2.0, ecg_rect.end.y - 2.0)
		trace.append(Vector2(x, y))
	if trace.size() >= 2:
		draw_polyline(trace, Color(hp_col, 0.26 * hp_col.a), 3.4, true)
		draw_polyline(trace, Color(hp_col, 0.92 * hp_col.a), 1.4, true)
		var tip := trace[trace.size() - 1]
		draw_circle(tip, 2.2, hp_col.lightened(0.38), true, -1.0, true)
		if _invuln:
			draw_circle(tip, 3.5, BroadcastUI.HELMET_CYAN, false, 1.0, true)

	# Segmented phosphor health bar directly below ECG.
	var hbar := Rect2(8.0, 41.0, 114.0, 7.0)
	draw_rect(hbar, Color(BroadcastUI.HELMET_RIM, 0.42))
	var h_trail_w := clampf(_hp_trail / _max_hp, 0.0, 1.0) * hbar.size.x
	var h_fill_w := hp_frac * hbar.size.x
	if h_trail_w > h_fill_w + 0.5:
		draw_rect(Rect2(hbar.position.x + h_fill_w, hbar.position.y, h_trail_w - h_fill_w, hbar.size.y),
			Color(BroadcastUI.HELMET_PAPER, 0.55 if Settings.reduced_flash else 0.82))
	var segs := 10
	var seg_gap := 2.0
	var seg_w := (hbar.size.x - seg_gap * float(segs - 1)) / float(segs)
	for i in segs:
		var sx := hbar.position.x + float(i) * (seg_w + seg_gap)
		var seg_lo := float(i) / float(segs)
		var seg_hi := float(i + 1) / float(segs)
		var fill_ratio := clampf((hp_frac - seg_lo) / (seg_hi - seg_lo), 0.0, 1.0)
		if fill_ratio > 0.0:
			draw_rect(Rect2(sx, hbar.position.y, seg_w * fill_ratio, hbar.size.y), hp_col)
		else:
			draw_rect(Rect2(sx, hbar.position.y + 2.0, seg_w, hbar.size.y - 4.0), Color(hp_col, 0.16))

	# HP digits share the health trace's critical pulse.
	var hp_num := str(roundi(_hp))
	BroadcastUI.helmet_draw_text(self, Vector2(126.0, 50.0), hp_num, 20, Color(hp_col, 0.92 * hp_col.a), HORIZONTAL_ALIGNMENT_RIGHT, 30.0)

	# =========================================================================
	# 2. MIDDLE LEFT: SUIT INTEGRITY METER
	# =========================================================================
	var filter_y := 58.0
	var suit_col := _suit_color
	if _repairing:
		var repair := minf(1.0, _repair_tint_left / 0.45)
		suit_col = suit_col.lerp(BroadcastUI.HELMET_ACID, 0.35 * repair)
	if _breach:
		suit_col = suit_col.lerp(BroadcastUI.HELMET_RED, lerpf(0.35, 1.0, pulse))

	GameIcon.helmet_draw_glyph(self, Vector2(15.5, filter_y + 10.0), "hazmat_suit", suit_col, 22.0)

	# Slotted filter-cartridge housing (10 angled canister cells + scale ticks).
	var sbar := Rect2(29.0, filter_y + 3.0, 102.0, 12.0)
	draw_rect(sbar, Color(BroadcastUI.HELMET_RIM, 0.42))
	draw_rect(sbar, Color(suit_col, 0.55), false, 1.0)
	# Cartridge nozzle cap on right end.
	draw_rect(Rect2(sbar.end.x, sbar.position.y + 3.0, 3.0, sbar.size.y - 6.0), Color(suit_col, 0.7))

	var s_trail_w := clampf(_suit_trail / 100.0, 0.0, 1.0) * (sbar.size.x - 4.0)
	var s_fill_w := suit_frac * (sbar.size.x - 4.0)
	if s_trail_w > s_fill_w + 0.5:
		draw_rect(Rect2(sbar.position.x + 2.0 + s_fill_w, sbar.position.y + 2.0, s_trail_w - s_fill_w, sbar.size.y - 4.0),
			Color(BroadcastUI.HELMET_PAPER, 0.5 if Settings.reduced_flash else 0.78))

	var cells := 10
	var cgap := 1.5
	var cw := (sbar.size.x - 4.0 - cgap * float(cells - 1)) / float(cells)
	for i in cells:
		var cx := sbar.position.x + 2.0 + float(i) * (cw + cgap)
		var lo := float(i) / float(cells)
		var hi := float(i + 1) / float(cells)
		var ratio := clampf((suit_frac - lo) / (hi - lo), 0.0, 1.0)
		if ratio > 0.0:
			draw_rect(Rect2(cx, sbar.position.y + 2.0, cw * ratio, sbar.size.y - 4.0), suit_col)
		else:
			draw_rect(Rect2(cx, sbar.position.y + 4.0, cw, sbar.size.y - 8.0), Color(suit_col, 0.14))

	# Etched tick marks along bottom edge of filter gauge (0, 25, 50, 75, 100).
	for t in 5:
		var tx := sbar.position.x + sbar.size.x * (float(t) / 4.0)
		draw_line(Vector2(tx, sbar.end.y), Vector2(tx, sbar.end.y + (3.5 if t % 2 == 0 else 2.0)), Color(suit_col, 0.45), 1.0)

	# Animated drain / repair chevron motion inside the gauge edge (pure motion cue!).
	if (_draining or _repairing) and not Settings.reduced_flash:
		var dir := 1.0 if _repairing else -1.0
		var phase := fmod(_clock * 2.8, 1.0)
		var chev_x := sbar.position.x + 8.0 + (phase if _repairing else 1.0 - phase) * (sbar.size.x - 16.0)
		var cy := sbar.position.y + sbar.size.y * 0.5
		var ccol := Color(BroadcastUI.HELMET_PAPER, 0.75 * sin(phase * PI))
		draw_polyline(PackedVector2Array([
			Vector2(chev_x - dir * 3.0, cy - 3.0),
			Vector2(chev_x + dir * 2.0, cy),
			Vector2(chev_x - dir * 3.0, cy + 3.0),
		]), ccol, 1.4, true)

	# Diegetic hazard/shelter status lamp right of the filter cartridge (icon + color only!).
	if not _hazard_kind.is_empty():
		var lamp_center := Vector2(146.0, filter_y + 9.0)
		var lamp_col := Color(_hazard_color, pulse if (_breach and _draining) or _leaky else 0.95)
		var lamp_rect := Rect2(lamp_center - Vector2(9.0, 9.0), Vector2(18.0, 18.0))
		draw_rect(lamp_rect, Color(lamp_col, 0.15))
		draw_rect(lamp_rect, Color(lamp_col, 0.7), false, 1.0)
		GameIcon.helmet_draw_glyph(self, lamp_center, _hazard_kind, lamp_col, 13.0)

	# =========================================================================
	# 3. RIGHT SIDE: ANALOG GEIGER / ACID DOSIMETER DIAL (SEMICIRCULAR NEEDLE)
	# =========================================================================
	var dial_center := Vector2(189.0, 62.0)
	var dial_r := 29.0
	var a_start := PI * 0.85
	var a_end := PI * 2.15
	var a_span := a_end - a_start

	# Faint curved gauge backing arc.
	draw_arc(dial_center, dial_r, a_start, a_end, 24, Color(BroadcastUI.HELMET_RIM, 0.45), 6.0, true)
	# Suit-colored nominal arc and fixed exposure warning zones.
	draw_arc(dial_center, dial_r, a_start, a_start + a_span * 0.48, 12, Color(suit_col, 0.75), 2.0, true)
	draw_arc(dial_center, dial_r, a_start + a_span * 0.48, a_start + a_span * 0.78, 10, Color(BroadcastUI.HELMET_ACID, 0.72), 2.5, true)
	draw_arc(dial_center, dial_r, a_start + a_span * 0.78, a_end, 8, Color(BroadcastUI.HELMET_RED, 0.88), 3.0, true)

	# Etched radial tick marks.
	for i in 9:
		var f := float(i) / 8.0
		var ang := a_start + a_span * f
		var d := Vector2.from_angle(ang)
		var inner_r := dial_r - (7.0 if i % 2 == 0 else 4.5)
		var tcol := BroadcastUI.HELMET_RED if f >= 0.75 else (BroadcastUI.HELMET_ACID if f >= 0.5 else suit_col)
		draw_line(dial_center + d * inner_r, dial_center + d * (dial_r + 1.0), Color(tcol, 0.85), 1.0, true)

	# Center civil-defense trefoil glyph inside dial (lights up acid/red under exposure).
	var g_col := BroadcastUI.HELMET_RED if _dosimeter > 0.78 else (BroadcastUI.HELMET_ACID if _dosimeter > 0.25 else BroadcastUI.HELMET_AMBER_DIM)
	GameIcon.helmet_draw_glyph(self, dial_center + Vector2(0.0, -7.0), "geiger", Color(g_col, 0.45 + _dosimeter * 0.55), 14.0)

	# Physical dosimeter needle!
	var needle_ang := a_start + a_span * clampf(_dosimeter_needle, 0.0, 1.0)
	var ndir := Vector2.from_angle(needle_ang)
	var needle_col := BroadcastUI.HELMET_RED if _dosimeter_needle > 0.78 else (BroadcastUI.HELMET_ACID if _dosimeter_needle > 0.4 else suit_col)
	draw_line(dial_center - ndir * 5.0, dial_center + ndir * (dial_r - 3.0), Color(BroadcastUI.HELMET_RIM, 0.85), 3.2, true)
	draw_line(dial_center - ndir * 4.0, dial_center + ndir * (dial_r - 3.0), needle_col, 1.6, true)
	draw_circle(dial_center, 3.2, BroadcastUI.HELMET_BEZEL)
	draw_circle(dial_center, 1.8, BroadcastUI.HELMET_PAPER)

	# A steady green pivot ring marks the sealed state.
	if _sealed > 0.01:
		var seal_col := Color(SEALED_GREEN, 0.9 * _sealed)
		draw_arc(dial_center, 5.5, 0.0, TAU, 16, seal_col, 1.4, true)
	# Draining: red chevrons pour out under the dial's red end, faster as the
	# suit drains faster (steady with Reduced Flash).
	if _drain_rate > 0.0:
		var chev_x := dial_center.x + 25.0
		var flow := 0.0 if Settings.reduced_flash else fmod(_clock * (1.2 + _drain_rate * 0.35), 1.0)
		for i in 3:
			var slot := fmod(float(i) / 3.0 + flow, 1.0)
			var cy := dial_center.y + 20.0 + slot * 22.0
			var a := 0.9 if Settings.reduced_flash else 0.3 + 0.7 * sin(slot * PI)
			var chevron := PackedVector2Array([
				Vector2(chev_x - 5.0, cy - 3.0), Vector2(chev_x, cy + 2.0), Vector2(chev_x + 5.0, cy - 3.0),
			])
			draw_polyline(chevron, Color(BroadcastUI.HELMET_RIM, 0.7 * a), 3.6, true)
			draw_polyline(chevron, Color(BroadcastUI.HELMET_RED, a), 2.0, true)

	# Compact numeric suit % tucked directly under the dial pivot.
	BroadcastUI.helmet_draw_text(self, dial_center + Vector2(-24.0, 18.0), "%d%%" % roundi(_suit), 16,
		Color(suit_col, 0.92), HORIZONTAL_ALIGNMENT_CENTER, 48.0)

	# =========================================================================
	# 4. BOTTOM STRIP: DECON CHARGES + STATIC CHARGE
	# =========================================================================
	var ux := 12.0
	var uy := 96.0
	# Decon shower icon + count.
	var decon_col := BroadcastUI.HELMET_CYAN if _decon > 0 else BroadcastUI.HELMET_AMBER_DIM
	GameIcon.helmet_draw_glyph(self, Vector2(ux + 7.0, uy + 1.0), "shower", decon_col, 15.0)
	BroadcastUI.helmet_draw_text(self, Vector2(ux + 18.0, uy + 7.0), str(_decon), 18, decon_col)
	ux += 42.0

	# Static charge lightning arc + %.
	if _static_active:
		var s_ready := _static_val >= 0.25
		var st_col := BroadcastUI.HELMET_AMBER if s_ready else BroadcastUI.HELMET_CYAN_DIM
		draw_arc(Vector2(ux + 8.0, uy + 1.0), 8.5, -PI * 0.5, -PI * 0.5 + TAU * clampf(_static_val, 0.0, 1.0), 16, st_col, 1.6, true)
		GameIcon.helmet_draw_glyph(self, Vector2(ux + 8.0, uy + 1.0), "static", st_col, 11.0)
		BroadcastUI.helmet_draw_text(self, Vector2(ux + 20.0, uy + 7.0), "%d%%" % roundi(_static_val * 100.0), 16, st_col)
