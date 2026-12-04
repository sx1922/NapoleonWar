-- src/ai.lua : BOT 决策模块（内置简单AI，支持模组自定义AI）
local config = require("src.config")
local Map = require("src.map")
local Move = require("src.move")
local Combat = require("src.combat")
local UnitDefs = require("src.unitdefs")
local ModLoader = require("src.modloader")

local AI = {}
AI.step = 0          -- 当前步骤：1=buy, 2=move, 3=attack, 4=end
AI.timer = 0         -- 延迟计时器
AI.delay = 0.5       -- 每个动作间隔秒数

-- 重置状态
function AI.reset()
    AI.step = 0
    AI.timer = 0
    AI.customFailed = false
    AI.delay = config.aiDelay or 0.5
end

-- 购买阶段：随机购买单位，直到资金不够或买满4个
function AI.buy(game)
    local funds = game.funds[2]
    local unitsPlaced = 0
    -- 随机顺序尝试购买
    local keys = {}
    for k, _ in pairs(UnitDefs) do table.insert(keys, k) end
    -- 洗牌
    for i = #keys, 2, -1 do
        local j = love.math.random(i)
        keys[i], keys[j] = keys[j], keys[i]
    end
    for _, key in ipairs(keys) do
        local def = UnitDefs[key]
        if funds >= def.cost and unitsPlaced < 4 then
            -- 在出生区随机找空格
            local attempts = 0
            while attempts < 50 do
                local x = love.math.random(config.MAP_W - 3, config.MAP_W)
                local y = love.math.random(1, config.MAP_H)
                if Map.isStartZone(x, y, 2) and not game:getUnitAt(x, y) then
                    if Map.getTerrain(game.map, x, y) ~= 2 or def.class == "infantry" then
                        game:buyUnit(key, x, y)
                        funds = funds - def.cost
                        unitsPlaced = unitsPlaced + 1
                        break
                    end
                end
                attempts = attempts + 1
            end
        end
    end
    -- 自动完成购买，切换到回合
    game.state = config.GameState.TURN
    game.currentPlayer = 1
    game:switchPlayer()    -- 玩家1先手，但AI是玩家2，需要等玩家1完成后再动
end

-- 目标感知（P1）：防守型 AI 的防守锚点（关卡目标格，如桥头）与其距离
local function focusAnchor(game, unit)
    local focus = game.aiFocus
    if not focus or focus.mode ~= "defensive" or not focus.tiles or #focus.tiles == 0 then
        return nil
    end
    local best, bestDist = nil, math.huge
    for _, t in ipairs(focus.tiles) do
        local d = math.abs(unit.x - t.x) + math.abs(unit.y - t.y)
        if d < bestDist then bestDist, best = d, t end
    end
    return best, bestDist
end

-- 移动阶段：每个AI单位向最近敌人移动一步（使用动画）
-- 防守型（game.aiFocus）改为：无近敌时回防目标格、已在目标格则驻守；炮兵始终与敌人保持距离
function AI.move(game)
    local myUnits = {}
    for _, u in ipairs(game.units) do
        if u.owner == 2 and u:canMove() then
            table.insert(myUnits, u)
        end
    end
    -- 找所有敌人
    local enemyUnits = {}
    for _, u in ipairs(game.units) do
        if u.owner == 1 then
            table.insert(enemyUnits, u)
        end
    end
    if #enemyUnits == 0 then return end

    for _, unit in ipairs(myUnits) do
        -- 找最近敌人
        local nearest = nil
        local minDist = math.huge
        for _, enemy in ipairs(enemyUnits) do
            local d = math.abs(unit.x - enemy.x) + math.abs(unit.y - enemy.y)
            if d < minDist then
                minDist = d
                nearest = enemy
            end
        end
        if nearest then
            -- 计算可达格子
            local tiles, costs = Move.calcMovableTiles(unit, game.units, config.TurnPhase.MOVE, 2)
            -- 目标点：默认追击最近敌人；防守型在无敌情压力时回防锚点（炮兵始终偏向锚点/远距）
            local tx, ty = nearest.x, nearest.y
            local artillery = unit.def.class == "artillery"
            local anchor, anchorDist = focusAnchor(game, unit)
            if anchor and (minDist > 2 or artillery) then
                tx, ty = anchor.x, anchor.y
            end
            -- 已在锚点且无近敌：原地驻守（避免来回蹭动）
            local hold = anchor and anchorDist == 0 and minDist > 2
            if not hold then
                local bestTile = nil
                local bestDist = math.huge
                for y, row in pairs(tiles) do
                    for x, _ in pairs(row) do
                        local d = math.abs(x - tx) + math.abs(y - ty)
                        if artillery then
                            -- 炮兵避免被贴身：靠近敌人的格子加权
                            local de = math.abs(x - nearest.x) + math.abs(y - nearest.y)
                            if de < 2 then d = d + 10 end
                        end
                        if d < bestDist then
                            bestDist = d
                            bestTile = {x = x, y = y}
                        end
                    end
                end
                if bestTile then
                    local cost = costs[bestTile.y] and costs[bestTile.y][bestTile.x]
                    if cost then
                        -- 使用动画移动
                        game:requestMove(unit, bestTile.x, bestTile.y, cost)
                    end
                end
            end
        end
    end
