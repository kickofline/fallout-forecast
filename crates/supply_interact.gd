class_name SupplyInteract
extends Interactable

var mode := "station"

func _init() -> void:
	hold_time = 0.6
	radius = 2.8

func can_interact(player: Node) -> bool:
	return player.state == "ok" and get_parent().available(mode)

func can_hold(player: Node) -> bool:
	if mode == "upgrade":
		var holder := RunLoot.holder(player)
		if holder == null or not holder.active_pouch.is_empty():
			return false
		var item := holder.selected()
		if not ItemCatalog.can_upgrade_item(item):
			return false
		var cost := ItemCatalog.upgrade_cost(item.tier)
		return cost >= 0 and holder.scrap >= cost
	return true

func get_prompt(player: Node) -> String:
	if mode == "airdrop":
		return "OPEN"
	var station := get_parent() as SupplyStation
	if mode == "ammo":
		var ammo_holder := RunLoot.holder(player)
		if not ammo_holder.can_collect_ammo():
			return "AMMO FULL"
		if ammo_holder.scrap < SupplyStation.AMMO_PRICE:
			return "SHORT · %d" % SupplyStation.AMMO_PRICE
		return "REFILL · %d" % SupplyStation.AMMO_PRICE
	if mode == "upgrade":
		var up_holder := RunLoot.holder(player)
		if up_holder == null or not up_holder.active_pouch.is_empty():
			return "HOLD A GUN"
		var held := up_holder.selected()
		if held == null:
			return "HOLD A GUN"
		var def := ItemCatalog.definition(held.id)
		if def == null or def.kind != ItemDefinition.Kind.GUN:
			return "HOLD A GUN"
		if held.tier >= ItemCatalog.MAX_TIER:
			return "MAX TIER"
		var up_cost := ItemCatalog.upgrade_cost(held.tier)
		if up_holder.scrap < up_cost:
			return "SHORT · %d" % up_cost
		return "UPGRADE · %d" % up_cost
	var offer := station.offer_for(mode)
	if offer.is_empty():
		return ""
	var cost: int = offer[2]
	var holder := RunLoot.holder(player)
	if ItemCatalog.is_pouch(offer[0]) and holder.pouch_full(offer[0]):
		return "POUCH FULL"
	if holder.scrap < cost:
		return "SHORT · %d" % cost
	var item := ItemCatalog.definition(offer[0])
	if item.spawn_count > 1:
		return "BUY x%d · %d" % [item.spawn_count, cost]
	return "BUY · %d" % cost

func action(player: Node, step: String) -> void:
	var station := get_parent() as SupplyStation
	var serial := 0
	if mode == "upgrade":
		var holder := RunLoot.holder(player)
		if holder and holder.active_pouch.is_empty():
			serial = holder.selected_serial()
	else:
		var offer := station.offer_for(mode)
		serial = 0 if offer.is_empty() else offer[3]
	GameManager.crates.request_hold(station.key, mode, step, player, serial)

func set_targeted(active: bool) -> void:
	var station := get_parent() as SupplyStation
	if station and (mode in SupplyStation.OFFER_PADS or mode == "ammo" or mode == "upgrade"):
		station.highlight_offer(mode, active)
	else:
		super.set_targeted(active)
