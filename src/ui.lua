-- src/ui.lua
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local UI = {}

-- 辅助：绘制一个带框的按钮，返回按钮的 y, 高度, 宽度（用于 input 定位）
local function drawButton(text, px, y, width, isHighlight)
    local h = 22   -- 统一高度
    if isHighlight then
        love.graphics.setColor(1, 1, 0)
        love.graphics.rectangle("line", px-2, y-2, width+4, h+4)
    else
        love.graphics.setColor(1, 1, 1)
    end
    love.graphics.rectangle("line", px, y, width, h)
    love.graphics.print(text, px+4, y+4)   -- 内边距
    return y, h, width   -- 返回便于外部计算
end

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
            if Map.isStartZone(x,y,1) and game.state <= config.GameState.BUY_P2 then
                love.graphics.setColor(0,0,1,0.3)
                love.graphics.rectangle("fill", rx, ry, config.TILE_SIZE-1, config.TILE_SIZE-1)
            elseif Map.isStartZone(x,y,2) and game.state == config.GameState.BUY_P2 then
                love.graphics.setColor(1,0,0,0.3)
                love.graphics.rectangle("fill", rx, ry, config.TILE_SIZE-1, config.TILE_SIZE-1)
            end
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
        -- 绘制购买完成按钮，并将 y 更新到按钮下方
        local finishText = config.useChinese and ("玩家"..game.currentPlayer.." 购买完成") or ("P"..game.currentPlayer.." Finish")
        local fw = love.graphics.getFont():getWidth(finishText) + 10
        y = y + 5  -- 留一点间距
        drawButton(finishText, px, y, fw, false)
        y = y + 25   -- 跳过按钮高度
    end
    if game.state == config.GameState.TURN then
        local phaseText = (game.turnPhase == config.TurnPhase.MOVE) and (config.useChinese and "移动阶段" or "Move") or (config.useChinese and "攻击阶段" or "Attack")
        love.graphics.print("Phase: "..phaseText, px, y)
        y = y + 25
        -- 切换攻击按钮
        local switchText = config.useChinese and "切换到攻击阶段" or "Switch to Attack"
        local sw = love.graphics.getFont():getWidth(switchText) + 10
        drawButton(switchText, px, y, sw, false)
        y = y + 25
        -- 结束回合按钮
        local endText = config.useChinese and "结束回合" or "End Turn"
        local ew = love.graphics.getFont():getWidth(endText) + 10
        drawButton(endText, px, y, ew, false)
    end
    if game.state == config.GameState.GAMEOVER and game.winner then
        love.graphics.setColor(1,1,0)
        love.graphics.print("Player "..game.winner.." wins! Press R to return menu", 300, config.WINDOW_H/2)
    end
    love.graphics.setColor(1,1,0)
    love.graphics.printf(game.logText, px, config.WINDOW_H-60, config.UI_PANEL_WIDTH-10, "left")
end

return UI