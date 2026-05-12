-- Napoleon War 双人兵棋推演 (新兵种表·简易地形)
-- 使用 Love2D 运行（>= 11.0）

local TILE_SIZE = 40
local MAP_W, MAP_H = 20, 14
local UI_PANEL_WIDTH = 260
local WINDOW_W = MAP_W * TILE_SIZE + UI_PANEL_WIDTH
local WINDOW_H = MAP_H * TILE_SIZE

-- ============= 单位定义（新表） =============
local UnitDef = {
    line_inf = {
        nameCN = "线列步兵", nameEN = "Line Inf",
        cost = 20, speed = 3, hp = 50,
        melee = 20,
        rangeDmg = { [1] = 10, [2] = 5 },
        range = 2,
        class = "infantry",
        color = {0.2, 0.6, 1},
        symbol = "×"
    },
    militia = {
        nameCN = "民兵", nameEN = "Militia",
        cost = 10, speed = 2, hp = 40,
        melee = 15,
        rangeDmg = { [1] = 5 },
        range = 1,
        class = "infantry",
        color = {0.5, 0.5, 0.5},
        symbol = "□"
    },
    guard = {
        nameCN = "近卫军", nameEN = "Guards",
        cost = 50, speed = 3, hp = 60,
        melee = 25,
        rangeDmg = { [1] = 15, [2] = 10 },
        range = 2,
        class = "infantry",
        color = {0.8, 0.2, 0.2},
        symbol = "✱"
    },
    light_cav = {
        nameCN = "轻骑兵", nameEN = "Light Cav",
        cost = 30, speed = 5, hp = 40,
        melee = 20,
        rangeDmg = {},
        range = 0,
        class = "cavalry",
        color = {0.9, 0.7, 0.2},
        symbol = "/"
    },
    cavalry = {
        nameCN = "骑兵", nameEN = "Cavalry",
        cost = 40, speed = 4, hp = 50,
        melee = 30,
        rangeDmg = {},
        range = 0,
        class = "cavalry",
        color = {0.9, 0.5, 0.3},
        symbol = "//"
    },
    heavy_cav = {
        nameCN = "重骑兵", nameEN = "Hvy Cav",
        cost = 60, speed = 3, hp = 70,
        melee = 40,
        rangeDmg = {},
        range = 0,
        class = "cavalry",
        color = {0.7, 0.2, 0.7},
        symbol = "★"
    },
    cannon_4 = {
        nameCN = "4磅炮", nameEN = "4-pdr",
        cost = 100, speed = 2, hp = 30,
        melee = 10,
        rangeDmg = { [2] = 20, [3] = 15, [4] = 10 },
        range = 4,
        class = "artillery",
        color = {0.6, 0.6, 0.2},
        symbol = "4"
    },
    cannon_8 = {
        nameCN = "8磅炮", nameEN = "8-pdr",
        cost = 150, speed = 2, hp = 30,
        melee = 10,
        rangeDmg = { [2] = 30, [3] = 20, [4] = 15 },
        range = 4,
        class = "artillery",
        color = {0.8, 0.6, 0.1},
        symbol = "8"
    },
    cannon_12 = {
        nameCN = "12磅炮", nameEN = "12-pdr",
        cost = 200, speed = 1, hp = 30,
        melee = 10,
        rangeDmg = { [2] = 40, [3] = 30, [4] = 20 },
        range = 4,
        class = "artillery",
        color = {0.7, 0.5, 0.1},
        symbol = "12"
    },
}

-- ============= 游戏状态 =============
local GameState = { BUY_P1 = 1, BUY_P2 = 2, TURN = 3, GAMEOVER = 4 }
local TurnPhase = { MOVE = 1, ATTACK = 2 }

local gameState = GameState.BUY_P1
local currentPlayer = 1
local turnPhase = TurnPhase.MOVE
local funds = {0, 0}
local units = {}
local selectedUnit = nil
local selectedDef = nil
local map = {}
local logText = ""

local gameScale = "small"
local startFunds = 300

