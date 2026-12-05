# Napoleon War 移动端 UI 设计（MOBILE_UI）

> 状态：**Phase 1 已实现（地基 + 触屏交互）；Phase 2 已实现（触控打磨）；Phase 3a 已实现（战场相机：缩放 / 平移）；Phase 3b-1 已实现（打包脚本 / 绘制裁剪 / 移动端默认值）；Phase 3b-2 已实现（Android APK 打包 / 模拟器验证）；Phase 3b-3 已实现（战役列表滚动 / 相机裁剪修正）；Phase 3b-4 已实现（整备页滚动 / 文本溢出）** ｜ 关联：[ROADMAP.md](./ROADMAP.md)（版本节奏）、[GDD.md](./GDD.md)（§2 架构、§11 UI）
>
> 目标平台：Android（LÖVE for Android）优先，iOS 次之。**横屏**战术推演，触屏操作。

---

## 1. 设计原则

| 原则 | 说明 |
|---|---|
| 最小侵入 | 桌面端体验零回退；移动端能力全部通过 `config.isMobile / config.touchUI` 开关，不改对局平衡与联机协议 |
| 复用现有 UI | 沿用 1060×560 逻辑画布与全部既有界面，仅做居中 + 安全区、触控替代与目标放大，不做重排式大改（设置页因目标放大需要重排卡片，桌面布局同步整理） |
| 触控优先的替代 | 桌面键鼠的右键 / ESC / R 键在移动端全部有对应触控入口（见 §3） |
| 渐进增强 | Phase 1 保证"可玩"，Phase 2 完成触控目标放大与安全区，Phase 3 完成地图缩放平移（3a），打包与横竖屏刷新留待 3b |

## 2. 已实现（Phase 1 + Phase 2 触控打磨 + Phase 3a 战场相机）

### 2.1 平台检测与开关

| 项 | 实现 |
|---|---|
| 平台检测 | `Config:refreshPlatform()`：`love.system.getOS()` 为 `Android / iOS` → `config.isMobile = true`，并自动开启 `config.touchUI = true` |
| 手动覆盖 | 设置页「显示选项 → 触屏模式」开关（桌面触屏笔记本可用），或设置文件 `settings.txt` 的 `touchui=0/1`，重启保留 |
| 移动端全屏 | `main.lua love.load()`：`love.window.setFullscreen(true, "desktop")`（pcall 保护）；`config:init()` 在移动端跳过固定窗口 `setMode` |
| 横屏要求 | 竖屏时检测 `config:isPortrait()`，绘制全屏提示并屏蔽鼠标 / 键盘 / 文本输入（`main.lua` 各事件入口 + `Game:draw` 末尾提示层） |

### 2.2 画布居中与安全区（居中信箱式 letterbox）

设计基准 1060×560。窗口宽高比不一致（如手机 20:9）时，画布**居中**而不是左上贴齐：

- `Config:updateScale()` 计算 `SCALE` 与 `OFFSET_X / OFFSET_Y`；
- **安全区（Phase 2）**：移动端优先使用 `love.window.getSafeArea()`（刘海 / 挖孔 / 手势条）作为可用区域计算缩放与偏移，保证右侧面板与「菜单」按钮不被遮挡；API 缺失或返回值非法时退化为全窗口，桌面端不受影响；
- 绘制端：`Game:draw()` 在唯一入口做一次 `love.graphics.translate(OFFSET_X, OFFSET_Y)`（所有菜单/对局绘制自动继承）；
- 输入端：`main.lua toVirtual()` 在事件入口反向扣除偏移，下游 `坐标 / SCALE` 逻辑完全不变；
- `Menu.setIME()` 的候选框定位同步加上偏移。

> 桌面端宽高比恰为基准时偏移为 0，行为与旧版完全一致。

### 2.3 触屏交互入口

| 触控入口 | 替代 | 位置（逻辑坐标） | 实现 |
|---|---|---|---|
| 「菜单」按钮 | ESC | 右侧面板右下 `1002,526,54×26` | `UI.MENU_BTN` + `UI.hitMenuButton`；对手回合同样可用（早于回合守卫） |
| 「撤销移动」按钮 | 右键 / ESC | 回合阶段「结束回合」下方 | `UI.getPanelButtons` 注入 `undo`；**动画进行中优先放行**（正是用于取消动画中的移动） |
| 结算「返回主菜单」 | R 键 | 结算界面中央 `430,300,200×30` | `UI.GAMEOVER_BTN` + `Input.quitToMenu`（与 R 键共用） |
| 点按聊天浮层 | 回车 | 左下 `10..440, 422..552` | `Game:mousepressed` 触屏分支：打开聊天并弹出软键盘（`Menu.setIME`） |

