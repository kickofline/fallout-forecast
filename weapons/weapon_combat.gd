class_name WeaponCombat
extends RefCounted

const UndertowScript := preload("res://enemies/undertow/undertow.gd")
const HailstoneScript := preload("res://enemies/hailstone/hailstone.gd")
const StaticScript := preload("res://enemies/static/static.gd")
const ThunderheadScript := preload("res://enemies/thunderhead/thunderhead.gd")
const BossPartScript := preload("res://enemies/boss/boss_part.gd")
const BossCumulusScript := preload("res://enemies/boss/boss_cumulus.gd")
const SporeCloudScript := preload("res://enemies/mister/spore_cloud.gd")
const PuddleScript := preload("res://weather/puddle.gd")

const COLOR_WET_CHAIN := Color(1.0, 0.95, 0.40)
const COLOR_VOLTAIC := Color(0.48, 0.93, 1.0)
const COLOR_EMP := Color(1.0, 0.56, 0.78)
const MUZZLE_STYLES: Dictionary[WeaponData.Mechanic, String] = {
	WeaponData.Mechanic.WASH: "water", WeaponData.Mechanic.GUST: "air", WeaponData.Mechanic.ZAP: "zap",
	WeaponData.Mechanic.SUPPRESS: "emp", WeaponData.Mechanic.PIN: "nail", WeaponData.Mechanic.HUNT: "heavy",
}

class Hit extends RefCounted:
	var collider: Object
	var position: Vector3
	var rewound_pos: Vector3
	func _init(c: Object, p: Vector3, r: Vector3 = Vector3.INF) -> void:
		collider = c; position = p; rewound_pos = r

class AimProfile extends RefCounted:
	var chest: Vector3
	var min_y: float
	var max_y: float
	var radius: float
	func _init(c: Vector3, lo: float, hi: float, r: float) -> void:
		chest = c; min_y = lo; max_y = hi; radius = r

class ArcResult extends RefCounted:
	var points: PackedVector3Array = PackedVector3Array()
	var end: Vector3 = Vector3.ZERO
	var touched: bool = false

static func clear_path(world: World3D, from: Vector3, to: Vector3) -> bool:
	return from.is_equal_approx(to) or world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1)).is_empty()

static func throw_origin(world: World3D, eye: Vector3, dir: Vector3) -> Vector3:
	return eye + dir * 0.45 if clear_path(world, eye, eye + dir * 0.45) else eye

static func trace_throw_arc(world: World3D, data: WeaponData, origin: Vector3, dir: Vector3, exclude: Array[RID], max_dots: int) -> ArcResult:
	var res: ArcResult = ArcResult.new()
	var pos: Vector3 = origin
	var vel: Vector3 = WeaponProjectile.launch_velocity(data, dir)
	var elapsed: float = 0.0
	var travelled: float = 0.0
	var total: float = 0.0
	var life: float = WeaponProjectile.flight_time(data)
	var grav: float = WeaponProjectile.gravity(data)
	while elapsed < life and res.points.size() < max_dots:
		var step: float = minf(0.10, life - elapsed)
		elapsed += step
		vel.y -= grav * step
		var next: Vector3 = pos + vel * step
		var hit := WeaponProjectile.motion_hit(world, pos, next, exclude)
		if not hit.is_empty():
			res.touched = true
			next = (hit.position as Vector3) + (hit.normal as Vector3) * 0.07
			vel = WeaponProjectile.bounce(data, hit, vel, elapsed)
		var seg: float = pos.distance_to(next)
		travelled += seg
		total += seg
		if total >= 1.1 and travelled >= 0.45:
			travelled = 0.0
			res.points.append(next)
		pos = next
		if res.touched and vel == Vector3.ZERO:
			break
	res.end = pos
	return res

static func can_use(holder: WeaponHolder, id: String, dir: Vector3) -> bool:
	match id:
		"med_tin": return holder.player.health < holder.player.max_health
		"suit_patch": return holder.player.suit_integrity < 100.0
		"sandbag", "lightning_rod": return placement(holder, dir) != Vector3.INF
	return true

static func placement(holder: WeaponHolder, dir: Vector3) -> Vector3:
	var flat: Vector3 = Vector3(dir.x, 0.0, dir.z).normalized()
	var at: Vector3 = holder.loot.ground_at(holder.player, flat * 2.0)
	if at == Vector3.INF:
		return at
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(1.85, 0.75, 0.8) if holder.equipped_id == "sandbag" else Vector3(0.35, 0.75, 0.35)
	var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	q.collision_mask = 7
	q.shape = box
	q.transform = Transform3D(Basis.looking_at(flat if flat != Vector3.ZERO else Vector3.FORWARD), at + Vector3.UP * 0.43)
	return at if holder.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty() else Vector3.INF

