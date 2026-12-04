extends CanvasLayer
## 1987 Hazmat Helmet Visor HUD (layer 6 + VisorShell on layer 3 + damage on layer 1).
## Projects diegetic civil-defense instruments onto the curved visor glass:
## - Curved heading arc (Compass) & barometric/wave/boss telemetry (ForecastStrip)
## - Live ECG vital-sign trace, filter-cartridge suit meter, & Geiger dosimeter dial (VitalsCluster)
## - Phosphor ordnance counter & etched chamber pips (ArmoryCluster)
## - Chin-mounted 5-slot hotbar, belt pouches, & scrap counter (ItemHotbar)
## - Left-bezel co-op squad telemetry (SquadStrip)
## - Optical collimator reticle (Reticle) + key-cap/glyph prompts (VisorAlert)
## No opaque panels or floating sentences: show, don't tell.

const FADE_SPEED := 3.0

var _layout: Control
var _projected: Control
var _visor_shell: HelmetVisorShell

# Core visor instruments.
var _compass: Control
var _forecast: HelmetForecastStrip
var _vitals: HelmetVitalsCluster
var _armory: HelmetArmoryCluster
var _slots: ItemHotbar
var _squad: HelmetSquadStrip
var _alert: HelmetVisorAlert
var _prompt: HelmetVisorAlert.InteractPrompt
var _reticle: Control
var _item_card: ItemStatCard
var _item_card_key := ""
var _tape_counter: Label
var _state_label: Label

# Activity & timing state.
var _vitals_hot := 0.0
var _armory_hot := 0.0
var _name_left := 0.0
var _hotbar_hot := 0.0
var _last_pouch_state := ""
var _last_slot_state := ""
var _holder: WeaponHolder
var _unlock_name := ""
var _state_flash := 0.0
var _last_state := ""

# Damage feedback (layer 1 elliptical visor pulse).
var _last_health := -1.0
var _last_suit := -1.0
var _damage_left := 0.0
var _suit_flash := 0.0
var _damage_cue_left := 0.0
var _hurt: ShaderMaterial
var _acid: ShaderMaterial
var _clock := 0.0


func _ready() -> void:
	layer = 6
	if DisplayServer.get_name() == "headless" or Net.dedicated:
		hide()
		set_process(false)
		return

	_layout = Control.new()
	_projected = Control.new()
	_forecast = HelmetForecastStrip.new()
	_vitals = HelmetVitalsCluster.new()
	_armory = HelmetArmoryCluster.new()
	_slots = ItemHotbar.new()
	_squad = HelmetSquadStrip.new()
	_alert = HelmetVisorAlert.new()
	_prompt = HelmetVisorAlert.InteractPrompt.new()
	_reticle = preload("res://ui/reticle.gd").new()
	_item_card = ItemStatCard.new(ItemStatCard.Layout.ROW, true)
	_tape_counter = Label.new()
	_state_label = Label.new()
	_hurt = ShaderMaterial.new()
	_acid = ShaderMaterial.new()

	_visor_shell = HelmetVisorShell.new()
	_visor_shell.name = "VisorShell"
	add_child(_visor_shell)

	_layout.theme = BroadcastUI.theme()
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_layout)

	# Reticle stays dead-center on the aim ray (never shifted by visor parallax).
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layout.add_child(_reticle)

	# Projected instrument layer shifts subtly with helmet inertia parallax.
	_projected.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_projected.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layout.add_child(_projected)

	_compass = preload("res://ui/compass.gd").new()
	_compass.name = "Compass"
	_projected.add_child(_compass)

	_build_damage()
	_build_instruments()
	TouchInput.layout_changed.connect(_layout_hotbar)

	GameManager.combat_hit.connect(_reticle.hit)
	GameManager.banner.connect(_show_banner)
	GameManager.weapon_unlocked.connect(_show_unlock)


func _exit_tree() -> void:
	if TouchInput.layout_changed.is_connected(_layout_hotbar):
		TouchInput.layout_changed.disconnect(_layout_hotbar)
	if _reticle and GameManager.combat_hit.is_connected(_reticle.hit):
		GameManager.combat_hit.disconnect(_reticle.hit)
	if GameManager.banner.is_connected(_show_banner):
		GameManager.banner.disconnect(_show_banner)
	if GameManager.weapon_unlocked.is_connected(_show_unlock):
		GameManager.weapon_unlocked.disconnect(_show_unlock)


