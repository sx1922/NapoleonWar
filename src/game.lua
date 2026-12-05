-- src/game.lua : 核心游戏管理（现代化联机与UI适配版）
local config = require("src.config")
local Map = require("src.map")
local Unit = require("src.unit")
local UnitDefs = require("src.unitdefs")
local Combat = require("src.combat")
local Move = require("src.move")
local UI = require("src.ui")
local Input = require("src.input")
local Menu = require("src.menu")
local network = require("src.network")
local AI = require("src.ai")
local ModLoader = require("src.modloader")
local Audio = require("src.audio")
local Objective = require("src.objective")
local Campaign = require("src.campaign")
local Scenario = require("src.scenario")
local MCampaign = require("src.menu_campaign")
local Splash = require("src.splash")

local function utf8RemoveLastChar(str)
  if #str == 0 then return str end
  local i = #str
  while i > 0 do
    local b = str:byte(i)
    if b < 0x80 or b >= 0xC0 then break end
    i = i - 1
  end
  return str:sub(1, i - 1)
end

-- 过滤控制字符，保留中文等所有可见字符
local function sanitizeText(t)
  return tostring(t or ""):gsub("[%z\1-\31]", "")
end

local Game = {}

Game.state = nil
Game.currentPlayer = 1
Game.turnPhase = config.TurnPhase.MOVE
Game.funds = {0, 0}
Game.units = {}
Game.selectedUnit = nil
Game.selectedDef = nil
Game.map = nil
Game.logText = ""
Game.movableTiles = {}
Game.moveCosts = {}
Game.winner = nil
Game.moveAnimations = {}
Game.undoMove = nil      -- 可撤销的移动 { unitId, x, y, mp, inBuilding }
Game.hoveredTile = nil   -- 鼠标悬停格子 { x, y }
Game.hoverPreview = nil  -- 悬停攻击预览 { x, y, dmg, counter, ranged, lethal }
Game.confirmDialog = nil -- 模态确认框 { kind, title, lines, onConfirm }
Game.cursor = nil        -- 键盘光标 { x, y }（键盘操作模式下显示）
Game.keyboardMode = false -- 键盘操作模式（鼠标一移动即退出）
Game.cursorKeyRepeat = { dir = nil, t = 0, repeating = false } -- 方向键长按连发状态
Game.turnNumber = 1      -- 大回合数（P1 每开始一次 +1；战役目标判定用）
Game.campaign = nil      -- 战役关卡运行时 { id, scenId, scen, rulesBackup, ... }
Game.objectives = nil    -- 战役目标列表（存在即为战役对局，胜负由目标系统判定）
Game.campaignResult = nil -- 战役结算摘要（Objective.summary）
Game.campaignStats = nil  -- 战役战报统计 { playerLosses, enemyLosses }

-- 触屏（Phase 3）：点按延迟结算与双指手势状态
Game.pendingTap = nil          -- 待定点按 { mx, my }（松手时结算；双指手势/拖动会取消）
Game.touches = {}              -- 活动触点 { [id] = { x, y } }（逻辑坐标）
Game.gesturePrev = nil         -- 上一帧手势基线 { cx, cy, dist }
Game.touchGestureUntil = 0     -- 手势抑制截止时间（丢弃被映射出的鼠标点击）
Game.panDrag = nil             -- 中键拖动平移状态 { mx, my }（桌面大地图）
Game.banner = nil              -- 战场横幅 { text, t, dur }（回合开始 / 援军抵达）
Game.general = nil             -- 战役将领单位（每章一位；自由对战 / 联机为 nil）

-- 显示战场横幅（纯展示：不改变任何对局状态；重复调用会覆盖旧横幅）
function Game:showBanner(text, dur)
    if not text or text == "" then return end
    self.banner = { text = text, t = 0, dur = dur or 1.8 }
end

-- ===== 将领（P4 第一刀：纯增量，实例级属性注入，不写入 unitdefs） =====
-- 将领光环：己方回合开始时，站在将领相邻（4 邻）的友军回复少量 HP
function Game:applyGeneralAura()
    local g = self.general
    if not g or (g.hp or 0) <= 0 then return end
    local heal = g.generalAuraHeal or 0
    if heal <= 0 then return end
    local healed = 0
    for _, u in ipairs(self.units) do
        if u ~= g and u.owner == g.owner and (u.hp or 0) > 0 and u.hp < u.maxHp then
            local dist = math.abs(u.x - g.x) + math.abs(u.y - g.y)
            if dist == 1 then
                u.hp = math.min(u.maxHp, u.hp + heal)
                healed = healed + 1
            end
        end
    end
    if healed > 0 then
        self.logText = string.format(
            config.useChinese and "将领光环：%d 支部队回复 %d HP" or "General's aura: %d units healed %d HP",
            healed, heal)
    end
end

-- 将领技能是否可用（存活 / 本场未使用 / 己方回合）
function Game:hasGeneralSkill()
    local g = self.general
    if not g or (g.hp or 0) <= 0 or g.generalSkillUsed then return false end
    return self.currentPlayer == g.owner
end

-- 使用将领技能：全军回复（每场一次；纯治疗，不涉及伤害公式）
function Game:useGeneralSkill()
    if not self:hasGeneralSkill() then return false end
    local g = self.general
    local heal = g.generalSkillHeal or 6
    local n = 0
    for _, u in ipairs(self.units) do
        if u.owner == g.owner and (u.hp or 0) > 0 and u.hp < u.maxHp then
            u.hp = math.min(u.maxHp, u.hp + heal)
            n = n + 1
        end
    end
    g.generalSkillUsed = true
    local skill = config.useChinese and (g.skillNameCN or "激励") or (g.skillNameEN or "Inspire")
    if n > 0 then
        self:showBanner(string.format(config.useChinese and "%s：%d 支部队回复 %d HP" or "%s: %d units healed %d HP",
            skill, n, heal), 2.2)
        self.logText = string.format(config.useChinese and "将领技能「%s」生效：%d 支部队回复 %d HP"
            or "General skill '%s': %d units healed %d HP", skill, n, heal)
    else
        self:showBanner(string.format(config.useChinese and "%s：全军状态良好" or "%s: all units at full strength", skill), 2.0)
        self.logText = string.format(config.useChinese and "将领技能「%s」已使用（无部队需要治疗）"
            or "General skill '%s' used (no unit needed healing)", skill)
    end
    Audio.play("buyDone")
    return true
end

function Game:start()
    Audio.init()
    Menu.init()
end

-- 清除战役运行时状态（自由对战 / 读档 / 战役结束调用）
function Game:clearCampaignState()
    self.campaign = nil
    self.objectives = nil
    self.campaignResult = nil
    self.campaignStats = nil
    self.aiFocus = nil
    self.turnNumber = 1
    self.banner = nil
    self.general = nil
    config.campaignMode = false
end

-- 普通热座/联机初始化
function Game:initGame()
    local rules = ModLoader.rules
    if config.gameScale == "small" then config.startFunds = 300
    elseif config.gameScale == "medium" then config.startFunds = 800
    else config.startFunds = 1500 end
    if rules.startFunds and rules.startFunds >= 0 then config.startFunds = rules.startFunds end
    Unit.resetIds()
    AI.reset()
    self.funds = {config.startFunds, config.startFunds}
    self.units = {}
    self.selectedUnit = nil
    self.selectedDef = nil
    self.map = Map.generate()
    self.state = config.GameState.BUY_P1
    self.currentPlayer = 1
    self.turnPhase = config.TurnPhase.MOVE
    self.logText = config.useChinese and "玩家1 购买阶段，点击单位并放置在左侧出生区" or "Player 1 Buy Phase, click unit then place on left zone"
    self.winner = nil
    self.moveAnimations = {}
    self.undoMove = nil
    self.hoveredTile = nil
    self.confirmDialog = nil
    self.hoverPreview = nil
    self:clearKeyboardCursor()
    self:clearCampaignState()
    ModLoader:runHook("onGameStart", self)
    config:setState(config.GameState.BUY_P1)
end

-- BOT 模式初始化
function Game:initBotGame()
    local rules = ModLoader.rules
    if config.gameScale == "small" then config.startFunds = 300
    elseif config.gameScale == "medium" then config.startFunds = 800
    else config.startFunds = 1500 end
    if rules.startFunds and rules.startFunds >= 0 then config.startFunds = rules.startFunds end
    Unit.resetIds()
    AI.reset()
    self.funds = {config.startFunds, config.startFunds}
    self.units = {}
    self.selectedUnit = nil
    self.selectedDef = nil
    self.map = Map.generate()
    self.state = config.GameState.BUY_P1
    self.currentPlayer = 1
    self.turnPhase = config.TurnPhase.MOVE
    self.logText = config.useChinese and "玩家1 购买阶段，点击单位并放置在左侧出生区" or "Player 1 Buy Phase, click unit then place on left zone"
    self.winner = nil
    self.moveAnimations = {}
    self.undoMove = nil
    self.hoveredTile = nil
    self.confirmDialog = nil
    self.hoverPreview = nil
    self:clearKeyboardCursor()
    self:clearCampaignState()
    ModLoader:runHook("onGameStart", self)
    config:setState(config.GameState.BUY_P1)
end

function Game:getUnitAt(x, y)
    for _, u in ipairs(self.units) do
        if u.x == x and u.y == y then return u end
    end
    return nil
end

function Game:getUnitById(id)
    for _, u in ipairs(self.units) do
        if u.id == id then return u end
    end
end

-- 部署区判定：战役关卡可覆盖（默认沿用出生区；仅供购买放置与 UI 高亮使用）
function Game:isDeployTile(x, y, player)
    local dz = Scenario.deployZone(self)
    if dz then
        if player ~= 1 then return false end
        return x >= dz[1] and x <= dz[2] and y >= 1 and y <= config.MAP_H
    end
    return Map.isStartZone(x, y, player)
end

-- 购买单位（支持网络同步）
function Game:buyUnit(defKey, x, y)
    local def = UnitDefs[defKey]
    if not def then return false end
    if self.funds[self.currentPlayer] < def.cost then return false end
    local maxUnits = ModLoader.rules.maxUnits
    if maxUnits then
        local n = 0
        for _, v in ipairs(self.units) do
            if v.owner == self.currentPlayer then n = n + 1 end
        end
        if n >= maxUnits then return false end
    end
    if not self:isDeployTile(x, y, self.currentPlayer) then return false end
    if self:getUnitAt(x, y) then return false end
    if Map.getTerrain(self.map, x, y) == 2 and def.class ~= "infantry" then return false end
    self.funds[self.currentPlayer] = self.funds[self.currentPlayer] - def.cost
    local u = Unit.new(def, self.currentPlayer, x, y)
    u.map = self.map
    u.defKey = defKey
    if Map.getTerrain(self.map, x, y) == 2 then u.isInBuilding = true end
    table.insert(self.units, u)
    self.logText = string.format("P%d bought %s", self.currentPlayer, config.useChinese and def.nameCN or def.nameEN)
    Audio.play("buy")
    ModLoader:runHook("onBuy", self, defKey, x, y)
    ModLoader:runHook("onUnitCreate", self, u)
    if network.connected then
        network.send(string.format("BUY %s %d %d", defKey, x, y), false)
    end
    return true