static func repair(target: Node, amount: float) -> void:
	var p: Player = target as Player
	if p != null and p.state == "ok":
		p.suit_integrity = minf(100.0, p.suit_integrity + amount)

static func is_boss_target(target: Object) -> bool:
	return is_instance_valid(target) and ((target is EnemyBase and (target as EnemyBase).miniboss_wave > 0) or target is BossPartScript or (target is Node and (target as Node).is_in_group("boss")))

static func is_damageable(target: Object) -> bool:
	return is_instance_valid(target) and (target is EnemyBase or target is BossPartScript or (target is Player and (target as Player).state == "turned"))

static func in_cone(world: World3D, from: Vector3, direction: Vector3, to: Vector3, length: float, cosine: float) -> bool:
	var offset: Vector3 = to - from
	return offset.length() <= length and direction.dot(offset.normalized()) >= cosine and clear_path(world, from, to)

static func pellet_rays(dir: Vector3, seed_val: int, spread_degrees: float, count: int) -> Array[Vector3]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_val
	var rays: Array[Vector3] = []
	var side: Vector3 = dir.cross(Vector3.UP).normalized()
	side = Vector3.RIGHT if side.length_squared() < 0.01 else side
	var up: Vector3 = side.cross(dir).normalized()
	var spread: float = deg_to_rad(spread_degrees)
	for _i: int in count:
		var a: float = rng.randf() * TAU
		rays.append((dir + (side * cos(a) + up * sin(a)) * tan(sqrt(rng.randf()) * spread)).normalized())
	return rays

static func resolve(holder: WeaponHolder, item: ItemInstance, origin: Vector3, dir: Vector3, seed_val: int, spread: float, ads: bool, lucky: bool, rewind_ms: int) -> Array[Array]:
	var data: WeaponData = ItemCatalog.definition(item.id).weapon
	var damage: float = data.damage * ItemCatalog.damage_scale(item.tier)
	if data.pull_radius > 0.0:
		for node: Node in holder.get_tree().get_nodes_in_group("enemies"):
			var pull: Vector3 = Vector3(holder.player.global_position.x - (node as EnemyBase).global_position.x, 0.0, holder.player.global_position.z - (node as EnemyBase).global_position.z)
			if pull.length() <= data.pull_radius:
				(node as EnemyBase).knockback(pull.normalized() * 9.0)
	match data.kind:
		WeaponData.Kind.PLACE:
			holder.loot.place(item.id, placement(holder, dir), dir, item.tier, holder.player); return []
		WeaponData.Kind.USE:
			if data.mechanic_kind() == WeaponData.Mechanic.HEAL: holder.player.heal(data.damage)
			else: repair(holder.player, data.damage)
			return []
		WeaponData.Kind.FLARE, WeaponData.Kind.GRENADE, WeaponData.Kind.ROCKET:
			holder.loot.launch(item.id, throw_origin(holder.get_world_3d(), origin, dir), dir, item.tier, holder.player); return []
		WeaponData.Kind.HITSCAN: pass
	damage *= GameManager.ads_damage_scale() if ads else 1.0
	var mech: WeaponData.Mechanic = data.mechanic_kind()
	if mech == WeaponData.Mechanic.GUST:
		return _gust(holder, origin, dir, data, damage)
	var traces: Array[Array] = []
	var voltaic: Array[bool] = [GameManager.has_player_mutation("voltaic_veins") and holder._shot_counter % 4 == 0]
	var special_hits: Dictionary[EnemyBase, bool] = {}
	var flinches: Dictionary[EnemyBase, Array] = {}
	for ray: Vector3 in pellet_rays(dir, seed_val, spread, data.pellets):
		traces.append(_resolve_pellet(holder, item, data, mech, origin, dir, ray, damage, lucky, rewind_ms, voltaic, special_hits, flinches))
	_flush_flinches(holder, flinches)
	return traces