- 普通点击 = 左键：LÖVE 移动端会把触摸自动映射为鼠标事件，现有全部点选 / 拖拽逻辑直接可用；
- 所有新增按钮仅在 `config.touchUI` 时绘制与命中，桌面端完全不出现。

### 2.4 触控目标放大（Phase 2）

| 界面 | 桌面 | 触屏 | 单一来源 |
|---|---|---|---|
| 购买面板 | 行高 20、按钮 26/22、色块 15 | 行高 34、按钮 40/36、色块 24 | `UI.panelMetrics / buyPanelLayout / turnPanelLayout` |
| 设置页 | 开关 32×16、规模按钮 92×26、卡片紧凑四行 | 开关 56×30、规模按钮 104×40、语言按钮 200×40、卡片重排为 2 列 4 行 | `Menu.settingsLayout()`（绘制 / 命中 / 悬停共用） |

- 面板与设置页的**绘制与命中共用同一套几何**，杜绝两处手算漂移；
- 触屏设置页省略底部快捷键提示行（触屏无键盘），按钮全部落在安全区内。

### 2.5 战场相机：缩放与平移（Phase 3a + 大地图）

| 项 | 实现 |
|---|---|
| 手势 | **双指捏合**缩放（整图适配 - 3.0 倍，以双指中心为锚）+ **双指拖动**平移（内容跟随手指）；触屏模式下滚轮同样缩放（触屏笔记本）；单指仍是点选 / 移动 |
| 桌面大地图 | 地图大于视口（>20×14）时相机在桌面端同样启用：**滚轮缩放**（鼠标为锚）、**中键拖动平移**（左键选择 / 右键撤销不受影响）；20×14 及更小地图保持恒等 |
| 适配缩放 | 默认缩放 `zoomFit() = min(1, 800/地图宽, 560/地图高)`（整图完整可见并居中，大地图 <1）；缩放下限 = `zoomFit()`，上限 3.0 |
| 缩放控件 | 地图右上角「- / + / 适配(Fit)」三个按钮（`cameraActive` 时绘制与命中，禁用态灰显）；Fit = 复位到整图适配并居中（小地图即 1:1） |
| 单指兼容 | 单指点按**延迟到松手结算**：拖动超过 18px 或出现第二指（手势）时自动取消，避免"想缩放却点了部队"；桌面端（`touchUI=false`）保持按下即响应 |
| 单一来源 | 相机状态与变换在 `config`（`camZoom / camX / camY` + `zoomFit / screenToMap / mapToScreen / zoomAround / panBy / clampCamera / ensureVisible`）；绘制端 `ui.lua` 的地图块包在相机变换 + 视口裁剪内，命中端（点击 / 悬停 / 键盘光标 / 空格确认）全部走同一逆变换，杜绝坐标漂移 |
| 边界夹取 | 视野不越出地图内容；内容小于视口时强制居中；键盘光标移动时自动跟随（`ensureVisible`） |
| 复位时机 | 地图生成 / 关卡装载 / 读档时自动复位到整图适配；小地图桌面端恒等（缩放 1 且居中，行为与旧版完全一致） |

## 3. 触屏交互映射总表

| 桌面操作 | 移动端等价操作 |
|---|---|
| 左键点击 | 单指点按（松手结算） |
| 滚轮（列表滚动） | 拖拽滚动（`Menu.touchDragScroll`；地图选择 / 模组管理 / **战役选择 / 战役地图 / 部队整备**） |
| 滚轮（触屏模式下，战场） | 捏合缩放 / 「- / +」按钮 |
| 滚轮 / 中键拖动（桌面大地图） | 捏合缩放 / 双指拖动（相机在两端一致启用） |
| 右键（撤销 / 取消选中） | 「撤销移动」按钮 |
| ESC（撤销 → 取消选中 → 退出键盘光标 → 游戏菜单） | 「撤销移动」按钮 → 「菜单」按钮（键盘光标为桌面专属，移动端无此步） |
| R 键（结算返回菜单） | 结算「返回主菜单」按钮 |
| 回车（聊天 / 发送） | 点按聊天浮层打开；软键盘回车发送 |
| 攻击确认框 / 结束回合保护 | 点按模态框「确认 / 取消」按钮（空格、回车、ESC 为桌面快捷键） |
| 悬停高亮 / 悬停预览 | 无（触屏无悬停；点按后可看选中态与范围高亮） |
| 方向键 / WASD + 空格（键盘光标） | 无（桌面专属；触屏直接点按目标格） |
| 键盘 1/2/3、G/M/A/F/V | 设置页点击开关（现有）；快捷键列于文案仅供参考 |

