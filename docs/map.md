# 新版超市地图

主菜单通过加载页进入 `scenes/levels/market_demo.tscn`。有玩家的对局和纯 NPC 观战场景 `tests/npc_market/npc_market.tscn` 都使用 `scenes/map/market_map.tscn` 和 `scripts/levels/market_round.gd`。要俯瞰整张地图，可打开纯 NPC 观战场景后按 F6。

## 场景和布局

地图使用 `resources/map/market_tileset.tres`，每格 32 px。地面为 71×42 格（2272×1344 px），墙体由 `Walls` 提供实碰撞。收银台、蛋台和货架同时参与避障。

| 内容 | 节点 | 格坐标（x, y, w, h） |
|---|---|---|
| 生鲜区 | `FreshZone` | (1, 1, 32, 15) |
| 家电区 | `ApplianceZone` | (38, 1, 32, 15) |
| 日用区 | `DailyZone` | (1, 21, 32, 15) |
| 烘焙区 | `BakeryZone` | (38, 21, 32, 15) |
| 纵向主通道 | `Aisles` | (33, 0, 5, 42) |
| 横向主通道 | `Aisles` | (0, 16, 71, 5) |
| EDG 蛋促销区 | `PromoPlaza` | (33, 16, 5, 5) |
| 入口 | `EntranceAndCheckout` | (30, 36, 11, 6) |
| 大门 | `Door` | (33, 42, 5, 1) |

- `Puddles` 是两处生鲜区积水，挂载 `scripts/map/puddles.gd` 供角色检测。
- `Fixtures` 下有左右两座收银台，中央收银范围为 `Rect2(960, 1184, 352, 96)`。
- `SpawnPoints` 标记底边的八个出生点。正式对局使用布局资源里的 `spawn_rect = Rect2(992, 1248, 288, 64)` 计算站位。
- 调整货架分区、密度或商品数时，编辑 `resources/map/new_market_layout.tres` 和 `resources/map/new_market_spawn.tres`。地砖和摆件在地图场景中调整。

## 测试

```sh
godot --headless --path . --script res://tests/map/test_market_scene.gd
```