func hotbar() -> ItemHotbar:
	return _slots


func visor_shell() -> HelmetVisorShell:
	return _visor_shell


func _anchor(control: Control, preset: Control.LayoutPreset, rect: Rect2, pivot: Vector2, parent: Control = _projected) -> void:
	control.set_anchors_and_offsets_preset(preset)
	control.offset_left = rect.position.x
	control.offset_top = rect.position.y
	control.offset_right = rect.position.x + rect.size.x
	control.offset_bottom = rect.position.y + rect.size.y
	control.pivot_offset = rect.size * pivot
	control.scale = Vector2.ONE * Settings.hud_scale
	if pivot.y >= 1.0:
		control.grow_vertical = Control.GROW_DIRECTION_BEGIN
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(control)


func _build_instruments() -> void:
	# Top-center forecast / wave / boss strip directly under curved compass.
	_forecast.name = "ForecastStrip"
	_anchor(_forecast, Control.PRESET_CENTER_TOP, Rect2(-200.0, 44.0, 400.0, 96.0), Vector2(0.5, 0.0))

	# Top-center compact diegetic visor alert strip.
	_alert.name = "VisorAlert"
	_anchor(_alert, Control.PRESET_CENTER_TOP, Rect2(-180.0, 114.0, 360.0, 32.0), Vector2(0.5, 0.0))

	# Top-right Endless tape counter (sits neatly below RetroScreen's REC stamp).
	_tape_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	BroadcastUI.hud_text(_tape_counter, BroadcastUI.T_BODY, BroadcastUI.HELMET_AMBER)
	_anchor(_tape_counter, Control.PRESET_TOP_RIGHT, Rect2(-220.0, 52.0, 196.0, 24.0), Vector2(1.0, 0.0))
	_tape_counter.hide()

	# Left-bezel co-op squad telemetry.
	_squad.name = "SquadStrip"
	_anchor(_squad, Control.PRESET_CENTER_LEFT, Rect2(22.0, -112.0, HelmetSquadStrip.ROW_W, 124.0), Vector2(0.0, 0.0))
	_squad.hide()

	# Bottom-left biomonitor & dosimeter cluster (clears center hotbar even at Large HUD).
	_vitals.name = "VitalsCluster"
	_anchor(_vitals, Control.PRESET_BOTTOM_LEFT, Rect2(18.0, -138.0, HelmetVitalsCluster.SIZE.x, HelmetVitalsCluster.SIZE.y), Vector2(0.0, 1.0))

	# Bottom-right ordnance readout (offset dynamically above hotbar pouches/touch pads).
	_armory.name = "ArmoryCluster"
	_anchor(_armory, Control.PRESET_BOTTOM_RIGHT, Rect2(-HelmetArmoryCluster.SIZE.x - 22.0, -210.0, HelmetArmoryCluster.SIZE.x, HelmetArmoryCluster.SIZE.y), Vector2(1.0, 1.0))

	# Bottom-center 5-slot hotbar tucked into the lower chin curve.
	_slots.name = "Hotbar"
	_slots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_projected.add_child(_slots)
	_layout_hotbar()

	# Center interact prompt (stays aligned with reticle in _layout).
	_prompt.name = "InteractPrompt"
	_anchor(_prompt, Control.PRESET_CENTER, Rect2(-200.0, 42.0, 400.0, 28.0), Vector2(0.5, 0.0), _layout)
	_prompt.hide()

	# Item stat card right of reticle when inspecting vending bay or pickup.
	_item_card.name = "ItemCard"
	_anchor(_item_card, Control.PRESET_CENTER, Rect2(58.0, -104.0, ItemStatCard.COMPACT_WIDTH, 136.0), Vector2(0.0, 1.0), _layout)
	_item_card.resized.connect(func(): _item_card.pivot_offset = Vector2(0.0, _item_card.size.y))
	_item_card.hide()

	# Brief state emblem for TURNED / OUT (when not spectating).
	_state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	BroadcastUI.hud_text(_state_label, BroadcastUI.T_NUM, BroadcastUI.HELMET_RED)
	_anchor(_state_label, Control.PRESET_CENTER, Rect2(-200.0, -96.0, 400.0, 40.0), Vector2(0.5, 0.0), _layout)
	_state_label.hide()


