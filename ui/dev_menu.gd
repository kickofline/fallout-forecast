extends CanvasLayer
## Developer toolbench (debug builds only). F10 opens, Esc/F10 closes.
## Debug HUD reads `active_flags()` via the "dev_menu" group.

const PANEL_SIZE := Vector2(740, 600)
const TAB_NAMES: PackedStringArray = ["PLAYER", "WEAPONS", "ENEMIES", "WEATHER", "WORLD"]
const ENEMY_KINDS: PackedStringArray = ["drip", "gutter", "mister", "sleet", "hailstone", "undertow", "static", "smog", "thunderhead"]
const ENEMY_MUTATIONS: PackedStringArray = ["conductors", "molting", "undertow", "static_charge", "pressure_front", "false_clearing"]
const TIME_SCALES: PackedFloat32Array = [0.25, 0.5, 1.0, 2.0, 4.0]
const INTENSITY_VALS: PackedFloat32Array = [-1.0, 0.0, 0.3, 0.7, 1.0]
const INTENSITY_LBLS: PackedStringArray = ["AUTO", "0.0 CLEAR", "0.3 DRIZZLE", "0.7 DOWNPOUR", "1.0 ACID"]
const SANDBOX_ID := "sandbox"
const SANDBOX_SCENE := "res://levels/sandbox/level_sandbox.tscn"
const DRAW_MODES: PackedInt32Array = [Viewport.DEBUG_DRAW_DISABLED, Viewport.DEBUG_DRAW_WIREFRAME, Viewport.DEBUG_DRAW_OVERDRAW, Viewport.DEBUG_DRAW_UNSHADED]
const DRAW_NAMES: PackedStringArray = ["NORMAL", "WIREFRAME", "OVERDRAW", "UNSHADED"]
const OVERLAY_GROUPS: PackedStringArray = ["crate_station", "decon_shower", "shelter", "enemy_spawn", "puddles"]
const OVERLAY_NAMES: PackedStringArray = ["VENDING", "DECON", "SHELTER", "ENEMY SPAWN", "PUDDLE"]
const OVERLAY_COLORS: PackedColorArray = [BroadcastUI.AMBER, BroadcastUI.CYAN, BroadcastUI.ACID, BroadcastUI.PINK, Color(0.514, 0.722, 1.0)]
const LANDMARK_GROUPS: PackedStringArray = ["crate_station", "decon_shower", "player_spawn", "boss_anchor"]
const LANDMARK_NAMES: PackedStringArray = ["VENDING", "DECON", "SPAWN", "BOSS ANCHOR"]
const OVERLAY_RANGE := 140.0

class _ToggleRow extends RefCounted:
	var btn: Button
	var label: String
	var getter: Callable
	var text_fn: Callable
	func _init(b: Button, l: String, g: Callable, tf := Callable()) -> void:
		btn = b
		label = l
		getter = g
		text_fn = tf

class _ChoiceRow extends RefCounted:
	var btn: Button
	var selected: Callable
	var accent: Color
	func _init(b: Button, s: Callable, a: Color) -> void:
		btn = b
		selected = s
		accent = a

var god_mode := false
var infinite_ammo := false
var super_speed := false
var high_jump := false
var spawn_at_crosshair := true
var spawn_count := 1
var ai_frozen := false
var spawner_paused := false
var hold_weather := false
var intensity_lock := -1.0
var selected_tier := ItemCatalog.STANDARD
var equip_direct := false
var marker_overlay := false
var draw_mode := 0

var _panel := PanelContainer.new()
var _tab_buttons: Array[Button] = []
var _pages: Array[Control] = []
var _tab := 0
var _toggles: Array[_ToggleRow] = []
var _choices: Array[_ChoiceRow] = []
var _lit_keys: Dictionary[Button, String] = {}
var _base_move: Dictionary[Player, PackedFloat32Array] = {}
var _frozen_state: Dictionary[Node, Vector2i] = {}
var _flags_label: Label
var _message_label: Label
var _host_label: Label
var _landmarks: GridContainer
var _overlay_layer: CanvasLayer
var _overlay: Control
var _freeze_scan := 0.0
var _message_left := 0.0


func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return
	name = "DevMenu"
	add_to_group("dev_menu")
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 30
	_build()
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.name = "DevMarkerOverlay"
	_overlay_layer.layer = 29
	_overlay_layer.visible = false
	_overlay = BroadcastUI.full_rect(Control.new(), _overlay_layer)
	_overlay.draw.connect(_draw_overlay)
	if get_parent():
		get_parent().add_child.call_deferred(_overlay_layer)
	visible = false


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	if is_inside_tree() and get_viewport():
		get_viewport().debug_draw = Viewport.DEBUG_DRAW_DISABLED
	if ai_frozen:
		_set_ai_frozen(false)
	if spawner_paused:
		_set_spawner_paused(false)
	if hold_weather:
		hold_weather = false
		WeatherManager.hold = false
	if intensity_lock >= 0.0 and Net.is_host():
		WeatherManager.set_intensity_override(-1.0)
	super_speed = false
	high_jump = false
	_apply_movement()
	if is_instance_valid(_overlay_layer):
		_overlay_layer.queue_free()


