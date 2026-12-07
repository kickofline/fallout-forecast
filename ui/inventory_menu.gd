class_name InventoryMenu
extends CanvasLayer
## Live helmet-visor Rig Manifest: operator scope, 5-slot drag-and-drop rack,
## segmented stat inspector, reserve ammo, and bio-assay log.

const SurvivorModel := preload("res://player/player_model.gd")
const CARD_SIZE := Vector2(868, 444)
const PREVIEW_SIZE := Vector2i(204, 170)
const SLOT_SIZE := Vector2(60, 76)
const AMMO_NAMES: Dictionary[String, String] = {
	"shell": "SHELLS", "rifle": "RIFLE", "nail": "NAILS", "water": "WATER",
	"cell": "CELLS", "shaft": "SHAFTS", "fuel": "FUEL", "radio": "RADIO",
	"rocket": "ROCKETS", "revolver": ".38",
}

static var _instance: InventoryMenu
static var _closed_frame := -1

var starter_picker: Control

var _console: _GlassFrame
var _operator: Control
var _reserves: Control
var _portrait: Control
var _cards: Array[_SlotCard] = []
var _inspect := -1
var _swap_from := -1
var _swap_serial := -1
var _signature := ""
var _model: SurvivorModel
var _pivot: Node3D
var _viewport: SubViewport
var _preview_2d: SuitPicker._SuitPreview2D
var _spin_hold := 0.0
var _look_key := ""

var _callsign: Label
var _suit_name: Label
var _hp_bar: RunTheme.SegmentedBar
var _hp_value: Label
var _suit_bar: RunTheme.SegmentedBar
var _suit_value: Label
var _scrap_value: Label
var _frag_value: Label
var _dome_value: Label
var _frag_key: _KeyBadge
var _dome_key: _KeyBadge
var _insp_card: ItemStatCard
var _equip_button: Button
var _drop_button: Button
var _ammo_flow: HFlowContainer
var _enemy_mutations: VBoxContainer
var _squad_mutations: VBoxContainer
var _glyph_bar: RunTheme.KeyGlyphBar
var _touch_close: Button


static func is_open() -> bool:
	return is_instance_valid(_instance) and _instance.visible


static func blocks_gameplay_actions() -> bool:
	return is_open() or _closed_frame == Engine.get_process_frames()


static func can_open() -> bool:
	return is_instance_valid(_instance) and not _instance.visible and not _instance._should_close() \
		and not (is_instance_valid(_instance.starter_picker) and _instance.starter_picker.is_visible_in_tree())


static func open_from_gamepad() -> void:
	if can_open():
		Settings.using_gamepad = true
		_instance.open()


func _ready() -> void:
	_instance = self
	layer = 18
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("inventory_menu")
	if RunTheme.is_server_only():
		visible = false
		set_process(false)
		set_process_input(false)
		return
	_build()
	TouchInput.layout_changed.connect(_layout_touch_buttons)
	_layout_touch_buttons()
	visible = false
	_set_preview_active(false)
	if GameManager.mutations:
		GameManager.mutations.mutations_changed.connect(_on_mutations_changed)
		GameManager.mutations.player_mutations_changed.connect(_on_mutations_changed)
	GameManager.run_finished.connect(func(_won: bool, _results: Dictionary) -> void: close())


func _exit_tree() -> void:
	if _instance == self:
		_instance = null


func _input(event: InputEvent) -> void:
	if RunTheme.is_server_only():
		return
	if not visible:
		if event.is_action_pressed("inventory") and not event.is_echo() and can_open():
			get_viewport().set_input_as_handled()
			Settings.using_gamepad = false
			open()
	elif event.is_action_pressed("inventory") or event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if not event.is_echo():
			_on_close_input(event)
	elif event is InputEventJoypadButton and event.is_pressed():
		_on_pad_button(event)


func _on_close_input(event: InputEvent) -> void:
	Settings.using_gamepad = event is InputEventJoypadButton
	if _swap_from >= 0 and event is InputEventJoypadButton and event.is_action_pressed("ui_cancel"):
		_clear_swap()
		_focus_slot()
	else:
		close()


func _on_pad_button(event: InputEvent) -> void:
	Settings.using_gamepad = true
	if get_viewport().gui_get_focus_owner() == null:
		_focus_slot()
	if event.is_action_pressed("reload"):
		get_viewport().set_input_as_handled()
		_swap_with_gamepad()
	elif event.is_action_pressed("drop_item"):
		get_viewport().set_input_as_handled()
		if _swap_from < 0:
			request_drop(_inspect)


