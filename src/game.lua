-- src/game.lua : 核心游戏管理，集成联机、BOT、本地热座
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

function Game:start()
    Menu.init()
end

-- 普通热座/联机初始化
function Game:initGame()
    if config.gameScale == "small" then config.startFunds = 300
    elseif config.gameScale == "medium" then config.startFunds = 800
    else config.startFunds = 1500 end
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
    config:setState(config.GameState.BUY_P1)
end

-- BOT 模式初始化
function Game:initBotGame()
    if config.gameScale == "small" then config.startFunds = 300
    elseif config.gameScale == "medium" then config.startFunds = 800
    else config.startFunds = 1500 end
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
    config:setState(config.GameState.BUY_P1)
    AI.reset()
end

-- 查找单位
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

-- 购买单位（支持网络同步）
function Game:buyUnit(defKey, x, y)
    local def = UnitDefs[defKey]
    if not def then return false end
    if self.funds[self.currentPlayer] < def.cost then return false end
    if not Map.isStartZone(x, y, self.currentPlayer) then return false end
    if self:getUnitAt(x, y) then return false end
    if Map.getTerrain(self.map, x, y) == 2 and def.class ~= "infantry" then return false end
    self.funds[self.currentPlayer] = self.funds[self.currentPlayer] - def.cost
    local u = Unit.new(def, self.currentPlayer, x, y)
    u.map = self.map
    if Map.getTerrain(self.map, x, y) == 2 then u.isInBuilding = true end
    table.insert(self.units, u)
    self.logText = string.format("P%d bought %s", self.currentPlayer, config.useChinese and def.nameCN or def.nameEN)
    if network.connected then
        network.send(string.format("BUY %s %d %d", defKey, x, y))
    end
    return true
end

-- 切换回合
function Game:switchPlayer()
    self.currentPlayer = self.currentPlayer == 1 and 2 or 1
    self.selectedUnit = nil
    self.movableTiles = {}
    self.moveCosts = {}
    self.turnPhase = config.TurnPhase.MOVE
    for _, u in ipairs(self.units) do
        if u.owner == self.currentPlayer then u:resetRound() end
    end
    self.logText = string.format("Player %d turn, Move phase", self.currentPlayer)
end

-- 检查胜利
function Game:checkVictory()
    local p1, p2 = false, false
    for _, u in ipairs(self.units) do
        if u.owner == 1 then p1 = true
        elseif u.owner == 2 then p2 = true end
    end
    if not p1 then return 2
    elseif not p2 then return 1 end
    return nil
end

-- 联机：开始网络对战
function Game:startNetGame()
    self:initGame()
    self.state = config.GameState.BUY_P1
    config:setState(config.GameState.NET_PLAY)
    self.currentPlayer = 1
end

-- 处理网络消息
function Game:handleNetMessage(msg)
    local parts = {}
    for part in msg:gmatch("%S+") do table.insert(parts, part) end
    local cmd = parts[1]
    if cmd == "HELO" then
        network.remoteName = parts[2] or "对方"
    elseif cmd == "BUY" then
        local defKey = parts[2]
        local x = tonumber(parts[3])
        local y = tonumber(parts[4])
        self:netBuyUnit(defKey, x, y)
    elseif cmd == "BUY_DONE" then
        self:handleNetBuyDone()
    elseif cmd == "MOVE" then
        local uid = tonumber(parts[2])
        local tx = tonumber(parts[3])
        local ty = tonumber(parts[4])
        local cost = tonumber(parts[5])
        self:netMoveUnit(uid, tx, ty, cost)
    elseif cmd == "ATTACK" then
        local attId = tonumber(parts[2])
        local defId = tonumber(parts[3])
        local dmg = tonumber(parts[4])
        local counter = tonumber(parts[5])
        self:netAttack(attId, defId, dmg, counter)
    elseif cmd == "COOP_ATTACK" then
        local defId = tonumber(parts[2])
        local totalDmg = tonumber(parts[3])
        local num = tonumber(parts[4])
        local idx = 5
        local attIds, counters = {}, {}
        for i = 1, num do
            attIds[i] = tonumber(parts[idx]); idx = idx + 1
            counters[i] = tonumber(parts[idx]); idx = idx + 1
        end
        self:netCoopAttack(defId, totalDmg, attIds, counters)
    elseif cmd == "END_TURN" then
        self:switchPlayer()
    elseif cmd == "SWITCH_PHASE" then
        self.turnPhase = config.TurnPhase.ATTACK
        self.movableTiles = {}
        self.selectedUnit = nil
    end
end

-- 网络接收购买单位
function Game:netBuyUnit(defKey, x, y)
    local def = UnitDefs[defKey]
    if not def then return end
    local u = Unit.new(def, self.currentPlayer, x, y)
    u.map = self.map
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
    elseif self.state == config.GameState.BUY_P2 and self.currentPlayer == 2 then
        self.state = config.GameState.TURN
        self.currentPlayer = 1
        self:switchPlayer()
    end
