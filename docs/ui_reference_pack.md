# 《异学命途》像素风 UI 技术参考包

整理自 4 个 GitHub 仓库 + 4 个技能要点。用途：后续 UI 开发阶段直接引用本文档下达指令。
最后附【可直接粘贴的 UI 风格指令】。

---

## 一、素材清单与适用度

| 素材 | 技术栈 | 对 Godot 的适用度 | 可提取价值 |
|---|---|---|---|
| nostalgic-css/NES.css | 纯 CSS | ⚠️ 不可直接用，技法全可翻译 | 8bit 组件范式、像素边框阶梯阴影法、字体推荐表 |
| blackmoon87/pixelart.css | 纯 CSS | ⚠️ 不可直接用，技法全可翻译 | 最全：7种像素边框、4套调色板、steps()动画、CRT扫描线、主题变量 |
| maomentai817/pixel-ui | Vue3 + CSS Houdini | ❌ 最不可移植（Houdini Paint Worklet 无 Godot 对应物） | 仅参考其"像素尺寸/颜色可配置"的设计思路 |
| Dksie09/RetroUI | React + Tailwind | ❌ 组件不可移植 | 暖色低饱和"手绘像素"风格参考（与 NES 冷硬风格是两种路线） |

**风格路线二选一（做 UI 指令前必须先定）：**
- **路线A：NES 冷硬风**（NES.css / pixelart.css）——黑底、高对比纯色、硬边阴影，街机感强
- **路线B：RetroUI 暖色手绘风**——米黄/浅紫/粉白低饱和，柔和亲切（适合卡牌这种"桌面游戏"感）
- 建议：**卡牌框、按钮用路线A的硬边技法，整体配色可以往路线B的暖色偏**，避免长时间对战视觉疲劳

---

## 二、核心技法提取（按主题）

### 1. 像素边框：box-shadow 阶梯阴影法（最核心技法，全库通用）

不用 border-radius，用多层 box-shadow 拼出"外黑边→高光→主体"的阶梯：

```css
/* 三层阶梯：外轮廓→暗部→主体，经典 NES 容器 */
.pixel-panel {
  box-shadow:
    0 -4px #000, 0 4px #000, -4px 0 #000, 4px 0 #000,   /* 外黑框 */
    inset -4px -4px #333,                                /* 右下暗部(3D感) */
    inset 4px 4px #fff;                                 /* 左上高光 */
}
/* 角落像素块：四个角各留一个凸起的"铆钉"像素 */
```

7 种变体（pixelart.css）：raised 立体 / inset 凹陷 / neon 霓虹发光 / double 双线 / dashed 虚线 / gb GameBoy绿 / gold 描金。

### 2. 像素字体

| 语言 | 字体 |
|---|---|
| 英文/数字 | **Press Start 2P**（最经典）、VT323、Silkscreen、Kongtext |
| 中文 | **Zpix（最像素）**、美咲フォント |
| 复古装饰 | RetroUI 的 Minecraft 字体（路线B可用） |

要点：字号必须是 8 的整数倍（8px/16px/24px），否则像素字体会发虚。

### 3. 锐利渲染（防模糊铁律）

```css
img, canvas { image-rendering: pixelated; }   /* 放大像素素材禁止插值 */
```

### 4. 复古动画：全部 steps()，禁止缓动

```css
.px-blink  { animation: blink 1s steps(2) infinite; }  /* 闪烁 */
.px-shake  { animation: shake .4s steps(4); }          /* 受击抖动 */
.px-bounce { animation: bounce .6s steps(3); }         /* 按钮回弹 */
/* 原则：像素动画只用硬切帧，ease/linear 平滑插值会破坏像素感 */
```

性能模式（animation-performance-retro）：动画只改 transform/opacity（合成层），
避免触发 layout/paint；卡牌多时给非活动元素 `animation-play-state: paused`。

### 5. CRT 扫描线叠加

```css
.px-scanline::after {
  background: repeating-linear-gradient(0deg, rgba(0,0,0,.15) 0 1px, transparent 1px 3px);
  pointer-events: none;
}
```
可选装饰：暗角 vignette、轻微 RGB 错位。建议只用在标题/结算画面，对局内全屏扫描线会累。

### 6. 调色板（直接取用）

- **NES 14色**：黑 #000 / 白 #fff / 红 #f83800 / 蓝 #0058f8 / 绿 #00a800 / 黄 #f8b800 等
- **GameBoy 4绿**：#0f380f / #306230 / #8bac0f / #9bbc0f（做"怀旧模式"主题可用）
- **CGA 8色**：青 #55ffff / 品红 #ff55ff / 黄 #ffff55 等
- **Synthwave 霓虹**：粉 #ff00ff / 青 #00ffff / 紫 / 黄（史诗、传说卡框配色可借）

### 7. 状态驱动条（gaming-ui-state-management）

血条/法力条/护甲的组件写法原则：
- 条 = 底槽(inset 凹陷框) + 填充层(纯色块) + 分段刻度线
- 数值变化时：填充层宽度跳变（steps），受伤时闪白帧→回落（先播白帧再结算）
- 低血量（<25%）切换填充色 + 呼吸闪烁
- 护甲在血条左/右上角叠一个像素徽章，不和血条抢同一层

### 8. 3D 按压按钮

```css
.px-btn { box-shadow: inset -4px -4px 阴影色; transform: translate(0,0); }
.px-btn:active { transform: translate(2px,2px); box-shadow: inset -2px -2px 阴影色; }
/* 按下时按钮"陷入"面板，结束回合按钮用 */
```

