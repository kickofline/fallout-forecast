extends "res://tools/levels/level_builder.gd"
## Harbor Point. North is the cannery railhead, south is the outer wharf.
## The district edge is a separate scene (props/borders/harbor/), rebuilt
## alone with `-- --border-only` or as part of a full build.

const PERIMETER := "res://props/borders/harbor/harbor_perimeter.tscn"
const CHAIN_LINK := "res://props/borders/harbor/chain_link.png"
## Inner face of every boundary wall. The navmesh and slipways end here.
const EDGE := 63.75

var kenney_meshes := {}

func build() -> void:
	district = "harbor"
	var args := OS.get_cmdline_user_args()
	if "--border-only" in args:
		build_perimeter()
		print("harbor: rebuilt perimeter only")
		quit()
		return
	if "--props" in args or "--props-only" in args:
		container("freight_box", false)
		container("through_container", true)
		gantry()
		beacon()
		trawler()
		if "--props-only" in args:
			print("harbor: rebuilt prop scenes only")
			quit()
			return
	else:
		for id: String in ["freight_box", "through_container", "hammerhead_crane", "harbor_light", "shrimp_boat"]:
			props[id] = load("res://props/harbor/%s.tscn" % id)
	build_perimeter()
	begin_map("HarborPoint",true)
	waterfront()
	canneries()
	freight_yard()
	signal_walk()
	covered_hall("HarborPatrol", Vector3(-38, 0, 4.4), Vector2(10, 8), "#3c91a0", "HARBOR PATROL")
	outer_wharf()
	bait_shop()
	port_authority()
	coastal_pines()
	edge_yards()
	harbor_cover()
	markers()
	add(geometry, (load(PERIMETER) as PackedScene).instantiate(), "HarborPerimeter")
	bake_map()


func container(id: String, open: bool) -> void:
	start_scene(id.to_pascal_case())
	var skin := surface("#64a79f" if open else "#cc7152","quay_steel",0.35)
	var frame := paint("#344d52" if open else "#784439")
	for x: float in [-2,2]:
		box(Vector3(x,1.65,0),Vector3(0.14,3.3,10),skin)
		for i in 16:
			box(Vector3(x*1.04,1.65,-4.65+i*0.62),Vector3(0.09,3.12,0.10),frame,false)
		for y: float in [0.12,3.18]:
			box(Vector3(x,y,0),Vector3(0.25,0.22,10.1),frame,false)
	box(Vector3(0,3.28,0),Vector3(4,0.16,10),skin)
	for end: float in [-4.96,4.96]:
		if open:
			box(Vector3(0,3.1,end),Vector3(4,0.26,0.18),frame,false)
		else:
			box(Vector3(0,1.65,end),Vector3(4,3.3,0.18),skin)
			for x: float in [-1.25,-0.23,0.23,1.25]:
				box(Vector3(x,1.6,end*1.026),Vector3(0.07,2.9,0.08),paint("#d7c5a0"),false)
	if open:
		shelter("DryPassage",Vector3(0,1.57,0),Vector3(3.86,3.14,9.96))
		# Interior ceiling bulkhead cage lamps illuminating the dry container passage.
		for z: float in [-3.2, 0.0, 3.2]:
			box(Vector3(0, 3.12, z), Vector3(0.46, 0.14, 0.46), frame, false)
			box(Vector3(0, 3.04, z), Vector3(0.34, 0.12, 0.34), lit("#ffde98"), false)
	else:
		collider(Vector3(0,1.65,0),Vector3(3.9,3.3,9.9))
	# Heavy ISO corner castings and roof tie-down ribs (visual only).
	for cx: float in [-2.02, 2.02]:
		for cy: float in [0.14, 3.22]:
			for cz: float in [-4.98, 4.98]:
				box(Vector3(cx, cy, cz), Vector3(0.32, 0.28, 0.32), paint("#25363c"), false)
	for i in 7:
		box(Vector3(0, 3.38, -3.9 + i * 1.3), Vector3(3.86, 0.07, 0.12), frame, false)
	# Hazmat cargo placard diamond on both long flanks.
	for sx: float in [-2.11, 2.11]:
		box(Vector3(sx, 1.55, 2.65), Vector3(0.05, 0.56, 0.56), paint("#f2c244"), false, Vector3(45, 0, 0))
		box(Vector3(sx * 1.01, 1.55, 2.65), Vector3(0.04, 0.26, 0.26), paint("#222b30"), false, Vector3(45, 0, 0))
	label("H P L   /   87",Vector3(2.14,2.45,0),0.42,"#ffe3b0",90)
	finish_prop(id)


func gantry() -> void:
	start_scene("HammerheadCrane")
	var enamel := surface("#e4a04f","siding")
	var dark := paint("#524b4a")
	var trim := paint("#ffdf98")
	var hazard := paint("#f0b83a")
	# Flush base pad: the leg cage is a walk-in, four-way shelter, not a ledge.
	tube(Vector3(0,0.05,0),2.6,0.1,dark,1)
	for x: float in [-1.35,1.35]:
		for z: float in [-1.35,1.35]:
			beam(Vector3(x,0,z),Vector3(x,15,z),0.38,enamel,true)
		for i in 4:
			var y := 1+i*3.4
			var side := 1.35 if i%2 == 0 else -1.35
			beam(Vector3(x,y,side), Vector3(x,y+3.4,-side),0.22,enamel)
			beam(Vector3(side,y,x),Vector3(-side,y+3.4,x),0.22,enamel)
	box(Vector3(0,14.8,0),Vector3(4.8,0.55,4.8),dark)
	shelter("CraneBase",Vector3(0,6.9,0),Vector3(4.7,13.8,4.7))
	box(Vector3(-2.8,15.8,0),Vector3(3,2,3.2),enamel)
	# Lit operator cab glazing + mullions + under-cab work floodlight.
	box(Vector3(-2.8,16.1,1.62),Vector3(2.48,0.86,0.08),lit("#9be0d4"),false)
	box(Vector3(-2.8,16.1,-1.62),Vector3(2.48,0.86,0.08),lit("#9be0d4"),false)
	for mx: float in [-3.5, -2.8, -2.1]:
		box(Vector3(mx,16.1,1.67),Vector3(0.08,0.90,0.06),dark,false)
	box(Vector3(-2.8,14.62,1.25),Vector3(1.1,0.22,0.34),dark,false)
	box(Vector3(-2.8,14.48,1.25),Vector3(0.86,0.10,0.22),lit("#ffe2a0"),false)
	for z: float in [-0.9,0.9]:
		for y: float in [16.7,18.5]:
			box(Vector3(4.4,y,z),Vector3(23,0.3,0.24),enamel,false)
		for i in 10:
			beam(Vector3(-7+i*2.3,16.7 if i%2==0 else 18.5,z),Vector3(-4.7+i*2.3,18.5 if i%2==0 else 16.7,z),0.22,trim)
	box(Vector3(-6,17.2,0),Vector3(3,2.5,2.8),dark,false)
	# Hazard stripe band on counterweight + aviation warning beacons on peak and boom tip.
	box(Vector3(-6,16.3,0),Vector3(3.12,0.32,2.92),hazard,false)
	tube(Vector3(-6,19.2,0),0.10,1.6,dark)
	tube(Vector3(-6,20.1,0),0.24,0.32,lit("#ff5454"))
	tube(Vector3(15.6,18.9,0),0.22,0.30,lit("#ff5454"))
	for x: float in [12.8,13.3]:
		beam(Vector3(x,17,0),Vector3(x,6.6,0),0.08,dark)
	box(Vector3(13.05,6.5,0),Vector3(1.1,0.65,0.62),enamel,false)
	box(Vector3(13.05,6.5,0),Vector3(1.16,0.20,0.68),dark,false)
	beam(Vector3(13,6.4,0),Vector3(13.35,5.6,0),0.15,dark)
	beam(Vector3(13.35,5.6,0),Vector3(13.7,6,0),0.15,dark)
	finish_prop("hammerhead_crane")


func beacon() -> void:
	start_scene("HarborLight")
	var bone := surface("#fff0da","siding",0.32)
	var red := surface("#c25b50","siding",0.32)
	var iron := paint("#324955")
	var stone := surface("#7c878a","sidewalk",0.35)
	# Heavy stone foundation plinth ring.
	tube(Vector3(0,0.35,0),3.48,0.70,stone,0.94)
	for i in 5:
		var r := 3.15-i*0.28
		tube(Vector3(0,i*3.3+1.65,0),r,3.3,bone if i%2==0 else red,(r-0.28)/r)
	# A compact polygonal tower has no accessible interior.
	collider(Vector3(0,8,0),Vector3(5.7,16,5.7),Vector3.ZERO,true)
	# Stairwell windows climbing the tower shaft with warm interior glow.
	for step in [[5.4, 0.3, 2.75], [9.2, 2.1, 2.45], [13.0, 4.0, 2.18]]:
		var wy: float = step[0]
		var ang: float = step[1]
		var wr: float = step[2]
		var pos := Vector3(sin(ang) * wr, wy, cos(ang) * wr)
		var yaw := rad_to_deg(ang)
		box(pos, Vector3(0.68, 1.08, 0.22), iron, false, Vector3(0, yaw, 0))
		box(pos + Vector3(sin(ang) * 0.08, 0, cos(ang) * 0.08), Vector3(0.46, 0.82, 0.12), lit("#ffd88a"), false, Vector3(0, yaw, 0))
	tube(Vector3(0,16.55,0),2.7,0.45,iron)
	for i in 8:
		var a := TAU*i/8.0
		var p := Vector3(cos(a)*2.45,17.15,sin(a)*2.45)
		var q := Vector3(cos(a+TAU/8)*2.45,17.15,sin(a+TAU/8)*2.45)
		beam(p-Vector3.UP*0.55,p+Vector3.UP*0.4,0.09,iron)
		beam(p+Vector3.UP*0.4,q+Vector3.UP*0.4,0.09,iron)
	tube(Vector3(0,18.1,0),1.46,2.8,lit("#ffdf8e"))
	for i in 8:
		var a := TAU*i/8.0
		box(Vector3(cos(a)*1.47,18.1,sin(a)*1.47),Vector3(0.15,2.8,0.15),iron,false)
	tube(Vector3(0,20.15,0),2.1,1.55,iron,0)
	tube(Vector3(0,21.23,0),0.09,0.8,iron)
	tube(Vector3(0,21.72,0),0.22,0.28,lit("#ff5850"))
	# Doorway frame, transom hood, and warm entry bulkhead lamp.
	box(Vector3(0,1.3,3),Vector3(1.25,2.6,0.34),iron,false)
	box(Vector3(0,2.78,3.12),Vector3(1.58,0.22,0.52),iron,false)
	box(Vector3(0,2.52,3.26),Vector3(0.32,0.24,0.22),lit("#ffd685"),false)
	finish_prop("harbor_light")


func trawler() -> void:
	start_scene("ShrimpBoat")
	var hull := paint("#376c71")
	var dark := paint("#243942")
	var crate_wood := surface("#b88055","wood",0.5)
	var net_col := paint("#4f6b5d")
	# Tapered bow and transom, cream rubbing strake and a raised wheelhouse.
	box(Vector3(0,0,0),Vector3(3.8,1.25,7),hull)
	# Dark hull waterline stripe & fender tires along both flanks.
	box(Vector3(0,-0.32,0),Vector3(3.86,0.24,7.04),dark,false)
	for side_x: float in [-1.96, 1.96]:
		for fz: float in [-2.1, 0.2, 2.3]:
			tube(Vector3(side_x, 0.28, fz), 0.24, 0.16, dark, 1.0, false, Vector3(0, 0, 90))
	for i in 4:
		var w := 3.8-i*0.8
		box(Vector3(0,0,3.5+i*0.58),Vector3(w,1.2,0.75),hull)
		box(Vector3(0,0.63,3.5+i*0.58),Vector3(w,0.12,0.75),paint("#f5d8a2"),false)
	box(Vector3(0,0.67,0),Vector3(3.91,0.17,7.2),surface("#ffecd2","wood"))
	box(Vector3(0,1.45,0.85),Vector3(2.8,1.6,2.6),paint("#f5dcaf"))
	# Warm glowing wheelhouse windows with dark mullions.
	box(Vector3(0,1.85,2.17),Vector3(2.4,0.53,0.06),lit("#ffd488"),false)
	for mx: float in [-0.75, 0.0, 0.75]:
		box(Vector3(mx,1.85,2.21),Vector3(0.07,0.56,0.05),hull,false)
	for x: float in [-1.41,1.41]:
		box(Vector3(x,1.85,0.85),Vector3(0.06,0.52,2.1),lit("#f5c278"),false)
		box(Vector3(x * 1.02,1.85,0.85),Vector3(0.04,0.55,0.08),hull,false)
	box(Vector3(0,2.32,0.85),Vector3(3.2,0.18,3),paint("#c06848"),false)
	# Port (red) and starboard (green) navigation running lights + cabin exhaust stack.
	box(Vector3(-1.46,2.48,1.95),Vector3(0.18,0.16,0.22),lit("#ff4444"),false)
	box(Vector3(1.46,2.48,1.95),Vector3(0.18,0.16,0.22),lit("#44ee78"),false)
	tube(Vector3(-0.75,2.92,0.05),0.14,1.15,dark)
	# Orange life preserver ring mounted on cabin flank.
	tube(Vector3(1.48,1.25,0.35),0.34,0.10,paint("#e86238"),1.0,false,Vector3(0,0,90))
	tube(Vector3(1.51,1.25,0.35),0.16,0.11,paint("#f5dcaf"),1.0,false,Vector3(0,0,90))
	# Aft deck cargo: stacked fish crates + bundled trawl net + drum.
	box(Vector3(-0.95,1.05,-2.1),Vector3(1.05,0.62,0.82),crate_wood,false)
	box(Vector3(-0.92,1.55,-2.05),Vector3(0.88,0.46,0.72),crate_wood,false,Vector3(0,14,0))
	box(Vector3(0.95,1.02,-2.25),Vector3(1.25,0.55,1.35),net_col,false,Vector3(6,-18,4))
	tube(Vector3(0.85,1.08,-0.95),0.28,0.72,paint("#3a6d85"))
	# Mast, radar crossbar, outrigger booms, and top anchor beacon.
	beam(Vector3(0,0.74,-1.1),Vector3(0,5.3,-1.1),0.17,hull,true)
	box(Vector3(0,4.55,-1.1),Vector3(1.55,0.10,0.12),dark,false)
	tube(Vector3(0,5.42,-1.1),0.16,0.24,lit("#ffebaa"))
	for x: float in [-1.65,1.65]:
		beam(Vector3(0,4.9,-1.1),Vector3(x,2.9,-2.8),0.10,paint("#d6b37f"))
	finish_prop("shrimp_boat")