static func _resolve_pellet(holder: WeaponHolder, item: ItemInstance, data: WeaponData, mech: WeaponData.Mechanic, origin: Vector3, dir: Vector3, ray: Vector3, damage: float, lucky: bool, rewind_ms: int, voltaic: Array[bool], special_hits: Dictionary[EnemyBase, bool], flinches: Dictionary[EnemyBase, Array]) -> Array[Variant]:
	var passes: int = data.pierce + 1 + GameManager.extra_pierce()
	var hits: Array[Hit] = _cast_hits(holder, origin, ray, data.max_range, passes, rewind_ms)
	if mech == WeaponData.Mechanic.REEL:
		_find_submerged(holder, origin, ray, data.max_range, passes, hits)
	if mech == WeaponData.Mechanic.WASH:
		if _clear_hazards(holder, origin, ray, data.max_range, 0.94, true) > 0:
			holder.notify_effect("ACID CLEARED", BroadcastUI.CYAN, "acid_clear", 0.8)
		var ally: Hit = _teammate_ray(holder, origin, ray, data.max_range)
		if ally != null and (hits.is_empty() or origin.distance_to(ally.position) < origin.distance_to(hits[0].position)):
			repair(ally.collider as Node, 3.5)
			holder.notify_effect("ALLY SUIT +4%", BroadcastUI.CYAN, "wash_repair", 0.9)
			return [ally.position, 1]
	var terminal: Vector3 = origin + ray * data.max_range
	var impact: int = 0
	for hit: Hit in hits:
		if not is_instance_valid(hit.collider) or (hit.collider is EnemyBase and (hit.collider as EnemyBase).health <= 0.0):
			continue
		var dmg_ok: bool = is_damageable(hit.collider)
		if impact == 0:
			terminal = hit.position
			impact = 2 if dmg_ok else _surface_impact(hit.collider)
		if not dmg_ok:
			break
		_apply_hit(holder, hit, origin, ray, data, mech, damage, lucky, voltaic, special_hits, flinches)
	if mech == WeaponData.Mechanic.SUPPRESS:
		holder.loot.place("disruptor", terminal, dir, item.tier, holder.player)
		holder.notify_effect("EMP FIELD", COLOR_EMP, "emp", 0.6)
	return [terminal, impact]

static func _apply_hit(holder: WeaponHolder, hit: Hit, origin: Vector3, ray: Vector3, data: WeaponData, mech: WeaponData.Mechanic, damage: float, lucky: bool, voltaic: Array[bool], special_hits: Dictionary[EnemyBase, bool], flinches: Dictionary[EnemyBase, Array]) -> void:
	var target: Object = hit.collider
	var falloff: float = clampf(1.0 - 0.7 * maxf(origin.distance_to(hit.position) - data.max_range * 0.5, 0.0) / (data.max_range * 0.5), 0.3, 1.0)
	if mech == WeaponData.Mechanic.REEL and target is UndertowScript:
		var was_sub: bool = (target as UndertowScript)._submerged
		(target as UndertowScript).harpoon_surface()
		if was_sub: holder.notify_effect("SURFACED!", BroadcastUI.CYAN, "surfaced", 0.4)
	var lucky_hit: bool = lucky and not is_boss_target(target)
	var amount: float = 9999.0 if lucky_hit else damage * falloff
	if lucky_hit: holder.notify_effect("LUCKY KILL!", BroadcastUI.AMBER, "lucky", 0.3)
	if target is EnemyBase:
		var e: EnemyBase = target as EnemyBase
		var crit: bool = e.take_bullet(amount, hit.position, holder.player, hit.rewound_pos, data.critical_bonus)
		if not flinches.has(e) or (crit and not bool(flinches[e][2])):
			flinches[e] = [e.net_id, ray, crit]
		if e.health <= 0.0: return
		if data.knockback > 0.0 and _allows_impact(e, origin):
			e.knockback(Vector3(ray.x, 0.0, ray.z).normalized() * data.knockback * falloff / data.pellets)
		if not special_hits.has(e):
			special_hits[e] = true
			_hit_special(holder, e, hit.position, ray, origin, mech, damage)
		if voltaic[0]:
			voltaic[0] = false
			_chain(holder, e, hit.position, 18.0, 2, false)
	elif target is BossPartScript: (target as BossPartScript).take_bullet(amount, hit.position, holder.player)
	elif target is Player: (target as Player).take_damage(amount, holder.player)

static func _flush_flinches(holder: WeaponHolder, flinches: Dictionary[EnemyBase, Array]) -> void:
	var rows: Array[Array] = []
	for e: EnemyBase in flinches:
		if e.health > 0.0:
			rows.append(flinches[e])
			if not Net.dedicated: e.impact_reaction.emit(flinches[e][1] as Vector3, bool(flinches[e][2]))
	var spawner: Node = holder.get_tree().current_scene.get_node_or_null("Enemies")
	if Net.is_online() and spawner != null and not rows.is_empty():
		spawner.call("notify_impacts", rows)