func _should_close() -> bool:
	if get_tree().paused or not MenuState.stack.is_empty() or GameManager.awaiting_tape_choice \
			or GameManager.is_voting() or not GameManager.run_active:
		return true
	var p := _player()
	return p == null or not (p.state in ["ok", "downed"]) or _holder() == null


func open() -> void:
	if visible or _console == null:
		return
	visible = true
	var vp_w := get_viewport().get_visible_rect().size.x if get_viewport() else 960.0
	_console.pivot_offset = _console.size * 0.5
	_console.scale = Vector2.ONE * RunTheme.card_scale_for(vp_w, 1.03)
	var h := _holder()
	_inspect = h.current if h else 0
	_signature = ""
	_refresh_look()
	_refresh_vitals()
	_refresh_mutations()
	_refresh_state()
	_refresh_input_hints()
	_set_preview_active(true)
	TouchInput.release_pointer()
	if Settings.using_gamepad:
		_focus_slot()
	BroadcastUI.reveal(_console)
	Sound.play("ui_click")


func close() -> void:
	if not visible:
		return
	if get_viewport() and get_viewport().gui_is_dragging():
		get_viewport().gui_cancel_drag()
	_clear_swap()
	visible = false
	_closed_frame = Engine.get_process_frames()
	_set_preview_active(false)
	Sound.play("ui_tick", -10.0)
	RunTheme.restore_pointer(get_tree())


func toggle() -> void:
	if visible:
		close()
	elif can_open():
		open()


func _process(delta: float) -> void:
	if not visible:
		return
	if _should_close():
		close()
		return
	_refresh_vitals()
	_refresh_state()
	_refresh_input_hints()
	if _pivot:
		_spin_hold = maxf(0.0, _spin_hold - delta)
		if _spin_hold <= 0.0 and not Settings.reduced_flash:
			_pivot.rotation.y += delta * 0.6


func _focus_slot() -> void:
	_cards[_inspect].grab_focus()


func _clear_swap() -> void:
	if _swap_from < 0:
		return
	_swap_from = -1
	_swap_serial = -1
	_refresh_cards()
	_refresh_inspector()


func _swap_with_gamepad() -> void:
	var h := _holder()
	if h == null or not h.can_act():
		return
	_focus_slot()
	if _swap_from >= 0:
		var src := _swap_from
		var item := h.slots[src]
		var serial := _swap_serial
		_clear_swap()
		if item and item.serial == serial and src != _inspect:
			request_swap(src, _inspect)
	elif h.slots[_inspect]:
		_swap_from = _inspect
		_swap_serial = h.slots[_inspect].serial
		_refresh_cards()
		_refresh_inspector()
		Sound.ui_focus()


func request_swap(from_slot: int, to_slot: int) -> void:
	var h := _holder()
	if h == null or from_slot == to_slot:
		return
	h.swap_slots(from_slot, to_slot)
	_inspect = to_slot
	_refresh_cards()
	_refresh_inspector()
	Sound.play("ui_tick", -6.0, 1.15)


func request_drop(slot: int) -> void:
	var h := _holder()
	if h == null or slot < 0 or slot >= WeaponHolder.SLOT_COUNT or h.slots[slot] == null:
		return
	_clear_swap()
	h.drop_slot(slot)
	_refresh_state()
	Sound.play("ui_tick", -6.0, 0.8)


func request_equip(slot: int) -> void:
	var h := _holder()
	if h == null or h.slots[slot] == null or _swap_from >= 0:
		return
	_inspect = slot
	if h.current != slot or not h.active_pouch.is_empty():
		h.select_slot(slot)
		Sound.play("ui_click")
	_refresh_cards()
	_refresh_inspector()


func inspect(slot: int) -> void:
	if _inspect == slot:
		return
	_inspect = slot
	Sound.ui_focus()
	_refresh_cards()
	_refresh_inspector()


func make_drag_preview(slot: int) -> Control:
	var h := _holder()
	var item: ItemInstance = h.slots[slot] if h else null
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if item == null:
		return root
	var d := ItemCatalog.definition(item.id)
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", BroadcastUI.box(RunTheme.GLASS_DEEP, ItemCatalog.tier_color(item.id, item.tier), 3, 8, 5, 1))
	var row := BroadcastUI.hbox(chip, 8)
	if d and d.icon:
		var ic := TextureRect.new()
		ic.texture = d.icon
		ic.custom_minimum_size = Vector2(32, 32)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(ic)
	BroadcastUI.lbl(row, (d.display_name if d else item.id).to_upper(), 20, RunTheme.PAPER)
	chip.modulate = Color(1, 1, 1, 0.92)
	chip.position = Vector2(-30, -20)
	root.add_child(chip)
	return root


