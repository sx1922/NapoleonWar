-- src/ui.lua : 游戏界面（游戏化风格，简洁利落）
local config = require("src.config")
local Map = require("src.map")
local UnitDefs = require("src.unitdefs")
local Audio = require("src.audio")
local Objective = require("src.objective")
local C = config.Color
local UI = {}

local unitImages = {}
local hoverBtn = nil
local network = _G.network
local clipText                     -- 定义在文件末尾：此处先声明，供前置绘制函数捕获

function UI.preloadImages()
  for key, def in pairs(UnitDefs) do
    local ok, img = pcall(love.graphics.newImage, "assets/unit_" .. key .. ".png")
    if ok then unitImages[key] = img end
  end
end

-- 缓动函数（仅用于绘制插值，逻辑进度保持线性）
local function easeInOutQuad(t)
  if t < 0.5 then return 2 * t * t end
  return 1 - ((-2 * t + 2) ^ 2) / 2
end

-- 血条
local function drawHP(x, y, w, hp, maxHp)
  local r = math.max(0, hp / maxHp)
  love.graphics.setColor(0, 0, 0, 0.7)
  love.graphics.rectangle("fill", x, y, w, 4)
  local cr, cg = 1 - r * 0.8 + 0.2, r * 0.9 + 0.1
  if r > 0.5 then cr, cg = (1 - r) * 2 + 0.2, 0.85 end
  love.graphics.setColor(cr, cg, 0.15)
  love.graphics.rectangle("fill", x + 1, y + 1, math.max(1, (w - 2) * r), 2)
end

-- 按钮
local function btn(text, x, y, w, h, color, hover)
  love.graphics.setColor(hover and { color[1]*1.2, color[2]*1.2, color[3]*1.2 } or color)
  love.graphics.rectangle("fill", x, y, w, h)
  love.graphics.setColor(C.text)
  love.graphics.printf(text, x + 4, y + (h - config.mainFont:getHeight()) / 2, w - 8, "left")
end

local function btnCenter(text, x, y, w, h, color, hover)
  love.graphics.setColor(C.shadow)
  love.graphics.rectangle("fill", x + 2, y + 2, w, h)
  love.graphics.setColor(hover and { color[1]*1.2, color[2]*1.2, color[3]*1.2 } or color)
  love.graphics.rectangle("fill", x, y, w, h)
  love.graphics.setColor(C.textDark)
  love.graphics.printf(text, x, y + (h - config.mainFont:getHeight()) / 2, w, "center")
end

-- 面板按钮位置（供 input.lua 使用）
local PX, PW = 800, 255

-- 触屏专用按钮（仅触屏模式显示；逻辑坐标）
UI.MENU_BTN     = { x = 1002, y = 526, w = 54, h = 26 }   -- 面板右下「菜单」（替代 ESC）
UI.GAMEOVER_BTN = { x = 430,  y = 300, w = 200, h = 30 }  -- 结算「返回主菜单」（替代 R 键）

local function hitRect(b, x, y)
  return x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h
end

function UI.hitMenuButton(x, y) return hitRect(UI.MENU_BTN, x, y) end
function UI.hitGameOverButton(x, y) return hitRect(UI.GAMEOVER_BTN, x, y) end

-- ===== 战场缩放控件（Phase 3；触屏或大地图时绘制与命中） =====
-- 单一几何：绘制（drawZoomControls）与命中（UI.hitZoomButton）共用，杜绝漂移
local MAP_ZOOM_BTN = { size = 34, gap = 6, right = 792, top = 8 }
function UI.zoomButtons()
  if not config:cameraActive() then return {} end
  local s, g = MAP_ZOOM_BTN.size, MAP_ZOOM_BTN.gap
  local x, y = MAP_ZOOM_BTN.right - (s * 3 + g * 2), MAP_ZOOM_BTN.top
  return {
    { id = "zoom_out",   x = x,               y = y, w = s, h = s, label = "-" },
    { id = "zoom_in",    x = x + (s + g),     y = y, w = s, h = s, label = "+" },
    -- 「复位」对大地图是回到整图适配（而非 1:1 像素）
    { id = "zoom_reset", x = x + (s + g) * 2, y = y, w = s, h = s,
      label = config.useChinese and "适配" or "Fit" },
  }
end

function UI.zoomButtonEnabled(id)
  local fit = config:zoomFit()
  if id == "zoom_in" then return (config.camZoom or 1) < config.CAM_ZOOM_MAX - 1e-6 end
  if id == "zoom_out" then return (config.camZoom or 1) > fit + 1e-6 end
  return not config:cameraAtDefault()
end

function UI.hitZoomButton(x, y)
  for _, b in ipairs(UI.zoomButtons()) do
    if hitRect(b, x, y) then return b.id end
  end
  return nil
end

