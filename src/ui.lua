-- src/ui.lua : 界面绘制模块，负责所有的视觉输出
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local UI = {}

-- 辅助：绘制右侧面板按钮
local function drawButton(text, px, py, width, isHighlight)
    local h = 22
    if isHighlight then
        love.graphics.setColor(1, 1, 0)
        love.graphics.rectangle("line", px-2, py-2, width+4, h+4)
    else
        love.graphics.setColor(1, 1, 1)
    end
    love.graphics.rectangle("line", px, py, width, h)
    love.graphics.print(text, px+4, py+4)
end

function UI.draw(game)
    love.graphics.clear(0.2, 0.2, 0.2)

    -- 全局 UI 缩放，内部坐标均为设计分辨率 1060x560
    love.graphics.push()
    love.graphics.scale(config.SCALE, config.SCALE)

    -- ========== 绘制地图（不再应用 mapScale / mapOffset） ==========
    for y = 1, config.MAP_H do
        for x = 1, config.MAP_W do
            local rx = (x-1) * 40
            local ry = (y-1) * 40
            local t = Map.getTerrain(game.map, x, y)
            if t == 1 then
                love.graphics.setColor(0.4, 0.6, 1.0)   -- 河流
            elseif t == 2 then
                love.graphics.setColor(0.6, 0.4, 0.2)   -- 建筑
            else
                love.graphics.setColor(0.2, 0.8, 0.3)   -- 陆地
            end
            love.graphics.rectangle("fill", rx, ry, 39, 39)

            -- 出生区标记
            if Map.isStartZone(x, y, 1) and game.state <= config.GameState.BUY_P2 then
                love.graphics.setColor(0, 0, 1, 0.3)
                love.graphics.rectangle("fill", rx, ry, 39, 39)
            elseif Map.isStartZone(x, y, 2) and game.state == config.GameState.BUY_P2 then
                love.graphics.setColor(1, 0, 0, 0.3)
                love.graphics.rectangle("fill", rx, ry, 39, 39)
            end

            -- 移动范围高亮
            if game.movableTiles[y] and game.movableTiles[y][x] then
                love.graphics.setColor(0.1, 1, 0.1, 0.35)
                love.graphics.rectangle("fill", rx, ry, 39, 39)
            end

            love.graphics.setColor(0, 0, 0)
            love.graphics.rectangle("line", rx, ry, 40, 40)
        end
    end

    -- 绘制单位（白色方框算子）
    love.graphics.setFont(config.mainFont)
    for _, u in ipairs(game.units) do
        local cx = (u.x-1) * 40 + 20
        local cy = (u.y-1) * 40 + 20

        -- 白色方框背景
        local ss = 24
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("fill", cx - ss/2, cy - ss/2, ss, ss)
        love.graphics.setColor(0, 0, 0)
        love.graphics.rectangle("line", cx - ss/2, cy - ss/2, ss, ss)

        -- 内部符号（民兵为空）
        if u.def.symbol ~= "" then
            love.graphics.setColor(0, 0, 0)
            love.graphics.printf(u.def.symbol, cx - ss/2, cy - ss/2 + 2, ss, "center")
        end

        -- 血量数字
        love.graphics.setColor(0, 0, 0)
        love.graphics.print(u.hp, cx - 15, cy + 15)

        -- 建筑内标记
        if u.isInBuilding then
            love.graphics.setColor(1, 1, 0)
            love.graphics.circle("line", cx, cy, 14)
        end

        -- 选中高亮
        if u == game.selectedUnit then
            love.graphics.setColor(1, 1, 0)
            love.graphics.circle("line", cx, cy, 14)
        end
    end

    -- ========== 右侧信息面板 ==========
    love.graphics.setColor(0, 0, 0, 0.7)
    local panelX = 800
    love.graphics.rectangle("fill", panelX-5, 0, 260, 560)
    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)

    local py = 10
    love.graphics.print(string.format("Funds: %d  P%d", game.funds[game.currentPlayer], game.currentPlayer), panelX, py)
    py = py + 30

    if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
        love.graphics.print("Select unit:", panelX, py)
        py = py + 20
        for key, def in pairs(UnitDefs) do
            love.graphics.setColor(def.color)
            love.graphics.rectangle("fill", panelX, py, 80, 16)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print((config.useChinese and def.nameCN or def.nameEN).." $"..def.cost, panelX, py)
            if game.selectedDef and game.selectedDef == key then
                love.graphics.setColor(1, 1, 0)
                love.graphics.rectangle("line", panelX-2, py-2, 84, 20)
            end
            py = py + 20
        end
        py = py + 5
        local finishText = config.useChinese and ("玩家"..game.currentPlayer.." 购买完成") or ("P"..game.currentPlayer.." Finish")
        local fw = love.graphics.getFont():getWidth(finishText) + 10
        drawButton(finishText, panelX, py, fw, false)
        py = py + 25
    end

    if game.state == config.GameState.TURN then
        local phaseText = (game.turnPhase == config.TurnPhase.MOVE) and (config.useChinese and "移动阶段" or "Move") or (config.useChinese and "攻击阶段" or "Attack")
        love.graphics.print("Phase: "..phaseText, panelX, py)
        py = py + 25
        local switchText = config.useChinese and "切换到攻击阶段" or "Switch to Attack"
        local sw = love.graphics.getFont():getWidth(switchText) + 10
        drawButton(switchText, panelX, py, sw, false)
        py = py + 25
        local endText = config.useChinese and "结束回合" or "End Turn"
        local ew = love.graphics.getFont():getWidth(endText) + 10
        drawButton(endText, panelX, py, ew, false)
    end

    if game.state == config.GameState.GAMEOVER and game.winner then
        love.graphics.setColor(1, 1, 0)
        love.graphics.print("Player "..game.winner.." wins! Press R to return menu", 300, 260)
    end

    love.graphics.setColor(1, 1, 0)
    love.graphics.printf(game.logText, panelX, 500, 250, "left")

    love.graphics.pop()   -- 弹出全局 UI 缩放
end

return UI