-- src/combat.lua
local Map = require("src.map")

local function getDistance(x1,y1,x2,y2)
    return math.abs(x1-x2) + math.abs(y1-y2)
end

local function isAdjacent(x1,y1,x2,y2)
    return getDistance(x1,y1,x2,y2) == 1
end

local Combat = {}

function Combat.performAttack(attacker, defender)
    local isRanged = not isAdjacent(attacker.x, attacker.y, defender.x, defender.y)
    if isRanged then
        if attacker.range <= 0 then return end
        local dist = getDistance(attacker.x, attacker.y, defender.x, defender.y)
        if dist > attacker.range then return end
        if Map.getTerrain(attacker.map, attacker.x, attacker.y) == 1 then return end
        if attacker.def.class == "artillery" and defender.isInBuilding then return end
        local dmg = attacker.rangeDmgTable[dist] or 0
        if dmg == 0 then return end
        if defender.isInBuilding then dmg = math.max(0, dmg - 10) end
        defender.hp = defender.hp - dmg
    else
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
    end
    attacker.hasAttacked = true
    if defender.hp <= 0 then defender._dead = true end
    if attacker.hp <= 0 then attacker._dead = true end
end

function Combat.cooperativeAttack(attacker, defender, units, currentPlayer)
    if not isAdjacent(attacker.x, attacker.y, defender.x, defender.y) then
        Combat.performAttack(attacker, defender)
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
        if u.def.nameCN == "近卫军" and Map.getTerrain(u.map, u.x, u.y) == 1 then dmg = dmg + 10 end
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