func _player() -> Player:
	var p := get_tree().get_first_node_in_group("local_player") as Player
	return p if is_instance_valid(p) and p.is_inside_tree() else null


func _holder() -> WeaponHolder:
	var p := _player()
	return RunLoot.holder(p) if p else null


func _refresh_state() -> void:
	var h := _holder()
	if h == null:
		return
	var parts := PackedStringArray([str(h.current), h.active_pouch, str(h.scrap), str(h.grenades), str(h.domes), str(h.can_act())])
	for item: ItemInstance in h.slots:
		parts.append("%d:%s:%d:%d" % [item.serial, item.id, item.tier, item.count] if item else "-")
	var types: Array[String] = []
	for k: String in h.reserves.keys():
		types.append(k)
	types.sort()
	for t: String in types:
		parts.append("%s=%d" % [t, int(h.reserves[t])])
	var sig := "|".join(parts)
	if sig == _signature:
		return
	_signature = sig
	if _inspect < 0 or _inspect >= WeaponHolder.SLOT_COUNT:
		_inspect = h.current
	if _swap_from >= 0:
		var src := h.slots[_swap_from]
		if src == null or src.serial != _swap_serial or not h.can_act():
			_clear_swap()
	_refresh_cards()
	_refresh_inspector()
	_refresh_ammo()
	_refresh_belt()


func _refresh_cards() -> void:
	var h := _holder()
	if h == null:
		return
	for i: int in _cards.size():
		var card := _cards[i]
		var item := h.slots[i]
		card.item = item
		card.definition = ItemCatalog.definition(item.id) if item else null
		card.tooltip_text = card.definition.display_name if card.definition else "Empty rack slot"
		card.mouse_default_cursor_shape = Control.CURSOR_DRAG if item else Control.CURSOR_POINTING_HAND
		card.equipped = i == h.current and h.active_pouch.is_empty()
		card.inspected = i == _inspect
		card.swap_source = i == _swap_from
		card.queue_redraw()


func _refresh_inspector() -> void:
	var h := _holder()
	if h == null or _insp_card == null:
		return
	var idx := clampi(_inspect, 0, WeaponHolder.SLOT_COUNT - 1)
	var item := h.slots[idx]
	_refresh_actions(h, idx, item)
	var d := ItemCatalog.definition(item.id) if item else null
	if d == null:
		_insp_card.clear("EMPTY RACK SLOT")
		return
	var opts: Dictionary[String, Variant] = {"source": "inventory", "count": item.count}
	if not d.ammo_type.is_empty():
		opts["reserve"] = int(h.reserves[d.ammo_type]) if h.reserves.has(d.ammo_type) else 0
		opts["reserve_cap"] = int(ItemCatalog.CAPS[d.ammo_type]) if ItemCatalog.CAPS.has(d.ammo_type) else 0
	_insp_card.set_item(item.id, item.tier, opts)


func _refresh_actions(h: WeaponHolder, idx: int, item: ItemInstance) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	var in_hand := idx == h.current and h.active_pouch.is_empty()
	var can_chg := item != null and h.can_act() and _swap_from < 0
	_equip_button.disabled = not can_chg or in_hand
	_drop_button.disabled = not can_chg
	_equip_button.text = "IN HAND" if item and in_hand else "EQUIP"
	for card: _SlotCard in _cards:
		var target: Control = _equip_button if not _equip_button.disabled else (_drop_button if not _drop_button.disabled else card)
		card.focus_neighbor_bottom = card.get_path_to(target)
	for b: Button in [_equip_button, _drop_button]:
		b.focus_neighbor_top = b.get_path_to(_cards[idx])
		if focused == b and b.disabled:
			_focus_slot()


func _refresh_ammo() -> void:
	var h := _holder()
	if h == null:
		return
	for c: Node in _ammo_flow.get_children():
		_ammo_flow.remove_child(c)
		c.queue_free()
	var carried: Dictionary[String, int] = {}
	for item: ItemInstance in h.slots:
		var d: ItemDefinition = ItemCatalog.definition(item.id) if item else null
		if d and d.kind == ItemDefinition.Kind.GUN and not d.ammo_type.is_empty():
			carried[d.ammo_type] = maxi(carried.get(d.ammo_type, 0), ItemCatalog.effective_mag_for_weapon(d.weapon, item.tier))
	var types: Array[String] = []
	types.assign(carried.keys())
	for t: String in h.reserves:
		if h.reserves[t] > 0 and not types.has(t):
			types.append(t)
	types.sort()
	if types.is_empty():
		BroadcastUI.lbl(_ammo_flow, "—", 16, Color(RunTheme.MUTED, 0.55))
	for t: String in types:
		var amt: int = h.reserves.get(t, 0)
		var tint := Color(RunTheme.MUTED, 0.78) if not carried.has(t) else (RunTheme.DANGER if amt <= 0 else (RunTheme.AMBER if amt <= carried[t] else RunTheme.PAPER))
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", ItemStatCard.badge_style(tint))
		BroadcastUI.lbl(chip, "%s %d" % [AMMO_NAMES.get(t, t.to_upper()), amt], 16, tint)
		_ammo_flow.add_child(chip)