### 9. 主题变量组织（retro-css-architecture）

```css
:root {
  --px-size: 4px;            /* 全局像素单位，改一处全站缩放 */
  --px-color-primary: #0058f8;
  --px-frame-dark: #111;
  --px-frame-light: #fff;
}
/* 所有边框/阴影/间距都派生自 --px-size 的倍数 */
```

---

## 三、Web 技法 → Godot 4 实现映射表

| Web 技法 | Godot 4 对应做法 |
|---|---|
| box-shadow 阶梯边框 | 预制像素边框 PNG，用 **StyleBoxTexture**（九宫格/四宫格切分）；或 `StyleBoxFlat` + content margins 配合自绘角块 |
| 像素字体 (Press Start 2P/Zpix) | 导入 .ttf/.otf，导入面板关 **filtering**（或 DynamicFont 设 filter off）；字号用 8 的倍数；中文确认字库含全部用字 |
| image-rendering: pixelated | 像素素材导入时 **filter = Nearest（默认即关 filter）** |
| steps() 硬切动画 | `Tween` 用 `TRANS_LINEAR` + 极短时长多段关键帧，或 `AnimationPlayer` 逐帧；避免平滑缓动的位置/缩放补间 |
| CRT 扫描线 | 全屏 `ColorRect` + `shader`（repeat 渐变 1px 黑线），或预渲染 overlay 纹理 |
| CSS 主题变量 | `Theme` 资源 + 项目设置 `gui/theme/custom`；颜色/尺寸集中在 autoload 常量 |
| 3D 按压按钮 | 按钮 `pressed` 状态换 StyleBoxTexture + `position += Vector2(2,2)` |
| 状态驱动血条 | `TextureProgressBar`（底槽+填充两张像素纹理）+ 脚本控制，受伤先 flash 再 tween |
| 低血闪烁 | `AnimationPlayer` 循环 2 帧 modulate，或 `Timer` + `visible` 切换 |
| 卡牌拖拽 | `Control` + `_gui_input` 拖拽，放下时 steps 跳格吸附（不做平滑跟随） |

---

## 四、✂️ 可直接粘贴进 UI 开发指令的段落

> **UI 视觉规范（像素风）**
> 1. 整体风格：像素风卡牌游戏。边框用预制像素边框纹理（九宫格 StyleBoxTexture），禁止圆角、禁止渐变发光、禁止平滑阴影；配色优先级：主操作蓝 #0058f8、危险红 #f83800、金币黄 #f8b800、生命红 #f83800、护甲白、杀币紫（自定）。所有像素素材导入 filter=Nearest。
> 2. 字体：英文数字用 Press Start 2P（或 Silkscreen），中文用 Zpix；字号只用 8/16/24/32。若中文像素字体缺字，用普通黑体代替但保持字号对齐。
> 3. 动画纪律：所有动画硬切帧（无缓动）；攻击/受伤 = 2-4 帧抖动 + 白闪 1 帧；抽牌 = 3 帧跳格入场；按钮按压 = 位移 2px + 阴影层切换。动画只动 transform/modulate。
> 4. 组件规格：
>    - 卡牌框：外黑边 4px → 品质色内框（基础灰/普通白/稀有蓝 #0058f8/史诗紫/传说橙 #f8b800 描金双线）
>    - 杀币水晶：菱形像素块，费用数字白字居中，可用=高亮、不可用=暗 40%
>    - 英雄区：头像左、血条+护甲徽章右下、技能按钮 3D 按压式
>    - 状态条：血条=底槽凹陷+纯色填充+25% 以下变色闪烁；护甲=血条左上角像素徽章叠加
>    - 结束回合按钮：大号 3D 按压按钮，我方回合高亮、对方回合置灰
> 5. 画面装饰：对局内不加 CRT 扫描线；结算/标题画面可加扫描线 shader + 暗角。
> 6. 主题化：颜色/像素单位集中在 Theme 资源与 autoload 常量，禁止散落硬编码，方便整体换色（GameBoy 怀旧模式等）。

---

## 附：素材原始信息

- NES.css：`npm i nes.css` 或 CDN unpkg/nes.css，MIT，纯CSS无JS依赖
- pixelart.css：CDN jsdelivr/gh/blackmoon87/pixelart.css，MIT，含 17 类组件 + 3 主题 + Magic Mode（自动像素化任意站点，可用来给任何网页截图快速预览风格）
- pixel-ui（Vue3）：`npm i @mmt817/pixel-ui`，依赖 CSS Houdini Paint Worklet（实验性，仅 HTTPS/localhost）
- RetroUI（React）：`npx pixel-retroui` CLI 安装，BSD 3-Clause，含 Accordion/Bubble/Button/Card/Dropdown/Popup/ProgressBar 等组件


---

## 风格变更声明（v2.0）

本参考包写作时基于 NES/复古路线，现项目风格已切换为**暗黑像素风（类暗黑破坏神）**：
- 配色/品质色/发光条款一律以 `SKILL.md` v2.0 为准（本包第2.2/2.6节作废）
- 仍然有效：像素边框阶梯阴影技法（改用暗金属配色）、steps()动画、状态条结构、Web→Godot映射表、字体选型方法
- 辉光类效果参考本包 CRT 扫描线章节的 shader 思路，颜色改为火焰橙/血红/灵魂绿
