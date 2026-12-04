# Napoleon War 文档中心

> 本目录是游戏的完整文档体系入口。所有文档以**中文正文**编写（根目录 README 为中英双语），
> 按读者分为「玩家」「模组作者」「开发者」「策划 / 设计」四条阅读路径。

## 目录结构

```
NapoleonWar/
├── README.md                     # 玩家手册（双语：安装、操作、规则、联机、模组概览）
├── CHANGELOG.md                  # 更新日志与玩家更新公告（版本变更、兼容说明）
├── docs/
│   ├── README.md                 # 本文件：文档中心（索引 + 维护约定）
│   ├── GDD.md                    # 游戏设计文档（现行系统的权威说明）
│   ├── CAMPAIGN_DESIGN.md        # 战役模式设计（已实现 P0-P2b 三章 9 关；后续章节与 P3+ 为蓝图）
│   ├── ROADMAP.md                # 开发路线图（版本节奏与优先级）
│   ├── MOBILE_UI.md              # 移动端适配设计（触屏交互 / 居中画布 / 阶段规划）
│   ├── MODDING_GUIDE.md          # 模组开发指南（格式、API、沙箱、热重载）
│   └── archive/
│       └── REACTOR_SIM_V2.md     # ⚠️ 归档：非本游戏内容（误入的核反应堆仿真文档）
├── tools/
│   └── package.ps1               # 打包脚本：dist/NapoleonWar.love（-Fuse 可融合 Windows exe）
└── dist/                         # 打包产物（运行 tools/package.ps1 生成，不入版本库）
```

## 阅读路径

| 你是 | 建议顺序 |
|---|---|
| 玩家 | 根 [README](../README.md)（操作 / 规则 / 联机） → GDD §4-8（规则细节） |
| 模组作者 | 根 README 模组章节 → [MODDING_GUIDE](./MODDING_GUIDE.md) → GDD §13 |
| 开发者 | [GDD](./GDD.md) 全文 → MODDING_GUIDE（钩子 / 沙箱） → [ROADMAP](./ROADMAP.md)（当前任务） |
| 策划 / 设计 | GDD §16-18 → [CAMPAIGN_DESIGN](./CAMPAIGN_DESIGN.md) → ROADMAP |

## 文档清单

| 文档 | 内容 | 受众 | 状态 |
|---|---|---|---|
| [README.md](../README.md) | 玩家手册：安装、操作、规则、联机、模组概览 | 玩家 | 随版本更新 |
| [CHANGELOG.md](../CHANGELOG.md) | 更新日志与玩家更新公告：版本变更、兼容提示、历史版本速览 | 全部 | 随版本更新 |
| [GDD.md](./GDD.md) | 现行系统权威说明（状态机 / 地图 / 战斗 / 经济 / 联机 / 存档 / 模组） | 开发者 | 现行 v1.2.0 |
| [CAMPAIGN_DESIGN.md](./CAMPAIGN_DESIGN.md) | 战役模式完整设计（战役结构 / 部队继承 / 数据格式 / 分阶段实施） | 开发者、策划 | P0-P2b（意大利章 4 关 / 埃及章 3 关 / 马伦哥章 2 关 / 评分与转正 / 多战役独立存档）已实现；后续历史章与 P3+ 为蓝图 |
| [ROADMAP.md](./ROADMAP.md) | 版本节奏、近期 / 中期 / 长期规划、影响模块 | 全部 | 随版本更新 |
| [MOBILE_UI.md](./MOBILE_UI.md) | 移动端适配：触屏交互映射、居中画布、Phase 2/3 规划 | 开发者 | Phase 1/2/3a（战场相机）已实现；打包为 Phase 3b |
| [MODDING_GUIDE.md](./MODDING_GUIDE.md) | 模组格式、核心 API、完整示例、常见问题 | 模组作者 | 现行 |
| [archive/REACTOR_SIM_V2.md](./archive/REACTOR_SIM_V2.md) | 非本游戏内容（误置归档，不维护、不导航） | — | 归档 |

## 维护约定

### 1. 代码变更 → 文档同步对照表

| 改动内容 | 需同步更新 |
|---|---|
| 单位数值 / 规则默认值（`unitdefs.lua` / `modloader.rules`） | GDD §5-8 |
| 战斗结算逻辑（`combat.lua`） | GDD §7 |
| 地图 / 地形（`map.lua`） | GDD §4 |
| 网络协议（`network.lua` 消息增删） | GDD §10.4 |
| 存档格式（`game.lua` 存档函数） | GDD §12 |
| 模组 API（`modloader.lua` 新字段 / 钩子） | MODDING_GUIDE + GDD §13 |
| 玩家可见界面 / 快捷键 | 根 README「操作说明」+ GDD §11 |
| 战役系统（`campaign.lua` / `scenario.lua` / `objective.lua` / 内置战役数据） | GDD §17 + ROADMAP 阶段状态 + CAMPAIGN_DESIGN 状态标注 |
| 触屏交互 / 移动端适配 | MOBILE_UI.md（触屏入口变更时同步映射表） |
| 发布 / 打包（`tools/package.ps1`、包内容清单） | MOBILE_UI.md Phase 3b + ROADMAP「平台与生态」 |
| 新功能上线 | ROADMAP 状态更新 + GDD 对应章节补充 |

### 2. 版本号与状态

- **现行类文档**（GDD、MODDING_GUIDE）：头部标注与游戏一致的版本号（当前 v1.2.0）。
- **设计类文档**（CAMPAIGN_DESIGN）：单独标注状态：`草案 → 评审 → 实施中 → 已实现`；
  功能实现后，设计要点并入现行文档，设计文档保留作为演进记录。
- **规划类文档**（ROADMAP）：状态使用：`✅ 已完成 / ⏳ 进行中 / 📋 计划 / 💡 构思`。

### 3. 语言

- `docs/` 正文以中文编写；根 README 保持中英双语。
- 游戏内新增玩家可见文案必须同时提供中文与英文（沿用 `config.useChinese` 三元写法）。

### 4. 归档规则

- 被替代、过期或**非本项目**的文档移入 `docs/archive/`，不删除、不在索引中导航。
- 归档文档头部必须加说明（来源、归档原因、是否维护）。

### 5. 文档不混装

- GDD 只描述**已实现**的系统；未实现功能一律放设计文档（CAMPAIGN_DESIGN / ROADMAP），
  避免"文档写了但代码没有"的误导。

## 资源约定

| 资源 | 用途 |
|---|---|
| `assets/icon.png`（256×256，NW 军图符号） | 游戏窗口图标（`conf.lua` 的 `t.window.icon`）、README 展示、文档配图 |
| `assets/icon.ico` | Windows 可执行文件打包图标（发布流程使用） |
| `assets/unit_*.png` | 单位算子贴图（代码按单位 key 自动加载，新增单位需提供同名贴图，缺失时回退符号绘制） |