func _refresh_belt() -> void:
	var h := _holder()
	if h == null:
		return
	_scrap_value.text = "%02d" % h.scrap
	_frag_value.text = "%d/%d" % [h.grenades, ItemCatalog.pouch_cap("frag")]
	_dome_value.text = "%d/%d" % [h.domes, ItemCatalog.pouch_cap("shield_dome")]
	_frag_value.add_theme_color_override("font_color", RunTheme.PAPER if h.grenades > 0 else Color(RunTheme.MUTED, 0.5))
	_dome_value.add_theme_color_override("font_color", RunTheme.PAPER if h.domes > 0 else Color(RunTheme.MUTED, 0.5))


func _refresh_input_hints() -> void:
	var touch := FrontEndTheme.touch_glyphs()
	_glyph_bar.visible = not touch
	_frag_key.visible = not touch
	_dome_key.visible = not touch
	_glyph_bar.items = (
		[["X", "PLACE", RunTheme.AMBER], ["B", "CANCEL", RunTheme.DANGER]] if _swap_from >= 0 else
		[["D-PAD", "INSPECT", RunTheme.CYAN], ["A", "EQUIP", RunTheme.AMBER], ["X", "MOVE", RunTheme.CYAN], ["R3", "DROP", RunTheme.DANGER], ["B", "CLOSE", RunTheme.MUTED]]
	) if Settings.using_gamepad else [
		["DRAG", "SWAP / DROP", RunTheme.CYAN], ["RMB", "DROP", RunTheme.DANGER], [BroadcastUI.input_hint("cancel"), "CLOSE", RunTheme.AMBER],
	]
	_frag_key.glyph = BroadcastUI.input_hint("throw_grenade")
	_dome_key.glyph = BroadcastUI.input_hint("throw_dome")


func _layout_touch_buttons() -> void:
	var h := FrontEndTheme.touch_target()
	_touch_close.visible = TouchInput.enabled
	_touch_close.custom_minimum_size.y = h
	_equip_button.custom_minimum_size.y = h
	_drop_button.custom_minimum_size.y = h
	_operator.custom_minimum_size.x = 200.0 if TouchInput.enabled else 228.0
	_reserves.custom_minimum_size.x = 186.0 if TouchInput.enabled else 230.0
	_portrait.custom_minimum_size.x = 176.0 if TouchInput.enabled else PREVIEW_SIZE.x
	for card: _SlotCard in _cards:
		card.custom_minimum_size = Vector2(maxf(SLOT_SIZE.x, h), maxf(SLOT_SIZE.y, h))


func _refresh_vitals() -> void:
	var p := _player()
	if p == null:
		return
	_hp_bar.max_value = maxf(p.max_health, 1.0)
	_hp_bar.value = p.health
	_hp_value.text = "%d/%d" % [ceili(p.health), roundi(p.max_health)]
	_suit_bar.value = p.suit_integrity
	_suit_value.text = "%d%%" % ceili(p.suit_integrity)


func _refresh_look() -> void:
	var p := _player()
	if p == null:
		return
	var cs := str(p.display_name)
	if cs.is_empty() or cs == "You":
		cs = Settings.player_name if not Settings.player_name.is_empty() else "SURVIVOR"
	_callsign.text = cs.to_upper()
	_suit_name.text = "%s RIG" % Cosmetics.skin_name(p.skin)
	var key := "%s:%d" % [p.suit_color.to_html(), p.skin]
	if key == _look_key:
		return
	_look_key = key
	if _model:
		_model.set_look(p.suit_color, p.skin)
		SceneMeshKit.disable_shadows(_model)
	if _preview_2d:
		_preview_2d.set_look(p.suit_color, p.skin)


func _on_mutations_changed(_active: Array = []) -> void:
	_refresh_mutations()


