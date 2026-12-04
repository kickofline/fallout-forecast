class_name FeatsScreen
extends Control
## Civil Defense Service Patch Wall: every feat in game/feats.gd displayed as an
## embroidered/stamped 1987 hazmat patch with live progress & suit-unlock tags.
## Opened from Title, Suit Locker, and PauseMenu. Emits `closed` and frees itself.

signal closed

enum Filter { ALL, SUITS, EARNED }

var filter := Filter.ALL
var _grid := GridContainer.new()
var _scroll := ScrollContainer.new()
var _tabs: Array[Button] = []
var _count := Label.new()
var _total_bar: ProgressBar


func _init(start_filter := Filter.ALL) -> void:
	filter = start_filter


func _ready() -> void:
	theme = FrontEndTheme.make_theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var shade := ColorRect.new()
	shade.color = Color(0.012, 0.018, 0.026, 0.90)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", FrontEndTheme.bezel(FrontEndTheme.GLASS_DEEP, FrontEndTheme.AMBER, 3, 18, 14))
	margin.add_child(panel)
	panel.add_child(FrontEndTheme.CrtCornerOverlay.new(Color(FrontEndTheme.AMBER, 0.65), 12.0))

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	# --- Header Plate + Completion Gauge ---
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	box.add_child(header)
	var led := FrontEndTheme.StatusLed.new(9.0, FrontEndTheme.ACID, true)
	led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(led)
	var title := FrontEndTheme.label("SERVICE PATCH WALL  //  1987", 30, FrontEndTheme.AMBER_BRIGHT, 1)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	_total_bar = ProgressBar.new()
	_total_bar.show_percentage = false
	_total_bar.custom_minimum_size = Vector2(140, 10)
	_total_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_total_bar.max_value = Feats.LIST.size()
	BroadcastUI.bar(_total_bar, FrontEndTheme.ACID)
	header.add_child(_total_bar)

	_count = FrontEndTheme.label("", 22, FrontEndTheme.ACID, 1)
	_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_count)

	box.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.AMBER, 0.30)))

	# --- Filter Switchbar ---
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	box.add_child(tabs)
	for spec: Array in [[Filter.ALL, "ALL PATCHES"], [Filter.SUITS, "SUIT UNLOCKS"], [Filter.EARNED, "EARNED"]]:
		var tab := Button.new()
		tab.text = str(spec[1])
		tab.custom_minimum_size = Vector2(146, 36)
		FrontEndTheme.wire_switch(tab, "ui_click")
		var which: int = spec[0]
		tab.pressed.connect(func(): _set_filter(which))
		tabs.add_child(tab)
		_tabs.append(tab)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(spacer)

	var back := Button.new()
	back.text = "CLOSE"
	back.custom_minimum_size = Vector2(116, 36)
	FrontEndTheme.style_switch(back, "ghost", true)
	FrontEndTheme.wire_switch(back, "ui_click")
	back.pressed.connect(close)
	tabs.add_child(back)
	var layout_tabs := func():
		for button in _tabs:
			button.custom_minimum_size.y = maxf(36.0, FrontEndTheme.touch_target())
		back.custom_minimum_size.y = maxf(36.0, FrontEndTheme.touch_target())
	TouchInput.layout_changed.connect(layout_tabs)
	layout_tabs.call()

	# --- Scrollable 2-Column Patch Board ---
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	box.add_child(_scroll)

	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 8)
	_scroll.add_child(_grid)

	# --- Bottom Key-Cap Strip ---
	box.add_child(FrontEndTheme.hairline(Color(FrontEndTheme.CYAN, 0.22)))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	box.add_child(foot)
	var caps := FrontEndTheme.KeyCapBar.new([
		{"action": "nav", "label": "BROWSE"},
		{"action": "cancel", "label": "CLOSE"},
	])
	caps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(caps)
	var log_led := FrontEndTheme.StatusLed.new(7.0, FrontEndTheme.AMBER, true)
	log_led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(log_led)
	foot.add_child(FrontEndTheme.label("LOCAL TAPE LOG", 16, FrontEndTheme.MUTED, 0))

	_set_filter(filter)
	_tabs[filter].grab_focus()
	BroadcastUI.reveal(panel)


func close() -> void:
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or event.is_echo():
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		Sound.play("ui_click")
		close()


func _set_filter(which: int) -> void:
	filter = which as Filter
	for i in _tabs.size():
		FrontEndTheme.style_switch(_tabs[i], "primary" if i == filter else "ghost", true)
	for child in _grid.get_children():
		child.queue_free()
	var shown := 0
	for feat in Feats.LIST:
		var id := str(feat.id)
		if filter == Filter.SUITS and not Feats.is_suit_unlock(id):
			continue
		if filter == Filter.EARNED and not Feats.is_done(id):
			continue
		_grid.add_child(_patch_plaque(feat))
		shown += 1
	if shown == 0:
		var empty := FrontEndTheme.label("NO PATCHES RECORDED ON THIS TAPE.", 22, FrontEndTheme.MUTED, 1)
		_grid.add_child(empty)
	var done := Feats.done_count()
	_total_bar.value = done
	_count.text = "%02d / %02d" % [done, Feats.LIST.size()]
	_scroll.scroll_vertical = 0