func _build() -> void:
	var root := BroadcastUI.full_rect(Control.new())
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.35)
	BroadcastUI.full_rect(dim, root, true)
	var center := BroadcastUI.full_rect(CenterContainer.new(), root, true)
	_panel.theme = BroadcastUI.theme()
	_panel.custom_minimum_size = PANEL_SIZE
	_panel.add_theme_stylebox_override("panel", BroadcastUI.box(Color(BroadcastUI.INK, 0.96), BroadcastUI.CYAN, 3, 14, 14, 0))
	center.add_child(_panel)
	var col := BroadcastUI.vbox(_panel, 8)
	var header := BroadcastUI.hbox(col, 6)
	BroadcastUI.lbl(header, "DEVELOPER TOOLS", 30, BroadcastUI.CYAN)
	_host_label = BroadcastUI.lbl(header, "", BroadcastUI.T_META, BroadcastUI.MUTED, 0, HORIZONTAL_ALIGNMENT_CENTER)
	_host_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := _btn(header, "CLOSE  [F10]", _close)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	var tabs := BroadcastUI.hbox(col, 4)
	var group := ButtonGroup.new()
	for i: int in TAB_NAMES.size():
		var tab := Button.new()
		tab.text = TAB_NAMES[i]
		tab.toggle_mode = true
		tab.button_group = group
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		BroadcastUI.animate_button(tab)
		tab.pressed.connect(func() -> void: _show_tab(i))
		tabs.add_child(tab)
		_tab_buttons.append(tab)
	var pages := Control.new()
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pages.clip_contents = true
	col.add_child(pages)
	var builders: Array[Callable] = [_build_player, _build_weapons, _build_enemies, _build_weather, _build_world]
	for b: Callable in builders:
		var scroll := ScrollContainer.new()
		scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		pages.add_child(scroll)
		var box := BroadcastUI.vbox(scroll, 6)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.call(box)
		_pages.append(scroll)
	var strip := BroadcastUI.vbox(col, 0)
	strip.add_child(FrontEndTheme.hairline(Color(BroadcastUI.CYAN, 0.35), 2.0))
	_flags_label = BroadcastUI.lbl(strip, "", 20, BroadcastUI.ACID)
	_flags_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_label = BroadcastUI.lbl(strip, "", BroadcastUI.T_META, BroadcastUI.MUTED, 0, HORIZONTAL_ALIGNMENT_LEFT, true)
	_show_tab(0)


func _build_player(box: VBoxContainer) -> void:
	BroadcastUI.lbl(box, "CHEATS", 20, BroadcastUI.CYAN)
	var cheats := _grid(box)
	_toggle(cheats, "GOD MODE", func() -> bool: return god_mode, func(on: bool) -> void: god_mode = on)
	_toggle(cheats, "INFINITE AMMO", func() -> bool: return infinite_ammo, func(on: bool) -> void: infinite_ammo = on)
	_toggle(cheats, "SUPER SPEED (2x)", func() -> bool: return super_speed, func(on: bool) -> void:
		super_speed = on
		_apply_movement())
	_toggle(cheats, "HIGH JUMP", func() -> bool: return high_jump, func(on: bool) -> void:
		high_jump = on
		_apply_movement())
	BroadcastUI.lbl(box, "ACTIONS", 20, BroadcastUI.CYAN)
	var acts := _grid(box)
	var act_names: PackedStringArray = ["TELEPORT TO CROSSHAIR", "INSTANT REVIVE", "HEAL + FULL SUIT",
		"REFILL ALL AMMO", "FILL GRENADES & DOMES", "RESET INVENTORY", "+100 SCRAP", "+500 SCRAP"]
	var act_fns: Array[Callable] = [_teleport_to_crosshair, _instant_revive, _heal, _refill_ammo,
		_fill_grenades, _reset_inventory, func() -> void: _add_scrap(100), func() -> void: _add_scrap(500)]
	for i: int in act_names.size():
		_btn(acts, act_names[i], act_fns[i])
	BroadcastUI.lbl(box, "TIME SCALE", 20, BroadcastUI.CYAN)
	var times := BroadcastUI.hbox(box, 6)
	for f: float in TIME_SCALES:
		_choice(times, "%sx" % _scale_text(f), func() -> bool: return is_equal_approx(Engine.time_scale, f), func() -> void:
			Engine.time_scale = f
			_say("TIME SCALE %sx" % _scale_text(f)))


