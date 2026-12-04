# 开发规范

## 项目文件组织

主要文件夹如下

```bash
.
├── bin         # 打包导出（已在git中排除）
├── addons      # Godot插件
├── asserts     # 游戏资产源文件
├── docs        # 文档
├── resources   # 资源文件
├── scenes      # 场景文件
├── scripts     # 脚本文件
└── tests       # 测试文件
```

`asserts` 文件夹下资产文件放置规范按 `./asserts_type/usage/<assert_file>` 结构放置，例：`./fonts/ui/ui_font.ttf`  

`resources` 文件夹下存放 `.res` 文件， 按规则 `./type/<res_file>.res`

`scenes` 文件夹资产放置按规则 `./type/<scene>.tscn`, 主场景放置在 `./main.tscn`

`scripts` 文件夹类似于 `scenes` 文件夹，规则为 `./type/<scene_name>/<script_name>.gd`

文件均使用 `snack_name` 命名规则，并禁止使用中文，统一使用**UTF-8**格式编码

## 场景组织

- 统一使用 `snack_name` 命名规范
- 参阅 [`Godot4.7.2文档最佳实践 ——场景组织`](https://docs.godotengine.org/zh-cn/4.x/tutorials/best_practices/scene_organization.html)

## 编码规范

- 整体参阅 [`Godot4.7.2文档 ——GDScript 编写风格指南`](https://docs.godotengine.org/zh-cn/4.x/tutorials/scripting/gdscript/gdscript_styleguide.html)
- 脚本关联场景中其他节点时，尽量使用 `@export`，避免使用 `@onready` + `$<node_name>`
