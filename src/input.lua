-- src/input.lua
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local Combat = require("src.combat")
local Move = require("src.move")
local Input = {}

function Input.mousepressed(game, mx, my, button)
    if button ~= 1 then return end
    if mx > config.MAP_W * config.TILE_SIZE then
        Input.handleUI(game, mx, my); return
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
                    if winner then game.winner = winner; game.state = config.GameState.GAMEOVER end
                end
            end
        end
    end
end

function Input.handleUI(game, mx, my)
    local px = config.MAP_W * config.TILE_SIZE + 10
    local y = 40
    if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
        local keys = {}
        for k, _ in pairs(UnitDefs) do table.insert(keys, k) end
        table.sort(keys)
        for _, key in ipairs(keys) do
            if my >= y and my <= y+20 and mx >= px and mx <= px+80 then
                game.selectedDef = key; return
            end
            y = y + 20
        end
        if my >= y and my <= y+20 and mx >= px and mx <= px+80 then
            if game.state == config.GameState.BUY_P1 then
                game.state = config.GameState.BUY_P2; game.currentPlayer = 2
                game.selectedUnit = nil; game.selectedDef = nil
                game.logText = config.useChinese and "玩家2 购买阶段" or "Player 2 Buy Phase"
            else
                game.state = config.GameState.TURN; game.currentPlayer = 1; game:switchPlayer()
            end
        end
    end
    if game.state == config.GameState.TURN then
        if my >= 65 and my <= 83 and mx >= px and mx <= px+90 then
            if game.turnPhase == config.TurnPhase.MOVE then
                game.turnPhase = config.TurnPhase.ATTACK; game.movableTiles = {}; game.selectedUnit = nil
                game.logText = config.useChinese and "进入攻击阶段" or "Attack phase"
            end
        end
        if my >= 90 and my <= 108 and mx >= px and mx <= px+60 then
            game:switchPlayer()
            local winner = game:checkVictory()
            if winner then game.winner = winner; game.state = config.GameState.GAMEOVER end
        end
    end
end

function Input.keypressed(game, key)
    if key == "r" then game:initGame() end
    if key == "1" then config.gameScale = "small"; game:initGame() end
    if key == "2" then config.gameScale = "medium"; game:initGame() end
    if key == "3" then config.gameScale = "large"; game:initGame() end
end

return Input