func _build_weapons(box: VBoxContainer) -> void:
	BroadcastUI.lbl(box, "TIER (APPLIES TO SPAWNED GUNS)", 20, BroadcastUI.CYAN)
	var tiers := BroadcastUI.hbox(box, 6)
	for t: int in ItemCatalog.TIER_NAMES.size():
		_choice(tiers, ItemCatalog.TIER_NAMES[t], func() -> bool: return selected_tier == t, func() -> void:
			selected_tier = t
			_say("TIER " + ItemCatalog.TIER_NAMES[t]), ItemCatalog.TIER_COLORS[t])
	var del := BroadcastUI.hbox(box, 6)
	_choice(del, "DROP IN FRONT", func() -> bool: return not equip_direct, func() -> void: equip_direct = false)
	_choice(del, "EQUIP DIRECTLY", func() -> bool: return equip_direct, func() -> void: equip_direct = true)
	BroadcastUI.lbl(box, "GUNS", 20, BroadcastUI.CYAN)
	var guns := _grid(box)
	for id: String in ItemCatalog.GUNS:
		var d := ItemCatalog.definition(id)
		var col := ItemCatalog.tier_color(id, 0) if d != null and (d.legendary or d.is_cursed()) else Color()
		_btn(guns, _item_name(id), func() -> void: _give_item(id), col)
	BroadcastUI.lbl(box, "THROWABLES / DEPLOYABLES / CONSUMABLES", 20, BroadcastUI.CYAN)
	var stacks := _grid(box)
	for id: String in ItemCatalog.STACKS:
		_btn(stacks, _item_name(id), func() -> void: _give_item(id))
	BroadcastUI.lbl(box, "SUPPLY", 20, BroadcastUI.CYAN)
	var sup := _grid(box)
	_btn(sup, "AIRDROP AT CROSSHAIR", _airdrop_at_crosshair)
	_btn(sup, "RESTOCK VENDING MACHINES", _restock_vending)
	_btn(sup, "CLEAR GROUND PICKUPS", _clear_pickups)


func _build_enemies(box: VBoxContainer) -> void:
	BroadcastUI.lbl(box, "SPAWN OPTIONS", 20, BroadcastUI.CYAN)
	var opts := _grid(box)
	_toggle(opts, "SPAWN AT CROSSHAIR", func() -> bool: return spawn_at_crosshair, func(on: bool) -> void: spawn_at_crosshair = on)
	var counts := BroadcastUI.hbox(opts, 6)
	for n: int in [1, 5]:
		_choice(counts, "x%d" % n, func() -> bool: return spawn_count == n, func() -> void: spawn_count = n)
	BroadcastUI.lbl(box, "SPAWN", 20, BroadcastUI.CYAN)
	var spawns := _grid(box)
	for kind: String in ENEMY_KINDS:
		if ResourceLoader.exists("res://enemies/%s/%s.tscn" % [kind, kind]):
			_btn(spawns, "SPAWN " + kind.to_upper(), func() -> void: _spawn_enemy(kind))
	_btn(spawns, "SPAWN CUMULUS (BOSS)", _spawn_boss, BroadcastUI.ACID)
	BroadcastUI.lbl(box, "CONTROL", 20, BroadcastUI.CYAN)
	var ctrl := _grid(box)
	_toggle(ctrl, "FREEZE ENEMY AI", func() -> bool: return ai_frozen, _set_ai_frozen)
	_toggle(ctrl, "PAUSE AUTO-SPAWNER", func() -> bool: return spawner_paused, _set_spawner_paused)
	_btn(ctrl, "KILL ALL ENEMIES", func() -> void: _hurt_all(INF), BroadcastUI.PINK)
	_btn(ctrl, "DAMAGE ALL (-50)", func() -> void: _hurt_all(50.0))
	_btn(ctrl, "REVEAL ALL (5s)", _reveal_all)


func _build_weather(box: VBoxContainer) -> void:
	BroadcastUI.lbl(box, "PHASE", 20, BroadcastUI.CYAN)
	var phases := BroadcastUI.hbox(box, 6)
	var p_names: PackedStringArray = ["CALM", "DRIZZLE", "DOWNPOUR", "CLEARING"]
	var p_vals: PackedInt32Array = [WeatherManager.Phase.CALM, WeatherManager.Phase.DRIZZLE, WeatherManager.Phase.DOWNPOUR, WeatherManager.Phase.CLEARING]
	for i: int in 4:
		_btn(phases, p_names[i], func() -> void: _set_phase(p_vals[i], WeatherManager.wave))
	_btn(phases, "NEXT", _next_phase, BroadcastUI.CYAN)
	BroadcastUI.lbl(box, "WAVE", 20, BroadcastUI.CYAN)
	var waves := BroadcastUI.hbox(box, 6)
	for w: int in range(1, WeatherManager.FINAL_WAVE + 2):
		_btn(waves, "W%d" % w if w <= WeatherManager.FINAL_WAVE else "W%d ENDLESS" % w, func() -> void: _jump_to_wave(w))
	BroadcastUI.lbl(box, "STORM", 20, BroadcastUI.CYAN)
	var storm := _grid(box)
	_toggle(storm, "HOLD WEATHER TIMER", func() -> bool: return hold_weather, func(on: bool) -> void:
		hold_weather = on
		if not on:
			WeatherManager.hold = not get_tree().get_nodes_in_group("boss").is_empty() or GameManager.is_voting())
	_btn(storm, "LIGHTNING AT CROSSHAIR", _lightning_at_crosshair, BroadcastUI.AMBER)
	var locks := BroadcastUI.hbox(box, 6)
	for i: int in INTENSITY_VALS.size():
		var v := INTENSITY_VALS[i]
		_choice(locks, INTENSITY_LBLS[i], func() -> bool: return is_equal_approx(intensity_lock, v), func() -> void: _lock_intensity(v))
	BroadcastUI.lbl(box, "MUTATIONS", 20, BroadcastUI.CYAN)
	var muts := _grid(box)
	_btn(muts, "TRIGGER MUTATION DRAFT", _mutation_draft, BroadcastUI.ACID)
	_btn(muts, "GRANT PLAYER MUTATION", _grant_mutation, BroadcastUI.ACID)
	for id: String in _enemy_mutation_ids():
		_btn(muts, "FORCE " + id.replace("_", " ").to_upper(), func() -> void: _force_mutation(id))


