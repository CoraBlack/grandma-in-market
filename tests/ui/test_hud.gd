extends SceneTree
## HUD 测试：倒计时图标/数字、收益跳动/飘字、提前打烊红光、背包与串联推车。

const HUD := preload("res://scenes/ui/hud.tscn")
const NORMAL := preload("res://asserts/texture/ui/hud/hud_time_icon_normal.png")
const URGENT := preload("res://asserts/texture/ui/hud/hud_time_icon_urgent.png")
const ZERO := preload("res://asserts/texture/ui/hud/hud_time_icon_zero.png")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var hud: Control = HUD.instantiate()
	root.add_child(hud)
	check(hud.time_label.text == "60s", "Starts at 60s")
	check(hud.time_icon.texture == NORMAL, "Normal clock icon")
	hud.set_time(5)
	check(hud.time_icon.texture == URGENT, "Clock icon turns urgent under 10s")
	hud.set_early_closing(true)
	check(hud.edge_glow.visible, "Early closing shows the red edge glow")
	hud.set_early_closing(false)
	check(not hud.edge_glow.visible, "Edge glow hides after the event")
	hud.set_time(0)
	check(hud.time_icon.texture == ZERO, "Zero clock icon at 0s")
	hud.set_income(15000)
	check(hud.income_label.text == "¥ 150", "Formats the income")
	hud.show_income_delta(5000, 20000)
	check(hud.income_label.text == "¥ 200", "Delta updates the total")
	var floats := hud.get_children().filter(func(child: Node) -> bool:
		return child is Label and (child as Label).text.begins_with("+"))
	check(floats.size() == 1 and (floats[0] as Label).text == "+50", "Spawns the gold +N float")
	hud.set_cart_chain(3)
	check(hud.chain_label.text == "串联推车 3 节", "Shows the cart chain count")
	check(hud.settings_button is TextureButton, "Settings is a texture button")
	var consts: Dictionary = hud.get_script().get_script_constant_map()
	check(str(consts.get("SETTINGS_SCENE", "")) == "res://scenes/ui/settings.tscn", "Gear opens the settings scene")
	check(hud.format_cents(128000) == "1,280", "Amount formatting keeps the thousands separator")
	hud.free()
	if failures == 0:
		print("hud: timer icons, income pop, glow and chain passed")
	quit(1 if failures else 0)