func _patch_plaque(feat: Dictionary) -> Control:
	var id := str(feat.id)
	var done := Feats.is_done(id)
	var secret := bool(feat.get("hidden", false)) and not done
	var reward := Feats.reward_name(id)
	var accent := FrontEndTheme.ACID if done else (FrontEndTheme.AMBER if reward != "" else Color(FrontEndTheme.MUTED, 0.35))

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(360, 88)
	card.focus_mode = Control.FOCUS_ALL
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	var normal := FrontEndTheme.bezel(Color(0.045, 0.070, 0.072, 0.90) if done else Color(0.028, 0.040, 0.052, 0.86), accent, 3 if done or reward != "" else 2, 10, 8)
	var focused := FrontEndTheme.bezel(Color(0.09, 0.11, 0.12, 0.95), FrontEndTheme.AMBER_BRIGHT, 4, 10, 8)
	card.add_theme_stylebox_override("panel", normal)
	card.focus_entered.connect(func():
		card.add_theme_stylebox_override("panel", focused)
		Sound.ui_focus())
	card.focus_exited.connect(func(): card.add_theme_stylebox_override("panel", normal))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)

	var patch := _ServicePatch.new()
	patch.custom_minimum_size = Vector2(54, 54)
	patch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	patch.done = done
	patch.secret = secret
	patch.swatch = Cosmetics.color(int(feat.color)) if feat.has("color") else Color.TRANSPARENT
	patch.skin = feat.has("skin")
	row.add_child(patch)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(title_row)
	var name_label := FrontEndTheme.label("CLASSIFIED" if secret else str(feat.name), 22, FrontEndTheme.PAPER if done else Color("#c9d2cf"), 1)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_row.add_child(name_label)
	if done:
		var stamp := FrontEndTheme.label("EARNED", 15, FrontEndTheme.ACID, 1)
		title_row.add_child(stamp)

	var desc := FrontEndTheme.label("SIGNAL REDACTED // KEEP TAPE ROLLING." if secret else str(feat.desc), 16, FrontEndTheme.MUTED, 0)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(desc)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(foot)
	if reward != "":
		var tag := FrontEndTheme.label(("UNLOCKED " if done else "REWARD ") + reward, 15, FrontEndTheme.ACID if done else FrontEndTheme.AMBER, 0)
		foot.add_child(tag)
	var goal := Feats.goal(id)
	if goal > 1 and not secret:
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(96, 8)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.max_value = goal
		bar.value = Feats.progress(id)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		BroadcastUI.bar(bar, FrontEndTheme.ACID if done else FrontEndTheme.AMBER)
		foot.add_child(bar)
		var count := FrontEndTheme.label("%d/%d" % [Feats.progress(id), goal], 16, FrontEndTheme.AMBER_BRIGHT if not done else FrontEndTheme.ACID, 0)
		foot.add_child(count)
	return card


## Procedural 1987 embroidered octagonal hazmat service patch.
class _ServicePatch extends Control:
	var done := false
	var secret := false
	var swatch := Color.TRANSPARENT
	var skin := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var c := 9.0
		var poly := PackedVector2Array([
			Vector2(c, 1), Vector2(w - c, 1), Vector2(w - 1, c), Vector2(w - 1, h - c),
			Vector2(w - c, h - 1), Vector2(c, h - 1), Vector2(1, h - c), Vector2(1, c),
		])
		var fill := Color("#1a2b34") if done else Color("#0e151d")
		if swatch.a > 0.0:
			fill = swatch if done else swatch.darkened(0.65)
		elif skin:
			fill = Color("#4a3618") if done else Color("#241c12")
		draw_colored_polygon(poly, fill)

		# Skin hazard chevron stripes along bottom
		if skin:
			for k in 4:
				var x := 6.0 + k * 11.5
				draw_line(Vector2(x, h - 4), Vector2(x + 6.0, h - 13), Color(FrontEndTheme.AMBER, 0.78 if done else 0.38), 3.0)

		# Stitched outer border
		var ring := poly.duplicate()
		ring.append(poly[0])
		var border := FrontEndTheme.ACID if done else (FrontEndTheme.AMBER_DIM if (swatch.a > 0.0 or skin) else Color(FrontEndTheme.MUTED, 0.35))
		draw_polyline(ring, Color("#080c12"), 4.0, true)
		draw_polyline(ring, border, 2.0, true)
		# Inner stitch highlight
		var inset_poly := PackedVector2Array([
			Vector2(c + 2, 5), Vector2(w - c - 2, 5), Vector2(w - 5, c + 2), Vector2(w - 5, h - c - 2),
			Vector2(w - c - 2, h - 5), Vector2(c + 2, h - 5), Vector2(5, h - c - 2), Vector2(5, c + 2),
			Vector2(c + 2, 5),
		])
		draw_polyline(inset_poly, Color(FrontEndTheme.PAPER, 0.25 if done else 0.10), 1.0, true)

		if done:
			var pts := PackedVector2Array([size * Vector2(0.26, 0.54), size * Vector2(0.44, 0.72), size * Vector2(0.75, 0.32)])
			draw_polyline(pts, Color("#080c12"), 6.5, true)
			draw_polyline(pts, Color.WHITE, 3.0, true)
		elif secret:
			draw_rect(Rect2(11, h * 0.36, w - 22, 5), Color(FrontEndTheme.MUTED, 0.35))
			draw_rect(Rect2(15, h * 0.56, w - 30, 5), Color(FrontEndTheme.MUTED, 0.25))
			draw_string(BroadcastUI.FONT, Vector2(0, h * 0.72), "?", HORIZONTAL_ALIGNMENT_CENTER, w, 30, FrontEndTheme.AMBER)
		else:
			SuitPicker.draw_padlock(self, size * 0.5 + Vector2(0, 2), h * 0.44, Color("#d4d0c0"))
