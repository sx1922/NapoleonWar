-- src/map.lua : 地图生成（内置多张地图 + 模组自定义地图，支持居中与自定义尺寸）
local config = require("src.config")
local Map = {}

-- 内置经典图（20x14）
local function classicGrid()
  local rows = {}
  local w, h = 20, 14
  for y = 1, h do
    rows[y] = {}
    for x = 1, w do rows[y][x] = 0 end
  end
  for x = 5, 7 do rows[6][x] = 1; rows[7][x] = 1 end
  for y = 8, 10 do rows[y][9] = 1 end
  rows[4][10] = 2
  rows[11][10] = 2
  return rows
end

-- 字符串行（0=空地 1=河流 2=建筑）→ 数字网格
local function parseRows(rows)
  local grid = {}
  for y, line in ipairs(rows) do
    local r = {}
    for x = 1, #line do
      local c = line:sub(x, x)
      r[x] = (c == "1" and 1) or (c == "2" and 2) or 0
    end
    grid[y] = r
  end
  return grid
end

-- ========== 地图构造辅助（史实大地图使用；地形只能取 0=空地 / 1=河流 / 2=建筑） ==========
local function blankGrid(cols, rows)
  local g = {}
  for y = 1, rows do
    g[y] = {}
    for x = 1, cols do g[y][x] = 0 end
  end
  return g
end

local function fillRect(g, x0, y0, x1, y1, t)
  for y = y0, y1 do
    local row = g[y]
    if row then
      for x = x0, x1 do
        if row[x] then row[x] = t end
      end
    end
  end
end

local function putTile(g, x, y, t)
  if g[y] and g[y][x] then g[y][x] = t end
end

-- ========== 史实战役地图（大地图：超出视口，由战场相机整图适配 + 放大查看局部） ==========

-- 奥斯特里茨 1805（32×20）：中部戈尔巴赫溪（竖向水道，三座桥）分割战场，
-- 东侧普拉岑高地村落群，溪西索科尔尼茨、溪东特尔尼茨农舍，两翼开阔
local function austerlitzGrid()
  local g = blankGrid(32, 20)
  fillRect(g, 11, 4, 11, 17, 1)   -- 戈尔巴赫溪
  putTile(g, 11, 6, 2)            -- 北桥
  putTile(g, 11, 11, 2)           -- 中桥
  putTile(g, 11, 16, 2)           -- 南桥
  fillRect(g, 8, 13, 9, 14, 2)    -- 索科尔尼茨村（溪西）
  fillRect(g, 13, 16, 14, 17, 2)  -- 特尔尼茨村（溪东）
  fillRect(g, 19, 6, 22, 8, 2)    -- 普拉岑高地村落
  fillRect(g, 24, 12, 25, 13, 2)  -- 高地南麓农舍
  putTile(g, 17, 9, 2)            -- 中部孤舍（掩体点）
  return g
end

-- 滑铁卢 1815（32×20）：中部横向沼泽水道（两座桥），东北圣让山岗农庄群、
-- 西南乌古蒙农庄、法军侧佳盟农舍；中央道路两侧为攻防焦点
local function waterlooGrid()
  local g = blankGrid(32, 20)
  fillRect(g, 14, 11, 27, 12, 1)  -- 山谷沼泽（横向水道）
  putTile(g, 18, 11, 2)           -- 西桥（拉艾圣特旁）
  putTile(g, 23, 12, 2)           -- 东桥（帕佩洛特旁）
  fillRect(g, 10, 13, 11, 14, 2)  -- 乌古蒙农庄
  fillRect(g, 18, 9, 19, 10, 2)   -- 拉艾圣特农庄
  fillRect(g, 22, 7, 24, 8, 2)    -- 圣让山岗农庄群
  fillRect(g, 26, 9, 27, 10, 2)   -- 帕佩洛特农庄
  fillRect(g, 7, 5, 8, 6, 2)      -- 佳盟农舍（法军侧）
  putTile(g, 15, 15, 2)           -- 南侧散舍
  return g
end

-- 波罗底诺 1812（36×22）：北部科洛恰河（横向水道两桥），中部拉耶夫斯基棱堡与
-- 巴格拉季昂凸角堡群，西侧舍瓦尔季诺多面堡，东南乌季察村
local function borodinoGrid()
  local g = blankGrid(36, 22)
  fillRect(g, 5, 6, 31, 6, 1)     -- 科洛恰河
  putTile(g, 12, 6, 2)            -- 西桥
  putTile(g, 22, 6, 2)            -- 东桥
  fillRect(g, 9, 4, 10, 5, 2)     -- 波罗底诺村（河西）
  fillRect(g, 18, 7, 20, 8, 2)    -- 拉耶夫斯基棱堡
  fillRect(g, 11, 10, 12, 11, 2)  -- 舍瓦尔季诺多面堡
  fillRect(g, 19, 10, 20, 10, 2)  -- 凸角堡 1
  fillRect(g, 22, 10, 23, 10, 2)  -- 凸角堡 2
  fillRect(g, 25, 10, 26, 10, 2)  -- 凸角堡 3
  fillRect(g, 26, 14, 27, 15, 2)  -- 乌季察村
  putTile(g, 16, 13, 2)           -- 中部散舍
  return g