end

-- 切换回合（强制完成动画）
function Game:switchPlayer()
    for i = #self.moveAnimations, 1, -1 do
        local anim = self.moveAnimations[i]
        anim.unit.x = anim.targetX
        anim.unit.y = anim.targetY
        anim.unit.movePoints = anim.unit.movePoints - anim.cost
        anim.unit.isMoving = false
        if Map.getTerrain(self.map, anim.targetX, anim.targetY) == 2 and anim.unit.def.class == "infantry" then
            anim.unit.isInBuilding = true
        else
            anim.unit.isInBuilding = false
        end
    end
    self.moveAnimations = {}

    ModLoader:runHook("onTurnEnd", self)
    -- 战役：一个大回合（P2 结束）时推进目标与援军，再由下文的回合数累计
    if self.currentPlayer == 2 and self.objectives then
        Scenario.onRoundEnd(self)
        Objective.onRoundEnd(self)
    end
    self.currentPlayer = self.currentPlayer == 1 and 2 or 1
    if self.currentPlayer == 1 then self.turnNumber = (self.turnNumber or 1) + 1 end
    -- 将领光环：己方回合开始结算（战役专属；自由对战 general 为 nil，无副作用）
    if self.currentPlayer == 1 then self:applyGeneralAura() end
    self.selectedUnit = nil
    self.movableTiles = {}
    self.moveCosts = {}
    self.undoMove = nil
    self.hoveredTile = nil
    self.confirmDialog = nil
    self.hoverPreview = nil
    self:clearKeyboardCursor()
    self.turnPhase = config.TurnPhase.MOVE
    for _, u in ipairs(self.units) do
        if u.owner == self.currentPlayer then u:resetRound() end
    end
    if ModLoader.rules.incomePerTurn and ModLoader.rules.incomePerTurn > 0 then
        self.funds[self.currentPlayer] = (self.funds[self.currentPlayer] or 0) + ModLoader.rules.incomePerTurn
    end
    ModLoader:runHook("onTurnStart", self)
    self.logText = string.format("Player %d turn, Move phase", self.currentPlayer)
    -- 回合开始横幅：明确当前回合与行动方（战役中显示双方名称）
    local who
    if config.campaignMode then
        who = self.currentPlayer == 1
            and (config.useChinese and "法兰西" or "France")
            or (config.useChinese and "联军" or "Coalition")
    else
        who = config.useChinese and ("玩家 " .. self.currentPlayer) or ("Player " .. self.currentPlayer)
    end
    self:showBanner(string.format(config.useChinese and "第 %d 回合 · %s" or "Turn %d · %s",
        self.turnNumber or 1, who))
    Audio.play("turnEnd")

    -- 模组规则：回合上限（默认 nil = 不限）。超过后按双方剩余总 HP 判定胜负，
    -- 为"拖时间"型对局提供一个可选的收束方式。
    local limit = ModLoader.rules.turnLimit
    if limit and limit > 0 and (self.turnNumber or 1) > limit and not self.winner then
        local hp = { 0, 0 }
        for _, u in ipairs(self.units) do
            if u.owner == 1 or u.owner == 2 then
                hp[u.owner] = hp[u.owner] + math.max(0, u.hp or 0)
            end
        end
        local winner = hp[1] >= hp[2] and 1 or 2
        self.logText = string.format(config.useChinese
            and "回合上限已到：按剩余兵力判定，玩家%d 获胜" or "Turn limit reached: Player %d wins on remaining HP", winner)
        self:setGameOver(winner)
    end
end

-- 清理死亡单位并触发 onUnitKilled 钩子
function Game:cleanupDead()
    local killed = {}
    for i = #self.units, 1, -1 do
        if self.units[i]._dead then
            if self.units[i] == self.general then self.general = nil end   -- 将领阵亡：失去光环与技能
            table.insert(killed, self.units[i])
            table.remove(self.units, i)
        end
    end
    for _, u in ipairs(killed) do
        if self.campaignStats then
            if u.owner == 1 then
                self.campaignStats.playerLosses = self.campaignStats.playerLosses + 1
                if u.coreIdx then self.campaignStats.coreDead[u.coreIdx] = true end
            else
                self.campaignStats.enemyLosses = self.campaignStats.enemyLosses + 1
                -- 击杀归因（核心单位经验 +20/击杀）
                local killer = u._killer
                if killer and killer.owner == 1 and killer.coreIdx then
                    self.campaignStats.kills[killer.coreIdx] = (self.campaignStats.kills[killer.coreIdx] or 0) + 1
                end
            end
        end
        ModLoader:runHook("onUnitKilled", self, u, u._killer)
    end
    return #killed
end

-- 检查胜利：战役对局由目标系统判定（主目标全部完成 = 胜；主目标失败 / 全军覆没 = 负）
function Game:checkVictory()
    if self.objectives then
        local winner, result = Objective.outcome(self)
        if winner then self.campaignResult = result end
        return winner
    end
    local p1, p2 = false, false
    for _, u in ipairs(self.units) do
        if u.owner == 1 then p1 = true
        elseif u.owner == 2 then p2 = true end
    end
    if not p1 then return 2
    elseif not p2 then return 1 end
    return nil
end

-- 设置游戏结束并触发胜负钩子
function Game:setGameOver(winner)
    self.winner = winner
    self.confirmDialog = nil
    self.hoverPreview = nil
    self:clearKeyboardCursor()
    self.state = config.GameState.GAMEOVER
    config:setState(config.GameState.GAMEOVER)
    ModLoader:runHook(winner == 1 and "onVictory" or "onDefeat", self, winner)
    ModLoader:runHook(winner == 1 and "onDefeat" or "onVictory", self, winner == 1 and 2 or 1)
    if config.campaignMode and self.campaign then
        -- 战役：不进结算覆盖层；记录进度与军费后直接进入战役结算界面
        local cp = self.campaign
        local result = self.campaignResult or Objective.summary(self, winner == 1)
        Campaign.finishScenario(cp.scenId, result, self.funds[1] or 0, self)
        self.campaignResult = result
        Scenario.finish(self)
        config:setState(config.GameState.CAMPAIGN_RESULT)
    end
end

-- 触发单位攻击钩子
function Game:triggerAttackHook(attacker, defender, isRanged)
    ModLoader:runHook("onUnitAttack", self, attacker, defender, isRanged)
end

-- ========== 移动撤销（本回合内） ==========

-- 取消一次移动。返回 true 表示已撤销；网络模式下会通知对方取消动画。
--   "anim" 模式：动画尚未提交坐标/移动力，直接移除动画即可（各模式均可）
--   "move" 模式：动画已完成，恢复快照（仅单机热座/BOT，联机画面无法回滚）
function Game:cancelMove()
    local undo = self.undoMove
    if not undo then return false end
    local unit = self:getUnitById(undo.unitId)
    if not unit then self.undoMove = nil; return false end

    -- 动画期间撤销：直接移除动画（坐标/移动力尚未提交）
    for i = #self.moveAnimations, 1, -1 do
        if self.moveAnimations[i].unit == unit then
            table.remove(self.moveAnimations, i)
            break
        end
    end
    unit.isMoving = false

    if undo.mode == "anim" then
        if network.connected then
            network.send(string.format("MOVE_CANCEL %d", unit.id), false)
        end
    else
        unit.x = undo.x
        unit.y = undo.y
        unit.movePoints = undo.mp
        unit.isInBuilding = undo.inBuilding
    end
    self.undoMove = nil
    self.logText = config.useChinese and "已撤销移动" or "Move undone"
    Audio.play("menuClose")
    return true
end

-- 右键 / ESC：撤销移动 > 取消选中/购买选择；返回是否消费了本次输入
function Game:tryUndo()
    if self:cancelMove() then return true end
    if self.selectedUnit or self.selectedDef then
        self.selectedUnit = nil
        self.selectedDef = nil
        self.movableTiles = {}
        self.moveCosts = {}
        self.logText = config.useChinese and "已取消选择" or "Selection cleared"
        return true
    end
    return false
end

-- ========== 确认框（模态，攻击确认 / 结束回合保护共用） ==========

function Game:openConfirm(dialog)
    self.confirmDialog = dialog
    Audio.play("menuOpen")
end

function Game:confirmDialogOk()
    local d = self.confirmDialog
    self.confirmDialog = nil
    self.hoverPreview = nil
    Audio.play("click")
    if d and d.onConfirm then d.onConfirm() end
end

function Game:confirmDialogCancel()
    self.confirmDialog = nil
    Audio.play("menuClose")
end

-- ========== 键盘光标（方向键导航，空格确认；与 confirmDialog 同生命周期清理） ==========

function Game:clearKeyboardCursor()
    self.keyboardMode = false
    self.cursor = nil
    self.cursorKeyRepeat = { dir = nil, t = 0, repeating = false }
end

-- 长按连发：轮询按键状态（不用 love.keyboard.setKeyRepeat，避免全局副作用）
-- 初延迟 0.32s，之后每 0.10s 重复一次；多个方向键同时按住时取按下顺序中的第一个
local CURSOR_KEY_ORDER = { "up", "down", "left", "right", "w", "s", "a", "d" }
local CURSOR_KEY_DIR = {
    up = {0, -1}, down = {0, 1}, left = {-1, 0}, right = {1, 0},
    w = {0, -1}, s = {0, 1}, a = {-1, 0}, d = {1, 0},
}

function Game:pollCursorRepeat(dt)
    local st = self.cursorKeyRepeat
    local cs = config.currentState
    local active = self.keyboardMode and not self.confirmDialog
        and (cs == config.GameState.TURN or cs == config.GameState.BUY_P1
             or cs == config.GameState.BUY_P2 or cs == config.GameState.NET_PLAY)
    if not active then
        st.dir, st.t, st.repeating = nil, 0, false
        return
    end
    local key = st.dir
    if not (key and love.keyboard.isDown(key)) then
        key = nil
        for _, k in ipairs(CURSOR_KEY_ORDER) do
            if love.keyboard.isDown(k) then key = k; break end
        end
        if key ~= st.dir then st.t, st.repeating = 0, false end
        st.dir = key
    end
    if not key then
        st.t, st.repeating = 0, false
        return
    end
    st.t = st.t + dt
    if not st.repeating then
        if st.t >= 0.32 then
            st.repeating = true
            st.t = 0
            local d = CURSOR_KEY_DIR[key]
            Input.cursorMove(self, d[1], d[2], true)
        end
    elseif st.t >= 0.10 then
        while st.t >= 0.10 do
            st.t = st.t - 0.10
            local d = CURSOR_KEY_DIR[key]
            Input.cursorMove(self, d[1], d[2], true)
        end
    end