func _layout_hotbar() -> void:
	# Touch (side bars or overlay): the hotbar itself is the touch control,
	# with both belt pouches as tappable cells and wide hit columns.
	var touch := TouchInput.enabled and TouchInput.landscape
	_slots.set_touch_layout(touch)
	var bar_size := ItemHotbar.TOUCH_SIZE if touch else ItemHotbar.SIZE
	_slots.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_slots.offset_left = -bar_size.x * 0.5
	_slots.offset_right = bar_size.x * 0.5
	var gap := ItemHotbar.TOUCH_BOTTOM_GAP if touch else ItemHotbar.BOTTOM_GAP
	_slots.offset_top = -gap - bar_size.y
	_slots.offset_bottom = -gap
	_slots.pivot_offset = Vector2(bar_size.x * 0.5, bar_size.y)
	var bar_scale := ItemHotbar.touch_scale(TouchInput.units_per_css_pixel()) if touch else minf(Settings.hud_scale, 1.0)
	_slots.scale = Vector2.ONE * bar_scale

	var hotbar_clear := gap + (bar_size.y + 10.0) * bar_scale
	var clearance := hotbar_clear
	if touch and not TouchInput.bars:
		# Overlay: lift the ammo readout above the FIRE cluster's arc.
		var reach := maxf(118.0, TouchInput.overlay_reach + 4.0) * TouchInput.units_per_css_pixel()
		clearance = maxf(clearance, minf(reach, get_viewport().get_visible_rect().size.y * 0.55))
	var height := HelmetArmoryCluster.SIZE.y
	_armory.offset_top = -clearance - 8.0 - height
	_armory.offset_bottom = -clearance - 8.0
	_armory.pivot_offset = Vector2(HelmetArmoryCluster.SIZE.x, height)

	var vitals_h := HelmetVitalsCluster.SIZE.y
	if touch:
		var vitals_clear := hotbar_clear
		if not TouchInput.bars:
			# Overlay: clear the floating move stick rest position at bottom-left.
			var stick := maxf(134.0, TouchInput.overlay_stick_reach + 4.0) * TouchInput.units_per_css_pixel()
			vitals_clear = maxf(vitals_clear, minf(stick, get_viewport().get_visible_rect().size.y * 0.55))
		_vitals.offset_top = -vitals_clear - 8.0 - vitals_h
		_vitals.offset_bottom = -vitals_clear - 8.0
	else:
		_vitals.offset_top = -138.0
		_vitals.offset_bottom = -138.0 + vitals_h
	_vitals.pivot_offset = Vector2(0.0, vitals_h)


func _build_damage() -> void:
	var effects := CanvasLayer.new()
	effects.layer = 1
	add_child(effects)
	for material: ShaderMaterial in [_hurt, _acid]:
		material.shader = preload("res://ui/damage.gdshader")
		var rect := ColorRect.new()
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.material = material
		effects.add_child(rect)
	_hurt.set_shader_parameter("tint", Vector3(0.95, 0.14, 0.18))
	_acid.set_shader_parameter("tint", Vector3(0.58, 0.96, 0.14))


func _show_banner(message: String, color: Color, seconds: float) -> void:
	_alert.show_banner(message, color, seconds)


func _show_unlock(weapon_name: String) -> void:
	_slots.flash()
	_hotbar_hot = 3.0
	_unlock_name = weapon_name.to_upper()
	_name_left = 2.4
	_armory_hot = 3.0


func _fade(control: CanvasItem, hot: bool, idle: float, delta: float) -> void:
	control.modulate.a = move_toward(control.modulate.a, 1.0 if hot else idle, delta * FADE_SPEED)