## 4. 代码入口一览

| 文件 | 职责 |
|---|---|
| `src/config.lua` | `isMobile / touchUI / OFFSET_X / OFFSET_Y`、`refreshPlatform()`、`isPortrait()`、`updateScale()`（含安全区 `love.window.getSafeArea()`）、设置持久化 `touchui=`；**战场相机单一来源**（`camZoom/camX/camY` + `cameraActive / mapContentRect / zoomFit / cameraAtDefault / resetCamera / clampCamera / screenToMap / mapToScreen / zoomAround / panBy / ensureVisible`） |
| `main.lua` | 移动端全屏、`toVirtual()` 坐标换算、竖屏输入守卫（mouse / key / textinput / **touch**）、`love.touchpressed / touchmoved / touchreleased / mousereleased` 转发 |
| `src/game.lua` | `Game:draw` 顶层 translate + 竖屏提示层；`Game:mousepressed` 触屏分支（结算按钮 / 聊天点按 / 菜单按钮 / **地图区点按延迟记录 `pendingTap`**）与桌面**中键拖动 `panDrag`**；`Game:mousereleased` 结算点按 / 结束拖动；**双指手势**（`Game:touchpressed / touchmoved / touchreleased`：捏合缩放 + 双指平移，`captureGesture` 基线）；`Game:wheelmoved` 大地图 / 触屏模式缩放战场 |
| `src/ui.lua` | `panelMetrics / buyPanelLayout / turnPanelLayout`（面板布局单一来源，绘制与命中共用）、`UI.MENU_BTN / GAMEOVER_BTN`、触屏按钮绘制与 `getPanelButtons` 注入；**地图块包在相机变换 + 视口裁剪内**（`UI.draw`；scissor 按屏幕坐标换算 `OFFSET + SCALE` 并在相机层结束复位 —— LÖVE 11 的 scissor 不受变换影响且 `push/pop` 不还原），缩放控件 `UI.zoomButtons / zoomButtonEnabled / hitZoomButton` 与绘制 `drawZoomControls()` 共用几何；FPS 与缩放控件绘制在屏幕空间 |
| `src/input.lua` | 「撤销移动」按钮处理（动画优先）、`Input.quitToMenu()`（R 键与触屏共用）；`screenToTile` 走相机逆变换 + 地图边距；缩放控件命中与动作；`Input.cursorConfirm` 走相机正变换；键盘光标 `ensureVisible` 跟随 |
| `src/menu.lua` | `Menu.setIME()` 偏移适配；`Menu.touchDragScroll()` 列表拖拽滚动（导出供战役界面复用）；触屏下悬停音效节流；`settingsLayout()` 设置页布局单一来源（触屏放大重排 + 「触屏模式」开关） |
| `src/menu_campaign.lua` | `MC.selectLayout / MC.mapLayout / MC.rosterLayout` 战役选择 / 地图 / 整备布局单一来源（绘制 / 命中 / 滚动 / 键盘跟随共用）；列表滚动（滚轮 / 触屏拖拽 / ↑↓ 跟随 + 指示条）；整备页名册 + 转正区像素滚动；简报长文本限行、目标折叠、敌军信息限宽；入口 `MC.wheelmovedSelect / wheelmovedMap / wheelmovedRoster / mousemovedSelect / mousemovedMap / mousemovedRoster` |

## 5. 待办（Phase 2 / 3）

### Phase 2 —— 触控体验打磨 ✅

**已实现**

