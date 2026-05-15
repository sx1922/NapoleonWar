local Map = require("src.map")

local function getDistance(x1, y1, x2, y2)
    return math.abs(x1 - x2) + math.abs(y1 - y2)
end

local function isAdjacent(x1, y1, x2, y2)
    return getDistance(x1, y1, x2, y2) == 1
end

-- 直线路径格子（不包含起点，包含终点）
local function getLineCells(x1, y1, x2, y2)
    local cells = {}
    local dx = x2 - x1
    local dy = y2 - y1
    local steps = math.max(math.abs(dx), math.abs(dy))
    if steps == 0 then return cells end
    for i = 1, steps do
        local x = x1 + math.floor(i * dx / steps + 0.5)
        local y = y1 + math.floor(i * dy / steps + 0.5)
        table.insert(cells, {x = x, y = y})
    end
    return cells
end

local Combat = {}

function Combat.performAttack(attacker, defender, units)
    local isRanged = not isAdjacent(attacker.x, attacker.y, defender.x, defender.y)

    if isRanged then
        if attacker.range <= 0 then return end
        local dist = getDistance(attacker.x, attacker.y, defender.x, defender.y)
        if dist > attacker.range then return end

        -- 攻击者在河流中不能远程攻击
        if Map.getTerrain(attacker.map, attacker.x, attacker.y) == 1 then return end

        -- 火炮不能攻击建筑内单位
        if attacker.def.class == "artillery" and defender.isInBuilding then return end

        local dmg = attacker.rangeDmgTable[dist] or 0
        if dmg == 0 then return end

        -- 友军误伤：检查路径上的己方单位（不包括攻击者和目标）
        local lineCells = getLineCells(attacker.x, attacker.y, defender.x, defender.y)
        for _, cell in ipairs(lineCells) do
            for _, u in ipairs(units) do
                if u.x == cell.x and u.y == cell.y then
                    if u.owner == attacker.owner and u ~= attacker and u ~= defender then
                        local friendDmg = dmg
                        if u.isInBuilding then
                            friendDmg = math.max(0, friendDmg - 10)
                        end
                        u.hp = u.hp - friendDmg
                        if u.hp <= 0 then
                            u._dead = true
                        end
                    end
                end
            end
        end

        -- 目标伤害
        local targetDmg = dmg
        if defender.isInBuilding then targetDmg = math.max(0, targetDmg - 10) end
        defender.hp = defender.hp - targetDmg
        if defender.hp <= 0 then defender._dead = true end

    else
        -- 近战
        local melee = attacker.melee
        if attacker.def.nameCN == "近卫军" and Map.getTerrain(attacker.map, attacker.x, attacker.y) == 1 then
            melee = melee + 10
        end
        local finalDmg = melee
        if defender.isInBuilding then finalDmg = math.max(0, finalDmg - 10) end
        defender.hp = defender.hp - finalDmg

        local counter = defender.melee
        if defender.def.nameCN == "近卫军" and Map.getTerrain(defender.map, defender.x, defender.y) == 1 then
            counter = counter + 10
        end
        if attacker.isInBuilding then counter = math.max(0, counter - 10) end
        attacker.hp = attacker.hp - counter

        if defender.hp <= 0 then defender._dead = true end
        if attacker.hp <= 0 then attacker._dead = true end
    end

    attacker.hasAttacked = true
end

function Combat.cooperativeAttack(attacker, defender, units, currentPlayer)
    if not isAdjacent(attacker.x, attacker.y, defender.x, defender.y) then
        Combat.performAttack(attacker, defender, units)
        return
    end

    local coop = {}
    for _, u in ipairs(units) do
        if u.owner == currentPlayer and not u.hasAttacked and isAdjacent(u.x, u.y, defender.x, defender.y) then
            table.insert(coop, u)
        end
    end
    if #coop == 0 then return end

    local totalDmg = 0
    for _, u in ipairs(coop) do
        local dmg = u.melee
        if u.def.nameCN == "近卫军" and Map.getTerrain(u.map, u.x, u.y) == 1 then
            dmg = dmg + 10
        end
        totalDmg = totalDmg + dmg
        u.hasAttacked = true
    end

    if defender.isInBuilding then totalDmg = math.max(0, totalDmg - 10) end
    defender.hp = defender.hp - totalDmg

    local counter = defender.melee
    if defender.def.nameCN == "近卫军" and Map.getTerrain(defender.map, defender.x, defender.y) == 1 then
        counter = counter + 10
    end
    local each = math.floor(counter / #coop)
    local rem = counter % #coop
    for i, u in ipairs(coop) do
        local taken = each + (i <= rem and 1 or 0)
        if u.isInBuilding then taken = math.max(0, taken - 10) end
        u.hp = u.hp - taken
    end

    for _, u in ipairs(coop) do
        if u.hp <= 0 then u._dead = true end
    end
    if defender.hp <= 0 then defender._dead = true end
end

return Combat