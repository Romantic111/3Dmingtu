# 异学命途

暗黑像素风卡牌对战游戏。选择英雄与卡组，使用杀币召唤随从、施放法术，在回合交替中击败对手。

![当前版本对战演示，展示十格战场、扇形手牌和英雄技能徽章](docs/media/battle-preview.png)

<details>
<summary>查看当前版本的传说卡牌图鉴</summary>

![随从、法术、装备的传说卡框及新版插画](docs/media/catalog-legendary.png)

</details>

## 开始游戏

1. 使用 Godot 4.7.2 打开根目录的 `project.godot`。
2. 等待首次导入完成，按 F5 运行。
3. 在主菜单选择**人机对战**、**匹配对战**或**开房间**。从**我的收藏**可以创建卡组，或复制预组再修改。联机服务端接入协议见[联机协议说明](docs/server_protocol.md)。

每方最多同时部署 10 个随从。鼠标悬停会抬起扇形手牌，点击或拖动即可出牌。右键或长按查看卡牌效果，按 Esc 取消选牌或瞄准。详见[对局规则](docs/match_rules.md)。

## 工程目录

| 路径 | 内容 |
| --- | --- |
| `scenes/` | 主菜单、收藏、战斗与测试场景 |
| `scripts/` | 界面、AI、数据校验和回合结算 |
| `data/` | 卡库、预组与效果语言规范 |
| `assets/` | 游戏插画、卡框、图标、字体与音效 |
| `tests/` | 规则、对战和界面回归测试 |
| `docs/` | 开发说明、导出步骤和界面参考 |

## 验证与打包

在工程根目录执行以下命令，将 `godot` 换成实际的程序路径。

```text
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/run_tests.gd
godot --headless --path . res://scenes/test_runner.tscn
godot --headless --path . --script res://tests/test_ui_integration.gd
```

Windows 导出使用 **Windows Desktop Debug (exe)** 预设。安装与编辑器版本一致的导出模板后，参照[导出说明](docs/export_guide.md)生成单文件测试版。

## 授权与素材

本项目的源码及项目美术按 [GNU GPL v3.0](LICENSE)（GPL-3.0-only）发布。主要游戏插画和暗黑界面美术为本项目生成素材。

随仓库分发的第三方字体、音效、图标及备用素材继续适用各自的授权。来源和授权文件见[第三方素材说明](THIRD_PARTY_NOTICES.md)。