func _process(delta: float) -> void:
	_clock += delta
	# Apply subtle physical visor parallax to projected instruments.
	if _visor_shell:
		_projected.position = _visor_shell.visor_offset * 0.72

	_slots.set_loadout_cue(not TouchInput.enabled and InventoryMenu.can_open(), BroadcastUI.input_hint("inventory"))
	_forecast.update_forecast(delta)
	_vitals.update_mutations(delta)

	_tape_counter.visible = GameManager.endless
	if _tape_counter.visible:
		_tape_counter.text = "CNT %08d" % GameManager.endless_score

	var player := get_tree().get_first_node_in_group("local_player") as Player
	if player == null:
		return
	_update_vitals(player, delta)
	_update_weapon(player, delta)
	_update_item_card(player)
	_squad.update_squad(player, delta)


func _update_vitals(player: Player, delta: float) -> void:
	_update_damage(player, delta)
	var vitals_urgent := _vitals.update_vitals(player, delta)
	_vitals_hot = maxf(0.0, _vitals_hot - delta)
	_fade(_vitals, vitals_urgent or _vitals_hot > 0.0, 0.72, delta)
	_update_center(player, delta)


func _update_center(player: Player, delta: float) -> void:
	if player.state != _last_state:
		_last_state = player.state
		_state_flash = 2.5
	_state_flash = maxf(0.0, _state_flash - delta)
	var prompt := player.interact_prompt
	var key := ""
	if prompt.begins_with("["):
		var close := prompt.find("]")
		if close > 0:
			key = prompt.substr(1, close - 1)
			prompt = prompt.substr(close + 1).strip_edges()
	var interacting := not prompt.is_empty() and player.state in ["ok", "downed"]
	var holder := RunLoot.holder(player)
	_reticle.progress = maxf(player.interact_progress, holder.consumable_progress() if holder else 0.0)
	_reticle.targeted = interacting
	_reticle.downed = player.state == "downed"
	_reticle.bleed = player.bleed_left / maxf(player.current_bleed_out_time(), 0.01) if player.state == "downed" else 0.0
	_reticle.bleed_seconds = ceili(player.bleed_left)
	if interacting:
		var prompt_key := ("USE" if FrontEndTheme.touch_glyphs() else key) if not key.is_empty() else ""
		var prompt_col := BroadcastUI.HELMET_AMBER
		var upper := prompt.to_upper()
		if upper.begins_with("SHORT") or upper == "HOLD A GUN":
			prompt_col = BroadcastUI.HELMET_RED
		elif upper == "MAX TIER":
			prompt_col = BroadcastUI.HELMET_CYAN
		_prompt.show_raw(prompt_key, prompt, prompt_col)
	elif player.state == "turned":
		_prompt.show_glyph("BITE" if FrontEndTheme.touch_glyphs() else BroadcastUI.input_hint("fire"), "bite", "", BroadcastUI.HELMET_ACID)
	_prompt.visible = interacting or player.state == "turned"

	var spectating := player.state == "out" and SpectatorView.has_target(get_tree(), player)
	_state_label.visible = (player.state == "turned" and _state_flash > 0.0) or (player.state == "out" and not spectating)
	match player.state:
		"turned":
			_state_label.text = "TURNED"
			_state_label.add_theme_color_override("font_color", BroadcastUI.HELMET_ACID)
		"out":
			_state_label.text = "FLATLINE"
			_state_label.add_theme_color_override("font_color", BroadcastUI.HELMET_RED)


func _update_damage(player: Player, delta: float) -> void:
	_damage_cue_left = maxf(0.0, _damage_cue_left - delta)
	if _last_health >= 0.0 and player.health < _last_health:
		_damage_left = 0.58
		_vitals_hot = 3.0
		if _visor_shell:
			_visor_shell.trigger_hurt(clampf((_last_health - player.health) / 30.0, 0.35, 0.9))
		if _damage_cue_left <= 0.0:
			Sound.play("player_hurt", -7.0)
			_damage_cue_left = 0.4
	if _last_suit >= 0.0 and player.suit_integrity < _last_suit:
		_suit_flash = 0.42
	_last_health = player.health
	_last_suit = player.suit_integrity
	_damage_left = maxf(0.0, _damage_left - delta)
	_suit_flash = maxf(0.0, _suit_flash - delta)
	_hurt.set_shader_parameter("strength", minf(_damage_left * 1.15, 0.50) * Settings.flash_scale())
	_acid.set_shader_parameter("strength", _suit_flash * 0.36 * Settings.flash_scale())