static func _surface_impact(target: Object) -> int:
	var node: Node = target as Node
	while node != null and node != node.get_tree().current_scene:
		var l: String = str(node.name).to_lower()
		if "metal" in l or "container" in l or "vehicle" in l or "railing" in l:
			return 3
		node = node.get_parent()
	return 1

static func _allows_impact(enemy: EnemyBase, origin: Vector3) -> bool:
	return not (enemy is HailstoneScript) or not (enemy as HailstoneScript).blocks_impact(origin)

static func _cast_hits(holder: WeaponHolder, origin: Vector3, dir: Vector3, distance: float, passes: int, rewind_ms: int) -> Array[Hit]:
	var res: Array[Hit] = []
	var world: World3D = holder.get_world_3d()
	if rewind_ms > 0:
		for raw: Dictionary in LagComp.cast_rewound(world, holder.get_tree(), origin, dir, distance, holder.player, rewind_ms, passes):
			res.append(Hit.new(raw["collider"] as Object, raw["position"] as Vector3, raw["rewound_pos"] as Vector3))
		if res.is_empty():
			var wall := world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + dir * distance, 1))
			if not wall.is_empty(): res.append(Hit.new(wall["collider"] as Object, wall["position"] as Vector3))
		return res
	var exclude: Array[RID] = [holder.player.get_rid()]
	var end: Vector3 = origin + dir * distance
	for _i: int in passes:
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, end, 7, exclude)
		var hit := world.direct_space_state.intersect_ray(q)
		while not hit.is_empty() and ((hit["collider"] is Player and not is_damageable(hit["collider"] as Object)) or (hit["collider"] is EnemyBase and (hit["collider"] as EnemyBase).health <= 0.0)):
			exclude.append(hit["rid"] as RID); q.exclude = exclude; hit = world.direct_space_state.intersect_ray(q)
		if hit.is_empty(): break
		res.append(Hit.new(hit["collider"] as Object, hit["position"] as Vector3))
		if not is_damageable(hit["collider"] as Object): break
		exclude.append(hit["rid"] as RID)
	return res

static func _teammate_ray(holder: WeaponHolder, from: Vector3, dir: Vector3, length: float) -> Hit:
	var hit := holder.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * length, 3, [holder.player.get_rid()]))
	return Hit.new(hit["collider"] as Object, hit["position"] as Vector3) if not hit.is_empty() and hit["collider"] is Player and (hit["collider"] as Player).state == "ok" else null

static func _find_submerged(holder: WeaponHolder, origin: Vector3, ray: Vector3, length: float, passes: int, hits: Array[Hit]) -> void:
	const R := 1.15
	var world: World3D = holder.get_world_3d()
	var cover := world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + ray * length, 1))
	var limit: float = length if cover.is_empty() else minf(length, origin.distance_to(cover["position"] as Vector3) + (R if (cover["normal"] as Vector3).y > 0.65 else 0.0))
	var best: EnemyBase
	var point: Vector3 = Vector3.ZERO
	for node: Node in holder.get_tree().get_nodes_in_group("enemies"):
		var u: UndertowScript = node as UndertowScript
		if u == null or u.health <= 0.0 or not u._submerged: continue
		var at: Vector3 = u.global_position + Vector3.UP * 0.15
		var d: float = (at - origin).dot(ray)
		if d > 0.0 and d < limit and origin.distance_to(at) <= length and (origin + ray * d).distance_to(at) <= R and clear_path(world, origin, at):
			best = u; point = at; limit = d
	if best == null: return
	var idx: int = 0
	while idx < hits.size() and is_damageable(hits[idx].collider) and (hits[idx].position - origin).dot(ray) < limit:
		idx += 1
	hits.insert(idx, Hit.new(best, point))
	if hits.size() > passes: hits.resize(passes)