end

-- 攻击预览（只读测算，供 UI 显示）：悬停敌方单位且已选中可攻击单位时生成
-- 焦点来源：键盘模式取键盘光标，否则取鼠标悬停格
function Game:updateFocusPreview()
    self.hoverPreview = nil
    if self.state ~= config.GameState.TURN or self.winner then return end
    if #self.moveAnimations > 0 then return end
    if config.currentState == config.GameState.NET_PLAY and network.myPlayerId ~= self.currentPlayer then return end
    local su = self.selectedUnit
    if not su or su.owner ~= self.currentPlayer or su.hasAttacked then return end
    local tile = (self.keyboardMode and self.cursor) or self.hoveredTile
    if not tile then return end
    local target = self:getUnitAt(tile.x, tile.y)
    if not target or target.owner == self.currentPlayer then return end
    local plan = Combat.resolveAttack(su, target, self.units, self.currentPlayer)
    if plan.ok then
        self.hoverPreview = {
            x = tile.x, y = tile.y,
            dmg = plan.dmg, counter = plan.counter or 0,
            ranged = plan.ranged and true or false,
            lethal = plan.dmg >= target.hp,
        }
    end
end

-- 联机：开始网络对战
function Game:startNetGame()
    self:initGame()
    -- 客户端使用房主同步过来的实际地图网格（含模组 generate 随机图 / 自定义部署区）
    if network.mode == "client" and network.pendingMap then
        self.map = Map.applyGrid(network.pendingMap,
            network.pendingMapChoice or config.mapChoice, network.pendingDeploy)
        network.pendingMap = nil
        network.pendingDeploy = nil
    end
    self.turnNumber = 1
    self.state = config.GameState.BUY_P1
    config:setState(config.GameState.NET_PLAY)
    self.currentPlayer = 1
    network.ready = {}
    network.gameStarted = true
    network.chatOpen = false
    Audio.play("buyDone")
end

-- 联机：房主开始（手动按钮 或 双方准备后自动调用）
function Game:hostStart()
    local peerId = network:getPeerPlayerId()
    if not (network.mode == "host" and network.connected and network.players[peerId]) then return false end
    if network.gameStarted then return false end
    -- 必须先完成一次模组签名交换，避免"已准备"先于 MOD_REPORT 触发自动开局
    if not network.modChecked then
        local Menu = require("src.menu")
        Menu.errorMsg = config.useChinese
            and "正在校验双方模组，请稍候再开始"
            or "Checking mods; please try again in a moment"
        return false
    end
    -- 单位/规则/钩子模组必须完全一致，否则双方战斗结算会分叉。
    if network.modMismatch then
        local Menu = require("src.menu")
        Menu.errorMsg = config.useChinese
            and ("模组不一致，无法开始对局\n双方需启用相同的单位/规则模组。\n本机: " ..
                tostring(network.modSignature) .. "\n对方: " .. tostring(network.peerSignature))
            or ("Mod mismatch; both sides must enable the same unit/rules mods.\nLocal: " ..
                tostring(network.modSignature) .. "\nPeer: " .. tostring(network.peerSignature))
        return false
    end
    network.gameStarted = true
    network.send("GAME_SETTINGS " .. config.gameScale .. " " ..
        network.encodeField(config.mapChoice or "classic"), true)
    self:startNetGame()
    self:sendMapSync()
    network.send("START_GAME", true)
    network:addSystem(config.useChinese and "游戏开始！" or "Game started!")
    Audio.play("buyDone")
    return true
end

-- 联机：把房主实际使用的地图（含随机生成结果、部署区）同步给客户端
function Game:sendMapSync()
    local rows = {}
    for y = 1, config.MAP_H do
        local line = {}
        for x = 1, config.MAP_W do
            line[x] = tostring(Map.getTerrain(self.map, x, y))
        end
        rows[y] = table.concat(line)
    end
    local d1, d2 = "-", "-"
    local dz = Map.activeDeploy
    if dz and dz[1] then d1 = dz[1][1] .. "-" .. dz[1][2] end
    if dz and dz[2] then d2 = dz[2][1] .. "-" .. dz[2][2] end
    network.send("MAP_SYNC " .. network.encodeField(Map.displayName(config.mapChoice or "classic"))
        .. "|" .. d1 .. "|" .. d2 .. "|" .. table.concat(rows, ","), true)
end

-- 对局状态快照（重连恢复用）：回合/阶段/资金/地图/全部单位
function Game:sendSnapshot()
    local rows = {}
    for y = 1, config.MAP_H do
        local line = {}
        for x = 1, config.MAP_W do line[x] = tostring(Map.getTerrain(self.map, x, y)) end
        rows[y] = table.concat(line)
    end
    local d1, d2 = "-", "-"
    local dz = Map.activeDeploy
    if dz and dz[1] then d1 = dz[1][1] .. "-" .. dz[1][2] end
    if dz and dz[2] then d2 = dz[2][1] .. "-" .. dz[2][2] end
    local units = {}
    for _, u in ipairs(self.units) do
        if u.defKey then
            units[#units + 1] = table.concat({
                u.id or 0, u.defKey, u.owner, u.x, u.y, u.hp, u.movePoints,
                u.hasAttacked and 1 or 0, u.isInBuilding and 1 or 0,
            }, ",")
        end
    end
    local payload = table.concat({
        self.turnNumber or 1, self.state, self.currentPlayer, self.turnPhase,
        (self.funds[1] or 0) .. "," .. (self.funds[2] or 0),
        Unit.getNextId(),
        d1, d2, table.concat(rows, ","), table.concat(units, ";"),
    }, "|")
    network.send("SNAPSHOT " .. payload, true)
end