-- 缩放控件绘制（屏幕空间；覆盖在地图右上角）
local function drawZoomControls()
  local btns = UI.zoomButtons()
  if #btns == 0 then return end
  love.graphics.setFont(config.mainFont)
  for _, b in ipairs(btns) do
    local on = UI.zoomButtonEnabled(b.id)
    love.graphics.setColor(C.shadow)
    love.graphics.rectangle("fill", b.x + 2, b.y + 2, b.w, b.h)
    local bg = on and C.surface or { C.surface[1] * 0.65, C.surface[2] * 0.65, C.surface[3] * 0.65 }
    love.graphics.setColor(bg)
    love.graphics.rectangle("fill", b.x, b.y, b.w, b.h)
    love.graphics.setColor(on and C.surfaceAlt or C.textDim)
    love.graphics.rectangle("line", b.x, b.y, b.w, b.h)
    love.graphics.setColor(on and C.text or C.textDim)
    love.graphics.printf(b.label, b.x, b.y + (b.h - config.mainFont:getHeight()) / 2, b.w, "center")
  end
end

-- 确认框（模态覆盖层）：框体与按钮几何（逻辑坐标）
UI.CONFIRM_BOX    = { x = 270, y = 185, w = 520, h = 190 }
UI.CONFIRM_OK     = { x = 400, y = 325, w = 120, h = 34 }
UI.CONFIRM_CANCEL = { x = 540, y = 325, w = 120, h = 34 }

function UI.hitConfirmButton(x, y)
  if hitRect(UI.CONFIRM_OK, x, y) then return "ok" end
  if hitRect(UI.CONFIRM_CANCEL, x, y) then return "cancel" end
  return nil
end

-- ===== 面板布局：绘制与命中共用同一套几何计算（杜绝两处手算漂移） =====

-- 面板尺寸：触屏模式放大触控目标
local function panelMetrics()
  if config.touchUI then
    return { rowH = 34, chip = 24, finishH = 42, actionH = 40, switchH = 36, btnGap = 4 }
  end
  return { rowH = 20, chip = 15, finishH = 24, actionH = 26, switchH = 22, btnGap = 4 }
end