static func _hit_special(holder: WeaponHolder, enemy: EnemyBase, point: Vector3, ray: Vector3, origin: Vector3, mech: WeaponData.Mechanic, damage: float) -> void:
	match mech:
		WeaponData.Mechanic.PIN:
			if enemy.miniboss_wave == 0 and not enemy.is_in_group("boss") and not clear_path(holder.get_world_3d(), point, point + ray * 1.55):
				enemy.stagger(1.15); enemy.reveal(1.4); holder.notify_effect("WALL PIN!", BroadcastUI.AMBER, "pin", 0.9)
		WeaponData.Mechanic.WASH:
			enemy.weaken(1.2); enemy.reveal(1.5); holder.notify_effect("DRENCHED -35%", BroadcastUI.CYAN, "drench", 1.2)
		WeaponData.Mechanic.SALT:
			if _allows_impact(enemy, origin): enemy.stagger(0.52)
			if enemy is StaticScript: (enemy as StaticScript).salt_stun(); holder.notify_effect("SALT STUN!", BroadcastUI.AMBER, "salt", 0.7)
		WeaponData.Mechanic.ZAP:
			_chain(holder, enemy, point, damage * 0.72, 2, true)
		WeaponData.Mechanic.REEL:
			if not Net.dedicated: enemy.reveal(2.0)
			if not _allows_impact(enemy, origin): return
			enemy.stagger(1.05)
			var pull: Vector3 = Vector3(holder.player.global_position.x - enemy.global_position.x, 0.0, holder.player.global_position.z - enemy.global_position.z)
			var step: float = enemy.get_physics_process_delta_time() * 25.0
			var strength: float = minf(clampf(pull.length() * 2.4, 14.0, 28.0), sqrt(50.0 * maxf(pull.length() - 1.15, 0.0) + step * step) - step)
			enemy.knockback(pull.normalized() * strength - enemy._push)
			if strength > 0.0 and (enemy.is_on_floor() or is_zero_approx(enemy.velocity.y)): enemy.velocity.y = minf(3.7, strength * 0.5)
			holder.notify_effect("REELED!", BroadcastUI.CYAN, "reel", 0.5)
		WeaponData.Mechanic.NONE, WeaponData.Mechanic.HUNT, WeaponData.Mechanic.BURN, WeaponData.Mechanic.GUST, WeaponData.Mechanic.SUPPRESS, WeaponData.Mechanic.HEAL, WeaponData.Mechanic.PATCH, WeaponData.Mechanic.UMBRELLA, WeaponData.Mechanic.BLEACH_BOMB, WeaponData.Mechanic.BAIT_RADIO, WeaponData.Mechanic.SANDBAG, WeaponData.Mechanic.LIGHTNING_ROD:
			pass

static func _chain(holder: WeaponHolder, first: EnemyBase, point: Vector3, damage: float, hops: int, water: bool) -> void:
	var visited: Array[EnemyBase] = [first]
	var points: Array[Vector3] = [point]
	var bonus: int = 0
	var active: EnemyBase = first
	for hop: int in range(hops + (3 if water else 0)):
		if hop >= hops + bonus: break
		var wet: bool = water and _in_water(holder.get_tree(), active.global_position)
		var best: EnemyBase
		var reach: float = 12.0 if wet else 7.0
		for node: Node in holder.get_tree().get_nodes_in_group("enemies"):
			var e: EnemyBase = node as EnemyBase
			var at: Vector3 = e.global_position + Vector3.UP if e != null else Vector3.ZERO
			if e != null and not (e in visited) and e.health > 0.0 and point.distance_to(at) < reach and clear_path(holder.get_world_3d(), point, at):
				best = e; reach = point.distance_to(at)
		if best == null: break
		bonus = mini(3, bonus + (1 if wet else 0))
		visited.append(best); active = best; point = best.global_position + Vector3.UP; points.append(point)
		best.reveal(1.2)
		if _allows_impact(best, point): best.stagger(0.30)
		best.take_damage(damage * pow(0.84, hop), holder.player)
	if points.size() > 1:
		GameManager.broadcast_arc(points, COLOR_WET_CHAIN if water else COLOR_VOLTAIC)
		if water: holder.notify_effect(("WET CHAIN x%d!" if bonus > 0 else "CHAIN x%d") % points.size(), COLOR_WET_CHAIN if bonus > 0 else BroadcastUI.CYAN, "chain", 0.65)

static func _in_water(tree: SceneTree, point: Vector3) -> bool:
	for node: Node in tree.get_nodes_in_group("puddles"):
		var p: PuddleScript = node as PuddleScript
		if p != null and p.radius() > 0.20 and absf(point.y - p.global_position.y) <= 0.8 and Vector2(point.x - p.global_position.x, point.z - p.global_position.z).length() <= p.radius():
			return true
	return false

