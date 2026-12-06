class_name NpcPreference
extends Resource

## 头顶标签和结算榜使用的名字。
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
## 持续近距离僵持时，压低同分或领先对手的 1 元促销价值，相当于自己赚多少元。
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
## 为对手打分时，0 优先距离近的车，1 优先车内促销价值高的车。中间值兼顾两者。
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