func _build_world(box: VBoxContainer) -> void:
	BroadcastUI.lbl(box, "QUICK MAP LAUNCHER (SOLO)", 20, BroadcastUI.CYAN)
	var maps := _grid(box)
	var sb_ok := ResourceLoader.exists(SANDBOX_SCENE) and Maps.is_available(SANDBOX_ID)
	_btn(maps, "TEST RANGE (CHECKERBOARD)" if sb_ok else "TEST RANGE (NOT INSTALLED)", func() -> void: _launch_map(SANDBOX_ID), BroadcastUI.ACID).disabled = not sb_ok
	for i: int in Maps.ENTRIES.size():
		var entry: Variant = Maps.ENTRIES[i]
		var id := str(entry["id"])
		if id != SANDBOX_ID:
			var acc: Color = entry["accent"] if entry.has("accent") else Color()
			_btn(maps, str(entry["name"]), func() -> void: _launch_map(id), acc).disabled = not Maps.is_available(id)
	BroadcastUI.lbl(box, "TELEPORT TO LANDMARK", 20, BroadcastUI.CYAN)
	_landmarks = _grid(box)
	BroadcastUI.lbl(box, "WORLD OVERLAYS", 20, BroadcastUI.CYAN)
	var ov := _grid(box)
	_toggle(ov, "3D MARKER OVERLAY", func() -> bool: return marker_overlay, func(on: bool) -> void:
		marker_overlay = on
		if is_instance_valid(_overlay_layer):
			_overlay_layer.visible = on)
	_toggle(ov, "DEBUG HUD (F9)", func() -> bool:
		var h := _scene_node("DebugHUD") as CanvasLayer
		return h != null and h.visible, func(on: bool) -> void:
		var h := _scene_node("DebugHUD") as CanvasLayer
		if h: h.visible = on)
	_toggle(ov, "RETRO SHADER (F8)", func() -> bool:
		var r := _scene_node("RetroScreen")
		return r != null and bool(r.enabled), func(on: bool) -> void:
		var r := _scene_node("RetroScreen")
		if r:
			r.enabled = on
			r._apply_enabled())
	var draw_btn := _btn(ov, "", _cycle_draw_mode)
	_toggles.append(_ToggleRow.new(draw_btn, "", func() -> bool: return draw_mode != 0, func() -> String: return "VIEW: " + DRAW_NAMES[draw_mode]))


func _rebuild_landmarks() -> void:
	if _landmarks == null:
		return
	for c: Node in _landmarks.get_children():
		c.queue_free()
	var count := 0
	for i: int in LANDMARK_GROUPS.size():
		for node: Node in get_tree().get_nodes_in_group(LANDMARK_GROUPS[i]):
			if node is Node3D:
				var t := node as Node3D
				_btn(_landmarks, "%s  %s" % [LANDMARK_NAMES[i], str(t.name).to_upper()], func() -> void: _teleport_to_landmark(t))
				count += 1
	if count == 0:
		BroadcastUI.lbl(_landmarks, "NO LANDMARKS IN THIS LEVEL", BroadcastUI.T_META, BroadcastUI.MUTED)


func _grid(parent: Control) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	parent.add_child(g)
	return g


func _btn(parent: Control, txt: String, action: Callable, accent := Color()) -> Button:
	var b := Button.new()
	b.text = txt
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if accent.a > 0.0:
		BroadcastUI.button_accent(b, accent, true)
	else:
		BroadcastUI.button_role(b, false, true)
	BroadcastUI.animate_button(b)
	b.pressed.connect(func() -> void:
		action.call()
		_refresh())
	parent.add_child(b)
	return b


func _toggle(parent: Control, label: String, getter: Callable, setter: Callable) -> void:
	var b := _btn(parent, label, func() -> void: setter.call(not bool(getter.call())))
	_toggles.append(_ToggleRow.new(b, label, getter))


func _choice(parent: Control, label: String, selected: Callable, action: Callable, accent := Color()) -> void:
	_choices.append(_ChoiceRow.new(_btn(parent, label, action), selected, accent if accent.a > 0.0 else BroadcastUI.ACID))


func _refresh() -> void:
	for r: _ToggleRow in _toggles:
		var on := bool(r.getter.call())
		r.btn.text = str(r.text_fn.call()) if r.text_fn.is_valid() else "%s: %s" % [r.label, "ON" if on else "OFF"]
		_set_lit(r.btn, on, BroadcastUI.ACID)
	for r: _ChoiceRow in _choices:
		_set_lit(r.btn, bool(r.selected.call()), r.accent)
	for i: int in _tab_buttons.size():
		_tab_buttons[i].set_pressed_no_signal(i == _tab)
		_set_lit(_tab_buttons[i], i == _tab, BroadcastUI.CYAN, false)
	var tags := PackedStringArray()
	for flag: String in active_flags():
		tags.append("[%s]" % flag)
	_flags_label.text = "  ".join(tags) if not tags.is_empty() else "[NO DEV FLAGS]"
	_host_label.text = ("SOLO HOST" if not Net.is_online() else "DEBUG HOST") if Net.is_host() else "CLIENT: HOST TOOLS DISABLED"