-- 字体相关
local font = nil
local useChinese = false

-- 移动范围高亮
local movableTiles = {}
local moveCostGrid = {}

-- ============= 工具函数 =============
function getUnitDisplayName(def)
    if useChinese and def.nameCN then
        return def.nameCN
    else
        return def.nameEN
    end
end

function getTerrain(x, y)
    if x < 1 or x > MAP_W or y < 1 or y > MAP_H then return 0 end
    return map[y][x]
end

function getUnitAt(x, y)
    for _, u in ipairs(units) do
        if u.x == x and u.y == y then return u end
    end
    return nil
end

function isStartZone(x, y, player)
    if player == 1 then
        return x >= 1 and x <= 4 and y >= 1 and y <= MAP_H
    else
        return x >= MAP_W-3 and x <= MAP_W and y >= 1 and y <= MAP_H
    end
end

function getDistance(x1, y1, x2, y2)
    return math.abs(x1 - x2) + math.abs(y1 - y2)
end

function isAdjacent(x1, y1, x2, y2)
    return getDistance(x1, y1, x2, y2) == 1
end

-- ============= 单位类 =============
local Unit = {}
Unit.__index = Unit

function Unit.create(def, owner, x, y)
    local u = setmetatable({}, Unit)
    u.def = def
    u.owner = owner
    u.x = x
    u.y = y
    u.hp = def.hp
    u.maxHp = def.hp
    u.melee = def.melee
    u.rangeDmgTable = def.rangeDmg
    u.range = def.range
    u.speed = def.speed
    u.movePoints = def.speed
    u.hasAttacked = false
    u.isInBuilding = false
    return u
end

function Unit:canMove()
    return self.movePoints > 0
end

function Unit:resetRound()
    self.movePoints = self.speed
    self.hasAttacked = false
end

-- ============= 购买 =============
function buyUnit(defKey, x, y)
    local def = UnitDef[defKey]
    if not def then return false end
    if funds[currentPlayer] < def.cost then return false end
    if not isStartZone(x, y, currentPlayer) then return false end
    if getUnitAt(x, y) then return false end
    -- 只有步兵可以进入建筑掩体，购买时放在建筑格会自动进入
    if getTerrain(x, y) == 2 and def.class ~= "infantry" then
        return false
    end
    funds[currentPlayer] = funds[currentPlayer] - def.cost
    local u = Unit.create(def, currentPlayer, x, y)
    if getTerrain(x, y) == 2 then
        u.isInBuilding = true
    end
    table.insert(units, u)
    logText = string.format("P%d bought %s", currentPlayer, getUnitDisplayName(def))
    return true
end

-- ============= 移动范围计算 =============
function calcMovableTiles(unit)
    movableTiles = {}
    moveCostGrid = {}
    if not unit or unit.owner ~= currentPlayer or turnPhase ~= TurnPhase.MOVE or not unit:canMove() then
        return
    end
    for y = 1, MAP_H do moveCostGrid[y] = {} end
    local sx, sy = unit.x, unit.y
    moveCostGrid[sy][sx] = 0
    local queue = {{x = sx, y = sy}}
    local dirs = {{0,1},{0,-1},{1,0},{-1,0}}
    while #queue > 0 do
        local cur = table.remove(queue, 1)
        local cx, cy = cur.x, cur.y
        local curCost = moveCostGrid[cy][cx]
        for _, d in ipairs(dirs) do
            local nx, ny = cx + d[1], cy + d[2]
            if nx >= 1 and nx <= MAP_W and ny >= 1 and ny <= MAP_H then
                -- 建筑格只有步兵可进入
                local terrain = getTerrain(nx, ny)
                if terrain == 2 and unit.def.class ~= "infantry" then goto continue end
                -- 敌方单位占据的格子不可通行
                local occ = getUnitAt(nx, ny)
                if occ and occ.owner ~= unit.owner then goto continue end
                local addCost = 1
                if terrain == 1 then addCost = addCost + 1 end  -- 河流额外消耗1
                local newCost = curCost + addCost
                if newCost <= unit.movePoints then
                    local oldCost = moveCostGrid[ny][nx]
                    if not oldCost or newCost < oldCost then
                        moveCostGrid[ny][nx] = newCost
                        table.insert(queue, {x = nx, y = ny})
                        -- 如果该格没有其他单位，则可停留
                        if not getUnitAt(nx, ny) and not (nx == sx and ny == sy) then
                            if not movableTiles[ny] then movableTiles[ny] = {} end
                            movableTiles[ny][nx] = true
                        end
                    end
                end
            end
            ::continue::
        end
    end
