-- src/campaign.lua : 战役运行时（P0 + P1 部队养成 + P3 模组战役）
-- 内置战役数据 + 模组 campaign 字段（mods/ 与 campaigns/ 目录）+ 进度 / 军费 / 核心单位名册 / 独立战役存档（NAPWAR_CAMPAIGN v1）
-- 模组战役与内置章节共用同一套结构、目标与存档流程；本模块的 list/load 接口保持不变
local config = require("src.config")
local UnitDefs = require("src.unitdefs")
local ModLoader = require("src.modloader")
local Map = require("src.map")

local Campaign = {}

-- ========== 战役地图构造辅助（后期章节） ==========
-- 战役地图只支持 0=空地 / 1=河流 / 2=建筑；两侧出生区（左 4 列 / 右 4 列）保持空地
local function blankGrid(cols, rows)
  local g = {}
  for y = 1, rows do
    g[y] = {}
    for x = 1, cols do g[y][x] = 0 end
  end
  return g
end

local function fillRect(g, x0, y0, x1, y1, t)
  for y = y0, y1 do
    local row = g[y]
    if row then
      for x = x0, x1 do
        if row[x] then row[x] = t end
      end
    end
  end
end

local function putTile(g, x, y, t)
  if g[y] and g[y][x] then g[y][x] = t end
end

Campaign.SAVE_FILE = "campaign_save.txt"        -- v1.6 之前的单战役存档（仅作旧档兼容读取）
Campaign.SAVE_PREFIX = "campaign_save_"         -- 多战役：campaign_save_<战役id>.txt

-- 指定战役的存档文件名（多战役互不覆盖）
function Campaign.saveFileFor(id)
  return string.format("%s%s.txt", Campaign.SAVE_PREFIX, tostring(id or "unknown"))
end

-- ========== 老兵等级与经验（仅战役内生效，实例级注入，不写入 unitdefs） ==========

Campaign.LEVELS = {
  { id = "recruit", exp = 0,   hp = 0,  melee = 0, ranged = 0, star = 0,
    nameCN = "新兵", nameEN = "Recruit" },
  { id = "veteran", exp = 100, hp = 5,  melee = 3, ranged = 0, star = 1,
    nameCN = "老兵", nameEN = "Veteran" },
  { id = "elite",   exp = 250, hp = 10, melee = 5, ranged = 3, star = 2,
    nameCN = "精锐", nameEN = "Elite" },
}

-- 经验阈值 → 等级（0 基索引）
function Campaign.levelIndex(exp)
  local idx = 1
  for i, lv in ipairs(Campaign.LEVELS) do
    if (exp or 0) >= lv.exp then idx = i end
  end
  return idx
end

function Campaign.levelOf(exp)
  return Campaign.LEVELS[Campaign.levelIndex(exp)]
end

-- 下一级所需经验（已满级返回 nil）
function Campaign.nextLevelExp(exp)
  local lv = Campaign.LEVELS[Campaign.levelIndex(exp) + 1]
  return lv and lv.exp or nil
end

-- 等级修正后的最大 HP
function Campaign.maxHpOf(entry)
  local def = UnitDefs[entry.key]
  local base = def and def.hp or 40
  return base + Campaign.levelOf(entry.exp).hp
end

-- ========== 战后评级（P2：金 / 银 / 铜） ==========

Campaign.RANK_ORDER = { gold = 3, silver = 2, bronze = 1 }
Campaign.RANK_MULTIPLIER = { gold = 1.0, silver = 0.8, bronze = 0.6 }

function Campaign.rankName(rank)
  if rank == "gold" then return { zh = "金", en = "Gold" } end
  if rank == "silver" then return { zh = "银", en = "Silver" } end
  if rank == "bronze" then return { zh = "铜", en = "Bronze" } end
  return nil
end

function Campaign.rankBetter(rank, current)
  return (Campaign.RANK_ORDER[rank] or 0) > (Campaign.RANK_ORDER[current] or 0)
end

-- 关卡评分配置（目标表中的 score 项，见 CAMPAIGN_DESIGN §4.3）
local function scoreCfg(scen)
  for _, o in ipairs(scen and scen.objectives or {}) do
    if o.type == "score" then return o end
  end
end

-- 评级：金 = 完成全部目标 + 回合/损失达标；银 = 完成全部目标 + 满足其一；铜 = 完成主目标（win）
-- 未配置 score 目标表的关卡（模组战役可选）不评星，返回 nil
function Campaign.evaluateRank(scen, result, game)
  local cfg = scoreCfg(scen)
  if not cfg then return nil end
  local gold, silver = cfg.gold or {}, cfg.silver or {}
  local turns = (game and game.turnNumber) or 1
  local losses = (game and game.campaignStats and game.campaignStats.playerLosses) or 0
  local allDone = true
  for _, line in ipairs(result and result.lines or {}) do
    if not line.done then allDone = false end
  end
  local goldTurns, goldLosses = gold.turns or math.huge, gold.losses or math.huge
  local silverTurns = silver.turns or math.huge
  if allDone and turns <= goldTurns and losses <= goldLosses then return "gold" end
  if allDone and (turns <= silverTurns or losses <= goldLosses) then return "silver" end
  return "bronze"
end

-- ========== 内置战役数据（意大利战役 1796：4 关 + P1 初始核心单位） ==========

