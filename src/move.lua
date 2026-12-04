-- src/move.lua
local config = require("src.config")
local Map = require("src.map")
local ModLoader = require("src.modloader")
local Move = {}

function Move.calcMovableTiles(unit, units, turnPhase, currentPlayer)
    local tiles = {}
    local costs = {}
    if not unit or not unit:canMove() or turnPhase ~= config.TurnPhase.MOVE then
        return tiles, costs
    end
    for y = 1, config.MAP_H do costs[y] = {} end
    local sx, sy = unit.x, unit.y
    costs[sy][sx] = 0
    local queue = {{x=sx, y=sy}}
    local dirs = {{0,1},{0,-1},{1,0},{-1,0}}
    while #queue > 0 do
        local cur = table.remove(queue, 1)
        local cx, cy = cur.x, cur.y
        local curCost = costs[cy][cx]
        for _, d in ipairs(dirs) do
            local nx, ny = cx+d[1], cy+d[2]
            if nx>=1 and nx<=config.MAP_W and ny>=1 and ny<=config.MAP_H then
                local terrain = Map.getTerrain(unit.map, nx, ny)
                local occ = nil
                for _, u in ipairs(units) do
                    if u.x==nx and u.y==ny then occ = u; break end
                end
                local canEnter = not (terrain == 2 and unit.def.class ~= "infantry")
                    and not (occ and occ.owner ~= unit.owner)
                if canEnter then
                    local add = terrain == 1 and ModLoader.rules.riverCost or 1
                    local newCost = curCost + add
                    if newCost <= unit.movePoints then
                        if not costs[ny][nx] or newCost < costs[ny][nx] then
                            costs[ny][nx] = newCost
                            table.insert(queue, {x=nx, y=ny})
                            if not occ and not (nx==sx and ny==sy) then
                                if not tiles[ny] then tiles[ny] = {} end
                                tiles[ny][nx] = true
                            end
                        end
                    end
                end
            end
        end
    end
    return tiles, costs
end

function Move.executeMove(unit, tx, ty, costs)
    local cost = costs[ty] and costs[ty][tx]
    if not cost then return false end
    unit.movePoints = unit.movePoints - cost
    if unit.isInBuilding then unit.isInBuilding = false end
    unit.x, unit.y = tx, ty
    if Map.getTerrain(unit.map, tx, ty) == 2 and unit.def.class == "infantry" then
        unit.isInBuilding = true
    end
    return true
end

return Move