| 项 | 说明 |
|---|---|
| 战斗面板触控目标放大 | 购买行高 20 → 34、操作按钮 26/22 → 40/36、单位色块 15 → 24、文字垂直居中（`panelMetrics()`，仅 `touchUI` 生效） |
| 面板命中区与绘制对齐 | 面板布局改为**单一来源**（`buyPanelLayout` / `turnPanelLayout` 同时驱动绘制与命中），顺带修复了桌面端历史存在的命中区漂移（此前"结束回合"按钮上半部实际会误触"切换攻击"） |
| 列表拖拽滚动 | 地图选择 / 模组管理列表：按住拖动按行滚动（替代滚轮），松手自动复位拖拽态 |
| 悬停音效节流 | 触屏模式不播放悬停音效（无悬停概念），仅保留面板按钮高亮 |
| 设置页触控目标放大 | `settingsLayout()` 重排卡片：开关 56×30、规模按钮 104×40、语言按钮 200×40，绘制/命中/悬停共用同一几何（桌面布局同步整理以容纳新开关） |
| 安全区适配 | `updateScale()` 在移动端按 `love.window.getSafeArea()` 计算缩放与居中偏移（刘海 / 挖孔 / 手势条留边）；API 缺失或非法值退化为全窗口 |
| 设置页「触屏模式」开关 | 设置页「显示选项 → 触屏模式」（持久化 `touchui=`），无需再手改设置文件 |

**待办**

| 项 | 说明 |
|---|---|
| 长按手势（可选） | 长按 = 撤销 / 取消的快捷替代（需处理与点击的先后冲突，暂缓） |

> 注：购买阶段的"取消选择"已可用——点按任意地图格即清除已选单位类型（无效位置会给出反馈）。

### Phase 3 —— 深度适配（3a 战场相机 ✅ / 3b-1 打包与性能 ✅ / 3b-2 Android 打包 ✅ / 3b-3 战役列表滚动与裁剪修正 ✅ / 3b-4 整备页滚动与文本溢出 ✅）

**已实现（Phase 3a）**

| 项 | 说明 |
|---|---|
| 地图缩放与平移 | 双指捏合缩放（整图适配 - 3.0 倍，锚点为双指中心）与双指拖动平移；大地图桌面端滚轮缩放 + 中键拖动；地图右上角「- / + / 适配(Fit)」控件（禁用态灰显）；单指点按延迟到松手结算，拖动超阈值 / 双指手势自动取消 |
| 相机单一来源 | `config` 持有 `camZoom/camX/camY` 与全部变换函数；地图绘制包在相机变换 + 视口裁剪内；点击 / 悬停 / 键盘光标 / 空格确认共用同一变换；地图生成 / 关卡装载 / 读档自动复位；小地图桌面端恒等 |

**已实现（Phase 3b-1）**

| 项 | 说明 |
|---|---|
| Windows 打包脚本 | `tools/package.ps1`：产出 `dist/NapoleonWar.love`（只收 main.lua / conf.lua / src / assets / mods / dlc，测试与文档不入包；**手工写 zip 条目以保证正斜杠**——PS 5.1 的 `Compress-Archive` 与 .NET Framework 的 `CreateFromDirectory` 会写反斜杠，属非标准 zip，LÖVE 解包子目录会失败）；打包后自动校验 main.lua 位于包根；`-Fuse` 可融合 Windows exe（需本机 love.exe，脚本会复制同目录 dll 并给出 rcedit 图标命令）。文件需保存为 UTF-8 with BOM（PS 5.1 解析中文注释） |
| 绘制裁剪 | `UI.visibleTileRange()`：缩放后只绘制视口内的格子（`UI.draw` 地图循环按可见范围迭代；桌面恒等 = 全图）——移动端缩放态显著减少冗余重绘 |
| 旋转 / resize 收尾 | `love.resize` → `config:updateScale()` + `Game:clearTouchState()`：尺寸变化后清理残留触点、手势基线与待定点按，避免旧坐标穿越新布局 |
| 移动端性能默认值 | `refreshPlatform()`：移动端默认关闭 FPS 显示、保持垂直同步；`loadSettings()` 随后执行，设置页选择仍可覆盖 |

**已实现（Phase 3b-3：战役列表滚动与相机裁剪修正）**

