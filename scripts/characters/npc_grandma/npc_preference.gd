class_name NpcPreference
extends Resource

## 用于查找与调试记录的内部标签。
@export var tag := ""
## 角色的默认名字，也是市场对局的随机名字来源。
@export var nickname := "老奶"
## 用于头顶标签和指引线的识别色。
@export var color := Color.WHITE

@export_group("角色外观")
## 共用 32 × 32 画布，可独立更换。留空时使用角色场景的默认贴图。
@export var outfit_texture: Texture2D
@export var cart_texture: Texture2D

@export_group("抢货")
## 0 优先选最近的货，1 优先选省钱最多的货。所有性格都会考虑能提高整车收益的换货机会。
@export_range(0.0, 1.0, 0.01) var value_bias := 0.5
## 按商品附近实际已有的购物车评估拥挤程度。负值倾向避开人群，正值倾向参与争抢。
@export_range(-1.0, 1.0, 0.01) var crowd_bias := 0.0
## 护货倾向。值越高，载货时越早避开逼近的车辆，也越不愿冒险进入交战区。攻击性高于此值时会尝试有把握的反击。
@export_range(0.0, 1.0, 0.01) var guard_bias := 0.5
## 新目标的评分至少高出多少才改道。失效的目标会立即放弃。
@export_range(0.0, 0.3, 0.01) var switch_margin := 0.1

@export_group("攻击偏好")
## 近距离僵持或争夺领先位置时，压低对手的 1 元促销价值，相当于自己赚多少元。
## 设为 0 只考虑自己的净收益。
@export_range(0.0, 2.0, 0.05) var pressure_weight := 0.5
## 有可获利地货时，抢夺预计每秒净收益至少要达到最佳地货的多少倍。
@export_range(1.0, 5.0, 0.1, "or_greater") var raid_goods_ratio := 1.5
## 每多一辆已在目标身边参战的第三方车辆，主动进攻评分乘以此值。
@export_range(0.0, 1.0, 0.05) var third_party_factor := 0.5
## 同时影响冲撞和投掷与抢货竞争时的评分。0 从不主动攻击，0.5 使用原始评分，1 将攻击评分加倍。
@export_range(0.0, 1.0, 0.01) var aggression := 0.5
## 地面售罄时，缺货会增加多少进攻意愿。1 为默认强度；0 只做原有范围内的机会攻击。主动攻击性为 0 时仍然避战。
@export_range(0.0, 2.0, 0.05) var scarcity_pressure := 1.0
## 为对手打分时，0 优先距离近的车，1 优先考虑货物价值及对手的预计排名。中间值兼顾两者。
@export_range(0.0, 1.0, 0.01) var target_value_bias := 1.0

@export_group("对撞")
## 主动冲撞的倾向，0 表示从不主动冲撞。
@export_range(0.0, 1.0, 0.01) var ram_bias := 0.4
## 判断是否主动冲撞时预留的速度余量。0.2 表示用预计朝内速度除以 1.2 再判断胜算。
@export_range(0.0, 0.5, 0.01) var ram_margin := 0.2
## 对对手总车重的最大估计偏差。0.3 表示上下浮动 30%，0 表示准确估重。
@export_range(0.0, 0.9, 0.01) var ram_weight_error := 0.3

@export_group("投掷")
## 主动投掷的倾向，0 表示从不主动投掷。
@export_range(0.0, 1.0, 0.01) var throw_bias := 0.4
## 越大越舍不得扔掉促销价值高的商品。
@export_range(0.0, 1.0, 0.01) var throw_cost_aversion := 0.7

@export_group("串车")
## 期望最多串联的副车节数。-1 表示按护货、贪心与价值偏好自动推导：偏保守倾向 1 节，偏贪倾向 2～3 节。
@export_range(-1, 3, 1) var preferred_sub_carts := -1
## 串车扩容与抢夺散落车的贪心倍率。越大越愿意承受车重减速与断链风险来追求单趟更高收益。
@export_range(0.0, 2.0, 0.05) var cart_greed := 1.0
## 冲刺撞断对手副车的倾向权重，0 表示不主动切对方副车。
@export_range(0.0, 1.0, 0.05) var trailer_cut_bias := 0.6

@export_group("运货与避险")
## 运货节奏倾向：0 偏好少量多次尽早到收费处落袋；1 偏好凑齐多车高满载率冲击单趟最大收益。
@export_range(0.0, 1.0, 0.05) var trip_greed := 0.5
## 局末倒计时冲刺收银时预留的安全时间余量（秒）。偏保守/求稳会留更长缓冲提前返程。
@export_range(0.5, 10.0, 0.25, "or_greater", "suffix:s") var checkout_safety_margin := 3.0


## 倒计时风险偏好：0 非常保守，提前回程且不做不划算的绕路；1 非常贪，只留很少余量，快到点还愿意再绕一次。
@export_range(0.0, 1.0, 0.05) var deadline_risk := 0.5
## 对「回收银台还要多久」的估算误差比例。每隔几秒重新抽一次偏差，所以有的 NPC 会误判，踩点才到或赶不上。
@export_range(0.0, 0.5, 0.05) var time_estimate_error := 0.2
## 保存独立随机种子，改名时可以保留原来的估时偏差序列。
@export_storage var checkout_time_seed := hash("老奶")

@export_group("视野与探索")
## 无货架遮挡时的直视寻货半径倍率（乘以角色基础 sight_radius）。
@export_range(0.4, 2.0, 0.05) var search_sight_scale := 1.0
## 发现商品后脱离视线还能保留多久短期记忆的倍率（乘以基础 item_memory_seconds）。
@export_range(0.0, 3.0, 0.1) var search_memory_scale := 1.0
## 普通寻货（PICK / SWAP / ATTACH_CART）时的巡航速度倍率；战斗与压哨回程仍使用全速。
@export_range(0.4, 1.2, 0.02) var search_speed_scale := 0.80
## 寻货、拾取与换货时的决策和动作停顿倍率；越低越急性，越高越谨慎慢挑。
@export_range(0.6, 2.0, 0.05) var search_cadence_scale := 1.0


## 实际使用的收银安全余量（秒）：保守性格约放大 2.4 倍，贪心性格缩到约 0.2 倍。
func deadline_margin() -> float:
	return checkout_safety_margin * lerpf(2.4, 0.2, deadline_risk)


## 离收银截止还剩多少秒时，开始倾向于提前收银。
func deadline_horizon() -> float:
	return lerpf(18.0, 6.0, deadline_risk)


func cart_greed_index() -> float:
	return clampf(0.4 * trip_greed + 0.35 * value_bias + 0.25 * (1.0 - guard_bias) + 0.1 * maxf(0.0, crowd_bias), 0.0, 1.0)


func effective_max_sub_carts(limit: int) -> int:
	if preferred_sub_carts >= 0:
		return mini(preferred_sub_carts, limit)
	var index := cart_greed_index()
	if index < 0.38:
		return mini(1, limit)
	if index < 0.68:
		return mini(2, limit)
	return mini(3, limit)


func effective_cart_greed() -> float:
	return cart_greed * lerpf(0.55, 1.45, cart_greed_index())


func is_aggressive_raider() -> bool:
	return aggression > guard_bias + 0.05


func is_prudent_survivor() -> bool:
	return guard_bias >= aggression + 0.15