static func _gust(holder: WeaponHolder, from: Vector3, dir: Vector3, data: WeaponData, damage: float) -> Array[Array]:
	if _clear_hazards(holder, from, dir, data.max_range, 0.80, false) > 0:
		holder.notify_effect("CLOUD CLEARED", BroadcastUI.ACID, "gust_clear", 0.8)
	var traces: Array[Array] = []
	for node: Node in holder.get_tree().get_nodes_in_group("enemies"):
		var e: EnemyBase = node as EnemyBase
		var at: Vector3 = e.global_position + Vector3.UP
		if e.health > 0.0 and in_cone(holder.get_world_3d(), from, dir, at, data.max_range, 0.80):
			if e is ThunderheadScript: (e as ThunderheadScript).blunt_shockwave(); holder.notify_effect("SHOCK BLUNTED!", BroadcastUI.ACID, "gust_blunt", 0.8)
			if _allows_impact(e, from): e.stagger(0.45); e.knockback((at - from).normalized() * data.knockback)
			e.reveal(1.2); e.take_damage(damage, holder.player); traces.append([at, 2])
	return traces if not traces.is_empty() else [[from + dir * data.max_range, 0]]

static func _clear_hazards(holder: WeaponHolder, from: Vector3, dir: Vector3, length: float, cosine: float, acid_only: bool) -> int:
	var world: World3D = holder.get_world_3d()
	var cleared: int = 0
	for node: Node in holder.get_tree().get_nodes_in_group("spore_clouds"):
		var cloud: SporeCloudScript = node as SporeCloudScript
		if cloud == null or (acid_only and not cloud.acid) or cloud.is_queued_for_deletion(): continue
		for pos: Vector3 in cloud.lobe_world_positions():
			var t: Vector3 = pos + Vector3.UP * 0.25
			var along: float = clampf((t - from).dot(dir), 0.0, length)
			var c: Vector3 = from + dir * along
			if in_cone(world, from, dir, t, length, cosine) or (along > 0.0 and Vector2(c.x - t.x, c.z - t.z).length() <= cloud.radius + 0.45 and absf(c.y - t.y) <= 2.2 and clear_path(world, from, t)):
				GameManager.disperse_cloud(cloud); cleared += 1; break
	return cleared

static func _aim_profile(node: Node3D, allow_submerged: bool) -> AimProfile:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.is_queued_for_deletion(): return null
	if node is EnemyBase:
		var e: EnemyBase = node as EnemyBase
		if e.health <= 0.0 or e._dead: return null
		if e is UndertowScript and (e as UndertowScript)._submerged:
			var f: Vector3 = e.global_position + Vector3.UP * 0.15
			return AimProfile.new(f, f.y, f.y, 0.6) if allow_submerged else null
		if (e.collision_layer & 4) == 0: return null
		var cap_node: CollisionShape3D = e.get_node_or_null("CollisionShape3D") as CollisionShape3D
		var cap: CapsuleShape3D = cap_node.shape as CapsuleShape3D if cap_node != null else null
		var h: float = (cap.height if cap != null else 1.8) * absf(e.scale.y)
		var r: float = (cap.radius if cap != null else 0.4) * maxf(absf(e.scale.x), absf(e.scale.z))
		var th: bool = e.data != null and e.data.display_name.to_lower() == "thunderhead"
		return AimProfile.new(e.global_position + Vector3.UP * (h * (0.63 if th else 0.64)), e.global_position.y + h * (0.58 if th else 0.62), e.global_position.y + h * (0.68 if th else 0.86), r)
	if node is BossPartScript:
		var pt: BossPartScript = node as BossPartScript
		var boss: BossCumulusScript = pt.boss as BossCumulusScript
		if not pt.visible or (pt.collision_layer & 4) == 0 or boss == null or boss.dead or pt.index < 0 or pt.index >= boss.part_health.size() or boss.part_health[pt.index] <= 0.0 or (pt.index >= 3 and not boss.core_exposed()): return null
		var pr: float = (1.7 if pt.index < 3 else 2.2) * maxf(absf(pt.global_basis.get_scale().x), 0.1)
		return AimProfile.new(pt.global_position, pt.global_position.y - pr * 0.25, pt.global_position.y + pr * 0.25, pr)
	if node is Player and (node as Player).state == "turned" and ((node as Player).collision_layer & 4) != 0 and (node as Player).health > 0.0:
		return AimProfile.new(node.global_position + Vector3.UP * 1.15, node.global_position.y + 1.10, node.global_position.y + 1.55, 0.4)
	return null