| 项 | 说明 |
|---|---|
| 战役选择页滚动 | `MC.selectLayout(n)` 单一来源（绘制 / 命中 / 滚动 / 键盘跟随共用）：卡片高度自适应（下限 60），超过一屏（≥5 章，含模组战役）启用滚动 + 指示条；滚轮 / 触屏拖拽（`Menu.touchDragScroll`）/ ↑↓ 跟随 |
| 战役地图滚动 | `MC.mapLayout(n)` 单一来源：节点行高 58、可视 5 关，≥6 关（模组战役可更长）启用滚动 + 指示条；命中与绘制共用行几何，点击 / 拖拽 / 键盘均对齐 |
| 滚轮路由 | `Game:wheelmoved` 在战役列表页提前分流（列表优先于战场相机），避免残留 `game.state` 把滚轮误送给相机 |
| 相机 scissor 修正 | LÖVE 11 的 scissor 是**屏幕坐标**且 `push/pop` 不还原：现按 `OFFSET + SCALE` 换算视口矩形，并在相机层结束显式 `setScissor()` 复位（此前触屏模式右侧面板 / 面板底部被裁掉；`SCALE≠1` 时地图视口裁剪错位） |
| 渲染验证 | 真实 LÖVE 引擎分段校验（复制游戏到临时目录，1300×700 / SCALE=1.226）：像素探针 before/after 对照（修复前右侧面板 / 地图右缘 / 面板底部均为背景色，修复后全部正常绘制）+ 战役选择（8 章滚到末行）/ 九关地图（滚到末关）截图核对 |

**已实现（Phase 3b-4：整备页滚动与文本溢出）**

| 项 | 说明 |
|---|---|
| 整备页滚动 | `MC.rosterLayout()` 单一来源（绘制 / 命中 / 悬停 / 滚动 / 键盘跟随共用）：名册卡片与**可转正募兵区并入同一像素滚动列表**（两种行高共存，上限按内容总高）；滚轮按卡片行距滚动、触屏拖拽（行距换算像素）、↑↓ 自动跟随；左侧滚动条 |
| 转正区可达性 | 此前名册 ≥4 支时转正区整体隐藏（`promoVisible()`）；现在随列表滚动始终可达，转正后名册增长也不会挤掉入口 |
| 简报限行 | `drawTextBlock` 支持 `maxLines`：简报限 11 行，超出截断并以省略号结尾（模组超长 brief 不越出左侧面板） |
| 右栏折叠 | 目标过多时按 `OBJ_BOTTOM` 折叠为省略行；敌军情报 / 援军波次用 `clipLine` 限宽单行；评级尾部按面板下缘 430 跳过，杜绝模组数据溢出面板 |
| 结算战报截断 | 战报行超出卡片高度上限时截断并标省略号（长名册不压住返回按钮） |
| 渲染验证 | 真实 LÖVE（1300×700 / SCALE=1.226）：10 支名册 + 2 支待转正 —— 顶部第 1 行卡片可见、第 5 行被裁掉；底部转正区标题与两行按钮完整可见；超长简报 11 行截断；8 目标 / 9 兵种 / 6 波援军时右栏全部文本 ≤ 430 |

**已实现（Phase 3b-2：Android 打包与模拟器验证）**