Campaign.builtin = {
  italy_1796 = {
    id = "italy_1796",
    titleCN = "意大利战役 1796", titleEN = "Italian Campaign 1796",
    year = "1796-1797",
    -- 章节序章（首次进入战役时展示；纯文案，不参与判定）
    introCN = "1796 年春，你接过意大利军团——欠饷数月、衣不蔽体的三万人，身后是巴黎的怀疑，面前是皮埃蒙特与奥地利的联军。没有时间整顿：翻越亚平宁，以速度与集中，将他们各个击破。",
    introEN = "Spring 1796. You take command of the Army of Italy — thirty thousand men, unpaid and in rags, with Paris doubting and Piedmont and Austria ahead. There is no time to drill them: cross the Apennines, and beat them one by one with speed and concentration.",
    introQuoteCN = "士兵们，你们衣不蔽体、食不果腹；政府欠你们太多，却无力偿还。我要带你们去世界上最肥沃的平原。",
    introQuoteEN = "Soldiers, you are naked and starving; the government owes you much and can pay you nothing. I will lead you into the most fertile plains in the world.",
    introQuoteByCN = "拿破仑，1796 年 3 月，意大利军团就职演说",
    introQuoteByEN = "Napoleon, March 1796, address to the Army of Italy",
    -- 将领：每章一位，进入关卡时自动部署（不占核心名额、阵亡不永久损失）
    general = {
      key = "guard", nameCN = "拿破仑", nameEN = "Napoleon",
      titleCN = "意大利军团总司令", titleEN = "Commander, Army of Italy",
      hp = 70, melee = 28, speed = 4, auraHeal = 4, skillHeal = 6,
      skillNameCN = "激励", skillNameEN = "Inspire",
    },
    carryCap = 0.5,                 -- 结余结转上限：关卡军费的 50%
    order = { "montenotte", "lodi", "arcole", "rivoli" },
    -- 战役初始核心单位（跨关继承；阵亡永久损失）
    startRoster = {
      { key = "line_inf", nameCN = "老近卫连", nameEN = "Old Guard Company" },
      { key = "militia",  nameCN = "伦巴第志愿兵", nameEN = "Lombard Volunteers" },
    },
    scenarios = {
      montenotte = {
        id = "montenotte",
        nameCN = "蒙特诺特", nameEN = "Montenotte",
        year = "1796.4",
        entry = true,
        map = {
          name = "Montenotte", cols = 16, rows = 12,
          -- 山地隘口：x=10 一线山地（建筑），中央 y5-7 为通路；东侧两处据点
          data = {
            "0000000000000000",
            "0000000002000000",
            "0000000002002000",
            "0000000002000000",
            "0000000000000000",
            "0000000000000000",
            "0000000000000000",
            "0000000002000000",
            "0000000002002000",
            "0000000002000000",
            "0000000000000000",
            "0000000000000000",
          },
        },
        briefCN = "夺下隘口，击溃守军前哨——打通进军伦巴第的山路。",
        briefEN = "Take the pass and clear the outpost — open the road into Lombardy.",
        -- 叙事三件套：历史背景 / 战场态势 / 历史名言（简报页展示）
        story = {
          backgroundCN = "1796 年 4 月，拿破仑率意大利军团翻越亚平宁山脉，意图切断皮埃蒙特与奥地利的联系。蒙特诺特隘口，是联军补给线上的第一道门槛。",
          backgroundEN = "April 1796. Napoleon leads the Army of Italy over the Apennines to split Piedmont from Austria. The Montenotte pass is the first gate on the allied supply line.",
          situationCN = "奥军前哨据守隘口东侧的石屋与高地据点。你的纵队自西面山路展开，须在敌军合拢前夺下隘口。",
          situationEN = "Austrian outposts hold the stone houses and high-ground posts east of the pass. Your column deploys from the western road — take the pass before they can concentrate.",
          quoteCN = "我在这里打败了奥军，因为他们以为我会从热那亚方向来。",
          quoteEN = "I beat the Austrians here because they expected me from Genoa.",
          quoteByCN = "拿破仑，圣赫勒拿回忆录",
          quoteByEN = "Napoleon, recalling the campaign on Saint Helena",
          aftermathCN = "奥军萨利姆防线崩溃，皮埃蒙特被迫退出战争——通往米兰的门户就此打开。",
          aftermathEN = "The Austrian line collapses and Piedmont leaves the war — the road to Milan is open.",
        },
        player = { funds = 260, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "militia",  x = 12, y = 6 },   -- 扼守隘口
            { key = "line_inf", x = 13, y = 3 },   -- 据点内
            { key = "militia",  x = 13, y = 9 },   -- 据点内
          },
        },
        objectives = {
          { type = "destroy", primary = true,
            descCN = "歼灭全部敌军", descEN = "Destroy all enemy units" },
          { type = "score", gold = { turns = 4, losses = 0 }, silver = { turns = 7 } },
        },
        rules = {},
        rewards = { funds = 60 },
        next = { "lodi" },
      },
      lodi = {
        id = "lodi",
        nameCN = "洛迪桥", nameEN = "Lodi Bridge",
        year = "1796.5",
        map = {
          name = "Lodi", cols = 16, rows = 12,
          -- 阿达河纵贯（河 x=8），两座桥：主桥 y=6、下游桥 y=10
          data = {
            "0000000100000000",
            "0000000100000000",
            "0000000100000000",
            "0000000100000000",
            "0000000100000000",
            "0000000200000000",
            "0000000100000000",
            "0000000100000000",
            "0000000100000000",
            "0000000200000000",
            "0000000100000000",
            "0000000100000000",
          },
        },
        briefCN = "强渡阿达河，夺取洛迪桥头并在对岸站稳脚跟。",
        briefEN = "Cross the Adda, seize the Lodi bridgehead and hold the far bank.",
        story = {
          backgroundCN = "1796 年 5 月 10 日，法军追击奥军至阿达河。洛迪镇前的木桥长约两百步，对岸炮火封锁桥面——这是追击变成强攻的时刻。",
          backgroundEN = "10 May 1796. The pursuit reaches the Adda. The wooden bridge at Lodi is some two hundred paces long, swept by Austrian guns — pursuit turns into assault.",
          situationCN = "阿达河纵贯战场，仅主桥与下游桥可渡。对岸桥头有步兵与炮兵据守；夺取桥头，才能让全军过河。",
          situationEN = "The Adda runs the length of the field; only the main bridge and a downstream crossing remain. Infantry and guns hold the far bank — take the bridgehead and the army can cross.",
          quoteCN = "他们把我叫作「小伍长」，就因为在洛迪。",
          quoteEN = "They call me the 'Little Corporal' because of Lodi.",
          quoteByCN = "拿破仑，晚年回忆",
          quoteByEN = "Napoleon, in later years",
          aftermathCN = "奥军后卫连夜东撤；巴黎第一次为一个前线将领的胜利而沸腾。",
          aftermathEN = "The Austrian rear guard withdraws by night; Paris erupts for a front-line general for the first time.",
        },
        player = { funds = 300, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 10, y = 6 },   -- 桥东守军
            { key = "militia",  x = 10, y = 10 },  -- 下游桥守军
            { key = "line_inf", x = 12, y = 4 },
          },
          ai = "defensive",                        -- P1 目标感知：守桥不盲冲
        },
        objectives = {
          { type = "capture", primary = true, x = 8, y = 6, turns = 1,
            descCN = "夺取洛迪桥（桥头驻留 1 回合）", descEN = "Take Lodi bridge (hold 1 turn)" },
          { type = "destroy", primary = false, bonus = 40,
            descCN = "击溃奥军后卫全部部队", descEN = "Destroy the whole Austrian rearguard" },
          { type = "score", gold = { turns = 5, losses = 1 }, silver = { turns = 8 } },
        },
        rules = {},
        rewards = { funds = 70 },
        next = { "arcole" },
      },
      arcole = {
        id = "arcole",
        nameCN = "阿尔科莱", nameEN = "Arcole",
        year = "1796.11",
        map = {
          name = "Arcole", cols = 16, rows = 12,
          -- 沼泽河网：两道河道（x=5 / x=11）分割战场，各有一座桥（y=6，建筑=桥面）；
          -- 东岸村庄（x=13,y=7 建筑）；玩家须派步兵夺桥并坚守桥头
          data = {
            "0000100000100000",
            "0000100000100000",
            "0000100000100000",
            "0000100000100000",
            "0000100000100000",
            "0000200000200000",
            "0000100000102000",
            "0000100000100000",
            "0000100000100000",
            "0000100000100000",
            "0000100000100000",
            "0000100000100000",
          },
        },
        briefCN = "派步兵强夺桥头，抵住奥军反扑，坚守至第 8 回合。",
        briefEN = "Storm the bridgehead with infantry and stand fast until turn 8.",
        story = {
          backgroundCN = "1796 年 11 月，奥军为解曼图亚之围大举南下。阿尔科莱村前的沼泽与桥梁，成了三日血战的核心。",
          backgroundEN = "November 1796. Austria marches south to relieve Mantua. The marshes and bridges before Arcole become the heart of three days of slaughter.",
          situationCN = "两道河道与沼泽切割战场，桥面是唯一通途。奥军火炮封锁桥前开阔地——守住桥头，就是守住曼图亚的钥匙。",
          situationEN = "Two watercourses and marsh cut the field; the bridge is the only way across. Austrian guns sweep the open ground before it — hold the bridgehead and Mantua's key is yours.",
          quoteCN = "他举着旗冲上桥头，身边的士兵一个接一个倒下。",
          quoteEN = "He carried the colour onto the bridge while the men around him fell one after another.",
          quoteByCN = "随军副官回忆阿尔科莱",
          quoteByEN = "An aide-de-camp recalling Arcole",
          aftermathCN = "三日血战后奥军解围无望，曼图亚于次年二月投降。",
          aftermathEN = "After three days of slaughter the relief of Mantua is hopeless; the fortress surrenders the following February.",
        },
        player = { funds = 340, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 6,  y = 6 },  -- 桥东守军（唯一能威胁桥面的近战力量）
            { key = "line_inf", x = 6,  y = 4 },  -- 北侧预备
            { key = "cannon_4", x = 8,  y = 6 },  -- 封锁桥前开阔地的火炮
            { key = "militia",  x = 13, y = 7 },  -- 村中留守
          },
          ai = "defensive",                       -- 目标感知：围绕桥头防守与反扑
          reinforcements = {
            -- 第 4 回合结束：奥军反扑援军（三日战的第三日）
            { turn = 4, units = { { key = "line_inf", x = 9, y = 6 }, { key = "militia", x = 9, y = 4 } } },
          },
        },
        objectives = {
          { type = "hold", primary = true, x = 5, y = 6, turns = 8,
            descCN = "夺取阿科莱桥并坚守桥头至第 8 回合（第 1 回合结束前必须占领）",
            descEN = "Seize the Arcole bridge and hold it through turn 8 (occupied by end of turn 1)" },
          { type = "destroy", primary = false, bonus = 50,
            descCN = "歼灭奥军全部部队（含第 4 回合反扑）",
            descEN = "Destroy every Austrian unit (including the turn-4 counterattack)" },
          { type = "score", gold = { turns = 9, losses = 1 }, silver = { turns = 10 } },
        },
        rules = {},
        rewards = { funds = 80 },
        next = { "rivoli" },
      },
      rivoli = {
        id = "rivoli",
        nameCN = "里沃利", nameEN = "Rivoli",
        year = "1797.1",
        map = {
          name = "Rivoli", cols = 16, rows = 12,
          -- 高原防御战：西侧圣马可高地（x2-3,y2-3 建筑群，坚守目标 = x3,y2），
          -- 东侧开阔谷地（谷中两处农舍 x11,y3 / x10,y9）；无河道，骑兵可长驱直入
          data = {
            "0000000000000000",
            "0220000000000000",
            "0220000000200000",
            "0000000000000000",
            "0000000000000000",
            "0000000000000000",
            "0000000000000000",
            "0000000000000000",
            "0000000002000000",
            "0000000000000000",
            "0000000000000000",
            "0000000000000000",
          },
        },
        briefCN = "守住圣马可高地，歼灭来犯奥军（含第 4、6 回合援军）。",
        briefEN = "Hold the San Marco heights and destroy the Austrian waves (turns 4 and 6).",
        story = {
          backgroundCN = "1797 年 1 月，奥军主力沿阿迪杰河谷北上，企图解曼图亚之围。里沃利高原俯瞰谷地，是决战的舞台。",
          backgroundEN = "January 1797. The Austrian main army marches up the Adige valley to relieve Mantua. The Rivoli plateau overlooks the valley — the stage for a decisive battle.",
          situationCN = "圣马可高地位于西侧，谷地开阔利于骑兵。奥军将分波次攀上高原——守住高地，把他们赶下山谷。",
          situationEN = "The San Marco heights lie to the west; the open valley favours cavalry. The Austrians will climb the plateau in waves — hold the heights and drive them back down.",
          quoteCN = "这一战之后，曼图亚投降，意大利归于法国。",
          quoteEN = "After this battle Mantua surrendered, and Italy lay with France.",
          quoteByCN = "战役史评",
          quoteByEN = "Campaign history",
          aftermathCN = "奥军主力被逐出意大利，里沃利成为 1797 年战役的终章。",
          aftermathEN = "The Austrian main army is driven out of Italy; Rivoli closes the campaign of 1797.",
        },
        player = { funds = 380, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 12, y = 6 },  -- 谷地前卫
            { key = "line_inf", x = 14, y = 4 },  -- 沿路纵队
            { key = "militia",  x = 13, y = 9 },  -- 南侧散兵
            { key = "cannon_4", x = 15, y = 6 },  -- 谷口炮兵
          },
          ai = "defensive",                       -- 目标感知：向高地推进，近敌则缠斗
          reinforcements = {
            -- 第 4 回合结束：奥军第一波（两路纵队）
            { turn = 4, units = { { key = "line_inf", x = 15, y = 2 }, { key = "militia", x = 15, y = 10 } } },
            -- 第 6 回合结束：奥军第二波（骑兵预备队）
            { turn = 6, units = { { key = "cavalry", x = 15, y = 7 }, { key = "line_inf", x = 15, y = 3 } } },
          },
        },
        objectives = {
          { type = "destroy", primary = true,
            descCN = "歼灭奥军全部部队（含第 4、6 回合援军）",
            descEN = "Destroy all Austrians (including the turn 4 & 6 waves)" },
          { type = "hold", primary = false, x = 3, y = 2, turns = 6, bonus = 60,
            descCN = "坚守圣马可高地至第 6 回合",
            descEN = "Hold the San Marco heights until turn 6" },
          { type = "score", gold = { turns = 9, losses = 1 }, silver = { turns = 12 } },
        },
        rules = {},
        rewards = { funds = 90 },
        next = {},
      },
    },
  },
  -- ========== 埃及远征 1798（P2b-2：补给匮乏 + 敌军援军不断） ==========
  egypt_1798 = {
    id = "egypt_1798",
    titleCN = "埃及远征 1798", titleEN = "Egyptian Expedition 1798",
    year = "1798-1799",
    introCN = "1798 年，你接过东方军团，远征埃及——切断英国通往印度的商路。黄沙、马穆鲁克骑兵与地中海的舰队，将考验你的军团，也考验你自己。",
    introEN = "1798. You take command of the Army of the Orient and sail for Egypt — to cut Britain's road to India. Sand, Mameluke horsemen and the Mediterranean fleet will test your army, and you.",
    introQuoteCN = "四十个世纪从这些金字塔顶端注视着你们。",
    introQuoteEN = "Forty centuries look down upon you from the summit of these pyramids.",
    introQuoteByCN = "拿破仑，1798 年 7 月，金字塔之战前",
    introQuoteByEN = "Napoleon, July 1798, before the Battle of the Pyramids",
    general = {
      key = "guard", nameCN = "克莱贝尔", nameEN = "Kléber",
      titleCN = "东方军团师长", titleEN = "Divisional General, Army of the Orient",
      hp = 70, melee = 28, speed = 3, auraHeal = 4, skillHeal = 6,
      skillNameCN = "死守", skillNameEN = "Hold Fast",
    },
    carryCap = 0.25,                -- 补给匮乏：结余结转上限减半（相对意大利章）
    order = { "pyramids", "tabor", "abukir" },
    -- 远征军初始核心单位（本章独立名册）
    startRoster = {
      { key = "guard",    nameCN = "远征军近卫连", nameEN = "Expedition Guards" },
      { key = "line_inf", nameCN = "第 32 半旅", nameEN = "32nd Demi-Brigade" },
    },
    scenarios = {
      pyramids = {
        id = "pyramids",
        nameCN = "金字塔之战", nameEN = "Battle of the Pyramids",
        year = "1798.7",
        entry = true,
        map = {
          name = "Pyramids", cols = 16, rows = 12,
          -- 开罗城外的开阔沙漠：东北两座金字塔（建筑），中央村舍（奖励目标 = x7,y6），
          -- 东侧尼罗河（x=14，渡口 y=6）为战场边界
          data = {
            "0000000000000000",
            "0000000000002000",
            "0000000000000200",
            "0000000000000100",
            "0000000000000100",
            "0000002000000200",
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
          },
        },
        briefCN = "结成方阵击退马穆鲁克骑兵的冲锋（含第 3 回合后续骑兵）。",
        briefEN = "Form squares and break the Mameluke charge (including the turn-3 riders).",
        story = {
          backgroundCN = "1798 年 7 月，拿破仑远征埃及，在开罗城外的因巴贝平原迎战穆拉德贝伊的马穆鲁克骑兵。远方，是金字塔的轮廓。",
          backgroundEN = "July 1798. Napoleon's Egyptian expedition meets Murad Bey's Mameluke cavalry on the Imbaba plain outside Cairo. On the horizon stand the pyramids.",
          situationCN = "沙漠开阔，马穆鲁克骑兵冲锋凶猛却缺乏远程火力。结成方阵，用排枪与刺刀迎接他们的冲锋。",
          situationEN = "Open desert. The Mamelukes charge hard but carry little firepower. Form squares and meet them with volleys and bayonets.",
          quoteCN = "四十个世纪从这些金字塔顶端注视着你们。",
          quoteEN = "Forty centuries look down upon you from the summit of these pyramids.",
          quoteByCN = "拿破仑，金字塔之战前",
          quoteByEN = "Napoleon, before the Battle of the Pyramids",
          aftermathCN = "马穆鲁克溃散，开罗不战而下——埃及远征就此站稳脚跟。",
          aftermathEN = "The Mamelukes scatter and Cairo opens its gates — the expedition gains its foothold.",
        },
        player = { funds = 200, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "cavalry",   x = 9,  y = 5 },   -- 马穆鲁克骑兵（无远程，冲锋凶猛）
            { key = "cavalry",   x = 11, y = 7 },
            { key = "light_cav", x = 10, y = 4 },
            { key = "militia",   x = 12, y = 6 },   -- 随军步卒
          },
          reinforcements = {
            -- 第 3 回合结束：后续骑兵加入（敌军不断）
            { turn = 3, units = { { key = "cavalry", x = 13, y = 5 }, { key = "militia", x = 13, y = 8 } } },
          },
        },
        objectives = {
          { type = "destroy", primary = true,
            descCN = "歼灭马穆鲁克部队（含后续骑兵）",
            descEN = "Destroy the Mameluke force (including late arrivals)" },
          { type = "capture", primary = false, x = 7, y = 6, turns = 1, bonus = 40,
            descCN = "占领村舍并驻留 1 回合", descEN = "Take the village and hold 1 turn" },
          { type = "score", gold = { turns = 6, losses = 1 }, silver = { turns = 9 } },
        },
        rules = {},
        rewards = { funds = 60 },
        next = { "tabor" },
      },
      tabor = {
        id = "tabor",
        nameCN = "塔博尔山", nameEN = "Mount Tabor",
        year = "1799.4",
        map = {
          name = "Tabor", cols = 16, rows = 12,
          -- 加利利平原：西南山丘（建筑群，坚守目标 = x3,y5），基顺河（x=9，石桥 y=6）分割战场
          data = {
            "0000000010000000",
            "0000000010000000",
            "0000000010000000",
            "0000000010000000",
            "0220000010000000",
            "0220000020000000",
            "0000000010000000",
            "0000000010000000",
            "0000000010000000",
            "0000000010000000",
            "0000000010000000",
            "0000000010000000",
          },
        },
        briefCN = "守住山丘阵地至第 7 回合，等待援军出现。",
        briefEN = "Hold the hill position through turn 7 until relief appears.",
        story = {
          backgroundCN = "1799 年 4 月，拿破仑远征叙利亚受挫后回师。克莱贝尔将军以寡敌众，在塔博尔山下被土耳其大军包围。",
          backgroundEN = "April 1799. After the failure before Acre, Napoleon turns back. General Kléber, badly outnumbered, is enveloped by an Ottoman host below Mount Tabor.",
          situationCN = "山丘阵地是唯一的依托，土军援军将接连抵达。守住阵地，直到援军出现在地平线上。",
          situationEN = "The hill is your only anchor, and Ottoman columns keep arriving. Hold the position until relief appears on the horizon.",
          quoteCN = "只要还能站住，就守住这座山。",
          quoteEN = "As long as a man can stand, hold this hill.",
          quoteByCN = "克莱贝尔（意译），塔博尔山",
          quoteByEN = "Kléber (paraphrase), Mount Tabor",
          aftermathCN = "援军抵达，土军溃退；加利利平原的危局就此化解。",
          aftermathEN = "Relief arrives and the Ottomans break; the crisis on the plain of Galilee is over.",
        },
        player = { funds = 220, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf",  x = 11, y = 5 },
            { key = "militia",   x = 11, y = 8 },
            { key = "light_cav", x = 12, y = 6 },
          },
          ai = "defensive",                       -- 目标感知：向山丘推进
          reinforcements = {
            -- 敌军援军不断：第 3、5 回合各来一波
            { turn = 3, units = { { key = "line_inf", x = 13, y = 4 }, { key = "militia", x = 13, y = 9 } } },
            { turn = 5, units = { { key = "light_cav", x = 12, y = 3 }, { key = "line_inf", x = 13, y = 7 } } },
          },
        },
        objectives = {
          { type = "hold", primary = true, x = 3, y = 5, turns = 7,
            descCN = "坚守山丘阵地至第 7 回合（须自第 1 回合起控制）",
            descEN = "Hold the hill position through turn 7 (controlled from turn 1)" },
          { type = "destroy", primary = false, bonus = 50,
            descCN = "击溃土军全部部队（含两波援军）",
            descEN = "Destroy all Ottoman troops (including both waves)" },
          { type = "score", gold = { turns = 8, losses = 1 }, silver = { turns = 10 } },
        },
        rules = {},
        rewards = { funds = 70 },
        next = { "abukir" },
      },
      abukir = {
        id = "abukir",
        nameCN = "阿布基尔", nameEN = "Aboukir",
        year = "1799.7",
        map = {
          name = "Abukir", cols = 16, rows = 12,
          -- 阿布基尔湾：东侧海岸（x=14 水域），要塞（x=12,y6/y7 建筑，奖励目标 = x12,y6）
          data = {
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
            "0000000000020100",
            "0000000000020100",
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
            "0000000000000100",
          },
        },
        briefCN = "攻下要塞，把土军赶进海里（注意第 3、5 回合援军）。",
        briefEN = "Storm the fort and drive the Ottomans into the sea (waves on turns 3 and 5).",
        story = {
          backgroundCN = "1799 年 7 月，土耳其军队在阿布基尔湾登陆，企图切断法军退路。拿破仑决定不等他们站稳，立刻反击。",
          backgroundEN = "July 1799. An Ottoman army lands at Aboukir Bay to cut the French line of retreat. Napoleon strikes before it can dig in.",
          situationCN = "要塞临海据守，敌军援军将分两波抵达。攻下要塞，把残余之敌赶进海里——这是埃及远征的最后一战。",
          situationEN = "The fort holds the seaward flank, and enemy waves arrive in two batches. Take the fort and drive the rest into the sea — the last great fight of the expedition.",
          quoteCN = "从此刻起，埃及属于我们。",
          quoteEN = "From this moment, Egypt is ours.",
          quoteByCN = "拿破仑致督政府报告，1799 年",
          quoteByEN = "Napoleon to the Directory, 1799",
          aftermathCN = "土军被赶入海中，埃及远征以一场彻底的胜利收尾。",
          aftermathEN = "The Ottoman army is driven into the sea, closing the Egyptian expedition with a complete victory.",
        },
        player = { funds = 260, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 11, y = 6 },    -- 要塞守军
            { key = "militia",  x = 11, y = 8 },
            { key = "militia",  x = 9,  y = 5 },
            { key = "cannon_4", x = 10, y = 7 },    -- 要塞炮（注意：火炮无法攻击建筑内单位）
          },
          ai = "defensive",                        -- 目标感知：据守要塞
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 13, y = 3 }, { key = "militia", x = 12, y = 9 } } },
            { turn = 5, units = { { key = "cavalry", x = 13, y = 8 }, { key = "militia", x = 13, y = 5 } } },
          },
        },
        objectives = {
          { type = "destroy", primary = true,
            descCN = "歼灭土军全部部队（含第 3、5 回合援军）",
            descEN = "Destroy all Ottoman troops (including the turn 3 & 5 waves)" },
          { type = "capture", primary = false, x = 12, y = 6, turns = 1, bonus = 50,
            descCN = "夺取要塞并驻留 1 回合", descEN = "Seize the fort and hold 1 turn" },
          { type = "score", gold = { turns = 8, losses = 1 }, silver = { turns = 11 } },
        },
        rules = {},
        rewards = { funds = 80 },
        next = {},
      },
    },
  },
  -- ========== 马伦哥 1800（P2b-2b：绝境翻盘——主目标"坚持到援军"） ==========
  marengo_1800 = {
    id = "marengo_1800",
    titleCN = "马伦哥 1800", titleEN = "Marengo 1800",
    year = "1800",
    introCN = "1800 年，你已是第一执政。为了一举击破奥军，你率军翻越阿尔卑斯，从背后出现在波河平原——马伦哥的平原上，一场几乎输掉的会战在等着你。",
    introEN = "1800. Now First Consul, you lead the Army of Reserve across the Alps to fall on the Austrian rear in the Po valley — where, on the plain of Marengo, a battle nearly lost awaits you.",
    introQuoteCN = "我选择了一条捷径，而敌人以为我只会走大路。",
    introQuoteEN = "I took a short road, and the enemy expected me only on the high road.",
    introQuoteByCN = "拿破仑，1800 年 5 月，翻越阿尔卑斯",
    introQuoteByEN = "Napoleon, May 1800, on crossing the Alps",
    general = {
      key = "guard", nameCN = "德赛", nameEN = "Desaix",
      titleCN = "预备军团师长", titleEN = "Divisional General, Army of Reserve",
      hp = 70, melee = 30, speed = 4, auraHeal = 5, skillHeal = 8,
      skillNameCN = "反击", skillNameEN = "Counterattack",
    },
    carryCap = 0.5,
    order = { "montebello", "marengo" },
    -- 意大利军团老兵（本章独立名册；含一个炮兵核心单位——拿破仑的炮兵传统）
    startRoster = {
      { key = "line_inf", nameCN = "执政官卫队", nameEN = "Consular Guard" },
      { key = "cannon_4", nameCN = "里沃利炮兵连", nameEN = "Rivoli Battery" },
    },
    scenarios = {
      montebello = {
        id = "montebello",
        nameCN = "蒙特贝洛", nameEN = "Montebello",
        year = "1800.6",
        entry = true,
        map = {
          name = "Montebello", cols = 16, rows = 12,
          -- 波河平原：中央村庄（建筑群，奖励目标 = x7,y6），东侧水渠（x=11，桥 y=6）为奥军第二线
          data = {
            "0000000000100000",
            "0000000000100000",
            "0000000000100000",
            "0000000000100000",
            "0000002000100000",
            "0000002200200000",
            "0000000000100000",
            "0000000000100000",
            "0000000000100000",
            "0000000000100000",
            "0000000000100000",
            "0000000000100000",
          },
        },
        briefCN = "夺取村庄，击溃奥军前卫，为进军马伦哥打开通路。",
        briefEN = "Take the village and break the Austrian advance guard for Marengo.",
        story = {
          backgroundCN = "1800 年 6 月，拿破仑率预备军团翻越阿尔卑斯，绕到奥军后方。蒙特贝洛村，是马伦哥会战的前哨战。",
          backgroundEN = "June 1800. Napoleon takes the Army of Reserve across the Alps to fall on the Austrian rear. The village of Montebello is the opening fight of the Marengo campaign.",
          situationCN = "奥军据村而守，村后水渠是第二道防线。用炮兵轰开缺口，以纵队投入村庄。",
          situationEN = "The Austrians hold the village, with a canal line behind it. Open a gap with cannon and send in the columns.",
          quoteCN = "翻越阿尔卑斯，就像翻过一道门槛。",
          quoteEN = "Crossing the Alps was like stepping over a threshold.",
          quoteByCN = "拿破仑，1800 年 5 月",
          quoteByEN = "Napoleon, May 1800",
          aftermathCN = "奥军前卫被歼，马伦哥会战的大幕就此拉开。",
          aftermathEN = "The Austrian advance guard is destroyed, and the stage is set for Marengo.",
        },
        player = { funds = 380, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 8,  y = 5 },   -- 村内守军
            { key = "line_inf", x = 10, y = 6 },
            { key = "militia",  x = 9,  y = 8 },
            { key = "cannon_4", x = 12, y = 4 },   -- 渠后炮兵
          },
          ai = "defensive",                       -- 目标感知：围绕村庄防守与反扑
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 12, y = 7 }, { key = "militia", x = 12, y = 9 } } },
          },
        },
        objectives = {
          { type = "destroy", primary = true,
            descCN = "歼灭奥军全部部队（含第 3 回合援军）",
            descEN = "Destroy all Austrians (including the turn-3 reinforcements)" },
          { type = "capture", primary = false, x = 7, y = 6, turns = 1, bonus = 50,
            descCN = "夺取村庄并驻留 1 回合", descEN = "Take the village and hold 1 turn" },
          { type = "score", gold = { turns = 8, losses = 1 }, silver = { turns = 11 } },
        },
        rules = {},
        rewards = { funds = 80 },
        next = { "marengo" },
      },
      marengo = {
        id = "marengo",
        nameCN = "马伦哥会战", nameEN = "Battle of Marengo",
        year = "1800.6",
        map = {
          name = "Marengo", cols = 16, rows = 12,
          -- 马伦哥平原：西侧庄园（x3-4,y6 建筑），丰塔农河沟（x=7，两座桥 y=5 / y=9），奥军自东面连番进攻
          data = {
            "0000001000000000",
            "0000001000000000",
            "0000001000000000",
            "0000001000000000",
            "0000002000000000",
            "0022001000000000",
            "0000001000000000",
            "0000001000000000",
            "0000002000000000",
            "0000001000000000",
            "0000001000000000",
            "0000001000000000",
          },
        },
        briefCN = "守住庄园与河沟，坚持到第 7 回合援军抵达，随后反攻。",
        briefEN = "Hold the manor and stream until turn 7, then counterattack with Desaix.",
        story = {
          backgroundCN = "1800 年 6 月 14 日，马伦哥平原。奥军三路压上，法军且战且退——直到下午，德赛将军的援军在尘埃中出现。",
          backgroundEN = "14 June 1800, the plain of Marengo. Three Austrian columns press forward and the French give ground — until, in the afternoon, Desaix's relief appears through the dust.",
          situationCN = "收缩防线，以庄园与河沟为依托消耗奥军。坚持到第 7 回合，援军抵达后立即反攻。",
          situationEN = "Shorten the line and wear the Austrians down on the manor and the stream. Hold until turn 7, then counterattack the moment relief arrives.",
          quoteCN = "马伦哥这一天，我们输了两次，又赢了第三次。",
          quoteEN = "At Marengo we were beaten twice, and won the third time.",
          quoteByCN = "拿破仑（意译），论马伦哥",
          quoteByEN = "Napoleon (paraphrase), on Marengo",
          aftermathCN = "德赛的反攻扭转战局；第二次意大利战役在黄昏中获胜。",
          aftermathEN = "Desaix's counterattack turns the day; the second Italian campaign is won at dusk.",
        },
        player = { funds = 420, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 9,  y = 5 },
            { key = "line_inf", x = 10, y = 8 },
            { key = "militia",  x = 11, y = 6 },
            { key = "cavalry",  x = 12, y = 5 },
          },
          reinforcements = {
            -- 奥军连番进攻：第 2、4、6 回合各一波（敌军不断）
            { turn = 2, units = { { key = "line_inf", x = 13, y = 4 }, { key = "militia", x = 13, y = 9 } } },
            { turn = 4, units = { { key = "cavalry", x = 13, y = 6 }, { key = "line_inf", x = 12, y = 3 } } },
            { turn = 6, units = { { key = "line_inf", x = 13, y = 8 }, { key = "militia", x = 13, y = 3 } } },
          },
        },
        objectives = {
          { type = "survive", primary = true, turns = 7,
            descCN = "坚持至第 7 回合（德赛援军抵达）",
            descEN = "Hold out until turn 7 (Desaix's relief arrives)" },
          { type = "destroy", primary = false, bonus = 60,
            descCN = "反攻：歼灭奥军全部部队（含三波进攻）",
            descEN = "Counterattack: destroy every Austrian (including all three waves)" },
          { type = "score", gold = { turns = 8, losses = 1 }, silver = { turns = 11 } },
        },
        rules = {},
        rewards = { funds = 100 },
        next = {},
      },
    },
  },
  -- ========== 帝国巅峰 1805-1809（三关：奥斯特里茨 / 弗里德兰 / 瓦格拉姆） ==========
  empire_1805 = {
    id = "empire_1805",
    titleCN = "帝国巅峰 1805", titleEN = "Zenith of the Empire 1805",
    year = "1805-1809",
    introCN = "1805 年，你已加冕为皇帝。英国、奥地利与俄国结成第三次反法同盟——你必须赶在敌人合围之前，把他们的主力各个击破。从奥斯特里茨的晨雾，到瓦格拉姆的烈日。",
    introEN = "1805. Crowned Emperor, you face the Third Coalition of Britain, Austria and Russia. Strike their main armies before they can combine — from the morning mist of Austerlitz to the sun of Wagram.",
    introQuoteCN = "在奥斯特里茨，我用一场胜利换来了欧洲的和平。",
    introQuoteEN = "At Austerlitz I bought the peace of Europe with a single victory.",
    introQuoteByCN = "拿破仑，圣赫勒拿回忆录",
    introQuoteByEN = "Napoleon, recalling Austerlitz on Saint Helena",
    general = {
      key = "guard", nameCN = "拿破仑", nameEN = "Napoleon",
      titleCN = "法兰西皇帝", titleEN = "Emperor of the French",
      hp = 75, melee = 30, speed = 4, auraHeal = 5, skillHeal = 8,
      skillNameCN = "皇帝亲临", skillNameEN = "The Emperor Himself",
    },
    carryCap = 0.5,
    order = { "austerlitz_1805", "friedland_1807", "wagran_1809" },
    startRoster = {
      { key = "guard",     nameCN = "老近卫军",   nameEN = "Old Guard" },
      { key = "cannon_12", nameCN = "帝国炮兵连", nameEN = "Imperial Battery" },
    },
    scenarios = {
      austerlitz_1805 = {
        id = "austerlitz_1805",
        nameCN = "奥斯特里茨", nameEN = "Austerlitz",
        year = "1805.12",
        entry = true,
        -- 复用内置史实大地图（32×20，戈尔巴赫溪与普拉岑高地）
        map = { name = "Austerlitz", cols = 32, rows = 20,
                generate = function() return Map.builtinGrid("austerlitz_1805") end },
        briefCN = "夺取普拉岑高地村落，把联军拦腰截断，再逐部歼灭。",
        briefEN = "Seize the Pratzen Heights village, split the allied army, then destroy it piecemeal.",
        story = {
          backgroundCN = "1805 年 12 月 2 日，摩拉维亚的奥斯特里茨。俄奥联军以为你的右翼薄弱，正离开普拉岑高地扑向南方——那是你故意留给他们的空档。",
          backgroundEN = "2 December 1805, Austerlitz in Moravia. The Russo-Austrian army believes your right is weak and leaves the Pratzen Heights to strike south — the gap you left them on purpose.",
          situationCN = "戈尔巴赫溪与三座桥分割战场，高地村落是全局的枢纽。夺下它，联军就被切成两段；守住它，你就握住了整场会战。",
          situationEN = "The Goldbach and its three bridges divide the field, and the heights village is the hinge. Take it and the allied army is cut in two; hold it and the battle is yours.",
          quoteCN = "当敌人正在调动时，我看到了那道空档——于是我等待了二十分钟，然后下令进攻。",
          quoteEN = "I saw the gap as the enemy marched, waited twenty minutes, then ordered the attack.",
          quoteByCN = "拿破仑，论奥斯特里茨",
          quoteByEN = "Napoleon, on Austerlitz",
          aftermathCN = "联军中央被截断，俄奥两军全线崩溃；第三次反法同盟就此瓦解。",
          aftermathEN = "The allied centre is broken and both armies collapse; the Third Coalition falls apart.",
        },
        player = { funds = 480, coreLimit = 5, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 14, y = 6 },
            { key = "line_inf", x = 16, y = 10 },
            { key = "militia",  x = 26, y = 14 },
            { key = "guard",    x = 20, y = 14 },
            { key = "cannon_4", x = 24, y = 7 },
            { key = "line_inf", x = 24, y = 4 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 4, units = { { key = "line_inf", x = 27, y = 6 }, { key = "cavalry", x = 27, y = 12 } } },
          },
        },
        objectives = {
          { type = "capture", primary = true, x = 20, y = 7, turns = 1,
            descCN = "夺取普拉岑高地村落（驻留 1 回合）",
            descEN = "Seize the Pratzen Heights village (hold 1 turn)" },
          { type = "destroy", primary = false, bonus = 80,
            descCN = "歼灭俄奥联军全部部队（含第 4 回合援军）",
            descEN = "Destroy the whole Russo-Austrian force (including the turn-4 wave)" },
          { type = "score", gold = { turns = 7, losses = 1 }, silver = { turns = 10 } },
        },
        rules = {},
        rewards = { funds = 110 },
        next = { "friedland_1807" },
      },
      friedland_1807 = {
        id = "friedland_1807",
        nameCN = "弗里德兰", nameEN = "Friedland",
        year = "1807.6",
        map = { name = "Friedland", cols = 24, rows = 16, data = (function()
          local g = blankGrid(24, 16)
          fillRect(g, 5, 8, 20, 8, 1)        -- 阿勒河（避开两侧出生区）
          putTile(g, 9, 8, 2)                -- 西桥
          putTile(g, 15, 8, 2)               -- 东桥
          fillRect(g, 14, 4, 16, 6, 2)       -- 弗里德兰镇
          putTile(g, 19, 11, 2)
          putTile(g, 6, 4, 2)
          return g
        end)() },
        briefCN = "把俄军压向阿勒河，夺取弗里德兰镇，不给他们渡河喘息的机会。",
        briefEN = "Pin the Russians against the Alle and take Friedland before they can cross.",
        story = {
          backgroundCN = "1807 年 6 月，东普鲁士。本尼希森的俄军被追至阿勒河畔的弗里德兰镇，背水列阵——他们没有退路，你也没有。",
          backgroundEN = "June 1807, East Prussia. Benigsen's Russians are driven back on Friedland by the Alle, fighting with a river at their backs — no retreat for them, none for you.",
          situationCN = "阿勒河横贯战场，两座桥是唯一的交通线。镇子是俄军的立足点，夺下它，敌人就只能背水死战。",
          situationEN = "The Alle runs across the field and two bridges are the only crossings. The town is the Russian anchor — take it and they must fight with the river behind them.",
          quoteCN = "弗里德兰之后，涅曼河上的一艘木筏就足够签下和约。",
          quoteEN = "After Friedland, a raft on the Niemen was enough to sign the peace.",
          quoteByCN = "后世史评《提尔西特和约》",
          quoteByEN = "On the Peace of Tilsit",
          aftermathCN = "俄军全线溃退，提尔西特和约签订——拿破仑的霸权达到顶峰。",
          aftermathEN = "The Russian army breaks; the Peace of Tilsit follows, and Napoleon's hegemony reaches its height.",
        },
        player = { funds = 460, coreLimit = 5, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 18, y = 5 },
            { key = "line_inf", x = 19, y = 10 },
            { key = "militia",  x = 17, y = 9 },
            { key = "cannon_4", x = 20, y = 7 },
            { key = "cavalry",  x = 18, y = 12 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 20, y = 3 }, { key = "militia", x = 20, y = 12 } } },
          },
        },
        objectives = {
          { type = "capture", primary = true, x = 15, y = 5, turns = 1,
            descCN = "夺取弗里德兰镇（驻留 1 回合）",
            descEN = "Take Friedland (hold 1 turn)" },
          { type = "destroy", primary = false, bonus = 70,
            descCN = "歼灭俄军全部部队（含第 3 回合援军）",
            descEN = "Destroy all Russians (including the turn-3 wave)" },
          { type = "score", gold = { turns = 6, losses = 1 }, silver = { turns = 9 } },
        },
        rules = {},
        rewards = { funds = 100 },
        next = { "wagran_1809" },
      },
      wagran_1809 = {
        id = "wagran_1809",
        nameCN = "瓦格拉姆", nameEN = "Wagram",
        year = "1809.7",
        map = { name = "Wagram", cols = 28, rows = 18, data = (function()
          local g = blankGrid(28, 18)
          fillRect(g, 5, 11, 22, 11, 1)      -- 多瑙河支流
          putTile(g, 8, 11, 2)               -- 西桥
          putTile(g, 18, 11, 2)              -- 东桥
          fillRect(g, 16, 7, 18, 9, 2)       -- 瓦格拉姆村
          fillRect(g, 11, 4, 12, 5, 2)       -- 北侧农舍
          putTile(g, 21, 14, 2)
          return g
        end)() },
        briefCN = "顶住奥军反扑，守住瓦格拉姆村至第 10 回合，再一举击溃他们。",
        briefEN = "Weather the Austrian counterattack, hold Wagram village through turn 10, then break them.",
        story = {
          backgroundCN = "1809 年 7 月，多瑙河畔的瓦格拉姆。奥军凭借内线反扑，试图把你赶回河对岸——这是帝国第一次真正被撼动。",
          backgroundEN = "July 1809, Wagram on the Danube. The Austrians counterattack on interior lines to throw you back across the river — the first real shock to the Empire.",
          situationCN = "支流与两座桥限制机动，村庄是防线的支点。奥军将连续投入预备队——守住村庄，耗干他们的攻势。",
          situationEN = "The stream and its two bridges limit manoeuvre; the village anchors the line. The Austrians will feed in reserves — hold the village and bleed their attack dry.",
          quoteCN = "这一仗赢得不漂亮，但它决定了帝国还能存在多久。",
          quoteEN = "It was not a pretty victory, but it decided how long the Empire would last.",
          quoteByCN = "拿破仑，论瓦格拉姆",
          quoteByEN = "Napoleon, on Wagram",
          aftermathCN = "奥军夜撤，维也纳求和；帝国在最危险的时刻站稳了脚跟。",
          aftermathEN = "The Austrians withdraw by night and Vienna sues for peace; the Empire steadies at its most dangerous hour.",
        },
        player = { funds = 500, coreLimit = 5, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 14, y = 6 },
            { key = "line_inf", x = 15, y = 10 },
            { key = "militia",  x = 19, y = 8 },
            { key = "cannon_4", x = 21, y = 7 },
            { key = "guard",    x = 20, y = 4 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 4, units = { { key = "line_inf", x = 24, y = 3 }, { key = "militia", x = 24, y = 13 } } },
            { turn = 6, units = { { key = "cavalry", x = 24, y = 8 } } },
          },
        },
        objectives = {
          { type = "hold", primary = true, x = 17, y = 8, turns = 10,
            descCN = "守住瓦格拉姆村至第 10 回合（须自第 1 回合起控制）",
            descEN = "Hold Wagram village through turn 10 (controlled from turn 1)" },
          { type = "destroy", primary = false, bonus = 90,
            descCN = "击溃奥军全部部队（含两波预备队）",
            descEN = "Destroy all Austrians (including both reserve waves)" },
          { type = "score", gold = { turns = 11, losses = 2 }, silver = { turns = 14 } },
        },
        rules = {},
        rewards = { funds = 120 },
        next = {},
      },
    },
  },
  -- ========== 远征俄国 1812（两关：斯摩棱斯克 / 博罗季诺；补给匮乏） ==========
  russia_1812 = {
    id = "russia_1812",
    titleCN = "远征俄国 1812", titleEN = "Russian Campaign 1812",
    year = "1812",
    introCN = "1812 年夏，你率六十万大军渡过涅曼河。俄国人一路后退，烧掉村庄与麦田——直到博罗季诺，他们终于肯停下来打一仗。补给线正在身后变得越来越长。",
    introEN = "Summer 1812. You lead six hundred thousand men across the Niemen. The Russians retreat, burning villages and fields — until Borodino, where they finally stand. Behind you, the supply line grows longer every day.",
    introQuoteCN = "俄国人将为自己的选择后悔。",
    introQuoteEN = "The Russians will live to regret their choice.",
    introQuoteByCN = "拿破仑，1812 年 6 月，渡过涅曼河",
    introQuoteByEN = "Napoleon, June 1812, crossing the Niemen",
    general = {
      key = "guard", nameCN = "拿破仑", nameEN = "Napoleon",
      titleCN = "大军团皇帝", titleEN = "Emperor of the Grande Armée",
      hp = 75, melee = 30, speed = 4, auraHeal = 5, skillHeal = 8,
      skillNameCN = "皇帝亲临", skillNameEN = "The Emperor Himself",
    },
    carryCap = 0.25,                  -- 远征补给匮乏：结余结转上限 25%
    order = { "smolensk_1812", "borodino_1812" },
    startRoster = {
      { key = "guard",    nameCN = "近卫军",       nameEN = "Imperial Guard" },
      { key = "line_inf", nameCN = "第 1 掷弹兵团", nameEN = "1st Grenadiers" },
      { key = "cannon_4", nameCN = "第三炮兵连",   nameEN = "3rd Battery" },
    },
    scenarios = {
      smolensk_1812 = {
        id = "smolensk_1812",
        nameCN = "斯摩棱斯克", nameEN = "Smolensk",
        year = "1812.8",
        entry = true,
        map = { name = "Smolensk", cols = 20, rows = 14, data = (function()
          local g = blankGrid(20, 14)
          fillRect(g, 6, 2, 6, 12, 1)        -- 第聂伯河
          putTile(g, 6, 7, 2)                -- 桥
          fillRect(g, 12, 3, 12, 11, 2)      -- 城墙
          putTile(g, 12, 7, 0)               -- 城门（唯一通道）
          fillRect(g, 14, 5, 15, 6, 2)       -- 城内屋舍
          return g
        end)() },
        briefCN = "强渡第聂伯河，夺取斯摩棱斯克城门，把俄军赶出城区。",
        briefEN = "Cross the Dnieper and take the Smolensk gate, driving the Russians out of the city.",
        story = {
          backgroundCN = "1812 年 8 月，斯摩棱斯克。俄军在这里第一次据城死守，掩护主力继续后撤——城墙与城门，是整条防线的关键。",
          backgroundEN = "August 1812, Smolensk. For the first time the Russians stand behind walls to cover the retreat of their main army — the wall and its gate are the key to the line.",
          situationCN = "第聂伯河横在城前，唯一石桥通向城门；城墙只有门洞可以通行。夺门而入，城内的屋舍就是巷战的掩体。",
          situationEN = "The Dnieper guards the approach, with a single stone bridge to the gate; the wall can only be passed at the gate. Force the gate, and the houses inside become cover for street fighting.",
          quoteCN = "城市在燃烧，而我们在火光里前进。",
          quoteEN = "The city burned, and we advanced by its light.",
          quoteByCN = "法军士兵回忆斯摩棱斯克",
          quoteByEN = "A French soldier at Smolensk",
          aftermathCN = "斯摩棱斯克陷落，俄军主力继续东撤——莫斯科的道路已经敞开。",
          aftermathEN = "Smolensk falls and the Russian main army withdraws east — the road to Moscow lies open.",
        },
        player = { funds = 420, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 14, y = 6 },
            { key = "militia",  x = 14, y = 8 },
            { key = "cannon_4", x = 16, y = 6 },
            { key = "line_inf", x = 16, y = 10 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 16, y = 3 }, { key = "militia", x = 16, y = 11 } } },
          },
        },
        objectives = {
          { type = "capture", primary = true, x = 12, y = 7, turns = 1,
            descCN = "夺取斯摩棱斯克城门（驻留 1 回合）",
            descEN = "Take the Smolensk gate (hold 1 turn)" },
          { type = "destroy", primary = false, bonus = 60,
            descCN = "歼灭守城俄军（含第 3 回合援军）",
            descEN = "Destroy the garrison (including the turn-3 wave)" },
          { type = "score", gold = { turns = 6, losses = 1 }, silver = { turns = 9 } },
        },
        rules = {},
        rewards = { funds = 90 },
        next = { "borodino_1812" },
      },
      borodino_1812 = {
        id = "borodino_1812",
        nameCN = "博罗季诺", nameEN = "Borodino",
        year = "1812.9",
        map = { name = "Borodino", cols = 36, rows = 22,
                generate = function() return Map.builtinGrid("borodino_1812") end },
        briefCN = "攻下拉耶夫斯基棱堡，撕开俄军中央防线，再把他们逐出战场。",
        briefEN = "Storm the Raevsky redoubt, tear open the Russian centre and drive them from the field.",
        story = {
          backgroundCN = "1812 年 9 月 7 日，博罗季诺。库图佐夫在科洛恰河后构筑了棱堡与凸角堡，要把这里变成通往莫斯科的最后一道门槛。",
          backgroundEN = "7 September 1812, Borodino. Kutuzov has thrown up redoubts and flèches behind the Kolocha to make this the last gate before Moscow.",
          situationCN = "科洛恰河与两座桥限制北翼，中央的拉耶夫斯基棱堡是俄军防线的锁钥。棱堡一破，整条战线就会松动。",
          situationEN = "The Kolocha and its two bridges seal the northern flank; the Raevsky redoubt in the centre is the lock of the Russian line. Break it and the whole front gives.",
          quoteCN = "我从未见过如此惨烈的战场。",
          quoteEN = "I have never seen a field so terrible.",
          quoteByCN = "拿破仑，博罗季诺战后",
          quoteByEN = "Napoleon, after Borodino",
          aftermathCN = "俄军退走，莫斯科在数周后陷落——但这场胜利没有带来和平。",
          aftermathEN = "The Russians withdraw and Moscow falls weeks later — but the victory brings no peace.",
        },
        player = { funds = 520, coreLimit = 5, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 22, y = 8 },
            { key = "line_inf", x = 24, y = 12 },
            { key = "militia",  x = 26, y = 10 },
            { key = "cannon_8", x = 21, y = 5 },
            { key = "guard",    x = 27, y = 14 },
            { key = "cavalry",  x = 28, y = 5 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 30, y = 15 }, { key = "militia", x = 30, y = 5 } } },
            { turn = 5, units = { { key = "cavalry", x = 30, y = 10 } } },
          },
        },
        objectives = {
          { type = "capture", primary = true, x = 19, y = 8, turns = 1,
            descCN = "攻克拉耶夫斯基棱堡（驻留 1 回合）",
            descEN = "Storm the Raevsky redoubt (hold 1 turn)" },
          { type = "destroy", primary = false, bonus = 90,
            descCN = "击溃俄军全部部队（含两波援军）",
            descEN = "Destroy all Russians (including both waves)" },
          { type = "score", gold = { turns = 8, losses = 2 }, silver = { turns = 12 } },
        },
        rules = {},
        rewards = { funds = 130 },
        next = {},
      },
    },
  },
  -- ========== 百日王朝 1815（两关：利尼 / 滑铁卢） ==========
  hundred_days_1815 = {
    id = "hundred_days_1815",
    titleCN = "百日王朝 1815", titleEN = "Hundred Days 1815",
    year = "1815",
    introCN = "1815 年，你从厄尔巴岛归来。巴黎重新向你敞开，而欧洲各国再次结盟。你必须抢在英普联军会合之前，先在利尼击破普鲁士人，再回头对付威灵顿。",
    introEN = "1815. You return from Elba. Paris opens its gates, and Europe takes up arms again. Strike the Prussians at Ligny before the British and Prussian armies can join, then turn on Wellington.",
    introQuoteCN = "士兵们，如果你们当中有人想杀死自己的皇帝，我就在这里。",
    introQuoteEN = "Soldiers, if any of you wish to kill your Emperor, here I am.",
    introQuoteByCN = "拿破仑，1815 年，格勒诺布尔",
    introQuoteByEN = "Napoleon, 1815, at Grenoble",
    general = {
      key = "guard", nameCN = "内伊", nameEN = "Ney",
      titleCN = "滑铁卢的元帅", titleEN = "Marshal at Waterloo",
      hp = 75, melee = 32, speed = 4, auraHeal = 5, skillHeal = 8,
      skillNameCN = "勇者中的勇者", skillNameEN = "Bravest of the Brave",
    },
    carryCap = 0.5,
    order = { "ligny_1815", "waterloo_1815" },
    startRoster = {
      { key = "guard",    nameCN = "老近卫军",     nameEN = "Old Guard" },
      { key = "line_inf", nameCN = "第 105 半旅",  nameEN = "105th Demi-Brigade" },
      { key = "cannon_8", nameCN = "帝国炮兵连",   nameEN = "Imperial Battery" },
    },
    scenarios = {
      ligny_1815 = {
        id = "ligny_1815",
        nameCN = "利尼", nameEN = "Ligny",
        year = "1815.6",
        entry = true,
        map = { name = "Ligny", cols = 20, rows = 14, data = (function()
          local g = blankGrid(20, 14)
          fillRect(g, 9, 1, 9, 14, 1)        -- 利尼溪
          putTile(g, 9, 5, 2)                -- 北桥
          putTile(g, 9, 9, 2)                -- 南桥
          fillRect(g, 12, 6, 13, 7, 2)       -- 利尼村
          putTile(g, 6, 3, 2)
          putTile(g, 15, 10, 2)
          return g
        end)() },
        briefCN = "强渡利尼溪，击溃布吕歇尔的普鲁士军团，为滑铁卢解除后顾之忧。",
        briefEN = "Cross the Ligny stream and break Blücher's Prussians before Waterloo.",
        story = {
          backgroundCN = "1815 年 6 月 16 日，利尼。布吕歇尔的普鲁士军团在溪东列阵，等待威灵顿的英军靠拢——你必须在他们会合之前先打断这一环。",
          backgroundEN = "16 June 1815, Ligny. Blücher's Prussians form east of the stream, waiting for Wellington to close up — you must break that link before they join.",
          situationCN = "利尼溪与两座桥把战场分成两半，村庄是普军的立足点。以近卫军正面压上，骑兵包抄，把他们从村里赶出去。",
          situationEN = "The stream and its two bridges divide the field, and the village anchors the Prussian line. Press frontally with the Guard and turn their flank with cavalry.",
          quoteCN = "我们在利尼赢了，却没有追击到底。",
          quoteEN = "We won at Ligny, but we did not pursue far enough.",
          quoteByCN = "法军将领战后反思",
          quoteByEN = "A French general afterwards",
          aftermathCN = "普军后撤但未被全歼，仍能向滑铁卢方向靠拢——这个缺口留下了隐患。",
          aftermathEN = "The Prussians retreat but are not annihilated, and can still move toward Waterloo — a gap left open.",
        },
        player = { funds = 420, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 11, y = 5 },
            { key = "line_inf", x = 12, y = 8 },
            { key = "militia",  x = 13, y = 6 },
            { key = "cannon_4", x = 15, y = 7 },
            { key = "cavalry",  x = 16, y = 4 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 16, y = 9 }, { key = "militia", x = 16, y = 3 } } },
          },
        },
        objectives = {
          { type = "destroy", primary = true,
            descCN = "歼灭普鲁士军团（含第 3 回合援军）",
            descEN = "Destroy the Prussian corps (including the turn-3 wave)" },
          { type = "capture", primary = false, x = 12, y = 6, turns = 1, bonus = 50,
            descCN = "夺取利尼村并驻留 1 回合",
            descEN = "Take Ligny village and hold 1 turn" },
          { type = "score", gold = { turns = 7, losses = 1 }, silver = { turns = 10 } },
        },
        rules = {},
        rewards = { funds = 100 },
        next = { "waterloo_1815" },
      },
      waterloo_1815 = {
        id = "waterloo_1815",
        nameCN = "滑铁卢", nameEN = "Waterloo",
        year = "1815.6",
        map = { name = "Waterloo", cols = 32, rows = 20,
                generate = function() return Map.builtinGrid("waterloo_1815") end },
        briefCN = "拿下圣让山岗与农庄群，击溃威灵顿的英军——但普鲁士人正在靠近。",
        briefEN = "Take the Mont-Saint-Jean farms and break Wellington — but the Prussians are closing in.",
        story = {
          backgroundCN = "1815 年 6 月 18 日，滑铁卢。威灵顿在圣让山岗上据守农庄与沼泽，等待普鲁士援军；你必须赶在他们抵达之前击穿英军中央。",
          backgroundEN = "18 June 1815, Waterloo. Wellington holds the farms and the marshy valley on the Mont-Saint-Jean ridge, waiting for the Prussians; you must break the British centre before they arrive.",
          situationCN = "沼泽水道与两座桥阻碍推进，农庄群是英军防线的节点。集中炮火与近卫军，先拿下山岗上的农庄。",
          situationEN = "The marshy valley and its two bridges slow the advance; the farms are the nodes of the British line. Mass guns and the Guard, and take the ridge farms.",
          quoteCN = "近卫军宁死不降。",
          quoteEN = "The Guard dies, it does not surrender.",
          quoteByCN = "老近卫军最后方阵（传说）",
          quoteByEN = "The last square of the Old Guard (attributed)",
          aftermathCN = "近卫军崩溃，法军全线溃退；百日王朝在四天后终结。",
          aftermathEN = "The Guard breaks and the French army routs; the Hundred Days end four days later.",
        },
        player = { funds = 520, coreLimit = 5, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 18, y = 9 },
            { key = "line_inf", x = 20, y = 13 },
            { key = "militia",  x = 26, y = 6 },
            { key = "cannon_8", x = 28, y = 10 },
            { key = "cavalry",  x = 24, y = 14 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 27, y = 4 }, { key = "militia", x = 27, y = 15 } } },
            { turn = 5, units = { { key = "cavalry", x = 27, y = 8 } } },
          },
        },
        objectives = {
          { type = "capture", primary = true, x = 23, y = 7, turns = 1,
            descCN = "夺取圣让山岗农庄群（驻留 1 回合）",
            descEN = "Take the Mont-Saint-Jean farms (hold 1 turn)" },
          { type = "destroy", primary = false, bonus = 100,
            descCN = "歼灭英军全部部队（含两波援军）",
            descEN = "Destroy all British troops (including both waves)" },
          { type = "score", gold = { turns = 7, losses = 1 }, silver = { turns = 10 } },
        },
        rules = {},
        rewards = { funds = 140 },
        next = {},
      },
    },
  },
  -- ========== 普鲁士的黄昏 1806（双线作战：耶拿 / 奥尔施泰特） ==========
  prussia_1806 = {
    id = "prussia_1806",
    titleCN = "普鲁士的黄昏 1806", titleEN = "Twilight of Prussia 1806",
    year = "1806",
    introCN = "1806 年秋，普鲁士终于向法国宣战。你率大军在耶拿与奥尔施泰特两线同时接敌——必须先在一天之内击破其中一路，再回头收拾另一路。腓特烈大帝的军队，还停留在上一个时代的影子里。",
    introEN = "Autumn 1806. Prussia finally declares war. Your army meets the enemy on two fields the same day — at Jena and Auerstedt. Break one before you turn on the other. The army of Frederick the Great still lives in the shadow of a former age.",
    introQuoteCN = "普鲁士军队还停留在腓特烈大帝的影子里。",
    introQuoteEN = "The Prussian army still lives in the shadow of Frederick the Great.",
    introQuoteByCN = "拿破仑，1806 年，论普鲁士军",
    introQuoteByEN = "Napoleon, 1806, on the Prussian army",
    general = {
      key = "guard", nameCN = "达武", nameEN = "Davout",
      titleCN = "第三军军长", titleEN = "Commander, III Corps",
      hp = 75, melee = 32, speed = 3, auraHeal = 4, skillHeal = 7,
      skillNameCN = "铁军", skillNameEN = "Iron Corps",
    },
    carryCap = 0.5,
    order = { "jena_1806", "auerstedt_1806" },
    startRoster = {
      { key = "guard",    nameCN = "老近卫军",       nameEN = "Old Guard" },
      { key = "line_inf", nameCN = "第 40 战列团",   nameEN = "40th Line Regiment" },
      { key = "cannon_8", nameCN = "近卫炮兵",       nameEN = "Guard Artillery" },
    },
    scenarios = {
      jena_1806 = {
        id = "jena_1806",
        nameCN = "耶拿", nameEN = "Jena",
        year = "1806.10",
        entry = true,
        map = { name = "Jena", cols = 20, rows = 14, data = (function()
          local g = blankGrid(20, 14)
          fillRect(g, 12, 1, 12, 14, 1)      -- 溪流
          putTile(g, 12, 5, 2)               -- 北桥
          putTile(g, 12, 9, 2)               -- 南桥
          fillRect(g, 14, 6, 15, 7, 2)       -- 耶拿村
          putTile(g, 16, 3, 2)               -- 北侧林地农舍
          putTile(g, 9, 10, 2)
          return g
        end)() },
        briefCN = "越过溪流，击溃耶拿当面的普军主力，再向奥尔施泰特转进。",
        briefEN = "Cross the stream, break the Prussian main body at Jena, then turn toward Auerstedt.",
        story = {
          backgroundCN = "1806 年 10 月 14 日，耶拿。拿破仑误以为当面是普军主力，把大部分兵力投向这里；而真正的主力，正在奥尔施泰特与达武的一个军相遇。",
          backgroundEN = "14 October 1806, Jena. Napoleon believes the Prussian main army is before him and throws most of his force here — while the real main body meets Davout's single corps at Auerstedt.",
          situationCN = "溪流与两座桥限制推进，村庄是普军的支撑点。以近卫军正面压上，炮兵隔溪轰击，把他们从村里赶出去。",
          situationEN = "The stream and two bridges slow the advance, and the village anchors the Prussians. Press with the Guard, bombard across the water and drive them out.",
          quoteCN = "这一天，普军的旧战术在纵队与散兵面前彻底失效。",
          quoteEN = "That day, the old Prussian tactics failed utterly before columns and skirmishers.",
          quoteByCN = "战役史评",
          quoteByEN = "Campaign history",
          aftermathCN = "普军全线崩溃，耶拿与奥尔施泰特同一天获胜——普鲁士在两周内被击垮。",
          aftermathEN = "The Prussian army collapses; Jena and Auerstedt are won on the same day, and Prussia is broken within a fortnight.",
        },
        player = { funds = 440, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 13, y = 5 },
            { key = "line_inf", x = 14, y = 8 },
            { key = "militia",  x = 16, y = 6 },
            { key = "cannon_4", x = 16, y = 9 },
            { key = "cavalry",  x = 15, y = 2 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 16, y = 5 }, { key = "militia", x = 16, y = 10 } } },
          },
        },
        objectives = {
          { type = "destroy", primary = true,
            descCN = "歼灭耶拿当面普军（含第 3 回合援军）",
            descEN = "Destroy the Prussians at Jena (including the turn-3 wave)" },
          { type = "capture", primary = false, x = 14, y = 6, turns = 1, bonus = 50,
            descCN = "夺取耶拿村并驻留 1 回合",
            descEN = "Take Jena village and hold 1 turn" },
          { type = "score", gold = { turns = 6, losses = 1 }, silver = { turns = 9 } },
        },
        rules = {},
        rewards = { funds = 110 },
        next = { "auerstedt_1806" },
      },
      auerstedt_1806 = {
        id = "auerstedt_1806",
        nameCN = "奥尔施泰特", nameEN = "Auerstedt",
        year = "1806.10",
        map = { name = "Auerstedt", cols = 20, rows = 14, data = (function()
          local g = blankGrid(20, 14)
          fillRect(g, 10, 1, 10, 14, 1)      -- 溪流
          putTile(g, 10, 5, 2)               -- 桥
          fillRect(g, 12, 5, 13, 6, 2)       -- 奥尔施泰特村
          putTile(g, 15, 9, 2)               -- 风车
          putTile(g, 16, 4, 2)
          return g
        end)() },
        briefCN = "渡溪夺取奥尔施泰特村，顶住普军主力的反扑，等待主力合围。",
        briefEN = "Cross the stream, take Auerstedt and hold against the Prussian main body until the army closes in.",
        story = {
          backgroundCN = "同一天，达武元帅以一个军的兵力在奥尔施泰特撞上普军主力。他不仅没有后退，反而转入进攻——这是拿破仑战争中最惊人的以少胜多。",
          backgroundEN = "The same day, Marshal Davout's single corps runs into the Prussian main army at Auerstedt. He does not fall back — he attacks. It becomes one of the most astonishing victories of the Napoleonic wars.",
          situationCN = "溪流只有一座桥，村庄是唯一的立足点。普军会成建制压上——守住村庄，把他们的冲锋消耗在溪边。",
          situationEN = "One bridge spans the stream, and the village is the only foothold. The Prussians will come on in formed lines — hold the village and bleed their charges at the water.",
          quoteCN = "达武只用了一个军，就击溃了普军主力。",
          quoteEN = "Davout broke the Prussian main army with a single corps.",
          quoteByCN = "拿破仑，圣赫勒拿回忆录",
          quoteByEN = "Napoleon, recalling it on Saint Helena",
          aftermathCN = "普军主力溃退，与耶拿的败军汇成一股洪流；柏林在十天后陷落。",
          aftermathEN = "The Prussian main army breaks and merges with the rout from Jena; Berlin falls ten days later.",
        },
        player = { funds = 440, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 14, y = 4 },
            { key = "line_inf", x = 15, y = 8 },
            { key = "militia",  x = 12, y = 9 },
            { key = "cannon_4", x = 16, y = 6 },
            { key = "guard",    x = 16, y = 7 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 4, units = { { key = "line_inf", x = 14, y = 11 }, { key = "militia", x = 14, y = 2 } } },
          },
        },
        objectives = {
          { type = "capture", primary = true, x = 12, y = 5, turns = 1,
            descCN = "夺取奥尔施泰特村（驻留 1 回合）",
            descEN = "Take Auerstedt village (hold 1 turn)" },
          { type = "destroy", primary = false, bonus = 70,
            descCN = "击溃普军主力（含第 4 回合援军）",
            descEN = "Break the Prussian main body (including the turn-4 wave)" },
          { type = "score", gold = { turns = 6, losses = 1 }, silver = { turns = 9 } },
        },
        rules = {},
        rewards = { funds = 110 },
        next = {},
      },
    },
  },
  -- ========== 民族会战 1813（德累斯顿 / 莱比锡） ==========
  leipzig_1813 = {
    id = "leipzig_1813",
    titleCN = "民族会战 1813", titleEN = "Battle of the Nations 1813",
    year = "1813",
    introCN = "1813 年，普鲁士、俄国、奥地利与瑞典再次合围。你在德累斯顿赢下一场漂亮的胜利，却在莱比锡被三面合围——这一次，如何带着军队退过河，比赢下战场更重要。",
    introEN = "1813. Prussia, Russia, Austria and Sweden close in again. You win a fine victory at Dresden, but at Leipzig you are encircled on three sides — this time, getting the army back across the river matters more than winning the field.",
    introQuoteCN = "战场上的胜利，抵不过整个欧洲的敌意。",
    introQuoteEN = "A victory in the field cannot outweigh the hostility of all Europe.",
    introQuoteByCN = "拿破仑，1813 年，莱比锡之后",
    introQuoteByEN = "Napoleon, 1813, after Leipzig",
    general = {
      key = "heavy_cav", nameCN = "缪拉", nameEN = "Murat",
      titleCN = "骑兵军司令", titleEN = "Commander of the Cavalry",
      hp = 80, melee = 36, speed = 5, auraHeal = 4, skillHeal = 7,
      skillNameCN = "骑兵冲锋", skillNameEN = "Cavalry Charge",
    },
    carryCap = 0.25,                  -- 1813 战役补给紧张
    order = { "dresden_1813", "leipzig_1813" },
    startRoster = {
      { key = "guard",     nameCN = "老近卫军",   nameEN = "Old Guard" },
      { key = "line_inf",  nameCN = "第 13 战列团", nameEN = "13th Line Regiment" },
      { key = "cannon_12", nameCN = "帝国炮兵连", nameEN = "Imperial Battery" },
    },
    scenarios = {
      dresden_1813 = {
        id = "dresden_1813",
        nameCN = "德累斯顿", nameEN = "Dresden",
        year = "1813.8",
        entry = true,
        map = { name = "Dresden", cols = 24, rows = 16, data = (function()
          local g = blankGrid(24, 16)
          fillRect(g, 7, 1, 7, 16, 1)        -- 易北河
          putTile(g, 7, 8, 2)                -- 桥
          fillRect(g, 16, 6, 18, 9, 2)       -- 城郊建筑群
          putTile(g, 20, 4, 2)
          putTile(g, 11, 12, 2)
          return g
        end)() },
        briefCN = "守住易北河桥头，击退联军对德累斯顿的进攻。",
        briefEN = "Hold the Elbe bridgehead and beat back the allied assault on Dresden.",
        story = {
          backgroundCN = "1813 年 8 月，德累斯顿。联军以为你兵力不足，冒雨发起进攻；而你已在城内集中了足以反击的力量。",
          backgroundEN = "August 1813, Dresden. The allies believe you are weak and attack through the rain — while you have gathered enough force inside the city to strike back.",
          situationCN = "易北河与唯一石桥是你的生命线，城郊建筑是联军的攻击轴线。先守住桥头，再以近卫军反击。",
          situationEN = "The Elbe and its single bridge are your lifeline; the suburban buildings are the allied axis of attack. Hold the bridgehead first, then counterattack with the Guard.",
          quoteCN = "我在德累斯顿赢了一场，却输掉了整场战役。",
          quoteEN = "I won a battle at Dresden, and lost the campaign.",
          quoteByCN = "拿破仑，论 1813 年战局",
          quoteByEN = "Napoleon, on the campaign of 1813",
          aftermathCN = "联军攻城失败，但撤退时被追击损失惨重——胜利的果实很快被抵消。",
          aftermathEN = "The allied assault fails, but the retreat costs heavily — the fruits of victory are soon erased.",
        },
        player = { funds = 480, coreLimit = 5, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 14, y = 6 },
            { key = "line_inf", x = 15, y = 10 },
            { key = "militia",  x = 18, y = 8 },
            { key = "cannon_8", x = 19, y = 5 },
            { key = "cavalry",  x = 20, y = 11 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 20, y = 4 }, { key = "militia", x = 20, y = 13 } } },
          },
        },
        objectives = {
          { type = "destroy", primary = true,
            descCN = "击溃攻城联军（含第 3 回合援军）",
            descEN = "Destroy the assaulting allies (including the turn-3 wave)" },
          { type = "capture", primary = false, x = 17, y = 7, turns = 1, bonus = 60,
            descCN = "夺取城郊建筑群并驻留 1 回合",
            descEN = "Take the suburban buildings and hold 1 turn" },
          { type = "score", gold = { turns = 7, losses = 1 }, silver = { turns = 10 } },
        },
        rules = {},
        rewards = { funds = 120 },
        next = { "leipzig_1813" },
      },
      leipzig_1813 = {
        id = "leipzig_1813",
        nameCN = "莱比锡", nameEN = "Leipzig",
        year = "1813.10",
        map = { name = "Leipzig", cols = 32, rows = 20, data = (function()
          local g = blankGrid(32, 20)
          fillRect(g, 8, 2, 8, 18, 1)        -- 埃尔斯特河
          putTile(g, 8, 6, 2)                -- 北桥
          putTile(g, 8, 14, 2)               -- 南桥
          fillRect(g, 14, 8, 18, 12, 2)      -- 莱比锡城区
          putTile(g, 22, 6, 2)               -- 东侧村庄
          putTile(g, 12, 4, 2)
          putTile(g, 12, 16, 2)
          return g
        end)() },
        briefCN = "坚守莱比锡城区至第 9 回合，掩护大军经桥退过埃尔斯特河。",
        briefEN = "Hold the city of Leipzig through turn 9 to cover the army's retreat across the Elster.",
        story = {
          backgroundCN = "1813 年 10 月，莱比锡。联军三面包围，法军背靠埃尔斯特河作战；唯一的退路，是城后那两座桥。",
          backgroundEN = "October 1813, Leipzig. The allies close in on three sides while the French fight with the Elster at their backs; the only way out is the two bridges behind the city.",
          situationCN = "城区是防线核心，桥梁是生命线。联军将连续投入兵力——守住城区，撑到撤退命令下达。",
          situationEN = "The city is the core of the line and the bridges are your lifeline. The allies will feed in wave after wave — hold the city until the order to withdraw.",
          quoteCN = "桥被提前炸断，后队成了俘虏——这是我一生最沉重的损失之一。",
          quoteEN = "The bridge was blown too early and the rear guard was taken — one of the heaviest losses of my life.",
          quoteByCN = "拿破仑，论莱比锡撤退",
          quoteByEN = "Napoleon, on the retreat from Leipzig",
          aftermathCN = "大军退过河，但后卫被截断；帝国在德意志的统治就此终结。",
          aftermathEN = "The army gets across, but the rear guard is cut off; imperial rule in Germany ends.",
        },
        player = { funds = 500, coreLimit = 5, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 20, y = 6 },
            { key = "line_inf", x = 22, y = 10 },
            { key = "militia",  x = 24, y = 12 },
            { key = "cannon_8", x = 23, y = 4 },
            { key = "cavalry",  x = 26, y = 8 },
            { key = "guard",    x = 25, y = 15 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 3, units = { { key = "line_inf", x = 28, y = 4 }, { key = "militia", x = 28, y = 16 } } },
            { turn = 6, units = { { key = "cavalry", x = 28, y = 10 } } },
          },
        },
        objectives = {
          { type = "survive", primary = true, turns = 9,
            descCN = "坚守莱比锡至第 9 回合（掩护撤退）",
            descEN = "Hold Leipzig through turn 9 (cover the retreat)" },
          { type = "destroy", primary = false, bonus = 90,
            descCN = "击溃联军全部部队（含两波援军）",
            descEN = "Destroy all allied troops (including both waves)" },
          { type = "score", gold = { turns = 10, losses = 2 }, silver = { turns = 13 } },
        },
        rules = {},
        rewards = { funds = 130 },
        next = {},
      },
    },
  },
  -- ========== 法兰西保卫战 1814（六日战役） ==========
  france_1814 = {
    id = "france_1814",
    titleCN = "法兰西保卫战 1814", titleEN = "Defence of France 1814",
    year = "1814",
    introCN = "1814 年，联军已经踏上法国土地，巴黎在望。你手里只有几万新兵与老兵混编的部队，却要在几天里连续奔袭、各个击破——这是你最后的军事才华。",
    introEN = "1814. The allies are on French soil with Paris in sight. You have only a few tens of thousands of half-trained men — and must march, strike and re-strike within days. It is your last display of military genius.",
    introQuoteCN = "我已经没有兵了，但我还能打。",
    introQuoteEN = "I have no army left, but I can still fight.",
    introQuoteByCN = "拿破仑，1814 年，法国战役",
    introQuoteByEN = "Napoleon, 1814, the campaign of France",
    general = {
      key = "guard", nameCN = "内伊", nameEN = "Ney",
      titleCN = "近卫军元帅", titleEN = "Marshal, the Guard",
      hp = 75, melee = 32, speed = 4, auraHeal = 5, skillHeal = 8,
      skillNameCN = "勇者中的勇者", skillNameEN = "Bravest of the Brave",
    },
    carryCap = 0.25,
    order = { "six_days_1814" },
    startRoster = {
      { key = "guard",    nameCN = "老近卫军",     nameEN = "Old Guard" },
      { key = "militia",  nameCN = "国民自卫军",   nameEN = "National Guard" },
      { key = "cannon_4", nameCN = "第三炮兵连",   nameEN = "3rd Battery" },
    },
    scenarios = {
      six_days_1814 = {
        id = "six_days_1814",
        nameCN = "六日战役", nameEN = "Six Days' Campaign",
        year = "1814.2",
        entry = true,
        map = { name = "Six Days", cols = 20, rows = 14, data = (function()
          local g = blankGrid(20, 14)
          fillRect(g, 6, 1, 6, 14, 1)        -- 西侧溪流
          fillRect(g, 14, 1, 14, 14, 1)      -- 东侧溪流
          putTile(g, 6, 5, 2)
          putTile(g, 6, 9, 2)
          putTile(g, 14, 7, 2)
          fillRect(g, 9, 6, 10, 7, 2)        -- 中央村庄
          putTile(g, 12, 3, 2)
          return g
        end)() },
        briefCN = "夺取中央村庄，击溃分割行动的联军纵队，逐部击破。",
        briefEN = "Take the central village, then defeat the allied columns one by one in detail.",
        story = {
          backgroundCN = "1814 年 2 月，尚波贝尔与蒙米拉伊之间。联军分兵推进，布吕歇尔与施瓦岑贝格之间出现了空隙——你决定用连续奔袭把它撕开。",
          backgroundEN = "February 1814, between Champaubert and Montmirail. The allies advance on separate roads, and a gap opens between Blücher and Schwarzenberg — you strike into it with relentless marching.",
          situationCN = "两条溪流把战场切成三段，中央村庄是联接点。集中兵力先打一路，再回身打另一路——别让他们合拢。",
          situationEN = "Two streams cut the field into three, and the central village links them. Concentrate on one column, then turn on the other — never let them join.",
          quoteCN = "六天里我打了四仗，用一支残破的军队。",
          quoteEN = "In six days I fought four battles with a broken army.",
          quoteByCN = "拿破仑，论六日战役",
          quoteByEN = "Napoleon, on the Six Days",
          aftermathCN = "六日四捷，联军被迫后退——但兵力悬殊，巴黎最终还是陷落了。",
          aftermathEN = "Four victories in six days force the allies back — but numbers tell, and Paris falls in the end.",
        },
        player = { funds = 400, coreLimit = 4, deployZone = { 1, 4 } },
        enemy = {
          units = {
            { key = "line_inf", x = 12, y = 5 },
            { key = "militia",  x = 13, y = 8 },
            { key = "line_inf", x = 15, y = 6 },
            { key = "cannon_4", x = 15, y = 10 },
            { key = "cavalry",  x = 12, y = 11 },
          },
          ai = "defensive",
          reinforcements = {
            { turn = 2, units = { { key = "line_inf", x = 16, y = 3 }, { key = "militia", x = 16, y = 12 } } },
            { turn = 4, units = { { key = "cavalry", x = 16, y = 7 } } },
          },
        },
        objectives = {
          { type = "destroy", primary = true,
            descCN = "击溃联军纵队（含两波援军）",
            descEN = "Destroy the allied columns (including both waves)" },
          { type = "hold", primary = false, x = 9, y = 6, turns = 5, bonus = 60,
            descCN = "控制中央村庄至第 5 回合",
            descEN = "Control the central village through turn 5" },
          { type = "score", gold = { turns = 8, losses = 1 }, silver = { turns = 11 } },
        },
        rules = {},
        rewards = { funds = 110 },
        next = {},
      },
    },
  },
}

