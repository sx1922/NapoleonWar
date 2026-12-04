-- src/objective.lua : 战役目标判定（P0：destroy / capture / hold / survive）
-- 只读棋盘 + 目标状态表；不改动战斗、移动与既有胜负逻辑（战役由 Game:checkVictory 委托到本模块）
local config = require("src.config")
local Map = require("src.map")

local Objective = {}

local function ownOn(game, x, y)
  for _, u in ipairs(game.units) do
    if u.owner == 1 and u.x == x and u.y == y then return u end
  end
  return nil
end

local function countEnemies(game)
  local n = 0
  for _, u in ipairs(game.units) do
    if u.owner == 2 then n = n + 1 end
  end
  return n
end

-- 注册目标：深拷贝定义，避免污染战役数据表；记录初始敌军数（destroy 用）
function Objective.register(game, defs)
  local list = {}
  local startEnemies = countEnemies(game)
  for _, d in ipairs(defs or {}) do
    if d.type and d.type ~= "score" then   -- score 属评分配置（P2），P0 跳过
      list[#list + 1] = {
        type = d.type,
        primary = d.primary ~= false,
        descCN = d.descCN, descEN = d.descEN,
        x = d.x, y = d.y,
        turns = d.turns or 1,
        count = d.count,
        bonus = d.bonus or 0,               -- 奖励目标完成奖金（可选）
        startEnemies = startEnemies,
        held = 0, progress = 0,
        done = false, failed = false,
        reinforcePending = 0,               -- 尚未入场的援军数（>0 时 destroy 不判完成，防提前通关）
      }
    end
  end
  game.objectives = list
  return list
end

-- 棋盘状态同步（歼灭数等；幂等，可在任意时刻调用）
function Objective.sync(game)
  local list = game.objectives
  if not list then return end
  local enemies = countEnemies(game)
  for _, o in ipairs(list) do
    if o.type == "destroy" and not o.done then
      local need = o.count or o.startEnemies
      local killed = math.max(0, o.startEnemies - enemies)
      o.progress = math.min(killed, need)
      -- 未指定 count 的"歼灭全部"须等全部援军入场后才能判完成（避免清空初始敌军即提前通关）
      if killed >= need and (o.reinforcePending or 0) <= 0 then o.done = true end
    end
  end
end

-- 援军池登记：本关将入场的敌军援军总数（仅作用于未指定 count 的 destroy 目标）
function Objective.expectReinforcements(game, total)
  for _, o in ipairs(game.objectives or {}) do
    if o.type == "destroy" and not o.count then
      o.reinforcePending = (o.reinforcePending or 0) + math.max(0, total or 0)
    end
  end
end

-- 援军入场：扩充 destroy 目标的预期总量并结算援军池
--   added = 实际落位数（落位失败不计入预期），resolved = 本波已结算数（含落位失败）
function Objective.addEnemies(game, added, resolved)
  local list = game.objectives
  if not list then return end
  added = math.max(0, added or 0)
  resolved = math.max(0, resolved or added)
  for _, o in ipairs(list) do
    if o.type == "destroy" then
      o.startEnemies = o.startEnemies + added
      if o.reinforcePending then
        o.reinforcePending = math.max(0, o.reinforcePending - resolved)
      end
      local need = o.count or o.startEnemies
      local killed = math.max(0, o.startEnemies - countEnemies(game))
      o.progress = math.min(killed, need)
      o.done = killed >= need and (o.reinforcePending or 0) <= 0
    end
  end
end

-- 回合推进（一整个大回合结束时调用一次：P2 结束回合 → 回到 P1）
function Objective.onRoundEnd(game)
  local list = game.objectives
  if not list then return end
  Objective.sync(game)
  for _, o in ipairs(list) do
    if not o.done and not o.failed then
      if o.type == "capture" then
        -- 在指定格驻留累计 N 回合（丢失当回合清零）
        if ownOn(game, o.x, o.y) then
          o.held = o.held + 1
          if o.held >= o.turns then o.done = true end
        else
          o.held = 0
        end
      elseif o.type == "hold" then
        -- 指定格在第 N 回合前始终由己方控制
        if not ownOn(game, o.x, o.y) then
          o.failed = true
        elseif (game.turnNumber or 1) >= o.turns then
          o.done = true
        end
      elseif o.type == "survive" then
        -- 存活至第 N 回合
        if (game.turnNumber or 1) >= o.turns then o.done = true end
      end
    end
  end
end

-- 目标进度文本（HUD 与结算共用）
function Objective.progressText(game, o)
  if o.type == "destroy" then
    return o.progress .. "/" .. (o.count or o.startEnemies)
  elseif o.type == "capture" then
    return o.held .. "/" .. o.turns
  elseif o.type == "hold" or o.type == "survive" then
    return (game.turnNumber or 1) .. "/" .. o.turns
  end
  return ""
end

-- 结算摘要（进入结算界面后展示；含奖励目标奖金）
function Objective.summary(game, win)
  local lines = {}
  for _, o in ipairs(game.objectives or {}) do
    lines[#lines + 1] = {
      desc = config.useChinese and (o.descCN or o.type) or (o.descEN or o.type),
      primary = o.primary,
      done = o.done,
      failed = o.failed,
      progress = Objective.progressText(game, o),
      bonus = o.bonus,
    }
  end
  return { win = win, lines = lines }
end

-- 胜负判定（战役）：1 = 胜（主目标全部完成）/ 2 = 负（主目标失败或全军覆没）
-- 返回 winner, result；未决出时返回 nil
function Objective.outcome(game)
  local list = game.objectives
  if not list then return nil end
  Objective.sync(game)

  local allPrimaryDone, anyPrimaryFailed = true, false
  for _, o in ipairs(list) do
    if o.primary then
      if o.failed then anyPrimaryFailed = true end
      if not o.done then allPrimaryDone = false end
    end
  end

  local p1 = false
  for _, u in ipairs(game.units) do
    if u.owner == 1 then p1 = true; break end
  end
  -- 全军覆没仅在"己方确实损失过单位"时判负（避免战前部署阶段 0 单位被误判）
  local hadLosses = game.campaignStats and (game.campaignStats.playerLosses or 0) > 0

  if allPrimaryDone then return 1, Objective.summary(game, true) end    -- 主目标达成
  if anyPrimaryFailed then return 2, Objective.summary(game, false) end -- 主目标失败
  if not p1 and hadLosses then return 2, Objective.summary(game, false) end
  return nil
end

-- 战斗内 HUD：主/奖励目标一行式文本
function Objective.hudLines(game)
  local out = {}
  for _, o in ipairs(game.objectives or {}) do
    local mark = o.done and "[v]" or (o.failed and "[x]" or "[ ]")
    local tag = o.primary and (config.useChinese and "主" or "M") or (config.useChinese and "奖" or "B")
    local prog = Objective.progressText(game, o)
    out[#out + 1] = {
      text = string.format("%s %s %s", mark, tag,
        (config.useChinese and (o.descCN or o.type) or (o.descEN or o.type)) ..
        (prog ~= "" and ("  " .. prog) or "")),
      done = o.done, failed = o.failed, primary = o.primary,
    }
  end
  return out
end

return Objective