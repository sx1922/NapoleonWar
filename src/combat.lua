-- src/combat.lua : 攻击逻辑（火炮直射限制，规则可被模组覆盖）
local Map = require("src.map")
local ModLoader = require("src.modloader")

local function getRules()
  return ModLoader.rules
end

local function guardOnRiver(unit)
  local rules = getRules()
  if rules.guardRiverBonus <= 0 then return false end
  return (unit.def.guardRiver or unit.def.nameCN == "近卫军")
      and Map.getTerrain(unit.map, unit.x, unit.y) == 1
end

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

local Audio = require("src.audio")

local Combat = {}

-- ===== 只读结算测算（预览与实战共用同一份算式，保证数值一致；不修改任何状态） =====

-- 远程攻击测算：返回 { ok, reason, dmg }
-- reason: "range" 射程外 | "river" 河中禁射 | "building" 炮兵禁攻建筑 | "los" 视线受阻 | "nodmg" 无伤害
local function rangedPlan(attacker, defender, units)
    local rules = getRules()
    if attacker.range <= 0 then return { ok = false, reason = "range" } end
    local dist = getDistance(attacker.x, attacker.y, defender.x, defender.y)
    if dist > attacker.range then return { ok = false, reason = "range" } end

    -- 攻击者在河流中不能远程攻击（可由规则关闭）
    if rules.riverBlocksRanged and Map.getTerrain(attacker.map, attacker.x, attacker.y) == 1 then
        return { ok = false, reason = "river" }
    end

    -- 火炮不能攻击建筑内单位
    if attacker.def.class == "artillery" and defender.isInBuilding then
        return { ok = false, reason = "building" }
    end

    -- 直射限制：路径上有任何单位（除攻击者和目标）则无法攻击（可由规则关闭）
    if rules.lineOfSight then
        local lineCells = getLineCells(attacker.x, attacker.y, defender.x, defender.y)
        for _, cell in ipairs(lineCells) do
            for _, u in ipairs(units) do
                if u.x == cell.x and u.y == cell.y and u ~= attacker and u ~= defender then
                    return { ok = false, reason = "los" }
                end
            end
        end
    end

    local dmg = attacker.rangeDmgTable[dist] or 0
    if dmg == 0 then return { ok = false, reason = "nodmg" } end

    -- 目标掩体减免
    if defender.isInBuilding then dmg = math.max(0, dmg - rules.buildingCover) end
    return { ok = true, ranged = true, dmg = dmg }
end

-- 近战协同测算：返回 { ok, reason, dmg, counter, coop = {参与单位} }
local function coopPlan(attacker, defender, units, currentPlayer)
    local rules = getRules()
    local coop = {}
    for _, u in ipairs(units) do
        if u.owner == currentPlayer and not u.hasAttacked and isAdjacent(u.x, u.y, defender.x, defender.y) then
            table.insert(coop, u)
        end
    end
    if #coop == 0 then return { ok = false, reason = "no_attacker" } end

    local totalDmg = 0
    for _, u in ipairs(coop) do
        local dmg = u.melee
        if guardOnRiver(u) then dmg = dmg + rules.guardRiverBonus end
        totalDmg = totalDmg + dmg
    end
    if defender.isInBuilding then totalDmg = math.max(0, totalDmg - rules.buildingCover) end

    local counter = defender.melee
    if guardOnRiver(defender) then counter = counter + rules.guardRiverBonus end
    return { ok = true, ranged = false, dmg = totalDmg, counter = counter, coop = coop }
end

-- 攻击测算入口（供 UI 预览）：相邻走协同，否则走远程
function Combat.resolveAttack(attacker, defender, units, currentPlayer)
    if not attacker or not defender then return { ok = false, reason = "invalid" } end
    if isAdjacent(attacker.x, attacker.y, defender.x, defender.y) then
        return coopPlan(attacker, defender, units, currentPlayer)
    end
    return rangedPlan(attacker, defender, units)
end

function Combat.performAttack(attacker, defender, units)
    local isRanged = not isAdjacent(attacker.x, attacker.y, defender.x, defender.y)
    Audio.play(isRanged and "attack" or "hit")

    if isRanged then
        -- 校验与伤害全部来自共用的只读测算（行为与既有版本一致）
        local plan = rangedPlan(attacker, defender, units)
        if not plan.ok then return end

        defender.hp = defender.hp - plan.dmg
        if defender.hp <= 0 then
            defender._dead = true
            defender._killer = attacker
        end

    else
        -- 近战（1v1，含反击）
        local rules = getRules()
        local melee = attacker.melee
        if guardOnRiver(attacker) then melee = melee + rules.guardRiverBonus end
        local finalDmg = melee
        if defender.isInBuilding then finalDmg = math.max(0, finalDmg - rules.buildingCover) end
        defender.hp = defender.hp - finalDmg

        local counter = defender.melee
        if guardOnRiver(defender) then counter = counter + rules.guardRiverBonus end
        if attacker.isInBuilding then counter = math.max(0, counter - rules.buildingCover) end
        attacker.hp = attacker.hp - counter

        if defender.hp <= 0 then
            defender._dead = true
            defender._killer = attacker
        end
        if attacker.hp <= 0 then
            attacker._dead = true
            attacker._killer = defender
        end
    end

    attacker.hasAttacked = true
end

function Combat.cooperativeAttack(attacker, defender, units, currentPlayer)
    local rules = getRules()
    if not isAdjacent(attacker.x, attacker.y, defender.x, defender.y) then
        Combat.performAttack(attacker, defender, units)
        return
    end

    -- 协同结算同样来自共用测算（参与单位、总伤害、反击与既有版本一致）
    local plan = coopPlan(attacker, defender, units, currentPlayer)
    if not plan.ok then return end

    local coop = plan.coop
    for _, u in ipairs(coop) do
        u.hasAttacked = true
    end

    defender.hp = defender.hp - plan.dmg

    local counter = plan.counter
    local each = math.floor(counter / #coop)
    local rem = counter % #coop
    for i, u in ipairs(coop) do
        local taken = each + (i <= rem and 1 or 0)
        if u.isInBuilding then taken = math.max(0, taken - rules.buildingCover) end
        u.hp = u.hp - taken
    end

    for _, u in ipairs(coop) do
        if u.hp <= 0 then u._dead = true; u._killer = defender end
    end
    if defender.hp <= 0 then defender._dead = true; defender._killer = coop[1] end
end

return Combat