end

-- ============= 攻击逻辑 =============
function removeUnit(u)
    for i, v in ipairs(units) do
        if v == u then
            table.remove(units, i)
            break
        end
    end
end

function performAttack(attacker, defender)
    local isRanged = not isAdjacent(attacker.x, attacker.y, defender.x, defender.y)
    if isRanged then
        if attacker.range <= 0 then return false end
        local dist = getDistance(attacker.x, attacker.y, defender.x, defender.y)
        if dist > attacker.range then return false end
        if getTerrain(attacker.x, attacker.y) == 1 then return false end
        if attacker.def.class == "artillery" and defender.isInBuilding then return false end
        local dmg = attacker.rangeDmgTable[dist] or 0
        if dmg == 0 then return false end
        if defender.isInBuilding then dmg = math.max(0, dmg - 10) end
        defender.hp = defender.hp - dmg
        logText = string.format("Ranged: %s -> %s (dist %d) dmg %d", getUnitDisplayName(attacker.def), getUnitDisplayName(defender.def), dist, dmg)
    else
        local melee = attacker.melee
        if attacker.def.nameCN == "近卫军" and getTerrain(attacker.x, attacker.y) == 1 then
            melee = melee + 10
        end
        local finalDmg = melee
        if defender.isInBuilding then finalDmg = math.max(0, finalDmg - 10) end
        defender.hp = defender.hp - finalDmg
        local counter = defender.melee
        if defender.def.nameCN == "近卫军" and getTerrain(defender.x, defender.y) == 1 then
            counter = counter + 10
        end
        if attacker.isInBuilding then counter = math.max(0, counter - 10) end
        attacker.hp = attacker.hp - counter
        logText = string.format("Melee: %s vs %s, dmg %d, counter %d", getUnitDisplayName(attacker.def), getUnitDisplayName(defender.def), finalDmg, counter)
    end
    attacker.hasAttacked = true
    if defender.hp <= 0 then removeUnit(defender) end
    if attacker.hp <= 0 then removeUnit(attacker) end
end

