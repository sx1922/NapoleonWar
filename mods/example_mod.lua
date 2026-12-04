-- mods/example_mod.lua : 模组示例（推荐格式）
-- 模组文件直接 return 一个表：
--   name/version/author/description : 元信息（显示在模组管理界面）
--   units : 新增单位定义，key 为内部 ID，会自动合并进游戏单位表
--   rules : 规则覆盖表（所有对战生效，模组间按启用顺序叠加，本模组后写覆盖先写）
--   maps : 自定义地图（key -> { name/nameCN/nameEN, cols, rows, deploy, data 或 generate }），地图选择界面可选
--          联机时房主选图后会同步实际网格与部署区，客户端无需安装同一地图模组
--   hooks : 生命周期钩子（onLoad 加载时 / onUnload 卸载时 / onGameStart 开战时 ...）
--   ai : 自定义 AI（函数 或 { update = function(game) end }，覆盖内置 BOT）
--   requires : 依赖的其他模组文件名列表（缺失或禁用则本模组不加载）
-- 地图格子编码：0=空地 1=河流 2=建筑（仅步兵可进，提供掩体）
return {
    name = "自定义单位示例",
    version = "1.0.0",
    author = "NapoleonWar",
    description = "添加两种新单位、一张自定义地图与若干规则调整，展示自定义单位/地图/规则模组的写法。在模组管理中可随时启用/禁用。",

    requires = {},

    units = {
        -- 龙骑兵：骑马的火枪手，可骑射
        dragoon = {
            nameCN = "龙骑兵", nameEN = "Dragoon",
            cost = 35, speed = 4, hp = 55,
            melee = 25, rangeDmg = { [1] = 8 }, range = 1,
            class = "cavalry", color = { 0.8, 0.5, 0.2 }, symbol = "D",
        },
        -- 迫击炮：弹道弯曲的轻型火炮
        mortar = {
            nameCN = "迫击炮", nameEN = "Mortar",
            cost = 120, speed = 2, hp = 25,
            melee = 5, rangeDmg = { [2] = 25, [3] = 20 }, range = 3,
            class = "artillery", color = { 0.55, 0.38, 0.12 }, symbol = "M",
        },
    },

    -- 规则覆盖（不写即用默认值；见 src/modloader.lua resetRules/applyRules）
    rules = {
        -- startFunds = 400,          -- 开局资金
        -- incomePerTurn = 20,        -- 每回合收入
        -- maxUnits = 10,             -- 每方最多单位数
        -- buildingCover = 10,        -- 建筑掩体减伤
        -- guardRiverBonus = 10,      -- 近卫军涉水近战加成
        -- lineOfSight = true,        -- 远程攻击需视线无遮挡
        -- riverBlocksRanged = true,  -- 河流阻挡远程攻击
        -- riverCost = 2,             -- 河流移动力消耗
        -- turnLimit = 20,            -- 回合上限：超过后按双方剩余总 HP 判定胜负
    },

    maps = {
        -- 字符串行数组写法（每行长度必须一致，行数即行数）
        narrow = {
            name = "Narrow Pass",
            nameCN = "隘口",
            nameEN = "Narrow Pass",
            author = "NapoleonWar",
            cols = 12, rows = 8,
            -- 自定义部署区：双方出生列范围（可选；不写则左右各 4 列）
            deploy = { [1] = { 1, 3 }, [2] = { 10, 12 } },
            data = {
                "000000000000",
                "000111000000",
                "000100000000",
                "000100000200",
                "000100000000",
                "000100000000",
                "000111000000",
                "000000000000",
            },
        },
        -- 生成函数写法（每次对局动态生成）
        -- random = {
        --     name = "Random Field",
        --     cols = 20, rows = 14,
        --     generate = function(cols, rows)
        --         local grid = {}
        --         for y = 1, rows do
        --             grid[y] = {}
        --             for x = 1, cols do
        --                 grid[y][x] = 0
        --             end
        --         end
        --         return grid
        --     end,
        -- },
    },

    hooks = {
        onLoad = function()
            print("[mod] 自定义单位示例 已加载")
        end,
        onUnload = function()
            print("[mod] 自定义单位示例 已卸载")
        end,
        -- onGameStart = function(game) end,  -- 每次对局开始时调用（game 为对局对象）
        -- onTurnStart = function(game) end,  -- 每方回合开始时
        -- onTurnEnd = function(game) end,    -- 每方回合结束时
        -- onBuy = function(game, defKey, x, y) end,      -- 购买单位时
        -- onUnitKilled = function(game, unit) end,       -- 单位被消灭时
    },

    -- 自定义 AI：替换内置 BOT 逻辑（也可写 function(game) ... end 形式）
    -- ai = {
    --     update = function(game)
    --         -- 在这里实现你自己的 AI，每帧被调用
    --     end,
    -- },
}
