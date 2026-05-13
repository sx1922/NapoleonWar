-- src/map.lua
local config = require("src.config")
local Map = {}

function Map.generate()
    local map = {}
    for y = 1, config.MAP_H do
        map[y] = {}
        for x = 1, config.MAP_W do
            map[y][x] = 0
        end
    end
    -- 预设河流
    for x = 5, 7 do map[6][x] = 1; map[7][x] = 1 end
    for y = 8, 10 do map[y][9] = 1 end
    -- 预设建筑
    map[4][10] = 2
    map[11][10] = 2
    return map
end

function Map.getTerrain(map, x, y)
    if x<1 or x>config.MAP_W or y<1 or y>config.MAP_H then return 0 end
    return map[y][x]
end

function Map.isStartZone(x, y, player)
    if player == 1 then
        return x>=1 and x<=4 and y>=1 and y<=config.MAP_H
    else
        return x>=config.MAP_W-3 and x<=config.MAP_W and y>=1 and y<=config.MAP_H
    end
end

return Map