end

-- 攻击阶段：每个AI单位如果有射程内的敌人就攻击
function AI.attack(game)
    local myUnits = {}
    for _, u in ipairs(game.units) do
        if u.owner == 2 and not u.hasAttacked then
            table.insert(myUnits, u)
        end
    end
    for _, unit in ipairs(myUnits) do
        -- 查找射程内敌人
        for _, enemy in ipairs(game.units) do
            if enemy.owner == 1 then
                local dist = math.abs(unit.x - enemy.x) + math.abs(unit.y - enemy.y)
                local canAttack = false
                if unit.range > 0 and dist <= unit.range then
                    canAttack = true
                elseif dist == 1 then
                    canAttack = true
                end
                if canAttack then
                    Combat.performAttack(unit, enemy, game.units)
                    -- 清理死亡单位
                    game:cleanupDead()
                    break   -- 每个单位只攻击一次
                end
            end
        end
    end
end

-- 结束回合
function AI.endTurn(game)
    game:switchPlayer()
end

-- 在update中调用，分步执行（模组提供自定义AI时优先使用自定义AI）
function AI.update(game, dt)
    -- 只在AI回合且游戏状态为TURN时运行
    if game.state ~= config.GameState.TURN or game.currentPlayer ~= 2 then return end
    if not config.isBotGame then return end

    -- 如果有移动动画正在播放，则等待，防止 AI 在动画期间误操作
    if #game.moveAnimations > 0 then return end

    local custom = ModLoader:getCustomAI()

    AI.timer = AI.timer + dt
    if AI.timer < (config.aiDelay or AI.delay) then return end
    AI.timer = 0

    -- 自定义 AI：以 (game, dt) 调用，出错则退回内置 AI
    if custom and not AI.customFailed then
        local fn = type(custom) == "function" and custom or custom.update
        if fn then
            local ok, err = pcall(fn, game, dt)
            if ok then
                return
            else
                AI.customFailed = true
                print("[AI] 自定义AI出错，退回内置AI: " .. tostring(err))
            end
        else
            AI.customFailed = true
        end
    end

    if AI.step == 0 then
        -- 开始AI回合，清空选择
        game.selectedUnit = nil
        game.movableTiles = {}
        AI.step = 1
    elseif AI.step == 1 then
        -- 移动
        AI.move(game)
        -- 检查是否有单位可攻击，有则进入攻击阶段，否则直接结束
        local canAttack = false
        for _, u in ipairs(game.units) do
            if u.owner == 2 and not u.hasAttacked then
                for _, e in ipairs(game.units) do
                    if e.owner == 1 then
                        local dist = math.abs(u.x - e.x) + math.abs(u.y - e.y)
                        if (u.range > 0 and dist <= u.range) or dist == 1 then
                            canAttack = true
                            break
                        end
                    end
                end
                if canAttack then break end
            end
        end
        if canAttack then
            AI.step = 2
        else
            AI.step = 3
        end
    elseif AI.step == 2 then
        -- 攻击
        AI.attack(game)
        AI.step = 3
    elseif AI.step == 3 then
        -- 结束回合
        AI.endTurn(game)
        AI.step = 0
        -- 检查胜负
        local winner = game:checkVictory()
        if winner then
            game:setGameOver(winner)
        end
    end
end

return AI