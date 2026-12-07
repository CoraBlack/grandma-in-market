# 收银台结算（清空购物车 + 串车倍率）

对应策划案 §10.5 与 §2.3 / §2.4 的核心部分（灰盒阶段）。**老奶（玩家或 NPC）的主车进入收银区时，把车链里的商品全部结算掉并清空，收益累计到本局，局末按累计收益排名。**

## 规则

- **触发**：只看主车是否进入 `checkout_rect`；副车是否进入不影响。进入的上升沿触发一次。
- **重复**：停在收银区不重复触发；离开后再次进入可再次收银，单局不限次数。
- **清空**：主车与全部尾接子车厢的商品一起移除，**不生成地面商品**；子车厢保持挂接。
- **空车**：不产生收益、不结算。
- **倒计时归零**：优先结束对局，不结算。
- **眩晕**：普通眩晕不影响结算。
- **已结算收益**：结算后再掉货/断链不影响累计值；局末未收银的商品不计分。

## 公式（§10.5）

```
cart_count   = 1 + 尾接子车厢数
chain_mult   = 1.0 + CHAIN_BONUS_RATE * (cart_count - 1)
base_val_i   = 本次收银商品基础价值之和      # Σ savings_cents()，单位：分
score_i      = roundi(base_val_i * chain_mult)

base_total   = Σ base_val_i
score_total  = Σ score_i
bonus_total  = score_total - base_total
```

- `CHAIN_BONUS_RATE` 默认 **0.1**（1/2/3/4 车 → 1.0/1.1/1.2/1.3）；在竞技场节点上是导出属性 `chain_bonus_rate`，灰盒阶段可设 0.0 让倍率恒为 1。
- 基础价值目前直接取商品 `savings_cents()`；限时打折 0.85、抽奖 2.0 等事件尚未实现，接入时在 `base` 计算处乘事件修正即可。

## 代码位置

| 内容 | 位置 |
|---|---|
| 收银区 / 倍率 / 提示导出属性 | `tests/npc_market/npc_market.gd` 的「收银台」导出组 |
| 触发与结算 | `npc_market.gd`：`_step_checkout()`、`settle_cart()`、`checkout_multiplier()` |
| 清空购物车 | `ShopInteraction.clear_cargo()`、`MarketCart.clear_cargo()` |
| 累计数据 | `MarketCharacter.settled_base_cents / settled_score_cents / settled_item_count / checkout_count` |
| 局末排名 | `npc_market.gd:finish_round()`，按 `settled_score_cents` 排序，输出 `results_data` |
| HUD | `update_player_status()` 显示累计收益与次数；`Hud/CheckoutNote` 短暂显示「收银 +¥X ×Y（Z 车）」 |
| 测试 | `tests/market_demo/test_checkout.gd` |

`checkout_rect` 默认值与 `resources/shelves/default_market_layout.tres` 的 `checkout_rect` 一致：`Rect2(3392, 1184, 414, 300)`。

## 局末数据

`finish_round()` 会把 `results_data` 填成每个参赛者一条：

```gdscript
{ "player_id", "total_value", "bonus_value", "final_score", "item_count", "checkout_count" }
```

字段与策划案 §2.4.3 对齐，后续联机/小票直接复用。

## 当前范围之外

- 局末个人小票 UI（`ui_panel_receipt.png`）、星级、扫码演出（§2.6）尚未制作；局末目前沿用 `Hud/Results` Label 显示结算排名。
- NPC AI 不会主动去收银台（属于 AI 模块）；NPC 只在真的路过收银区时结算。
- 扫码音效暂未接入（`character_audio` 已预留 `Cue.CHECKOUT`，接 `asserts/audio/sfx/sfx_checkout.wav` 即可）。

## 测试

```powershell
D:\godot解压\Godot_v4.7.2-stable_win64_console.exe --headless --path . `
  --script res://tests/market_demo/test_checkout.gd
```

覆盖：单车主车结算、停留不重复、离开再进入、空车、子车厢倍率 1.1、倒计时归零不结算、局末按累计收益排名与 `results_data`。
