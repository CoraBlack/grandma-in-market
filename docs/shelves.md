# 货架与货物生成

一句话：`ShelfGenerator` 读一份 `MarketLayout` 资源，在四个板块里摆货架，再把 `items.csv` 里对应类别的商品**内嵌**到货架格位里。开局自动生成，中场补货调 `restock()`。

## 文件一览

| 文件 | 作用 |
| --- | --- |
| `scripts/shelves/shelf_generator.gd` | 生成器：生成货架、刷货、补货、按价格抽货 |
| `scripts/shelves/shelf/shelf.gd` | 一排货架：三块碰撞、槽位落点、占位外观 |
| `scripts/shelves/shelf/shelf_data.gd` | 货架规格（槽位数、槽尺寸、是否低矮） |
| `scripts/shelves/layout/market_layout.gd` | 地图布局（地板、出生点、四区） |
| `scripts/shelves/layout/zone_plan.gd` | 单个板块的摆放规则与密度因子 |
| `scripts/items/item_catalog.gd` | 读 `items.csv` |
| `scenes/shelves/shelf.tscn` | 货架场景 |
| `resources/shelves/*.tres` | 4 份货架规格 + 默认地图布局 |
| `resources/items/items.csv` | 商品配表（策划直接改） |
| `tests/shelves/shelf_market.tscn` | 试玩场景（T 补货、R 重开） |
| `tests/shelves/test_shelf_generation.gd` | headless 测试 |

## 尺寸与"货物内嵌"

- 地图按策划案铺 3840×2048，32px 瓦片。
- 一排货架占地 = `槽位数 × 64` 宽、`32` 深。默认每架 **4 个槽位** = 256×32，一个格子放一件货（和美术里货架的 4 个格子对齐）。
- 货架原点在占地中心，正面（过道一侧）朝节点本地 +Y。`ZonePlan.facing` 控制朝向，偶数行自动反向，形成背靠背货架 + 共用过道。
- **货物摆在货架格子的正中间**：商品逻辑位置在货架前沿（角色碰撞只盖住靠背到商品线之间，前 4px 不挡角色），图标通过 `icon.position` 上移到格心，看起来就是摆在格子里；NPC 的寻路也因此仍把商品当成能接近的目标。
- 靠背有一条 6px 挡板挡住地面商品，防止货物被推穿货架。
- 两格家电的商品中心落在两格中间，视觉上居中。

## 碰撞层（改之前先读）

一排货架由三个静态体组成：

| 静态体 | 物理层 | 作用 |
| --- | --- | --- |
| `Back` | 第 1 层 | 靠背挡板，挡地面商品和角色 |
| `Blocker` | 第 5 层 | 从靠背到商品线的实体块，挡角色。**地面商品的遮罩不含第 5 层**，所以货物能嵌在货架里不被弹出去；前沿 4px 特意不挡角色（`FRONT_CLEARANCE`），商品因此落在导航障碍之外 |
| `ThrowWall` | 第 4 层 | 整块占地，只在**高货架**启用；默认布局四个区统一是矮货柜（`is_low = true`），layer=0，投掷物从所有货架上方飞越 |

投掷物只检测**第 3 层（角色）和第 4 层（挡投掷的货架）**。角色遮罩是 `21`（1/3/5 层，其中第 5 层就是货架的 `Blocker`），地面商品遮罩是 `3`（1/2 层），三者互不干扰。

> 注意：角色场景 `scenes/characters/market_character.tscn` 的 `collision_mask` 必须包含第 5 层（`21`），否则角色会直接穿过货架。
>
> `Blocker` 不能盖满整个占地：寻路障碍和角色碰撞用的是同一份几何，盖满会让 NPC 认为"商品在墙里"，永远不去拿。改成挡住靠背到商品线之后，NPC 就能正常来取货。

## 怎么看效果

- **正式对局** `scenes/levels/market_demo.tscn`：使用共享刷货配置，开场生成 29 组货架和 85 件商品。货架外观由 `scenes/shelves/shelf.tscn` 的分区贴图负责。
- **只测货架本身**：`tests/shelves/shelf_market.tscn`，编辑器里打开能看到货架落位预览（`@tool`，和实际生成共用同一份摆位计算），F6 跑真正的货架和货物，T 补货、R 重开。
- F5 打开主菜单。编辑器打开指定场景后按 F6 可直接运行该场景。

