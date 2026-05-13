-- src/ui.lua
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local UI = {}

function UI.draw(game)
    love.graphics.clear(0.2, 0.2, 0.2)
    -- 地图
    for y = 1, config.MAP_H do
        for x = 1, config.MAP_W do
            local rx = (x-1)*config.TILE_SIZE
            local ry = (y-1)*config.TILE_SIZE
            local t = Map.getTerrain(game.map, x, y)
            if t == 1 then love.graphics.setColor(0.4,0.6,1)
            elseif t == 2 then love.graphics.setColor(0.6,0.4,0.2)
            else love.graphics.setColor(0.2,0.8,0.3) end
            love.graphics.rectangle("fill", rx, ry, config.TILE_SIZE-1, config.TILE_SIZE-1)
            -- 出生区
            if Map.isStartZone(x,y,1) and game.state <= config.GameState.BUY_P2 then
                love.graphics.setColor(0,0,1,0.3)
                love.graphics.rectangle("fill", rx, ry, config.TILE_SIZE-1, config.TILE_SIZE-1)
            elseif Map.isStartZone(x,y,2) and game.state == config.GameState.BUY_P2 then
                love.graphics.setColor(1,0,0,0.3)
                love.graphics.rectangle("fill", rx, ry, config.TILE_SIZE-1, config.TILE_SIZE-1)
            end
            -- 移动高亮
            if game.movableTiles[y] and game.movableTiles[y][x] then
                love.graphics.setColor(0.1,1,0.1,0.35)
                love.graphics.rectangle("fill", rx, ry, config.TILE_SIZE-1, config.TILE_SIZE-1)
            end
            love.graphics.setColor(0,0,0)
            love.graphics.rectangle("line", rx, ry, config.TILE_SIZE, config.TILE_SIZE)
        end
    end
    -- 单位
    love.graphics.setFont(config.mainFont)
    for _, u in ipairs(game.units) do
        local cx = (u.x-1)*config.TILE_SIZE + config.TILE_SIZE/2
        local cy = (u.y-1)*config.TILE_SIZE + config.TILE_SIZE/2
        love.graphics.setColor(u.def.color)
        love.graphics.circle("fill", cx, cy, config.TILE_SIZE/3)
        love.graphics.setColor(0,0,0)
        love.graphics.circle("line", cx, cy, config.TILE_SIZE/3)
        love.graphics.setColor(1,1,1)
        if u.def.symbol then
            love.graphics.printf(u.def.symbol, cx-16, cy-10, 32, "center")
        end
        love.graphics.print(u.hp, cx-15, cy+2)
        if u.isInBuilding then
            love.graphics.setColor(1,1,0)
            love.graphics.circle("line", cx, cy, config.TILE_SIZE/2.8)
        end
        if u == game.selectedUnit then
            love.graphics.setColor(1,1,0)
            love.graphics.circle("line", cx, cy, config.TILE_SIZE/2.5)
        end
    end
    -- 右侧面板
    love.graphics.setColor(0,0,0,0.7)
    local px = config.MAP_W * config.TILE_SIZE + 10
    love.graphics.rectangle("fill", px-5, 0, config.UI_PANEL_WIDTH, config.WINDOW_H)
    love.graphics.setColor(1,1,1)
    local y = 10
    love.graphics.print(string.format("Funds: %d  P%d", game.funds[game.currentPlayer], game.currentPlayer), px, y)
    y = y + 30
    if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
        love.graphics.print("Select unit:", px, y)
        y = y + 20
        for key, def in pairs(UnitDefs) do
            love.graphics.setColor(def.color)
            love.graphics.rectangle("fill", px, y, 80, 16)
            love.graphics.setColor(1,1,1)
            love.graphics.print((config.useChinese and def.nameCN or def.nameEN).." $"..def.cost, px, y)
            if game.selectedDef and game.selectedDef == key then
                love.graphics.setColor(1,1,0)
                love.graphics.rectangle("line", px-2, y-2, 84, 20)
            end
            y = y + 20
        end
        love.graphics.setColor(1,1,1)
        love.graphics.print("P"..game.currentPlayer.." Finish", px, y)
        love.graphics.rectangle("line", px, y, 80, 20)
        y = y + 30
    end
    if game.state == config.GameState.TURN then
        local ph = game.turnPhase == config.TurnPhase.MOVE and "Move" or "Attack"
        love.graphics.print("Phase: "..ph, px, y)
        y = y + 25
        love.graphics.print("Switch to Attack", px, y)
        love.graphics.rectangle("line", px, y, 90, 18)
        y = y + 25
        love.graphics.print("End Turn", px, y)
        love.graphics.rectangle("line", px, y, 60, 18)
    end
    love.graphics.setColor(1,1,0)
    love.graphics.printf(game.logText, px, config.WINDOW_H-60, config.UI_PANEL_WIDTH-10, "left")
    if game.winner then
        love.graphics.setColor(1,1,0)
        love.graphics.print("Player "..game.winner.." wins!", 300, config.WINDOW_H/2)
    end
end

return UI