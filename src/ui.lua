-- src/ui.lua
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local UI = {}

-- 辅助：绘制带框按钮
local function drawButton(text, px, y, width, isHighlight)
    local h = 22
    if isHighlight then
        love.graphics.setColor(1, 1, 0)
        love.graphics.rectangle("line", px-2, y-2, width+4, h+4)
    else
        love.graphics.setColor(1, 1, 1)
    end
    love.graphics.rectangle("line", px, y, width, h)
    love.graphics.print(text, px+4, y+4)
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

        -- 白色方框算子背景（北约风格）
        local symbolSize = 24
        local sx = cx - symbolSize/2
        local sy = cy - symbolSize/2
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("fill", sx, sy, symbolSize, symbolSize)
        love.graphics.setColor(0, 0, 0)
        love.graphics.rectangle("line", sx, sy, symbolSize, symbolSize)

        -- 内部符号（民兵为空，不绘制）
        if u.def.symbol ~= "" then
            love.graphics.setColor(0, 0, 0)
            love.graphics.printf(u.def.symbol, sx, sy + 2, symbolSize, "center")
        end

        -- 血量数字
        love.graphics.setColor(0, 0, 0)
        love.graphics.print(u.hp, cx-15, cy+15)

        -- 建筑内标记
        if u.isInBuilding then
            love.graphics.setColor(1,1,0)
            love.graphics.circle("line", cx, cy, config.TILE_SIZE/2.8)
        end

        -- 选中高亮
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
        y = y + 5
        local finishText = config.useChinese and ("玩家"..game.currentPlayer.." 购买完成") or ("P"..game.currentPlayer.." Finish")
        local fw = love.graphics.getFont():getWidth(finishText) + 10
        drawButton(finishText, px, y, fw, false)
        y = y + 25
    end
    if game.state == config.GameState.TURN then
        local phaseText = (game.turnPhase == config.TurnPhase.MOVE) and (config.useChinese and "移动阶段" or "Move") or (config.useChinese and "攻击阶段" or "Attack")
        love.graphics.print("Phase: "..phaseText, px, y)
        y = y + 25
        local switchText = config.useChinese and "切换到攻击阶段" or "Switch to Attack"
        local sw = love.graphics.getFont():getWidth(switchText) + 10
        drawButton(switchText, px, y, sw, false)
        y = y + 25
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