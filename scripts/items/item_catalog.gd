class_name ItemCatalog
extends RefCounted
## 从 items.csv 读取全部商品的属性，供货架生成器按板块取货。
## 策划改配表后不用改代码，开局调用 load_items() 就会读到新数值。

const DEFAULT_CSV := "res://resources/items/items.csv"
const REQUIRED_COLUMNS := ["category", "name", "price", "discount", "weight", "slots"]


## 读取配表并返回全部商品。文件缺失或格式不对时返回空数组并给出警告。
static func load_items(csv_path := DEFAULT_CSV) -> Array[ShopItemData]:
	var items: Array[ShopItemData] = []
	if not FileAccess.file_exists(csv_path):
		push_warning("找不到商品配表 %s，货架将不会生成货物" % csv_path)
		return items
	var file := FileAccess.open(csv_path, FileAccess.READ)
	if not file:
		push_warning("无法打开商品配表 %s" % csv_path)
		return items
	var header := _read_line(file)
	var columns := {}
	for index in header.size():
		columns[header[index]] = index
	for column in REQUIRED_COLUMNS:
		if not columns.has(column):
			push_warning("商品配表 %s 缺少 %s 列" % [csv_path, column])
			file.close()
			return items
	var row := _read_line(file)
	while not row.is_empty():
		var item := ShopItemData.new()
		item.category = category_of(row[columns["category"]])
		item.item_name = row[columns["name"]]
		item.price = float(row[columns["price"]])
		item.discount_percent = int(row[columns["discount"]])
		item.weight = float(row[columns["weight"]])
		item.slots = int(row[columns["slots"]])
		if columns.has("texture") and row.size() > columns["texture"]:
			var texture_path := row[columns["texture"]].strip_edges()
			if not texture_path.is_empty() and ResourceLoader.exists(texture_path):
				item.texture = load(texture_path)
		items.append(item)
		row = _read_line(file)
	file.close()
	return items


## 把配表里的板块名转成类别。也接受英文名，方便以后换成别的表格格式。
static func category_of(label: String) -> ShopItemData.Category:
	match label.strip_edges():
		"家电", "appliance":
			return ShopItemData.Category.APPLIANCE
		"日用", "daily":
			return ShopItemData.Category.DAILY
		"烘焙", "bakery":
			return ShopItemData.Category.BAKERY
		_:
			return ShopItemData.Category.FRESH


## 类别的中文名，用于调试信息和测试场景的界面文字。
static func label_of(category: ShopItemData.Category) -> String:
	match category:
		ShopItemData.Category.APPLIANCE:
			return "家电"
		ShopItemData.Category.DAILY:
			return "日用"
		ShopItemData.Category.BAKERY:
			return "烘焙"
		_:
			return "生鲜"


## 读取下一行有效数据，跳过空行和以 # 开头的注释行。读到文件末尾时返回空数组。
static func _read_line(file: FileAccess) -> PackedStringArray:
	while not file.eof_reached():
		var line := file.get_csv_line()
		if line.is_empty() or (line.size() == 1 and line[0].strip_edges().is_empty()):
			continue
		if line[0].strip_edges().begins_with("#"):
			continue
		return line
	return PackedStringArray()