static func find_aim_assist_target(holder: WeaponHolder, origin: Vector3, forward: Vector3, max_cone_deg: float, allow_submerged: bool = false) -> Dictionary[String, Variant]:
	var data: WeaponData = holder.selected_weapon() if holder != null and holder.is_inside_tree() and is_instance_valid(holder.player) and holder.active_pouch.is_empty() and holder.player.state == "ok" else null
	var fwd: Vector3 = forward.normalized()
	if data == null or fwd.length_squared() < 0.5 or not (data.kind in [WeaponData.Kind.HITSCAN, WeaponData.Kind.ROCKET, WeaponData.Kind.FLARE]): return {}
	var max_range: float = data.max_range if data.kind == WeaponData.Kind.HITSCAN else 38.0
	var world: World3D = holder.get_world_3d()
	var best: Dictionary[String, Variant] = {}
	var best_score: float = INF
	for grp: String in ["enemies", "boss_parts", "players"]:
		for item: Node in holder.get_tree().get_nodes_in_group(grp):
			var cand: Node3D = item as Node3D
			var prof: AimProfile = _aim_profile(cand, allow_submerged) if cand != null and cand != holder.player else null
			if prof == null: continue
			var along: float = (prof.chest - origin).dot(fwd)
			var shot: Vector3 = Vector3(prof.chest.x, clampf(origin.y + fwd.y * along, prof.min_y, prof.max_y), prof.chest.z)
			var dist: float = origin.distance_to(shot)
			if along <= 0.35 or along > max_range or dist <= 0.35 or dist > max_range: continue
			var theta: float = acos(clampf(fwd.dot((shot - origin) / dist), -1.0, 1.0))
			var body: float = atan2(prof.radius * 0.75, maxf(dist, 0.5))
			var cone: float = minf(deg_to_rad(max_cone_deg) + body, deg_to_rad(max_cone_deg * 1.65))
			var score: float = theta / maxf(cone, 0.0001) + 0.15 * (dist / maxf(max_range, 1.0))
			if theta <= cone and score < best_score and (world == null or clear_path(world, origin, shot)):
				best_score = score
				best = {"target": cand, "chest_point": prof.chest, "shot_point": shot, "distance": dist, "angle": theta, "cone": cone, "body_angle": body, "weight": 1.0 - clampf(theta / maxf(cone, 0.0001), 0.0, 1.0)}
	return best

static func play_fx(parent: Node, id: String, muzzle: Vector3, traces: Array[Array], local: bool, muzzle_fx: bool = true, muzzle_model: Node3D = null) -> void:
	var data: WeaponData = ItemCatalog.definition(id).weapon
	if muzzle_fx and not data.shot_sound.is_empty():
		if local: Sound.play(data.shot_sound, -2.5)
		else: Sound.play_at(data.shot_sound, muzzle, -4.5)
	if data.kind != WeaponData.Kind.HITSCAN: return
	var mech: WeaponData.Mechanic = data.mechanic_kind()
	if muzzle_fx:
		CombatFX.muzzle(muzzle, _fx_aim(parent, muzzle, traces, false, 0.0), data.tracer_color, MUZZLE_STYLES[mech] if MUZZLE_STYLES.has(mech) else ("shotgun" if data.pellets > 1 else "gun"), local)
	match mech:
		WeaponData.Mechanic.REEL:
			if not traces.is_empty():
				ShotFX.harpoon_shot(parent, muzzle, traces[0][0] as Vector3, data.tracer_color, int(traces[0][1]) == 2, muzzle_model, _harpoon_contact.bind(parent, muzzle, int(traces[0][1])))
		WeaponData.Mechanic.GUST: _cone_fx(parent, muzzle, traces, local, muzzle_fx, data, false)
		WeaponData.Mechanic.WASH: _cone_fx(parent, muzzle, traces, local, muzzle_fx, data, true)
		WeaponData.Mechanic.ZAP, WeaponData.Mechanic.SUPPRESS: _play_trace_fx(parent, muzzle, traces, data, mech, true)
		WeaponData.Mechanic.NONE, WeaponData.Mechanic.PIN, WeaponData.Mechanic.HUNT, WeaponData.Mechanic.SALT, WeaponData.Mechanic.BURN, WeaponData.Mechanic.HEAL, WeaponData.Mechanic.PATCH, WeaponData.Mechanic.UMBRELLA, WeaponData.Mechanic.BLEACH_BOMB, WeaponData.Mechanic.BAIT_RADIO, WeaponData.Mechanic.SANDBAG, WeaponData.Mechanic.LIGHTNING_ROD:
			_play_trace_fx(parent, muzzle, traces, data, mech, false)