func _set_lit(b: Button, lit: bool, accent: Color, quiet := true) -> void:
	var key := "%s:%s" % [lit, accent.to_html()]
	if _lit_keys.has(b) and _lit_keys[b] == key:
		return
	_lit_keys[b] = key
	if lit:
		BroadcastUI.button_accent(b, accent, quiet)
	else:
		BroadcastUI.button_role(b, false, quiet)


func _show_tab(index: int) -> void:
	_tab = index
	for i: int in _pages.size():
		_pages[i].visible = i == index
	if index == 4:
		_rebuild_landmarks()
	_refresh()


func _say(txt: String) -> void:
	_message_label.text = "> " + txt
	_message_left = 4.0


func active_flags() -> PackedStringArray:
	var flags := PackedStringArray()
	var conds: Array[bool] = [god_mode, infinite_ammo, super_speed, high_jump, ai_frozen, spawner_paused, hold_weather, marker_overlay]
	var labels: PackedStringArray = ["GOD", "INF AMMO", "SPEED 2x", "HIGH JUMP", "AI FROZEN", "SPAWNER PAUSED", "WEATHER HELD", "MARKERS"]
	for i: int in conds.size():
		if conds[i]:
			flags.append(labels[i])
	if intensity_lock >= 0.0:
		flags.append("STORM %.1f" % intensity_lock)
	if not is_equal_approx(Engine.time_scale, 1.0):
		flags.append("TIME %sx" % _scale_text(Engine.time_scale))
	if draw_mode != 0:
		flags.append(DRAW_NAMES[draw_mode])
	return flags


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()
	elif event is InputEventKey and event.is_pressed() and not event.is_echo() and (event as InputEventKey).keycode == KEY_F10:
		get_viewport().set_input_as_handled()
		if visible:
			_close()
		else:
			_refresh()
			if _tab == 4:
				_rebuild_landmarks()
			MenuState.open(self)


func _close() -> void:
	MenuState.close(self)


func focus_default() -> void:
	_tab_buttons[_tab].grab_focus()


func _process(delta: float) -> void:
	if _message_left > 0.0:
		_message_left -= delta
		if _message_left <= 0.0:
			_message_label.text = ""
	if Net.is_host():
		_tick_host_cheats()
	if super_speed or high_jump:
		_apply_movement()
	if ai_frozen:
		_freeze_scan -= delta
		if _freeze_scan <= 0.0:
			_freeze_scan = 0.2
			for e: Node in _ai_nodes():
				_freeze(e)
	if marker_overlay and is_instance_valid(_overlay):
		_overlay.queue_redraw()


func _tick_host_cheats() -> void:
	var p := _player()
	if p and god_mode:
		if p.state != "ok":
			_revive(p)
		p.health = p.max_health
		p.suit_integrity = 100.0
		p._grace_left = maxf(p._grace_left, 0.25)
	if p and infinite_ammo:
		_apply_infinite_ammo(p)
	if hold_weather:
		WeatherManager.hold = true
	if intensity_lock >= 0.0 and not is_equal_approx(WeatherManager.intensity_override, intensity_lock):
		WeatherManager.set_intensity_override(intensity_lock)


func _apply_infinite_ammo(p: Player) -> void:
	var h := RunLoot.holder(p)
	if h == null:
		return
	var changed := false
	for item: ItemInstance in h.slots:
		var d: ItemDefinition = ItemCatalog.definition(item.id) if item else null
		if d == null:
			continue
		if d.kind == ItemDefinition.Kind.GUN:
			var mag := ItemCatalog.effective_mag_for_weapon(d.weapon, item.tier)
			if item.count < mag:
				item.count = mag
				changed = true
			if not d.ammo_type.is_empty():
				var cap := int(ItemCatalog.CAPS[d.ammo_type]) if ItemCatalog.CAPS.has(d.ammo_type) else 0
				if (int(h.reserves[d.ammo_type]) if h.reserves.has(d.ammo_type) else 0) < cap:
					h.reserves[d.ammo_type] = cap
					changed = true
		elif item.count < d.stack_cap:
			item.count = d.stack_cap
			changed = true
	if changed:
		h.send_state(false)


func _apply_movement() -> void:
	var p := _player()
	if p == null:
		return
	if not super_speed and not high_jump:
		if _base_move.has(p):
			var b := _base_move[p]
			p.walk_speed = b[0]
			p.sprint_speed = b[1]
			p.crouch_speed = b[2]
			p.jump_velocity = b[3]
			_base_move.erase(p)
		return
	if not _base_move.has(p):
		_base_move[p] = PackedFloat32Array([p.walk_speed, p.sprint_speed, p.crouch_speed, p.jump_velocity])
	var s := 2.0 if super_speed else 1.0
	var b := _base_move[p]
	p.walk_speed = b[0] * s
	p.sprint_speed = b[1] * s
	p.crouch_speed = b[2] * s
	p.jump_velocity = b[3] * (2.2 if high_jump else 1.0)