end

-- 耶拿 1806（20×14）：溪流纵贯（x=12）两桥，耶拿村（x14-15,y6-7）、林地农舍与南岸散舍
local function jenaGrid()
  local g = blankGrid(20, 14)
  fillRect(g, 12, 1, 12, 14, 1)
  putTile(g, 12, 5, 2)
  putTile(g, 12, 9, 2)
  fillRect(g, 14, 6, 15, 7, 2)
  putTile(g, 16, 3, 2)
  putTile(g, 9, 10, 2)
  return g
end

-- 莱比锡 1813（32×20）：埃尔斯特河（x=8）两桥，莱比锡城区（x14-18,y8-12）与东侧村庄
local function leipzigGrid()
  local g = blankGrid(32, 20)
  fillRect(g, 8, 2, 8, 18, 1)
  putTile(g, 8, 6, 2)
  putTile(g, 8, 14, 2)
  fillRect(g, 14, 8, 18, 12, 2)
  putTile(g, 22, 6, 2)
  putTile(g, 12, 4, 2)
  putTile(g, 12, 16, 2)
  return g
end

-- ========== 内置地图（两侧出生区固定为 x1-4 / 最后 4 列，均保持空地） ==========
-- 命名约定：key 用于设置 / 存档持久化；nameCN / nameEN 用于地图选择界面
Map.BUILTIN_ORDER = { "classic", "river_crossing", "village", "desert", "fortress",
                      "austerlitz_1805", "waterloo_1815", "borodino_1812",
                      "jena_1806", "leipzig_1813" }
Map.BUILTIN = {
  classic = {
    key = "classic", nameCN = "经典战场", nameEN = "Classic Battlefield",
    cols = 20, rows = 14, gridFn = classicGrid,
  },
}

-- 河谷渡口（20x14）：中部横贯河带（x5-16）仅两座桥，南北点缀农舍
Map.BUILTIN.river_crossing = {
  key = "river_crossing", nameCN = "河谷渡口", nameEN = "River Crossing",
  cols = 20, rows = 14, rowsData = {
    "00000000000000000000",
    "00000000000000000000",
    "00000000022000000000",
    "00002000000000020000",
    "00000000000000000000",
    "00000000000000000000",
    "00001112111121110000",
    "00000000000000000000",
    "00000000000000000000",
    "00000000000000000000",
    "00002000000000020000",
    "00000000022000000000",
    "00000000000000000000",
    "00000000000000000000",
  },
}

-- 村落争夺（16x12）：中央双列河道 + 两座桥，东西各一处 2x2 村舍（掩体战）
Map.BUILTIN.village = {
  key = "village", nameCN = "村落争夺", nameEN = "Village Ground",
  cols = 16, rows = 12, rowsData = {
    "0000000110000000",
    "0000000110000000",
    "0000000110000000",
    "0000000110000000",
    "0000220110220000",
    "0000220110220000",
    "0000000220000000",
    "0000000110000000",
    "0000000110000000",
    "0000000110000000",
    "0000000220000000",
    "0000000110000000",
  },
}

-- 沙漠旷野（20x14）：中央干涸河谷（双列）两座桥，四角绿洲；开阔利于骑兵
Map.BUILTIN.desert = {
  key = "desert", nameCN = "沙漠旷野", nameEN = "Desert Expanse",
  cols = 20, rows = 14, rowsData = {
    "00000000011000000000",
    "00000000011000000000",
    "00000000011000000000",
    "00000200011000200000",
    "00000000011000000000",
    "00000000022000000000",
    "00000000011000000000",
    "00000000011000000000",
    "00000000011000000000",
    "00000000011000000000",
    "00000200022000200000",
    "00000000011000000000",
    "00000000011000000000",
    "00000000011000000000",
  },
}

-- 双堡对峙（16x12）：东西各一座 2x2 堡垒，外侧环护城河，各有一桥
Map.BUILTIN.fortress = {
  key = "fortress", nameCN = "双堡对峙", nameEN = "Twin Forts",
  cols = 16, rows = 12, rowsData = {
    "0000000000000000",
    "0000000000000000",
    "0000001001000000",
    "0000001001000000",
    "0000221001220000",
    "0000222002220000",
    "0000001001000000",
    "0000001001000000",
    "0000001001000000",
    "0000000000000000",
    "0000000000000000",
    "0000000000000000",
  },
}

-- 史实大地图（需要相机缩放 / 平移：整图适配缩放 < 1，比例尺仍为 40px/格）
Map.BUILTIN.austerlitz_1805 = {
  key = "austerlitz_1805", nameCN = "奥斯特里茨 1805", nameEN = "Austerlitz 1805",
  cols = 32, rows = 20, gridFn = austerlitzGrid, historical = true,
}

Map.BUILTIN.waterloo_1815 = {
  key = "waterloo_1815", nameCN = "滑铁卢 1815", nameEN = "Waterloo 1815",
  cols = 32, rows = 20, gridFn = waterlooGrid, historical = true,
}