func _update_weapon(player: Player, delta: float) -> void:
	var holder := player.get_node_or_null("Head/Camera3D/WeaponHolder") as WeaponHolder
	if holder != _holder:
		if _holder and is_instance_valid(_holder) and _holder.fired.is_connected(_on_fired):
			_holder.fired.disconnect(_on_fired)
		_holder = holder
		if holder:
			holder.fired.connect(_on_fired)
	_reticle.visible = player.state in ["ok", "turned", "downed"]
	_reticle.modulate.a = move_toward(_reticle.modulate.a, 0.0 if holder and holder.sighted() else 1.0, 0.2)
	_slots.visible = holder != null and player.state == "ok"
	if holder:
		_slots.refresh(holder)
		var slot_state := "%d|%s|%s" % [holder.current, holder.active_pouch, str(_slots.state_key())]
		if slot_state != _last_slot_state:
			if not _last_slot_state.is_empty():
				_hotbar_hot = 3.0
				_armory_hot = 3.5
				_name_left = 2.2
			_last_slot_state = slot_state
		var pouch_state := str(_slots.pouch_key())
		if pouch_state != _last_pouch_state:
			if not _last_pouch_state.is_empty():
				_hotbar_hot = 3.0
			_last_pouch_state = pouch_state
	_hotbar_hot = maxf(0.0, _hotbar_hot - delta)
	_fade(_slots, TouchInput.enabled or _hotbar_hot > 0.0 or (holder != null and not holder.active_pouch.is_empty()), 0.68, delta)

	var definition: ItemDefinition = holder.selected_definition() if holder else null
	_armory.visible = player.state == "ok" and definition != null
	_reticle.reload = 0.0
	_reticle.jammed = false
	_reticle.charging = false
	_reticle.charge = 0.0
	_reticle.ads_tight = false
	if not _armory.visible:
		_reticle.style = _reticle.Style.CROSS
		_reticle.target_spread = 6.0
		return

	var item: ItemInstance = holder.selected() if holder.active_pouch.is_empty() else null
	var count := holder.active_count()
	var tier := item.tier if item else 0
	var data: WeaponData = definition.weapon
	var is_gun := definition.kind == ItemDefinition.Kind.GUN

	var fov := holder.camera.fov if holder and holder.camera else 75.0
	var vh := maxf(get_viewport().get_visible_rect().size.y, 1.0)
	var spread_deg := holder.current_spread_degrees()
	var spread_px := (vh * 0.5) * tan(deg_to_rad(spread_deg)) / maxf(tan(deg_to_rad(fov * 0.5)), 0.01)
	if data.charge_time > 0.0:
		_reticle.style = _reticle.Style.CHARGE
		_reticle.target_spread = clampf(spread_px, 12.0, 26.0)
	elif data.pellets > 1:
		_reticle.style = _reticle.Style.SHOTGUN
		_reticle.target_spread = clampf(spread_px, 14.0, 92.0)
	elif data.mechanic in ["wash", "gust"]:
		_reticle.style = _reticle.Style.STREAM
		_reticle.target_spread = clampf(spread_px, 18.0, 84.0)
	elif data.kind != WeaponData.Kind.HITSCAN:
		_reticle.style = _reticle.Style.LAUNCHER
		_reticle.target_spread = 15.0
	else:
		_reticle.style = _reticle.Style.CROSS
		_reticle.target_spread = clampf(spread_px, 4.5, 74.0)
	_reticle.charging = holder.is_charging()
	_reticle.charge = holder.charge_progress()
	_reticle.ads_tight = holder._aim > 0.5 and spread_deg <= 0.45

	_name_left = maxf(0.0, _name_left - delta)
	var display_name := ""
	var weapon_color := BroadcastUI.HELMET_AMBER
	if _name_left > 0.0:
		display_name = _unlock_name if not _unlock_name.is_empty() else definition.display_name.to_upper()
		weapon_color = BroadcastUI.HELMET_AMBER if not _unlock_name.is_empty() else ItemCatalog.tier_color(definition.id, tier)
	else:
		_unlock_name = ""

	var reloading := holder.reload_remaining() > 0.0
	var jammed := holder.jammed()
	var mag := ItemCatalog.effective_mag_for_item(item) if is_gun and item else 1
	var low := is_gun and count <= ceili(mag * 0.25)
	var reload_prog := 1.0 - holder.reload_remaining() / maxf(holder._reload_total, 0.01) if reloading else 0.0
	var tier_label := ItemCatalog.tier_name(definition.id, tier) if is_gun else ""
	var tier_col := ItemStatCard.accent_color(definition.id, tier) if is_gun else BroadcastUI.HELMET_AMBER

	_armory.update_state(delta, {
		"is_gun": is_gun,
		"count": count,
		"mag": mag,
		"reserve": holder.selected_reserve() if not definition.ammo_type.is_empty() else -1,
		"reloading": reloading,
		"reload_progress": reload_prog,
		"jammed": jammed,
		"low": low,
		"charging": _reticle.charging,
		"charge_progress": _reticle.charge,
		"cursed": definition.is_cursed(),
		"legendary": definition.legendary,
		"has_charge": data.charge_time > 0.0,
		"weapon_name": display_name,
		"weapon_color": weapon_color,
		"name_alpha": clampf(_name_left * 2.0, 0.0, 1.0),
		"tier": tier,
		"tier_label": tier_label,
		"tier_color": tier_col,
		"pouch_id": holder.active_pouch,
	})

	_reticle.reload = reload_prog
	_reticle.jammed = jammed
	if is_gun and count == 0 and not reloading and not jammed and holder.selected_reserve() > 0 and not _prompt.visible:
		_prompt.show_glyph("RELOAD" if FrontEndTheme.touch_glyphs() else BroadcastUI.input_hint("reload"), "reload", "", BroadcastUI.HELMET_AMBER)
		_prompt.visible = true

	_armory_hot = maxf(0.0, _armory_hot - delta)
	_fade(_armory, _armory_hot > 0.0 or reloading or jammed or low or _reticle.charging, 0.72, delta)


