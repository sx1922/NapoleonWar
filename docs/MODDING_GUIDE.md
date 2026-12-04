# Napoleon War 模组开发指南

## 目录

1. [快速开始](#快速开始)
2. [模组结构与文件格式](#模组结构与文件格式)
3. [核心 API 参考](#核心-api-参考)
4. [单位定义详解](#单位定义详解)
5. [规则覆盖系统](#规则覆盖系统)
6. [自定义地图](#自定义地图)
7. [战役模组（P3）](#战役模组p3)
8. [钩子系统](#钩子系统)
9. [自定义 AI](#自定义-ai)
10. [模组配置系统](#模组配置系统)
11. [模组资源管理](#模组资源管理)
12. [模组间通信（事件总线）](#模组间通信事件总线)
13. [依赖管理与版本控制](#依赖管理与版本控制)
14. [沙箱安全机制](#沙箱安全机制)
15. [热重载与开发调试](#热重载与开发调试)
16. [最佳实践与常见问题](#最佳实践与常见问题)
17. [完整示例：从零创建一个模组](#完整示例从零创建一个模组)

---

## 快速开始

### 1. 创建模组文件

在 `mods/` 目录下创建一个 `.lua` 文件，例如 `mods/my_mod.lua`：

```lua
-- mods/my_mod.lua
return {
    name = "我的第一个模组",
    version = "1.0.0",
    author = "开发者名称",
    description = "这是一个示例模组，添加了新单位和规则调整。",
    apiVersion = "1.0.0",  -- 必须声明兼容的 API 版本
    
    -- 依赖其他模组（可选）
    requires = {
        "core_mod >= 1.0.0",  -- 依赖 core_mod 版本 >= 1.0.0
    },
    
    -- 单位定义（详见下文）
    units = {
        -- 单位定义...
    },
    
    -- 规则覆盖（可选）
    rules = {
        startFunds = 500,
        maxUnits = 15,
    },
    
    -- 自定义地图（可选）
    maps = {
        my_map = {
            name = "我的地图",
            cols = 20,
            rows = 14,
            data = {
                "00000000000000000000",
                "00011111111111110000",
                -- ... 14 行
            },
        },
    },
    
    -- 钩子函数（可选）
    hooks = {
        onLoad = function()
            print("模组加载完成！")
        end,
    },
    
    -- 自定义 AI（可选）
    ai = {
        update = function(game)
            -- 自定义 AI 逻辑
        end,
    },
}
```

### 2. 安装与测试

1. 将 `.lua` 文件放入 `mods/` 目录
2. 启动游戏，进入"模组管理"菜单
3. 勾选你的模组并点击"重新加载"
4. 进入游戏测试

---

## 模组结构与文件格式

### 基本结构

每个模组是一个返回 Lua 表的 `.lua` 文件：

```lua
return {
    -- 必需字段
    name = "模组显示名称",
    version = "1.0.0",        -- 语义化版本号
    author = "作者名",
    description = "模组描述",
    apiVersion = "1.0.0",     -- 必须声明兼容的 API 版本
    
    -- 可选字段
    requires = {},            -- 依赖列表
    units = {},               -- 单位定义
    rules = {},               -- 规则覆盖
    maps = {},                -- 自定义地图
    campaign = {},            -- 战役数据（P3：注册一部可玩战役，见「战役模组」）
    hooks = {},               -- 生命周期钩子
    ai = {},                  -- 自定义 AI
    configSchema = {},        -- 配置模式（用于 UI 生成）
    defaultConfig = {},       -- 默认配置
    config = {},              -- 用户配置（运行时填充）
    resources = {},           -- 资源文件列表
}
```

### 字段详解

| 字段 | 类型 | 必需 | 说明 |
|------|------|------|------|
| `name` | string | 是 | 模组显示名称（支持中文） |
| `version` | string | 是 | 语义化版本号，如 `"1.0.0"` |
| `author` | string | 否 | 作者名称 |
| `description` | string | 否 | 模组功能描述 |
| `apiVersion` | string | **是** | 必须声明兼容的 API 版本，如 `"1.0.0"` |
| `requires` | table | 否 | 依赖列表，支持版本范围 |
| `units` | table | 否 | 单位定义表 |
| `rules` | table | 否 | 规则覆盖表 |
| `maps` | table | 否 | 自定义地图表 |
| `campaign` | table | 否 | 战役数据（P3：在「战役模式」注册一部新战役；需 `id` + `scenarios`，见「战役模组」） |
| `hooks` | table | 否 | 钩子函数表 |
| `ai` | table/function | 否 | 自定义 AI 逻辑 |
| `configSchema` | table | 否 | 配置模式定义（用于 UI 自动生成） |
| `defaultConfig` | table | 否 | 默认配置值 |
| `config` | table | 否 | 用户配置（运行时自动填充） |
| `resources` | table | 否 | 资源文件列表 |

---

## 核心 API 参考

### 全局 `mod` 对象

在模组脚本的沙箱环境中，全局可用 `mod` 对象：

```lua
mod.name        -- 模组名称
mod.file        -- 模组文件名
mod.version     -- 模组版本
mod.author      -- 作者
mod.config      -- 配置表（读写）
mod.getConfig(key, default)  -- 获取配置值
mod.setConfig(key, value)    -- 设置配置值（自动保存）
mod.on(event, callback)      -- 监听事件
mod.emit(event, ...)         -- 触发事件
mod.loadImage(path)          -- 加载图片资源
mod.loadSound(path)          -- 加载音效资源
mod.loadData(path)           -- 加载数据文件
mod.log(...)    -- 普通日志
mod.warn(...)   -- 警告日志
mod.error(...)  -- 错误日志（会抛出错误）
```

### 全局 `ModLoader` 对象

在钩子函数和沙箱中可通过 `_G.ModLoader` 访问：

```lua
ModLoader.getModInfo(file)     -- 获取模组信息
ModLoader.getAllMods()         -- 获取所有模组列表
ModLoader.getCampaignList()    -- 获取启用模组提供的战役列表（P3）
ModLoader.loadModResource(file, path, type)  -- 加载资源
ModLoader.emitEvent(event, ...)  -- 发送事件
ModLoader.onEvent(event, cb)   -- 监听事件
ModLoader.offEvent(event, cb)  -- 取消监听
ModLoader.hotReload(file)      -- 热重载模组
ModLoader.checkApiCompatibility(mod)  -- 检查兼容性
```

### 模组描述符结构

```lua
{
  file = "mod_file.lua",      -- 文件名
  path = "path/to/mod.lua",   -- 绝对路径
  dir = "mods/",              -- 所在目录
  tag = "MOD",                -- "MOD" 或 "DLC"
  name = "模组名",
  version = "1.0.0",
  author = "作者",
  description = "描述",
  apiVersion = "1.0.0",
  units = {...},              -- 单位定义
  hooks = {...},              -- 钩子函数
  maps = {...},               -- 地图
  ai = {...},                 -- 自定义 AI
  rules = {...},              -- 规则覆盖
  campaign = {...},           -- 战役数据（P3）
  requires = {...},           -- 依赖列表（已解析）
  configSchema = {...},       -- 配置模式
  defaultConfig = {},         -- 默认配置
  config = {},                -- 用户配置
  resources = {},             -- 资源列表
  error = nil,                -- 错误信息（如有）
  warnings = {},              -- 警告列表
  unitKeys = {},              -- 注册的单位 key 列表
  loaded = false,             -- 是否已加载
  enabled = true,             -- 是否启用
  sandboxEnv = {...},         -- 沙箱环境
}
```

---

## 单位定义详解

### 单位定义结构

```lua
units = {
    unit_key = {
        -- 基础属性
        nameCN = "中文名",      -- 中文名称（必需）
        nameEN = "English",     -- 英文名称（必需）
        cost = 50,              -- 购买花费（必需）
        speed = 3,              -- 移动力（必需）
        hp = 50,                -- 血量（必需）
        melee = 20,             -- 近战伤害（必需）
        rangeDmg = {            -- 远程伤害表（可选）
            [1] = 10,           -- 1 格距离伤害
            [2] = 8,            -- 2 格距离伤害
            [3] = 5,            -- 3 格距离伤害
        },
        range = 2,              -- 射程（有 rangeDmg 时必需）
        
        -- 分类与外观
        class = "infantry",     -- 兵种类别（必需）
        color = {1, 0.5, 0.2},  -- RGB 颜色（0-1，必需）
        symbol = "X",           -- NATO 符号（单字符，必需）
        
        -- 可选属性
        canMoveAndShoot = false, -- 移动后可射击（骑兵/炮兵特性）
        armor = 0,              -- 护甲值
        traits = {},            -- 特性标签表
    },
}
```

### 兵种类别 (class)

| 类别 | 说明 | 典型特性 |
|------|------|----------|
| `infantry` | 步兵 | 可进入建筑，受建筑掩体保护 |
| `cavalry` | 骑兵 | 高移动力，不可进建筑 |
| `artillery` | 火炮 | 远程攻击，不可进建筑，需部署 |
| `special` | 特种 | 自定义特殊类别 |

### 颜色格式

`color = {r, g, b}` 其中每个分量为 0-1 之间的浮点数：

```lua
-- 常用颜色示例
color = {1, 1, 1}       -- 白色
color = {0.8, 0.2, 0.2} -- 红色系
color = {0.2, 0.5, 0.8} -- 蓝色系
color = {0.3, 0.7, 0.3} -- 绿色系
color = {0.9, 0.7, 0.2} -- 黄/金色系
color = {0.5, 0.3, 0.1} -- 棕色系
```

### 完整单位示例

```lua
units = {
    -- 重装步兵
    heavy_inf = {
        nameCN = "重装步兵", nameEN = "Heavy Infantry",
        cost = 40, speed = 2, hp = 70,
        melee = 30, rangeDmg = {[1] = 8}, range = 1,
        class = "infantry",
        color = {0.4, 0.4, 0.5},
        symbol = "H",
    },
    
    -- 狙击手
    sniper = {
        nameCN = "狙击手", nameEN = "Sniper",
        cost = 60, speed = 2, hp = 40,
        melee = 5, rangeDmg = {[3]=20, [4]=15, [5]=10}, range = 5,
        class = "infantry",
        color = {0.3, 0.3, 0.3},
        symbol = "S",
    },
    
    -- 火箭炮
    rocket = {
        nameCN = "火箭炮", nameEN = "Rocket Artillery",
        cost = 180, speed = 1, hp = 25,
        melee = 5, rangeDmg = {[4]=35, [5]=30, [6]=25}, range = 6,
        class = "artillery",
        color = {0.6, 0.2, 0.1},
        symbol = "R",
    },
}
```

---

## 规则覆盖系统

### 支持的规则字段

```lua
rules = {
    startFunds = 500,           -- 初始资金（覆盖对战规模默认值）
    incomePerTurn = 25,         -- 每回合收入
    maxUnits = 12,              -- 每方最大单位数
    buildingCover = 15,         -- 建筑掩体减伤
    guardRiverBonus = 15,       -- 近卫军涉水近战加成
    lineOfSight = true,         -- 远程攻击需视线
    riverBlocksRanged = true,   -- 河流阻挡远程攻击
    riverCost = 3,              -- 河流移动力消耗
    turnLimit = 20,             -- 回合上限（可选；超过后按双方剩余总 HP 判定胜负）
}
```

### 规则生效优先级

1. 游戏默认值
2. 对战规模默认值（小/中/大）
3. **模组规则覆盖**（按拓扑排序顺序，后加载覆盖先加载）
4. 服务器/房主设置（如有）

### 联机兼容性（签名规则）

- 联机房间会交换 `ModLoader:signature()`：只统计启用且加载成功的 **units / rules / hooks** 模组（`文件@版本` 排序后哈希）
- 双方签名不一致时，房主**不能开局**，房间内会显示两个签名；请让双方启用相同的单位/规则/钩子模组
- **只提供地图的模组不计入签名**：地图由房主在开局时通过 `MAP_SYNC` 同步实际网格，客户端无需安装
- 自定义 AI（`ai`）只在本地 BOT 对战使用，不影响联机签名

---

## 自定义地图

### 地图数据格式

```lua
maps = {
    map_key = {
        name = "地图名称",
        nameCN = "地图中文名",   -- 可选，联机房间/地图列表按语言显示
        nameEN = "Map Name",
        author = "作者名",
        cols = 20,      -- 列数（4-40）
        rows = 14,      -- 行数（4-28）
        -- 可选：自定义双方部署区（列范围；不写则左/右各 4 列）
        deploy = { [1] = { 1, 3 }, [2] = { 18, 20 } },
        data = {        -- 字符串数组，每行一个字符串
            "00000000000000000000",
            "00011111111111110000",
            "00010000000000010000",
            -- ... 共 rows 行
        },
        -- 或使用生成函数
        generate = function(cols, rows)
            local grid = {}
            for y = 1, rows do
                grid[y] = {}
                for x = 1, cols do
                    grid[y][x] = 0  -- 0=空地, 1=河流, 2=建筑
                end
            end
            return grid
        end,
    },
}
```

### 地形编码

| 值 | 含义 | 说明 |
|------|------|------|
| `0` | 空地 | 普通平地，移动力消耗 1 |
| `1` | 河流 | 移动力消耗 +1（默认），阻挡远程攻击 |
| `2` | 建筑 | 仅步兵可进入，提供掩体减伤 |

### 地图限制

- 尺寸：4×4 到 40×28（超出会被裁剪；大地图在游戏内自动启用相机缩放 / 平移）
- 所有行长度必须一致
- 只能包含字符 `0` `1` `2`
- `deploy` 的列范围会自动裁剪到 1..cols，并保证 `x1 <= x2`
- **联机**：房主可在房间内选择任意内置图/模组地图；开局时会把实际网格（含 `generate` 随机结果）与部署区同步给客户端，因此客户端不必安装同一张地图模组

---

## 战役模组（P3）

在返回表中加入 `campaign` 字段即可在「战役模式」注册一部新战役（也可把文件放入 `campaigns/` 目录，模组管理 tag 显示为 `CAMPAIGN`）；战役与内置章节共用目标判定、评级、核心单位养成与独立存档（`campaign_save_<战役id>.txt`）。

```lua
return {
    name = "我的战役",
    version = "1.0.0",
    apiVersion = "1.0.0",

    maps = {
        my_map = { name = "My Map", cols = 16, rows = 12, data = {
            "0000000000000000",
            -- ...（16 列 × 12 行）
        } },
    },

    campaign = {
        id = "my_campaign",                  -- 唯一 id（不得与内置章节或其他模组重复）
        titleCN = "我的战役", titleEN = "My Campaign",
        year = "1805",
        carryCap = 0.5,                      -- 结余结转上限（关卡拨款比例，缺省 0.5）
        startRoster = {                      -- 初始核心单位（可省略 = 空名册开局）
            { key = "line_inf", nameCN = "第 1 连", nameEN = "1st Company" },
        },
        scenarios = {
            first = {
                nameCN = "第一关", nameEN = "First Battle",
                year = "1805.1",
                entry = true,                -- 章节入口
                map = "my_map",              -- 字符串 = 引用本模组 maps 的 key（也可内联 { data = ... }）
                briefCN = "历史背景与任务说明", briefEN = "Briefing",
                player = { funds = 300, coreLimit = 4, deployZone = { 1, 4 } },
                enemy = {
                    units = { { key = "line_inf", x = 12, y = 6 } },
                    ai = "defensive",        -- 可选：standard / defensive（目标感知）
                    reinforcements = { { turn = 3, units = { { key = "militia", x = 14, y = 8 } } } },
                },
                objectives = {               -- 至少一条；类型见下表
                    { type = "destroy", primary = true, descCN = "歼灭全部敌军", descEN = "Destroy all enemies" },
                    { type = "score", gold = { turns = 6, losses = 1 }, silver = { turns = 9 } },
                },
                rules = {},                  -- 本关规则覆盖（关卡结束自动恢复）
                rewards = { funds = 60 },
                next = { "second" },         -- 后继关卡（可多条 → 分支）
            },
            second = { --[[ 同结构 ]] },
        },
    },
}
```

**战役字段**

| 字段 | 必需 | 说明 |
|---|---|---|
| `id` | 是 | 战役唯一 id；与内置章节或已注册模组冲突时本战役被忽略（写入模组警告，不影响其他模组） |
| `scenarios` | 是 | 关卡表（key = 关卡 id）；每关至少要有 `objectives`，否则该关被剔除 |
| `titleCN/titleEN/year` | 否 | 战役标题与年代（缺省回退 id / 空串） |
| `order` | 否 | 关卡顺序；省略时按 `entry = true` 与 `next` 图推导（孤立关卡按 id 排序补入） |
| `startRoster` | 否 | 初始核心单位 `{ key, nameCN, nameEN }`（key 可为内置单位或本模组单位） |
| `carryCap` | 否 | 结余结转上限（默认 0.5；内置埃及章用 0.25 表达"补给匮乏"） |
| `introCN/introEN` | 否 | 章节序章正文（首次进入战役时的序章页；多段自动换行） |
| `introQuoteCN/introQuoteEN` | 否 | 序章页的历史名言（配 `introQuoteByCN/introQuoteByEN` 出处） |

**关卡字段**与内置章节完全一致（`nameCN/nameEN/year/map/briefCN/briefEN/story/player/enemy/objectives/rules/rewards/next/entry`），详见 [CAMPAIGN_DESIGN.md](./CAMPAIGN_DESIGN.md) §4。

**叙事字段**（可选）：`story = { backgroundCN/backgroundEN, situationCN/situationEN, quoteCN/quoteEN, quoteByCN/quoteByEN, aftermathCN/aftermathEN }` —— 简报页按「历史背景 / 战场态势 / 本次任务（brief）」三段排版（各限 3/3/2 行）并显示名言；`aftermath` 在战后结算页显示为「史实结果」一行。未提供 `story` 时简报回退为 `briefCN/briefEN` 单段（限 11 行）。

**目标类型**（`objectives`）：

| type | 判定 | 关键字段 |
|---|---|---|
| `destroy` | 歼灭全部敌军或 `count` 支（有关卡援军时自动等全部波次入场后判定） | `count`（可选） |
| `capture` | 在 `(x, y)` 驻留累计满 `turns` 回合（丢失清零） | `x/y/turns` |
| `hold` | `(x, y)` 在第 `turns` 回合前始终由己方控制（丢失立即失败） | `x/y/turns` |
| `survive` | 存活至第 `turns` 回合 | `turns` |
| `score` | 非判定项：承载评级阈值 `gold = { turns, losses }` / `silver = { turns }`（不配置则该关不评星） | `gold/silver` |

**注意**

- 战役模组运行时自动部署核心名册，玩家不经过自由对战的购买流程；敌军由内置 AI 指挥。
- 简报页排版有上限：无 `story` 时 `briefCN/briefEN` 超长显示前 11 行（末尾省略号）；有 `story` 时背景 / 态势各限 3 行、任务限 2 行；目标过多时列表折叠，敌军兵种过多时情报行限宽。
- 战役内联地图（`map.data` / `map.generate`）尺寸上限 40×28；超过 20×14 的地图进入关卡时由战场相机整图适配（滚轮 / 中键拖动或双指缩放查看）。
- 无效目标会被剔除并在模组管理写入警告（未知 `type`、`capture/hold` 缺 `x/y`、`survive` 缺 `turns`）；关卡若没有有效目标则整关忽略。
- 在模组管理中禁用 / 重新加载后，战役列表即时更新（存档保留）。
- 完整可运行示例见 `campaigns/example_campaign.lua`。

---

## 钩子系统

### 可用钩子列表

```lua
hooks = {
    -- 生命周期
    onLoad = function() end,           -- 模组加载时
    onUnload = function() end,         -- 模组卸载/重载前
    
    -- 对局流程
    onGameStart = function(game) end,   -- 对局开始
    onTurnStart = function(game) end,   -- 回合开始
    onTurnEnd = function(game) end,     -- 回合结束
    onPhaseChange = function(game, phase) end,  -- 阶段切换
    
    -- 购买阶段
    onBuy = function(game, defKey, x, y) end,    -- 购买单位
    onBuyDone = function(game) end,               -- 购买完成
    
    -- 单位事件
    onUnitCreate = function(game, unit) end,      -- 单位创建
    onUnitDelete = function(game, unit) end,      -- 单位删除
    onUnitMove = function(game, unit, fromX, fromY, toX, toY) end,  -- 单位移动
    onUnitAttack = function(game, attacker, defender, isRanged) end,  -- 单位攻击
    onUnitKilled = function(game, unit, killer) end,  -- 单位被击毁
    
    -- 建筑
    onBuildingCapture = function(game, building, player) end,  -- 建筑被占领
    
    -- 回合阶段
    onPhaseChange = function(game, phase) end,  -- 阶段切换
    
    -- 胜负
    onVictory = function(game, winner) end,   -- 胜利
    onDefeat = function(game, loser) end,     -- 失败
    
    -- 聊天
    onChat = function(game, playerId, text) end,  -- 聊天消息
}
```

### 钩子使用示例

```lua
hooks = {
    onLoad = function()
        mod.log("模组已加载")
    end,
    
    onGameStart = function(game)
        -- 给玩家 1 额外资金
        game.funds[1] = game.funds[1] + 100
    end,
    
    onUnitKilled = function(game, unit, killer)
        -- 击杀奖励
        if killer and killer.owner == 1 then
            game.funds[1] = game.funds[1] + 10
        end
    end,
    
    onChat = function(game, playerId, text)
        -- 聊天指令处理
        if text:sub(1, 1) == "!" then
            -- 处理指令
        end
    end,
}
```

### 钩子参数说明

| 参数 | 类型 | 说明 |
|------|------|------|
| `game` | table | 游戏状态对象 |
| `unit` | table | 单位对象 |
| `phase` | number | 当前阶段 (`config.TurnPhase.MOVE` 或 `ATTACK`) |
| `playerId` | number | 玩家 ID (1 或 2) |
| `text` | string | 聊天文本 |

---

## 自定义 AI

### AI 结构

```lua
ai = {
    update = function(game)
        -- 每帧调用（仅在 AI 回合且无动画时）
        -- 实现自定义 AI 逻辑
    end,
}
```

或简写为函数：

```lua
ai = function(game)
    -- 等同于 ai.update = function(game)
end
```

### AI 可用工具

```lua
-- 在 AI 函数中可用的工具
game.units              -- 所有单位列表
game.funds              -- 资金表 {p1, p2}
game.currentPlayer      -- 当前玩家
game.turnPhase          -- 当前阶段
game.map                -- 地图数据
game:getUnitAt(x, y)    -- 获取指定坐标单位
game:getUnitById(id)    -- 通过 ID 获取单位

-- 移动计算
local tiles, costs = Move.calcMovableTiles(unit, units, phase, playerId)
-- 返回可达格子表和消耗表

-- 执行移动
game:requestMove(unit, tx, ty, cost)

-- 攻击
Combat.performAttack(attacker, defender, units)
```

### AI 示例：简单的激进 AI

```lua
ai = {
    update = function(game)
        if game.currentPlayer ~= 2 then return end
        if #game.moveAnimations > 0 then return end
        
        -- 简单策略：每个单位向最近敌人移动/攻击
        for _, unit in ipairs(game.units) do
            if unit.owner == 2 and unit:canMove() then
                -- 寻找最近敌人
                local nearest, minDist = nil, math.huge
                for _, enemy in ipairs(game.units) do
                    if enemy.owner == 1 then
                        local d = math.abs(unit.x - enemy.x) + math.abs(unit.y - enemy.y)
                        if d < minDist then
                            minDist, nearest = d, enemy
                        end
                    end
                end
                
                if nearest then
                    -- 尝试攻击
                    if unit.range > 0 and minDist <= unit.range then
                        Combat.performAttack(unit, nearest, game.units)
                    else
                        -- 移动靠近
                        local tiles, costs = Move.calcMovableTiles(unit, game.units, config.TurnPhase.MOVE, 2)
                        -- 找最近的可达格子
                        local bestTile, bestDist = nil, math.huge
                        for y, row in pairs(tiles) do
                            for x, _ in pairs(row) do
                                local d = math.abs(x - nearest.x) + math.abs(y - nearest.y)
                                if d < bestDist then
                                    bestDist, bestTile = d, {x=x, y=y}
                                end
                            end
                        end
                        if bestTile then
                            game:requestMove(unit, bestTile.x, bestTile.y, costs[bestTile.y][bestTile.x])
                        end
                    end
                end
            end
        end
    end,
}
```

---

## 模组配置系统

### 配置模式定义

```lua
configSchema = {
    difficulty = {
        type = "select",          -- 类型：select/number/boolean/string
        label = "难度",           -- 显示名称
        options = {"简单", "普通", "困难"},  -- 选项（仅 select）
        default = "普通",
        description = "AI 难度等级",
    },
    startingGold = {
        type = "number",
        label = "初始金币",
        min = 100, max = 1000, step = 50,
        default = 300,
        description = "初始资金数量",
    },
    enableNewUnit = {
        type = "boolean",
        label = "启用新单位",
        default = true,
    },
}
```

### 默认配置与用户配置

```lua
defaultConfig = {
    difficulty = "普通",
    startingGold = 300,
    enableNewUnit = true,
}

-- 用户修改后的配置会自动保存到 mods_config.txt
-- 下次启动自动加载
```

### 在代码中使用配置

```lua
hooks = {
    onGameStart = function(game)
        local difficulty = mod.getConfig("difficulty", "普通")
        local gold = mod.getConfig("startingGold", 300)
        
        if difficulty == "简单" then
            game.funds[1] = gold + 100
        elseif difficulty == "困难" then
            game.funds[1] = gold - 50
        end
    end,
}
```

---

## 模组资源管理

### 资源目录结构

```
mods/
  my_mod.lua
  my_mod/              -- 同名目录存放资源
    images/
      unit_heavy.png
    sounds/
      cannon.wav
    data/
      custom_data.lua
```

### 资源加载

```lua
-- 在模组代码中
local img = mod.loadImage("images/unit_heavy.png")
local snd = mod.loadSound("sounds/cannon.wav")
local data = mod.loadData("data/custom_data.lua")

-- 或通过 ModLoader
ModLoader:loadModResource("my_mod.lua", "images/unit_heavy.png", "image")
```

### 支持的资源类型

| 类型 | 扩展名 | 加载函数 | 返回值 |
|------|--------|----------|--------|
| 图片 | .png, .jpg | `loadImage` / `loadModResource(..., "image")` | `Image` 对象 |
| 音效 | .wav, .ogg | `loadSound` / `loadModResource(..., "sound")` | `Source` 对象 |
| 数据 | .lua, .json, .txt | `loadData` / `loadModResource(..., "data")` | Lua 表/字符串 |

---

## 模组间通信（事件总线）

### 发送事件

```lua
-- 在模组代码中
mod.emit("my_event", playerId, data)

-- 或通过 ModLoader
ModLoader.emitEvent("global_event", data)
```

### 监听事件

```lua
hooks = {
    onLoad = function()
        -- 监听自定义事件
        mod.on("enemy_spotted", function(playerId, x, y)
            -- 处理敌人发现事件
        end)
        
        -- 或使用 ModLoader
        ModLoader.onEvent("global_event", function(data)
            -- 处理全局事件
        end)
    end,
}
```

### 取消监听

```lua
mod.off("event_name", callback)
ModLoader.offEvent("event", callback)
```

---

## 依赖管理与版本控制

### 依赖声明

```lua
requires = {
    "core_mod",                    -- 简单依赖
    "utility_lib >= 1.2.0",        -- 版本下限
    "graphics_pack < 3.0.0",       -- 版本上限
    "audio_mod >= 1.0.0 <= 2.0.0", -- 版本范围
}
```

### 版本号规范

使用语义化版本：`主版本.次版本.补丁版本`

- `1.0.0` - 首个稳定版本
- `1.1.0` - 向后兼容的功能新增
- `1.0.1` - 向后兼容的 bug 修复
- `2.0.0` - 破坏性变更

### 版本检查逻辑

- 模组加载时自动验证依赖
- 版本不满足时会标记模组错误并跳过加载
- 主版本号不匹配会报警告但允许加载

---

## 沙箱安全机制

### 允许的 API

| 类别 | 可用函数/模块 |
|------|---------------|
| 基础 | `print, error, assert, type, pairs, ipairs, next, tonumber, tostring` |
| 数学 | `math.abs, ceil, floor, max, min, random, sqrt, sin, cos, rad, deg, pi, huge, randomseed` |
| 字符串 | `format, gmatch, gsub, find, sub, len, lower, upper, match, rep, reverse` |
| 表 | `insert, remove, sort, concat, unpack` |
| 时间 | `os.time, date, difftime` |

### 禁止的功能

| 类别 | 被禁用内容 |
|------|------------|
| 文件系统 | `io.*`, `loadfile`, `dofile`, `load`, `require` |
| 系统 | `os.execute`, `os.remove`, `os.rename`, `os.exit` |
| 模块系统 | `require`, `module`, `package.*` |
| 调试 | `debug.*` |
| 协程 | `coroutine.create`, `coroutine.wrap` |

### 安全最佳实践

1. **不要尝试绕过沙箱** - 会导致模组被标记为错误
2. **使用提供的 API** - `mod.loadImage`, `mod.emit` 等
3. **配置持久化** - 使用 `mod.setConfig` 自动保存
4. **错误处理** - 使用 `pcall` 包装不确定的操作

---

## 热重载与开发调试

### 热重载

```lua
-- 在游戏中按 R 键（模组管理菜单）或调用：
ModLoader.hotReload("my_mod.lua")
```

热重载流程：
1. 调用 `onUnload` 钩子（如有）
2. 卸载模组注册的单位
3. 重新执行模组脚本
3. 重新注册单位和钩子
4. 调用 `onLoad` 钩子

### 开发调试技巧

```lua
-- 1. 使用 mod.log 调试
hooks = {
    onLoad = function()
        mod.log("模组加载，版本:", mod.version)
    end,
}

-- 2. 使用 mod.warn 输出警告
hooks = {
    onGameStart = function(game)
        if not someCondition then
            mod.warn("某条件不满足，功能可能异常")
        end
    end,
}

-- 3. 查看模组状态
-- 在控制台输入：
-- ModLoader.getModInfo("my_mod.lua")
-- ModLoader.getAllMods()
```

### 常见错误与解决

| 错误现象 | 可能原因 | 解决方法 |
|----------|----------|----------|
| `m.error = "执行出错"` | Lua 语法错误 | 检查语法，注意中文引号 |
| `m.error = "onLoad 钩子执行失败"` | 钩子中报错 | 使用 `pcall` 包装，查看日志 |
| `m.error = "缺少依赖模组"` | 依赖未安装/未启用 | 检查 `requires` 列表 |
| `m.error = "依赖版本不满足"` | 版本不匹配 | 更新依赖或调整版本要求 |
| 模组不显示在列表 | 文件名/路径错误 | 确保 `.lua` 后缀，放在 `mods/` 目录 |

---

## 最佳实践与常见问题

### 命名规范

```lua
-- 单位 key：小写下划线，前缀模组名避免冲突
units = {
    mymod_heavy_tank = {...},
    mymod_sniper = {...},
}

-- 地图 key：小写下划线
maps = {
    mymod_custom_map = {...},
}

-- 配置 key：小写下划线
configSchema = {
    mymod_difficulty = {...},
}
```

### 性能优化

1. **避免在钩子中做大量计算** - `onTurnStart` 每回合调用
2. **缓存常用查找** - 如 `game:getUnitAt` 结果
3. **合理使用 `pcall`** - 仅在必要时使用
4. **清理事件监听** - `onUnload` 中调用 `mod.off` 清理

### 兼容性建议

1. **声明 `apiVersion`** - 明确兼容版本
2. **优雅降级** - 检查 API 存在性再使用
3. **版本范围** - 依赖使用 `>= 1.0.0 < 2.0.0` 格式

---

## 完整示例：从零创建一个模组

### 步骤 1：创建文件结构

```
mods/
  my_faction.lua
  my_faction/
    images/
      heavy_tank.png
      sniper.png
    sounds/
      tank_fire.wav
```

### 步骤 2：编写模组主文件

```lua
-- mods/my_faction.lua
return {
    name = "钢铁洪流",
    version = "1.2.0",
    author = "General Zhang",
    description = "添加重型装甲部队与精英狙击手，调整经济规则。",
    apiVersion = "1.0.0",
    
    requires = {
        "core_game >= 1.0.0",
    },
    
    -- 配置模式（用于菜单自动生成）
    configSchema = {
        enableHeavyTanks = {
            type = "boolean",
            label = "启用重型坦克",
            default = true,
        },
        tankCostMultiplier = {
            type = "number",
            label = "坦克价格倍率",
            min = 0.5, max = 2.0, step = 0.1,
            default = 1.0,
        },
    },
    
    defaultConfig = {
        enableHeavyTanks = true,
        tankCostMultiplier = 1.0,
    },
    
    units = {
        -- 重型坦克
        myfaction_heavy_tank = {
            nameCN = "重型坦克", nameEN = "Heavy Tank",
            cost = 200, speed = 2, hp = 120,
            melee = 15, rangeDmg = {[3]=45, [4]=40, [5]=35}, range = 4,
            class = "artillery",
            color = {0.4, 0.3, 0.2},
            symbol = "T",
        },
        
        -- 精英狙击手
        myfaction_sniper = {
            nameCN = "精英狙击手", nameEN = "Elite Sniper",
            cost = 80, speed = 3, hp = 45,
            melee = 8, rangeDmg = {[4]=30, [5]=25, [6]=20}, range = 6,
            class = "infantry",
            color = {0.2, 0.2, 0.2},
            symbol = "S",
        },
        
        -- 机械化步兵
        myfaction_mech_inf = {
            nameCN = "机械化步兵", nameEN = "Mech Infantry",
            cost = 45, speed = 3, hp = 60,
            melee = 22, rangeDmg = {[1]=12, [2]=8}, range = 2,
            class = "infantry",
            color = {0.5, 0.4, 0.3},
            symbol = "M",
        },
    },
    
    rules = {
        startFunds = 600,
        maxUnits = 15,
        incomePerTurn = 30,
    },
    
    maps = {
        industrial_zone = {
            name = "工业区",
            author = "General Zhang",
            cols = 20, rows = 14,
            data = {
                "00000000000000000000",
                "00000000000000000000",
                "00000222220000000000",
                "00000200020000000000",
                "00000200020000000000",
                "00000200020000000000",
                "00000222220000000000",
                "00000000000000000000",
                "00000000000000000000",
                "00000000000000000000",
                "00000000000000000000",
                "00000000000000000000",
                "00000000000000000000",
                "00000000000000000000",
            },
        },
    },
    
    hooks = {
        onLoad = function()
            mod.log("钢铁洪流模组 v" .. mod.version .. " 已加载")
            mod.emit("faction_loaded", {faction = "steel_tide"})
        end,
        
        onGameStart = function(game)
            if mod.getConfig("enableHeavyTanks") then
                mod.log("重型坦克已启用")
            end
            
            -- 根据配置调整价格
            local mult = mod.getConfig("tankCostMultiplier", 1.0)
            local UnitDefs = require("src.unitdefs")
            if UnitDefs.myfaction_heavy_tank then
                UnitDefs.myfaction_heavy_tank.cost = math.floor(200 * mult)
            end
        end,
        
        onBuy = function(game, defKey, x, y)
            if defKey == "myfaction_heavy_tank" then
                mod.emit("heavy_tank_deployed", {x = x, y = y, player = game.currentPlayer})
            end
        end,
        
        onUnitKilled = function(game, unit, killer)
            if unit.defKey == "myfaction_heavy_tank" then
                mod.emit("heavy_tank_destroyed", {player = unit.owner})
            end
        end,
        
        onChat = function(game, playerId, text)
            if text == "!tank" then
                mod.emit("chat_command", {cmd = "tank", player = playerId})
            end
        end,
    },
    
    -- 自定义 AI（可选）
    ai = {
        update = function(game)
            -- 简单的坦克优先 AI
            if game.currentPlayer ~= 2 or #game.moveAnimations > 0 then return end
            
            for _, unit in ipairs(game.units) do
                if unit.owner == 2 and unit:canMove() and unit.defKey == "myfaction_heavy_tank" then
                    -- 坦克优先攻击最近目标
                    for _, enemy in ipairs(game.units) do
                        if enemy.owner == 1 then
                            local dist = math.abs(unit.x - enemy.x) + math.abs(unit.y - enemy.y)
                            if dist <= unit.range then
                                Combat.performAttack(unit, enemy, game.units)
                                return
                            end
                        end
                    end
                    
                    -- 移动靠近
                    local tiles, costs = Move.calcMovableTiles(unit, game.units, config.TurnPhase.MOVE, 2)
                    -- 简单向最近敌人移动
                end
            end
        end,
    },
}
```

### 步骤 3：添加资源文件

```
mods/my_faction/
  images/
    heavy_tank.png      # 64x64 像素，透明背景
    sniper.png
  sounds/
    tank_fire.wav       # 短音效，建议 < 1 秒
```

### 步骤 4：测试与发布

1. **启动游戏** → 进入模组管理 → 勾选"钢铁洪流" → 点击重新加载
2. **新建游戏** → 选择地图"工业区" → 测试新单位
3. **检查日志** - 控制台输出模组加载信息
4. **调试配置** - 在设置中调整"坦克价格倍率"测试配置系统
5. **打包分享** - 将 `my_faction.lua` 和 `my_faction/` 文件夹打包分享

---

## 附录：完整 API 速查表

### ModLoader 全局函数

```lua
ModLoader.loadAll()                    -- 加载所有模组
ModLoader.reload()                     -- 热重载所有模组
ModLoader.reload("mod.lua")            -- 热重载单个模组
ModLoader.setEnabled("mod.lua", true)  -- 启用/禁用模组
ModLoader.setAllEnabled(true)          -- 全部启用/禁用
ModLoader.getMapList()                 -- 获取地图列表
ModLoader.getMapData("mod:map")        -- 获取地图数据
ModLoader.getCustomAI()                -- 获取自定义 AI
ModLoader.runHook("hook_name", ...)    -- 运行钩子
ModLoader.getModInfo("mod.lua")        -- 获取模组信息
ModLoader.getAllMods()                 -- 获取所有模组
ModLoader.hotReload("mod.lua")         -- 热重载单模组
ModLoader.checkApiCompatibility(mod)   -- 检查兼容性
ModLoader.loadModResource(file, path, type)  -- 加载资源
ModLoader.emitEvent(event, ...)        -- 发送事件
ModLoader.onEvent(event, cb)           -- 监听事件
ModLoader.offEvent(event, cb)          -- 取消监听
ModLoader.saveEnabled()                -- 保存启用状态
ModLoader.folderPath("mods")           -- 获取目录路径
ModLoader.openFolder("mods")           -- 打开文件夹
```

### 游戏对象常用字段

```lua
game.state              -- 当前游戏状态
game.currentPlayer      -- 当前玩家 (1/2)
game.turnPhase          -- 当前阶段 (MOVE/ATTACK)
game.funds              -- {p1资金, p2资金}
game.units              -- 单位列表
game.map                -- 地图数据
game.selectedUnit       -- 选中的单位
game.movableTiles       -- 可移动格子
game.moveCosts          -- 移动消耗
game.moveAnimations     -- 移动动画列表
game.logText            -- 日志文本
game.winner             -- 胜利者
```

### 单位对象字段

```lua
unit.id                 -- 唯一 ID
unit.owner              -- 所属玩家 (1/2)
unit.x, unit.y          -- 坐标
unit.hp, unit.maxHp     -- 当前/最大血量
unit.movePoints         -- 剩余移动力
unit.speed              -- 最大移动力
unit.melee              -- 近战伤害
unit.range              -- 射程
unit.rangeDmg           -- 远程伤害表
unit.hasAttacked        -- 是否已攻击
unit.isInBuilding       -- 是否在建筑内
unit.isMoving           -- 是否在移动中
unit.def                -- 单位定义表
unit.defKey             -- 单位定义 key
unit.defKey             -- 单位类别
```

---

## 更新日志

| 版本 | 日期 | 变更内容 |
|------|------|----------|
| 1.0.0 | 2024-01 | 初始版本：基础模组加载、单位、地图、规则、钩子 |
| 1.1.0 | 2024-02 | 新增：依赖版本范围、配置系统、事件总线、沙箱隔离 |
| 1.2.0 | 2024-03 | 新增：自定义 AI、热重载、资源管理、更多钩子、配置 Schema |
| 1.3.0 | 2026-10 | 新增：战役模组（`campaign` 字段 + `campaigns/` 目录 + `ModLoader.getCampaignList`） |
| 1.4.0 | 2026-12 | 新增：地图 `deploy` 部署区、规则 `turnLimit`、联机模组签名校验、联机房主选图与实际地图同步 |

---

## 联系与支持

- 项目地址：https://github.com/your-repo/NapoleonWar
- 问题反馈：GitHub Issues
- 模组分享：Steam Workshop / Mod.io

---

*文档版本：1.4.0 | 最后更新：2026-12 | 适用游戏版本：v1.2.0+*