func _player() -> Player:
	return get_tree().get_first_node_in_group("local_player") as Player


func _host_only() -> bool:
	if Net.is_host():
		return true
	_say("HOST ONLY")
	return false


func _revive(p: Player) -> void:
	if not Net.is_host() or p.state == "ok":
		return
	if p.state == "downed":
		var r := p.self_revives
		p.revive(p)
		p.self_revives = r
	else:
		p.health = p.max_health
		p.suit_integrity = 100.0
		p._set_state("ok")


func _instant_revive() -> void:
	var p := _player()
	if _host_only() and p:
		_revive(p)
		_say("REVIVED")


func _heal() -> void:
	var p := _player()
	if _host_only() and p:
		_revive(p)
		p.health = p.max_health
		p.suit_integrity = 100.0
		_say("HEALED + SUIT 100%")


func _refill_ammo() -> void:
	var p := _player()
	if not _host_only() or p == null:
		return
	var h := RunLoot.holder(p)
	for item: ItemInstance in h.slots:
		var d: ItemDefinition = ItemCatalog.definition(item.id) if item else null
		if d and d.kind == ItemDefinition.Kind.GUN:
			item.count = ItemCatalog.effective_mag_for_weapon(d.weapon, item.tier)
		if d and not d.ammo_type.is_empty():
			h.reserves[d.ammo_type] = int(ItemCatalog.CAPS[d.ammo_type]) if ItemCatalog.CAPS.has(d.ammo_type) else 0
	h.send_state(false)
	_say("AMMO REFILLED")


func _fill_grenades() -> void:
	var p := _player()
	if not _host_only() or p == null:
		return
	var h := RunLoot.holder(p)
	for id: String in ["frag", "shield_dome"]:
		h.add_pouch(id, int(ItemCatalog.STACKS[id][2]))
	h.send_state()
	_say("GRENADES + DOMES FILLED")


func _add_scrap(amount: int) -> void:
	var p := _player()
	if _host_only() and p:
		RunLoot.holder(p).earn_scrap(amount)
		_say("+%d SCRAP" % amount)


func _reset_inventory() -> void:
	var p := _player()
	var h := RunLoot.holder(p) if p else null
	if not _host_only() or h == null or h.loot == null:
		return
	h._cancel_actions()
	for i: int in h.slots.size():
		h.slots[i] = null
	h.slots[0] = h.loot.make_item("service_revolver")
	h.reserves = {"revolver": 24}
	h._seeded_ammo = {"revolver": true}
	h.current = 0
	h.grenades = 0
	h.domes = 0
	h.send_state()
	_say("INVENTORY RESET")


func _teleport_to_crosshair() -> void:
	var p := _player()
	var hit := _crosshair_hit(Player.WORLD_LAYER)
	if p == null or hit.is_empty():
		_say("NOTHING UNDER CROSSHAIR")
		return
	var at: Vector3 = hit["position"]
	var n: Vector3 = hit["normal"]
	at += Vector3.UP * 0.1 if n.y > 0.55 else n * 0.6
	p.teleport(Transform3D(p.global_basis, at))
	_say("TELEPORTED (%.1f, %.1f, %.1f)" % [at.x, at.y, at.z])


func _teleport_to_landmark(target: Node3D) -> void:
	var p := _player()
	if not is_instance_valid(target) or p == null:
		_rebuild_landmarks()
		return
	var focus := target.global_position
	var at := focus - target.global_basis.z * 2.2
	at.y = focus.y
	var probe := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.5, at - Vector3.UP * 6.0, Player.WORLD_LAYER)
	probe.exclude = [p.get_rid()]
	var fh := p.get_world_3d().direct_space_state.intersect_ray(probe)
	at.y = (fh["position"] as Vector3).y + 0.1 if not fh.is_empty() else focus.y + 0.2
	var look := Vector3(focus.x - at.x, 0.0, focus.z - at.z)
	p.teleport(Transform3D(Basis.looking_at(look.normalized(), Vector3.UP) if look.length_squared() > 0.01 else p.global_basis, at))
	p._pitch = 0.0
	p.head.rotation.x = 0.0
	_close()
	_say("AT " + str(target.name).to_upper())


func _give_item(id: String) -> void:
	var p := _player()
	var loot := RunLoot.find(get_tree())
	if not _host_only() or p == null or loot == null:
		return
	var item := loot.make_item(id, selected_tier)
	if item == null:
		return
	var d := ItemCatalog.definition(id)
	if d.kind != ItemDefinition.Kind.GUN:
		item.count = d.stack_cap
	var label := "%s %s" % [ItemCatalog.tier_name(id, item.tier), _item_name(id)]
	if equip_direct:
		var h := RunLoot.holder(p)
		var disp := h.accept_pickup(item)
		if disp != null and disp != item:
			loot.spawn_pickup(disp, _front_of(p, loot))
		var slot := h.slots.find(item)
		if slot >= 0 and slot != h.current:
			h._cancel_actions()
			h.current = slot
		h.send_state()
		_say("EQUIPPED " + label)
	else:
		loot.spawn_pickup(item, _front_of(p, loot))
		_say("DROPPED " + label)