-- 购买面板布局：行起始 y=58 与绘制侧（头部 40 + "选择单位:" 18）严格对齐
local function buyPanelLayout(game)
  local m = panelMetrics()
  local keys = {}
  for k, _ in pairs(UnitDefs) do keys[#keys+1] = k end
  table.sort(keys)
  local y = 58
  local rows = {}
  for _, key in ipairs(keys) do
    rows[#rows+1] = { key = key, y = y, h = m.rowH }
    y = y + m.rowH
  end
  local finish = { y = y + 6, h = m.finishH }
  return m, rows, finish
end

-- 回合面板布局：起始 y=64 与绘制侧（头部 40 + 阶段标签 24）对齐；选中信息块固定占 64
local function turnPanelLayout(game)
  local m = panelMetrics()
  local y = 64
  if game.selectedUnit then y = y + 64 end
  local switch, endturn, undo, general
  -- 将领技能按钮（战役专属）：将领存活、技能未用、己方回合、且未选中单位时占用一行
  if not game.selectedUnit and game.general and game:hasGeneralSkill() then
    general = { y = y, h = m.switchH }
    y = y + m.switchH + m.btnGap
  end
  if game.turnPhase == config.TurnPhase.MOVE and game.selectedUnit and not game.selectedUnit.hasAttacked then
    switch = { y = y, h = m.switchH }
    y = y + m.switchH + m.btnGap
  end
  endturn = { y = y, h = m.actionH }
  y = y + m.actionH + m.btnGap
  if config.touchUI then undo = { y = y, h = m.actionH } end
  return m, switch, endturn, undo, general
end

local function buyPhaseButtons(game)
  local _, rows, finish = buyPanelLayout(game)
  local btns = {}
  for _, row in ipairs(rows) do
    btns[#btns+1] = { name = "unit_" .. row.key, x = PX, y = row.y, w = PW, h = row.h }
  end
  btns[#btns+1] = { name = "finish", x = PX, y = finish.y, w = PW, h = finish.h }
  if config.touchUI then
    local b = UI.MENU_BTN
    btns[#btns+1] = { name = "open_menu", x = b.x, y = b.y, w = b.w, h = b.h }
  end
  return btns
end

local function turnPhaseButtons(game)
  local _, switch, endturn, undo, general = turnPanelLayout(game)
  local btns = {}
  if general then
    btns[#btns+1] = { name = "general_skill", x = PX, y = general.y, w = PW, h = general.h }
  end
  if switch then
    btns[#btns+1] = { name = "switch_phase", x = PX, y = switch.y, w = PW, h = switch.h }
  end
  btns[#btns+1] = { name = "end_turn", x = PX, y = endturn.y, w = PW, h = endturn.h }
  if undo then
    btns[#btns+1] = { name = "undo", x = PX, y = undo.y, w = PW, h = undo.h }
  end
  if config.touchUI then
    local b = UI.MENU_BTN
    btns[#btns+1] = { name = "open_menu", x = b.x, y = b.y, w = b.w, h = b.h }
  end
  return btns
end

function UI.getPanelButtons(game)
  if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
    return buyPhaseButtons(game)
  elseif game.state == config.GameState.TURN then
    return turnPhaseButtons(game)
  end
  return {}
end

-- 确认框（模态覆盖层）：攻击确认 / 结束回合保护共用
local function drawConfirmDialog(game)
  local d = game.confirmDialog
  local b = UI.CONFIRM_BOX
  love.graphics.setColor(0, 0, 0, 0.55)
  love.graphics.rectangle("fill", 0, 0, 1060, 560)
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", b.x, b.y, b.w, b.h)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", b.x, b.y, b.w, b.h)
  love.graphics.setColor(C.primary)
  love.graphics.setFont(config.mainFont)
  love.graphics.printf(d.title or "", b.x, b.y + 14, b.w, "center")
  love.graphics.setColor(C.text)
  local ly = b.y + 48
  for _, line in ipairs(d.lines or {}) do
    love.graphics.printf(line, b.x + 20, ly, b.w - 40, "center")
    ly = ly + 20
  end
  btnCenter(config.useChinese and "确认" or "OK", UI.CONFIRM_OK.x, UI.CONFIRM_OK.y, UI.CONFIRM_OK.w, UI.CONFIRM_OK.h, C.primary, hoverBtn == "confirm_ok")
  btnCenter(config.useChinese and "取消" or "Cancel", UI.CONFIRM_CANCEL.x, UI.CONFIRM_CANCEL.y, UI.CONFIRM_CANCEL.w, UI.CONFIRM_CANCEL.h, C.secondary, hoverBtn == "confirm_cancel")
end

-- 相机可见格范围（Phase 3b：缩放后只绘制视口内的格子，减少移动端冗余重绘；
-- 桌面恒等 / 未启用相机时 = 全图，行为与旧版一致）
local function visibleTileRange()
  if not config:cameraActive() then return 1, config.MAP_W, 1, config.MAP_H end
  local x0, y0 = config.mapOffsetX or 0, config.mapOffsetY or 0
  local left, top = config:screenToMap(0, 0)
  local right, bottom = config:screenToMap(config.CAM_VIEW_W, config.CAM_VIEW_H)
  local tx0 = math.max(1, math.floor((left - x0) / 40) + 1)
  local ty0 = math.max(1, math.floor((top - y0) / 40) + 1)
  local tx1 = math.min(config.MAP_W, math.ceil((right - x0) / 40))
  local ty1 = math.min(config.MAP_H, math.ceil((bottom - y0) / 40))
  return tx0, tx1, ty0, ty1
end
UI.visibleTileRange = visibleTileRange

function UI.draw(game)
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  local ox, oy = config.mapOffsetX or 0, config.mapOffsetY or 0

  -- 战场相机（Phase 3）：触屏模式可能缩放 / 平移；地图空间绘制全部包在相机变换内，
  -- 变换参数与命中端（config:screenToMap）同一来源（config.camZoom/camX/camY）
  local cam = config:cameraActive()
  if cam then
    -- LÖVE 11 的 scissor 是「屏幕坐标」且不受变换影响，push/pop 也不会还原：
    --   ① 需手动换算居中偏移与缩放（否则 SCALE≠1 / OFFSET≠0 时裁剪区错位）；
    --   ② 相机层结束时必须显式复位（见本函数末尾），否则右侧面板与后续帧全被裁掉。
    local sc = config.SCALE or 1
    love.graphics.setScissor(config.OFFSET_X or 0, config.OFFSET_Y or 0,
      math.floor(config.CAM_VIEW_W * sc), math.floor(config.CAM_VIEW_H * sc))
    love.graphics.push()
    love.graphics.translate(config.CAM_VIEW_W / 2, config.CAM_VIEW_H / 2)
    love.graphics.scale(config.camZoom, config.camZoom)
    love.graphics.translate(-config.camX, -config.camY)
  end

  -- 地图（相机裁剪：只绘制可见范围内的格子）
  local vx0, vx1, vy0, vy1 = visibleTileRange()
  for y = vy0, vy1 do
    for x = vx0, vx1 do
      local rx, ry = ox + (x - 1) * 40, oy + (y - 1) * 40
      local t = Map.getTerrain(game.map, x, y)
      local c
      if t == 1 then
        c = (x + y) % 2 == 0 and C.tileWater or { C.tileWater[1]*0.85, C.tileWater[2]*0.85, C.tileWater[3]*0.85 }
      elseif t == 2 then
        c = (x + y) % 2 == 0 and C.tileBuilding or C.tileBuildingAlt
      else
        c = (x + y) % 2 == 0 and C.tileGrass or C.tileGrassAlt
      end
      love.graphics.setColor(c)
      love.graphics.rectangle("fill", rx, ry, 39, 39)

      -- 出生区 / 战役部署区
      if game:isDeployTile(x, y, 1) and game.state <= config.GameState.BUY_P2 then
        love.graphics.setColor(C.p1[1], C.p1[2], C.p1[3], 0.15)
        love.graphics.rectangle("fill", rx, ry, 39, 39)
      elseif game:isDeployTile(x, y, 2) and game.state == config.GameState.BUY_P2 then
        love.graphics.setColor(C.p2[1], C.p2[2], C.p2[3], 0.15)
        love.graphics.rectangle("fill", rx, ry, 39, 39)
      end

      -- 移动范围
      if config.showMoveRange and game.movableTiles[y] and game.movableTiles[y][x] then
        love.graphics.setColor(0.2, 0.9, 0.25, 0.3)
        love.graphics.rectangle("fill", rx, ry, 39, 39)
        love.graphics.setColor(0.2, 0.9, 0.25, 0.5)
        love.graphics.rectangle("line", rx + 1, ry + 1, 37, 37)
      end

      -- 攻击范围
      if config.showAttackRange and game.selectedUnit and game.selectedUnit.owner == game.currentPlayer
          and not game.selectedUnit.hasAttacked and game.selectedUnit.range > 0 then
        local dist = math.abs(x - game.selectedUnit.x) + math.abs(y - game.selectedUnit.y)
        if dist <= game.selectedUnit.range and dist > 0 then
          love.graphics.setColor(0.95, 0.25, 0.2, 0.2)
          love.graphics.rectangle("fill", rx, ry, 39, 39)
        end
      end

      -- 网格
      if config.showGrid then
        love.graphics.setColor(0, 0, 0, 0.2)
        love.graphics.rectangle("line", rx, ry, 40, 40)
      end

      -- 悬停格子描边
      if game.hoveredTile and game.hoveredTile.x == x and game.hoveredTile.y == y then
        love.graphics.setColor(1, 1, 1, 0.45)
        love.graphics.setLineWidth(2)
        love.graphics.rectangle("line", rx + 1, ry + 1, 37, 37)
        love.graphics.setLineWidth(1)
      end
    end
  end

  -- 单位
  love.graphics.setFont(config.mainFont)
  for _, u in ipairs(game.units) do
    local anim
    for _, a in ipairs(game.moveAnimations) do
      if a.unit == u then anim = a; break end
    end
    local drawX, drawY
    if anim then
      local p = easeInOutQuad(math.max(0, math.min(1, anim.progress)))
      drawX = ox + ((anim.startX + (anim.targetX - anim.startX) * p) - 1) * 40 + 20
      drawY = oy + ((anim.startY + (anim.targetY - anim.startY) * p) - 1) * 40 + 20
    else
      drawX = ox + (u.x - 1) * 40 + 20
      drawY = oy + (u.y - 1) * 40 + 20
    end

    local isP1 = u.owner == 1
    local acted = u.movePoints < u.speed or u.hasAttacked
    local sel = u == game.selectedUnit
    local defKey
    for k, v in pairs(UnitDefs) do if v == u.def then defKey = k; break end end
    local img = unitImages[defKey]
    local ss = 22

    -- 将领标记（金色外环 + 顶部小旗）：与普通单位一眼区分
    if u.isGeneral then
      love.graphics.setColor(0.95, 0.78, 0.25)
      love.graphics.setLineWidth(2)
      love.graphics.rectangle("line", drawX - ss / 2 - 3, drawY - ss / 2 - 3, ss + 6, ss + 6)
      love.graphics.setLineWidth(1)
      love.graphics.rectangle("fill", drawX - 3, drawY - ss / 2 - 9, 6, 5)
    end

    -- 选中框
    if sel then
      love.graphics.setColor(0.95, 0.85, 0.15)
      love.graphics.setLineWidth(2)
      love.graphics.rectangle("line", drawX - ss / 2 - 2, drawY - ss / 2 - 2, ss + 4, ss + 4)
      love.graphics.setLineWidth(1)
    end

    -- 建筑掩体
    if u.isInBuilding then
      love.graphics.setColor(C.tileBuilding)
      love.graphics.rectangle("fill", drawX - 17, drawY - 17, 34, 34)
      love.graphics.setColor(C.tileBuildingAlt)
      love.graphics.rectangle("line", drawX - 17, drawY - 17, 34, 34)
    end

    -- 单位贴图/方块
    if img then
      local r, g, b = 1, 1, 1
      if not isP1 then
        r, g, b = acted and 0.65 or 0.9, acted and 0.45 or 0.55, acted and 0.45 or 0.55
      elseif acted then r, g, b = 0.55, 0.55, 0.6 end
      love.graphics.setColor(r, g, b)
      love.graphics.draw(img, drawX, drawY, 0, ss / img:getWidth(), ss / img:getHeight(),
                         img:getWidth() / 2, img:getHeight() / 2)
    else
      local bg, border
      if isP1 then
        bg = acted and {0.5, 0.5, 0.55} or C.p1
        border = {0.2, 0.4, 0.75}
      else
        bg = acted and {0.6, 0.4, 0.4} or C.p2
        border = {0.75, 0.2, 0.2}
      end
      love.graphics.setColor(bg)
      love.graphics.rectangle("fill", drawX - ss / 2, drawY - ss / 2, ss, ss)
      love.graphics.setColor(border)
      love.graphics.rectangle("line", drawX - ss / 2, drawY - ss / 2, ss, ss)
      if u.def.symbol and u.def.symbol ~= "" then
        love.graphics.setColor(C.text)
        love.graphics.printf(u.def.symbol, drawX - ss / 2, drawY - ss / 2 + 1, ss, "center")
      end
    end

    -- 血条
    drawHP(drawX - 16, drawY - 22, 32, u.hp, u.maxHp)

    -- 残血数字
    if u.hp < u.maxHp then
      love.graphics.setColor(u.hp < u.maxHp * 0.3 and C.danger or C.text)
      love.graphics.print(u.hp, drawX - 10, drawY + 14)
    end
  end

  -- 键盘光标（仅键盘操作模式显示：淡色高亮 + 四角括号）
  if game.keyboardMode and game.cursor and not game.winner
     and (game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2
          or game.state == config.GameState.TURN) then
    local rx = ox + (game.cursor.x - 1) * 40
    local ry = oy + (game.cursor.y - 1) * 40
    love.graphics.setColor(C.primary[1], C.primary[2], C.primary[3], 0.12)
    love.graphics.rectangle("fill", rx, ry, 39, 39)
    love.graphics.setColor(C.primary)
    love.graphics.setLineWidth(2)
    local s = 11
    local l, r, t, b = rx + 1, rx + 39, ry + 1, ry + 39
    love.graphics.line(l, t + s, l, t, l + s, t)     -- 左上
    love.graphics.line(r - s, t, r, t, r, t + s)     -- 右上
    love.graphics.line(l, b - s, l, b, l + s, b)     -- 左下
    love.graphics.line(r - s, b, r, b, r, b - s)     -- 右下
    love.graphics.setLineWidth(1)
  end

  -- 攻击预览（悬停敌方单位时的连线与数值提示）
  local pv = game.hoverPreview
  if pv then
    local su = game.selectedUnit
    local tx, ty = ox + (pv.x - 1) * 40 + 20, oy + (pv.y - 1) * 40 + 20
    if su then
      local ax, ay = ox + (su.x - 1) * 40 + 20, oy + (su.y - 1) * 40 + 20
      love.graphics.setColor(0.95, 0.3, 0.25, 0.55)
      love.graphics.setLineWidth(2)
      love.graphics.line(ax, ay, tx, ty)
      love.graphics.setLineWidth(1)
    end
    local text
    if pv.lethal then
      text = config.useChinese and "击溃" or "KILL"
    else
      text = "-" .. pv.dmg
      if not pv.ranged and pv.counter > 0 then
        text = text .. " /反-" .. pv.counter
      end
    end
    local tw = config.mainFont:getWidth(text) + 12
    love.graphics.setColor(0, 0, 0, 0.78)
    love.graphics.rectangle("fill", tx - tw / 2, ty - 42, tw, 17)
    love.graphics.setColor(pv.lethal and { 1, 0.35, 0.3 } or { 1, 0.78, 0.35 })
    love.graphics.printf(text, tx - tw / 2, ty - 41, tw, "center")
  end

  if cam then
    love.graphics.pop()
    love.graphics.setScissor()          -- 相机层结束：显式复位裁剪区（push/pop 不会还原 scissor）
  end

  -- FPS（右上角，屏幕空间：不随地图缩放）
  if config.showFPS then
    love.graphics.setColor(C.textDim)
    love.graphics.setFont(config.mainFont)
    love.graphics.print("FPS " .. love.timer.getFPS(), 858, 8)
  end

  -- 触屏缩放控件（Phase 3）
  drawZoomControls()

  -- 右侧面板
  local py = 10

  -- 面板底色
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", PX - 5, 0, PW + 10, 560)
  love.graphics.setColor(C.primaryDim)
  love.graphics.rectangle("fill", PX - 5, 0, 3, 560)

  -- 资金
  love.graphics.setColor(C.text)
  love.graphics.setFont(config.mainFont)
  love.graphics.print((config.useChinese and "指挥官 " or "COMMANDER ") .. "P" .. game.currentPlayer, PX, py)
  love.graphics.setColor(C.accent)
  love.graphics.print("$" .. game.funds[game.currentPlayer], PX + 190, py)
  py = py + 24

  -- 分隔
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("fill", PX, py, PW, 1)
  py = py + 6

  -- 购买阶段
  if game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2 then
    love.graphics.setColor(C.textDim)
    love.graphics.print(config.useChinese and "选择单位:" or "Select Unit:", PX, py)
    py = py + 18

    local m, rows, finish = buyPanelLayout(game)
    for _, row in ipairs(rows) do
      local def = UnitDefs[row.key]
      local hov = hoverBtn == ("unit_" .. row.key)
      local sel = game.selectedDef == row.key

      -- 条目底色
      love.graphics.setColor(hov and C.cardHover or (sel and C.surfaceAlt or C.card))
      love.graphics.rectangle("fill", PX, row.y, PW, row.h - 1)

      if sel then
        love.graphics.setColor(C.primary)
        love.graphics.rectangle("line", PX, row.y, PW, row.h - 1)
      end

      -- 色块（随行高垂直居中）
      local chipY = row.y + (row.h - m.chip) / 2
      love.graphics.setColor(def.color)
      love.graphics.rectangle("fill", PX + 3, chipY, m.chip, m.chip)
      if def.symbol and def.symbol ~= "" then
        love.graphics.setColor(C.text)
        love.graphics.printf(def.symbol, PX + 3, chipY + 2, m.chip, "center")
      end

      -- 名称 + 花费 + 属性（文字垂直居中）
      local textY = row.y + (row.h - config.mainFont:getHeight()) / 2
      local name = config.useChinese and def.nameCN or def.nameEN
      local afford = game.funds[game.currentPlayer] >= def.cost
      love.graphics.setColor(afford and C.text or C.textDim)
      love.graphics.print(name, PX + m.chip + 8, textY)
      love.graphics.setColor(afford and C.accent or C.danger)
      love.graphics.print("$" .. def.cost, PX + 100, textY)

      love.graphics.setColor(C.textDim)
      local info = "HP" .. def.hp .. " M" .. def.melee
      if def.range and def.range > 0 then info = info .. " R" .. def.range end
      love.graphics.print(info, PX + 142, textY)
    end

    -- 购买完成
    local finText = config.useChinese and "购买完成" or "Finish"
    btnCenter(finText, PX, finish.y, PW, finish.h, C.primary, hoverBtn == "finish")
  end

  -- 回合阶段
  if game.state == config.GameState.TURN then
    local phaseLabel = game.turnPhase == config.TurnPhase.MOVE
        and (config.useChinese and "移动阶段" or "Move Phase")
        or (config.useChinese and "攻击阶段" or "Attack Phase")
    love.graphics.setColor(game.turnPhase == config.TurnPhase.MOVE and C.success or C.danger)
    love.graphics.print("▶ " .. phaseLabel, PX, py)
    py = py + 24

    -- 选中单位信息（固定占 64 高，与 turnPanelLayout 对齐）
    if game.selectedUnit then
      local su = game.selectedUnit
      love.graphics.setColor(C.textDim)
      love.graphics.print(config.useChinese and su.def.nameCN or su.def.nameEN, PX, py)
      py = py + 14

      love.graphics.setColor(C.text)
      love.graphics.print("HP: ", PX, py)
      drawHP(PX + 28, py + 2, 80, su.hp, su.maxHp)
      py = py + 14

      love.graphics.setColor(C.textDim)
      love.graphics.print("MP " .. su.movePoints .. "/" .. su.speed, PX, py)
      py = py + 12

      love.graphics.setColor(su.hasAttacked and C.danger or C.success)
      love.graphics.print(su.hasAttacked
          and (config.useChinese and "已行动" or "Done")
          or (config.useChinese and "待命" or "Ready"), PX, py)
      py = py + 18

      love.graphics.setColor(C.surfaceAlt)
      love.graphics.rectangle("fill", PX, py, PW, 1)
      py = py + 6
    end

    -- 操作按钮（几何来自 turnPanelLayout，命中与绘制严格一致）
    local _, switch, endturn, undo, general = turnPanelLayout(game)
    if general then
      local g = game.general
      local skill = config.useChinese and (g.skillNameCN or "激励") or (g.skillNameEN or "Inspire")
      btnCenter((config.useChinese and "将领技能：" or "General: ") .. skill,
                PX, general.y, PW, general.h, C.primary, hoverBtn == "general_skill")
    end
    if switch then
      btnCenter(config.useChinese and "→ 攻击" or "→ Attack", PX, switch.y, PW, switch.h, C.secondary, hoverBtn == "switch_phase")
    end
    btnCenter(config.useChinese and "结束回合" or "End Turn", PX, endturn.y, PW, endturn.h, C.secondary, hoverBtn == "end_turn")
    if undo then
      btnCenter(config.useChinese and "撤销移动" or "Undo Move", PX, undo.y, PW, undo.h, C.secondary, hoverBtn == "undo")
    end
  end

  -- 触屏：面板右下「菜单」按钮（替代 ESC）
  if config.touchUI and (game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2
     or game.state == config.GameState.TURN) then
    local b = UI.MENU_BTN
    btnCenter(config.useChinese and "菜单" or "Menu", b.x, b.y, b.w, b.h, C.secondary, hoverBtn == "open_menu")
  end

  -- 游戏结束
  if game.state == config.GameState.GAMEOVER and game.winner then
    love.graphics.setColor(0, 0, 0, 0.8)
    love.graphics.rectangle("fill", 0, 0, 800, 560)
    love.graphics.setColor(C.primary)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf(config.useChinese and "玩家 " .. game.winner .. " 胜利！" or "Player " .. game.winner .. " wins!",
                         0, 240, 800, "center")
    love.graphics.setColor(C.textDim)
    love.graphics.setFont(config.mainFont)
    if config.touchUI then
      love.graphics.printf(config.useChinese and "点击下方按钮返回菜单" or "Tap the button below to return",
                           0, 270, 800, "center")
      local b = UI.GAMEOVER_BTN
      btnCenter(config.useChinese and "返回主菜单" or "Main Menu", b.x, b.y, b.w, b.h, C.primary, hoverBtn == "gomenu")
    else
      love.graphics.printf(config.useChinese and "按 R 返回菜单" or "Press R to return", 0, 270, 800, "center")
    end
  end

  -- 战场横幅（回合开始 / 援军抵达；屏幕空间，仅覆盖地图区）
  if game.banner then
    local b = game.banner
    local t, dur = b.t or 0, b.dur or 1.8
    local alpha = 1
    if t < 0.15 then alpha = t / 0.15
    elseif t > dur - 0.35 then alpha = math.max(0, (dur - t) / 0.35) end
    love.graphics.setColor(0, 0, 0, 0.62 * alpha)
    love.graphics.rectangle("fill", 0, 104, 800, 36)
    love.graphics.setColor(C.primary[1], C.primary[2], C.primary[3], alpha)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf(b.text or "", 0, 113, 800, "center")
  end

  -- 单位信息卡（悬停己方/敌方单位时显示详细属性；触屏无悬停，不显示）
  if not config.touchUI and game.hoveredTile and #game.moveAnimations == 0
     and (game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2
          or game.state == config.GameState.TURN)
     and game.state ~= config.GameState.GAMEOVER then
    local hu = game:getUnitAt(game.hoveredTile.x, game.hoveredTile.y)
    if hu then
      local cardX, cardY, cardW, cardH = PX, 420, PW, 92
      love.graphics.setColor(0, 0, 0, 0.72)
      love.graphics.rectangle("fill", cardX, cardY, cardW, cardH)
      love.graphics.setColor(C.surfaceAlt)
      love.graphics.rectangle("line", cardX, cardY, cardW, cardH)
      local isP1 = hu.owner == 1
      love.graphics.setColor(isP1 and C.p1 or C.p2)
      love.graphics.rectangle("fill", cardX, cardY, 3, cardH)
      local name = hu.customName or (hu.def and (config.useChinese and hu.def.nameCN or hu.def.nameEN)) or "?"
      if hu.isGeneral then name = name .. (config.useChinese and " · 将领" or " · General") end
      love.graphics.setColor(C.text)
      love.graphics.print(clipText(name, cardW - 16), cardX + 10, cardY + 8)
      love.graphics.setColor(C.textDim)
      love.graphics.print(string.format("HP %d/%d", hu.hp, hu.maxHp), cardX + 10, cardY + 28)
      love.graphics.print(string.format(config.useChinese and "近战 %d" or "Melee %d", hu.melee or 0),
                          cardX + 110, cardY + 28)
      love.graphics.print(string.format(config.useChinese and "移动 %d" or "Move %d", hu.speed or 0),
                          cardX + 10, cardY + 46)
      -- 远程射程与伤害（炮兵 / 步兵）
      local rng = hu.range or 0
      if rng > 0 then
        local parts = {}
        for r = 1, rng do
          local d = hu.rangeDmgTable and hu.rangeDmgTable[r]
          if d and d > 0 then parts[#parts + 1] = r .. ":" .. d end
        end
        love.graphics.setColor(C.textDim)
        love.graphics.print(clipText((config.useChinese and "射程 " or "Range ") .. table.concat(parts, " "), cardW - 20),
                            cardX + 110, cardY + 46)
      end
      -- 状态行：建筑掩体 / 已行动
      local st = {}
      if hu.isInBuilding then st[#st + 1] = config.useChinese and "建筑掩体" or "In cover" end
      if (hu.movePoints or 0) <= 0 and not hu.hasAttacked then
        st[#st + 1] = config.useChinese and "移动耗尽" or "No move left"
      end
      if hu.hasAttacked then st[#st + 1] = config.useChinese and "已攻击" or "Attacked" end
      if #st > 0 then
        love.graphics.setColor(C.secondary)
        love.graphics.print(clipText(table.concat(st, " · "), cardW - 16), cardX + 10, cardY + 66)
      end
    end
  end

  -- 战役目标 HUD（左侧悬浮条，日志条上方；主/奖励目标与进度）
  if game.objectives and game.state ~= config.GameState.GAMEOVER
     and (game.state == config.GameState.BUY_P1 or game.state == config.GameState.BUY_P2
          or game.state == config.GameState.TURN) then
    local lines = Objective.hudLines(game)
    local showN = math.min(#lines, 4)
    if showN > 0 then
      local h = (showN + 1) * 16 + 8
      local y0 = 528 - h
      love.graphics.setColor(0, 0, 0, 0.62)
      love.graphics.rectangle("fill", 5, y0, 430, h)
      love.graphics.setColor(C.surfaceAlt)
      love.graphics.rectangle("line", 5, y0, 430, h)
      love.graphics.setColor(C.primary)
      love.graphics.print(config.useChinese and "战役目标" or "OBJECTIVES", 12, y0 + 4)
      for i = 1, showN do
        local ln = lines[i]
        love.graphics.setColor(ln.done and C.success or (ln.failed and C.danger or C.text))
        love.graphics.print(ln.text, 12, y0 + 4 + i * 16)
      end
    end
  end

  -- 日志
  local inNetPlay = config.currentState == config.GameState.NET_PLAY and network and network.connected
  if game.logText and game.logText ~= "" and game.state ~= config.GameState.GAMEOVER and not inNetPlay then
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", 5, 534, 790, 22)
    love.graphics.setColor(C.textDim)
    love.graphics.setFont(config.mainFont)
    love.graphics.print(game.logText, 10, 536)
  end

  -- 联机聊天浮层
  if inNetPlay then
    drawChatOverlay()
  end

  -- 确认框（最顶层模态）
  if game.confirmDialog then
    drawConfirmDialog(game)
  end

  love.graphics.pop()
end

local function utf8Chars(str)
  local chars = {}
  local n = #str
  local i = 1
  while i <= n do
    local b = str:byte(i)
    local len = 1
    if b >= 0xF0 then len = 4
    elseif b >= 0xE0 then len = 3
    elseif b >= 0xC0 then len = 2
    end
    chars[#chars + 1] = str:sub(i, i + len - 1)
    i = i + len
  end
  return chars
end

clipText = function(text, maxPx)
  if config.mainFont:getWidth(text) <= maxPx then return text end
  local out = ""
  for _, c in ipairs(utf8Chars(text)) do
    local t2 = out .. c
    if config.mainFont:getWidth(t2) > maxPx - 8 then break end
    out = t2
  end
  return out .. "…"
end

-- 局内聊天浮层（左下角）
function drawChatOverlay()
  local bw, bh = 430, 130
  local bx, by = 10, 560 - bh - 8
  love.graphics.setColor(0, 0, 0, 0.65)
  love.graphics.rectangle("fill", bx, by, bw, bh)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", bx, by, bw, bh)

  love.graphics.setColor(C.textDim)
  love.graphics.print(config.useChinese and "聊天 (回车打开/发送, ESC 关闭)" or "Chat (Enter: open/send, ESC: close)", bx + 6, by + 3)

  local log = network.chatLog
  local startIdx = math.max(1, #log - 4)
  local y = by + 21
  for i = startIdx, #log do
    local cm = log[i]
    if cm.system then
      love.graphics.setColor(C.secondary)
      love.graphics.print(clipText(cm.text, 400), bx + 6, y)
    else
      love.graphics.setColor(cm.me and C.primary or C.text)
      local label = (cm.name or "?") .. ": "
      love.graphics.print(label, bx + 6, y)
      love.graphics.setColor(C.text)
      love.graphics.print(clipText(cm.text, 320), bx + 6 + config.mainFont:getWidth(label), y)
    end
    y = y + 18
  end

  -- 输入行
  love.graphics.setColor(C.card)
  love.graphics.rectangle("fill", bx + 4, by + bh - 24, bw - 8, 20)
  love.graphics.setColor(C.text)
  if network.chatOpen then
    love.graphics.print(clipText(network.chatInput, bw - 24) .. "|", bx + 8, by + bh - 22)
  else
    love.graphics.setColor(C.textDim)
    love.graphics.print(config.useChinese and "按回车打开聊天..." or "Press Enter to chat...", bx + 8, by + bh - 22)
  end
end

function UI.setHover(name)
  if hoverBtn ~= name then
    hoverBtn = name
    -- 触屏无悬停概念，仅保留高亮不播放音效
    if name and not config.touchUI then Audio.play("hover") end
  end
end

return UI