static func _play_trace_fx(parent: Node, muzzle: Vector3, traces: Array[Array], data: WeaponData, mech: WeaponData.Mechanic, stream: bool) -> void:
	var surface: int = 0; var contact_at: Vector3 = Vector3.ZERO; var sum: Vector3 = Vector3.ZERO; var hits: int = 0
	for i: int in traces.size():
		var end: Vector3 = traces[i][0] as Vector3; var imp: int = int(traces[i][1])
		if not OS.has_feature("web") or i < 3:
			if stream: ShotFX.beam(parent, muzzle, end, data.tracer_color, 0.06)
			else: CombatFX.tracer(muzzle, end, data.tracer_color, mech == WeaponData.Mechanic.HUNT)
			if imp == 2:
				if stream: CombatFX.puff(end, Color(data.tracer_color, 0.6), 0.08, 0.2)
				else: _flesh_fx(parent, muzzle, end, data.pellets == 1 and mech in [WeaponData.Mechanic.HUNT, WeaponData.Mechanic.SALT], i >= 3)
			elif imp > 0 and not stream: CombatFX.impact(end, muzzle, imp, i >= 3)
			elif mech == WeaponData.Mechanic.ZAP and imp == 3: CombatFX.sparks(end, (muzzle - end).normalized(), 3, data.tracer_color)
		if surface == 0 and imp in [1, 3]: surface = imp; contact_at = end
		if imp == 2: hits += 1; sum += end
	if hits > 0 and not stream: Sound.play_at("hit_flesh", sum / hits, -18.0 + minf(6.0, 2.0 * (hits - 1)))
	elif surface != 0 and not stream: Sound.play_at("reel_tick" if surface == 3 else "step_1", contact_at, -23.0, 1.25)

static func _cone_fx(parent: Node, muzzle: Vector3, traces: Array[Array], local: bool, fresh: bool, data: WeaponData, is_wash: bool) -> void:
	if fresh:
		var axis: Vector3 = _fx_aim(parent, muzzle, traces, local, data.max_range)
		if is_wash: CombatFX.wash(muzzle, axis, data.max_range, data.tracer_color, local)
		else: CombatFX.gust(muzzle, axis, data.max_range, data.tracer_color, local)
	for i: int in mini(traces.size(), 3 if OS.has_feature("web") else traces.size()):
		if int(traces[i][1]) == 2:
			if is_wash: CombatFX.wash_hit(traces[i][0] as Vector3, muzzle)
			else: CombatFX.gust_hit(traces[i][0] as Vector3, muzzle)

static func _fx_aim(parent: Node, muzzle: Vector3, traces: Array[Array], prefer_cam: bool, reach: float) -> Vector3:
	var cam: Camera3D = parent.get_viewport().get_camera_3d() if parent != null and parent.is_inside_tree() else null
	if prefer_cam and cam != null:
		var aim: Vector3 = cam.global_position - cam.global_basis.z * reach - muzzle
		if aim.length_squared() > 0.01: return aim.normalized()
	if not traces.is_empty():
		var sum: Vector3 = Vector3.ZERO
		for trace: Array in traces:
			var off: Vector3 = (trace[0] as Vector3) - muzzle
			if off.length_squared() > 0.01: sum += off.normalized()
		if sum.length_squared() > 0.0001: return sum.normalized()
	return -cam.global_basis.z if cam != null else Vector3.FORWARD

static func _harpoon_contact(at: Vector3, parent: Node, muzzle: Vector3, impact: int) -> void:
	match impact:
		1: CombatFX.impact(at, muzzle, 1); Sound.play_at("step_1", at, -18.0, 0.78)
		2: _flesh_fx(parent, muzzle, at, true); Sound.play_at("hit_flesh", at, -12.0, 0.82)
		3: CombatFX.impact(at, muzzle, 3); Sound.play_at("reel_tick", at, -14.0, 1.35)

static func _flesh_fx(parent: Node, muzzle: Vector3, at: Vector3, heavy: bool, small: bool = false) -> void:
	var kind: String = "acid"
	if parent != null and parent.is_inside_tree():
		var best: Node3D; var best_d: float = 1.4
		for grp: String in ["enemies", "boss_parts"]:
			for node: Node in parent.get_tree().get_nodes_in_group(grp):
				var b: Node3D = node as Node3D
				if b == null or b.is_queued_for_deletion(): continue
				var off: Vector3 = at - b.global_position
				var d: float = Vector2(off.x, off.z).length() + maxf(0.0, -off.y - 0.2) + maxf(0.0, off.y - 3.0)
				if d < best_d: best_d = d; best = b
		if best is EnemyBase:
			(best as EnemyBase).hit_flash()
			if (best as EnemyBase).data != null: kind = CombatFX.ichor_kind(str((best as EnemyBase).data.display_name))
		elif best is BossPartScript: (best as BossPartScript).hit_flash()
	if small: CombatFX.puff(at, Color(CombatFX.ICHOR[kind][1], 0.9), 0.07, 0.2)
	else: CombatFX.flesh_hit(at, at - muzzle, kind, heavy)
