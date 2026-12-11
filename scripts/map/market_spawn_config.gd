@tool
class_name MarketSpawnConfig
extends Resource
## 超市地图的共享生成配置：统一管理货架、散落商品与购物车刷新参数。

const Catalog := preload("res://scripts/items/item_catalog.gd")
const DEFAULT_LAYOUT := preload("res://resources/map/default_market_layout.tres")

@export_group("货架与货物")
## 货架板块布局资源；留空时在运行时回退默认地图布局。
@export var layout: MarketLayout
## 商品配表路径。
@export var shelf_catalog_path := Catalog.DEFAULT_CSV
## 货架生成的商品总数（两格家电算 1 件）。
@export_range(0, 999, 1, "or_greater") var shelf_total_goods := 60
## 是否按对局随机种子抽取各板块的货架阵型与排数。
@export var randomize_shelf_layout := true
## 是否绘制货架占位色块（美术货架已内置时保持关闭）。
@export var draw_shelf_placeholders := false

@export_group("地面散落商品")
## 开局额外在地面随机散落的商品总件数。0 表示全部由货架生成。
@export_range(0, 200, 1, "or_greater") var scatter_product_count := 0
## 开局散落商品抽取池，同一种商品可以出现多次。
@export var scatter_products: Array[ShopItemData] = []

@export_group("购物车刷新")
## 场内刷新使用的无主购物车场景。
@export var cart_scene: PackedScene
## 全场同时存在的子购物车总数上限（含已挂载与无主空车）。设为 0 关闭刷车。
@export_range(0, 32, 1, "or_greater") var max_total_carts := 12
## 开局在场地公共区投放的初始无主空车数。
@export_range(0, 32, 1, "or_greater") var initial_free_carts := 6
## 场上同时存在的无主空车上限；达到上限后暂停定时补刷，被挂走后自动恢复。
@export_range(0, 32, 1, "or_greater") var max_free_carts := 12
## 抢购阶段定时补刷一辆无主空车的间隔秒数。
@export_range(0.5, 60.0, 0.5, "or_greater", "suffix:s") var cart_spawn_interval := 3.0
## 刷新空车时与角色及已有车厢之间保持的最小安全距离。
@export_range(0.0, 200.0, 5.0, "or_greater", "suffix:px") var cart_spawn_safe_radius := 100.0


func effective_layout() -> MarketLayout:
	return layout if layout else DEFAULT_LAYOUT as MarketLayout
