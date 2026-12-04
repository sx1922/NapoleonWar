-- campaigns/example_campaign.lua : 战役模组示例（P3）
-- 放在 campaigns/（与 mods/、dlc/ 同级）的模组文件；返回表的 campaign 字段会被识别为一部可玩战役：
--   * 出现在「战役模式」选择界面（内置三章之后），进度存档 campaign_save_mod_demo_1799.txt，互不影响
--   * 场景字段与内置章节一致：id / nameCN / nameEN / year / map / brief / player / enemy / objectives / rewards / next / entry
--   * map 为字符串时引用本模组 maps 表的 key（也可像内置章节一样内联 data/generate）
--   * objectives 支持 destroy / capture / hold / survive + score（未写 score 的关卡结算时不评星）
--   * 在「模组管理」中可随时禁用本战役（从战役选择界面移除，已写存档保留）
return {
    name = "战役模组示例",
    version = "1.0.0",
    author = "NapoleonWar",
    description = "演示战役模组的写法：两关小战役 + 自定义地图 + 目标与评分。作为独立战役出现在战役选择界面，可禁用。",
    apiVersion = "1.0.0",

    -- 战役专属地图（字符串行：0=空地 1=河流 2=建筑）
    maps = {
        demo_field = {
            name = "Demo Field", cols = 16, rows = 12,
            data = {
                "0000000000000000",
                "0000000000000000",
                "0000000000000000",
                "0000000002000000",
                "0000000000000000",
                "0000002000000000",
                "0000000000000000",
                "0000000000000000",
                "0000000000200000",
                "0000000000000000",
                "0000000000000000",
                "0000000000000000",
            },
        },
        demo_fort = {
            name = "Demo Fort", cols = 16, rows = 12,
            data = {
                "0000000000001000",
                "0000000000001000",
                "0000000000001000",
                "0000000000001000",
                "0000000000001000",
                "0000000000022000",
                "0000000000021000",
                "0000000000001000",
                "0000000000001000",
                "0000000000001000",
                "0000000000001000",
                "0000000000001000",
            },
        },
    },

    campaign = {
        id = "mod_demo_1799",
        titleCN = "模组示例战役", titleEN = "Mod Demo Campaign",
        year = "1799",
        carryCap = 0.5,

        -- 初始核心单位（跨关继承 / 老兵等级 / 阵亡永久损失，与内置章节同一套养成）
        startRoster = {
            { key = "line_inf", nameCN = "示例第 1 连", nameEN = "1st Demo Company" },
            { key = "militia",  nameCN = "民兵营",     nameEN = "Militia Battalion" },
        },

        scenarios = {
            demo_skirmish = {
                nameCN = "前哨遭遇", nameEN = "Outpost Skirmish",
                year = "1799.5",
                entry = true,
                map = "demo_field",
                briefCN = "模组示例第一关：击溃村外的前哨敌军，顺手占领村舍。本关演示「歼灭 + 夺取」目标与评分。",
                briefEN = "Demo scenario 1: crush the enemy outpost and take the village. Shows destroy + capture objectives with scoring.",
                player = { funds = 320, coreLimit = 4, deployZone = { 1, 4 } },
                enemy = {
                    units = {
                        { key = "line_inf", x = 9,  y = 6 },
                        { key = "militia",  x = 11, y = 7 },
                        { key = "light_cav", x = 12, y = 5 },
                    },
                },
                objectives = {
                    { type = "destroy", primary = true,
                      descCN = "歼灭前哨全部敌军", descEN = "Destroy the whole outpost force" },
                    { type = "capture", primary = false, x = 7, y = 6, turns = 1, bonus = 40,
                      descCN = "占领村舍并驻留 1 回合", descEN = "Take the village and hold 1 turn" },
                    { type = "score", gold = { turns = 5, losses = 1 }, silver = { turns = 8 } },
                },
                rules = {},
                rewards = { funds = 60 },
                next = { "demo_fort" },
            },
            demo_fort = {
                nameCN = "要塞攻坚", nameEN = "Storming the Fort",
                year = "1799.6",
                map = "demo_fort",
                briefCN = "模组示例第二关：敌军据守河岸要塞，第 3 回合有援军抵达——攻下要塞并全歼守军。",
                briefEN = "Demo scenario 2: the enemy holds the riverside fort and receives a wave on turn 3 — take it and destroy them all.",
                player = { funds = 360, coreLimit = 4, deployZone = { 1, 4 } },
                enemy = {
                    units = {
                        { key = "line_inf", x = 12, y = 6 },   -- 要塞守军（建筑内）
                        { key = "militia",  x = 11, y = 8 },
                        { key = "cannon_4", x = 10, y = 6 },   -- 要塞炮
                    },
                    ai = "defensive",
                    reinforcements = {
                        { turn = 3, units = { { key = "line_inf", x = 14, y = 4 }, { key = "militia", x = 12, y = 9 } } },
                    },
                },
                objectives = {
                    { type = "destroy", primary = true,
                      descCN = "歼灭守军全部部队（含第 3 回合援军）",
                      descEN = "Destroy the garrison (including the turn-3 wave)" },
                    { type = "capture", primary = false, x = 12, y = 6, turns = 1, bonus = 50,
                      descCN = "夺取要塞并驻留 1 回合", descEN = "Seize the fort and hold 1 turn" },
                    { type = "score", gold = { turns = 7, losses = 1 }, silver = { turns = 10 } },
                },
                rules = {},
                rewards = { funds = 80 },
                next = {},
            },
        },
    },
}