func _refresh_mutations() -> void:
	for lst: VBoxContainer in [_enemy_mutations, _squad_mutations]:
		for c: Node in lst.get_children():
			lst.remove_child(c)
			c.queue_free()
	var roll := GameManager.mutations
	if roll:
		for id: String in roll.active:
			var e: MutationData = roll.table.get_entry(id)
			if e:
				var sum := MutationGlyphs.compact_summary(id, true)
				_add_mutation(_enemy_mutations, id, e.display_name, sum if not sum.is_empty() else e.description, e.color, e.description)
		for id: String in roll.player_mutations:
			if GameManager.PLAYER_MUTATIONS.has(id):
				var info: Dictionary = GameManager.PLAYER_MUTATIONS[id]
				var sum := MutationGlyphs.compact_summary(id, false)
				_add_mutation(_squad_mutations, id, str(info["name"]), sum if not sum.is_empty() else str(info["desc"]), info["color"] as Color, str(info["desc"]))
	for lst: VBoxContainer in [_enemy_mutations, _squad_mutations]:
		if lst.get_child_count() == 0:
			BroadcastUI.lbl(lst, "—", 16, Color(RunTheme.MUTED, 0.55))


func _add_mutation(parent: Control, id: String, title: String, line: String, tint: Color, full_desc: String) -> void:
	var row := BroadcastUI.hbox(parent, 8)
	row.tooltip_text = full_desc
	var g := GameIcon.new()
	g.kind = id
	g.color = tint
	g.custom_minimum_size = Vector2(22, 22)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(g)
	var copy := BroadcastUI.vbox(row, -2)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	BroadcastUI.lbl(copy, title.to_upper(), 18, tint, 0, HORIZONTAL_ALIGNMENT_LEFT, true)
	BroadcastUI.lbl(copy, line, 15, RunTheme.MUTED).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _build() -> void:
	var root := BroadcastUI.full_rect(Control.new())
	root.theme = BroadcastUI.theme()
	add_child(root)
	var scrim := RunTheme.VisorBackdrop.new(RunTheme.AMBER, 28.0, 20.0)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(scrim)
	var center := BroadcastUI.full_rect(CenterContainer.new(), root)
	_console = _GlassFrame.new(RunTheme.AMBER, true, Color(0.020, 0.032, 0.044, 0.86), 16.0, Vector4(18, 18, 14, 12), true)
	_console.custom_minimum_size = CARD_SIZE
	center.add_child(_console)
	var stack := BroadcastUI.vbox(_console, 10)
	var head := BroadcastUI.hbox(stack, 10)
	BroadcastUI.lbl(head, "RIG MANIFEST", 28, RunTheme.AMBER)
	BroadcastUI.lbl(head, "//  FIELD LOADOUT", 17, RunTheme.CYAN).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_touch_close = _small_button(head, "CLOSE", RunTheme.AMBER, close)
	_touch_close.custom_minimum_size.x = 120
	_touch_close.focus_mode = Control.FOCUS_NONE
	var body := BroadcastUI.hbox(stack, 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_operator = _left_column(body)
	_center_column(body)
	_reserves = _right_column(body)
	_glyph_bar = RunTheme.KeyGlyphBar.new()
	_glyph_bar.font_size = 15
	_glyph_bar.custom_minimum_size = Vector2(0, 24)
	stack.add_child(_glyph_bar)


func _column(parent: Control, width: float, accent: Color) -> VBoxContainer:
	var bay := _GlassFrame.new(Color(accent, 0.65), false, Color(0.015, 0.025, 0.035, 0.72), 8.0, Vector4(10, 10, 9, 9))
	bay.custom_minimum_size.x = width
	parent.add_child(bay)
	return BroadcastUI.vbox(bay, 6)


func _left_column(parent: Control) -> Control:
	var box := _column(parent, 228, RunTheme.CYAN)
	var frame := _GlassFrame.new(RunTheme.CYAN, false, Color(0.014, 0.024, 0.034, 0.92), 10.0, Vector4(3, 3, 3, 3), false, true)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(frame)
	if OS.has_feature("web") or SuitPicker.force_2d_preview:
		_preview_2d = SuitPicker._SuitPreview2D.new()
		_preview_2d.custom_minimum_size = PREVIEW_SIZE
		_portrait = _preview_2d
		frame.add_child(_preview_2d)
	else:
		var rig := SuitPicker.make_preview_3d(frame, PREVIEW_SIZE, Vector3(0, 1.05, -4.4), Vector3(0, 0.98, 0), 0, 0)
		_portrait = rig.container
		_viewport = rig.viewport
		_pivot = rig.pivot
		_model = rig.model
		rig.container.mouse_filter = Control.MOUSE_FILTER_STOP
		rig.container.mouse_default_cursor_shape = Control.CURSOR_DRAG
		rig.container.tooltip_text = "Drag to rotate survivor"
		rig.container.gui_input.connect(_on_preview_input)
	var id_row := BroadcastUI.hbox(box, 6)
	_callsign = BroadcastUI.lbl(id_row, "", 24, RunTheme.PAPER, 0, HORIZONTAL_ALIGNMENT_LEFT, true)
	_callsign.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_suit_name = BroadcastUI.lbl(id_row, "", 15, RunTheme.CYAN)
	_hp_bar = _vital(box, "health", RunTheme.DANGER, true)
	_suit_bar = _vital(box, "suit", RunTheme.CYAN, false)
	_suit_bar.max_value = 100.0
	box.add_child(FrontEndTheme.hairline(Color(RunTheme.AMBER, 0.25), 1.0))
	var scrap := BroadcastUI.hbox(box, 8)
	var gear := GameIcon.new()
	gear.kind = "scrap"
	gear.color = RunTheme.AMBER
	gear.custom_minimum_size = Vector2(20, 20)
	gear.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scrap.add_child(gear)
	BroadcastUI.lbl(scrap, "SCRAP", 16, RunTheme.MUTED).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scrap_value = BroadcastUI.lbl(scrap, "", 24, RunTheme.AMBER)
	var pouches := BroadcastUI.hbox(box, 10)
	_pouch_chip(pouches, "frag", true)
	_pouch_chip(pouches, "shield_dome", false)
	return box.get_parent() as Control


func _center_column(parent: Control) -> void:
	var box := _column(parent, 362, RunTheme.AMBER)
	BroadcastUI.lbl(box, "EQUIPMENT RACK", 15, RunTheme.AMBER)
	var slots := BroadcastUI.hbox(box, 6)
	for i: int in WeaponHolder.SLOT_COUNT:
		var card := _SlotCard.new()
		card.menu = self
		card.index = i
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slots.add_child(card)
		_cards.append(card)
	var zone := _DropZone.new()
	zone.menu = self
	zone.hide()
	box.add_child(zone)
	var ibox := BroadcastUI.vbox(box, 6)
	ibox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_insp_card = ItemStatCard.new(ItemStatCard.Layout.ROW)
	_insp_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ibox.add_child(_insp_card)
	var acts := BroadcastUI.hbox(ibox, 8)
	_equip_button = _small_button(acts, "EQUIP", RunTheme.AMBER, func() -> void: request_equip(_inspect))
	_equip_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drop_button = _small_button(acts, "DROP", RunTheme.DANGER, func() -> void: request_drop(_inspect))
	_drop_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i: int in _cards.size():
		_cards[i].focus_neighbor_left = _cards[i].get_path_to(_cards[posmod(i - 1, _cards.size())])
		_cards[i].focus_neighbor_right = _cards[i].get_path_to(_cards[(i + 1) % _cards.size()])


func _right_column(parent: Control) -> Control:
	var box := _column(parent, 230, RunTheme.ACID)
	BroadcastUI.lbl(box, "AMMO RESERVES", 15, RunTheme.AMBER)
	_ammo_flow = HFlowContainer.new()
	_ammo_flow.add_theme_constant_override("h_separation", 5)
	_ammo_flow.add_theme_constant_override("v_separation", 4)
	box.add_child(_ammo_flow)
	box.add_child(FrontEndTheme.hairline(Color(RunTheme.MUTED, 0.22), 1.0))
	BroadcastUI.lbl(box, "BIO-ASSAY LOG", 15, RunTheme.ACID)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	var muts := BroadcastUI.vbox(scroll, 5)
	muts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	BroadcastUI.lbl(muts, "THREAT", 15, RunTheme.DANGER)
	_enemy_mutations = BroadcastUI.vbox(muts, 4)
	BroadcastUI.lbl(muts, "SQUAD", 15, RunTheme.ACID)
	_squad_mutations = BroadcastUI.vbox(muts, 4)
	return box.get_parent() as Control


func _vital(parent: Control, kind: String, col: Color, is_hp: bool) -> RunTheme.SegmentedBar:
	var row := BroadcastUI.hbox(parent, 6)
	var ic := GameIcon.new()
	ic.kind = kind
	ic.color = col
	ic.custom_minimum_size = Vector2(18, 18)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var bar := RunTheme.SegmentedBar.new()
	bar.custom_minimum_size.y = 9
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.color = col
	bar.segments = 10
	row.add_child(bar)
	var cnt := BroadcastUI.lbl(row, "", 17, RunTheme.PAPER, 0, HORIZONTAL_ALIGNMENT_RIGHT)
	cnt.custom_minimum_size.x = 52
	if is_hp:
		_hp_value = cnt
	else:
		_suit_value = cnt
	return bar


func _pouch_chip(parent: Control, id: String, is_frag: bool) -> void:
	var row := BroadcastUI.hbox(parent, 5)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var key := _KeyBadge.new()
	row.add_child(key)
	var ic := TextureRect.new()
	var d := ItemCatalog.definition(id)
	ic.texture = d.icon if d else null
	ic.custom_minimum_size = Vector2(24, 24)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(ic)
	var val := BroadcastUI.lbl(row, "", 19, RunTheme.PAPER)
	val.tooltip_text = d.display_name if d else id
	if is_frag:
		_frag_key = key
		_frag_value = val
	else:
		_dome_key = key
		_dome_value = val


func _small_button(parent: Control, txt: String, accent: Color, action: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_ALL
	RunTheme.style_key_button(b, accent, false, true)
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(action)
	b.pressed.connect(func() -> void: Sound.play("ui_click"))
	parent.add_child(b)
	return b


func _on_preview_input(event: InputEvent) -> void:
	if _pivot == null:
		return
	if event is InputEventMouseMotion and ((event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_pivot.rotation.y += (event as InputEventMouseMotion).relative.x * 0.014
		_spin_hold = 2.0
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
		_spin_hold = 2.0


func _set_preview_active(active: bool) -> void:
	if _viewport:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _model:
		_model.set_process(active)
	if _preview_2d:
		_preview_2d.set_process(active)


class _GlassFrame extends PanelContainer:
	var _accent: Color
	var _hi: bool
	var _bg: Color
	var _corner: float
	var _console_trim: bool
	var _unit_cam: bool

	func _init(accent: Color, hi: bool, bg: Color, corner: float, pad: Vector4, console_trim := false, unit_cam := false) -> void:
		_accent = accent
		_hi = hi
		_bg = bg
		_corner = corner
		_console_trim = console_trim
		_unit_cam = unit_cam
		var s := StyleBoxEmpty.new()
		s.content_margin_left = pad.x
		s.content_margin_right = pad.y
		s.content_margin_top = pad.z
		s.content_margin_bottom = pad.w
		add_theme_stylebox_override("panel", s)

	func _draw() -> void:
		RunTheme.draw_visor_glass(self, Rect2(Vector2.ZERO, size), _accent, _hi, _bg, _corner)
		if _console_trim:
			draw_rect(Rect2(2.0, 2.0, size.x - 4.0, 2.0), Color(RunTheme.AMBER, 0.85))
			RunTheme.draw_led(self, Vector2(size.x - 16.0, 18.0), 3.4, RunTheme.ACID, true)
		elif _unit_cam:
			draw_string(RunTheme.FONT, Vector2(8.0, 16.0), "UNIT CAM", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(RunTheme.CYAN, 0.72))
			RunTheme.draw_led(self, Vector2(size.x - 12.0, 12.0), 2.8, RunTheme.DANGER, true)


class _KeyBadge extends Control:
	var glyph := "Q":
		set(v):
			if glyph != v:
				glyph = v
				queue_redraw()
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(26, 24)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
	func _draw() -> void:
		RunTheme.draw_keycap(self, Vector2(0.0, 1.0), glyph, RunTheme.CYAN, 14, false)


class _SlotCard extends Control:
	var menu: InventoryMenu
	var index := 0
	var item: ItemInstance
	var definition: ItemDefinition
	var equipped := false
	var inspected := false
	var swap_source := false
	var _hover := false
	var _drop_hover := false
	var _dragging := false

	func _init() -> void:
		custom_minimum_size = InventoryMenu.SLOT_SIZE
		focus_mode = Control.FOCUS_ALL
		focus_entered.connect(func() -> void: menu.inspect(index))
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _get_drag_data(_at: Vector2) -> Variant:
		if item == null:
			return null
		menu._clear_swap()
		set_drag_preview(menu.make_drag_preview(index))
		Sound.play("ui_tick", -10.0, 1.3)
		return {"inventory_slot": index}

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		var ok: bool = data is Dictionary and data.has("inventory_slot") and int(data["inventory_slot"]) != index
		if ok != _drop_hover:
			_drop_hover = ok
			queue_redraw()
		return ok

	func _drop_data(_at: Vector2, data: Variant) -> void:
		_drop_hover = false
		queue_redraw()
		menu.request_swap(int(data["inventory_slot"]), index)

	func _gui_input(event: InputEvent) -> void:
		if event.is_action_pressed("ui_accept"):
			menu.request_equip(index)
			accept_event()
			return
		var b := event as InputEventMouseButton
		if b == null or not b.pressed:
			return
		if b.button_index == MOUSE_BUTTON_LEFT:
			if b.double_click: menu.request_equip(index)
			else: menu.inspect(index)
			accept_event()
		elif b.button_index == MOUSE_BUTTON_RIGHT:
			menu.request_drop(index)
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER: _hover = true; queue_redraw()
		elif what == NOTIFICATION_MOUSE_EXIT: _hover = false; _drop_hover = false; queue_redraw()
		elif what == NOTIFICATION_DRAG_BEGIN: _dragging = true; queue_redraw()
		elif what == NOTIFICATION_DRAG_END: _dragging = false; _drop_hover = false; queue_redraw()

	func _draw() -> void:
		var bg := Color(0.065, 0.095, 0.088, 0.94) if equipped else (Color(0.032, 0.052, 0.068, 0.90) if item else Color(0.016, 0.026, 0.036, 0.72))
		if _hover or _drop_hover:
			bg = bg.lightened(0.08)
		var hi := swap_source or _drop_hover or inspected or equipped or _dragging
		var border := RunTheme.AMBER if (swap_source or inspected) else (RunTheme.CYAN if (_drop_hover or equipped or _dragging) else (Color(RunTheme.PAPER, 0.55) if _hover else Color(RunTheme.MUTED, 0.30)))
		RunTheme.draw_visor_glass(self, Rect2(Vector2.ZERO, size), border, hi, bg, 7.0)
		draw_string(RunTheme.FONT, Vector2(6, 16), str(index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, RunTheme.AMBER if equipped else RunTheme.MUTED)
		if equipped:
			RunTheme.draw_led(self, Vector2(size.x - 10.0, 11.0), 3.0, RunTheme.AMBER, true)
		if item and definition:
			_draw_item()
		else:
			draw_line(size * 0.5 - Vector2(5, 0), size * 0.5 + Vector2(5, 0), Color(RunTheme.MUTED, 0.35), 1.5)

	func _draw_item() -> void:
		var is_gun := definition.kind == ItemDefinition.Kind.GUN and definition.weapon != null
		if item.tier > 0 and definition.kind == ItemDefinition.Kind.GUN:
			draw_string(RunTheme.FONT, Vector2(0, 16), "+%d" % item.tier, HORIZONTAL_ALIGNMENT_RIGHT, size.x - (16.0 if equipped else 6.0), 15, ItemCatalog.TIER_COLORS[ItemCatalog.clamp_tier(item.tier)])
		if definition.icon:
			draw_texture_rect(definition.icon, Rect2(Vector2((size.x - 36.0) * 0.5, 16), Vector2(36, 36)), false)
		var cnt := "%d/%d" % [item.count, ItemCatalog.effective_mag_for_weapon(definition.weapon, item.tier)] if is_gun else "x%d" % item.count
		draw_string(RunTheme.FONT, Vector2(0, size.y - 8), cnt, HORIZONTAL_ALIGNMENT_CENTER, size.x, 17, RunTheme.DANGER if (is_gun and item.count <= 0) else RunTheme.PAPER)
		draw_rect(Rect2(2, size.y - 3, size.x - 4, 2.5), RunTheme.AMBER if definition.legendary else ItemCatalog.tier_color(item.id, item.tier))


class _DropZone extends Control:
	var menu: InventoryMenu
	var _armed := false
	var _dragging := false
	func _init() -> void:
		custom_minimum_size = Vector2(0, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		var ok: bool = data is Dictionary and data.has("inventory_slot")
		if ok != _armed:
			_armed = ok
			queue_redraw()
		return ok
	func _drop_data(_at: Vector2, data: Variant) -> void:
		_armed = false
		queue_redraw()
		menu.request_drop(int(data["inventory_slot"]))
	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT: _armed = false; queue_redraw()
		elif what == NOTIFICATION_DRAG_BEGIN: _dragging = true; mouse_filter = Control.MOUSE_FILTER_STOP; show(); queue_redraw()
		elif what == NOTIFICATION_DRAG_END: _dragging = false; mouse_filter = Control.MOUSE_FILTER_IGNORE; _armed = false; hide()
	func _draw() -> void:
		if not _dragging:
			return
		var rect := Rect2(Vector2.ONE, size - Vector2.ONE * 2.0)
		RunTheme.draw_hazard_stripe(self, rect, Color(RunTheme.DANGER, 0.25 if _armed else 0.12), Color(0.05, 0.02, 0.03, 0.85), 14.0)
		draw_rect(rect, RunTheme.DANGER, false, 1.5 if _armed else 1.0)
		draw_string(RunTheme.FONT, Vector2(0, size.y * 0.5 + 6.0), "RELEASE TO EJECT" if _armed else "EJECT TO GROUND", HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, RunTheme.PAPER if _armed else RunTheme.DANGER)