func waterfront() -> void:
	section("TidalBasin")
	var asphalt := surface("#92a8a4", "asphalt")
	var concrete := surface("#aac2b6", "sidewalk")
	box(Vector3(0, -0.95, -26), Vector3(128, 1.9, 76), asphalt)
	box(Vector3(20, -0.95, 48.5), Vector3(88, 1.9, 31), concrete)
	# The basin is walkable below the tide. Solid quay skirts close cavities
	# below the decks, and the marked slipways meet the bed without a lip.
	box(Vector3(0, -2.15, 38), Vector3(128, 0.62, 52), concrete)
	var tide_mat := ShaderMaterial.new()
	tide_mat.shader = load("res://props/harbor/tide.gdshader")
	tide_mat.set_shader_parameter("ripple_pattern", load("res://assets/textures/harbor_tide.png"))
	box(Vector3(0, -1.44, 38), Vector3(128, 0.04, 52), tide_mat, false)
	var tide := add(part, Area3D.new(), "StandingWater") as Area3D
	tide.collision_layer = 16
	tide.collision_mask = 0
	tide.monitoring = false
	var wet := BoxShape3D.new()
	wet.size = Vector3(128, 0.70, 52)
	var hit := add(tide, CollisionShape3D.new(), "Waterline") as CollisionShape3D
	hit.shape = wet
	hit.position = Vector3(0, -1.70, 38)

	for x: float in [-60, -24, 23, 41, 62.5]:
		slipway(Vector3(x, -1.85, 20), Vector3(x, 0, 11.75), "QUAY EXIT")
	for x: float in [-13, 23, 57]:
		slipway(Vector3(x, -1.85, 25), Vector3(x, 0, 33.25), "WHARF EXIT")

	var deck := surface("#dcc496", "wood", 0.45)
	deckway("WestPier", Vector3(-52, 0, 34.5), Vector2(6.5, 45.5), deck)
	deckway("RescuePier", Vector3(-34, 0, 22), Vector2(6, 20.5), deck)
	deckway("WestSeawall", Vector3(-37, 0, 53), Vector2(30.8, 5.5), deck)
	slipway(Vector3(-46.5, -1.85, 42), Vector3(-46.5, 0, 50.4), "PIER EXIT")
	slipway(Vector3(-62.25, -1.85, 41), Vector3(-55.18, 0, 41), "PIER EXIT")
	# Evacuation gangway: closes the West Pier / Rescue Pier loop so neither
	# pier ends in a stub. Its skirt seals the pool north of it, so that pool
	# gets its own exit ramp onto the gangway.
	deckway("EvacGangway", Vector3(-42.875, 0, 29.0), Vector2(11.95, 2.8), deck)
	gangway_rails(Vector3(-48.75, 0, 29.0), Vector3(-37.0, 0, 29.0), 1.4)
	slipway(Vector3(-42.9, -1.85, 19.8), Vector3(-42.9, 0, 27.6), "PIER EXIT")
	section("Moorings")
	prop("shrimp_boat", Vector3(-46.5, -1.05, 37.2), 174)
	prop("shrimp_boat", Vector3(-61.5, -1.05, 29), 6)
	prop("shrimp_boat", Vector3(33, -1.05, 20), 93)
	box(Vector3(0, -2.7, 55), Vector3(1200, 0.12, 1000), tide_mat, false)
	for i in 12:
		box(Vector3(-135 + i * 22, -1, 114 + sin(i * 1.7) * 4), Vector3(22, 2.5, 4), paint("#536f7b"), false)


## Surface collision is a filled convex wedge and the visible slab follows its
## top edge. Ends can overlap the adjoining flat slab slightly for a flush join.
func ramp(low: Vector3, high: Vector3, width: float, mat: Material, base_y: float) -> void:
	var rise := high - low
	var side := Vector3(rise.z, 0, -rise.x).normalized() * width * 0.5
	var slope := rad_to_deg(atan2(rise.y, Vector2(rise.x, rise.z).length()))
	var yaw := rad_to_deg(atan2(rise.x, rise.z))
	var rotation := Vector3(-slope, yaw, 0)
	box((low + high) * 0.5 - Vector3.UP * 0.09, Vector3(width, 0.18, rise.length()), mat, false, rotation)
	var shape := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for corner: Vector3 in [low + side, low - side, high + side, high - side]:
		points.append(corner)
		points.append(Vector3(corner.x, base_y, corner.z))
	shape.points = points
	if not bodies.has(part):
		bodies[part] = add(part, StaticBody3D.new(), "WorldCollision")
	var collision := add(bodies[part], CollisionShape3D.new(), "SlipHull") as CollisionShape3D
	collision.shape = shape


## Low rope rails on posts along both edges of a gangway, visual only, so
## they read as a walkway without snagging a capsule at the deck edge.
func gangway_rails(a: Vector3, b: Vector3, half_width: float) -> void:
	var post := paint("#3b585f")
	var rope := paint("#d8c49a")
	var along := (b - a).normalized()
	var side := Vector3(along.z, 0, -along.x)
	var length := a.distance_to(b)
	for edge: float in [-half_width + 0.08, half_width - 0.08]:
		var count := int(length / 2.4)
		for i in count + 1:
			box(a + along * (0.3 + i * (length - 0.6) / count) + side * edge + Vector3.UP * 0.5, Vector3(0.12, 1.0, 0.12), post, false)
		beam(a + side * edge + Vector3.UP * 0.92, b + side * edge + Vector3.UP * 0.92, 0.05, rope)


func slipway(low: Vector3, high: Vector3, caption: String) -> void:
	section("MarkedSlipway")
	ramp(low, high, 4.6, surface("#b4bfa5", "sidewalk"), -2.0)
	var heading := (high - low).normalized()
	var side := Vector3(heading.z, 0, -heading.x).normalized()
	var stripe := paint("#ffe087")
	for edge: float in [-2.03, 2.03]:
		beam(low + side * edge + Vector3.UP * 0.035, high + side * edge + Vector3.UP * 0.035, 0.16, stripe)
	var sign_at := high + side * 1.75
	box(sign_at + Vector3.UP * 0.82, Vector3(0.16, 1.64, 0.16), paint("#3b585f"))
	var yaw := rad_to_deg(atan2(-heading.x, -heading.z))
	var face := Vector3(sin(deg_to_rad(yaw)), 0, cos(deg_to_rad(yaw)))
	box(sign_at + Vector3.UP * 1.57, Vector3(2.4, 0.50, 0.10), paint("#164450"), false, Vector3(0, yaw, 0))
	label(caption, sign_at + Vector3.UP * 1.57 + face * 0.065, 0.30, "#fff0a8", yaw)


func deckway(title: String, at: Vector3, size: Vector2, mat: Material) -> void:
	section(title)
	box(at - Vector3.UP * 0.96, Vector3(size.x, 1.92, size.y), surface("#75968f", "quay_steel"))
	box(at - Vector3.UP * 0.10, Vector3(size.x, 0.20, size.y), mat, false)


func canneries() -> void:
	var names := ["NORTH STAR  /  ICE","HARBOR POINT CANNING CO.","PIER 3  /  COLD STORE"]
	for i in 3:
		section("CanneryBay"+str(i+1))
		# Leave a service lane beside the ice house.
		part.position = Vector3([-35,-1,39][i],0,-47)
		var wall := surface(["#98c4bd","#dc9b73","#abc7c3"][i],"quay_steel",0.26)
		var steel := paint("#354f59")
		steel.set_meta("storm_wet_surface", true)
		if i == 1:
			for side: float in [-1, 1]:
				box(Vector3(side * 14.8, 4.3, 0), Vector3(0.40, 8.6, 16), wall)
				for end: float in [-7.85, 7.85]:
					box(Vector3(side * 10.15, 4.3, end), Vector3(9.8, 8.6, 0.30), wall)
					box(Vector3(0, 6.54, end), Vector3(10.55, 4.12, 0.30), wall)
				for z: float in [-3.7, 3.7]:
					freight_stack(Vector3(side * 9.5, 0, z))
			shelter("CanneryFloor", Vector3(0, 3.0, 0), Vector3(29.2, 6.0, 15.5))
			label("PACKING FLOOR", Vector3(0, 4.90, 8.18), 0.57, "#ffe1a4")
			label("RAILHEAD", Vector3(0, 4.90, -8.18), 0.57, "#ffe1a4", 180)
		else:
			box(Vector3(0, 4.3, 0), Vector3(30, 8.6, 16), wall)
		if i == 0:
			for z: float in [2.7,4.8]:
				tube(Vector3(-15.32,1.45,z),0.26,2.9,steel,1,true)
				tube(Vector3(-15.32,2.5,z),0.34,0.19,paint("#d7ae73"))
		for side: float in [-1,1]:
			box(Vector3(0,9.28,side*4.25),Vector3(31.2,0.42,8.9),steel,true,Vector3(side*10,0,0))
		box(Vector3(0,8.9,0),Vector3(30,0.75,11),wall)
		box(Vector3(0,7.25,8.18),Vector3(26,1.65,0.32),steel,false)
		label(names[i],Vector3(0,7.3,8.37),0.95,"#ffe1a4")
		for x: float in [-9, 0, 9]:
			if i == 1 and x == 0.0:
				continue
			box(Vector3(x,2.34,8.10),Vector3(6.6,4.68,0.2),paint("#647b7e"),false)
			for j in 9:
				box(Vector3(x,0.4+j*0.48,8.24),Vector3(6.4,0.065,0.09),steel,false)
			box(Vector3(x,5.15,8.15),Vector3(2.5,0.2,0.32),lit("#ffce84"),false)
		box(Vector3(0,4.8,10.9),Vector3(30.6,0.25,6.3),surface("#f2d0a5","diamond_plate"))
		shelter("LoadingApron",Vector3(0,2.33,10.9),Vector3(30,4.65,5.8))
		for x: float in [-14,14]:
			box(Vector3(x,2.36,13.7),Vector3(0.24,4.72,0.24),steel)
		for x: float in [-8,8]:
			tube(Vector3(x,11.2,-3),0.65,3.5,steel)
			tube(Vector3(x,13,-3),0.9,0.45,steel,0.4)
	section("TruckApron")
	for x in range(-56,61,6):
		box(Vector3(x,0.025,-25),Vector3(0.14,0.035,6.4),paint("#d2aa67"),false)
	model("cars","delivery",Vector3(20,0,-22),6.4,65)
	model("roads","dumpster",Vector3(-58,0,-38),2.7)
	lamp(Vector3(-22,4,-33),"#ffac60")
	lamp(Vector3(22,4,-33),"#ffac60")


func freight_yard() -> void:
	section("IntermodalYard")
	for p: Vector3 in [Vector3(-52,0,-12),Vector3(-38,0,-12),Vector3(-45,0,-23),Vector3(-19,0,-10),Vector3(-16,0,4),Vector3(7,0,-12),Vector3(15,0,-12),Vector3(40,0,-12),Vector3(50,0,-8)]:
		var angle := 90 if p.z == -23 or p.x == -16 else 0
		prop("freight_box",p,angle)
		if p.x in [-52.0,15.0,40.0]:
			prop("freight_box",p+Vector3.UP*3.37,angle)
	prop("through_container",Vector3(-45,0,-13))
	prop("freight_box",Vector3(-45,0,-3),90)
	prop("through_container",Vector3(11,0,5),90)
	prop("hammerhead_crane",Vector3(23,0,6),-35)
	for x in range(-60,61,6):
		box(Vector3(x,0.027,-1),Vector3(3,0.03,0.13),paint("#cf9d60"),false)
	for x in range(-61,64,4):
		if abs(x+32)>5 and abs(x)>7 and abs(x-45)>4 and x > -40:
			box(Vector3(x,0.03,11.65),Vector3(2.4,0.045,0.37),paint("#e4ac59"),false)
	model("cars","truck-flat",Vector3(58,0,-25),7.4,-30)
	model("roads","construction-barrier",Vector3(56,0,2),3.5,25)