function cooperativeAttack(attacker, defender)
    if not isAdjacent(attacker.x, attacker.y, defender.x, defender.y) then
        performAttack(attacker, defender)
        return
    end
    local coopUnits = {}
    for _, u in ipairs(units) do
        if u.owner == currentPlayer and not u.hasAttacked and isAdjacent(u.x, u.y, defender.x, defender.y) then
            table.insert(coopUnits, u)
        end
    end
    if #coopUnits == 0 then return end
    local totalDmg = 0
    for _, u in ipairs(coopUnits) do
        local dmg = u.melee
        if u.def.nameCN == "近卫军" and getTerrain(u.x, u.y) == 1 then dmg = dmg + 10 end
        totalDmg = totalDmg + dmg
        u.hasAttacked = true
    end
    if defender.isInBuilding then totalDmg = math.max(0, totalDmg - 10) end
    defender.hp = defender.hp - totalDmg
    local counter = defender.melee
    if defender.def.nameCN == "近卫军" and getTerrain(defender.x, defender.y) == 1 then counter = counter + 10 end
    local each = math.floor(counter / #coopUnits)
    local rem = counter % #coopUnits
    for i, u in ipairs(coopUnits) do
        local taken = each + (i <= rem and 1 or 0)
        if u.isInBuilding then taken = math.max(0, taken - 10) end
        u.hp = u.hp - taken
    end
    logText = string.format("Co-op: %d units dmg %d, counter %d shared", #coopUnits, totalDmg, counter)
    for _, u in ipairs(coopUnits) do
        if u.hp <= 0 then removeUnit(u) end
    end
    if defender.hp <= 0 then removeUnit(defender) end
end

-- ============= 回合切换 =============
function switchPlayer()
    currentPlayer = currentPlayer == 1 and 2 or 1
    selectedUnit = nil
    movableTiles = {}
    turnPhase = TurnPhase.MOVE
    for _, u in ipairs(units) do
        if u.owner == currentPlayer then
            u:resetRound()
        end
    end
    logText = string.format("Player %d turn, Move phase", currentPlayer)
end

function checkVictory()
    local p1 = false
    local p2 = false
    for _, u in ipairs(units) do
        if u.owner == 1 then p1 = true end
        if u.owner == 2 then p2 = true end
    end
    if not p1 then return 2 end
    if not p2 then return 1 end
    return nil
end

-- ============= 初始化 =============
function initGame()
    if gameScale == "small" then startFunds = 300
    elseif gameScale == "medium" then startFunds = 800
    else startFunds = 1500 end
    funds = {startFunds, startFunds}
    units = {}
    selectedUnit = nil
    selectedDef = nil
    movableTiles = {}
    currentPlayer = 1
    gameState = GameState.BUY_P1
    turnPhase = TurnPhase.MOVE
    -- 生成地形：0=陆地(绿)，1=河流(浅蓝)，2=建筑(棕色)
    map = {}
    for y = 1, MAP_H do
        map[y] = {}
        for x = 1, MAP_W do
            map[y][x] = 0
        end
    end
    -- 预设一些河流（浅蓝色）
    for x = 5, 7 do map[6][x] = 1 end
    for x = 5, 7 do map[7][x] = 1 end
    for y = 8, 10 do map[y][9] = 1 end
    -- 预设两个建筑掩体（步兵可用）
    map[4][10] = 2
    map[11][10] = 2

    logText = useChinese and "玩家1 购买阶段，点击单位并放置在左侧出生区" or "Player 1 Buy Phase, click unit then place on left zone"
end

-- ============= Love2D 回调 =============
function love.load()
    love.window.setMode(WINDOW_W, WINDOW_H)
    love.window.setTitle("Napoleon War")
    -- 字体加载
    local fontPaths = {"LXGWWenKaiMono-Regular.ttf","cn.ttf", "msyh.ttf", "simhei.ttf", "NotoSansSC-Regular.ttf"}
    for _, path in ipairs(fontPaths) do
        if love.filesystem.getInfo(path) then
            local ok, f = pcall(love.graphics.newFont, path, 14)
            if ok then
                font = f
                useChinese = true
                break
            end
        end
    end
    if not font then
        font = love.graphics.getFont()
    end
    love.graphics.setFont(font)
    initGame()
end

function love.update(dt) end

-- ============= 绘制 =============
function drawGrid()
    for y = 1, MAP_H do
        for x = 1, MAP_W do
            local rx = (x-1) * TILE_SIZE
            local ry = (y-1) * TILE_SIZE
            local terrain = map[y][x]
            if terrain == 1 then
                love.graphics.setColor(0.4, 0.6, 1.0)   -- 浅蓝河流
            elseif terrain == 2 then
                love.graphics.setColor(0.6, 0.4, 0.2)   -- 棕色建筑
            else
                love.graphics.setColor(0.2, 0.8, 0.3)   -- 绿色陆地
            end
            love.graphics.rectangle("fill", rx, ry, TILE_SIZE-1, TILE_SIZE-1)
            -- 出生区域高亮
            if isStartZone(x,y,1) and gameState <= GameState.BUY_P2 then
                love.graphics.setColor(0,0,1,0.3)
                love.graphics.rectangle("fill", rx, ry, TILE_SIZE-1, TILE_SIZE-1)
            elseif isStartZone(x,y,2) and gameState == GameState.BUY_P2 then
                love.graphics.setColor(1,0,0,0.3)
                love.graphics.rectangle("fill", rx, ry, TILE_SIZE-1, TILE_SIZE-1)
            end
            -- 移动范围高亮
            if movableTiles[y] and movableTiles[y][x] then
                love.graphics.setColor(0.1, 1, 0.1, 0.35)
                love.graphics.rectangle("fill", rx, ry, TILE_SIZE-1, TILE_SIZE-1)
            end
            love.graphics.setColor(0,0,0)
            love.graphics.rectangle("line", rx, ry, TILE_SIZE, TILE_SIZE)
        end
    end
    -- 绘制单位
    for _, u in ipairs(units) do
        local cx = (u.x-1)*TILE_SIZE + TILE_SIZE/2
        local cy = (u.y-1)*TILE_SIZE + TILE_SIZE/2
        love.graphics.setColor(u.def.color)
        love.graphics.circle("fill", cx, cy, TILE_SIZE/3)
        love.graphics.setColor(0,0,0)
        love.graphics.circle("line", cx, cy, TILE_SIZE/3)
        -- 算子符号
        love.graphics.setColor(1,1,1)
        if u.def.symbol then
            love.graphics.printf(u.def.symbol, cx-16, cy-8, 32, "center")
        end
        love.graphics.print(u.hp, cx-15, cy+2)
        if u.isInBuilding then
            love.graphics.setColor(1,1,0)
            love.graphics.circle("line", cx, cy, TILE_SIZE/2.8)
        end
        if u == selectedUnit then
            love.graphics.setColor(1,1,0)
            love.graphics.circle("line", cx, cy, TILE_SIZE/2.5)
        end
    end
end

function drawUI()
    local px = MAP_W * TILE_SIZE + 10
    love.graphics.setColor(0,0,0,0.7)
    love.graphics.rectangle("fill", px-5, 0, UI_PANEL_WIDTH, WINDOW_H)
    love.graphics.setColor(1,1,1)
    local y = 10
    love.graphics.print(string.format("Funds: %d  P%d", funds[currentPlayer], currentPlayer), px, y)
    y = y + 30
    if gameState == GameState.BUY_P1 or gameState == GameState.BUY_P2 then
        love.graphics.print("Select unit to buy:", px, y)
        y = y + 20
        for key, def in pairs(UnitDef) do
            love.graphics.setColor(def.color)
            love.graphics.rectangle("fill", px, y, 80, 16)
            love.graphics.setColor(1,1,1)
            love.graphics.print(getUnitDisplayName(def).." $"..def.cost, px, y)
            if selectedDef and selectedDef == key then
                love.graphics.setColor(1,1,0)
                love.graphics.rectangle("line", px-2, y-2, 84, 20)
            end
            y = y + 20
        end
        love.graphics.setColor(1,1,1)
        love.graphics.print(string.format("P%d Finish Buying", currentPlayer), px, y)
        love.graphics.rectangle("line", px, y, 100, 20)
        y = y + 30
    end
    if gameState == GameState.TURN then
        local phaseStr = turnPhase == TurnPhase.MOVE and "Move" or "Attack"
        love.graphics.print("Phase: "..phaseStr, px, y)
        y = y + 25
        love.graphics.print("Switch to Attack", px, y)
        love.graphics.rectangle("line", px, y, 90, 18)
        y = y + 25
        love.graphics.print("End Turn", px, y)
        love.graphics.rectangle("line", px, y, 60, 18)
    end
    love.graphics.setColor(1,1,0)
    love.graphics.printf(logText, px, WINDOW_H-60, UI_PANEL_WIDTH-10, "left")
end

function love.draw()
    drawGrid()
    drawUI()
end

-- ============= 鼠标控制 =============
function mouseToGrid(mx, my)
    local x = math.floor(mx / TILE_SIZE) + 1
    local y = math.floor(my / TILE_SIZE) + 1
    if x < 1 or x > MAP_W or y < 1 or y > MAP_H then return nil end
    return x, y
end

function love.mousepressed(mx, my, button)
    if button ~= 1 then return end
    if mx > MAP_W * TILE_SIZE then
        handleUIPress(mx, my)
        return
    end
    local gx, gy = mouseToGrid(mx, my)
    if not gx then return end
    local clickedUnit = getUnitAt(gx, gy)

    if gameState == GameState.BUY_P1 or gameState == GameState.BUY_P2 then
        if selectedDef then
            if isStartZone(gx, gy, currentPlayer) then
                buyUnit(selectedDef, gx, gy)
            end
            selectedDef = nil
        else
            if clickedUnit and clickedUnit.owner == currentPlayer then
                selectedUnit = clickedUnit
            end
        end
        return
    end

    if gameState == GameState.TURN then
        if clickedUnit and clickedUnit.owner == currentPlayer then
            if turnPhase == TurnPhase.MOVE and clickedUnit:canMove() then
                selectedUnit = clickedUnit
                calcMovableTiles(selectedUnit)
            elseif turnPhase == TurnPhase.ATTACK and not clickedUnit.hasAttacked then
                selectedUnit = clickedUnit
                movableTiles = {}
            end
        elseif selectedUnit then
            if turnPhase == TurnPhase.MOVE and selectedUnit.owner == currentPlayer and selectedUnit:canMove() then
                if movableTiles[gy] and movableTiles[gy][gx] then
                    local cost = moveCostGrid[gy][gx]
                    if cost then
                        selectedUnit.movePoints = selectedUnit.movePoints - cost
                        if selectedUnit.isInBuilding then selectedUnit.isInBuilding = false end
                        selectedUnit.x = gx
                        selectedUnit.y = gy
                        if getTerrain(gx, gy) == 2 and selectedUnit.def.class == "infantry" then
                            selectedUnit.isInBuilding = true
                        end
                        selectedUnit = nil
                        movableTiles = {}
                    end
                end
            elseif turnPhase == TurnPhase.ATTACK and selectedUnit.owner == currentPlayer and not selectedUnit.hasAttacked then
                if clickedUnit and clickedUnit.owner ~= currentPlayer then
                    cooperativeAttack(selectedUnit, clickedUnit)
                    selectedUnit = nil
                    movableTiles = {}
                    local winner = checkVictory()
                    if winner then
                        gameState = GameState.GAMEOVER
                        logText = "Player "..winner.." wins!"
                    end
                end
            end
        end
    end
end

function handleUIPress(mx, my)
    local px = MAP_W * TILE_SIZE + 10
    local y = 40
    if gameState == GameState.BUY_P1 or gameState == GameState.BUY_P2 then
        for key, _ in pairs(UnitDef) do
            if my >= y and my <= y+20 and mx >= px and mx <= px+80 then
                selectedDef = key
                return
            end
            y = y + 20
        end
        if my >= y and my <= y+20 and mx >= px and mx <= px+100 then
            if gameState == GameState.BUY_P1 then
                gameState = GameState.BUY_P2
                currentPlayer = 2
                selectedUnit = nil
                selectedDef = nil
                logText = "Player 2 Buy Phase"
            else
                gameState = GameState.TURN
                currentPlayer = 1
                switchPlayer()
            end
        end
    end
    if gameState == GameState.TURN then
        if my >= 65 and my <= 83 and mx >= px and mx <= px+90 then
            if turnPhase == TurnPhase.MOVE then
                turnPhase = TurnPhase.ATTACK
                movableTiles = {}
                selectedUnit = nil
                logText = "Attack phase"
            end
        end
        if my >= 90 and my <= 108 and mx >= px and mx <= px+60 then
            switchPlayer()
            local winner = checkVictory()
            if winner then gameState = GameState.GAMEOVER end
        end
    end
end

function love.keypressed(key)
    if key == "r" then initGame() end
    if key == "1" then gameScale = "small" initGame() end
    if key == "2" then gameScale = "medium" initGame() end
    if key == "3" then gameScale = "large" initGame() end
end