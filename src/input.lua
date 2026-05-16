-- src/input.lua : 输入处理，包含 BOT 购买完成触发和网络消息发送
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local Combat = require("src.combat")
local Move = require("src.move")
local AI = require("src.ai")
local network = _G.network
local Input = {}

-- 辅助函数：计算按钮位置
local function getButtonPositions(game)
    local px = config.MAP_W * config.TILE_SIZE + 10
    local y = 10 + 30
    local finishBtn, switchBtn, endBtn = nil, nil, nil
    if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
        y = y + 20
        local unitButtons = {}
        local unitY = y
        for key, _ in pairs(UnitDefs) do
            table.insert(unitButtons, {key = key, y = unitY, h = 20, w = 80})
            unitY = unitY + 20
        end
        y = unitY + 5
        local finishText = config.useChinese and ("玩家"..game.currentPlayer.." 购买完成") or ("P"..game.currentPlayer.." Finish")
        local fw = love.graphics.getFont():getWidth(finishText) + 10
        finishBtn = { y = y, h = 22, w = fw }
        return px, unitButtons, finishBtn, nil, nil
    elseif game.state == config.GameState.TURN then
        y = y + 25
        local switchText = config.useChinese and "切换到攻击阶段" or "Switch to Attack"
        local sw = love.graphics.getFont():getWidth(switchText) + 10
        switchBtn = { y = y, h = 22, w = sw }
        y = y + 25
        local endText = config.useChinese and "结束回合" or "End Turn"
        local ew = love.graphics.getFont():getWidth(endText) + 10
        endBtn = { y = y, h = 22, w = ew }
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
                    -- 记录攻击前血量
                    local prevHPs = {}
                    for _, u in ipairs(game.units) do prevHPs[u.id] = u.hp end
                    Combat.cooperativeAttack(game.selectedUnit, clicked, game.units, game.currentPlayer)
                    -- 发送攻击结果
                    if network.connected then
                        local isAdjacent = math.abs(game.selectedUnit.x - clicked.x) + math.abs(game.selectedUnit.y - clicked.y) == 1
                        if not isAdjacent then
                            -- 远程攻击
                            local dmg = prevHPs[clicked.id] - clicked.hp
                            local counter = prevHPs[game.selectedUnit.id] - game.selectedUnit.hp
                            network.send(string.format("ATTACK %d %d %d %d", game.selectedUnit.id, clicked.id, dmg, counter))
                        else
                            -- 协同攻击
                            local coop = {}
                            for _, u in ipairs(game.units) do
                                if u.owner == game.currentPlayer and not u.hasAttacked and math.abs(u.x - clicked.x) + math.abs(u.y - clicked.y) == 1 then
                                    table.insert(coop, u)
                                end
                            end
                            local totalDmg = prevHPs[clicked.id] - clicked.hp
                            local msg = string.format("COOP_ATTACK %d %d %d", clicked.id, totalDmg, #coop)
                            for _, u in ipairs(coop) do
                                local taken = prevHPs[u.id] - u.hp
                                msg = msg .. " " .. u.id .. " " .. taken
                            end
                            network.send(msg)
                        end
                    end
                    -- 清理死亡单位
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

    -- 购买阶段按钮
    if (game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2) and unitButtons then
        for _, btn in ipairs(unitButtons) do
            if my >= btn.y and my <= btn.y + btn.h and mx >= px and mx <= px + btn.w then
                game.selectedDef = btn.key
                return
            end
        end
        if finishBtn and my >= finishBtn.y and my <= finishBtn.y + finishBtn.h and mx >= px and mx <= px + finishBtn.w then
            if game.state == config.GameState.BUY_P1 then
                -- 玩家1购买完成
                game.state = config.GameState.BUY_P2
                game.currentPlayer = 2
                game.selectedUnit = nil
                game.selectedDef = nil
                game.logText = config.useChinese and "玩家2 购买阶段" or "Player 2 Buy Phase"
                config:setState(config.GameState.BUY_P2)
                -- BOT模式：自动为AI购买并进入回合
                if config.isBotGame then
                    AI.buy(game)
                    game.state = config.GameState.TURN
                    game.currentPlayer = 1
                    game:switchPlayer()
                    config:setState(config.GameState.TURN)
                end
            else
                -- 玩家2购买完成（普通热座）
                game.state = config.GameState.TURN
                game.currentPlayer = 1
                game:switchPlayer()
                config:setState(config.GameState.TURN)
                -- 联机模式下发送完成消息
                if network.connected then network.send("BUY_DONE") end
            end
        end
        return
    end

    -- 回合按钮
    if game.state == config.GameState.TURN then
        if switchBtn and my >= switchBtn.y and my <= switchBtn.y + switchBtn.h and mx >= px and mx <= px + switchBtn.w then
            if game.turnPhase == config.TurnPhase.MOVE then
                game.turnPhase = config.TurnPhase.ATTACK
                game.movableTiles = {}
                game.selectedUnit = nil
                game.logText = config.useChinese and "进入攻击阶段" or "Attack phase"
                if network.connected then network.send("SWITCH_PHASE") end
            end
        end
        if endBtn and my >= endBtn.y and my <= endBtn.y + endBtn.h and mx >= px and mx <= px + endBtn.w then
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