func signal_walk() -> void:
	section("SignalWalk")
	var cap := surface("#455f6d", "diamond_plate", 0.45)
	var iron := paint("#28444c")
	var rails := paint("#e0af65")
	var z := 0.0
	var y := 2.85
	ramp(Vector3(-8, 0, z), Vector3(2.2, y, z), 5.0, cap, -0.18)
	ramp(Vector3(34, 0, z), Vector3(23.8, y, z), 5.0, cap, -0.18)
	box(Vector3(13, y - 0.20, z), Vector3(22, 0.40, 5.0), cap)
	for x: float in [2.6, 12.8, 23.4]:
		for side: float in [-2.32, 2.32]:
			box(Vector3(x, 1.25, z + side), Vector3(0.28, 2.5, 0.32), iron)
	for side: float in [-2.41, 2.41]:
		box(Vector3(13, y + 0.86, z + side), Vector3(22, 0.18, 0.17), rails, false)
		box(Vector3(13, y + 0.43, z + side), Vector3(22, 0.86, 0.16), iron, true)
		for x: float in [2.4, 5.8, 9.3, 12.8, 16.3, 19.8, 23.6]:
			box(Vector3(x, y + 0.58, z + side), Vector3(0.13, 1.16, 0.15), rails, false)
		for ends: Array in [[-8, 2.2], [34, 23.8]]:
			beam(Vector3(ends[0], 0.38, z + side), Vector3(ends[1], y + 0.38, z + side), 0.43, rails, true)
	box(Vector3(12.7, y + 3.0, z), Vector3(8, 0.23, 5.1), surface("#bf7754", "quay_steel"))
	for x: float in [9.1, 16.4]:
		for side: float in [-2.36, 2.36]:
			box(Vector3(x, y + 1.54, z + side), Vector3(0.22, 3.08, 0.22), iron)
	shelter("SignalWalkRoof", Vector3(12.7, y + 1.43, z), Vector3(7.9, 2.86, 4.8))
	label("SIGNAL WALK", Vector3(12.7, y + 3.0, z - 2.66), 0.40, "#ffe8ac", 180)
	label("SIGNAL WALK", Vector3(12.7, y + 3.0, z + 2.66), 0.40, "#ffe8ac")


func outer_wharf() -> void:
	var iron := paint("#24444e")
	var ochre := paint("#ebb45e")
	var deck := surface("#c3aa7c", "wood", 0.45)
	var plate := surface("#96bbb5", "diamond_plate", 0.35)
	deckway("FishExchangeIsland", Vector3(2, 0, 25), Vector2(22, 13), deck)
	deckway("LiftBridge", Vector3(2.25, 0, 16.2), Vector2(12.5, 9.4), plate)
	deckway("SouthBridge", Vector3(6, 0, 32.5), Vector2(9, 3.6), plate)
	deckway("ExchangeApron", Vector3(-9.85, 0, 29.65), Vector2(2.65, 7.1), plate)
	deckway("NetWalk", Vector3(-21, 0, 24.5), Vector2(27, 5.5), deck)
	deckway("CustomsWalk", Vector3(29.7, 0, 24.5), Vector2(35.5, 5.6), deck)
	deckway("PilotsWalk", Vector3(47, 0, 22.5), Vector2(7.1, 21.5), plate)
	slipway(Vector3(-6.5, -1.85, 12.8), Vector3(-6.5, 0, 18.58), "MARKET EXIT")
	# Make the last metre a flush landing at the island edge. A nav step
	# across the raised corner used to pin approaching infected at the lip.
	deckway("MarketSlipwayLanding", Vector3(13.56, 0, 29.0), Vector2(1.12, 4.6), plate)
	slipway(Vector3(19.3, -1.85, 29.0), Vector3(14.06, 0, 29.0), "MARKET EXIT")
	slipway(Vector3(35, -1.85, 27.83), Vector3(35, 0, 33.05), "WHARF EXIT")
	section("LiftBridgePortal")
	for x: float in [-3.75, 3.75]:
		for z: float in [12.6, 18.1]:
			box(Vector3(x, 3.15, z), Vector3(0.46, 6.3, 0.46), iron)
			beam(Vector3(x, 5.6, z), Vector3(x, 0.7, 15.4), 0.17, ochre)
		for z: float in [13.6, 17.1]:
			box(Vector3(x, 0.55, z), Vector3(0.23, 1.1, 0.23), iron)
	for z: float in [12.6, 18.1]:
		box(Vector3(0, 6.22, z), Vector3(8.4, 0.42, 0.52), iron)
	label("02  /  FISH EXCHANGE", Vector3(0, 5.99, 12.24), 0.40, "#ffe8ac", 180)

	covered_hall("FishExchange", Vector3(0, 0, 24.9), Vector2(14, 8.4), "#de785a", "FISH EXCHANGE")
	covered_hall("RescueBay", Vector3(-34, 0, 20.0), Vector2(5.6, 9.6), "#4d92a0", "RESCUE BAY")
	covered_hall("NetLoft", Vector3(-52, 0, 47), Vector2(6.3, 9.4), "#ba7456", "NET LOFT")
	covered_hall("CustomsShed", Vector3(47, 0, 29), Vector2(7, 7.4), "#6ca496", "CUSTOMS")
	covered_hall("IceMarket", Vector3(24, 0, 44), Vector2(14.0, 11.8), "#c87852", "ICE MARKET")

	section("WharfCover")
	prop("harbor_light", Vector3(53, 0, 49))
	prop("hammerhead_crane", Vector3(-17, 0, 49), 115)
	prop("freight_box", Vector3(-8, 0, 57), 90)
	prop("through_container", Vector3(41, 0, 45), 90)
	prop("freight_box", Vector3(34, 0, 55), 90)
	for at: Vector3 in [Vector3(-48, 0, 54.6), Vector3(8.9, 0, 22.6), Vector3(5, 0, 39),
			Vector3(14, 0, 53), Vector3(35, 0, 40), Vector3(44, 0, 35), Vector3(55, 0, 37)]:
		freight_stack(at)
	for p: Vector3 in [Vector3(-52, 0, 32), Vector3(-34, 0, 27), Vector3(0, 0, 29),
			Vector3(46, 0, 19), Vector3(53, 0, 44)]:
		for side: float in [-2.4, 2.4]:
			tube(p + Vector3(side, 0.44, 0), 0.32, 0.90, iron, 1, true)
			tube(p + Vector3(side, 0.90, 0), 0.39, 0.13, ochre)


func covered_hall(title: String, at: Vector3, size: Vector2, color: String, caption: String) -> void:
	section(title)
	part.position = at
	var frame := paint("#254350")
	var roof := surface(color, "quay_steel", 0.36)
	var border := Vector3(size.x, 0.0, size.y)
	var floor := surface("#adc3af", "sidewalk")
	box(Vector3(0, 0.018, 0), Vector3(size.x - 0.10, 0.028, size.y - 0.10), floor, false)
	var half_width := size.x * 0.5
	for ridge: float in [-1, 1]:
		box(Vector3(ridge * size.x * 0.25, 3.46, 0), Vector3(size.x * 0.51, 0.23, size.y + 0.25),
			roof, true, Vector3(0, 0, -ridge * 8))
	for x: float in [-half_width + 0.36, half_width - 0.36]:
		for z: float in [-size.y * 0.5 + 0.36, size.y * 0.5 - 0.36]:
			box(Vector3(x, 1.60, z), Vector3(0.30, 3.2, 0.30), frame)
			beam(Vector3(x, 2.3, z), Vector3(x * 0.71, 3.12, z), 0.19, frame)
		box(Vector3(x, 0.55, 0), Vector3(0.24, 1.1, size.y * 0.43), frame)
		for z: float in [-size.y * 0.28, size.y * 0.28]:
			box(Vector3(x, 3.03, z), Vector3(0.30, 0.12, 0.64), lit("#fff0ad"), false)
	for z: float in [-size.y * 0.5, size.y * 0.5]:
		box(Vector3(0, 3.20, z), Vector3(size.x - 0.35, 0.46, 0.18), frame, false)
		label(caption, Vector3(0, 3.18, z + signf(z) * 0.102), 0.32, "#ffe8ac", 0 if z > 0.0 else 180)
	shelter(title + "Roof", Vector3(0, 1.48, 0), border + Vector3(-0.15, 2.96, -0.15))
	freight_stack(Vector3(size.x * 0.31, 0, 0), true)


func freight_stack(at: Vector3, low := false) -> void:
	var frame := paint("#34525d")
	var wood := surface("#bb825a", "wood", 0.42)
	var h := 0.8 if low else 1.30
	box(at + Vector3.UP * h * 0.5, Vector3(1.9, h, 1.44), wood)
	for x: float in [-0.68, 0.68]:
		box(at + Vector3(x, h * 0.5, 0), Vector3(0.13, h + 0.045, 1.48), frame, false)
	box(at + Vector3(0, 0.065, 0), Vector3(2.1, 0.12, 1.64), frame, false)


func bait_shop() -> void:
	section("BaitAndTackle")
	part.position = Vector3(56,0,6.5)
	box(Vector3(0,-0.22,5.2),Vector3(10,0.44,4),surface("#efcfab","wood"))
	box(Vector3(0,2.2,0),Vector3(9,4.4,6),surface("#e4ad95","siding",0.55))
	box(Vector3(0,4.5,0),Vector3(10,0.38,7.1),surface("#a4c9b6","shingles_teal"))
	box(Vector3(0,3.1,4.8),Vector3(9.8,0.24,3.8),surface("#ffecb4","awning_cyan"))
	shelter("TackleCounter",Vector3(0,1.48,4.8),Vector3(9.5,2.96,3.6))
	for x: float in [-4.55,4.55]:
		box(Vector3(x,1.5,6.45),Vector3(0.18,3,0.18),paint("#394e55"))
	box(Vector3(-1.15,1.9,3.05),Vector3(5,1.4,0.15),paint("#325767"),false)
	box(Vector3(2.6,1.3,3.05),Vector3(1.55,2.6,0.2),paint("#356868"),false)
	box(Vector3(0,4.2,3.65),Vector3(9.4,1.45,0.18),paint("#284e55"),false)
	label("LIVE BAIT",Vector3(0,4.25,3.77),0.98,"#ffcf94")


func port_authority() -> void:
	var iron := paint("#344a52")
	var cream := paint("#dcc5a3")
	var ochre := paint("#c68b53")
	deckway("BridgeTenderPier", Vector3(10.25, 0, 17), Vector2(8.05, 11.2), surface("#c6b293", "wood"))
	section("BridgeTender")
	box(Vector3(9,1.4,14.3),Vector3(4.1,2.8,3.6),surface("#8ba69b","quay_steel"))
	box(Vector3(9,2.03,16.15),Vector3(3.55,0.77,0.12),iron,false)
	box(Vector3(9,2.93,14.45),Vector3(4.7,0.24,4.15),ochre)
	for x: float in [6.5,12.95]:
		tube(Vector3(x,-0.66,22.4),0.28,2.9,iron,1,true)
	section("HarborMastersOffice")
	part.position = Vector3(55,0,58)
	box(Vector3(0,2.1,0),Vector3(10.5,4.2,6),surface("#e9cdad","siding"))
	for side: float in [-1,1]:
		box(Vector3(0,4.55,side*1.7),Vector3(11.3,0.36,3.75),iron,true,Vector3(side*15,0,0))
	box(Vector3(0,4.37,0),Vector3(10.5,0.6,4.1),cream,false)
	for x: float in [-3.6,-1.35,1]:
		box(Vector3(x,2.5,-3.1),Vector3(1.65,1.28,0.2),iron,false)
	box(Vector3(3.6,1.32,-3.1),Vector3(1.65,2.64,0.2),ochre,false)
	box(Vector3(-6.9,3,0),Vector3(3.6,0.25,7),surface("#aec0b0","quay_steel"))
	for z: float in [-3.2,3.2]:
		box(Vector3(-8.42,1.43,z),Vector3(0.2,2.86,0.2),iron)
	shelter("KeepersVeranda",Vector3(-6.92,1.4,0),Vector3(3.36,2.8,6.85))
	section("WharfLivery")
	# Paint and mooring fixtures frame the open turning apron.
	for x: float in [9,44]:
		box(Vector3(x,0.035,45),Vector3(0.18,0.035,27),ochre,false)
	for i in 8:
		box(Vector3(11+i*4,0.035,32),Vector3(2.8,0.035,0.3),ochre,false)
	var lettering := add(part,Label3D.new(),"BerthNumber") as Label3D
	lettering.font = FONT
	lettering.text = "04  /  OUTER WHARF"
	lettering.modulate = Color("#ad7953")
	lettering.font_size = 96
	lettering.pixel_size = 0.041
	lettering.outline_size = 0
	lettering.position = Vector3(27,0.045,56)
	lettering.rotation_degrees.x = -90
	for p: Vector2 in [Vector2(6,59),Vector2(43,60),Vector2(60,30)]:
		box(Vector3(p.x,2.6,p.y),Vector3(0.23,5.2,0.23),iron)
		box(Vector3(p.x,5.15,p.y-0.57),Vector3(0.82,0.3,1.4),iron,false)
		box(Vector3(p.x,4.95,p.y-0.82),Vector3(0.67,0.14,0.76),lit("#ffcb83"),false)
	for p: Vector2 in [Vector2(-22,42),Vector2(-19,43),Vector2(-23,46),Vector2(50,32),Vector2(53,32)]:
		var foot := Vector3(p.x,0,p.y)
		tube(foot+Vector3.UP*0.5,0.93,1,ochre,0.68,true)
		tube(foot+Vector3.UP*1.25,0.64,0.72,iron,0.47)
		tube(foot+Vector3.UP*1.75,0.18,0.4,ochre)
	section("RefinerySkyline")
	box(Vector3(0,-2.15,-153),Vector3(360,4.1,179),surface("#c9c4bf","asphalt",0.15),false)
	for i in 9:
		var x := -93+i*22
		var h := 8+(i*7)%12
		tube(Vector3(x,h*0.5,-84-i%3*4),4.5,h,paint("#778185"),1,false)
		tube(Vector3(x,h+0.75,-84-i%3*4),4.7,1.6,paint("#586675"),0.45)
		box(Vector3(x-6,2.7,-82-i%3*4),Vector3(9,5.4,9),paint("#65777b"),false)
		for y: float in [2.2,5.7]:
			tube(Vector3(x,y,-84-i%3*4),4.57,0.15,iron)
		if i%3 == 0:
			tube(Vector3(x+7,12,-88),0.8,24,paint("#7c706e"))
			tube(Vector3(x+7,23,-88),0.84,0.95,ochre)
	box(Vector3(-112,1.3,-46),Vector3(48,5.8,108),paint("#64787a"),false)
	for i in 6:
		box(Vector3(-98,4.2,-86+i*14),Vector3(12,6+i%3*2,11),paint("#73848a"),false)


