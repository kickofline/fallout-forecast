class_name WeaponData
extends Resource
## Tuning for one weapon (WeaponData.tres in the design doc).

enum Kind { HITSCAN, FLARE, GRENADE, ROCKET, PLACE, USE }
enum Mechanic {
	NONE, PIN, HUNT, WASH, SALT, ZAP, BURN, REEL, GUST, SUPPRESS,
	HEAL, PATCH, UMBRELLA, BLEACH_BOMB, BAIT_RADIO, SANDBAG, LIGHTNING_ROD,
}

const _MECHANICS: Dictionary[String, Mechanic] = {
	"pin": Mechanic.PIN, "hunt": Mechanic.HUNT, "wash": Mechanic.WASH,
	"salt": Mechanic.SALT, "zap": Mechanic.ZAP, "burn": Mechanic.BURN,
	"reel": Mechanic.REEL, "gust": Mechanic.GUST, "suppress": Mechanic.SUPPRESS,
	"heal": Mechanic.HEAL, "patch": Mechanic.PATCH, "umbrella": Mechanic.UMBRELLA,
	"bleach_bomb": Mechanic.BLEACH_BOMB, "bait_radio": Mechanic.BAIT_RADIO,
	"sandbag": Mechanic.SANDBAG, "lightning_rod": Mechanic.LIGHTNING_ROD,
}

@export var mechanic := ""
@export var charge_time := 0.0
@export var critical_bonus := 1.0
@export var shot_sound := ""
@export var display_name := "Weapon"
@export var kind: Kind = Kind.HITSCAN
@export var model: PackedScene

@export_group("Damage")
@export var damage := 10.0
@export var pellets := 1
@export var spread_degrees := 1.0
@export var max_range := 50.0
@export var knockback := 0.0

@export_group("Handling")
@export var fire_interval := 0.2
@export var automatic := false
@export var mag_size := 6
@export var reserve_ammo := 30
@export var reload_time := 2.0
@export var shell_reload := false
@export var recoil_degrees := 0.6
@export var burst_spread := 0.0

@export_group("Projectile")
@export var deploy_sound := ""
@export var blast_sound := "explosion"
@export var fuse := 0.0
@export var projectile_speed := 30.0
@export var projectile_gravity := 1.0
@export var effect_radius := 5.0
@export var effect_time := 1.6

@export_group("Cursed")
@export var held_suit_drain := 0.0
@export var pierce := 0
@export var pull_radius := 0.0
@export var lucky_kill_chance := 0.0
@export var jam_chance := 0.0
@export var jam_time := 2.0
@export var cursed := false

@export_group("Viewmodel")
@export var view_position := Vector3(0.28, -0.26, -0.5)
@export var view_rotation_degrees := Vector3.ZERO
@export var view_scale := 1.0
@export var muzzle := Vector3(0, 0.06, -0.45)
@export var tracer_color := Color(1.0, 0.85, 0.4)
@export var gun_model := ""

@export_group("Sights")
@export var sight := ""
@export var ads_fov := 52.0
@export var ads_eye_relief := 0.32

func mechanic_kind() -> Mechanic:
	return _MECHANICS[mechanic] if _MECHANICS.has(mechanic) else Mechanic.NONE

func make_model() -> Node3D:
	return GunModels.build(gun_model) if not gun_model.is_empty() else (model.instantiate() as Node3D if model != null else null)