Map.BUILTIN.borodino_1812 = {
  key = "borodino_1812", nameCN = "波罗底诺 1812", nameEN = "Borodino 1812",
  cols = 36, rows = 22, gridFn = borodinoGrid, historical = true,
}

Map.BUILTIN.jena_1806 = {
  key = "jena_1806", nameCN = "耶拿 1806", nameEN = "Jena 1806",
  cols = 20, rows = 14, gridFn = jenaGrid, historical = true,
}

Map.BUILTIN.leipzig_1813 = {
  key = "leipzig_1813", nameCN = "莱比锡 1813", nameEN = "Leipzig 1813",
  cols = 32, rows = 20, gridFn = leipzigGrid, historical = true,
}

-- 内置地图网格（未知 key 返回 nil）
function Map.builtinGrid(key)
  local d = Map.BUILTIN[key]
  if not d then return nil end
  if d.gridFn then return d.gridFn() end
  if d.rowsData then return parseRows(d.rowsData) end
  return nil
end

function Map.isBuiltin(key)
  return type(key) == "string" and Map.BUILTIN[key] ~= nil
end

-- 地图显示名（内置图按语言显示；模组地图/未知 key 原样返回）
function Map.displayName(key)
  local d = Map.BUILTIN[key or ""]
  if d then
    return config.useChinese and (d.nameCN or d.nameEN or key) or (d.nameEN or d.nameCN or key)
  end
  return tostring(key or "")
end

-- 地图选择界面列表（内置图按固定顺序；供菜单与测试复用）
function Map.builtinMaps()
  local out = {}
  for _, key in ipairs(Map.BUILTIN_ORDER) do
    local d = Map.BUILTIN[key]
    if d then
      out[#out + 1] = {
        key = key, name = d.nameEN or key,
        nameCN = d.nameCN, nameEN = d.nameEN,
        author = "NapoleonWar", cols = d.cols, rows = d.rows,
        builtin = true, mod = nil, historical = d.historical,
      }
    end
  end
  return out
end

-- 应用地图网格：设置尺寸、居中偏移、相机与当前地图标识。
-- 联机收到房主地图后也走同一入口，保证绘制与命中使用一致的尺寸。
-- deploy：可选部署区 { [1]={x1,x2}, [2]={x1,x2} }；nil 表示沿用默认出生区。
function Map.applyGrid(grid, used, deploy)
    local rows = #grid
    local cols = #grid[1]
    -- 大地图支持（上限 40x28 = 1600x1120 像素）：超出部分裁剪，
    -- 避免异常模组地图撑爆相机 / 存档；视野由战场相机负责缩放与平移
    if cols > Map.MAX_COLS or rows > Map.MAX_ROWS then
        local cropped = {}
        for y = 1, math.min(rows, Map.MAX_ROWS) do
            local r = grid[y]
            local nr = {}
            for x = 1, math.min(cols, Map.MAX_COLS) do nr[x] = r[x] end
            cropped[y] = nr
        end
        grid = cropped
        rows, cols = #grid, #grid[1]
    end

    config.MAP_W = cols
    config.MAP_H = rows
    config.mapOffsetX = math.floor((800 - cols * 40) / 2)
    config.mapOffsetY = math.floor((560 - rows * 40) / 2)
    config.mapChoice = used or config.mapChoice or "classic"
    Map.activeDeploy = deploy
    config:resetCamera()      -- 地图尺寸变化 → 相机复位（整图适配；小地图仍为恒等）
    return grid
end

-- 生成地图并设置尺寸与居中偏移；mapChoice 为 nil 时使用 config.mapChoice
function Map.generate(mapChoice)
    local choice = mapChoice or config.mapChoice or "classic"
    local used = "classic"
    local grid = Map.builtinGrid(choice)
    local deploy = nil
    if grid then
        used = choice
        deploy = Map.BUILTIN[choice] and Map.BUILTIN[choice].deploy or nil
    elseif choice ~= "classic" then
        local modloader = require("src.modloader")
        grid = modloader:getMapData(choice)
        if grid then
            used = choice     -- 无效标识回退经典图，并修正持久化值
            deploy = modloader:getMapDeploy(choice)
        end
    end
    if not grid then grid = Map.builtinGrid("classic") end
    return Map.applyGrid(grid, used, deploy)
end

-- 大地图尺寸上限（格）：超过后由 Map.generate 裁剪
Map.MAX_COLS = 40
Map.MAX_ROWS = 28

function Map.getTerrain(map, x, y)
    if x<1 or x>config.MAP_W or y<1 or y>config.MAP_H then return 0 end
    return map[y][x]
end

function Map.isStartZone(x, y, player)
    -- 模组地图可自定义部署区（{x1,x2}，y 仍为整列高度）
    local dz = Map.activeDeploy and Map.activeDeploy[player]
    if dz then
        return x >= dz[1] and x <= dz[2] and y >= 1 and y <= config.MAP_H
    end
    if player == 1 then
        return x>=1 and x<=4 and y>=1 and y<=config.MAP_H
    else
        return x>=config.MAP_W-3 and x<=config.MAP_W and y>=1 and y<=config.MAP_H
    end
end

return Map