func _front_of(p: Player, loot: RunLoot) -> Vector3:
	var fwd := -p.global_basis.z * 2.0
	var at := loot.ground_at(p, fwd)
	if at == Vector3.INF:
		at = loot.ground_at(p, Vector3.ZERO)
	return at if at != Vector3.INF else p.global_position + fwd


func _airdrop_at_crosshair() -> void:
	if not _host_only():
		return
	var hit := _crosshair_hit(Player.WORLD_LAYER)
	var p := _player()
	if hit.is_empty() and p == null:
		_say("NO DROP POINT")
		return
	var at: Vector3 = hit["position"] if not hit.is_empty() else _front_of(p, RunLoot.find(get_tree()))
	var crates: Node = GameManager.crates
	crates._make_airdrop(at, SupplyStation.DESCENT)
	crates.last_drop_position = at
	if Net.is_online():
		Net.rpc_to_run(Callable(crates, "_airdrop_spawn"), [crates._run, at, SupplyStation.DESCENT])
	_say("AIRDROP (%.1f, %.1f, %.1f)" % [at.x, at.y, at.z])


func _restock_vending() -> void:
	if not _host_only():
		return
	var crates: Node = GameManager.crates
	for st: Variant in crates.stations.values():
		if is_instance_valid(st):
			crates._restock(st)
	_say("VENDING RESTOCKED")


func _clear_pickups() -> void:
	var loot := RunLoot.find(get_tree())
	if not _host_only() or loot == null:
		return
	var ids: Array[int] = []
	for k: int in loot.pickups.keys():
		ids.append(k)
	for id: int in ids:
		loot.remove_pickup(id)
	_say("CLEARED %d PICKUPS" % ids.size())


func _spawn_enemy(kind: String) -> void:
	if not _host_only():
		return
	var sp := _scene_node("Enemies")
	var sc := load("res://enemies/%s/%s.tscn" % [kind, kind]) as PackedScene
	if sp == null or sc == null:
		_say("NO SPAWNER")
		return
	var hit := _crosshair_hit(Player.WORLD_LAYER) if spawn_at_crosshair else {}
	var spawned := 0
	for _i: int in spawn_count:
		var e: Node = sp._spawn_near(sc, hit["position"] as Vector3, 0.0 if spawn_count == 1 else 2.5) if not hit.is_empty() else sp.spawn(sc)
		if e:
			spawned += 1
			if ai_frozen: _freeze(e)
	_say("SPAWNED %dx %s%s" % [spawned, kind.to_upper(), " AT CROSSHAIR" if not hit.is_empty() else ""])


func _spawn_boss() -> void:
	if _host_only():
		GameManager.spawn_boss()
		_say("CUMULUS REQUESTED" if get_tree().get_nodes_in_group("boss").is_empty() else "CUMULUS IS UP")


func _ai_nodes() -> Array[Node]:
	var out: Array[Node] = []
	for g: String in ["enemies", "boss"]:
		for n: Node in get_tree().get_nodes_in_group(g):
			if not out.has(n):
				out.append(n)
	return out


func _set_ai_frozen(on: bool) -> void:
	ai_frozen = on
	for e: Node in _ai_nodes():
		if on: _freeze(e)
		elif _frozen_state.has(e):
			var w := _frozen_state[e]
			_frozen_state.erase(e)
			e.set_physics_process(w.x != 0)
			e.set_process(w.y != 0)
	_say("ENEMY AI FROZEN" if on else "ENEMY AI RESUMED")


func _freeze(e: Node) -> void:
	if _frozen_state.has(e) or e.is_queued_for_deletion():
		return
	_frozen_state[e] = Vector2i(int(e.is_physics_processing()), int(e.is_processing()))
	e.set_physics_process(false)
	e.set_process(false)


func _set_spawner_paused(on: bool) -> void:
	spawner_paused = on
	var sp := _scene_node("Enemies")
	if sp:
		sp.set_physics_process(not on)
	_say("AUTO-SPAWNER PAUSED" if on else "AUTO-SPAWNER RESUMED")


func _hurt_all(amount: float) -> void:
	if not _host_only():
		return
	var count := 0
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var e := node as EnemyBase
		if e and e.health > 0.0:
			e.take_damage(e.health + 1.0 if amount == INF else amount)
			count += 1
	_say(("KILLED %d" if amount == INF else "DAMAGED %d") % count)


func _reveal_all() -> void:
	var count := 0
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var e := node as EnemyBase
		if e:
			e.reveal(5.0)
			count += 1
	_say("REVEALED %d" % count)


func _set_phase(phase: int, wave: int) -> void:
	if _host_only():
		WeatherManager.set_phase(phase as WeatherManager.Phase, wave)
		_say("PHASE %s  WAVE %d" % [WeatherManager.phase_name().to_upper(), wave])


func _next_phase() -> void:
	if _host_only():
		WeatherManager.next_phase()
		_say("PHASE %s  WAVE %d" % [WeatherManager.phase_name().to_upper(), WeatherManager.wave])


