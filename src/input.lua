-- src/input.lua
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local Combat = require("src.combat")
local Move = require("src.move")
local Input = {}

-- 动态计算当前状态下的按钮位置（与绘制完全对应）
local function getButtonPositions(game)
    local px = config.MAP_W * config.TILE_SIZE + 10
    local y = 10 + 30   -- 跳过 Funds 行
    local finishBtn = nil
    local switchBtn = nil
    local endBtn = nil

    if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
        y = y + 20   -- "Select unit:" 行
        -- 单位列表按钮位置
        local unitButtons = {}
        local unitY = y
        for key, def in pairs(UnitDefs) do
            table.insert(unitButtons, {key = key, y = unitY, h = 20, w = 80})
            unitY = unitY + 20
        end
        -- 购买完成按钮
        y = unitY + 5   -- 间距（与绘制中的 y+5 对应）
        local finishText = config.useChinese and ("玩家"..game.currentPlayer.." 购买完成") or ("P"..game.currentPlayer.." Finish")
        local fw = love.graphics.getFont():getWidth(finishText) + 10
        finishBtn = { y = y, h = 22, w = fw }
        return px, unitButtons, finishBtn, nil, nil
    elseif game.state == config.GameState.TURN then
        y = y + 25   -- Phase 行
        local switchY = y
        local switchText = config.useChinese and "切换到攻击阶段" or "Switch to Attack"
        local sw = love.graphics.getFont():getWidth(switchText) + 10
        switchBtn = { y = switchY, h = 22, w = sw }
        y = y + 25
        local endY = y
        local endText = config.useChinese and "结束回合" or "End Turn"
        local ew = love.graphics.getFont():getWidth(endText) + 10
        endBtn = { y = endY, h = 22, w = ew }
        return px, nil, nil, switchBtn, endBtn
    end
    return px
end

function Input.mousepressed(game, mx, my, button)
    if button ~= 1 then return end
    if mx > config.MAP_W * config.TILE_SIZE then
        Input.handleUI(game, mx, my)
        return
    end
    local gx = math.floor(mx/config.TILE_SIZE)+1
    local gy = math.floor(my/config.TILE_SIZE)+1
    if gx<1 or gx>config.MAP_W or gy<1 or gy>config.MAP_H then return end
    local clicked = game:getUnitAt(gx, gy)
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
                    Move.executeMove(game.selectedUnit, gx, gy, game.moveCosts)
                    game.selectedUnit = nil
                    game.movableTiles = {}
                end
            elseif game.turnPhase == config.TurnPhase.ATTACK and game.selectedUnit.owner == game.currentPlayer and not game.selectedUnit.hasAttacked then
                if clicked and clicked.owner ~= game.currentPlayer then
                    Combat.cooperativeAttack(game.selectedUnit, clicked, game.units, game.currentPlayer)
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

function Input.handleUI(game, mx, my)
    local px, unitButtons, finishBtn, switchBtn, endBtn = getButtonPositions(game)

    -- 购买阶段：检测单位按钮和完成按钮
    if (game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2) and unitButtons then
        -- 先检查单位列表按钮
        for _, btn in ipairs(unitButtons) do
            if my >= btn.y and my <= btn.y + btn.h and mx >= px and mx <= px + btn.w then
                game.selectedDef = btn.key
                return
            end
        end
        -- 再检查购买完成按钮
        if finishBtn and my >= finishBtn.y and my <= finishBtn.y + finishBtn.h and mx >= px and mx <= px + finishBtn.w then
            if game.state == config.GameState.BUY_P1 then
                game.state = config.GameState.BUY_P2
                game.currentPlayer = 2
                game.selectedUnit = nil
                game.selectedDef = nil
                game.logText = config.useChinese and "玩家2 购买阶段" or "Player 2 Buy Phase"
                config:setState(config.GameState.BUY_P2)
            else
                game.state = config.GameState.TURN
                game.currentPlayer = 1
                game:switchPlayer()
                config:setState(config.GameState.TURN)
            end
        end
        return
    end

    -- 回合阶段：检测切换攻击和结束回合按钮
    if game.state == config.GameState.TURN then
        if switchBtn and my >= switchBtn.y and my <= switchBtn.y + switchBtn.h and mx >= px and mx <= px + switchBtn.w then
            if game.turnPhase == config.TurnPhase.MOVE then
                game.turnPhase = config.TurnPhase.ATTACK
                game.movableTiles = {}
                game.selectedUnit = nil
                game.logText = config.useChinese and "进入攻击阶段" or "Attack phase"
            end
        end
        if endBtn and my >= endBtn.y and my <= endBtn.y + endBtn.h and mx >= px and mx <= px + endBtn.w then
            game:switchPlayer()
            local winner = game:checkVictory()
            if winner then
                game.winner = winner
                game.state = config.GameState.GAMEOVER
                config:setState(config.GameState.GAMEOVER)
            end
        end
    end
end

function Input.settingsMousePressed(mx, my, button)
    if button == 1 then
        if mx >= 200 and mx <= 500 and my >= 200 and my <= 280 then
            config.useChinese = not config.useChinese
            love.graphics.setFont(config.mainFont)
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
            Menu = require("src.menu")
            Menu.init()
        end
    end
    if key == "1" then config.gameScale = "small" end
    if key == "2" then config.gameScale = "medium" end
    if key == "3" then config.gameScale = "large" end
end

return Input