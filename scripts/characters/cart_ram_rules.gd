class_name CartRamRules
extends Resource
## 玩家与 NPC 共享的购物车碰撞规则。速度单位为像素/秒。

enum Outcome { GRAZE, STUN, BOTH_SLIDE, ATTACKER_SLIDES }

@export_group("冲击力")
## 速度除以此值后参与轻蹭判定和冲击力计算。
@export_range(1.0, 2000.0, 1.0, "or_greater", "suffix:px/s") var reference_speed := 450.0
## 相对速度和各车朝内速度共用的归一化上限。
@export_range(1.0, 5.0, 0.05) var speed_cap := 1.5
## 静止时每单位质量的冲击力。
@export_range(0.01, 3.0, 0.01) var resting_inertia := 0.6
## 归一化接近速度低于此值时仅发生普通物理碰撞。
@export_range(0.0, 1.0, 0.01) var minimum_speed_ratio := 0.35
## 主动车与守方的冲击力之比达到此值时撞晕守方。
@export_range(1.01, 3.0, 0.01) var win_ratio := 1.15
## 主动车与守方的冲击力之比低于此值时仅主动方被挤开。
@export_range(0.0, 1.0, 0.01) var even_ratio := 0.87

@export_group("冲撞眩晕")
## 按冲击力与速度追加眩晕前的基础秒数。
@export_range(0.0, 5.0, 0.05, "suffix:s") var base_seconds := 0.5
## 冲击力优势的自然对数每增加 1，附加的眩晕秒数。
@export_range(0.0, 5.0, 0.05, "suffix:s") var advantage_seconds := 0.55
## 归一化接近速度每增加 1，附加的眩晕秒数。
@export_range(0.0, 5.0, 0.05, "suffix:s") var speed_seconds := 0.6
## 成功冲撞的最短眩晕时长。
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var minimum_seconds := 0.6
## 成功冲撞的最长眩晕时长。
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var maximum_seconds := 2.5

@export_group("切线侧滑")
## 势均力敌时，两车新增的相对切向速度占接近速度的比例。
@export_range(0.0, 1.0, 0.01) var mutual_slide_ratio := 0.24
## 主动方处于劣势时，附加切向速度占接近速度的比例。
@export_range(0.0, 1.0, 0.01) var weak_slide_ratio := 0.5
## 沿法线增加的分离速度占接近速度的比例，避免正面接触时卡住。
@export_range(0.0, 0.5, 0.01) var separation_ratio := 0.05


func normalized_speed(speed: float) -> float:
	return clampf(speed / reference_speed, 0.0, speed_cap)


func leads(own_mass: float, other_mass: float, own_approach: float, other_approach: float) -> bool:
	var own_in := maxf(0.0, own_approach)
	var other_in := maxf(0.0, other_approach)
	if is_equal_approx(own_in, other_in):
		return own_mass >= other_mass
	return own_in > other_in


func power_ratio(own_mass: float, other_mass: float, own_approach: float, other_approach: float) -> float:
	var own_power := own_mass * (resting_inertia + normalized_speed(own_approach))
	var other_power := other_mass * (resting_inertia + normalized_speed(other_approach))
	return own_power / other_power


func outcome(closing: float, ratio: float) -> Outcome:
	if closing <= 0.0 or normalized_speed(closing) < minimum_speed_ratio:
		return Outcome.GRAZE
	if ratio >= win_ratio:
		return Outcome.STUN
	if ratio >= even_ratio:
		return Outcome.BOTH_SLIDE
	return Outcome.ATTACKER_SLIDES


func stun_duration(closing: float, ratio: float) -> float:
	var seconds := base_seconds + advantage_seconds * log(ratio) + speed_seconds * normalized_speed(closing)
	return clampf(seconds, minf(minimum_seconds, maximum_seconds), maxf(minimum_seconds, maximum_seconds))