func coastal_pines() -> void:
	var bark := surface("#69564b", "wood", 0.64)
	var needlebeds: Array[Material] = [
		paint("#2c5551"), paint("#386963"), paint("#477863"),
	]
	var sites := [
		Vector3(-52, 0, -31), Vector3(-44, 0, 4.5),
		Vector3(39, 0, 6.5), Vector3(45, 0, -18),
		Vector3(-4, 0, 46), Vector3(57, 0, 41),
	]
	for index in sites.size():
		section("WindbreakPine%d" % (index + 1))
		part.position = sites[index]
		var height := 4.8 + float(index % 3) * 0.34
		tube(Vector3(0, 2.1, 0), 0.44, 4.2, bark, 0.73, true)
		tube(Vector3(0, 0.17, 0), 0.78, 0.34, surface("#807d68", "sidewalk", 0.7), 0.96)
		var foliage := section("Needles", part)
		foliage.position.y = 2.8
		foliage.add_to_group("wind_sway", true)
		var lean := -1.0 if index % 2 else 1.0
		tube(Vector3(lean * 0.13, 0.50, 0), 2.01, 1.18, needlebeds[0], 0.72, false, Vector3(2, 0, -7 * lean))
		tube(Vector3(lean * 0.30, 1.30, 0), 1.68, 1.33, needlebeds[1], 0.44, false, Vector3(1, 0, -9 * lean))
		tube(Vector3(lean * 0.42, height - 3.5, 0), 1.03, 1.55, needlebeds[2], 0.1, false, Vector3(0, 0, -12 * lean))
		part = foliage.get_parent_node_3d()
		var canopy := add(part, Area3D.new(), "CanopyShelter") as Area3D
		canopy.add_to_group("shelter", true)
		canopy.collision_layer = 8
		canopy.collision_mask = 0
		canopy.monitoring = false
		var cover := CylinderShape3D.new()
		cover.radius = 1.65
		cover.height = 2.95
		var hit := add(canopy, CollisionShape3D.new(), "CanopyShape") as CollisionShape3D
		hit.shape = cover
		hit.position = Vector3(0, 1.475, 0)


func markers() -> void:
	points("PlayerSpawns", "player_spawn", [Vector2(-39.3, 3.7), Vector2(-36.8, 3.7),
		Vector2(-39.3, 6.0), Vector2(-36.8, 6.0)])
	# Spawns ring the district on the routes infected would really use (rail
	# yard, service-road gates, the freighter gangway, the breakwater), each
	# tucked behind solid cover and at least 12 m from every shelter.
	points("EnemySpawns", "enemy_spawn", [Vector2(-48, -60.5), Vector2(-38, -59.5), Vector2(-27, -61.5),
		Vector2(33, -59.5), Vector2(60.5, -53), Vector2(62.5, -23), Vector2(59, -4), Vector2(62, 60),
		Vector2(31, 62.5), Vector2(0.5, 60.2), Vector2(-23.5, 62.8), Vector2(-36, 53),
		Vector2(-61.5, -13), Vector2(-62, 10.5)])
	points("CrateSpawns", "crate_spawn", [Vector2(-57, -28), Vector2(-23, -28), Vector2(11, -28),
		Vector2(48, -32), Vector2(-26, -1), Vector2(-14, 9), Vector2(-21, 24), Vector2(9.5, 30.2),
		Vector2(32, 24.5), Vector2(9, 38), Vector2(50, 39), Vector2(13.5, 49.5), Vector2(-44.5, 53.2)])
	# Storm drains run down the container yard and the edge roads, away from
	# shelter mouths, so Gutters never surface beside a squad holding a roof.
	for p: Vector2 in [Vector2(-26, -16), Vector2(-8, -17), Vector2(22, -15), Vector2(34, -7),
			Vector2(-60, -5), Vector2(-61, -45), Vector2(44, -62), Vector2(-9.5, 62.5),
			Vector2(28, 24.5), Vector2(8, -19.5)]:
		drain(Vector3(p.x, 0.02, p.y))
	shower("IceHouse", Vector3(-48, 0, -35))
	shower("FishExchange", Vector3(-5.5, 0, 26))
	shower("IceMarket", Vector3(19.5, 0, 44))
	shower("RescueBay", Vector3(-34.8, 0, 19))
	points("StreetSupplySpawns", "street_supply_spawn", [Vector2(-38, -24), Vector2(36, -19),
		Vector2(20, 35), Vector2(44, 46)], 0.06)
	directories["CrateStations"] = add(scene, Node3D.new(), "CrateStations")
	marker("CrateStations", "crate_station", "CanneryStation", Vector3(12.5, 0, -38.03)).rotation_degrees.y = 180
	marker("CrateStations", "crate_station", "BaitShopStation", Vector3(53.85, 0, 10.26)).rotation_degrees.y = 180
	marker("CrateStations", "crate_station", "FishExchangeStation", Vector3(-5.7, 0, 23.7)).rotation_degrees.y = -90
	marker("CrateStations", "crate_station", "RescueStation", Vector3(-35.6, 0, 22.1)).rotation_degrees.y = -90
	marker("", "boss_anchor", "BossAnchor", Vector3(36, 16, 49))
	# Puddles sit on route choices (a short wet line against a longer dry
	# one), never in a shelter mouth or across the only way up a ramp.
	puddles([Vector3(-57, 3, -20), Vector3(-33, 3, -30), Vector3(-10, 3.2, -23),
		Vector3(3, 2, -27), Vector3(30, 3, -25), Vector3(58.5, 2.4, -40), Vector3(-26, 3, -3),
		Vector3(-4, 2.5, 5), Vector3(36, 2.6, -7), Vector3(48, 2.4, 6), Vector3(0, 2.2, 15),
		Vector3(12, 2.5, 35), Vector3(40, 3, 50), Vector3(-1, 2, 52), Vector3(42, 2.2, 59),
		Vector3(-50, 2, 5), Vector3(32, 2, 24.5), Vector3(-18, 1.9, -47)])


## Layout pass: waist-high cover across the open aprons, a few eye-height
## breakers on the cross-map lanes, and the cannery packing line. Pieces sit
## flush against walls or leave at least 2 m, so nothing snags a capsule.
func harbor_cover() -> void:
	# One section for every piece, folded into vertex-tinted batches below:
	# the whole pass costs a handful of draw calls on desktop and Web.
	var cover := section("HarborCover")
	# Truck apron: waist cover in bays along the cannery fronts.
	for j: Array in [[-15, -27.5, 0], [-31, -24, 90], [-4, -20, 90], [6, -24, 20], [22, -29, 0],
			[44, -25, 0], [-44, -28, 0], [16, -31, 0], [50, -29, 0],
			# Container yard.
			[-28, -12, 90], [1, -10, 0], [27, -11, 90],
			# Waterfront road.
			[-53, 9, 0], [-56, 1, 90], [44, -1, 0],
			# Outer wharf and the boss apron.
			[-10.5, 47.5, 90], [-6, 40, 0], [-14, 38.5, 0], [6, 48, 0], [44, 43, 90], [17, 57, 0], [28, 35.5, 0]]:
		jersey(Vector3(j[0], 0, j[1]), j[2])
	# The z -19 lane ran 128 m wall to wall; these stacks close it and split
	# the open truck apron into bays.
	for p: Vector3 in [Vector3(-23, 0, -19.5), Vector3(28, 0, -19.5), Vector3(-6, 0, -30.5), Vector3(38, 0, -27.6),
			# Waterfront road: one sightline from fence to fence. The pairs sit
			# flush with the quay edge, so there is no sliver gap to snag on.
			Vector3(-17, 0, 11.03), Vector3(-17, 0, 9.59), Vector3(31, 0, 11.03), Vector3(31, 0, 9.59),
			# Screens the Northern Cross gangway landing from the open wharf.
			Vector3(0.8, 0, 57.6),
			# Screen the breakwater spawn from both ends of the seawall.
			Vector3(-40.5, 0, 53), Vector3(-31.5, 0, 53)]:
		crate_pile(p)
	# Reefer trailers backed flush onto the cannery walls (no squeeze slot
	# behind them) narrow the 128 m railhead lane.
	trailer(Vector3(-30, 0, -56.2), "#5b7f8c")
	trailer(Vector3(30.2, 0, -56.2), "#a2594a")
	# Cannery packing line: waist cover down the middle of the Packing Floor.
	var line := Vector3(-1, 0, -47)
	var steel := paint("#354f59")
	box(line + Vector3(0, 0.46, 0), Vector3(7.2, 0.92, 1.2), steel)
	box(line + Vector3(0, 0.95, 0), Vector3(7.0, 0.06, 0.9), paint("#2a2f33"), false)
	for x: float in [-3.3, -1.1, 1.1, 3.3]:
		box(line + Vector3(x, 1.25, 0), Vector3(0.12, 0.6, 1.3), steel, false)
	box(line + Vector3(0, 1.58, 0), Vector3(7.2, 0.1, 0.16), paint("#e4ac59"), false)
	flush()
	merge_tints(cover)


## Concrete jersey barrier, 1.05 m: hides a crouched player (1.1 m), and a
## standing one shoots over it.
func jersey(at: Vector3, yaw: float, length := 3.2) -> void:
	var concrete := surface("#b7beb3", "sidewalk")
	var stripe := paint("#e8b23a")
	var rot := Vector3(0, yaw, 0)
	var basis := Basis.from_euler(Vector3(0, deg_to_rad(yaw), 0))
	box(at + Vector3.UP * 0.4, Vector3(0.62, 0.8, length), concrete, false, rot)
	box(at + Vector3.UP * 0.92, Vector3(0.36, 0.26, length + 0.02), concrete, false, rot)
	collider(at + Vector3.UP * 0.525, Vector3(0.62, 1.05, length), rot)
	for side: float in [-0.32, 0.32]:
		box(at + basis * Vector3(side, 0.55, 0), Vector3(0.02, 0.16, length * 0.9), stripe, false, rot)


## Two-high fish-crate pile, 2.6 m: blocks eye-height sightlines.
func crate_pile(at: Vector3) -> void:
	freight_stack(at)
	freight_stack(at + Vector3.UP * 1.3)
	box(at + Vector3(0, 2.62, 0), Vector3(1.6, 0.06, 1.2), paint("#4f6b5d"), false)


## Reefer trailer on its chassis. One hull from the ground up: no crawl gap.
func trailer(at: Vector3, tint: String) -> void:
	var shell := surface(tint, "quay_steel", 0.3)
	var dark := paint("#283339")
	box(at + Vector3(0, 0.75, 0), Vector3(12.0, 0.3, 2.3), dark, false)
	box(at + Vector3(0, 2.2, 0), Vector3(12.2, 2.6, 2.44), shell, false)
	box(at + Vector3(-5.6, 2.4, 0), Vector3(0.9, 1.4, 2.0), paint("#d7c5a0"), false)
	for x: float in [-4.5, -3.3, 4.6]:
		for z: float in [-1.0, 1.0]:
			tube(at + Vector3(x, 0.45, z), 0.45, 0.35, paint("#1d2326"), 1, false, Vector3(90, 0, 0))
	collider(at + Vector3.UP * 1.75, Vector3(12.2, 3.5, 2.44))