-- 客户端应用房主快照（重连后由房主推送）
function Game:applySnapshot(payload)
    local turn, state, cur, phase, f1, f2, nextUnitId, d1, d2, rows, units =
        tostring(payload or ""):match("^(%d+)|(%d+)|(%d+)|(%d+)|(%d+),(%d+)|(%d+)|([^|]*)|([^|]*)|([^|]*)|(.*)$")
    if not turn then return false end

    local grid = {}
    for row in (rows or ""):gmatch("[^,]+") do
        local r = {}
        for i = 1, #row do
            local b = row:byte(i) - 48
            if b < 0 or b > 2 then return false end
            r[i] = b
        end
        if #r == 0 then return false end
        grid[#grid + 1] = r
    end
    if #grid < 4 then return false end
    local cols = #grid[1]
    for _, r in ipairs(grid) do if #r ~= cols then return false end end

    local function parseDeploy(s)
        local a, b = tostring(s or ""):match("^(%d+)%-(%d+)$")
        a, b = tonumber(a), tonumber(b)
        if not a or not b then return nil end
        if a > b then a, b = b, a end
        return { a, b }
    end
    local deploy = { parseDeploy(d1), parseDeploy(d2) }
    if not deploy[1] and not deploy[2] then deploy = nil end

    self.map = Map.applyGrid(grid, network.pendingMapChoice or config.mapChoice, deploy)
    config:setState(config.GameState.NET_PLAY)

    Unit.resetIds()
    self.units = {}
    local maxUnitId = 0
    for rec in (units or ""):gmatch("[^;]+") do
        local id, key, owner, x, y, hp, mp, att, imb =
            rec:match("^(%d+),([^,]+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d),(%d)$")
        local def = key and UnitDefs[key]
        if def then
            local u = Unit.new(def, tonumber(owner), tonumber(x), tonumber(y))
            u.map = self.map
            u.defKey = key
            id = tonumber(id)
            if id and id > 0 then
                u.id = id
                if id > maxUnitId then maxUnitId = id end
            else
                if u.id > maxUnitId then maxUnitId = u.id end
            end
            u.hp = tonumber(hp) or u.hp
            u.movePoints = tonumber(mp) or u.movePoints
            u.hasAttacked = att == "1"
            u.isInBuilding = imb == "1"
            self.units[#self.units + 1] = u
        end
    end
    Unit.ensureNextId(maxUnitId)
    Unit.setNextId(tonumber(nextUnitId))

    self.turnNumber = tonumber(turn) or 1
    self.state = tonumber(state) or config.GameState.TURN
    self.currentPlayer = tonumber(cur) or 1
    self.turnPhase = tonumber(phase) or config.TurnPhase.MOVE
    self.funds = { tonumber(f1) or 0, tonumber(f2) or 0 }
    self.selectedUnit = nil
    self.selectedDef = nil
    self.movableTiles = {}
    self.moveCosts = {}
    self.moveAnimations = {}
    self.undoMove = nil
    self.hoveredTile = nil
    self.hoverPreview = nil
    self.confirmDialog = nil
    self.winner = nil
    self.state = (self.state == config.GameState.GAMEOVER) and config.GameState.TURN or self.state
    network.pendingMap = nil
    network.pendingDeploy = nil
    network:markReconnected()
    return true
end

-- ========== 对局存档（支持 3 个槽位） ==========

local SAVE_SLOTS = 3
local function saveFile(slot) return "savegame_" .. slot .. ".txt" end

-- 解析存档文件头，返回元信息表（不读取完整数据）
local function parseSaveMeta(data)
    local meta = {}
    for line in data:gmatch("[^\n]+") do
        local k, v = line:match("^(.-)=(.*)$")
        if k then meta[k] = v end
    end
    return meta
end

-- 获取所有存档槽位的元信息
function Game:getSaveSlots()
    local slots = {}
    for i = 1, SAVE_SLOTS do
        local ok, data = pcall(love.filesystem.read, saveFile(i))
        if ok and data and data:match("^NAPWAR_SAVE") then
            local meta = parseSaveMeta(data)
            slots[i] = {
                exists = true,
                mapName = Map.displayName(meta.mapChoice or "classic"),
                scale = meta.scale or "small",
                turn = meta.turn or 1,
                player = meta.currentPlayer or 1,
                phase = meta.turnPhase == "2" and (config.useChinese and "攻击" or "Attack") or (config.useChinese and "移动" or "Move"),
                time = meta.timestamp or "",
                mode = meta.botgame == "1" and (config.useChinese and "BOT" or "BOT") or (config.useChinese and "热座" or "Hotseat"),
            }
        else
            slots[i] = { exists = false }
        end
    end
    return slots
end

-- 是否有任意可读取的存档
function Game:hasSave()
    local slots = self:getSaveSlots()
    for i = 1, SAVE_SLOTS do if slots[i].exists then return true end end
    return false
end

-- 保存当前对局到指定槽位（联机对战不可存档；仅购买/回合阶段可存）
function Game:saveGame(slot)
    slot = slot or 1
    if network.connected or config.currentState == config.GameState.NET_PLAY then return false end
    if config.campaignMode then return false end   -- 战役对局走独立战役存档（见 campaign.lua）
    if self.state ~= config.GameState.BUY_P1
       and self.state ~= config.GameState.BUY_P2
       and self.state ~= config.GameState.TURN then return false end
    local lines = {}
    lines[#lines + 1] = "NAPWAR_SAVE v1"
    lines[#lines + 1] = "timestamp=" .. os.date("%Y-%m-%d %H:%M:%S")
    lines[#lines + 1] = "mapChoice=" .. tostring(config.mapChoice or "classic")
    lines[#lines + 1] = "scale=" .. tostring(config.gameScale)
    lines[#lines + 1] = "botgame=" .. (config.isBotGame and "1" or "0")
    lines[#lines + 1] = "state=" .. tostring(self.state)
    lines[#lines + 1] = "currentPlayer=" .. tostring(self.currentPlayer)
    lines[#lines + 1] = "turnPhase=" .. tostring(self.turnPhase)
    lines[#lines + 1] = "funds=" .. tostring(self.funds[1] or 0) .. "," .. tostring(self.funds[2] or 0)
    lines[#lines + 1] = "cols=" .. tostring(config.MAP_W)
    lines[#lines + 1] = "rows=" .. tostring(config.MAP_H)
    for y = 1, config.MAP_H do
        local row = {}
        for x = 1, config.MAP_W do row[x] = tostring(Map.getTerrain(self.map, x, y)) end
        lines[#lines + 1] = "map=" .. table.concat(row)
    end
    for _, u in ipairs(self.units) do
        local key = u.defKey
        if not key then
            for k, v in pairs(UnitDefs) do
                if v == u.def then key = k; break end
            end
        end
        if key then
            lines[#lines + 1] = string.format("unit=%s,%d,%d,%d,%d,%d,%d,%d",
                key, u.owner, u.x, u.y, u.hp, u.movePoints,
                u.hasAttacked and 1 or 0, u.isInBuilding and 1 or 0)
        end
    end
    return pcall(love.filesystem.write, saveFile(slot), table.concat(lines, "\n"))
end

-- 读取存档并恢复对局
function Game:loadGame(slot)
    slot = slot or 1
    local ok, data = pcall(love.filesystem.read, saveFile(slot))
    if not ok or type(data) ~= "string" then return false end
    local meta, mapRows, unitLines = {}, {}, {}
    for line in data:gmatch("[^\n]+") do
        local k, v = line:match("^(.-)=(.*)$")
        if k == "map" and v ~= "" then
            local row = {}
            for i = 1, #v do
                local b = v:byte(i) - 48
                if b < 0 or b > 2 then return false end
                row[i] = b
            end
            mapRows[#mapRows + 1] = row
        elseif k == "unit" then
            unitLines[#unitLines + 1] = v
        elseif k then
            meta[k] = v
        end
    end
    if not meta.state then return false end
    local function num(v, d)
        local n = tonumber(v)
        return n or d
    end
    local state = num(meta.state, config.GameState.BUY_P1)
    if state ~= config.GameState.BUY_P1
       and state ~= config.GameState.BUY_P2
       and state ~= config.GameState.TURN then return false end
    local cols, rows = num(meta.cols, 20), num(meta.rows, 14)
    -- 尺寸校验：支持大地图（上限与 Map.MAX_COLS/MAX_ROWS 一致）
    if cols < 4 or rows < 4 or cols > 40 or rows > 28 then return false end

    -- 地图：优先存档中的地形（即使模组地图已修改也保持一致）
    local mapChoice = meta.mapChoice or "classic"
    if not Map.isBuiltin(mapChoice) and not ModLoader:getMapData(mapChoice) then
        mapChoice = "classic"          -- 内置地图（多张）或模组地图存在才保留，否则回退经典
    end
    config.mapChoice = mapChoice
    Map.generate(mapChoice)
    -- 尺寸以存档为准（模组地图可能已修改）
    config.MAP_W = cols
    config.MAP_H = rows
    config.mapOffsetX = math.floor((800 - cols * 40) / 2)
    config.mapOffsetY = math.floor((560 - rows * 40) / 2)
    config:resetCamera()        -- 读档：地图尺寸变化 → 相机复位
    local usedMap = {}
    for y = 1, rows do
        usedMap[y] = {}
        for x = 1, cols do
            local t = mapRows[y] and mapRows[y][x]
            usedMap[y][x] = t or 0
        end
    end

    -- 单位
    Unit.resetIds()
    AI.reset()
    local units = {}
    for _, line in ipairs(unitLines) do
        local key, owner, x, y, hp, mp, attacked, inBuilding =
            line:match("^([^,]+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+)$")
        local def = key and UnitDefs[key]
        if def and owner then
            local u = Unit.new(def, tonumber(owner), tonumber(x), tonumber(y))
            u.map = usedMap
            u.defKey = key
            u.hp = tonumber(hp)
            u.maxHp = def.hp
            u.movePoints = tonumber(mp)
            u.hasAttacked = attacked == "1"
            u.isInBuilding = inBuilding == "1"
            table.insert(units, u)
        end
    end

    -- 状态
    local fundsStr = meta.funds or ""
    local f1, f2 = fundsStr:match("^(%d+),(%d+)$")
    self.map = usedMap
    self.units = units
    self.funds = { num(f1, 300), num(f2, 300) }
    self.state = state
    self.currentPlayer = num(meta.currentPlayer, 1)
    if self.currentPlayer ~= 1 and self.currentPlayer ~= 2 then self.currentPlayer = 1 end
    self.turnPhase = num(meta.turnPhase, config.TurnPhase.MOVE)
    if self.turnPhase ~= config.TurnPhase.MOVE and self.turnPhase ~= config.TurnPhase.ATTACK then
        self.turnPhase = config.TurnPhase.MOVE
    end
    self.selectedUnit = nil
    self.selectedDef = nil
    self.movableTiles = {}
    self.moveCosts = {}
    self.winner = nil
    self.moveAnimations = {}
    self.undoMove = nil
    self.hoveredTile = nil
    self.confirmDialog = nil
    self.hoverPreview = nil
    self:clearKeyboardCursor()
    self:clearCampaignState()
    config.isBotGame = meta.botgame == "1"
    local scale = meta.scale
    if scale == "small" or scale == "medium" or scale == "large" then config.gameScale = scale end
    config:setState(state)
    Menu.fromSettings = nil
    return true
end

-- 处理网络消息（含校验）
function Game:handleNetMessage(msg)
    -- 注意：parts[1] 是命令本身，parts[2..] 是参数（与原版协议一致）
    local parts = {}
    for part in msg:gmatch("%S+") do table.insert(parts, part) end
    local cmd = parts[1]
    local restStr = table.concat(parts, " ", 2)

    -- ======== 基础校验：对方回合 ========
    local isOpponentTurn = (network.myPlayerId ~= self.currentPlayer)

    if cmd == "HELO" then
        -- v2: HELO <协议版本> <名称> [房间令牌]；兼容无版本的旧格式
        local proto = tonumber(parts[2])
        local nameField, tokenField
        if proto then
            nameField, tokenField = parts[3], parts[4]
        else
            proto, nameField, tokenField = 1, parts[2], parts[3]
        end
        network.remoteProtocol = proto
        if proto ~= network.PROTOCOL then
            network:addSystem(config.useChinese
                and ("协议版本不一致（本机 v" .. network.PROTOCOL .. " / 对方 v" .. tostring(proto) .. "）")
                or ("Protocol mismatch (local v" .. network.PROTOCOL .. " / peer v" .. tostring(proto) .. ")"))
            network.send("PROTO_ERR " .. network.PROTOCOL, false)
            network:abort("protocol")
            return
        end
        network.remoteName = network.decodeField(nameField or "")
        if network.remoteName == "" then network.remoteName = "对方" end
        local token = network.decodeField(tokenField or "")
        local mySig, myList = ModLoader:signature()
        network.modSignature = mySig

        if network.mode == "host" then
            network.handshakeComplete = true
            local clientSlot = network.myPlayerId == 1 and 2 or 1

            -- 对局中 + 令牌匹配：视为断线重连，分配原座位并推送状态快照
            if network.gameStarted and token ~= "" and network.clientToken
               and token == network.clientToken then
                network.players[clientSlot] = { name = network.remoteName, side = clientSlot }
                network.ready[clientSlot] = true
                network.send("ASSIGN_ID " .. clientSlot .. " " .. network.encodeField(token), true)
                network.send("PLAYER_LIST " .. network:serializePlayerList(), false)
                network.send("MODS " .. mySig .. " " .. network.encodeField(myList), true)
                network.send("GAME_SETTINGS " .. config.gameScale .. " " ..
                    network.encodeField(config.mapChoice or "classic"), true)
                self:sendSnapshot()
                network:addSystem(string.format(config.useChinese and "%s 重连成功，已恢复对局" or "%s reconnected; game restored", network.remoteName))
                return
            end

            -- 已开局且令牌不匹配：拒绝新玩家，避免顶掉正在对战的座位
            if network.gameStarted then
                network.send("BUSY started", false)
                network:dropPeerKeepRoom()
                return
            end

            -- 新玩家：分配空位与房间令牌
            network.clientToken = string.format("%x%04x", os.time(), math.random(0, 65535))
            network.players[clientSlot] = { name = network.remoteName, side = clientSlot }
            network.send("ASSIGN_ID " .. clientSlot .. " " .. network.encodeField(network.clientToken), true)
            network.send("PLAYER_LIST " .. network:serializePlayerList(), false)
            network.send("MODS " .. mySig .. " " .. network.encodeField(myList), true)
            network:addSystem(string.format(config.useChinese and "%s 已加入房间" or "%s joined the room", network.remoteName))
        else
            network:addSystem(string.format(config.useChinese and "已连接房主 %s" or "Connected to host %s", network.remoteName))
        end
    elseif cmd == "ASSIGN_ID" then
        local sid = tonumber(parts[2])
        if sid == 1 or sid == 2 then
            network.myPlayerId = sid
            local token = network.decodeField(parts[3] or "")
            if token ~= "" then network.sessionToken = token end
            network.handshakeComplete = true
            network.handshakeElapsed = 0
            network:markReconnected()
        end
    elseif cmd == "BUY" then
        -- 仅购买阶段且对方回合才接受
        if (self.state == config.GameState.BUY_P1 or self.state == config.GameState.BUY_P2) and isOpponentTurn then
            local defKey = parts[2]
            local x = tonumber(parts[3])
            local y = tonumber(parts[4])
            self:netBuyUnit(defKey, x, y)
        end
    elseif cmd == "BUY_DONE" then
        if isOpponentTurn then
            self:handleNetBuyDone()
        end
    elseif cmd == "MOVE" then
        -- 仅回合阶段且对方回合
        if self.state == config.GameState.TURN and isOpponentTurn then
            local uid = tonumber(parts[2])
            local tx = tonumber(parts[3])
            local ty = tonumber(parts[4])
            local cost = tonumber(parts[5])
            self:netMoveUnit(uid, tx, ty, cost)
        end
    elseif cmd == "MOVE_CANCEL" then
        -- 对方在动画提交前撤销了移动：本地同步取消该动画
        local uid = tonumber(parts[2])
        local unit = uid and self:getUnitById(uid)
        if unit and self.state == config.GameState.TURN and isOpponentTurn then
            for i = #self.moveAnimations, 1, -1 do
                if self.moveAnimations[i].unit == unit then
                    table.remove(self.moveAnimations, i)
                    break
                end
            end
            unit.isMoving = false
            if self.undoMove and self.undoMove.unitId == unit.id then self.undoMove = nil end
        end
    elseif cmd == "ATTACK" then
        -- 仅回合阶段且对方回合
        if self.state == config.GameState.TURN and isOpponentTurn then
            local attId = tonumber(parts[2])
            local defId = tonumber(parts[3])
            local attacker = self:getUnitById(attId)
            local defender = self:getUnitById(defId)
            if attacker and defender and attacker.owner == self.currentPlayer and not attacker.hasAttacked then
                Combat.performAttack(attacker, defender, self.units)
                self:triggerAttackHook(attacker, defender, true)
                self:cleanupDead()
                local winner = self:checkVictory()
                if winner then
                    self:setGameOver(winner)
                end
            end
        end
    elseif cmd == "COOP_ATTACK" then
        -- 仅回合阶段且对方回合
        if self.state == config.GameState.TURN and isOpponentTurn then
            local targetId = tonumber(parts[2])
            local coopIds = {}
            for i = 3, #parts do
                table.insert(coopIds, tonumber(parts[i]))
            end
            local target = self:getUnitById(targetId)
            if not target or target.owner == self.currentPlayer then return end
            if #coopIds == 0 then return end
            local first = self:getUnitById(coopIds[1])
            if not first or first.owner ~= self.currentPlayer or first.hasAttacked then return end
            local coop = {}
            for _, id in ipairs(coopIds) do
                local u = self:getUnitById(id)
                if u and u.owner == first.owner and math.abs(u.x - target.x) + math.abs(u.y - target.y) == 1 and not u.hasAttacked then
                    table.insert(coop, u)
                end
            end
            if #coop > 0 then
                Combat.cooperativeAttack(coop[1], target, self.units, first.owner)
                self:triggerAttackHook(coop[1], target, false)
                self:cleanupDead()
                local winner = self:checkVictory()
                if winner then
                    self:setGameOver(winner)
                end
            end
        end
    elseif cmd == "END_TURN" then
        if self.state == config.GameState.TURN and isOpponentTurn then
            self.hoveredTile = nil
            self:switchPlayer()
        end
    elseif cmd == "SWITCH_PHASE" then
        if self.state == config.GameState.TURN and isOpponentTurn then
            self.turnPhase = config.TurnPhase.ATTACK
            self.movableTiles = {}
            self.selectedUnit = nil
            self.hoveredTile = nil
        end
    elseif cmd == "PLAYER_LIST" then
        network.players = {}
        for entry in (parts[2] or ""):gmatch("[^,]+") do
            local id, name, side, host = entry:match("^(%d+)|([^|]*)|(%d+)|(%d+)$")
            id, side = tonumber(id), tonumber(side)
            if id and side then
                network.players[id] = { name = network.decodeField(name), side = side, host = (host == "1") }
            end
        end
    elseif cmd == "PING_ECHO" then
        local t = tonumber(parts[2])
        if t then network.send("PONG " .. t, false) end
    elseif cmd == "PONG" then
        local t = tonumber(parts[2])
        if t then
            local rtt = love.timer.getTime() - t
            if rtt >= 0 then network.ping = math.floor(rtt * 1000) end
        end
    elseif cmd == "READY" then
        local pid = tonumber(parts[2])
        local r = parts[3] == "1"
        if pid then
            network.ready[pid] = r
            if pid ~= network.myPlayerId then
                local who = (network.players[pid] and network.players[pid].name) or "对方"
                local st = r and (config.useChinese and "已准备" or "is ready")
                    or (config.useChinese and "取消准备" or "is not ready")
                network:addSystem(who .. " " .. st)
            end
        end
    elseif cmd == "CHAT" then
        local text = network.decodeField(restStr)
        if text ~= "" then
            table.insert(network.chatLog, { name = network.remoteName, text = text, me = false })
            network:trimChat()
        end
    elseif cmd == "GAME_SETTINGS" then
        local scale = parts[2]
        if scale == "small" or scale == "medium" or scale == "large" then
            config.gameScale = scale
        end
        local mapKey = network.decodeField(parts[3] or "")
        if mapKey ~= "" then
            config.mapChoice = mapKey
            network.lobbyMapChoice = mapKey
            network.pendingMapChoice = mapKey
        end
    elseif cmd == "MODS" then
        local sig = parts[2] or ""
        local list = network.decodeField(parts[3] or "")
        local mySig = ModLoader:signature()
        network.modSignature = mySig
        network.peerSignature = sig
        network.peerModList = list
        network.modMismatch = (sig ~= "" and sig ~= mySig)
        network.modChecked = true
        if network.modMismatch then
            network:addSystem(config.useChinese
                and ("模组不一致：本机 " .. mySig .. " / 对方 " .. sig .. "，房主需同步模组后才能开局")
                or ("Mod mismatch: local " .. mySig .. " / peer " .. sig .. "; sync mods before starting"))
        else
            network:addSystem(config.useChinese and "模组校验通过（单位/规则一致）" or "Mod check passed (units/rules match)")
        end
        -- 客户端把本机签名回报给房主，供房主在开局前判定
        if network.mode == "client" then
            network.send("MOD_REPORT " .. mySig .. " " .. network.encodeField(myList), true)
        end
    elseif cmd == "MOD_REPORT" then
        local sig = parts[2] or ""
        local list = network.decodeField(parts[3] or "")
        local mySig = ModLoader:signature()
        network.modSignature = mySig
        network.peerSignature = sig
        network.peerModList = list
        network.modMismatch = (sig ~= "" and sig ~= mySig)
        network.modChecked = true
        if network.modMismatch then
            network:addSystem(config.useChinese
                and ("模组不一致：本机 " .. mySig .. " / 对方 " .. sig)
                or ("Mod mismatch: local " .. mySig .. " / peer " .. sig))
        end
    elseif cmd == "MAP_CHOICE" then
        local raw = network.decodeField(parts[2] or "")
        local key, name = raw:match("^(.-)|(.*)$")
        network.lobbyMapChoice = key or raw
        network.lobbyMapName = (name ~= "" and name) or nil
    elseif cmd == "MAP_SYNC" then
        -- 房主实际地图：名称|部署区1|部署区2|地形行（逗号分隔）
        local nameEnc, d1, d2, rows = restStr:match("^(.-)|(.-)|(.-)|(.+)$")
        if rows then
            local grid = {}
            local ok = true
            for row in rows:gmatch("[^,]+") do
                local r = {}
                for i = 1, #row do
                    local b = row:byte(i) - 48
                    if b < 0 or b > 2 then ok = false; break end
                    r[i] = b
                end
                if not ok or #r == 0 then ok = false; break end
                grid[#grid + 1] = r
            end
            local cols = grid[1] and #grid[1] or 0
            for _, r in ipairs(grid) do if #r ~= cols then ok = false end end
            if ok and #grid >= 4 then
                local function parseDeploy(s)
                    local a, b = tostring(s or ""):match("^(%d+)%-(%d+)$")
                    a, b = tonumber(a), tonumber(b)
                    if not a or not b then return nil end
                    if a > b then a, b = b, a end
                    return { a, b }
                end
                local deploy = { parseDeploy(d1), parseDeploy(d2) }
                if not deploy[1] and not deploy[2] then deploy = nil end
                network.pendingMap = grid
                network.pendingDeploy = deploy
                network.pendingMapName = network.decodeField(nameEnc or "")
                network.pendingMapChoice = network.lobbyMapChoice or config.mapChoice
            end
        end
    elseif cmd == "SNAPSHOT" then
        self:applySnapshot(restStr)
    elseif cmd == "PROTO_ERR" then
        if network.mode == "client" then
            Menu.errorMsg = config.useChinese
                and ("对方协议版本 v" .. tostring(parts[2] or "?") .. " 与本机 v" .. network.PROTOCOL .. " 不一致")
                or ("Peer protocol v" .. tostring(parts[2] or "?") .. " differs from local v" .. network.PROTOCOL)
            network:abort("protocol")
        end
    elseif cmd == "BUSY" then
        if network.mode == "client" then
            network.stop()
            Menu.inRoom = false
            config:setState(config.GameState.MENU)
            Menu.init()
            Menu.errorMsg = config.useChinese and "房间已开局或已满" or "Room is full or game already started"
        end
    elseif cmd == "LEAVE" then
        if network.mode == "host" then
            network:addSystem(config.useChinese and "对方已离开房间" or "Opponent left the room")
            if config.currentState == config.GameState.NET_PLAY then
                -- 对局中主动离开无法继续：关闭房间并回到主菜单（避免房主卡在空对局）
                network.stop()
                Menu.inRoom = false
                config:setState(config.GameState.MENU)
                Menu.init()
                Menu.errorMsg = config.useChinese and "对方已离开对局，房间已关闭" or "Opponent left the match; room closed"
            else
                network:clearPeer()
            end
        else
            network.stop()
            Menu.inRoom = false
            Menu.chatActive = false
            Menu.clearIME()
            config:setState(config.GameState.MENU)
            Menu.init()
            Menu.errorMsg = config.useChinese and "房主已关闭房间" or "Host closed the room"
        end
    elseif cmd == "KICK" then
        local targetId = tonumber(parts[2])
        if targetId == network.myPlayerId then
            network.stop()
            config:setState(config.GameState.MENU)
            Menu.init()
            Menu.errorMsg = config.useChinese and "你已被房主踢出" or "You were kicked by the host"
        end
elseif cmd == "SWITCH_SIDE" then
        -- 消息格式：SWITCH_SIDE <player_list>
        -- 先翻转本地 myPlayerId
        if network.myPlayerId == 1 then
            network.myPlayerId = 2
        else
            network.myPlayerId = 1
        end
        -- 解析附带的玩家列表（房主发送的完整列表）
        local listStr = restStr
        if listStr and listStr ~= "" then
            network.players = {}
            for entry in listStr:gmatch("[^,]+") do
                local id, name, side, host = entry:match("^(%d+)|([^|]*)|(%d+)|(%d+)$")
                id, side = tonumber(id), tonumber(side)
                if id and side then
                    network.players[id] = { name = network.decodeField(name), side = side, host = (host == "1") }
                end
            end
        else
            -- 兼容旧格式：本地翻转
            if network.players then
                if network.players[1] and network.players[2] then
                    local p1, p2 = network.players[1], network.players[2]
                    network.players[1], network.players[2] = p2, p1
                    network.players[1].side = 1
                    network.players[2].side = 2
                else
                    for _, p in pairs(network.players) do p.side = p.side == 1 and 2 or 1 end
                end
            end
        end
        network.ready = {}
        network:addSystem(config.useChinese and "阵营已交换，准备状态已重置" or "Sides swapped, ready state reset")
    elseif cmd == "START_GAME" then
        if config.currentState == config.GameState.NET_LOBBY or config.currentState == config.GameState.NET_WAIT then
            self:startNetGame()
        end
    end
    -- PING 和 ACK 在 network.lua 内部处理，不会到达这里
end

-- 网络接收购买单位（已验证资金）
function Game:netBuyUnit(defKey, x, y)
    local def = UnitDefs[defKey]
    if not def or not x or not y then return end
    -- 验证资金、位置、是否已有单位、地形限制
    if self.funds[self.currentPlayer] < def.cost then return end
    local maxUnits = ModLoader.rules.maxUnits
    if maxUnits then
        local count = 0
        for _, existing in ipairs(self.units) do
            if existing.owner == self.currentPlayer then count = count + 1 end
        end
        if count >= maxUnits then return end
    end
    if not self:isDeployTile(x, y, self.currentPlayer) then return end
    if self:getUnitAt(x, y) then return end
    if Map.getTerrain(self.map, x, y) == 2 and def.class ~= "infantry" then return end
    self.funds[self.currentPlayer] = self.funds[self.currentPlayer] - def.cost
    local u = Unit.new(def, self.currentPlayer, x, y)
    u.map = self.map
    u.defKey = defKey
    if Map.getTerrain(self.map, x, y) == 2 then u.isInBuilding = true end
    table.insert(self.units, u)
    self.logText = "对方购买了" .. (config.useChinese and def.nameCN or def.nameEN)
end

-- 对方购买完成
function Game:handleNetBuyDone()
    if self.state == config.GameState.BUY_P1 and self.currentPlayer == 1 then
        self.state = config.GameState.BUY_P2
        self.currentPlayer = 2
        self.logText = config.useChinese and "玩家2 购买阶段" or "Player 2 Buy Phase"
        config:setState(self.state)
    elseif self.state == config.GameState.BUY_P2 and self.currentPlayer == 2 then
        self.state = config.GameState.TURN
        self.currentPlayer = 1
        self.turnPhase = config.TurnPhase.MOVE
        self.selectedUnit = nil
        self.selectedDef = nil
        self.logText = config.useChinese and "玩家1 回合，移动阶段" or "Player 1 turn, Move phase"
        config:setState(self.state)
        ModLoader:runHook("onBuyDone", self)
    end
end

-- 网络移动：使用动画（已验证移动力与目标位置）
function Game:netMoveUnit(uid, tx, ty, cost)
    local unit = self:getUnitById(uid)
    if not unit or unit.owner ~= self.currentPlayer or unit.isMoving then return end
    if not tx or not ty or not cost then return end
    -- 验证移动力
    if unit.movePoints < cost then return end
    -- 验证目标位置在可达范围内
    local movableTiles, moveCosts = Move.calcMovableTiles(unit, self.units, self.turnPhase, self.currentPlayer)
    if not movableTiles[ty] or not movableTiles[ty][tx] then return end
    if moveCosts[ty][tx] ~= cost then return end
    -- 对方单位的移动不应覆盖本地撤销记录，也不允许本地撤销
    self.undoMove = nil
    self:requestMove(unit, tx, ty, cost)
    self.undoMove = nil
end

-- 移除单位
function Game:removeUnit(u)
    for i, v in ipairs(self.units) do
        if v == u then table.remove(self.units, i); break end
    end
end

-- 请求移动（生成动画）
function Game:requestMove(unit, tx, ty, cost)
    if unit.movePoints < cost then return false end
    if self:getUnitAt(tx, ty) then return false end
    for i = #self.moveAnimations, 1, -1 do
        if self.moveAnimations[i].unit == unit then
            table.remove(self.moveAnimations, i)
            break
        end
    end
    unit.isMoving = true
    table.insert(self.moveAnimations, {
        unit = unit,
        startX = unit.x,
        startY = unit.y,
        targetX = tx,
        targetY = ty,
        progress = 0,
        cost = cost
    })
    -- 记录可撤销的移动：动画期间零风险；动画完成后仅单机热座/BOT 可回滚
    self.undoMove = {
        unitId = unit.id,
        mode = (network.connected or config.isBotGame) and "anim" or "move",
        x = unit.x, y = unit.y,
        mp = unit.movePoints,
        inBuilding = unit.isInBuilding,
    }
    Audio.play("move")
    return true
end

-- 每帧更新（网络 + BOT + 动画 + 菜单更新）
function Game:update(dt)
    if config.currentState == config.GameState.SPLASH then
        Splash.update(dt)
        return
    end
    -- 战场横幅（回合开始 / 援军抵达）：纯展示层，计时结束自动消失
    if self.banner then
        self.banner.t = (self.banner.t or 0) + (dt or 0)
        if self.banner.t >= (self.banner.dur or 1.8) then self.banner = nil end
    end
    if config.currentState == config.GameState.NET_LOBBY then
        Menu.updateNetLobby(dt)
    end

    if config.currentState == config.GameState.NET_LOBBY or
       config.currentState == config.GameState.NET_WAIT or
       config.currentState == config.GameState.NET_PLAY then
        network.receive(dt)
        while #network.messageQueue > 0 do
            local msg = table.remove(network.messageQueue, 1)
            self:handleNetMessage(msg)
        end
        if config.currentState == config.GameState.NET_WAIT and
           network.connected and network.remoteName ~= "" then
            Menu.inRoom = true
            Menu.chatActive = false
            config:setState(config.GameState.NET_LOBBY)
        end
        -- 房间内自动开始：双方都已准备（模组不一致时由房主手动处理，不自动开局）
        if config.currentState == config.GameState.NET_LOBBY and Menu.inRoom
           and network.mode == "host" and network.connected
           and network.ready[1] and network.ready[2] and not network.gameStarted
           and network.modChecked and not network.modMismatch then
            if self:hostStart() then
                network:addSystem(config.useChinese and "双方已准备，游戏开始！" or "Both ready, game on!")
            end
        end
    end

    -- 重连提示（纯展示，不改变对局状态）
    if network.reconnecting and not self._reconnectNotified then
        self._reconnectNotified = true
        self:showBanner(config.useChinese and "连接中断，正在重连..." or "Connection lost; reconnecting...", 2.6)
    elseif not network.reconnecting then
        self._reconnectNotified = nil
    end
    if self._wasReconnecting and not network.reconnecting and network.connected then
        self:showBanner(config.useChinese and "重连成功，对局已恢复" or "Reconnected; game restored", 2.2)
    end
    self._wasReconnecting = network.reconnecting

    -- 断线检测：自动重连期间 / 房主保留房间等待对手重连时，不强制退回主菜单
    local waitingHost = (network.mode == "host" and network.server and network.state == "hosting")
    local stillConnecting = (network.mode == "client" and network.state == "connecting")
    if waitingHost and not self._hostWaitNotified then
        self._hostWaitNotified = true
        self._hostWaitTime = 0
        self:showBanner(config.useChinese and "对手断开，等待重新连接..." or "Opponent lost; waiting to reconnect...", 2.6)
    elseif waitingHost then
        -- 防止房主无限等待：90s 内未重连则关闭房间
        self._hostWaitTime = (self._hostWaitTime or 0) + dt
        if self._hostWaitTime > 90 then
            network.stop()
            Menu.inRoom = false
            config:setState(config.GameState.MENU)
            Menu.init()
            Menu.errorMsg = config.useChinese
                and "对手长时间未重连，房间已关闭 [E_RECONNECT_TIMEOUT]"
                or "Opponent did not reconnect; room closed [E_RECONNECT_TIMEOUT]"
            self._hostWaitNotified = nil
            self._hostWaitTime = nil
            return
        end
    elseif not waitingHost then
        self._hostWaitNotified = nil
        self._hostWaitTime = nil
    end
    if (config.currentState == config.GameState.NET_PLAY or
        config.currentState == config.GameState.NET_WAIT or
        config.currentState == config.GameState.NET_LOBBY)
        and not network.connected and not network.reconnecting and not waitingHost
        and not stillConnecting then
        self.confirmDialog = nil
        self:clearKeyboardCursor()
        local keepErr = Menu.errorMsg
        config:setState(config.GameState.MENU)
        Menu.init()
        if keepErr then
            Menu.errorMsg = keepErr
        else
            local code = network.lastErrCode or "E_UNKNOWN"
            Menu.errorMsg = (config.useChinese and "连接已断开" or "Connection lost") .. " [" .. code .. "]"
        end
    end

    if config.isBotGame then
        AI.update(self, dt)
    end

    for i = #self.moveAnimations, 1, -1 do
        local anim = self.moveAnimations[i]
        anim.progress = anim.progress + dt * (config.animSpeed or 2)
        if anim.progress >= 1 then
            anim.progress = 1
            anim.unit.x = anim.targetX
            anim.unit.y = anim.targetY
            anim.unit.movePoints = anim.unit.movePoints - anim.cost
            anim.unit.isMoving = false
            if Map.getTerrain(self.map, anim.targetX, anim.targetY) == 2 and anim.unit.def.class == "infantry" then
                anim.unit.isInBuilding = true
            else
                anim.unit.isInBuilding = false
            end
             table.remove(self.moveAnimations, i)
             -- 本次移动已提交：联机/BOT 模式下不再允许回滚
             if self.undoMove and self.undoMove.unitId == anim.unit.id then self.undoMove = nil end
             ModLoader:runHook("onUnitMove", self, anim.unit, anim.startX, anim.startY, anim.targetX, anim.targetY)
         end
     end

    -- 键盘光标长按连发（键盘模式下生效）
    self:pollCursorRepeat(dt)

    -- 悬停攻击预览（只读测算，每帧刷新）
    self:updateFocusPreview()
end

-- 移动端竖屏提示（屏幕坐标绘制，覆盖全部内容并阻断输入）
local function drawPortraitHint()
    local w, h = love.graphics.getDimensions()
    love.graphics.setColor(0.045, 0.055, 0.065, 1)
    love.graphics.rectangle("fill", 0, 0, w, h)
    love.graphics.setFont(config.mainFont)
    love.graphics.setColor(0.78, 0.61, 0.30)
    love.graphics.printf(config.useChinese and "请将设备旋转为横屏" or "Please rotate your device",
                         0, h / 2 - 26, w, "center")
    love.graphics.setColor(0.58, 0.59, 0.56)
    love.graphics.printf(config.useChinese and "拿破仑战争为横屏战术推演" or "Napoleon War is a landscape game",
                         0, h / 2 + 4, w, "center")
end

-- 绘制
function Game:draw()
    local state = config.currentState
    -- 顶层画布偏移：宽高比不一致时逻辑画布居中（输入侧在 main.lua 反向扣除）
    love.graphics.push()
    love.graphics.translate(config.OFFSET_X or 0, config.OFFSET_Y or 0)
    if state == config.GameState.MENU then
        Menu.drawMain()
    elseif state == config.GameState.SPLASH then
        Splash.draw()
    elseif state == config.GameState.MAP_SELECT then
        Menu.drawMapSelect()
    elseif state == config.GameState.SETTINGS then
        Menu.drawSettings()
    elseif state == config.GameState.MOD_MENU then
        Menu.drawModMenu()
    elseif state == config.GameState.GAME_MENU then
        Menu.drawGameMenu()
    elseif state == config.GameState.SAVE_MENU then
        Menu.drawSaveMenu()
    elseif state == config.GameState.CAMPAIGN_SELECT then
        MCampaign.drawSelect()
    elseif state == config.GameState.CAMPAIGN_INTRO then
        MCampaign.drawIntro()
    elseif state == config.GameState.CAMPAIGN_MAP then
        MCampaign.drawMap()
    elseif state == config.GameState.CAMPAIGN_BRIEF then
        MCampaign.drawBrief()
    elseif state == config.GameState.CAMPAIGN_ROSTER then
        MCampaign.drawRoster()
    elseif state == config.GameState.CAMPAIGN_RESULT then
        MCampaign.drawResult()
    elseif state == config.GameState.NET_LOBBY then
        if Menu.inRoom then
            Menu.drawNetRoom()
        else
            Menu.drawNetLobby()
        end
    elseif state == config.GameState.NET_WAIT then
        Menu.drawNetWait()
    elseif state == config.GameState.BUY_P1 or state == config.GameState.BUY_P2 or
           state == config.GameState.TURN or state == config.GameState.GAMEOVER or
           state == config.GameState.NET_PLAY then
        UI.draw(self)
    end
    love.graphics.pop()
    -- 移动端竖屏：提示横屏
    if config:isPortrait() then
        drawPortraitHint()
    end
end

-- 鼠标事件
function Game:mousepressed(mx, my, button)
    -- 开屏被触摸跳过时，同一次触摸会再合成鼠标事件；抑制 0.3 秒防止穿透到主菜单
    if love.timer.getTime() < (Splash.guardUntil or 0) then return end
    local state = config.currentState
    if state == config.GameState.SPLASH then
        Splash.skip()                     -- 开屏：任意点击跳过（保护期内无效）
        return
    elseif state == config.GameState.MENU then
        Menu.mousepressedMain(mx, my, button)
    elseif state == config.GameState.MAP_SELECT then
        Menu.mousepressedMapSelect(mx, my, button)
    elseif state == config.GameState.SETTINGS then
        Menu.mousepressedSettings(mx, my, button)
    elseif state == config.GameState.MOD_MENU then
        Menu.mousepressedModMenu(mx, my, button)
    elseif state == config.GameState.GAME_MENU then
        Menu.mousepressedGameMenu(mx, my, button)
    elseif state == config.GameState.SAVE_MENU then
        Menu.mousepressedSaveMenu(mx, my, button)
    elseif state == config.GameState.CAMPAIGN_SELECT then
        MCampaign.mousepressedSelect(mx, my, button)
    elseif state == config.GameState.CAMPAIGN_INTRO then
        MCampaign.mousepressedIntro(mx, my, button)
    elseif state == config.GameState.CAMPAIGN_MAP then
        MCampaign.mousepressedMap(mx, my, button)
    elseif state == config.GameState.CAMPAIGN_BRIEF then
        MCampaign.mousepressedBrief(mx, my, button)
    elseif state == config.GameState.CAMPAIGN_ROSTER then
        MCampaign.mousepressedRoster(mx, my, button)
    elseif state == config.GameState.CAMPAIGN_RESULT then
        MCampaign.mousepressedResult(mx, my, button)
    elseif state == config.GameState.NET_LOBBY then
        if Menu.inRoom then
            Menu.mousepressedNetRoom(mx, my, button)
        else
            Menu.mousepressedNetLobby(mx, my, button)
        end
    elseif state == config.GameState.NET_WAIT then
        Menu.mousepressedNetWait(mx, my, button)
    else
        local lx, ly = mx / config.SCALE, my / config.SCALE
        -- 确认框（模态）：优先消费输入；确认按钮以外（含右键/空白）均为取消
        if self.confirmDialog then
            if button == 1 and UI.hitConfirmButton(lx, ly) == "ok" then
                self:confirmDialogOk()
            else
                self:confirmDialogCancel()
            end
            return
        end
        if config.currentState == config.GameState.NET_PLAY and network.connected and network.chatOpen then
            return
        end
        -- 触屏交互：结算界面「返回主菜单」（移动端没有 R 键可用）
        if config.touchUI and self.state == config.GameState.GAMEOVER
           and UI.hitGameOverButton(lx, ly) then
            Input.quitToMenu(self)
            return
        end
        -- 触屏交互：点按左下聊天浮层打开聊天（联机对局）
        if config.touchUI and config.currentState == config.GameState.NET_PLAY
           and network.connected and lx >= 10 and lx <= 440 and ly >= 422 and ly <= 552 then
            network.chatOpen = true
            Menu.setIME(14, 528, 426, 22)
            return
        end
        -- 触屏交互：面板右下「菜单」按钮（对手回合同样可用，替代 ESC）
        if config.touchUI and UI.hitMenuButton(lx, ly)
           and (self.state == config.GameState.BUY_P1 or self.state == config.GameState.BUY_P2
                or self.state == config.GameState.TURN) then
            config.previousState = config.currentState
            Menu.selection = 1
            Menu.fromSettings = nil
            config:setState(config.GameState.GAME_MENU)
            Audio.play("menuOpen")
            return
        end
        if config.currentState == config.GameState.NET_PLAY and network.myPlayerId ~= self.currentPlayer then
            return
        end
        -- 右键：撤销移动 / 取消选中（各对局状态通用）
        if button == 2 then
            self:tryUndo()
            return
        end
        -- 中键拖动平移（桌面大地图；左键仍用于选择/购买，右键撤销，互不冲突）
        if button == 3 and config:cameraActive() and lx <= config.CAM_VIEW_W
           and (self.state == config.GameState.BUY_P1 or self.state == config.GameState.BUY_P2
                or self.state == config.GameState.TURN) then
            self.panDrag = { mx = lx, my = ly }
            self.pendingTap = nil
            return
        end
        -- 触屏（Phase 3）：地图区域的左键点击延迟到松手结算，便于识别双指手势；
        -- 桌面端（touchUI=false）仍为按下即响应，行为零变化
        if config.touchUI and button == 1 and lx <= config.CAM_VIEW_W
           and (self.state == config.GameState.BUY_P1 or self.state == config.GameState.BUY_P2
                or self.state == config.GameState.TURN) then
            self.pendingTap = { mx = mx, my = my }
            return
        end
        Input.mousepressed(self, mx, my, button)
    end
end

-- 鼠标松手：结算触屏待定点按（桌面端无待定点按，恒为空操作）
function Game:mousereleased(mx, my, button)
    if button == 3 then
        self.panDrag = nil                 -- 中键松开：结束拖动平移
        return
    end
    local p = self.pendingTap
    self.pendingTap = nil
    if not p or button ~= 1 then return end
    if love.timer.getTime() < (self.touchGestureUntil or 0) then return end
    Input.mousepressed(self, p.mx, p.my, 1)
end

-- 鼠标移动事件
function Game:mousemoved(mx, my, dx, dy)
    local state = config.currentState
    if state == config.GameState.MENU then
        Menu.mousemovedMain(mx, my)
    elseif state == config.GameState.MAP_SELECT then
        Menu.mousemovedMapSelect(mx, my)
    elseif state == config.GameState.SETTINGS then
        Menu.mousemovedSettings(mx, my)
    elseif state == config.GameState.MOD_MENU then
        Menu.mousemovedModMenu(mx, my)
    elseif state == config.GameState.GAME_MENU then
        Menu.mousemovedGameMenu(mx, my)
    elseif state == config.GameState.SAVE_MENU then
        Menu.mousemovedSaveMenu(mx, my)
    elseif state == config.GameState.CAMPAIGN_SELECT then
        MCampaign.mousemovedSelect(mx, my)
    elseif state == config.GameState.CAMPAIGN_INTRO then
        MCampaign.mousemovedIntro(mx, my)
    elseif state == config.GameState.CAMPAIGN_MAP then
        MCampaign.mousemovedMap(mx, my)
    elseif state == config.GameState.CAMPAIGN_BRIEF then
        MCampaign.mousemovedBrief(mx, my)
    elseif state == config.GameState.CAMPAIGN_ROSTER then
        MCampaign.mousemovedRoster(mx, my)
    elseif state == config.GameState.CAMPAIGN_RESULT then
        MCampaign.mousemovedResult(mx, my)
    elseif state == config.GameState.NET_LOBBY then
        if Menu.inRoom then
            Menu.mousemovedNetRoom(mx, my)
        else
            Menu.mousemovedNetLobby(mx, my)
        end
    elseif state == config.GameState.NET_WAIT then
        Menu.mousemovedNetWait(mx, my)
    elseif state == config.GameState.BUY_P1 or state == config.GameState.BUY_P2 or
           state == config.GameState.TURN or state == config.GameState.NET_PLAY then
        -- 中键拖动平移（桌面大地图）：按住移动期间内容跟随指针，不结算悬停/点击
        if self.panDrag then
            if love.mouse.isDown(3) then
                local lx, ly = mx / config.SCALE, my / config.SCALE
                config:panBy(lx - self.panDrag.mx, ly - self.panDrag.my)
                self.panDrag.mx, self.panDrag.my = lx, ly
                self.keyboardMode = false
                self.hoveredTile = nil
                return
            else
                self.panDrag = nil
            end
        end
        Menu.mousemovedGame(mx, my)
        -- 鼠标一移动即退出键盘光标模式（光标位置保留，可继续用键盘续接）
        self.keyboardMode = false
        -- 悬停格子记录（对手回合/无单位时不显示）
        self.hoveredTile = nil
        -- 触屏：拖动超过阈值即视为手势，取消待定点按（避免拖拽后误触）
        if self.pendingTap then
            local px, py = self.pendingTap.mx / config.SCALE, self.pendingTap.my / config.SCALE
            local lx2, ly2 = mx / config.SCALE, my / config.SCALE
            if math.abs(lx2 - px) + math.abs(ly2 - py) > 18 then self.pendingTap = nil end
        end
        local blocked = (config.currentState == config.GameState.NET_PLAY
                         and network.myPlayerId ~= self.currentPlayer)
        if not blocked and self.state ~= config.GameState.GAMEOVER and #self.moveAnimations == 0 then
            local lx, ly = mx / config.SCALE, my / config.SCALE
            if lx <= config.CAM_VIEW_W then
                -- 悬停命中与绘制共用同一相机变换（config.camZoom/camX/camY），再扣地图边距
                local mxp, myp = config:screenToMap(lx, ly)
                local gx = math.floor((mxp - (config.mapOffsetX or 0)) / 40) + 1
                local gy = math.floor((myp - (config.mapOffsetY or 0)) / 40) + 1
                if gx >= 1 and gx <= config.MAP_W and gy >= 1 and gy <= config.MAP_H then
                    self.hoveredTile = { x = gx, y = gy }
                end
            end
        end
    end
end

-- 键盘事件
function Game:keypressed(key)
    local state = config.currentState
    if state == config.GameState.SPLASH then
        Splash.skip()                     -- 开屏：任意按键跳过
    elseif state == config.GameState.MENU then
        Menu.keypressedMain(key)
    elseif state == config.GameState.MAP_SELECT then
        Menu.keypressedMapSelect(key)
    elseif state == config.GameState.SETTINGS then
        Menu.keypressedSettings(key)
    elseif state == config.GameState.MOD_MENU then
        Menu.keypressedModMenu(key)
    elseif state == config.GameState.GAME_MENU then
        Menu.keypressedGameMenu(key)
    elseif state == config.GameState.SAVE_MENU then
        Menu.keypressedSaveMenu(key)
    elseif state == config.GameState.CAMPAIGN_SELECT then
        MCampaign.keypressedSelect(key)
    elseif state == config.GameState.CAMPAIGN_INTRO then
        MCampaign.keypressedIntro(key)
    elseif state == config.GameState.CAMPAIGN_MAP then
        MCampaign.keypressedMap(key)
    elseif state == config.GameState.CAMPAIGN_BRIEF then
        MCampaign.keypressedBrief(key)
    elseif state == config.GameState.CAMPAIGN_ROSTER then
        MCampaign.keypressedRoster(key)
    elseif state == config.GameState.CAMPAIGN_RESULT then
        MCampaign.keypressedResult(key)
    elseif state == config.GameState.NET_LOBBY then
        if Menu.inRoom then
            Menu.keypressedNetRoom(key)
        else
            Menu.keypressedNetLobby(key)
        end
    elseif state == config.GameState.NET_WAIT then
        Menu.keypressedNetWait(key)
    else
        -- 确认框（模态）：ESC 取消，空格 / 回车确认
        if self.confirmDialog then
            if key == "escape" then
                self:confirmDialogCancel()
            elseif key == "space" or key == "return" then
                self:confirmDialogOk()
            end
            return
        end
        -- 联机对战内聊天
        if config.currentState == config.GameState.NET_PLAY and network.connected then
            if network.chatOpen then
                if key == "escape" then
                    network.chatOpen = false
                    network.chatInput = ""
                    Menu.clearIME()
                elseif key == "return" then
                    network.sendChat(network.chatInput)
                    network.chatInput = ""
                    Menu.clearIME()
                elseif key == "backspace" then
                    network.chatInput = utf8RemoveLastChar(network.chatInput)
                end
                return
            elseif key == "return" then
                network.chatOpen = true
                Menu.setIME(14, 528, 426, 22)
                return
            end
        end
        if key == "escape" then
            -- 优先撤销移动 / 取消选中，其次退出键盘光标模式，最后才打开游戏菜单
            if self.state == config.GameState.TURN and self:tryUndo() then
                return
            end
            if self.keyboardMode then
                self:clearKeyboardCursor()
                self:updateFocusPreview()
                Audio.play("menuClose")
                return
            end
            config.previousState = config.currentState
            Menu.selection = 1
            Menu.fromSettings = nil
            config:setState(config.GameState.GAME_MENU)
            Audio.play("menuOpen")
        else
            if config.currentState == config.GameState.NET_PLAY and network.myPlayerId ~= self.currentPlayer then
                return
            end
            Input.keypressed(self, key)
        end
    end
end

-- 文本输入
function Game:textinput(t)
    if config.currentState == config.GameState.NET_PLAY and network.chatOpen then
        local filtered = sanitizeText(t)
        if filtered ~= "" and #network.chatInput + #filtered <= 120 then
            network.chatInput = network.chatInput .. filtered
        end
        return
    end
    Menu.textinput(t)
end

-- ===== 触屏手势（Phase 3：双指捏合缩放 + 双指拖动平移） =====
-- 单指点按走 LÖVE 的鼠标映射（按下时记入 pendingTap，松手结算）；
-- 双指手势在此处理；相机参数与命中换算全部来自 config（绘制端 ui.lua 共用同一变换）。

local function gestureCameraAllowed(game)
    if not config:cameraActive() then return false end
    local s = game.state
    return s == config.GameState.BUY_P1 or s == config.GameState.BUY_P2 or s == config.GameState.TURN
end

local function touchesCount(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- 手势基线：中心点 + 最近两指的间距
local function captureGesture(game)
    local sx, sy, n = 0, 0, 0
    for _, p in pairs(game.touches) do sx, sy, n = sx + p.x, sy + p.y, n + 1 end
    if n == 0 then game.gesturePrev = nil; return nil end
    local cx, cy = sx / n, sy / n
    local dist = 1
    if n >= 2 then
        local first, second
        for _, p in pairs(game.touches) do
            if not first then first = p else second = p end
        end
        dist = math.max(1, math.sqrt((first.x - second.x) ^ 2 + (first.y - second.y) ^ 2))
    end
    game.gesturePrev = { cx = cx, cy = cy, dist = dist }
    return game.gesturePrev
end

-- 触屏状态清理（窗口尺寸变化 / 旋转 / 全屏切换后调用：避免残留触点与待定点按穿越布局变化）
function Game:clearTouchState()
    self.pendingTap = nil
    self.touches = {}
    self.gesturePrev = nil
    self.touchGestureUntil = 0
    self.panDrag = nil
end

function Game:touchpressed(id, mx, my)
    if config.currentState == config.GameState.SPLASH then
        Splash.skip()                     -- 移动端：直接触摸也可跳过（早于鼠标模拟）
        return
    end
    if not gestureCameraAllowed(self) then return end
    local lx, ly = mx / config.SCALE, my / config.SCALE
    self.touches[id] = { x = lx, y = ly }
    if touchesCount(self.touches) >= 2 then
        self.pendingTap = nil                                   -- 手势开始：取消待定点按
        self.touchGestureUntil = love.timer.getTime() + 0.4     -- 抑制随后映射出的鼠标点击
        captureGesture(self)
    end
end

function Game:touchmoved(id, mx, my)
    if not gestureCameraAllowed(self) or not self.touches[id] then return end
    local lx, ly = mx / config.SCALE, my / config.SCALE
    self.touches[id] = { x = lx, y = ly }
    if touchesCount(self.touches) < 2 then return end
    self.pendingTap = nil
    self.touchGestureUntil = love.timer.getTime() + 0.4
    local prev = self.gesturePrev
    local cur = captureGesture(self)
    if not prev or not cur then return end
    -- 双指拖动 → 平移（内容跟随手指）
    config:panBy(cur.cx - prev.cx, cur.cy - prev.cy)
    -- 间距变化 → 以双指中心为锚缩放（锚点下的地图内容保持不动）
    if math.abs(cur.dist - prev.dist) > 2 then
        config:zoomAround(cur.cx, cur.cy, cur.dist / prev.dist)
    end
end

function Game:touchreleased(id, mx, my)
    if not self.touches[id] then return end
    self.touches[id] = nil
    if not gestureCameraAllowed(self) then return end
    if touchesCount(self.touches) >= 2 then
        captureGesture(self)      -- 仍有双指：重建基线，避免手指抬起时跳变
    else
        self.gesturePrev = nil
    end
end

-- 滚轮：触屏模式（含触屏笔记本）下缩放战场；其余情况维持原有列表滚动
function Game:wheelmoved(x, y)
    -- 战役列表页优先：这些页面可能残留上一场战斗的 game.state，
    -- 滚轮应滚动列表而不是被战场相机消费
    if config.currentState == config.GameState.CAMPAIGN_SELECT then
        MCampaign.wheelmovedSelect(y)
        return
    elseif config.currentState == config.GameState.CAMPAIGN_MAP then
        MCampaign.wheelmovedMap(y)
        return
    elseif config.currentState == config.GameState.CAMPAIGN_ROSTER then
        MCampaign.wheelmovedRoster(y)
        return
    end
    if gestureCameraAllowed(self) then
        local wx, wy = love.mouse.getPosition()
        local lx = (wx - (config.OFFSET_X or 0)) / config.SCALE
        local ly = (wy - (config.OFFSET_Y or 0)) / config.SCALE
        if lx >= 0 and lx <= config.CAM_VIEW_W and ly >= 0 and ly <= config.CAM_VIEW_H then
            config:zoomAround(lx, ly, y > 0 and 1.15 or (1 / 1.15))
            return
        end
    end
    if config.currentState == config.GameState.MOD_MENU then
        Menu.wheelmovedModMenu(y)
    elseif config.currentState == config.GameState.MAP_SELECT then
        Menu.wheelmovedMapSelect(y)
    end
end

return Game