## 接进对局场景（market_demo 的接法）

`scenes/levels/market_demo.tscn` 和 `scenes/levels/npc_market.tscn` 共用 `scripts/levels/market_round.gd` 的基础规则和 `scenes/map/new_market_spawner.tscn`。开局时生成器将货架加入寻路障碍，NPC 会绕开货架。

正式刷货配置的 `scatter_product_count` 为 0，开场商品都来自货架。用 `ShelfGenerator.goods_count()` 查看实际件数。

## 性能

- 货架刷出来的商品会设 `freeze = true`，并关掉碰撞（`collision_layer/mask = 0`），不参与刚体模拟：几十件货只占静态开销；车轮、投掷物、其它商品都碰不到它们，贴着货架开过去也不会把货撞走。拾取走的是图标命中 + 距离判定，不依赖物理。它们也不能被车轮蹭走（`shelf_bound`）。
- 只跑货架的场景（1 辆车 + 货架）实测物理 0.75ms、60 ticks/s、120fps；`market_demo` 的剩余开销来自竞技场本身（8 辆车 + NPC 决策）。
- 开局那一下的耗时不在货架：12 排货架只占 1.1ms，剩下 ~70ms 是 62 件商品各自 `Info` 标签的中文文字排版（字体 fallback shaping）。要消掉这次卡顿，需要把标签文字改成"第一次进入拾取范围才排版"，但会让队友 `test_shop_interactive` 里两条"spawn 完立刻读 `info.text`"的断言失效，需要一起改。
- `market_demo` 的剩余开销来自竞技场本身（8 辆车 + NPC 决策）：把所有车冻结后物理耗时从 ~88ms 掉到个位数，说明瓶颈在车辆侧，不是货架。

## 调布局

**先改总数**：编辑 `resources/map/new_market_spawn.tres` 的 `shelf_total_goods`。两格家电算 1 件。

**再改怎么分**：编辑 `resources/map/new_market_layout.tres`。

- `floor_rect` 可行走地板（商品落地也夹在这里）
- `entry_point` 出生点（大门暂不生成，只用它的坐标）
- `zones` 四个板块，每个 `ZonePlan` 字段：
  - `shelf_data`：用哪份货架规格（决定卖什么）
  - `rect`：板块占地
  - `shelf_count` / `columns`：货架数和每行几排（决定容量）
  - `aisle`：过道宽度（现在直接生效，不再被密度缩放，最低 40px）
  - `density`：**商品总数分配权重**，不是单架填充率。本区分到的件数占比 = `density / 四区之和`（填 0 = 这区不刷货，四区都为 0 时均分）。默认布局按价格调过：日用 1.0、生鲜 0.85、烘焙 0.7、**家电 0.45**（家电单价高，总数最少）。40 件时实际约 12 / 12 / 9 / 7，于是有的区密、有的区稀。
  - `facing`：货架正面朝向（0 下 / 90 左 / 180 上 / 270 右）
  - `reserved_rects`：不摆货架也不刷货的区域，生鲜区积水就填这里
  - `item_pool`：覆盖配表的自定义货物池，留空按类别从 `items.csv` 取

生成流程：`total_goods` → 按 `density` 权重分到四个板块（最大余数法补齐，容量不够时截断）→ 再均摊到每排货架 → 逐架填货。每排货架的件数配额会被记下来，`restock()` 补货时按配额补齐，不会把货架填满导致总数超标。

中心促销空地、收银台和底边中央大门在 `scenes/map/market_map.tscn` 中。出生区使用布局里的 `spawn_rect`。

## 货物与区域匹配、总数平衡

- **区域匹配**：每架货架只从 `items.csv` 里 `category` 和它一致的池子里取货。拖鞋（日用）永远不会刷到家电区。
- **按价格调稀有度**：同一个区内改用"价格反比"的权重抽货（`weight = 1 / price^0.6`），越贵的商品出现得越少，家电区不会整排都是电视机。
- **按权重调总数**：`total_goods` 定全场件数，`density` 定各区占比；家电的 `density` 调低，场上家电总件数就明显少于日用/生鲜，收益不会被家电一家独大。

