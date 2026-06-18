-- src/input.lua : 输入处理模块，负责鼠标点击和键盘输入的逻辑
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local Combat = require("src.combat")
local Move = require("src.move")
local AI = require("src.ai")
local network = _G.network
local Input = {}

-- 将屏幕像素坐标转换为地图格子坐标（设计分辨率下每格40像素）
local function screenToTile(mx, my)
    local designX = mx / config.SCALE
    local designY = my / config.SCALE
    return math.floor(designX / 40) + 1, math.floor(designY / 40) + 1
end

-- 计算右侧面板按钮位置（设计坐标）
local function getButtonPositions(game)
    local panelX = 800
    local py = 40
    local finishBtn, switchBtn, endBtn = nil, nil, nil

    if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
        py = py + 20
        local unitButtons = {}
        local unitY = py
        for key, _ in pairs(UnitDefs) do
            table.insert(unitButtons, {key = key, y = unitY, h = 20, w = 80})
            unitY = unitY + 20
        end
        py = unitY + 5
        local finishText = config.useChinese and ("玩家"..game.currentPlayer.." 购买完成") or ("P"..game.currentPlayer.." Finish")
        local fw = love.graphics.getFont():getWidth(finishText) + 10
        finishBtn = { y = py, h = 22, w = fw }
        return panelX, unitButtons, finishBtn, nil, nil
    elseif game.state == config.GameState.TURN then
        py = py + 25
        local switchY = py
        local switchText = config.useChinese and "切换到攻击阶段" or "Switch to Attack"
        local sw = love.graphics.getFont():getWidth(switchText) + 10
        switchBtn = { y = switchY, h = 22, w = sw }
        py = py + 25
        local endY = py
        local endText = config.useChinese and "结束回合" or "End Turn"
        local ew = love.graphics.getFont():getWidth(endText) + 10
        endBtn = { y = endY, h = 22, w = ew }
        return panelX, nil, nil, switchBtn, endBtn
    end
    return panelX
end

function Input.mousepressed(game, mx, my, button)
    if button ~= 1 then return end

    local dx = mx / config.SCALE
    local dy = my / config.SCALE

    -- 右侧面板
    if dx > 800 then
        Input.handleUI(game, dx, dy)
        return
    end

    -- 地图区域
    local gx, gy = screenToTile(mx, my)
    if gx < 1 or gx > config.MAP_W or gy < 1 or gy > config.MAP_H then return end
    local clicked = game:getUnitAt(gx, gy)

    -- 购买阶段
    if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
        if game.selectedDef then
            if Map.isStartZone(gx, gy, game.currentPlayer) then
                game:buyUnit(game.selectedDef, gx, gy)
            end
            game.selectedDef = nil
        elseif clicked and clicked.owner == game.currentPlayer then
            game.selectedUnit = clicked
        end
        return
    end

    -- 回合阶段
    if game.state == config.GameState.TURN then
        if game.winner then return end
        if clicked and clicked.owner == game.currentPlayer then
            if game.turnPhase == config.TurnPhase.MOVE and clicked:canMove() then
                game.selectedUnit = clicked
                game.movableTiles, game.moveCosts = Move.calcMovableTiles(clicked, game.units, game.turnPhase, game.currentPlayer)
            elseif game.turnPhase == config.TurnPhase.ATTACK and not clicked.hasAttacked then
                game.selectedUnit = clicked
                game.movableTiles = {}
            end
        elseif game.selectedUnit then
            if game.turnPhase == config.TurnPhase.MOVE and game.selectedUnit.owner == game.currentPlayer then
                if game.movableTiles[gy] and game.movableTiles[gy][gx] then
                    local cost = game.moveCosts[gy][gx]
                    if Move.executeMove(game.selectedUnit, gx, gy, game.moveCosts) then
                        if network.connected then
                            network.send(string.format("MOVE %d %d %d %d", game.selectedUnit.id, gx, gy, cost))
                        end
                        game.selectedUnit = nil
                        game.movableTiles = {}
                    end
                end
            elseif game.turnPhase == config.TurnPhase.ATTACK and game.selectedUnit.owner == game.currentPlayer and not game.selectedUnit.hasAttacked then
                if clicked and clicked.owner ~= game.currentPlayer then
                    local prevHPs = {}
                    for _, u in ipairs(game.units) do prevHPs[u.id] = u.hp end
                    Combat.cooperativeAttack(game.selectedUnit, clicked, game.units, game.currentPlayer)
                    if network.connected then
                        -- 联机攻击消息发送（按需补充）
                    end
                    for i = #game.units, 1, -1 do
                        if game.units[i]._dead then table.remove(game.units, i) end
                    end
                    game.selectedUnit = nil
                    game.movableTiles = {}
                    local winner = game:checkVictory()
                    if winner then
                        game.winner = winner
                        game.state = config.GameState.GAMEOVER
                        config:setState(config.GameState.GAMEOVER)
                    end
                end
            end
        end
    end