# ==============================================================================
# DISTRICT EDGE
# The play space ends at real port structures: a quarantine fence with closed
# checkpoints on the land roads, a container wall, a sealed tide lock, a moored
# freighter along the outer wharf and the harbor breakwater. Each one carries
# its own collision on the old boundary line, so what stops a player is what
# they see. Everything past it is collision-free, shadowless, batched backdrop.
# ==============================================================================

func build_perimeter() -> void:
	# One batch section per side: each side's wall and its backdrop share
	# materials, so they merge into a few draw calls and cull together.
	start_scene("HarborPerimeter")
	section("Railhead", scene)
	security_fence("N", -64.25, -9.0)
	checkpoint_gate("N", -9.0, 5.0, "RAILHEAD  GATE 3", false)
	security_fence("N", 5.0, 64.25)
	rail_yard()
	hinterland()
	section("EastServiceRoad", scene)
	container_wall("E", -64.25, -31.0, 0)
	checkpoint_gate("E", -31.0, -19.0, "EAST SERVICE ROAD", true)
	container_wall("E", -19.0, 12.0, 3)
	tide_lock("E", 12.0, 33.0)
	security_fence("E", 33.0, 64.25)
	east_yard()
	section("OuterWharf", scene)
	freighter()
	breakwater("S", -64.25, -24.0)
	open_water()
	section("WestMoorings", scene)
	security_fence("W", -64.25, -31.0)
	checkpoint_gate("W", -31.0, -19.0, "WEST SERVICE ROAD", true)
	security_fence("W", -19.0, 10.0)
	breakwater_root()
	breakwater("W", 14.0, 64.25)
	breakwater_head()
	west_sheds()
	flush()
	for side in scene.get_children():
		merge_tints(side)
	for visual in scene.find_children("*", "GeometryInstance3D", true, false):
		(visual as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	save(PERIMETER)
	scene.free()
	part = null


## Fold every opaque, non-glowing batch that shares a texture setup into one
## mesh, carrying each batch's tint as sRGB vertex colour. RetroScreen's PS1
## shader and WebMaterials both honour vertex colour, so one side of the edge
## costs a handful of draw calls instead of one per paint colour.
func merge_tints(side: Node) -> void:
	var groups := {}
	for child in side.get_children():
		var mi := child as MeshInstance3D
		if mi == null or not (mi.material_override is StandardMaterial3D):
			continue
		var m := mi.material_override as StandardMaterial3D
		if m.emission_enabled or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			continue
		var key := "tinted/%s/%s/%s" % [m.albedo_texture.resource_path if m.albedo_texture else "", m.uv1_triplanar, m.uv1_scale.x]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(mi)
	for key: String in groups:
		var members: Array = groups[key]
		if members.size() < 2:
			continue
		var template := (members[0] as MeshInstance3D).material_override as StandardMaterial3D
		if not materials.has(key):
			var m := StandardMaterial3D.new()
			m.albedo_texture = template.albedo_texture
			m.texture_filter = template.texture_filter
			m.uv1_triplanar = template.uv1_triplanar
			m.uv1_world_triplanar = template.uv1_world_triplanar
			m.uv1_scale = template.uv1_scale
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			materials[key] = m
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var colors := PackedColorArray()
		var indices := PackedInt32Array()
		for mi: MeshInstance3D in members:
			var tint := (mi.material_override as StandardMaterial3D).albedo_color
			var xf := mi.transform
			var basis := xf.basis.inverse().transposed()
			for s in mi.mesh.get_surface_count():
				var arrays := mi.mesh.surface_get_arrays(s)
				var base := verts.size()
				var sv: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var sn: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				var su = arrays[Mesh.ARRAY_TEX_UV]
				var si = arrays[Mesh.ARRAY_INDEX]
				for i in sv.size():
					verts.append(xf * sv[i])
					normals.append((basis * sn[i]).normalized())
					uvs.append((su as PackedVector2Array)[i] if su != null else Vector2.ZERO)
					colors.append(tint)
				if si == null:
					for i in sv.size():
						indices.append(base + i)
				else:
					for i: int in si:
						indices.append(base + i)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var merged := ArrayMesh.new()
		merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		for mi: MeshInstance3D in members:
			side.remove_child(mi)
			mi.free()
		var out := add(side, MeshInstance3D.new(), "Tinted") as MeshInstance3D
		out.mesh = merged
		out.material_override = materials[key]


# Side frames: u runs along the edge, v runs outward from the inner face.
func side_along(side: String) -> Vector3:
	return Vector3(0, 0, 1) if side == "E" or side == "W" else Vector3(1, 0, 0)


func side_out(side: String) -> Vector3:
	match side:
		"N": return Vector3(0, 0, -1)
		"S": return Vector3(0, 0, 1)
		"E": return Vector3(1, 0, 0)
	return Vector3(-1, 0, 0)


func sp(side: String, u: float, v: float, y: float) -> Vector3:
	return side_along(side) * u + side_out(side) * (EDGE + v) + Vector3.UP * y


func ssize(side: String, a: float, h: float, d: float) -> Vector3:
	return Vector3(d, h, a) if side == "E" or side == "W" else Vector3(a, h, d)


func sbox(side: String, u: float, v: float, y: float, a: float, h: float, d: float, mat: Material) -> void:
	box(sp(side, u, v, y), ssize(side, a, h, d), mat, false)


func inward_yaw(side: String) -> float:
	match side:
		"S": return 180.0
		"E": return -90.0
		"W": return 90.0
	return 0.0


func edge_hit(side: String, u0: float, u1: float, y0: float, y1: float, v0 := 0.0, v1 := 0.5) -> void:
	collider(sp(side, (u0 + u1) * 0.5, (v0 + v1) * 0.5, (y0 + y1) * 0.5), ssize(side, u1 - u0, y1 - y0, v1 - v0))


func chain_link() -> Material:
	if materials.has("chain_link"):
		return materials["chain_link"]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#a9b4b1")
	m.albedo_texture = load(CHAIN_LINK)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 1.25
	materials["chain_link"] = m
	return m


func razor_coil(side: String, u0: float, u1: float, v: float, y: float, wire: Material) -> void:
	var steps := maxi(1, floori((u1 - u0) / 0.95))
	for k in steps:
		var u := u0 + (k + 0.5) * (u1 - u0) / steps
		# One crossing strand per step: a zigzag reads as concertina at range.
		var lean := 0.24 if k % 2 == 0 else -0.24
		beam(sp(side, u - 0.5, v - lean * 0.5, y - lean), sp(side, u + 0.5, v + lean * 0.5, y + lean), 0.04, wire)


## Chain-link on galvanized posts, a windscreen tarp across the lower 2.5 m,
## outrigger arms and razor wire. Collision stops at the razor wire.
func security_fence(side: String, u0: float, u1: float) -> void:
	var steel := paint("#6d7a78")
	var wire := paint("#9ea8a5")
	var curb := surface("#7b8780", "sidewalk", 0.36)
	var tarp := surface("#3a5548", "siding", 0.55)
	var plate := paint("#ddd6c1")
	var length := u1 - u0
	var mid := (u0 + u1) * 0.5
	edge_hit(side, u0, u1, -0.1, 3.9)
	sbox(side, mid, 0.25, 0.09, length, 0.18, 0.5, curb)
	sbox(side, mid, 0.22, 1.72, length, 3.2, 0.02, chain_link())
	for y: float in [0.16, 2.55, 3.3]:
		sbox(side, mid, 0.2, y, length, 0.07, 0.07, steel)
	var bays := maxi(1, roundi(length / 3.0))
	for i in bays + 1:
		var u := lerpf(u0 + 0.1, u1 - 0.1, float(i) / bays)
		sbox(side, u, 0.2, 1.72, 0.12, 3.44, 0.12, steel)
		beam(sp(side, u, 0.2, 3.38), sp(side, u, 0.72, 3.86), 0.06, steel)
	for i in bays:
		var a := lerpf(u0, u1, float(i) / bays)
		var b := lerpf(u0, u1, float(i + 1) / bays)
		var torn := (i * 7 + roundi(u0)) % 11 == 3
		var top := 1.7 if torn else 2.5
		sbox(side, (a + b) * 0.5, 0.15, 0.06 + top * 0.5, b - a - 0.16, top, 0.03, tarp)
	for k: float in [0.42, 0.66]:
		sbox(side, mid, k, 3.48 + (k - 0.42) * 0.9, length, 0.025, 0.025, wire)
	razor_coil(side, u0, u1, 0.5, 3.62, wire)
	var signs := ["QUARANTINE ZONE", "KEEP OUT", "NO ENTRY  10.31.87", "CIVIL DEFENSE"]
	var count := floori(length / 30.0)
	for i in count:
		var u := lerpf(u0, u1, (i + 0.5) / count)
		sbox(side, u, 0.12, 1.62, 1.9, 0.75, 0.03, plate)
		label(signs[posmod(i + roundi(u0), signs.size())], sp(side, u, 0.09, 1.64), 0.36, "#b2352c", inward_yaw(side))
	# Sodium work lights clamped to every fourth post.
	for i in range(1, bays, 4):
		var u := lerpf(u0 + 0.1, u1 - 0.1, float(i) / bays)
		beam(sp(side, u, 0.2, 3.4), sp(side, u, -0.5, 3.75), 0.06, steel)
		sbox(side, u, -0.55, 3.68, 0.5, 0.16, 0.32, steel)
		sbox(side, u, -0.55, 3.58, 0.38, 0.05, 0.24, lit("#ffc982"))


## A closed rolling gate with floodlights and, for roads, the blockade beyond.
func checkpoint_gate(side: String, u0: float, u1: float, caption: String, road: bool) -> void:
	var steel := paint("#5f6d6b")
	var wire := paint("#9ea8a5")
	var concrete := surface("#8f9a90", "sidewalk", 0.4)
	var hazard := paint("#e0a73c")
	var dark := paint("#222a2d")
	var mid := (u0 + u1) * 0.5
	var width := u1 - u0
	edge_hit(side, u0, u1, -0.1, 3.9)
	for u: float in [u0 + 0.35, u1 - 0.35]:
		sbox(side, u, 0.3, 2.1, 0.7, 4.2, 0.7, concrete)
		sbox(side, u, 0.3, 4.26, 0.8, 0.12, 0.8, steel)
	sbox(side, mid, 0.24, 1.75, width - 1.4, 3.2, 0.02, chain_link())
	for y: float in [0.2, 1.75, 3.32]:
		sbox(side, mid, 0.22, y, width - 1.4, 0.1, 0.1, steel)
	for u: float in [u0 + 0.8, mid - 0.08, mid + 0.08, u1 - 0.8]:
		sbox(side, u, 0.22, 1.75, 0.1, 3.2, 0.1, steel)
	for leaf: Array in [[u0 + 0.8, mid - 0.08], [mid + 0.08, u1 - 0.8]]:
		beam(sp(side, leaf[0], 0.22, 0.25), sp(side, leaf[1], 0.22, 3.28), 0.07, steel)
	for i in range(ceili(u0 + 1.0), floori(u1 - 1.0)):
		sbox(side, i + 0.5, 0.2, 0.4, 0.5, 0.36, 0.05, hazard if posmod(i, 2) == 0 else dark)
	razor_coil(side, u0 + 0.7, u1 - 0.7, 0.24, 3.62, wire)
	sbox(side, mid, 0.18, 2.3, 4.6, 1.15, 0.04, paint("#ded7c4"))
	label("QUARANTINE", sp(side, mid, 0.15, 2.52), 0.55, "#b2352c", inward_yaw(side))
	label(caption + "  CLOSED", sp(side, mid, 0.15, 2.06), 0.3, "#1f2a30", inward_yaw(side))
	sbox(side, mid, 0.12, 1.4, 0.36, 0.5, 0.1, paint("#7b7f78"))
	sbox(side, mid, 0.08, 1.2, 0.16, 0.2, 0.08, paint("#c9a253"))
	for i in range(ceili(u0) + 1, floori(u1), 2):
		sbox(side, i, -1.6, 0.02, 1.2, 0.03, 0.25, hazard)
	# Floodlight masts just outside the posts, aimed back into the yard.
	for u: float in [u0 - 1.2, u1 + 1.2]:
		tube(sp(side, u, 1.0, 3.6), 0.13, 7.2, steel)
		sbox(side, u, 0.9, 7.25, 1.5, 0.55, 0.5, dark)
		sbox(side, u, 0.62, 7.2, 1.3, 0.4, 0.04, lit("#fff0c8"))
		sbox(side, u, 1.0, 0.1, 0.9, 0.2, 0.9, concrete)
	lamp(sp(side, mid, -3.0, 5.6), "#ffe6bc")
	if not road:
		return
	# Jersey barriers just outside the gate.
	for i in 3:
		var u := lerpf(u0 + 2.2, u1 - 2.2, i / 2.0)
		sbox(side, u, 2.6, 0.25, 2.6, 0.5, 0.75, concrete)
		sbox(side, u, 2.6, 0.72, 2.6, 0.5, 0.36, concrete)
		sbox(side, u, 2.42, 0.62, 2.6, 0.12, 0.02, hazard)
	var asphalt := surface("#5d6b6c", "asphalt", 0.25)
	sbox(side, mid, 30.4, -0.49, width + 2.0, 1.0, 60.0, asphalt)
	for v in range(6, 60, 5):
		sbox(side, mid, v, 0.0, 0.18, 0.03, 2.4, paint("#d0a95a"))
	sbox(side, mid, 4.6, 0.0, width - 1.0, 0.03, 0.35, paint("#e8e1cc"))
	baked_model("cars", "truck", sp(side, mid - 2.6, 10.5, 0), 7.2, inward_yaw(side) + 8, "#6d7552")
	baked_model("cars", "police", sp(side, mid + 3.0, 15.0, 0), 4.4, inward_yaw(side) + 155)
	# Sandbagged civil-defense post beside the blockade.
	var bags := surface("#8a7f62", "wood", 0.6)
	for row in 3:
		for k in 5:
			sbox(side, u1 + 2.6 + k * 0.62 + (row % 2) * 0.3, 4.0, 0.2 + row * 0.38, 0.6, 0.36, 1.1, bags)
	sbox(side, u1 + 4.0, 6.0, 1.3, 3.6, 2.6, 2.6, paint("#59665b"))
	sbox(side, u1 + 4.0, 6.0, 2.68, 4.0, 0.16, 3.0, steel)
	sbox(side, u1 + 4.0, 4.68, 1.7, 2.4, 0.6, 0.04, lit("#f3d38c"))


## Stacked containers straight on the boundary, with a ragged second row.
func container_wall(side: String, u0: float, u1: float, seed: int) -> void:
	var tints := ["#9b4a3a", "#3f6d73", "#b98a46", "#456184", "#7d8778", "#8a5b3e"]
	var columns := maxi(1, ceili((u1 - u0) / 12.2))
	var length := (u1 - u0) / columns
	var castings := paint("#232c30")
	for c in columns:
		var uc := u0 + (c + 0.5) * length
		var tiers := [3, 2, 3, 3, 2][(c + seed) % 5] as int
		edge_hit(side, uc - length * 0.5, uc + length * 0.5, -0.1, tiers * 2.6, 0.0, 2.44)
		for t in tiers:
			var tint: String = tints[(c * 3 + t + seed) % tints.size()]
			var shell := surface(tint, "quay_steel", 0.3)
			var rib := paint("#2a3236")
			var y := t * 2.6
			sbox(side, uc, 1.22, y + 1.3, length - 0.14, 2.56, 2.44, shell)
			for k in range(1, floori(length / 1.02)):
				sbox(side, uc - length * 0.5 + k * 1.02, -0.015, y + 1.3, 0.09, 2.36, 0.04, rib)
			for yy: float in [y + 0.1, y + 2.5]:
				sbox(side, uc, -0.02, yy, length - 0.1, 0.18, 0.06, rib)
			for end: float in [-0.5, 0.5]:
				sbox(side, uc + end * (length - 0.3), -0.03, y + 1.3, 0.3, 2.56, 0.08, castings)
			if t == 1 and (c + seed) % 3 == 1:
				label(["H P L   87", "NORTHERN PACIFIC", "TRANSPAC LINES", "KESTREL  BOX"][(c + t) % 4],
					sp(side, uc, -0.06, y + 1.4), 0.62, "#e6dcc4", inward_yaw(side))
		# The back row stands a tier higher or lower so the top line is broken.
		var back := [2, 4, 3, 1, 4][(c + seed * 2) % 5] as int
		for t in back:
			var tint2: String = tints[(c + t * 2 + seed + 1) % tints.size()]
			sbox(side, uc + 1.5, 3.8, t * 2.6 + 1.3, length - 0.2, 2.56, 2.44, surface(tint2, "quay_steel", 0.3))


## Sealed tide-lock gate between two concrete pier heads.
func tide_lock(side: String, u0: float, u1: float) -> void:
	var concrete := surface("#8c978f", "sidewalk", 0.34)
	var steel := surface("#45606a", "quay_steel", 0.4)
	var rail := paint("#e0b25e")
	var dark := paint("#26343a")
	edge_hit(side, u0, u1, -2.4, 4.3)
	for pier: Array in [[u0, u0 + 2.6], [u1 - 2.6, u1]]:
		var pu: float = (pier[0] + pier[1]) * 0.5
		sbox(side, pu, 2.5, 1.0, 2.6, 7.2, 5.0, concrete)
		sbox(side, pu, 2.5, 4.68, 2.9, 0.16, 5.3, paint("#a2ab9f"))
		sbox(side, pu, 3.0, 6.1, 2.2, 2.6, 2.6, paint("#6f8279"))
		sbox(side, pu, 1.69, 6.3, 1.1, 0.6, 0.04, lit("#ffd08a"))
		sbox(side, pu, 3.0, 7.48, 2.5, 0.16, 2.9, dark)
		tube(sp(side, pu, 3.0, 7.85), 0.18, 0.3, lit("#ff5a4a"))
		for k in 5:
			sbox(side, pu, -0.01, -1.4 + k * 0.9, 0.7, 0.08, 0.04, paint("#efe6cf"))
	var a := u0 + 2.6
	var b := u1 - 2.6
	var mid := (a + b) * 0.5
	sbox(side, mid, 0.5, 0.3, b - a, 5.8, 0.6, steel)
	for k in range(0, ceili(b - a), 2):
		sbox(side, a + k + 0.5, 0.15, 0.3, 0.22, 5.8, 0.12, dark)
	for y: float in [-1.4, 0.6, 2.4]:
		sbox(side, mid, 0.14, y, b - a, 0.3, 0.16, dark)
	sbox(side, mid, 0.7, 3.25, b - a, 0.14, 1.6, surface("#8a9591", "diamond_plate", 0.4))
	for v: float in [0.05, 1.45]:
		sbox(side, mid, v, 4.2, b - a, 0.07, 0.07, rail)
		sbox(side, mid, v, 3.75, b - a, 0.05, 0.05, rail)
		for k in range(0, ceili(b - a), 3):
			sbox(side, a + k + 0.3, v, 3.75, 0.07, 0.95, 0.07, rail)
	sbox(side, mid, 0.08, -1.4, b - a, 0.5, 0.02, paint("#2f4a3a"))
	sbox(side, mid, 0.06, 1.6, 6.2, 0.9, 0.04, paint("#ded7c4"))
	label("TIDE LOCK 2  SEALED", sp(side, mid, 0.03, 1.62), 0.5, "#b2352c", inward_yaw(side))


## Concrete breakwater: a vertical inner face, a broad cap and rock armour.
func breakwater(side: String, u0: float, u1: float) -> void:
	var face := surface("#7d8984", "sidewalk", 0.34)
	var cap := surface("#98a29a", "sidewalk", 0.34)
	var timber := surface("#5f4a3c", "wood", 0.5)
	var algae := paint("#2d4537")
	var rocks: Array[Material] = [surface("#5c6663", "sidewalk", 0.4), surface("#6c736c", "sidewalk", 0.4),
		surface("#4f5958", "sidewalk", 0.4)]
	var length := u1 - u0
	var mid := (u0 + u1) * 0.5
	# A wave wall on the harbor face rises above the cap, out of jump reach
	# from the decks and crates; the cap itself is never walkable.
	edge_hit(side, u0, u1, -2.4, 3.2)
	sbox(side, mid, 1.75, -0.2, length, 4.4, 3.2, face)
	sbox(side, mid, 1.7, 2.06, length + 0.1, 0.12, 3.5, cap)
	sbox(side, mid, 0.45, 2.6, length, 1.2, 0.6, face)
	sbox(side, mid, 0.45, 3.24, length + 0.1, 0.1, 0.72, cap)
	sbox(side, mid, 0.14, -1.25, length, 0.5, 0.02, algae)
	for u in range(ceili(u0) + 2, floori(u1), 5):
		sbox(side, u, 0.08, -0.55, 0.32, 3.7, 0.16, timber)
	for u in range(ceili(u0) + 4, floori(u1), 9):
		tube(sp(side, u, 1.5, 2.5), 0.3, 0.8, paint("#2b363b"))
		tube(sp(side, u, 1.5, 2.95), 0.38, 0.12, paint("#2b363b"))
	for u in range(ceili(u0) + 8, floori(u1), 18):
		tube(sp(side, u, 2.7, 4.1), 0.09, 4.0, paint("#43545a"))
		sbox(side, u, 2.45, 6.1, 0.3, 0.18, 0.7, paint("#43545a"))
		sbox(side, u, 2.3, 6.0, 0.24, 0.05, 0.4, lit("#ffcf8c"))
	# Tumbled armour stone down to the open sea.
	var steps := floori(length / 2.4)
	for k in steps:
		for row in 3:
			var u := u0 + (k + 0.5 + (row % 2) * 0.4) * length / steps
			var seed := sin(k * 12.9898 + row * 78.233) * 43758.5453
			var jitter := seed - floorf(seed)
			var size := 2.3 + jitter * 1.1 - row * 0.2
			box(sp(side, u, 3.9 + row * 2.1 + jitter * 0.6, 1.0 - row * 1.25), Vector3.ONE * size,
				rocks[(k + row) % 3], false, Vector3(jitter * 40 - 20, jitter * 160, 25 - jitter * 50))


func breakwater_root() -> void:
	var concrete := surface("#8c978f", "sidewalk", 0.34)
	edge_hit("W", 10.0, 14.0, -2.4, 3.9)
	sbox("W", 12.0, 2.5, 0.6, 4.0, 6.4, 5.0, concrete)
	sbox("W", 12.0, 2.5, 3.86, 4.3, 0.14, 5.3, paint("#a2ab9f"))
	sbox("W", 12.0, -0.02, 2.2, 3.0, 1.0, 0.04, paint("#ded7c4"))
	label("BREAKWATER", sp("W", 12.0, -0.05, 2.42), 0.42, "#b2352c", inward_yaw("W"))
	label("NO PUBLIC ACCESS", sp("W", 12.0, -0.05, 1.98), 0.28, "#1f2a30", inward_yaw("W"))
	tube(sp("W", 12.0, 2.5, 5.6), 0.12, 3.4, paint("#43545a"))
	sbox("W", 12.0, 2.2, 7.3, 0.4, 0.2, 0.8, paint("#43545a"))
	sbox("W", 12.0, 2.0, 7.2, 0.32, 0.05, 0.5, lit("#ffcf8c"))


## Navigation light where the two breakwater arms meet.
func breakwater_head() -> void:
	var concrete := surface("#8c978f", "sidewalk", 0.34)
	var at := Vector3(-67.5, 0, 67.5)
	tube(at + Vector3.UP * -0.4, 4.2, 5.0, concrete)
	tube(at + Vector3.UP * 4.2, 1.1, 4.2, paint("#e6ddc9"), 0.8)
	tube(at + Vector3.UP * 6.9, 0.95, 1.2, paint("#b3443a"))
	tube(at + Vector3.UP * 7.9, 0.6, 0.8, lit("#7dff9a"))
	tube(at + Vector3.UP * 8.5, 0.75, 0.3, paint("#2b363b"), 0.2)


## A general-cargo ship berthed along the outer wharf. Its hull is the wall.
func freighter() -> void:
	var hull := surface("#3a4852", "quay_steel", 0.3)
	var boot := surface("#8e3b32", "quay_steel", 0.3)
	var white := paint("#e3ddcc")
	var rust := paint("#7c4a34")
	var house := surface("#d7cfba", "siding", 0.45)
	var deck := paint("#55625d")
	var crane := paint("#d6a443")
	var dark := paint("#283339")
	var window := lit("#ffd89a")
	var bridge := lit("#a9dccf")
	var side := 64.1
	var beam_w := 15.0
	var cz := side + beam_w * 0.5
	# Hull face from the transom (x -24) past the wharf corner, then the bow.
	edge_hit("S", -24.0, 64.25, -3.0, 7.1, side - EDGE, side - EDGE + 0.5)
	box(Vector3(18, 1.5, cz), Vector3(84, 9, beam_w), hull, false)
	box(Vector3(18, -2.2, cz), Vector3(84.06, 1.4, beam_w + 0.06), boot, false)
	box(Vector3(18, 5.65, side - 0.01), Vector3(84, 0.22, 0.04), white, false)
	for y: float in [0.9, 3.3]:
		box(Vector3(18, y, side - 0.01), Vector3(84, 0.06, 0.03), dark, false)
	for x in range(-18, 60, 8):
		box(Vector3(x, 2.4, side - 0.012), Vector3(0.06, 6.4, 0.03), dark, false)
	for i in 6:
		var w := beam_w * (1.0 - (i + 1) / 6.6)
		box(Vector3(61 + i * 2.0, 1.6 + i * 0.12, cz), Vector3(2.04, 9.2 + i * 0.24, w), hull, false)
		box(Vector3(61 + i * 2.0, -2.2, cz), Vector3(2.04, 1.4, w + 0.04), boot, false)
	box(Vector3(65, 6.7, cz), Vector3(12, 1.2, beam_w * 0.62), hull, false)
	for x in range(-20, 60, 5):
		var drop := 1.2 + fmod(absf(x * 0.37), 2.2)
		box(Vector3(x + 0.8, 5.45 - drop * 0.5, side - 0.015), Vector3(0.22, drop, 0.03), rust, false)
	label("NORTHERN  CROSS", Vector3(50, 4.4, side - 0.03), 1.25, "#e9e2cf", 180)
	label("PORTLAND", Vector3(-18, 4.0, side - 0.03), 0.7, "#e9e2cf", 180)
	for x in range(-22, -11, 2):
		box(Vector3(x, 2.6, side - 0.02), Vector3(0.36, 0.36, 0.04), window, false)
	box(Vector3(18, 6.0, cz), Vector3(84, 0.1, beam_w - 0.2), deck, false)
	for z: float in [side + 0.08, side + beam_w - 0.08]:
		box(Vector3(18, 6.55, z), Vector3(84, 1.1, 0.12), hull, false)
		box(Vector3(18, 7.15, z), Vector3(84, 0.1, 0.16), white, false)
	# Hatches with deck cargo, two deck cranes.
	var tints := ["#9b4a3a", "#3f6d73", "#b98a46", "#456184", "#7d8778"]
	for h in 4:
		var hx := 2.0 + h * 14.0
		box(Vector3(hx, 6.7, cz), Vector3(12, 1.4, 11), paint("#5f6e67"), false)
		var tiers := [2, 3, 1, 2][h] as int
		for row in 4:
			for t in tiers - (row % 2):
				var tint: String = tints[(h + row + t) % tints.size()]
				box(Vector3(hx, 8.7 + t * 2.6, cz - 3.66 + row * 2.44), Vector3(12.1, 2.56, 2.4),
					surface(tint, "quay_steel", 0.3), false)
	for x: float in [9.0, 37.0]:
		tube(Vector3(x, 9.5, cz - 3.0), 0.9, 7.0, crane)
		box(Vector3(x, 13.6, cz - 3.0), Vector3(2.6, 2.0, 2.4), crane, false)
		box(Vector3(x - 0.6, 13.7, cz - 4.22), Vector3(1.2, 0.8, 0.04), window, false)
		beam(Vector3(x, 13.0, cz - 3.0), Vector3(x + 15.0, 23.0, cz - 1.0), 0.6, crane)
		beam(Vector3(x + 15.0, 23.0, cz - 1.0), Vector3(x + 15.0, 14.0, cz - 1.0), 0.04, dark)
	# Stern accommodation house, bridge and funnel.
	for t in 4:
		var inset := t * 0.6
		var y := 6.0 + t * 3.0
		var depth := 12.0 - inset * 0.6
		box(Vector3(-17.0 + inset * 0.5, y + 1.5, cz), Vector3(12.0 - inset, 3.0, depth), house, false)
		var face_z := cz - depth * 0.5 - 0.02
		for k in 6:
			var wx := -21.6 + inset * 0.5 + k * 1.7
			var on := (k * 3 + t * 5) % 7 < 3
			box(Vector3(wx, y + 1.7, face_z), Vector3(0.9, 0.7, 0.04), window if on else dark, false)
	box(Vector3(-16.5, 19.0, cz), Vector3(10.6, 2.0, 16.6), house, false)
	box(Vector3(-16.5, 19.2, cz - 8.31), Vector3(10.0, 0.9, 0.04), bridge, false)
	box(Vector3(-11.18, 19.2, cz), Vector3(0.04, 0.9, 10.0), bridge, false)
	box(Vector3(-16.5, 20.1, cz), Vector3(11.4, 0.22, 17.0), dark, false)
	tube(Vector3(-20.5, 23.0, cz + 1.5), 1.7, 6.0, house)
	tube(Vector3(-20.5, 24.3, cz + 1.5), 1.72, 1.3, paint("#b3443a"))
	tube(Vector3(-20.5, 26.1, cz + 1.5), 1.74, 0.7, dark)
	box(Vector3(-15.0, 22.5, cz), Vector3(0.25, 5.0, 0.25), dark, false)
	box(Vector3(-15.0, 23.6, cz), Vector3(0.2, 0.2, 3.4), dark, false)
	box(Vector3(-15.0, 23.6, cz - 1.7), Vector3(0.3, 0.3, 0.3), lit("#ff4c44"), false)
	box(Vector3(-15.0, 23.6, cz + 1.7), Vector3(0.3, 0.3, 0.3), lit("#4cff7c"), false)
	box(Vector3(-15.0, 25.15, cz), Vector3(0.3, 0.3, 0.3), lit("#fff4d8"), false)
	box(Vector3(66.0, 12.0, cz), Vector3(0.3, 10.0, 0.3), dark, false)
	box(Vector3(66.0, 17.1, cz), Vector3(0.32, 0.32, 0.32), lit("#fff4d8"), false)
	# Accommodation ladder hoisted clear of the quay: the ship is closed too.
	beam(Vector3(-8.0, 6.6, side - 0.3), Vector3(2.0, 3.6, side - 0.3), 0.7, paint("#8f9a96"))
	# Quayside fenders, bollards and mooring lines.
	for x in range(-20, 64, 11):
		tube(Vector3(x, 0.3, 64.0), 0.42, 2.6, paint("#1f2427"), 1, false, Vector3(0, 0, 90))
	for x: float in [-16.0, 8.0, 32.0, 56.0]:
		tube(Vector3(x, 0.4, 62.9), 0.32, 0.8, paint("#2b363b"), 1, true)
		tube(Vector3(x, 0.85, 62.9), 0.42, 0.12, paint("#2b363b"))
		for dx: float in [-6.0, 6.0]:
			beam(Vector3(x, 0.8, 62.9), Vector3(x + dx, 6.7, side + 0.1), 0.07, paint("#c9b88e"))


func rail_yard() -> void:
	var iron := paint("#3b3a39")
	var ties := surface("#4d3f34", "wood", 0.5)
	var ballast := surface("#6f6a60", "dirt_trail", 0.4)
	for z: float in [-67.5, -72.0]:
		box(Vector3(0, -0.04, z), Vector3(240, 0.1, 3.4), ballast, false)
		for r: float in [-0.72, 0.72]:
			box(Vector3(0, 0.12, z + r), Vector3(240, 0.12, 0.1), iron, false)
		for x in range(-80, 81, 3):
			box(Vector3(x, 0.03, z), Vector3(0.4, 0.08, 2.5), ties, false)
	var tints := ["#7c3a2e", "#5e4632", "#3f6461", "#a98c3e", "#6b3d36"]
	var marks := ["H P T  1987", "N P R R", "SOO LINE", "B N  7741", "COLD BOX"]
	for i in 9:
		var x := -61.0 + i * 15.2
		var tint: String = tints[i % tints.size()]
		boxcar(Vector3(x, 0, -67.5), surface(tint, "quay_steel", 0.32), paint("#2a2d2c"), marks[i % marks.size()] if i % 3 == 1 else "")
	for x: float in [-48.0, -33.0, 20.0, 35.0, 50.0]:
		tank_car(Vector3(x, 0, -72.0))
	tube(Vector3(-76, 2.5, -69.8), 0.1, 5.0, paint("#2b363b"))
	box(Vector3(-76, 4.9, -69.7), Vector3(0.6, 0.9, 0.3), paint("#1b2226"), false)
	box(Vector3(-76, 5.1, -69.53), Vector3(0.3, 0.3, 0.05), lit("#ff4c3c"), false)


func boxcar(at: Vector3, shell: Material, rib: Material, mark: String) -> void:
	var dark := paint("#1d2326")
	box(at + Vector3(0, 0.95, 0), Vector3(14.2, 0.4, 2.6), dark, false)
	box(at + Vector3(0, 3.2, 0), Vector3(14.0, 4.1, 3.05), shell, false)
	box(at + Vector3(0, 5.32, 0), Vector3(14.1, 0.16, 3.15), rib, false)
	for k in range(1, 12):
		box(at + Vector3(-7.0 + k * 1.17, 3.2, 1.54), Vector3(0.1, 3.9, 0.04), rib, false)
	box(at + Vector3(0, 2.9, 1.57), Vector3(3.0, 3.4, 0.05), rib, false)
	if mark:
		label(mark, at + Vector3(-4.2, 4.3, 1.6), 0.55, "#e7dcc0")
	for dx: float in [-5.0, 5.0]:
		box(at + Vector3(dx, 0.55, 0), Vector3(2.6, 0.5, 2.2), dark, false)
		for w: float in [-0.75, 0.75]:
			tube(at + Vector3(dx + w, 0.45, 0), 0.42, 2.2, dark, 1, false, Vector3(90, 0, 0))


func tank_car(at: Vector3) -> void:
	var dark := paint("#1d2326")
	var shell := surface("#2f3a3d", "quay_steel", 0.3)
	box(at + Vector3(0, 0.95, 0), Vector3(13.0, 0.35, 2.4), dark, false)
	tube(at + Vector3(0, 2.6, 0), 1.45, 12.6, shell, 1, false, Vector3(0, 0, 90))
	tube(at + Vector3(0, 4.2, 0), 0.5, 0.5, dark)
	box(at + Vector3(0, 2.6, 1.46), Vector3(1.4, 1.0, 0.04), paint("#d7a845"), false)
	for dx: float in [-4.6, 4.6]:
		box(at + Vector3(dx, 0.55, 0), Vector3(2.4, 0.5, 2.0), dark, false)


func container_block(origin: Vector3, rows: int, cols: int, seed: int, along_z: bool) -> void:
	var tints := ["#9b4a3a", "#3f6d73", "#b98a46", "#456184", "#7d8778", "#8a5b3e"]
	for r in rows:
		for c in cols:
			var tiers := 1 + (r * 5 + c * 3 + seed) % 4
			for t in tiers:
				var tint: String = tints[(r + c * 2 + t + seed) % tints.size()]
				var offset := Vector3(r * 2.6, 0, c * 12.6) if along_z else Vector3(c * 12.6, 0, r * 2.6)
				var size := Vector3(2.44, 2.56, 12.2) if along_z else Vector3(12.2, 2.56, 2.44)
				box(origin + offset + Vector3.UP * (t * 2.6 + 1.3), size, surface(tint, "quay_steel", 0.3), false)


## Twin-leg quayside crane silhouette for the far skyline.
func ship_crane(at: Vector3, yaw: float) -> void:
	var frame := paint("#8a5a3c")
	var basis := Basis(Vector3.UP, deg_to_rad(yaw))
	for lx: float in [-8.0, 8.0]:
		for lz: float in [-6.0, 6.0]:
			beam(at + basis * Vector3(lx, 0, lz), at + basis * Vector3(lx, 30, lz), 0.9, frame)
		beam(at + basis * Vector3(lx, 30, -6), at + basis * Vector3(lx, 30, 6), 0.8, frame)
	beam(at + basis * Vector3(-8, 31, 0), at + basis * Vector3(8, 31, 0), 1.2, frame)
	beam(at + basis * Vector3(0, 31, -34), at + basis * Vector3(0, 31, 22), 1.4, frame)
	beam(at + basis * Vector3(0, 31, 0), at + basis * Vector3(0, 40, 4), 0.6, frame)
	box(at + basis * Vector3(0, 28.5, -2), Vector3(3, 2.4, 3), paint("#d7cfba"), false, Vector3(0, yaw, 0))
	tube(at + basis * Vector3(0, 40.4, 4), 0.35, 0.5, lit("#ff4c44"))
	tube(at + basis * Vector3(0, 31.9, -34), 0.3, 0.4, lit("#ff4c44"))


func east_yard() -> void:
	var paving := surface("#5f6c69", "asphalt", 0.22)
	box(Vector3(107.2, -0.55, 0.25), Vector3(86, 1, 127.5), paving)
	container_block(Vector3(71.5, 0, -58), 4, 2, 1, true)
	container_block(Vector3(71.5, 0, -12), 4, 1, 2, true)
	container_block(Vector3(71.5, 0, 38), 4, 2, 4, true)
	container_block(Vector3(84.0, 0, -58), 3, 2, 3, true)
	container_block(Vector3(84.0, 0, 2), 3, 3, 5, true)
	ship_crane(Vector3(122, 0, -38), 90)
	ship_crane(Vector3(124, 0, 24), 90)
	# Transit shed closing the view down the east service road.
	var shed := surface("#6f817b", "quay_steel", 0.3)
	box(Vector3(108, 5, -25), Vector3(14, 10, 46), shed, false)
	box(Vector3(108, 10.2, -25), Vector3(14.6, 0.4, 46.6), paint("#3a4a4f"), false)
	box(Vector3(100.97, 3.0, -25), Vector3(0.06, 6.0, 7.0), lit("#ffcf8c"), false)
	box(Vector3(100.95, 8.0, -25), Vector3(0.06, 1.3, 16.0), paint("#2a3a3f"), false)
	label("TRANSIT SHED 5", Vector3(100.9, 8.0, -25), 1.0, "#ffe1a4", -90)
	for z in range(-44, -6, 4):
		box(Vector3(100.96, 7.0, z), Vector3(0.05, 0.5, 2.0), lit("#d4a46f") if posmod(z, 8) == 0 else paint("#26343a"), false)


func west_sheds() -> void:
	var paving := surface("#5f6c69", "asphalt", 0.22)
	box(Vector3(-107.2, -0.55, -27), Vector3(86, 1, 73), paving)
	var store := surface("#6f817b", "quay_steel", 0.3)
	var roof := paint("#3a4a4f")
	box(Vector3(-77, 4.5, -49), Vector3(14, 9, 26), store, false)
	box(Vector3(-77, 9.15, -49), Vector3(14.6, 0.35, 26.6), roof, false)
	box(Vector3(-69.97, 7.4, -49), Vector3(0.05, 1.2, 18), paint("#2a3a3f"), false)
	label("ICE CO.  COLD STORE", Vector3(-69.92, 7.4, -49), 0.95, "#ffe1a4", 90)
	for z in range(-60, -38, 3):
		box(Vector3(-69.96, 4.6, z), Vector3(0.05, 0.6, 1.6), lit("#d4a46f") if posmod(z, 9) == 0 else paint("#26343a"), false)
	box(Vector3(-76, 3.2, -4), Vector3(12, 6.4, 22), surface("#8a6a52", "siding", 0.45), false)
	for side: float in [-1, 1]:
		box(Vector3(-76 + side * 3.1, 7.0, -4), Vector3(6.8, 0.3, 22.6), paint("#4d5b5a"), false, Vector3(0, 0, -side * 18))
	box(Vector3(-69.97, 2.0, -4), Vector3(0.05, 4.0, 5.0), paint("#3a4a4f"), false)
	box(Vector3(-69.96, 4.7, -4), Vector3(0.05, 0.4, 3.0), lit("#ffcf8c"), false)
	label("NET  AND  TWINE", Vector3(-69.92, 5.4, -4), 0.7, "#ffe1a4", 90)
	# Loading door where the west road meets the existing cold-store block.
	box(Vector3(-87.95, 2.5, -25), Vector3(0.06, 5.0, 7.0), lit("#f3c27c"), false)
	box(Vector3(-87.92, 5.8, -25), Vector3(0.06, 1.2, 14.0), paint("#2a3a3f"), false)
	label("COLD STORAGE 2", Vector3(-87.88, 5.8, -25), 0.9, "#ffe1a4", 90)
	box(Vector3(-82, 1.3, -34.5), Vector3(12.2, 2.6, 2.44), surface("#456184", "quay_steel", 0.3), false)


func cargo_ship(base: Vector3, yaw: float, length: float, hull: Material, cabin: Material, steel: Material, lamps: Material) -> void:
	var rot := Vector3(0, yaw, 0)
	var basis := Basis.from_euler(rot * PI / 180.0)
	var beam_width := length * 0.18
	var stern := base - basis.x * length * 0.34
	box(base + Vector3.UP * 1.8, Vector3(length * 0.84, 3.6, beam_width), hull, false, rot)
	for i in 3:
		box(base + basis * Vector3(length * (0.43 + i * 0.03), 1.9, 0), Vector3(length * 0.04, 3.8, beam_width * (0.7 - i * 0.22)), hull, false, rot)
	box(stern + Vector3.UP * 5.6, Vector3(beam_width * 0.8, 4.0, beam_width * 0.9), cabin, false, rot)
	box(stern + basis * Vector3(-beam_width * 0.41, 6.4, 0), Vector3(0.1, 0.6, beam_width * 0.7), lamps, false, rot)
	box(stern + basis * Vector3(beam_width * 0.41, 6.4, 0), Vector3(0.1, 0.6, beam_width * 0.7), lamps, false, rot)
	box(stern + basis * Vector3(-2.0, 9.0, 0), Vector3(1.6, 3.0, 1.8), steel, false, rot)
	for i in 3:
		box(base + basis * Vector3(length * (-0.1 + i * 0.17), 4.6, 0), Vector3(length * 0.14, 2.0, beam_width * 0.86), cabin if i == 1 else hull, false, rot)
	box(base + basis * Vector3(length * 0.38, 9.0, 0), Vector3(0.25, 8.0, 0.25), steel, false, rot)
	box(base + basis * Vector3(length * 0.38, 13.1, 0), Vector3(0.4, 0.4, 0.4), lamps, false)


func open_water() -> void:
	var rust := surface("#6b3a33", "quay_steel", 0.25)
	var grey := surface("#56656a", "quay_steel", 0.25)
	var cabin := paint("#cfc6b2")
	var iron := paint("#2b363b")
	var lamps := lit("#ffd89a")
	cargo_ship(Vector3(-40, -2.7, 150), 8, 70, rust, cabin, iron, lamps)
	cargo_ship(Vector3(55, -2.7, 172), -12, 84, grey, cabin, iron, lamps)
	cargo_ship(Vector3(-128, -2.7, 92), 74, 52, grey, cabin, iron, lamps)
	# A tug standing off the breakwater.
	box(Vector3(-84, -1.7, 44), Vector3(4.2, 2.2, 10), rust, false, Vector3(0, 12, 0))
	box(Vector3(-84, 0.6, 45), Vector3(3.2, 2.4, 3.6), cabin, false, Vector3(0, 12, 0))
	box(Vector3(-84, 1.0, 43.2), Vector3(2.6, 0.5, 0.06), lamps, false, Vector3(0, 12, 0))
	var red := surface("#a4584d", "quay_steel", 0.28)
	var green := surface("#4d8c62", "quay_steel", 0.28)
	for i in 6:
		var p := Vector3(-104 + i * 18, -2.6, 92 + sin(i * 1.3) * 3)
		tube(p + Vector3.UP * 0.35, 0.8, 0.8, red if i % 2 == 0 else green, 0.7)
		tube(p + Vector3.UP * 1.4, 0.22, 1.4, paint("#a9aa8e"), 0.7)
		tube(p + Vector3.UP * 2.2, 0.2, 0.2, lit("#ff6a5a") if i % 2 == 0 else lit("#7dff9a"))
	# Headland with the harbor lighthouse across the outer roads.
	var cliff: Array[Material] = [surface("#3f4a48", "sidewalk", 0.3), surface("#4a524c", "sidewalk", 0.3)]
	for i in 12:
		var p := Vector3(-180 + sin(i * 0.9) * 10, -4, 40 + i * 14)
		box(p, Vector3(46, 14 + (i % 4) * 3.0, 18), cliff[i % 2], false, Vector3(0, i * 23, 4))
	for i in 10:
		var p := Vector3(-168 + sin(i * 2.1) * 8, 6.5, 50 + i * 15)
		tube(p + Vector3.UP * 3.0, 2.2, 6.0, paint("#24403a"), 0.0)
	var keeper := Vector3(-160, 4, 118)
	tube(keeper + Vector3.UP * 9, 2.4, 18, paint("#eee4d0"), 0.8)
	tube(keeper + Vector3.UP * 12, 2.3, 2.0, paint("#b3443a"), 0.97)
	tube(keeper + Vector3.UP * 19.0, 1.8, 2.0, lit("#fff1c0"))
	tube(keeper + Vector3.UP * 20.6, 2.1, 1.2, iron, 0.1)
	box(keeper + Vector3(5, 1.5, 0), Vector3(7, 3, 5), paint("#e2d8c2"), false)
	box(keeper + Vector3(5, 3.3, 0), Vector3(7.4, 0.5, 5.4), paint("#7b3b34"), false)


## Hills and a scatter of town lights at the edge of the fog.
func hinterland() -> void:
	var hill: Array[Material] = [paint("#1f2c30"), paint("#243438"), paint("#1b272b")]
	var lights: Array[Material] = [lit("#ffcf8c"), lit("#ffe2b0"), lit("#9fd6ff")]
	for i in 9:
		var a := lerpf(-2.6, -0.55, i / 8.0)
		var p := Vector3(cos(a) * 240.0, -2, sin(a) * 240.0)
		tube(p + Vector3.UP * 14, 70 + (i % 3) * 12, 32 + (i % 4) * 7, hill[i % 3], 0.35)
	for i in 5:
		var p := Vector3(250, -2, -140 + i * 60)
		tube(p + Vector3.UP * 12, 60, 28 + (i % 3) * 6, hill[i % 3], 0.35)
	for i in 80:
		var seed := sin(i * 91.7) * 43758.5453
		var r := seed - floorf(seed)
		var a := lerpf(-2.5, -0.65, r)
		var d := 148.0 + fmod(i * 37.0, 18.0)
		var p := Vector3(cos(a) * d, 1.5 + fmod(i * 13.0, 7.0), sin(a) * d)
		box(p, Vector3(2.0, 1.2, 2.0), lights[i % 3], false)


## Inside-the-fence clutter along the emptiest edge strips. These are solid,
## sit clear of every spawn point and are part of the baked navmesh.
func edge_yards() -> void:
	section("EdgeYards")
	var drums: Array[Material] = [paint("#3a6d85"), paint("#9b4a3a"), paint("#b98a46")]
	# Container on a trailer chassis parked along the railhead fence.
	box(Vector3(-57, 0.75, -62.2), Vector3(12.0, 0.3, 2.3), paint("#283339"))
	box(Vector3(-57, 2.2, -62.2), Vector3(12.2, 2.6, 2.44), surface("#456184", "quay_steel", 0.3))
	for x: float in [-61.5, -60.3, -53.0]:
		for z: float in [-63.2, -61.2]:
			tube(Vector3(x, 0.45, z), 0.45, 0.35, paint("#1d2326"), 1, false, Vector3(90, 0, 0))
	for at: Vector3 in [Vector3(-28, 0, -62), Vector3(-30.3, 0, -62.1), Vector3(21, 0, -62),
			Vector3(47, 0, -62), Vector3(61.8, 0, -59), Vector3(-61.8, 0, -7), Vector3(61.8, 0, -5),
			Vector3(26, 0, 61.8), Vector3(-16, 0, 61.6)]:
		freight_stack(at, posmod(int(at.x), 2) == 0)
	for at: Vector3 in [Vector3(-26, 0, -62.6), Vector3(50, 0, -62.5), Vector3(-62.4, 0, -36),
			Vector3(62.5, 0, 41), Vector3(29, 0, 62.4)]:
		for k in 3:
			var p := at + Vector3((k % 2) * 0.66, 0, (k / 2) * 0.66)
			tube(p + Vector3.UP * 0.45, 0.3, 0.9, drums[k], 1, true)
	model("roads", "dumpster", Vector3(30, 0, -62.4), 2.7)
	model("cars", "sedan", Vector3(61.2, 0, -55), 4.2, 90)
	model("cars", "police", Vector3(-61.0, 0, 4), 4.2, 0)
	# Coiled mooring lines and net heaps on the wharf (flat, walkable).
	for at: Vector3 in [Vector3(14, 0, 62.2), Vector3(-6, 0, 61.8), Vector3(40, 0, 62.3)]:
		tube(at + Vector3.UP * 0.08, 0.7, 0.16, paint("#c9b88e"), 0.7)
		tube(at + Vector3(1.5, 0.12, 0.2), 0.9, 0.24, paint("#4f6b5d"), 0.5)


## Bake a Kenney model's surfaces straight into the current part's batches:
## no per-model nodes, no shadows, shared materials.
func baked_model(kit: String, id: String, at: Vector3, length: float, yaw := 0.0, tint := "") -> void:
	var item := (load("res://assets/kenney/%s/%s.glb" % [kit, id]) as PackedScene).instantiate() as Node3D
	var found: Array = item.find_children("*", "MeshInstance3D", true, false)
	if item is MeshInstance3D:
		found.append(item)
	var pieces := []
	var bounds := AABB()
	for mi: MeshInstance3D in found:
		var xf := Transform3D.IDENTITY
		var node: Node = mi
		while node != item:
			xf = (node as Node3D).transform * xf
			node = node.get_parent()
		var piece_bounds: AABB = xf * mi.get_aabb()
		bounds = bounds.merge(piece_bounds) if bounds.has_volume() else piece_bounds
		pieces.append([mi, xf])
	var factor := length / maxf(bounds.size.x, bounds.size.z)
	var offset := Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	var place := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)).scaled(Vector3.ONE * factor), at) \
		* Transform3D(Basis.IDENTITY, -offset)
	var key := "kenney/%s/%s" % [kit, tint]
	if not materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = load("res://assets/kenney/%s/Textures/colormap.png" % kit)
		m.albedo_color = Color(tint) if tint else Color.WHITE
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		materials[key] = m
	var mat: Material = materials[key]
	if not batches.has(part):
		batches[part] = {}
	for index in pieces.size():
		var mesh := (pieces[index][0] as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var mesh_key := "%s/%s/%d/%d" % [kit, id, index, s]
			if not kenney_meshes.has(mesh_key):
				var single := ArrayMesh.new()
				single.add_surface_from_arrays(mesh.surface_get_primitive_type(s), mesh.surface_get_arrays(s))
				kenney_meshes[mesh_key] = single
			var batch_key := "%s_%s" % [mesh_key, mat.get_instance_id()]
			if not batches[part].has(batch_key):
				batches[part][batch_key] = [kenney_meshes[mesh_key], mat, []]
			batches[part][batch_key][2].append(place * (pieces[index][1] as Transform3D))
	item.free()