## 改商品

`resources/items/items.csv`，策划可以直接编辑：

| 列 | 说明 |
| --- | --- |
| `category` | 家电 / 生鲜 / 日用 / 烘焙 |
| `name` | 商品名 |
| `price` | 促销前单价（元） |
| `discount` | 折扣百分比，30 = 省 30% |
| `weight` | 重量（千克，同时是刚体质量） |
| `slots` | 占购物车格数；家电的"重物占两格"就是填 2 |
| `texture` | 贴图路径（素材在 `res://asserts/texture/items/item_*.png`），已按四种品类全部填好；留空则用 Godot 图标并按类别染色 |

**注意**：现在的价格 / 折扣 / 重量是占位数值，等策划的正式 `items.csv` 出来后直接替换本文件即可，代码不用动。

## 接美术

- 货架：给 `scenes/shelves/shelf.tscn` 加 Sprite2D 子节点，并取消 `Shelf` 上的 `draw_placeholder`。占位图用"前沿立面"表现高度：高货架有 8px 前沿 + 占地外 6px 正立面 + 后沿高光，矮货柜只有 2px 前沿 + 虚线，明显更平。低矮货柜用 `bakery_shelf.tres` 的 `is_low = true`，美术上要做成明显比三区矮的货柜。
- 商品：在 `items.csv` 的 `texture` 列填贴图路径即可；留空时按类别染色。

## 对接其他系统

- **中场补货**（随机事件）：调 `ShelfGenerator.restock()`，只补空出来的槽位，场上已有商品完全不动，返回新生成件数。
- **家电眩晕 ×2**：用 `ShopItemData.category == ShopItemData.Category.APPLIANCE` 判断。
- **生鲜积水**：把积水矩形写进对应 `ZonePlan.reserved_rects`，生成器就不会在积水上面摆货架和货物；水面物理（加速 / 摔倒）由对应系统的同学接。
- **试玩**：`tests/shelves/shelf_market.tscn`，WASD 驾驶、左键拾取、右键放下 / 长按投掷、T 补货、R 重新开局。

## 测试

```powershell
D:\godot解压\Godot_v4.7.2-stable_win64_console.exe --headless --path . `
  --script res://tests/shelves/test_shelf_generation.gd
```

覆盖：配表读取、默认布局、四区都有货、货物必须内嵌在货架里、货物类别必须和货架区域一致、货物落地后不会从货架里滑出来、两格家电占两格、密度因子（越密货越多、过道越窄）、同种子可复现、补货不动旧货、空布局 / 零货架 / 缺配表不崩、三块碰撞层、高货架挡投掷 / 低货柜被飞越。

## 与策划案的差异 / 待确认

- **统一灰色占位**：四个板块和货架都用灰色色块占位（按需求），商品仍按类别染色，方便检查"货物有没有串区"。
- **中心促销空地、收银台、大门**：已由 `scenes/map/market_map.tscn` 的 TileMapLayer 铺好；`MarketLayout` 里的 `entrance_rect` / `checkout_rect` / `promo_rect` 是它们的地图数据。
- **家电区位置**：机制段写"家电区离起点最近"，但板块一和美术备注写"家电区离门最远" → 采用**离门最远**（右上）。生鲜区也写"离门最远"，所以两者同处上排；要换顺序只改布局资源。
- **每架槽位数 N** 策划未定 → 现在 4（一格一件），`ShelfData.slot_count` 可配。
- **每区货架数** 策划写"×3，按占地区域增减" → 默认 3；日用区 `aisle = 96`，比其它区更密但不会挤在一起。
- **地图 3840×2048** 策划标注"待确认" → 全在布局资源里，改一个数字即可。
- **高货架挡投掷**：策划只写了烘焙区"可越过货柜"，据此反推高货架应拦住投掷物。如果不要这条规则，把 `shelf.gd` 的 `THROW_LAYER` 置 0 即可。
- **密度因子取值**（0.45 / 0.65 / 0.75 / 0.9）是占位，等实机试玩再调。
- **"鲎鱼"** 等商品名按截图抄录，请策划校对。
- 货架数量、尺寸、填充率都是**占位参数**，等美术图和实机试玩后调。
