-- src/game.lua : 核心游戏管理（安全联机版，修复断线检测）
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
Game.moveAnimations = {}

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
    self.moveAnimations = {}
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
    self.moveAnimations = {}
    config:setState(config.GameState.BUY_P1)
    AI.reset()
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

-- 处理网络消息（含校验）
function Game:handleNetMessage(msg)
    local parts = {}
    for part in msg:gmatch("%S+") do table.insert(parts, part) end
    local cmd = parts[1]

    -- ======== 基础校验：对方回合 ========
    local isOpponentTurn = (network.myPlayerId ~= self.currentPlayer)

    if cmd == "HELO" then
        network.remoteName = parts[2] or "对方"
        if network.mode == "host" then
            network.players[2] = { name = network.remoteName, side = 2 }
            network.send("PLAYER_LIST" .. network:serializePlayerList(), false)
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
    elseif cmd == "ATTACK" then
        -- 仅回合阶段且对方回合
        if self.state == config.GameState.TURN and isOpponentTurn then
            local attId = tonumber(parts[2])
            local defId = tonumber(parts[3])
            local attacker = self:getUnitById(attId)
            local defender = self:getUnitById(defId)
            if attacker and defender and attacker.owner == self.currentPlayer and not attacker.hasAttacked then
                Combat.performAttack(attacker, defender, self.units)
                for i = #self.units, 1, -1 do
                    if self.units[i]._dead then table.remove(self.units, i) end
                end
                local winner = self:checkVictory()
                if winner then
                    self.winner = winner
                    self.state = config.GameState.GAMEOVER
                    config:setState(config.GameState.GAMEOVER)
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
            if not target or target.owner ~= self.currentPlayer then return end
            if #coopIds == 0 then return end
            local first = self:getUnitById(coopIds[1])
            if not first or first.owner == self.currentPlayer or first.hasAttacked then return end
            local coop = {}
            for _, id in ipairs(coopIds) do
                local u = self:getUnitById(id)
                if u and u.owner == first.owner and math.abs(u.x - target.x) + math.abs(u.y - target.y) == 1 and not u.hasAttacked then
                    table.insert(coop, u)
                end
            end
            if #coop > 0 then
                Combat.cooperativeAttack(coop[1], target, self.units, first.owner)
                for i = #self.units, 1, -1 do
                    if self.units[i]._dead then table.remove(self.units, i) end
                end
                local winner = self:checkVictory()
                if winner then
                    self.winner = winner
                    self.state = config.GameState.GAMEOVER
                    config:setState(config.GameState.GAMEOVER)
                end
            end
        end
    elseif cmd == "END_TURN" then
        if self.state == config.GameState.TURN and isOpponentTurn then
            self:switchPlayer()
        end
    elseif cmd == "SWITCH_PHASE" then
        if self.state == config.GameState.TURN and isOpponentTurn then
            self.turnPhase = config.TurnPhase.ATTACK
            self.movableTiles = {}
            self.selectedUnit = nil
        end
    elseif cmd == "PLAYER_LIST" then
        network.players = {}
        local idx = 2
        while idx < #parts do
            local id = tonumber(parts[idx]); idx = idx + 1
            local name = parts[idx]; idx = idx + 1
            local side = tonumber(parts[idx]); idx = idx + 1
            network.players[id] = { name = name, side = side }
        end
    elseif cmd == "KICK" then
        local targetId = tonumber(parts[2])
        if targetId == network.myPlayerId then
            network.stop()
            config:setState(config.GameState.MENU)
            Menu.init()
            Menu.errorMsg = "你已被房主踢出"
        end
    elseif cmd == "SWITCH_SIDE" then
        if network.myPlayerId == 1 then
            network.myPlayerId = 2
        else
            network.myPlayerId = 1
        end
        if network.players then
            for _, p in pairs(network.players) do
                p.side = p.side == 1 and 2 or 1
            end
        end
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
    if not def then return end
    -- 验证资金、位置、是否已有单位、地形限制
    if self.funds[self.currentPlayer] < def.cost then return end
    if not Map.isStartZone(x, y, self.currentPlayer) then return end
    if self:getUnitAt(x, y) then return end
    if Map.getTerrain(self.map, x, y) == 2 and def.class ~= "infantry" then return end
    self.funds[self.currentPlayer] = self.funds[self.currentPlayer] - def.cost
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

-- 网络移动：使用动画（已验证移动力与目标位置）
function Game:netMoveUnit(uid, tx, ty, cost)
    local unit = self:getUnitById(uid)
    if not unit or unit.owner == self.currentPlayer then return end
    -- 验证移动力
    if unit.movePoints < cost then return end
    -- 验证目标位置在可达范围内
    local movableTiles, moveCosts = Move.calcMovableTiles(unit, self.units, self.turnPhase, self.currentPlayer)
    if not movableTiles[ty] or not movableTiles[ty][tx] then return end
    if moveCosts[ty][tx] ~= cost then return end
    self:requestMove(unit, tx, ty, cost)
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
    return true
end

-- 每帧更新（网络 + BOT + 动画 + 菜单更新）
function Game:update(dt)
    if config.currentState == config.GameState.NET_LOBBY then
        Menu.updateNetLobby(dt)
    end

    if config.currentState == config.GameState.NET_LOBBY or
       config.currentState == config.GameState.NET_WAIT or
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

    -- 断线检测：只针对正在对战或等待的联机状态，不包括联机大厅（NET_LOBBY）
    if (config.currentState == config.GameState.NET_PLAY or
        config.currentState == config.GameState.NET_WAIT)
        and not network.connected then
        config:setState(config.GameState.MENU)
        Menu.init()
        if not Menu.errorMsg then
            Menu.errorMsg = "连接已断开"
        end
    end

    if config.isBotGame then
        AI.update(self, dt)
    end

    for i = #self.moveAnimations, 1, -1 do
        local anim = self.moveAnimations[i]
        anim.progress = anim.progress + dt * 2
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
        end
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
        if Menu.inRoom then
            Menu.mousepressedNetRoom(mx, my, button)
        else
            Menu.mousepressedNetLobby(mx, my, button)
        end
    elseif state == config.GameState.NET_WAIT then
        Menu.mousepressedNetWait(mx, my, button)
    else
        if config.currentState == config.GameState.NET_PLAY and network.myPlayerId ~= self.currentPlayer then
            return
        end
        Input.mousepressed(self, mx, my, button)
    end
end

-- 鼠标移动事件
function Game:mousemoved(mx, my, dx, dy)
    Menu.mousemoved(mx, my)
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
        if Menu.inRoom then
            Menu.keypressedNetRoom(key)
        else
            Menu.keypressedNetLobby(key)
        end
    elseif state == config.GameState.NET_WAIT then
        Menu.keypressedNetWait(key)
    else
        if key == "escape" then
            config.previousState = config.currentState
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