## Show the compact stat card while the crosshair rests on a vending bay or
## ground pickup. The card only re-renders when the target signature changes.
func _update_item_card(player: Player) -> void:
	var info: Dictionary = {}
	if player.state == "ok" and not InventoryMenu.is_open() and not GameManager.is_voting():
		info = player.targeted_item_info()
	if info.is_empty():
		if _item_card.visible:
			_item_card.hide()
		_item_card_key = ""
		return
	var holder := _holder if is_instance_valid(_holder) else null
	var id := str(info.id)
	var tier := int(info.get("tier", 0))
	var price := int(info.get("price", 0))
	var scrap := holder.scrap if holder else 0
	info["scrap"] = scrap
	info["affordable"] = scrap >= price
	info["pouch_full"] = holder != null and holder.pouch_full(id)
	info["swap"] = holder != null and _needs_swap(holder, id, tier, int(info.get("count", 0)))
	var key := "%s|%d|%d|%d|%s|%s|%d|%d|%s|%s|%s" % [info.get("source", ""), id.hash(), tier,
		int(info.get("next_tier", tier)), bool(info.get("max_tier", false)), price, int(info.get("count", -1)),
		scrap if price > 0 else 0, info.affordable, info.pouch_full, info.swap]
	if key != _item_card_key:
		_item_card_key = key
		var card_w := ItemStatCard.UPGRADE_WIDTH if str(info.get("source", "")) == "upgrade" else ItemStatCard.COMPACT_WIDTH
		_item_card.offset_right = _item_card.offset_left + card_w
		_item_card.configure(info)
		_item_card.offset_top = _item_card.offset_bottom - 64.0
	if not _item_card.visible:
		_item_card.show()
		if not Settings.reduced_flash:
			BroadcastUI.reveal(_item_card)


func _needs_swap(holder: WeaponHolder, id: String, tier: int, count: int) -> bool:
	var definition := ItemCatalog.definition(id)
	if definition == null or ItemCatalog.is_pouch(id) or holder.slots.has(null):
		return false
	if definition.kind != ItemDefinition.Kind.GUN:
		var amount := count if count > 0 else definition.spawn_count
		for other in holder.slots:
			if other and other.id == id and other.tier == tier and other.count + amount <= definition.stack_cap:
				return false
	return true


func _on_fired(_data: WeaponData) -> void:
	_armory_hot = 2.5
	if _visor_shell:
		_visor_shell.trigger_recoil(2.2)