end

-- 网络移动
function Game:netMoveUnit(uid, tx, ty, cost)
    local unit = self:getUnitById(uid)
    if not unit then return end
    unit.movePoints = unit.movePoints - cost
    unit.x = tx
    unit.y = ty
    if Map.getTerrain(self.map, tx, ty) == 2 and unit.def.class == "infantry" then
        unit.isInBuilding = true
    else
        unit.isInBuilding = false
    end
end

-- 网络攻击
function Game:netAttack(attId, defId, dmg, counter)
    local att = self:getUnitById(attId)
    local def = self:getUnitById(defId)
    if att and def then
        def.hp = def.hp - dmg
        att.hp = att.hp - counter
        att.hasAttacked = true
        if def.hp <= 0 then self:removeUnit(def) end
        if att.hp <= 0 then self:removeUnit(att) end
    end
end

-- 网络协同攻击
function Game:netCoopAttack(defId, totalDmg, attIds, counters)
    local def = self:getUnitById(defId)
    if not def then return end
    def.hp = def.hp - totalDmg
    for i, id in ipairs(attIds) do
        local att = self:getUnitById(id)
        if att then
            att.hp = att.hp - counters[i]
            att.hasAttacked = true
            if att.hp <= 0 then self:removeUnit(att) end
        end
    end
    if def.hp <= 0 then self:removeUnit(def) end
end

-- 移除单位
function Game:removeUnit(u)
    for i, v in ipairs(self.units) do
        if v == u then table.remove(self.units, i); break end
    end
end

-- 每帧更新（网络 + BOT）
function Game:update(dt)
    -- 网络消息接收
    if config.currentState == config.GameState.NET_WAIT or
       config.currentState == config.GameState.NET_PLAY then
        network.receive()
        while #network.messageQueue > 0 do
            local msg = table.remove(network.messageQueue, 1)
            self:handleNetMessage(msg)
        end
        if config.currentState == config.GameState.NET_WAIT and
           network.connected and network.remoteName ~= "" then
            self:startNetGame()
        end
    end

    -- BOT 更新
    if config.isBotGame then
        AI.update(self, dt)
    end
end

-- 绘制
function Game:draw()
    local state = config.currentState
    if state == config.GameState.MENU then
        Menu.drawMain()
    elseif state == config.GameState.SETTINGS then
        Menu.drawSettings()
    elseif state == config.GameState.MOD_MENU then
        Menu.drawModMenu()
    elseif state == config.GameState.GAME_MENU then
        Menu.drawGameMenu()
    elseif state == config.GameState.NET_LOBBY then
        Menu.drawNetLobby()
    elseif state == config.GameState.NET_WAIT then
        Menu.drawNetWait()
    elseif state == config.GameState.BUY_P1 or state == config.GameState.BUY_P2 or
           state == config.GameState.TURN or state == config.GameState.GAMEOVER or
           state == config.GameState.NET_PLAY then
        UI.draw(self)
    end
end

-- 鼠标事件
function Game:mousepressed(mx, my, button)
    local state = config.currentState
    if state == config.GameState.MENU then
        Menu.mousepressedMain(mx, my, button)
    elseif state == config.GameState.SETTINGS then
        Menu.mousepressedSettings(mx, my, button)
    elseif state == config.GameState.MOD_MENU then
        Menu.mousepressedModMenu(mx, my, button)
    elseif state == config.GameState.GAME_MENU then
        Menu.mousepressedGameMenu(mx, my, button)
    elseif state == config.GameState.NET_LOBBY then
        Menu.mousepressedNetLobby(mx, my, button)
    elseif state == config.GameState.NET_WAIT then
        Menu.mousepressedNetWait(mx, my, button)
    else
        if config.currentState == config.GameState.NET_PLAY and network.myPlayerId ~= self.currentPlayer then
            return
        end
        Input.mousepressed(self, mx, my, button)
    end
end

-- 键盘事件
function Game:keypressed(key)
    local state = config.currentState
    if state == config.GameState.MENU then
        Menu.keypressedMain(key)
    elseif state == config.GameState.SETTINGS then
        Menu.keypressedSettings(key)
    elseif state == config.GameState.MOD_MENU then
        Menu.keypressedModMenu(key)
    elseif state == config.GameState.GAME_MENU then
        Menu.keypressedGameMenu(key)
    elseif state == config.GameState.NET_LOBBY then
        Menu.keypressedNetLobby(key)
    elseif state == config.GameState.NET_WAIT then
        Menu.keypressedNetWait(key)
    else
        if key == "escape" then
            Menu.selection = 1
            config:setState(config.GameState.GAME_MENU)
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
    Menu.textinput(t)
end

return Game