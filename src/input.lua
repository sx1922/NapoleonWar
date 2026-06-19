-- src/input.lua : 输入处理（修正结束回合按钮位置）
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local Combat = require("src.combat")
local Move = require("src.move")
local AI = require("src.ai")
local network = _G.network
local Input = {}

local function screenToTile(mx, my)
    local designX = mx / config.SCALE
    local designY = my / config.SCALE
    return math.floor(designX / 40) + 1, math.floor(designY / 40) + 1
end

local function getButtonPositions(game)
    local panelX = 800
    local py = 40               -- 与 UI 绘制起点一致（Funds 行下方）
    local finishBtn, endBtn = nil, nil

    if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
        py = py + 20            -- "Select unit:" 行
        local unitButtons = {}
        local unitY = py
        for key, _ in pairs(UnitDefs) do
            table.insert(unitButtons, {key = key, y = unitY, h = 20, w = 80})
            unitY = unitY + 20
        end
        py = unitY + 5          -- 间距，与 UI 绘制一致
        local finishText = config.useChinese and ("玩家"..game.currentPlayer.." 购买完成") or ("P"..game.currentPlayer.." Finish")
        local fw = love.graphics.getFont():getWidth(finishText) + 10
        finishBtn = { y = py, h = 22, w = fw }
        return panelX, unitButtons, finishBtn, nil
    elseif game.state == config.GameState.TURN then
        -- 回合阶段，结束回合按钮紧接 Funds 下方，py 保持 40（UI 中直接使用）
        local endText = config.useChinese and "结束回合" or "End Turn"
        local ew = love.graphics.getFont():getWidth(endText) + 10
        endBtn = { y = py, h = 22, w = ew }   -- 不再多加 25，与绘制对齐
        return panelX, nil, nil, endBtn
    end
    return panelX
end

function Input.mousepressed(game, mx, my, button)
    if button ~= 1 then return end

    local dx = mx / config.SCALE
    local dy = my / config.SCALE

    if dx > 800 then
        Input.handleUI(game, dx, dy)
        return
    end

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
            if clicked:canMove() then
                game.selectedUnit = clicked
                game.movableTiles, game.moveCosts = Move.calcMovableTiles(clicked, game.units, game.turnPhase, game.currentPlayer)
            elseif not clicked.hasAttacked then
                game.selectedUnit = clicked
                game.movableTiles = {}
            end
        elseif game.selectedUnit then
            if game.selectedUnit.owner == game.currentPlayer then
                if game.movableTiles[gy] and game.movableTiles[gy][gx] then
                    local cost = game.moveCosts[gy][gx]
                    if game:requestMove(game.selectedUnit, gx, gy, cost) then
                        if network.connected then
                            network.send(string.format("MOVE %d %d %d %d", game.selectedUnit.id, gx, gy, cost), false)
                        end
                        game.selectedUnit = nil
                        game.movableTiles = {}
                    end
                elseif clicked and clicked.owner ~= game.currentPlayer and not game.selectedUnit.hasAttacked then
                    local isAdjacent = math.abs(game.selectedUnit.x - clicked.x) + math.abs(game.selectedUnit.y - clicked.y) == 1
                    if not isAdjacent then
                        Combat.performAttack(game.selectedUnit, clicked, game.units)
                        if network.connected then
                            network.send(string.format("ATTACK %d %d", game.selectedUnit.id, clicked.id), false)
                        end
                    else
                        local coop = {}
                        for _, u in ipairs(game.units) do
                            if u.owner == game.currentPlayer and not u.hasAttacked and math.abs(u.x - clicked.x) + math.abs(u.y - clicked.y) == 1 then
                                table.insert(coop, u)
                            end
                        end
                        local coopIds = {}
                        for _, u in ipairs(coop) do table.insert(coopIds, u.id) end
                        Combat.cooperativeAttack(game.selectedUnit, clicked, game.units, game.currentPlayer)
                        if network.connected and #coopIds > 0 then
                            network.send("COOP_ATTACK " .. clicked.id .. " " .. table.concat(coopIds, " "), false)
                        end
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
    local panelX, unitButtons, finishBtn, endBtn = getButtonPositions(game)

    -- 购买阶段按钮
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
                if network.connected then network.send("BUY_DONE", true) end
            else
                game.state = config.GameState.TURN
                game.currentPlayer = 1
                game:switchPlayer()
                config:setState(config.GameState.TURN)
                if network.connected then network.send("BUY_DONE", true) end
            end
        end
        return
    end

    -- 回合阶段：只有结束回合按钮
    if game.state == config.GameState.TURN then
        if #game.moveAnimations > 0 then
            game.logText = "请等待单位移动完成"
            return
        end
        if endBtn and dy >= endBtn.y and dy <= endBtn.y + endBtn.h and dx >= panelX and dx <= panelX + endBtn.w then
            game:switchPlayer()
            if network.connected then network.send("END_TURN", true) end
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