end

function Input.handleUI(game, dx, dy)
    local panelX, unitButtons, finishBtn, switchBtn, endBtn = getButtonPositions(game)

    if (game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2) and unitButtons then
        for _, btn in ipairs(unitButtons) do
            if dy >= btn.y and dy <= btn.y + btn.h and dx >= panelX and dx <= panelX + btn.w then
                game.selectedDef = btn.key
                return
            end
        end
        if finishBtn and dy >= finishBtn.y and dy <= finishBtn.y + finishBtn.h and dx >= panelX and dx <= panelX + finishBtn.w then
            if game.state == config.GameState.BUY_P1 then
                game.state = config.GameState.BUY_P2
                game.currentPlayer = 2
                game.selectedUnit = nil
                game.selectedDef = nil
                game.logText = config.useChinese and "玩家2 购买阶段" or "Player 2 Buy Phase"
                config:setState(config.GameState.BUY_P2)
                if config.isBotGame then
                    AI.buy(game)
                    game.state = config.GameState.TURN
                    game.currentPlayer = 1
                    game:switchPlayer()
                    config:setState(config.GameState.TURN)
                end
            else
                game.state = config.GameState.TURN
                game.currentPlayer = 1
                game:switchPlayer()
                config:setState(config.GameState.TURN)
                if network.connected then network.send("BUY_DONE") end
            end
        end
        return
    end

    if game.state == config.GameState.TURN then
        if switchBtn and dy >= switchBtn.y and dy <= switchBtn.y + switchBtn.h and dx >= panelX and dx <= panelX + switchBtn.w then
            if game.turnPhase == config.TurnPhase.MOVE then
                game.turnPhase = config.TurnPhase.ATTACK
                game.movableTiles = {}
                game.selectedUnit = nil
                game.logText = config.useChinese and "进入攻击阶段" or "Attack phase"
                if network.connected then network.send("SWITCH_PHASE") end
            end
        end
        if endBtn and dy >= endBtn.y and dy <= endBtn.y + endBtn.h and dx >= panelX and dx <= panelX + endBtn.w then
            game:switchPlayer()
            if network.connected then network.send("END_TURN") end
            local winner = game:checkVictory()
            if winner then
                game.winner = winner
                game.state = config.GameState.GAMEOVER
                config:setState(config.GameState.GAMEOVER)
            end
        end
    end
end

function Input.keypressed(game, key)
    if key == "r" then
        if game.state == config.GameState.BUY_P1 or
           game.state == config.GameState.BUY_P2 or
           game.state == config.GameState.TURN or
           game.state == config.GameState.GAMEOVER then
            game.winner = nil
            game.state = nil
            config:setState(config.GameState.MENU)
            local Menu = require("src.menu")
            Menu.init()
        end
    end
    if key == "1" then config.gameScale = "small" end
    if key == "2" then config.gameScale = "medium" end
    if key == "3" then config.gameScale = "large" end
end

return Input