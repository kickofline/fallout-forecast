extends Node3D
## Host-only scavenging caches. Each district has ten sites with the same mix.
## The hints are local to the level and get checked against the live map.

const KINDS := ["med_tin", "suit_patch", "ammo_box", "decon", "med_tin",
	"ammo_box", "suit_patch", "decon", "med_tin", "ammo_box"]
const SITES := {
	"pinecrest": [
		Vector3(-12, 0, 6.5), # Main Street storefronts
		Vector3(-27, 0, -5), # West bus stop
		Vector3(4, 0, 42), # South parking lot
		Vector3(-14, 0, 8.3), # Laundromat approach
		Vector3(-54.5, 0, 26), # Town square gazebo
		Vector3(46, 0, 34), # East parking lot
		Vector3(-44, 0, -24), # Park pavilion
		Vector3(44.5, 0, 22), # Gas canopy approach
		Vector3(6, 0, -44), # Residential cul-de-sac
		Vector3(44, 0, -5), # East bus stop
	],
	"harbor": [
		Vector3(-33.5, 0, 6), # Harbor Patrol approach
		Vector3(36, 0, -19), # Loading yard
		Vector3(-27, 0, -35), # Cannery apron
		Vector3(-12, 0, 24), # Fish Exchange approach
		Vector3(-29, 0, 20), # Rescue Bay approach
		Vector3(49, 0, 13), # Bait and Tackle yard
		Vector3(44, 0, 46), # Customs yard
		Vector3(-38, 0, -24), # Ice House approach
		Vector3(20, 0, 35), # Ice Market approach
		Vector3(-47, 0, 42), # Net Loft approach
	],
	"maple_hollow": [
		Vector3(6, 0, 31.5), # Trailhead junction
		Vector3(-5, 0, -4), # Tower clearing
		Vector3(-8, 0, 34), # Ranger access road
		Vector3(-18, 0, -30), # Campground edge
		Vector3(19, 0, -24), # Chapel lot
		Vector3(-12, 0, -36), # Campground road
		Vector3(22, 0, -30), # Chapel path
		Vector3(32, 0, -32), # Chapel decon approach
		Vector3(-16, 0, 36.5), # Ranger station approach
		Vector3(10, 0, -10), # Central trail
	],
}
const REFILL_PER_WAVE := 2
const GROUND_GAP := 0.015

var _loot: RunLoot
var _level: Node3D
var _sites: Array
var _spawned: Array[int] = []
var _cursor := 0
var _wave := 1
var _pending := KINDS.size()
var _nav_wait := 0.0
var _clearance := PhysicsShapeQueryParameters3D.new()


func setup(loot: RunLoot, level: Node3D, district: String) -> void:
	_loot = loot
	_level = level
	_sites = SITES.get(district, [])
	_spawned.resize(_sites.size())
	_spawned.fill(0)
	var box := BoxShape3D.new()
	box.size = Vector3(1.3, 1.5, 1.3)
	_clearance.shape = box
	_clearance.collision_mask = 1


func _ready() -> void:
	WeatherManager.phase_changed.connect(_on_phase_changed)


func _on_phase_changed(phase: int, wave: int) -> void:
	if phase == WeatherManager.Phase.CALM and wave > _wave:
		_wave = wave
		_pending = REFILL_PER_WAVE
		_nav_wait = 0.0
		set_physics_process(true)


func _physics_process(delta: float) -> void:
	set_physics_process(false)
	if not Net.is_host() or not GameManager.run_active or GameManager.finished or _sites.is_empty():
		return
	var map := get_world_3d().navigation_map
	var origins := PackedVector3Array()
	for marker: Node3D in get_tree().get_nodes_in_group("player_spawn"):
		var at := marker.global_position
		if NavigationServer3D.map_get_closest_point_owner(map, at).is_valid():
			origins.append(NavigationServer3D.map_get_closest_point(map, at))
	if origins.is_empty():
		# The first map iteration can be empty while the regions synchronize.
		_nav_wait += delta
		set_physics_process(_nav_wait < 5.0)
		return
	_nav_wait = 0.0
	var fixtures: Array[Node] = get_tree().get_nodes_in_group("crates")
	fixtures.append_array(get_tree().get_nodes_in_group("decon_shower"))
	var space := get_world_3d().direct_space_state
	var start := _cursor
	for offset in _sites.size():
		if _pending == 0:
			break
		var site := (start + offset) % _sites.size()
		if _loot.pickups.has(_spawned[site]):
			continue
		var at := _find_spot(_level.to_global(_sites[site]), map, origins, space, fixtures)
		if not at.is_finite():
			continue
		var kind: String = KINDS[site]
		if kind in ["decon", "ammo_box"]:
			_spawned[site] = _loot.spawn_pickup(null, at, kind)
		else:
			_spawned[site] = _loot.spawn_item(kind, at)
		_pending -= 1
		_cursor = (site + 1) % _sites.size()


func _find_spot(hint: Vector3, map: RID, origins: PackedVector3Array,
		space: PhysicsDirectSpaceState3D, fixtures: Array[Node]) -> Vector3:
	var best := _snap_to_floor(hint, map, space, fixtures)
	if best.is_finite() and _has_route(map, origins, best):
		return best + Vector3.UP * GROUND_GAP
	# Keep alternatives near their landmark when the exact hint is obstructed.
	for radius: float in [1.3, 2.6, 4.0]:
		for step in 8:
			var offset := Vector3.FORWARD.rotated(Vector3.UP, step * TAU / 8.0) * radius
			best = _snap_to_floor(hint + offset, map, space, fixtures)
			if best.is_finite() and _has_route(map, origins, best):
				return best + Vector3.UP * GROUND_GAP
	return Vector3.INF


func _snap_to_floor(hint: Vector3, map: RID, space: PhysicsDirectSpaceState3D,
		fixtures: Array[Node]) -> Vector3:
	var nav := NavigationServer3D.map_get_closest_point(map, hint)
	if nav.distance_to(hint) > 1.4:
		return Vector3.INF
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		nav + Vector3.UP * 0.35, nav - Vector3.UP, 1))
	if hit.is_empty() or (hit.normal as Vector3).y < 0.94:
		return Vector3.INF
	var floor_at: Vector3 = hit.position
	for fixture: Node3D in fixtures:
		if floor_at.distance_squared_to(fixture.global_position) < 3.2 * 3.2:
			return Vector3.INF
	for record: Dictionary in _loot.pickups.values():
		if floor_at.distance_squared_to(record.node.global_position) < 1.3 * 1.3:
			return Vector3.INF
	_clearance.transform.origin = floor_at + Vector3.UP * 0.88
	if not space.intersect_shape(_clearance, 1).is_empty():
		return Vector3.INF
	# A center ray alone can land a crate on the edge of a curb or platform.
	for offset: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var edge := floor_at + offset * 0.35
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(
				edge + Vector3.UP * 0.10, edge - Vector3.UP * 0.10, 1)).is_empty():
			return Vector3.INF
	return floor_at


func _has_route(map: RID, origins: PackedVector3Array, floor_at: Vector3) -> bool:
	var nav := NavigationServer3D.map_get_closest_point(map, floor_at)
	if nav.distance_to(floor_at) > 0.75:
		return false
	for origin: Vector3 in origins:
		var route := NavigationServer3D.map_get_path(map, origin, nav, true)
		if not route.is_empty() and route[-1].distance_to(nav) <= 0.2:
			return true
	return false