-- ========== P3：战役注册表（内置三章 + 模组 campaign 字段） ==========
-- 模组战役数据来自 ModLoader:getCampaignList()（扫描 mods/ 与 campaigns/ 目录，见 MODDING_GUIDE）
-- 规则：内置章节优先；id 冲突先注册者优先（冲突只写入模组警告，不中断加载）
Campaign._modCampaigns = nil       -- 规范化后的模组战役缓存
Campaign._modCampaignsGen = nil    -- 缓存对应的 ModLoader 加载代次

-- 目标类型白名单（未知类型或不完整定义会让关卡无法判定胜负 → 剔除该条）
local OBJ_TYPES = { destroy = true, capture = true, hold = true, survive = true, score = true }

-- 规范化单个模组战役：缺字段回退、坏数据返回 nil + 原因（不改动模组原始表）
-- 返回：战役表 / 错误原因 / 提示列表（被剔除的关卡与无效目标，写入模组警告）
local function normalizeCampaign(raw, file)
  if type(raw) ~= "table" then return nil, "campaign 不是表" end
  local id = raw.id
  if type(id) ~= "string" or id == "" then return nil, "缺少 string id" end
  if type(raw.scenarios) ~= "table" then return nil, "缺少 scenarios 表" end

  -- 关卡：逐关浅拷贝 + 字段回退（名称 / 年份 / player / enemy / next / objectives）
  local scens, keys, notes = {}, {}, {}
  for sid, def in pairs(raw.scenarios) do
    if type(sid) == "string" and type(def) == "table" then
      local s = {}
      for k, v in pairs(def) do s[k] = v end
      s.id = sid
      s.nameCN = s.nameCN or s.nameEN or sid
      s.nameEN = s.nameEN or s.nameCN or sid
      s.year = tostring(s.year or "")
      s.player = s.player or {}
      s.enemy = s.enemy or {}
      s.next = s.next or {}
      s.objectives = s.objectives or {}
      -- 目标过滤：未知类型、capture/hold 缺 x/y、survive 缺 turns 的条目剔除
      local objs, bad = {}, 0
      for _, o in ipairs(s.objectives) do
        if type(o) ~= "table" or not OBJ_TYPES[o.type] then
          bad = bad + 1
        elseif (o.type == "capture" or o.type == "hold")
            and (type(o.x) ~= "number" or type(o.y) ~= "number") then
          bad = bad + 1
        elseif o.type == "survive" and type(o.turns) ~= "number" then
          bad = bad + 1
        else
          objs[#objs + 1] = o
        end
      end
      s.objectives = objs
      local judges = 0
      for _, o in ipairs(objs) do if o.type ~= "score" then judges = judges + 1 end end
      if judges == 0 then
        notes[#notes + 1] = "关卡 " .. sid .. " 无有效目标，已忽略"   -- 不可通关：不装载
      else
        if bad > 0 then
          notes[#notes + 1] = "关卡 " .. sid .. " 剔除 " .. bad .. " 条无效目标"
        end
        scens[sid] = s
        keys[#keys + 1] = sid
      end
    end
  end
  if #keys == 0 then return nil, "scenarios 无有效关卡" end
  table.sort(keys)                              -- pairs 无序：排序保证推导顺序稳定

  -- 关卡顺序：优先用声明的 order（过滤无效项），否则由 entry + next 图推导（孤立关卡按 key 序补入）
  local order, visited = {}, {}
  local function push(sid)
    if visited[sid] or not scens[sid] then return end
    visited[sid] = true
    order[#order + 1] = sid
    for _, nid in ipairs(scens[sid].next) do push(nid) end
  end
  if type(raw.order) == "table" and #raw.order > 0 then
    for _, sid in ipairs(raw.order) do push(sid) end
  end
  local entryFound = false
  for _, sid in ipairs(keys) do
    if scens[sid].entry then entryFound = true; push(sid) end
  end
  if not entryFound and not order[1] then push(keys[1]) end
  for _, sid in ipairs(keys) do push(sid) end

  local c = {}
  for k, v in pairs(raw) do c[k] = v end
  c.id = id
  c.scenarios = scens
  c.order = order
  c.titleCN = c.titleCN or c.titleEN or id
  c.titleEN = c.titleEN or c.titleCN or id
  c.year = tostring(c.year or "")
  c._source = file                              -- 所属模组文件（字符串 map 引用其 maps 表，见 scenario.lua）
  c._mod = true
  return c, nil, notes
end

-- 模组战役列表（内置三章不在其中；按 ModLoader 加载代次缓存，热重载后自动重建）
function Campaign.modCampaigns()
  local gen = ModLoader.loadGen or 0
  if Campaign._modCampaigns and Campaign._modCampaignsGen == gen then
    return Campaign._modCampaigns
  end
  local out, seen = {}, {}
  for id in pairs(Campaign.builtin) do seen[id] = true end
  local function warnMod(m, msg)
    m.warnings = m.warnings or {}
    table.insert(m.warnings, msg)
  end
  for _, e in ipairs(ModLoader:getCampaignList()) do
    local c, err, notes = normalizeCampaign(e.campaign, e.mod.file)
    if not c then
      warnMod(e.mod, "战役数据无效，已忽略: " .. tostring(err))
    else
      for _, n in ipairs(notes or {}) do warnMod(e.mod, n) end
      if seen[c.id] then
        warnMod(e.mod, "战役 id 冲突（内置或先注册者优先），已忽略: " .. c.id)
      else
        seen[c.id] = true
        out[#out + 1] = c
      end
    end
  end
  Campaign._modCampaigns = out
  Campaign._modCampaignsGen = gen
  return out
end

-- ========== 战役进度与核心单位名册（state） ==========

Campaign.state = nil   -- { id, completed, current, funds, roster = { {key, exp, hp, reserve, nameCN, nameEN} } }

-- 战役 id → 数据：内置三章优先（模组战役不得覆盖内置章节 id）
function Campaign.campaignOf(id)
  if type(id) ~= "string" or id == "" then return nil end
  if Campaign.builtin[id] then return Campaign.builtin[id] end
  for _, c in ipairs(Campaign.modCampaigns()) do
    if c.id == id then return c end
  end
  return nil
end
local campaignOf = Campaign.campaignOf   -- 模块内沿用短名（既有调用点不变）

-- 初始核心单位（满血、0 经验、未待命）
local function initialRoster(c)
  local roster = {}
  for _, s in ipairs(c.startRoster or {}) do
    if UnitDefs[s.key] then
      roster[#roster + 1] = {
        key = s.key, exp = 0, hp = nil, reserve = false,
        nameCN = s.nameCN, nameEN = s.nameEN,
      }
    end
  end
  return roster
end

-- 核心单位显示名（自定义名优先，回退单位名）
function Campaign.rosterName(entry)
  local def = UnitDefs[entry.key]
  local custom = config.useChinese and entry.nameCN or entry.nameEN
  local base = def and (config.useChinese and def.nameCN or def.nameEN) or entry.key
  return custom and custom ~= "" and custom or base
end

function Campaign.roster()
  return Campaign.state and Campaign.state.roster or {}
end

-- 携带上限内的可出击核心单位（非待命，按经验从高到低）
function Campaign.deployRoster(limit)
  local list = {}
  for i, entry in ipairs(Campaign.roster()) do
    if not entry.reserve then list[#list + 1] = { index = i, entry = entry } end
  end
  table.sort(list, function(a, b) return (a.entry.exp or 0) > (b.entry.exp or 0) end)
  while limit and #list > limit do table.remove(list) end
  return list
end

-- 待命开关（reserve = true 为待命；改为携带时受当前关卡携带上限约束）
function Campaign.setReserve(index, reserve)
  local entry = Campaign.roster()[index]
  if not entry then return false end
  if not reserve then
    local limit = 4
    local st = Campaign.state
    local c = st and campaignOf(st.id)
    local scen = c and st.current and c.scenarios[st.current]
    if scen and scen.player and scen.player.coreLimit then limit = scen.player.coreLimit end
    local carried = 0
    for _, e in ipairs(Campaign.roster()) do
      if not e.reserve then carried = carried + 1 end
    end
    if carried >= limit then return false end
  end
  entry.reserve = reserve
  return true
end

-- 补充花费：缺失 HP × 单位基础成本的 2%（向上取整，至少 1）
function Campaign.refitCost(entry)
  local def = UnitDefs[entry.key]
  local maxHp = Campaign.maxHpOf(entry)
  local hp = entry.hp or maxHp
  local missing = math.max(0, maxHp - hp)
  local cost = math.ceil(missing * (def and def.cost or 20) * 0.02)
  return missing > 0 and math.max(1, cost) or 0
end

-- 补充（花费军费补满 HP）
function Campaign.refit(index)
  local st = Campaign.state
  local entry = st and st.roster and st.roster[index]
  if not entry then return false, "none" end
  local cost = Campaign.refitCost(entry)
  if cost <= 0 then return false, "full" end
  if (st.funds or 0) < cost then return false, "funds" end
  st.funds = st.funds - cost
  entry.hp = Campaign.maxHpOf(entry)
  Campaign.save()
  return true, cost
end

-- ========== 转正（P2：募兵转核心，费用 = 单位成本 50%） ==========

-- 战后待转正列表（首通结算时写入：幸存的募兵）
function Campaign.promotions()
  return Campaign.state and Campaign.state.promotions or {}
end

function Campaign.promotionCost(p)
  local def = UnitDefs[p.key]
  return math.max(1, math.ceil((def and def.cost or 20) * 0.5))
end

-- 转正：扣军费并把该募兵加入核心名册（保留当前 HP，经验从 0 起）
function Campaign.promote(index)
  local st = Campaign.state
  local list = Campaign.promotions()
  local p = list[index]
  if not p then return false, "none" end
  local cost = Campaign.promotionCost(p)
  if (st.funds or 0) < cost then return false, "funds" end
  local entry = { key = p.key, exp = 0, hp = p.hp, reserve = false }
  local maxHp = Campaign.maxHpOf(entry)
  entry.hp = math.max(1, math.min(maxHp, entry.hp or maxHp))
  table.insert(st.roster, entry)
  st.funds = st.funds - cost
  table.remove(list, index)
  Campaign.save()
  return true, cost
end

-- 新建进度
function Campaign.new(id)
  local c = campaignOf(id)
  if not c then return nil end
  Campaign.invalidateListCache()
  Campaign.state = {
    id = id, completed = {}, current = c.order[1], funds = 0,
    roster = initialRoster(c), ranks = {}, promotions = {},
    introSeen = false,             -- 章节序章是否已看过（首次进入时展示）
    chapterReward = false,         -- 章节通关奖励是否已领取（一次性）
  }
  return Campaign.state
end

-- 战役列表（供战役选择界面）：内置三章 + 模组战役，逐章读取各自存档显示独立进度
-- （选择页每帧调用 → 结果缓存；存档写入 / 进入战役 / 模组重载（loadGen 变化）时失效重建）
Campaign._listCache = nil
Campaign._listCacheGen = nil

function Campaign.invalidateListCache()
  Campaign._listCache = nil
  Campaign._listCacheGen = nil
end

-- 内置章节展示顺序（P3 起模组战役追加在其后）
Campaign.builtinOrder = { "italy_1796", "egypt_1798", "marengo_1800",
                          "empire_1805", "prussia_1806", "leipzig_1813",
                          "russia_1812", "france_1814", "hundred_days_1815" }

function Campaign.list()
  local gen = ModLoader.loadGen or 0
  if Campaign._listCache and Campaign._listCacheGen == gen then return Campaign._listCache end
  local out = {}
  local function push(c)
    local total = #c.order
    local done = 0
    local peek = (Campaign.state and Campaign.state.id == c.id) and Campaign.state or Campaign.loadSave(c.id)
    if peek then
      for _, sid in ipairs(c.order) do
        if peek.completed and peek.completed[sid] then done = done + 1 end
      end
    end
    out[#out + 1] = { id = c.id, titleCN = c.titleCN, titleEN = c.titleEN, year = c.year,
      total = total, done = done, mod = c._source or nil }
  end
  for _, id in ipairs(Campaign.builtinOrder) do
    local c = Campaign.builtin[id]
    if c then push(c) end
  end
  for _, c in ipairs(Campaign.modCampaigns()) do push(c) end
  Campaign._listCache = out
  Campaign._listCacheGen = gen
  return out
end

-- 读取战役存档（返回 state 或 nil）
-- id 缺省 = 当前战役；兼容 P0 旧存档：
--   ① 旧档（单文件 campaign_save.txt）仅当目标战役为意大利章时回退读取；
--   ② 无 roster 行时按战役初始名册补齐
function Campaign.loadSave(id)
  local target = id or (Campaign.state and Campaign.state.id) or "italy_1796"
  local ok, data = pcall(love.filesystem.read, Campaign.saveFileFor(target))
  if not ok or type(data) ~= "string" or not data:match("^NAPWAR_CAMPAIGN") then
    if target == "italy_1796" then
      ok, data = pcall(love.filesystem.read, Campaign.SAVE_FILE)   -- 旧版单战役存档（迁移读取）
    end
  end
  if not ok or type(data) ~= "string" or not data:match("^NAPWAR_CAMPAIGN") then return nil end
  local meta = {}
  for line in data:gmatch("[^\n]+") do
    local k, v = line:match("^(.-)=(.*)$")
    if k then meta[k] = v end
  end
  local c = campaignOf(meta.campaign or "")
  if not c or c.id ~= target then return nil end
  local state = { id = c.id, completed = {}, current = nil, funds = tonumber(meta.funds) or 0 }
  -- 序章标记：旧存档无此字段时，有进度即视为已看过（避免老玩家反复看序章）
  state.introSeen = meta.introSeen == "1"
  state.chapterReward = meta.chapterReward == "1"
  for entry in (meta.completed or ""):gmatch("[^,]+") do
    if c.scenarios[entry] then state.completed[entry] = true end
  end
  if next(state.completed) ~= nil then state.introSeen = true end
  if meta.current and c.scenarios[meta.current] then
    state.current = meta.current
  elseif meta.current == "" or meta.current == nil then
    -- 战役完成（无后续关卡）或旧格式：按顺序推导
    state.current = nil
    for _, sid in ipairs(c.order) do
      if not state.completed[sid] then state.current = sid; break end
    end
  end

  -- 核心单位名册（key,level,exp,hp,maxHp,name，`|` 分隔；level/maxHp 按经验重算保证一致）
  state.roster = {}
  if meta.roster and meta.roster ~= "" then
    for item in meta.roster:gmatch("[^|]+") do
      local key, _level, exp, hp, _maxHp, name = item:match("^([^,]+),([^,]*),([^,]*),([^,]*),([^,]*),(.*)$")
      local def = key and UnitDefs[key]
      if def then
        local entry = {
          key = key, exp = tonumber(exp) or 0,
          hp = tonumber(hp), reserve = false,
          nameCN = name ~= "" and name or nil, nameEN = name ~= "" and name or nil,
        }
        local maxHp = Campaign.maxHpOf(entry)
        if entry.hp then entry.hp = math.max(1, math.min(maxHp, entry.hp)) end
        state.roster[#state.roster + 1] = entry
      end
    end
  else
    state.roster = initialRoster(c)
  end

  -- 最佳评级（scenId:gold|silver|bronze）
  state.ranks = {}
  for item in (meta.ranks or ""):gmatch("[^,]+") do
    local sid, rank = item:match("^(.-):(.+)$")
    if sid and c.scenarios[sid] and Campaign.RANK_ORDER[rank] then
      state.ranks[sid] = rank
    end
  end

  -- 待转正募兵（key,hp|key,hp）
  state.promotions = {}
  for item in (meta.promotions or ""):gmatch("[^|]+") do
    local key, hp = item:match("^([^,]+),([^,]*)$")
    if key and UnitDefs[key] then
      state.promotions[#state.promotions + 1] = { key = key, hp = tonumber(hp) }
    end
  end
  return state
end

-- 写入战役存档（进度 + 名册 + 最佳评级 + 待转正）
function Campaign.save()
  local st = Campaign.state
  if not st then return false end
  local c = campaignOf(st.id)
  if not c then return false end
  local completed = {}
  for _, sid in ipairs(c.order) do
    if st.completed[sid] then completed[#completed + 1] = sid end
  end
  local rosterItems = {}
  for _, e in ipairs(st.roster or {}) do
    if UnitDefs[e.key] then
      local maxHp = Campaign.maxHpOf(e)
      local name = (config.useChinese and e.nameCN or e.nameEN) or (e.nameCN or e.nameEN) or ""
      name = tostring(name):gsub("[,|]", " ")     -- 名册字段分隔符不可出现于名称
      rosterItems[#rosterItems + 1] = table.concat({
        e.key,
        tostring(Campaign.levelIndex(e.exp)),
        tostring(math.max(0, math.floor(e.exp or 0))),
        tostring(math.max(1, math.min(maxHp, e.hp or maxHp))),
        tostring(maxHp),
        name,
      }, ",")
    end
  end
  local lines = {
    "NAPWAR_CAMPAIGN v1",
    "timestamp=" .. os.date("%Y-%m-%d %H:%M:%S"),
    "campaign=" .. st.id,
    "completed=" .. table.concat(completed, ","),
    "current=" .. tostring(st.current or ""),
    "funds=" .. tostring(math.max(0, math.floor(st.funds or 0))),
    "roster=" .. table.concat(rosterItems, "|"),
    "introSeen=" .. (st.introSeen and "1" or "0"),
    "chapterReward=" .. (st.chapterReward and "1" or "0"),
  }
  -- 最佳评级（按战役顺序输出，稳定可读）
  local rankItems = {}
  for _, sid in ipairs(c.order) do
    if st.ranks and st.ranks[sid] then rankItems[#rankItems + 1] = sid .. ":" .. st.ranks[sid] end
  end
  lines[#lines + 1] = "ranks=" .. table.concat(rankItems, ",")
  -- 待转正募兵
  local promoItems = {}
  for _, p in ipairs(st.promotions or {}) do
    if UnitDefs[p.key] then
      promoItems[#promoItems + 1] = p.key .. "," .. tostring(math.max(1, math.floor(p.hp or 1)))
    end
  end
  lines[#lines + 1] = "promotions=" .. table.concat(promoItems, "|")
  -- 多战役：写入本战役独立存档（互不覆盖；旧版单文件不再写入）
  Campaign.invalidateListCache()
  return pcall(love.filesystem.write, Campaign.saveFileFor(st.id), table.concat(lines, "\n"))
end

-- 进入战役：优先读本战役存档恢复进度，否则新建
function Campaign.enter(id)
  local saved = Campaign.loadSave(id)
  if saved and saved.id == id then
    Campaign.state = saved
  else
    Campaign.new(id)
  end
  Campaign.invalidateListCache()
  return Campaign.state
end

-- 重新开始（清进度并保存）
function Campaign.restart(id)
  Campaign.new(id)
  Campaign.save()
  Campaign.invalidateListCache()
  return Campaign.state
end

-- 关卡状态："done" / "current" / "locked"
function Campaign.status(scenId)
  local st = Campaign.state
  if not st then return "locked" end
  if st.completed[scenId] then return "done" end
  if st.current == scenId then return "current" end
  return "locked"
end

-- 战役是否全部完成
function Campaign.isComplete()
  local st = Campaign.state
  if not st then return false end
  local c = campaignOf(st.id)
  if not c then return false end
  for _, sid in ipairs(c.order) do
    if not st.completed[sid] then return false end
  end
  return true
end

-- 本关可用军费 = 关卡拨款 + 结余结转（封顶：关卡拨款的 carryCap 比例）
function Campaign.fundsFor(scen)
  local st = Campaign.state
  local base = (scen.player and scen.player.funds) or 300
  if not st then return base end
  local c = campaignOf(st.id)
  local cap = math.floor(base * ((c and c.carryCap) or 0.5))
  return base + math.min(st.funds or 0, cap)
end

-- 战后结算（P2：评级 / 首通奖励与养成 / 重打仅刷评级）
--   result: Objective.summary 的返回值（含 lines）
--   leftover: 战斗内未花费军费（game.funds[1]）
--   game: 战役对局（用于回写核心单位 HP / 击杀归因 / 阵亡；战败时不写名册，保证无损重打）
function Campaign.finishScenario(scenId, result, leftover, game)
  local st = Campaign.state
  if not st then return nil end
  local c = campaignOf(st.id)
  local scen = c and c.scenarios[scenId]
  if not scen then return nil end
  local win = result and result.win or false
  local firstClear = not st.completed[scenId]
  -- 战后历史结果（结算页展示；纯文案，缺字段则结算页不显示该行）
  if result and scen.story then
    result.aftermathCN = scen.story.aftermathCN
    result.aftermathEN = scen.story.aftermathEN
  end

  local reward, bonus, expBonus, rank = 0, 0, 0, nil
  if win then
    -- 评级（首通与重打都会评估，只保留更好的一档）
    st.ranks = st.ranks or {}
    local prevBest = st.ranks[scenId]
    local newRank = Campaign.evaluateRank(scen, result, game)
    local improved = Campaign.rankBetter(newRank, prevBest)
    if improved then st.ranks[scenId] = newRank end
    rank = st.ranks[scenId]
    result.rank = rank                 -- 当前最佳评级
    result.runRank = newRank           -- 本次战斗评级
    result.newRank = improved          -- 是否刷新最佳
    result.firstClear = firstClear
    result.replay = not firstClear
  end

  if win and firstClear then
    local mult = Campaign.RANK_MULTIPLIER[rank] or 1.0
    reward = math.floor(((scen.rewards and scen.rewards.funds) or 0) * mult)
    for _, line in ipairs((result and result.lines) or {}) do
      if line.done and not line.primary then
        bonus = bonus + (line.bonus or 0)
        expBonus = expBonus + 20          -- 奖励目标：全体幸存核心单位 +20 经验
      end
    end
    st.funds = math.max(0, math.floor(leftover or 0)) + reward + bonus
  elseif win then
    -- 重打：不快进养成（军费 / 经验 / 伤情均不变化），仅刷新评级与转正机会
    result.fundsAfter = nil
  else
    st.funds = math.max(0, math.floor(leftover or 0))
  end

  -- 名册养成：仅首通胜利结算（存活 +30 / 击杀 +20 / 奖励目标 +20；阵亡永久移除）
  result.roster = { entries = {}, fallen = {} }
  if win and firstClear and game then
    local stats = game.campaignStats or {}
    local kills = stats.kills or {}
    local dead = stats.coreDead or {}
    local survivors = {}
    for _, u in ipairs(game.units or {}) do
      if u.coreIdx and not dead[u.coreIdx] then survivors[#survivors + 1] = u end
    end
    for _, u in ipairs(survivors) do
      local entry = st.roster[u.coreIdx]
      if entry then
        local gain = 30 + 20 * (kills[u.coreIdx] or 0) + expBonus   -- 存活 +30 / 击杀 +20 / 奖励目标 +20
        local before = Campaign.levelIndex(entry.exp)
        entry.exp = (entry.exp or 0) + gain
        entry.hp = math.max(1, math.min(Campaign.maxHpOf(entry), u.hp))
        local after = Campaign.levelIndex(entry.exp)
        result.roster.entries[#result.roster.entries + 1] = {
          name = Campaign.rosterName(entry), key = entry.key,
          gain = gain,
          kills = kills[u.coreIdx] or 0,
          exp = entry.exp,
          levelUp = after > before and Campaign.LEVELS[after] or nil,
        }
      end
    end
    -- 阵亡核心单位：永久损失（结算前先取出名字）
    local fallen = {}
    for idx in pairs(dead) do
      local entry = st.roster[idx]
      if entry then
        fallen[#fallen + 1] = { index = idx, name = Campaign.rosterName(entry) }
      end
    end
    table.sort(fallen, function(a, b) return a.index > b.index end)
    for _, f in ipairs(fallen) do
      table.remove(st.roster, f.index)
      result.roster.fallen[#result.roster.fallen + 1] = { name = f.name }
    end
    -- 待转正募兵：幸存的临时部队（可花军费转为核心，见 §5.3）
    st.promotions = {}
    for _, u in ipairs(game.units or {}) do
      if u.owner == 1 and not u.coreIdx and UnitDefs[u.defKey] then
        st.promotions[#st.promotions + 1] = { key = u.defKey, hp = u.hp }
      end
    end
  end

  if win and firstClear then
    st.completed[scenId] = true
    -- 推进到第一个未完成的后续节点
    local nextId = nil
    for _, nid in ipairs(scen.next or {}) do
      if not st.completed[nid] then nextId = nid; break end
    end
    if not nextId then
      for _, sid in ipairs(c.order) do
        if not st.completed[sid] then nextId = sid; break end
      end
    end
    st.current = nextId
  end

  -- 章节通关奖励（首次全章完成时一次性发放；重打 / 非首通不再发放）
  if win and firstClear and not st.chapterReward and Campaign.isComplete() then
    local chapterBonus = 150
    st.chapterReward = true
    st.funds = math.max(0, math.floor(st.funds or 0)) + chapterBonus
    result.chapterBonus = chapterBonus
    result.fundsAfter = st.funds
  end

  Campaign.save()
  result.reward = reward
  result.bonus = bonus
  result.leftover = math.max(0, math.floor(leftover or 0))
  result.fundsAfter = result.fundsAfter or st.funds
  result.campaignDone = Campaign.isComplete()
  return result
end

return Campaign