func _jump_to_wave(wave: int) -> void:
	if not _host_only():
		return
	var endless := wave > WeatherManager.FINAL_WAVE
	if GameManager.endless != endless:
		GameManager._set_tape_state(false, endless, false)
	if endless:
		WeatherManager.hold = hold_weather
		if intensity_lock < 0.0:
			WeatherManager.set_intensity_override(-1.0)
	WeatherManager.set_phase(WeatherManager.Phase.CALM, wave)
	_say("WAVE %d%s" % [wave, " (ENDLESS)" if endless else ""])


func _lock_intensity(v: float) -> void:
	if _host_only():
		intensity_lock = v
		WeatherManager.set_intensity_override(v)
		_say("STORM AUTO" if v < 0.0 else "STORM LOCKED %.1f" % v)


func _lightning_at_crosshair() -> void:
	if not _host_only():
		return
	var hit := _crosshair_hit(Player.WORLD_LAYER)
	if hit.is_empty():
		WeatherManager.strike_lightning()
		_say("LIGHTNING (RANDOM)")
		return
	var at: Vector3 = hit["position"]
	WeatherManager.strike_at(at)
	_say("LIGHTNING (%.1f, %.1f, %.1f)" % [at.x, at.y, at.z])


func _mutation_draft() -> void:
	if not _host_only():
		return
	_set_phase(WeatherManager.Phase.MUTATION_ROLL, WeatherManager.wave)
	if GameManager.mutations.stage == "":
		GameManager._drafted_wave = maxi(GameManager._drafted_wave, WeatherManager.wave)
		GameManager.mutations.begin()


func _grant_mutation() -> void:
	if _host_only():
		var g: String = GameManager.mutations.grant_random_player_mutation()
		_say("GRANTED " + g.to_upper() if not g.is_empty() else "NO PLAYER MUTATIONS LEFT")


func _force_mutation(id: String) -> void:
	if _host_only():
		GameManager.mutations.force_enemy_mutation(id)
		_say("FORCED " + id.to_upper())


func _enemy_mutation_ids() -> PackedStringArray:
	var out := PackedStringArray()
	if GameManager.mutations and GameManager.mutations.table:
		for e: MutationData in GameManager.mutations.table.entries:
			if e:
				out.append(e.id)
	return out if not out.is_empty() else ENEMY_MUTATIONS


func _launch_map(id: String) -> void:
	if Net.is_online() or not Maps.is_available(id):
		_say("MAP LAUNCHER IS SOLO ONLY" if Net.is_online() else "MAP %s NOT AVAILABLE" % id.to_upper())
		return
	Engine.time_scale = 1.0
	_close()
	GameManager.request_pause(false)
	MenuState.reset()
	GameManager.run_active = false
	GameManager.mutations.clear()
	WeatherManager.stop()
	Settings.solo_map_id = id
	SceneLoader.goto(Maps.RUN_SCENE, id)


func _cycle_draw_mode() -> void:
	draw_mode = (draw_mode + 1) % DRAW_MODES.size()
	if DRAW_MODES[draw_mode] == Viewport.DEBUG_DRAW_WIREFRAME:
		RenderingServer.set_debug_generate_wireframes(true)
	get_viewport().debug_draw = DRAW_MODES[draw_mode] as Viewport.DebugDraw
	_say("VIEW " + DRAW_NAMES[draw_mode])


func _draw_overlay() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	var view := _overlay.get_viewport_rect().size
	for i: int in OVERLAY_GROUPS.size():
		for node: Node in get_tree().get_nodes_in_group(OVERLAY_GROUPS[i]):
			if not (node is Node3D):
				continue
			var at := (node as Node3D).global_position
			var dist := eye.distance_to(at)
			if dist > OVERLAY_RANGE or cam.is_position_behind(at):
				continue
			var sc := cam.unproject_position(at)
			if sc.x < -40.0 or sc.y < -40.0 or sc.x > view.x + 40.0 or sc.y > view.y + 40.0:
				continue
			var fade := clampf(1.25 - dist / OVERLAY_RANGE, 0.35, 1.0)
			var tint := Color(OVERLAY_COLORS[i], fade)
			_overlay.draw_rect(Rect2(sc - Vector2(4, 4), Vector2(8, 8)), tint)
			var txt := "%s %s  %dm" % [OVERLAY_NAMES[i], str(node.name).to_upper(), roundi(dist)]
			_overlay.draw_string_outline(BroadcastUI.FONT, sc + Vector2(8, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color(0, 0, 0, fade))
			_overlay.draw_string(BroadcastUI.FONT, sc + Vector2(8, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, tint)


func _scene_node(path: String) -> Node:
	var sc := get_tree().current_scene
	return sc.get_node_or_null(path) if sc else null


func _crosshair_hit(mask: int) -> Dictionary:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return {}
	var c := get_viewport().get_visible_rect().size * 0.5
	var from := cam.project_ray_origin(c)
	var q := PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(c) * 250.0, mask)
	var p := _player()
	if p:
		q.exclude = [p.get_rid()]
	return cam.get_world_3d().direct_space_state.intersect_ray(q)


func _item_name(id: String) -> String:
	var d := ItemCatalog.definition(id)
	return (d.display_name if d and not d.display_name.is_empty() else id.replace("_", " ")).to_upper()


func _scale_text(v: float) -> String:
	return ("%.2f" % v).trim_suffix("0") if not is_equal_approx(v, roundf(v)) else "%.1f" % v