| 项 | 说明 |
|---|---|
| 构建工具链 | Windows + JDK 17 + Android SDK 34（build-tools 34.0.0）+ NDK 25.2.9519653 + CMake 3.22.1；[love2d/love-android](https://github.com/love2d/love-android) `11.5a`（LÖVE 11.5，`assembleEmbedNoRecordDebug/Release`） |
| 应用配置 | `com.sx1922.napoleonwar` / 版本 `1.9.0 (1900)` / 桌面名「拿破仑战争」/ `sensorLandscape` 横屏 / 由 `assets/icon.png` 生成各密度启动图标 |
| 方向修复 | SDL 会按创建窗口的宽高推断方向，竖屏启动时把 Activity 锁成竖屏；`GameActivity.setOrientationBis()` 覆写为 `SCREEN_ORIENTATION_SENSOR_LANDSCAPE`，保证任意持机方向都进入横屏 |
| 打包内容 | `game.love` 只含运行必需文件（main.lua / conf.lua / src / assets / mods / dlc / campaigns / 中文字体），zip 条目使用正斜杠；debug APK 内置 arm64-v8a / armeabi-v7a / x86_64 三套原生库 |
| 模拟器验证 | Pixel 6 API 34（x86_64）：冷启动进入横屏主菜单 → 本地热座 → 选图 → 双方购买 → 回合移动；单位选择 / 移动范围 / 面板按钮 / 返回键打开游戏菜单均正常；截图核对居中黑边、触屏放大行高与地图/面板无裁切 |
| 产物 | `dist/android/NapoleonWar-Android-1.9.0-debug.apk`（约 31 MB，debug 签名可直接侧载）；release 包由同一份源码构建后另行签名 |

**待办（Phase 3b-2 后续）**

| 项 | 说明 |
|---|---|
| 真机复验 | 真实 Android 设备的刘海 / 手势条安全区、软键盘（聊天 / 联机输入）、双指缩放手感与帧率；模拟器无刘海且使用软件 GPU 渲染 |
| release 签名 | 使用固定 keystore 构建并签名 release APK（当前 debug 包可直接安装，但不适合上架） |
| iOS 打包评估 | 待 Android 真机验证后评估 |

> Phase 3b-1 验证（2026-10）：无头测试 30 项（可见格裁剪边界与绘制量对比、`clearTouchState`、`main.lua` 的 `love.resize` 接线、移动端性能默认值与设置覆盖）、打包脚本实跑（`dist/NapoleonWar.love`：33 条目 / 372.7 KB / 0 反斜杠条目 / 无 docs·tools·dist 条目 / 解包后 21 个 Lua 文件语法校验 0 错误）。

## 6. 测试方式

| 方式 | 说明 |
|---|---|
| 桌面模拟 | 设置页开启「触屏模式」（或 `settings.txt` 写入 `touchui=1`）后启动，桌面端即出现全部触屏按钮与放大布局 |
| 无头测试 | 打桩 `love.system.getOS() → "Android"`，验证：平台检测、居中偏移换算（1600×720 下 OFFSET_X=118）、偏移后点击命中、菜单 / 撤销 / 结算按钮、聊天点按、竖屏守卫、桌面回归（touchui=0 时按钮不出现）；设置页布局测试（桌面旧坐标命中、触屏放大后命中、触屏模式开关往返、安全区缩放与退化） |
| 真机渲染校验 | 将游戏复制到临时目录、替换 `main.lua` 为分段脚本后用本机 LÖVE 运行（真实字体 / 渲染管线）：像素探针断言（如相机模式下右侧面板像素 ≠ 背景）+ 关键页面截图（base64 输出解码 PNG）人工核对；用于无头打桩无法覆盖的绘制语义（如 scissor） |
| 真机 | 使用 love-android 打包后测试软键盘（聊天 / 联机输入）、全屏、安全区留边、旋转提示、**双指捏合与拖动的手感与灵敏度** |

> Phase 3a 无头测试（96 项，2026-10）：相机数学（恒等 / 往返 / 锚点固定 / 上下限 / 边缘夹取 / 平移换算 / 光标跟随）、战役小地图（边距命中 / zoom1 强制居中 / 放大后可平移）、缩放控件（桌面不绘制 / 触屏命中与禁用态 / 点击仅缩放不落到地图）、触屏延迟点按（松手结算 / 拖动取消 / 双指取消与抑制）、双指手势（捏合放大 / 同向平移不改缩放 / 桌面不生效）、滚轮缩放（锚点保持 / 桌面不变）、绘制与桌面回归、战斗链回归（选中 / 近战伤害 / 移动动画）、战役流程回归（阿尔科莱坚守与援军）。

## 7. 已知限制

- 触屏无悬停：悬停格子描边、面板按钮悬停音效在移动端不触发（设计如此）；
- 彩色信纸式黑边内点按会被判为无效操作（播放错误音），属预期交互反馈；
- 逻辑画布为固定 1060×560：小屏手机上 UI 元素相对偏小 —— Phase 2 已把触控目标放大到 30-40 逻辑像素，Phase 3a 起可用**双指缩放 / 平移**把战场放大到 3 倍细看；
- 缩放 / 平移为**双指手势**（单指保留点选 / 移动指令）；地图右上角提供「- / + / 适配」按钮，单指亦可缩放与复位；大地图在桌面端也启用同一套相机（滚轮 / 中键）；
- 触屏点按为**松手结算**（桌面为按下即响应）：极快连点可能出现瞬时延迟感，属识别手势的必要代价；
- 战役选择 / 战役地图 / 部队整备的列表滚动需在列表区内拖动（拖出区域自动中止，避免误滚动）；滚到边界时末行会完整落入可视区，滚动途中被列表区边缘切掉的行不绘制也不可点按；
- 安全区依赖 `love.window.getSafeArea()`（LÖVE 11.4+）：旧版本运行时自动退化为全窗口（无留边，但不报错）；
- 联机对战在移动端与桌面端协议完全兼容（同一套 TCP 消息），可跨平台对战。