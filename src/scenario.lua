-- src/scenario.lua : 战役关卡装载（P0）
-- 把一个战役关卡（Scenario 数据）转成一次"预设对局"：内联地图 + 敌军预设部署 + 军费 + 规则覆盖 + 目标注册
-- 复用现有对局核心（购买 → 回合 → 移动/攻击），不改动战斗公式与自由对战流程
local config = require("src.config")
local Map = require("src.map")
local Unit = require("src.unit")
local UnitDefs = require("src.unitdefs")
local ModLoader = require("src.modloader")
local Objective = require("src.objective")
local Audio = require("src.audio")

local Scenario = {}

-- 解析内联地图：支持字符串行（"0102"）或数字数组；上限与大地图一致（40x28，超出裁剪）
-- （战役后期章节使用 32x20 / 36x22 史实大地图，由战场相机整图适配 + 缩放查看）
function Scenario.buildGrid(mapDef)
  local raw = mapDef and mapDef.data
  if not raw and mapDef and mapDef.generate then
    local ok, res = pcall(mapDef.generate, tonumber(mapDef.cols) or 20, tonumber(mapDef.rows) or 14)
    if ok then raw = res end
  end
  if not raw then return nil end
  local rows = {}
  for y = 1, math.min(#raw, 28) do
    local r = raw[y]
    local nr = {}
    if type(r) == "string" then
      for x = 1, math.min(#r, 40) do nr[x] = tonumber(r:sub(x, x)) or 0 end
    else
      for x = 1, math.min(#r, 40) do nr[x] = tonumber(r[x]) or 0 end
    end
    rows[y] = nr
  end
  if #rows < 4 or #rows[1] < 4 then return nil end
  return rows
end

local function setMapDims(grid)
  config.MAP_W = #grid[1]
  config.MAP_H = #grid
  config.mapOffsetX = math.floor((800 - config.MAP_W * 40) / 2)
  config.mapOffsetY = math.floor((560 - config.MAP_H * 40) / 2)
  config:resetCamera()        -- 关卡地图尺寸变化 → 相机复位
end

local function placeUnit(game, key, owner, x, y)
  local def = UnitDefs[key]
  if not def then return nil end
  local u = Unit.new(def, owner, x, y)
  u.map = game.map
  u.defKey = key
  if Map.getTerrain(game.map, x, y) == 2 then u.isInBuilding = true end
  table.insert(game.units, u)
  return u
end

-- 老兵修正在"实例"上注入（u.maxHp / u.hp / u.melee / u.rangeDmgTable），
-- 绝不写入 unitdefs，保证自由对战与模组平衡不受影响
local function applyVeteran(u, def, entry, coreIdx)
  local Campaign = require("src.campaign")
  local lv = Campaign.levelOf(entry.exp)
  u.maxHp = def.hp + lv.hp
  u.hp = math.min(entry.hp or u.maxHp, u.maxHp)
  u.melee = def.melee + lv.melee
  if lv.ranged > 0 then
    local t = {}
    for k, v in pairs(def.rangeDmg or {}) do t[k] = v + lv.ranged end
    u.rangeDmgTable = t
  end
  u.coreIdx = coreIdx          -- 名册索引（结算回写 HP / 经验 / 阵亡用）
  u.customName = entry.nameCN or entry.nameEN
  return u
end

-- 关卡部署区判定（供购买放置与 UI 高亮使用）
function Scenario.deployZone(game)
  local cp = game.campaign
  local dz = cp and cp.scen and cp.scen.player and cp.scen.player.deployZone
  return dz
end

-- 开始（或重开）关卡
function Scenario.start(game, campaignState, scenId)
  local Campaign = require("src.campaign")
  local c = Campaign.campaignOf(campaignState and campaignState.id)
  local scen = c and c.scenarios[scenId]
  if not scen then return false end

  -- 1. 规则覆盖：备份 → 叠加关卡规则（结束恢复，绝不影响模组默认值与自由对战）
  local rulesBackup = {}
  for k, v in pairs(scen.rules or {}) do
    rulesBackup[k] = ModLoader.rules[k]
    ModLoader.rules[k] = v
  end

  -- 2. 地图（内联 data/generate 优先；模组战役字符串 map 引用所属模组的 maps 表；缺省退回经典图）
  local grid
  if type(scen.map) == "string" then
    grid = c._source and ModLoader:getMapData(c._source .. ":" .. scen.map) or nil
  else
    grid = Scenario.buildGrid(scen.map)
  end
  grid = grid or Map.generate("classic")
  setMapDims(grid)

  -- 3. 对局初始化（不调用 initGame：战役走预设装载，玩家只购买、不进入 P2 购买阶段）
  Unit.resetIds()
  local AI = require("src.ai")
  AI.reset()
  game.units = {}
  game.map = grid
  game.funds = { Campaign.fundsFor(scen), 0 }
  game.selectedUnit = nil
  game.selectedDef = nil
  game.movableTiles, game.moveCosts = {}, {}
  game.state = config.GameState.BUY_P1
  game.currentPlayer = 1
  game.turnPhase = config.TurnPhase.MOVE
  game.winner = nil
  game.moveAnimations = {}
  game.undoMove = nil
  game.hoveredTile = nil
  game.hoverPreview = nil
  game.confirmDialog = nil
  game:clearKeyboardCursor()
  game.turnNumber = 1
  game.campaignStats = { playerLosses = 0, enemyLosses = 0, kills = {}, coreDead = {} }

  -- 4. 玩家核心单位预部署（P1：跨关继承；老兵修正在实例级注入）
  local dz = (scen.player and scen.player.deployZone) or { 1, 4 }
  local function findDeployTile(allowBuilding)
    for y = 1, config.MAP_H do
      for x = dz[1], math.min(dz[2], config.MAP_W) do
        local terrain = Map.getTerrain(game.map, x, y)
        if not game:getUnitAt(x, y) and (terrain ~= 2 or allowBuilding) then
          return x, y
        end
      end
    end
  end
  for _, item in ipairs(Campaign.deployRoster(scen.player and scen.player.coreLimit)) do
    local entry = item.entry
    local def = UnitDefs[entry.key]
    if def then
      local x, y = findDeployTile(def.class == "infantry")
      if x then
        local u = placeUnit(game, entry.key, 1, x, y)
        if u then applyVeteran(u, def, entry, item.index) end
      end
    end
  end

  -- 4b. 将领：每章一位，自动部署在出生区；不占核心名额、不进入名册（阵亡不永久损失）
  game.general = nil
  local gen = c and c.general
  if gen then
    local key = (UnitDefs[gen.key] and gen.key) or "guard"
    local def = UnitDefs[key]
    local gx, gy = findDeployTile(true)
    if gx then
      local u = placeUnit(game, key, 1, gx, gy)
      if u then
        u.isGeneral = true
        u.customName = config.useChinese and (gen.nameCN or key) or (gen.nameEN or key)
        u.maxHp = gen.hp or (def.hp + 20)
        u.hp = u.maxHp
        u.melee = gen.melee or (def.melee + 5)
        u.speed = gen.speed or def.speed
        u.movePoints = u.speed
        u.generalAuraHeal = gen.auraHeal or 4
        u.generalSkillHeal = gen.skillHeal or 6
        u.generalSkillUsed = false
        u.skillNameCN = gen.skillNameCN
        u.skillNameEN = gen.skillNameEN
        u.generalTitleCN = gen.titleCN
        u.generalTitleEN = gen.titleEN
        game.general = u
      end
    end
  end

  -- 5. 敌军预设部署
  for _, e in ipairs((scen.enemy and scen.enemy.units) or {}) do
    placeUnit(game, e.key, 2, e.x, e.y)
  end

  -- 6. AI 目标感知（P1）：防守型关卡把目标格作为防守要点（自由对战无此字段，行为不变）
  game.aiFocus = nil
  local aiMode = scen.enemy and scen.enemy.ai
  if aiMode and aiMode ~= "standard" then
    local tiles = {}
    for _, o in ipairs(scen.objectives or {}) do
      if o.x and o.y then tiles[#tiles + 1] = { x = o.x, y = o.y } end
    end
    game.aiFocus = { mode = aiMode, tiles = tiles }
  end

  -- 7. 战役运行时状态 + 目标注册
  game.campaign = {
    id = campaignState.id,
    scenId = scenId,
    scen = scen,
    rulesBackup = rulesBackup,
    mapChoiceBackup = config.mapChoice,
    reinforcements = scen.enemy and scen.enemy.reinforcements or nil,
    nextReinforcement = 1,
  }
  game.objectives = nil
  game.banner = nil            -- 进入关卡：清掉上一场残留的横幅
  Objective.register(game, scen.objectives)
  -- 援军池：未指定 count 的歼灭目标须待全部波次入场后方可完成（防止清空初始敌军提前通关）
  local waves = scen.enemy and scen.enemy.reinforcements
  if waves then
    local total = 0
    for _, w in ipairs(waves) do total = total + #(w.units or {}) end
    if total > 0 then Objective.expectReinforcements(game, total) end
  end
  game.campaignResult = nil

  -- 6. 战役标志：敌军由内置 AI 指挥；玩家购买后直接进入回合阶段
  config.campaignMode = true
  config.isBotGame = true
  config:setState(config.GameState.BUY_P1)
  game.logText = string.format("%s · %s",
    config.useChinese and (scen.nameCN or scenId) or (scen.nameEN or scenId),
    config.useChinese and "战前部署：购买并放置部队" or "Deployment: buy and place your troops")
  ModLoader:runHook("onScenarioStart", game, campaignState, scen)
  Audio.play("buyDone")
  return true
end

-- 关卡结束：恢复规则覆盖 / 地图选择 / 战役标志（战斗数据保留，供结算界面展示）
function Scenario.finish(game)
  local cp = game.campaign
  if not cp then return end
  for k, v in pairs(cp.rulesBackup or {}) do
    ModLoader.rules[k] = v
  end
  if cp.mapChoiceBackup ~= nil then config.mapChoice = cp.mapChoiceBackup end
  config.campaignMode = false
  config.isBotGame = false
  game.campaign = nil
  game.objectives = nil
  game.general = nil
  game.aiFocus = nil
  ModLoader:runHook("onScenarioEnd", game, game.campaignResult)
end

-- 回合推进：敌军援军按回合表入场（一整个大回合结束时调用）
function Scenario.onRoundEnd(game)
  local cp = game.campaign
  if not cp or not cp.reinforcements then return end
  local turn = game.turnNumber or 1
  while cp.nextReinforcement <= #cp.reinforcements do
    local wave = cp.reinforcements[cp.nextReinforcement]
    if (wave.turn or 1) > turn then break end
    local placed = 0
    for _, e in ipairs(wave.units or {}) do
      if not game:getUnitAt(e.x, e.y) then
        if placeUnit(game, e.key, 2, e.x, e.y) then placed = placed + 1 end
      end
    end
    -- 通知目标系统：实际落位数计入歼灭总量，本波（含落位失败）从援军池结算
    Objective.addEnemies(game, placed, #(wave.units or {}))
    cp.nextReinforcement = cp.nextReinforcement + 1
    -- 援军抵达提示（纯展示：横幅 + 日志，便于玩家察觉战线变化）
    if placed > 0 and game.showBanner then
      game:showBanner(config.useChinese and "敌军援军抵达！" or "Enemy reinforcements arrive!", 2.0)
      game.logText = config.useChinese and "敌军援军抵达战场" or "Enemy reinforcements are on the field"
    end
  end
end

return Scenario