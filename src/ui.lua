-- src/ui.lua : 界面绘制（攻击范围显示，贴图支持，移除切换攻击按钮）
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local UI = {}

-- 贴图缓存
local unitImages = {}

function UI.preloadImages()
    for key, def in pairs(UnitDefs) do
        local path = "assets/unit_" .. key .. ".png"
        local ok, img = pcall(love.graphics.newImage, path)
        if ok then
            unitImages[key] = img
        else
            unitImages[key] = nil
        end
    end
end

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

    love.graphics.push()
    love.graphics.scale(config.SCALE, config.SCALE)

    -- ========== 绘制地图 ==========
    for y = 1, config.MAP_H do
        for x = 1, config.MAP_W do
            local rx = (x-1) * 40
            local ry = (y-1) * 40
            local t = Map.getTerrain(game.map, x, y)
            if t == 1 then
                love.graphics.setColor(0.4, 0.6, 1.0)
            elseif t == 2 then
                love.graphics.setColor(0.6, 0.4, 0.2)
            else
                love.graphics.setColor(0.2, 0.8, 0.3)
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

            -- 攻击范围高亮（选中己方未攻击单位时显示远程射程）
            if game.selectedUnit and game.selectedUnit.owner == game.currentPlayer
                and not game.selectedUnit.hasAttacked and game.selectedUnit.range > 0 then
                local dist = math.abs(x - game.selectedUnit.x) + math.abs(y - game.selectedUnit.y)
                if dist <= game.selectedUnit.range and dist > 0 then
                    love.graphics.setColor(1, 0.3, 0.3, 0.25)
                    love.graphics.rectangle("fill", rx, ry, 39, 39)
                end
            end

            love.graphics.setColor(0, 0, 0)
            love.graphics.rectangle("line", rx, ry, 40, 40)
        end
    end

    -- ========== 绘制单位（贴图或原始绘制） ==========
    love.graphics.setFont(config.mainFont)
    for _, u in ipairs(game.units) do
        local anim = nil
        for _, a in ipairs(game.moveAnimations) do
            if a.unit == u then anim = a; break end
        end
        local drawX, drawY
        if anim then
            local ix = anim.startX + (anim.targetX - anim.startX) * anim.progress
            local iy = anim.startY + (anim.targetY - anim.startY) * anim.progress
            drawX = (ix - 1) * 40 + 20
            drawY = (iy - 1) * 40 + 20
        else
            drawX = (u.x - 1) * 40 + 20
            drawY = (u.y - 1) * 40 + 20
        end

        local isPlayer1 = (u.owner == 1)
        local hasActed = (u.movePoints < u.speed) or u.hasAttacked

        -- 查找单位键名
        local defKey = nil
        for k, v in pairs(UnitDefs) do
            if v == u.def then defKey = k; break end
        end
        local img = unitImages[defKey]

        local ss = 24
        if img then
            local r, g, b = 1, 1, 1
            if isPlayer1 then
                if hasActed then r, g, b = 0.7, 0.7, 0.7 end
            else
                if hasActed then r, g, b = 0.85, 0.5, 0.5
                else r, g, b = 1, 0.7, 0.7 end
            end
            love.graphics.setColor(r, g, b)
            love.graphics.draw(img, drawX, drawY, 0, ss/img:getWidth(), ss/img:getHeight(),
                               img:getWidth()/2, img:getHeight()/2)
        else
            local bgColor, borderColor
            if isPlayer1 then
                if hasActed then bgColor = {0.75, 0.75, 0.75}
                else bgColor = {1, 1, 1} end
                borderColor = {0, 0, 0}
            else
                if hasActed then bgColor = {0.9, 0.65, 0.65}
                else bgColor = {0.95, 0.75, 0.75} end
                borderColor = {0.7, 0.2, 0.2}
            end
            love.graphics.setColor(bgColor)
            love.graphics.rectangle("fill", drawX - ss/2, drawY - ss/2, ss, ss)
            love.graphics.setColor(borderColor)
            love.graphics.rectangle("line", drawX - ss/2, drawY - ss/2, ss, ss)
            if u.def.symbol ~= "" then
                love.graphics.setColor(0, 0, 0)
                love.graphics.printf(u.def.symbol, drawX - ss/2, drawY - ss/2 + 2, ss, "center")
            end
        end

        love.graphics.setColor(0, 0, 0)
        love.graphics.print(u.hp, drawX - 15, drawY + 15)
        if u.isInBuilding then
            love.graphics.setColor(1, 1, 0)
            love.graphics.circle("line", drawX, drawY, 14)
        end
        if u == game.selectedUnit then
            love.graphics.setColor(1, 1, 0)
            love.graphics.circle("line", drawX, drawY, 14)
        end
    end

    -- ========== 右侧信息面板（移除切换攻击按钮） ==========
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
        -- 不再显示阶段文字，直接放置结束回合按钮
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

    love.graphics.pop()
end

return UI