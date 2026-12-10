class_name ThrowRules
extends Resource
## 玩家与 NPC 共用的投掷参数。重量均取商品资源的实际千克数。

@export_group("蓄力与飞行")
## 按住多久从放下切换为投掷。
@export_range(0.0, 2.0, 0.01, "suffix:s") var hold_seconds := 0.25
## 越过长按阈值后从零蓄到满的时间。
@export_range(0.01, 5.0, 0.01, "suffix:s") var charge_seconds := 0.60
@export_range(1.0, 2000.0, 1.0, "or_greater", "suffix:px/s") var base_speed := 160.0 / 0.45
@export_range(0.01, 5.0, 0.01, "suffix:s") var flight_seconds := 0.45
@export_range(0.0, 512.0, 1.0, "suffix:px") var peak_height := 36.0
@export_range(0.0, 2.0, 0.01) var initial_speed_ratio := 0.75
@export_range(0.0, 2.0, 0.01) var charge_speed_gain := 0.45
## 每多一千克增加的速度分母；0.5 kg 是基准重量。
@export_range(0.0, 1.0, 0.01) var weight_drag := 0.08
@export_range(0.0, 1.0, 0.01) var cart_inertia := 0.35

@export_group("命中眩晕")
@export_range(0.0, 5.0, 0.05, "suffix:s") var base_stun := 0.35
@export_range(0.0, 5.0, 0.05, "suffix:s") var weight_stun := 0.75
@export_range(0.0, 2.0, 0.05) var stun_speed_offset := 0.75
@export_range(0.0, 2.0, 0.05) var stun_speed_gain := 0.25
## 命中相对速度除以基准速度后的取值区间。X 为下限，Y 为上限。
@export var hit_speed_limits := Vector2(0.3, 1.5)
## 最短与最长眩晕时间（秒）。
@export var stun_limits := Vector2(0.5, 2.5)

@export_group("命中掉落")
@export_range(0.0, 100.0, 0.1, "or_greater", "suffix:kg") var heavy_weight := 5.0
## 随机掉落件数，包含两端。
@export var light_drops := Vector2i(1, 3)
@export var heavy_drops := Vector2i(2, 4)


func charge_at(held_seconds: float) -> float:
	return clampf((held_seconds - hold_seconds) / charge_seconds, 0.0, 1.0)


func speed(weight: float, charge: float) -> float:
	return base_speed * (initial_speed_ratio + charge_speed_gain * clampf(charge, 0.0, 1.0)) / (1.0 + weight_drag * (weight - 0.5))


func velocity(direction: Vector2, weight: float, charge: float, cart_velocity: Vector2) -> Vector2:
	return direction.normalized() * speed(weight, charge) + cart_inertia * cart_velocity


static func arc_offset(travel: Vector2, progress: float, height: float) -> Vector2:
	return travel * progress + Vector2.UP * (4.0 * height * progress * (1.0 - progress))


static func ground_point(point: Vector2, bounds: Rect2) -> Vector2:
	return point.clamp(bounds.position, bounds.end) if bounds.has_area() else point


## 从边界内出发，返回直线首次抵达场地边界时的飞行进度。
static func ground_travel_fraction(origin: Vector2, travel: Vector2, bounds: Rect2) -> float:
	var end := origin + travel
	var clipped := ground_point(end, bounds)
	var fraction := 1.0
	if clipped.x != end.x and travel.x != 0.0:
		fraction = minf(fraction, (clipped.x - origin.x) / travel.x)
	if clipped.y != end.y and travel.y != 0.0:
		fraction = minf(fraction, (clipped.y - origin.y) / travel.y)
	return clampf(fraction, 0.0, 1.0)


func stun_seconds(weight: float, relative_velocity: Vector2) -> float:
	var hit_speed := clampf(relative_velocity.length() / base_speed, hit_speed_limits.x, hit_speed_limits.y)
	var seconds := (base_stun + weight_stun * log(1.0 + weight)) * (stun_speed_offset + stun_speed_gain * hit_speed)
	return clampf(seconds, stun_limits.x, stun_limits.y)


func drop_range(weight: float, available: int) -> Vector2i:
	var limits := heavy_drops if weight >= heavy_weight else light_drops
	return Vector2i(clampi(mini(limits.x, limits.y), 0, available), clampi(maxi(limits.x, limits.y), 0, available))
