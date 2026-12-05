-- src/menu.lua : 菜单系统（游戏化风格）
-- 包含：主菜单 / 设置 / 模组管理 / 游戏内菜单 / 联机大厅 / 联机房间 / 等待界面
local config = require("src.config")
local Map = require("src.map")
local UI = require("src.ui")
local network = require("src.network")
local modloader = require("src.modloader")
local Audio = require("src.audio")
local C = config.Color
local Menu = {}

Menu.selection = 1
Menu.modList = {}
Menu.selectedMod = nil
Menu.inputTarget = nil
Menu.nameInput = ""
Menu.ipInput = ""
Menu.portInput = tostring(network.DEFAULT_PORT or 26000)
Menu.netHistory = {}
Menu.errorMsg = nil
Menu.inRoom = false
Menu.hoverItem = nil
Menu.chatActive = false
Menu.chatInput = ""

-- 模组管理滚动
Menu.modScroll = 0

-- 提示气泡
Menu.netToast = nil
Menu.netToastUntil = 0
Menu.modToast = nil
Menu.modToastUntil = 0

-- ========== 工具 ==========

local function clamp(v, lo, hi)
  return math.max(lo, math.min(hi, v))
end

local function utf8RemoveLastChar(str)
  if #str == 0 then return str end
  local i = #str
  while i > 0 do
    local b = str:byte(i)
    if b < 0x80 or b >= 0xC0 then break end
    i = i - 1
  end
  return str:sub(1, i - 1)
end

-- 逐字符遍历 UTF-8 字符串（不依赖 utf8 库，兼容所有 LÖVE 版本）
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

-- 过滤控制字符，保留中文等所有可见字符
local function sanitizeText(t)
  return tostring(t or ""):gsub("[%z\1-\31]", "")
end

local function clipText(text, maxPx)
  if config.mainFont:getWidth(text) <= maxPx then return text end
  local out = ""
  for _, c in ipairs(utf8Chars(text)) do
    local t2 = out .. c
    if config.mainFont:getWidth(t2) > maxPx - 8 then break end
    out = t2
  end
  return out .. "…"
end

local function showToast(kind, msg)
  if kind == "mod" then
    Menu.modToast = msg
    Menu.modToastUntil = love.timer.getTime() + 1.8
  else
    Menu.netToast = msg
    Menu.netToastUntil = love.timer.getTime() + 1.8
  end
end

-- 复制错误信息到剪贴板
function Menu.copyError()
  if not Menu.errorMsg or Menu.errorMsg == "" then return false end
  love.system.setClipboardText(Menu.errorMsg)
  showToast("net", config.useChinese and "错误信息已复制" or "Error copied to clipboard")
  return true
end

-- 文本换行（按像素宽度分割，以空格/中文字符为断点）
local function wrapText(text, maxWidth)
  if not text or text == "" then return {} end
  local lines = {}
  local currentLine = ""
  for word in tostring(text):gmatch("%S+") do
    local testLine = currentLine == "" and word or currentLine .. " " .. word
    if config.mainFont and config.mainFont:getWidth(testLine) > maxWidth then
      if currentLine ~= "" then
        table.insert(lines, currentLine)
        currentLine = word
      else
        table.insert(lines, word)
        currentLine = ""
      end
    else
      currentLine = testLine
    end
  end
  if currentLine ~= "" then table.insert(lines, currentLine) end
  return lines
end

-- btnCenter 在下方定义：此处先声明为局部变量，供错误弹窗等前置函数捕获
-- （若直接用 local function 定义在后方，前置函数会把 btnCenter 当成全局 → nil）
local btnCenter

-- 错误弹窗（含复制按钮；hoverItem: "err" = 确定, "errc" = 复制）
local function drawErrorPopup()
  love.graphics.setColor(0, 0, 0, 0.8)
  love.graphics.rectangle("fill", 0, 0, 1060, 560)
  local pw, ph = 460, 180
  local px, pby = (1060 - pw) / 2, (560 - ph) / 2
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", px, pby, pw, ph)
  love.graphics.setColor(C.danger)
  love.graphics.printf(config.useChinese and "提示" or "Notice", px, pby + 12, pw, "center")
  love.graphics.setColor(C.text)
  local lines = wrapText(Menu.errorMsg, pw - 30)
  for li, line in ipairs(lines) do
    love.graphics.print(line, px + 15, pby + 40 + (li - 1) * 18)
  end
  btnCenter(config.useChinese and "复制" or "Copy", px + pw / 2 - 110, pby + ph - 36, 100, 26,
            C.secondary, Menu.hoverItem == "errc")
  btnCenter(config.useChinese and "确定" or "OK", px + pw / 2 + 10, pby + ph - 36, 100, 26,
            C.primary, Menu.hoverItem == "err")
end

-- 错误弹窗按钮区域（逻辑坐标，供鼠标处理复用）
local function errorPopupButtons()
  local pw, ph = 460, 180
  local px, pby = (1060 - pw) / 2, (560 - ph) / 2
  return {
    copy = { x = px + pw / 2 - 110, y = pby + ph - 36, w = 100, h = 26 },
    ok   = { x = px + pw / 2 + 10,  y = pby + ph - 36, w = 100, h = 26 },
  }
end

local function drawToast(msg, y)
  if not msg then return end
  local w = config.mainFont:getWidth(msg) + 28
  local x = 530 - w / 2
  love.graphics.setColor(0, 0, 0, 0.82)
  love.graphics.rectangle("fill", x, y, w, 26)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", x, y, w, 26)
  love.graphics.setColor(C.text)
  love.graphics.print(msg, x + 14, y + 4)
end

local function luminance(c)
  return 0.2126 * c[1] + 0.7152 * c[2] + 0.0722 * c[3]
end

function btnCenter(text, x, y, w, h, color, hover, active)
  local c = active and { color[1]*0.8, color[2]*0.8, color[3]*0.8 } or (hover and { color[1]*1.3, color[2]*1.3, color[3]*1.3 } or color)
  love.graphics.setColor(C.shadow)
  love.graphics.rectangle("fill", x + 2, y + 3, w, h)
  love.graphics.setColor(c)
  love.graphics.rectangle("fill", x, y, w, h)
  love.graphics.setColor(active and C.primary or C.surfaceAlt)
  love.graphics.rectangle("fill", x, y, 3, h)
  if active then
    love.graphics.setColor(C.text)
    love.graphics.rectangle("line", x, y, w, h)
  end
  love.graphics.setColor(luminance(c) < 0.35 and C.text or C.textDark)
  love.graphics.printf(text, x, y + (h - config.mainFont:getHeight()) / 2, w, "center")
end

local function inputField(label, value, x, y, w, h, focused)
  love.graphics.setColor(C.textDim)
  love.graphics.print(label, x, y + 3)
  local fx = x + config.mainFont:getWidth(label) + 4
  local fw = w - (fx - x)
  love.graphics.setColor(focused and C.cardHover or C.card)
  love.graphics.rectangle("fill", fx, y, fw, h)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", fx, y, fw, h)
  if focused then
    love.graphics.setColor(C.primary)
    love.graphics.rectangle("line", fx, y, fw, h)
  end
  love.graphics.setColor(C.text)
  love.graphics.print(value .. (focused and "|" or ""), fx + 4, y + 3)
end

local function wrapText(text, maxW)
  local lines, current, word = {}, "", ""
  local function flushWord()
    if word == "" then return end
    if current ~= "" and config.mainFont:getWidth(current) + config.mainFont:getWidth(" ") + config.mainFont:getWidth(word) > maxW then
      lines[#lines+1] = current
      current = ""
    end
    current = current == "" and word or (current .. " " .. word)
    word = ""
  end
  for _, c in ipairs(utf8Chars(text)) do
    if c == " " or c == "\t" then
      flushWord()
    else
      word = word .. c
      if config.mainFont:getWidth(word) > maxW then
        if current ~= "" then lines[#lines+1] = current; current = "" end
        local rest = word
        word = ""
        while config.mainFont:getWidth(rest) > maxW do
          local part = ""
          for _, c2 in ipairs(utf8Chars(rest)) do
            if config.mainFont:getWidth(part .. c2) > maxW then break end
            part = part .. c2
          end
          if part == "" then break end
          lines[#lines+1] = part
          rest = rest:sub(#part + 1)
        end
        word = rest
      end
    end
  end
  flushWord()
  if current ~= "" then lines[#lines+1] = current end
  return lines
end

local function title(text, y)
  love.graphics.setColor(C.primary)
  love.graphics.setFont(config.mainFont)
  love.graphics.printf(text, 0, y, 1060, "center")
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("fill", 350, y + 28, 360, 2)
end

-- ========== 主菜单 ==========

local function hasSaveGame()
  local g = _G.game
  return g and g.hasSave and g:hasSave()
end
local function getMain()
  if hasSaveGame() then
    return config.useChinese and {"继续游戏", "本地热座", "BOT模式", "战役模式", "多人联机", "模组管理", "设置", "退出"}
        or {"Continue", "Local Hotseat", "Bot Game", "Campaign", "Multiplayer", "Mod Manager", "Settings", "Quit"}
  else
    return config.useChinese and {"本地热座", "BOT模式", "战役模式", "多人联机", "模组管理", "设置", "退出"}
        or {"Local Hotseat", "Bot Game", "Campaign", "Multiplayer", "Mod Manager", "Settings", "Quit"}
  end
end

-- 主菜单动作顺序（与 getMain 一一对应）
local function mainActions()
  return { "hotseat", "bot", "campaign", "net", "mods", "settings", "quit" }
end

-- 继续游戏（打开存档菜单）
function Menu.doContinue()
  config.previousState = config.GameState.MENU
  config:setState(config.GameState.SAVE_MENU)
  Menu.selection = 1
end

function Menu.drawMain()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  love.graphics.setColor(C.primaryDim)
  love.graphics.rectangle("fill", 0, 0, 10, 560)
  love.graphics.rectangle("fill", 1050, 0, 10, 560)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("fill", 80, 155, 900, 1)
  love.graphics.rectangle("fill", 80, 490, 900, 1)

  love.graphics.setColor(C.primary)
  love.graphics.setFont(config.mainFont)
  love.graphics.printf("NAPOLEON WAR", 0, 60, 1060, "center")

  love.graphics.setColor(C.textDim)
  love.graphics.setFont(config.mainFont)
  love.graphics.printf(config.useChinese and "拿破仑时期回合制战术兵棋" or "Napoleonic Tactical Wargame",
                       0, 100, 1060, "center")

  love.graphics.setColor(C.primaryDim)
  love.graphics.printf("1803  /  1815", 0, 128, 1060, "center")

  local cx, cy = 530, 180
  local bw, bh, gap = 220, 36, 8
  local opts = getMain()
  for i, text in ipairs(opts) do
    btnCenter(text, cx - bw / 2, cy + (i - 1) * (bh + gap), bw, bh,
              Menu.selection == i and C.primary or C.card,
              Menu.hoverItem == "m" .. i, Menu.selection == i)
  end

  love.graphics.setColor(C.textDim)
  love.graphics.setFont(config.mainFont)
  love.graphics.print(config.VERSION, 10, 542)

  -- 错误弹窗
  if Menu.errorMsg then
    drawErrorPopup()
  end

  love.graphics.pop()
end

-- ========== 地图选择 ==========

Menu.mapList = {}
Menu.mapSelection = 1
Menu.mapScroll = 0

-- 地图选择列表布局（绘制 / 命中 / 滚动共用；8 行可一次展示全部内置地图，模组图超出后滚动）
local MAP_LIST_ROWS, MAP_LIST_RH = 8, 38
Menu.MAP_LIST_ROWS, Menu.MAP_LIST_RH = MAP_LIST_ROWS, MAP_LIST_RH

function Menu.openMapSelect()
  -- 内置地图（固定顺序）+ 模组地图（ModLoader 列表中的内置经典图已由 Map.builtinMaps 覆盖）
  Menu.mapList = Map.builtinMaps()
  if modloader and modloader.getMapList then
    for _, m in ipairs(modloader:getMapList()) do
      if m.mod then Menu.mapList[#Menu.mapList + 1] = m end
    end
  end
  Menu.mapSelection = 1
  Menu.mapScroll = 0
  for i, m in ipairs(Menu.mapList) do
    if m.key == config.mapChoice then Menu.mapSelection = i end
  end
  config:setState(config.GameState.MAP_SELECT)
end

-- 开始所选地图的对战（BOT / 热座）
function Menu.startSelectedMap()
  local m = Menu.mapList[Menu.mapSelection]
  if not m then return end
  config.mapChoice = m.key
  local g = _G.game
  if g then
    if config.isBotGame then g:initBotGame() else g:initGame() end
  end
  config:startGame()
end

function Menu.drawMapSelect()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  title(config.useChinese and "选择地图" or "Select Map", 55)
  love.graphics.setColor(C.primaryDim)
  love.graphics.printf(config.useChinese and "选择对战地图（联机对战固定使用经典地图）" or "Choose a battlefield (online always uses Classic)", 0, 86, 1060, "center")

  local list = Menu.mapList
  local rows, rh, top = MAP_LIST_ROWS, MAP_LIST_RH, 130
  local x0, w = 280, 500
  local maxScroll = math.max(0, #list - rows)
  Menu.mapScroll = clamp(Menu.mapScroll, 0, maxScroll)
  for i = 1, math.min(rows, #list) do
    local m = list[Menu.mapScroll + i]
    local y = top + (i - 1) * rh
    local sel = (Menu.mapScroll + i) == Menu.mapSelection
    love.graphics.setColor(sel and C.surfaceAlt or C.card)
    love.graphics.rectangle("fill", x0, y, w, rh - 4)
    if sel then
      love.graphics.setColor(C.primary)
      love.graphics.rectangle("line", x0, y, w, rh - 4)
    end
    local name = m.name
    if m.builtin then
      name = config.useChinese and (m.nameCN or m.name) or (m.nameEN or m.name)
    elseif m.mod == nil then
      name = (config.useChinese and "经典 " or "Classic ") .. name
    end
    love.graphics.setColor(sel and C.text or C.textDim)
    love.graphics.print(clipText(name, 300), x0 + 12, y + 6)
    love.graphics.setColor(C.textDim)
    love.graphics.print(string.format("%dx%d", m.cols, m.rows), x0 + 330, y + 6)
    love.graphics.setColor(C.textDim)
    love.graphics.print(clipText(m.author or "", 140), x0 + 400, y + 6)
  end

  btnCenter(config.useChinese and "开始对战" or "Start Battle", 380, 476, 300, 34, C.primary, Menu.hoverItem == "ms", true)
  btnCenter(config.useChinese and "返回" or "Back", 380, 518, 300, 30, C.secondary, Menu.hoverItem == "mb")

  love.graphics.setColor(C.textDim)
  local mapHint
  if config.touchUI then
    mapHint = config.useChinese and "点击列表选择 · 点「开始对战」开战 · 拖动列表滚动"
        or "Tap a map · Start Battle to begin · Drag to scroll"
  else
    mapHint = config.useChinese and "↑↓ 选择 · 回车开始 · ESC 返回" or "Arrows: select · Enter: start · ESC: back"
    if #list > rows then
      mapHint = mapHint .. (config.useChinese and " · 滚轮 / 拖动滚动" or " · Wheel/drag to scroll")
    end
  end
  love.graphics.printf(mapHint, 0, 452, 1060, "center")
  love.graphics.pop()
end

function Menu.mousepressedMapSelect(mx, my, button)
  if button ~= 1 then return end
  local sx, sy = mx / config.SCALE, my / config.SCALE
  if sx >= 280 and sx <= 780 and sy >= 130 and sy <= 130 + MAP_LIST_ROWS * MAP_LIST_RH then
    local idx = Menu.mapScroll + math.floor((sy - 130) / MAP_LIST_RH) + 1
    if idx >= 1 and idx <= #Menu.mapList then Menu.mapSelection = idx end
    return
  end
  if sx >= 380 and sx <= 680 and sy >= 476 and sy <= 510 then Audio.play("click"); Menu.startSelectedMap(); return end
  if sx >= 380 and sx <= 680 and sy >= 518 and sy <= 548 then Audio.play("click"); config:setState(config.GameState.MENU); Menu.selection = 1; return end
end

function Menu.keypressedMapSelect(key)
  local n = math.max(1, #Menu.mapList)
  if key == "escape" then config:setState(config.GameState.MENU); Menu.selection = 1
  elseif key == "up" then Menu.mapSelection = ((Menu.mapSelection - 2 + n) % n) + 1
  elseif key == "down" then Menu.mapSelection = (Menu.mapSelection % n) + 1
  elseif key == "return" or key == "space" then Menu.startSelectedMap() end
  local rows = MAP_LIST_ROWS
  if Menu.mapSelection < Menu.mapScroll + 1 then Menu.mapScroll = Menu.mapSelection - 1 end
  if Menu.mapSelection > Menu.mapScroll + rows then Menu.mapScroll = Menu.mapSelection - rows end
end

function Menu.wheelmovedMapSelect(dy)
  Menu.mapScroll = clamp(Menu.mapScroll - (dy > 0 and 1 or -1), 0, math.max(0, #Menu.mapList - MAP_LIST_ROWS))
end

-- ===== 触屏列表拖拽滚动（移动端无滚轮） =====
-- 指针按住并拖动列表区域时按位移滚动；返回（新 scroll, 是否处于拖拽中）
local function touchDragScroll(cursor, sx, sy, x0, y0, w, h, scroll, maxScroll, rowH)
  local inList = sx >= x0 and sx <= x0 + w and sy >= y0 and sy <= y0 + h
  if not (config.touchUI and inList and love.mouse.isDown(1)) then
    if Menu._dragCursor == cursor then
      Menu._dragCursor, Menu._dragLastY, Menu._dragAcc = nil, nil, nil
    end
    return scroll, false
  end
  if Menu._dragCursor ~= cursor then
    Menu._dragCursor, Menu._dragLastY, Menu._dragAcc = cursor, sy, 0
    return scroll, true
  end
  local dy = sy - (Menu._dragLastY or sy)
  Menu._dragLastY = sy
  local acc = (Menu._dragAcc or 0) + dy
  -- 上滑（dy<0）→ 查看后面的条目（scroll 增大）；下滑反之
  while acc <= -rowH do acc = acc + rowH; scroll = clamp(scroll + 1, 0, maxScroll) end
  while acc >= rowH do acc = acc - rowH; scroll = clamp(scroll - 1, 0, maxScroll) end
  Menu._dragAcc = acc
  return scroll, true
end
Menu.touchDragScroll = touchDragScroll   -- 战役选择 / 战役地图等列表页复用（单一来源）

function Menu.mousemovedMapSelect(mx, my)
  local sx, sy = mx / config.SCALE, my / config.SCALE
  -- 触屏拖拽滚动（地图列表区）
  local newScroll, dragging = touchDragScroll("mapselect", sx, sy, 280, 130, 500,
                                              MAP_LIST_ROWS * MAP_LIST_RH,
                                              Menu.mapScroll, math.max(0, #Menu.mapList - MAP_LIST_ROWS),
                                              MAP_LIST_RH)
  if dragging then
    Menu.mapScroll = newScroll
    Menu.hoverItem = nil
    return
  end
  Menu.hoverItem = nil
  if sx >= 380 and sx <= 680 and sy >= 476 and sy <= 510 then Menu.hoverItem = "ms"; return end
  if sx >= 380 and sx <= 680 and sy >= 518 and sy <= 548 then Menu.hoverItem = "mb"; return end
end

-- ========== 设置 ==========

local scaleLabels = {
  small  = { zh = "小 · 300", en = "Small · 300" },
  medium = { zh = "中 · 800", en = "Medium · 800" },
  large  = { zh = "大 · 1500", en = "Large · 1500" },
}
local scaleOrder = { "small", "medium", "large" }

-- 设置页布局（卡片与开关按钮位置）
local SET_CARD_W = 360
local function setCard(cx, y, h)
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", cx - 180, y, SET_CARD_W, h)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", cx - 180, y, SET_CARD_W, h)
end

local aiDelayLabels = {  [0.25] = { zh = "快", en = "Fast" },
  [0.5]  = { zh = "中", en = "Med" },
  [1]    = { zh = "慢", en = "Slow" },
}
local aiDelayOrder = { 0.25, 0.5, 1 }

-- 显示选项定义（键 + 双语标签；绘制与命中共用）
local function dispDefs()
  local zh = config.useChinese
  return {
    { key = "showGrid",        label = zh and "网格" or "Grid" },
    { key = "showMoveRange",   label = zh and "移动范围" or "Move range" },
    { key = "showAttackRange", label = zh and "攻击范围" or "Attack range" },
    { key = "showFPS",         label = zh and "FPS 显示" or "Show FPS" },
    { key = "vsync",           label = zh and "垂直同步" or "VSync" },
    { key = "confirmAttack",   label = zh and "确认攻击" or "Confirm attack" },
    { key = "touchUI",         label = zh and "触屏模式" or "Touch mode" },
  }
end

-- ===== 设置页布局（绘制与命中共用同一套几何，杜绝两处手算漂移） =====
-- 桌面：紧凑四卡；触屏：按钮放大到 ≥40 高并按 2 列 4 行重排，省略快捷键提示行
local function settingsLayout()
  local touch = config.touchUI
  local cx = 530
  local items = dispDefs()
  local L = { cx = cx, cards = {}, scaleBtns = {}, dispItems = {}, botBtns = {} }

  if touch then
    L.cards = { { y = 110, h = 76 }, { y = 196, h = 80 }, { y = 286, h = 190 }, { y = 484, h = 66 } }
    L.langLabelY = 122
    L.langBtn = { x = cx - 100, y = 142, w = 200, h = 40 }
    L.scaleLabelY = 208
    for i, s in ipairs(scaleOrder) do
      L.scaleBtns[i] = { x = 370 + (i - 1) * 108, y = 230, w = 104, h = 40, scale = s }
    end
    L.dispLabelY = 296
    for i, it in ipairs(items) do
      local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
      local labelX = cx - 158 + col * 176
      local by = 318 + row * 40
      L.dispItems[i] = { key = it.key, label = it.label, labelX = labelX, labelY = by + 8,
        btn = { x = labelX + 112, y = by, w = 56, h = 30 } }
    end
    L.botLabelY = 494
    for i, d in ipairs(aiDelayOrder) do
      L.botBtns[i] = { x = 440 + (i - 1) * 88, y = 510, w = 76, h = 38, delay = d }
    end
    L.hintY = nil
  else
    L.cards = { { y = 170, h = 64 }, { y = 252, h = 64 }, { y = 334, h = 116 }, { y = 462, h = 62 } }
    L.langLabelY = 180
    L.langBtn = { x = cx - 80, y = 208, w = 160, h = 24 }
    L.scaleLabelY = 262
    for i, s in ipairs(scaleOrder) do
      L.scaleBtns[i] = { x = cx - 154 + (i - 1) * 106, y = 284, w = 92, h = 26, scale = s }
    end
    L.dispLabelY = 344
    for i, it in ipairs(items) do
      local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
      local labelX = cx - 158 + col * 176
      local ly = 368 + row * 20
      L.dispItems[i] = { key = it.key, label = it.label, labelX = labelX, labelY = ly,
        btn = { x = labelX + 148, y = ly, w = 32, h = 16 } }
    end
    L.botLabelY = 472
    for i, d in ipairs(aiDelayOrder) do
      L.botBtns[i] = { x = 440 + (i - 1) * 88, y = 494, w = 76, h = 22, delay = d }
    end
    L.hintY = 536
  end
  return L
end

local function hitRect(b, x, y)
  return x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h
end

function Menu.drawSettings()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  title(config.useChinese and "设置" or "Settings", 55)

  local L = settingsLayout()
  local cx = L.cx

  -- 卡1 语言
  setCard(cx, L.cards[1].y, L.cards[1].h)
  love.graphics.setColor(C.text)
  love.graphics.setFont(config.mainFont)
  love.graphics.printf(config.useChinese and "语言: 中文" or "Language: English", cx - 150, L.langLabelY, 300, "left")
  btnCenter(config.useChinese and "切换为英文" or "Switch to Chinese",
            L.langBtn.x, L.langBtn.y, L.langBtn.w, L.langBtn.h, C.secondary, Menu.hoverItem == "lang")

  -- 卡2 对战规模
  setCard(cx, L.cards[2].y, L.cards[2].h)
  love.graphics.setColor(C.text)
  love.graphics.printf(config.useChinese and "对战规模" or "Match Scale", cx - 150, L.scaleLabelY, 300, "left")
  for i, b in ipairs(L.scaleBtns) do
    local lb = scaleLabels[b.scale]
    local text = config.useChinese and lb.zh or lb.en
    btnCenter(text, b.x, b.y, b.w, b.h,
              config.gameScale == b.scale and C.primary or C.secondary,
              Menu.hoverItem == "scale" .. i, config.gameScale == b.scale)
  end

  -- 卡3 显示选项（含触屏模式开关）
  setCard(cx, L.cards[3].y, L.cards[3].h)
  love.graphics.setColor(C.text)
  love.graphics.printf(config.useChinese and "显示选项" or "Display", cx - 150, L.dispLabelY, 300, "left")
  for _, it in ipairs(L.dispItems) do
    love.graphics.setColor(C.text)
    love.graphics.print(it.label, it.labelX, it.labelY)
    local on = config[it.key]
    btnCenter(on and (config.useChinese and "开" or "ON") or (config.useChinese and "关" or "OFF"),
              it.btn.x, it.btn.y, it.btn.w, it.btn.h,
              on and C.primary or C.secondary, Menu.hoverItem == it.key)
  end

  -- 卡4 BOT 速度
  setCard(cx, L.cards[4].y, L.cards[4].h)
  love.graphics.setColor(C.text)
  love.graphics.printf(config.useChinese and "BOT 速度" or "Bot Speed", cx - 150, L.botLabelY, 300, "left")
  for i, b in ipairs(L.botBtns) do
    local lb = aiDelayLabels[b.delay]
    local text = config.useChinese and lb.zh or lb.en
    btnCenter(text, b.x, b.y, b.w, b.h,
              config.aiDelay == b.delay and C.primary or C.secondary,
              Menu.hoverItem == "ai" .. i, config.aiDelay == b.delay)
  end

  if L.hintY then
    love.graphics.setColor(C.textDim)
    love.graphics.setFont(config.mainFont)
    local hint
    if config.touchUI then
      hint = config.useChinese and "点击选项切换 · 返回键返回" or "Tap options · Back to return"
    else
      hint = config.useChinese
          and "ESC 返回 · 1/2/3 规模 · G 网格 · M 移动范围 · A 攻击范围 · F FPS · V 垂直同步"
          or "ESC back · 1/2/3 scale · G grid · M move range · A attack range · F FPS · V VSync"
    end
    love.graphics.printf(hint, 0, L.hintY, 1060, "center")
  end
  love.graphics.pop()
end

-- ========== 存档菜单 ==========

function Menu.drawSaveMenu()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  title(config.useChinese and "选择存档" or "Select Save Slot", 55)

  local cx = 530
  local slots = _G.game and _G.game.getSaveSlots and _G.game:getSaveSlots() or { {exists=false}, {exists=false}, {exists=false} }

  for i = 1, 3 do
    local y = 170 + (i - 1) * 110
    love.graphics.setColor(C.surface)
    love.graphics.rectangle("fill", cx - 200, y, 400, 100)
    love.graphics.setColor(C.surfaceAlt)
    love.graphics.rectangle("line", cx - 200, y, 400, 100)

    love.graphics.setColor(C.text)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf(config.useChinese and ("存档位 " .. i) or ("Slot " .. i), cx - 180, y + 10, 360, "left")

    local slot = slots[i]
    if slot.exists then
      love.graphics.setColor(C.textDim)
      local info = string.format("%s · %s · %s%d · %s%s",
        slot.mapName, slot.mode,
        config.useChinese and "回合 " or "Turn ", slot.turn,
        config.useChinese and (slot.phase == "攻击" and "攻击" or "移动") or slot.phase,
        slot.time)
      love.graphics.printf(info, cx - 180, y + 35, 360, "left")
      love.graphics.setColor(C.text)
      love.graphics.printf(slot.time, cx - 180, y + 60, 360, "left")
      -- 加载按钮
      btnCenter(config.useChinese and "加载" or "Load", cx - 60, y + 65, 120, 24, C.primary, Menu.hoverItem == "load" .. i, false)
      -- 删除按钮
      btnCenter(config.useChinese and "删除" or "Delete", cx + 70, y + 65, 120, 24, C.danger, Menu.hoverItem == "del" .. i, false)
    else
      love.graphics.setColor(C.textDim)
      love.graphics.printf(config.useChinese and "空" or "Empty", cx - 180, y + 35, 360, "left")
      -- 新建按钮
      btnCenter(config.useChinese and "新建存档" or "New Save", cx - 60, y + 65, 120, 24, C.primary, Menu.hoverItem == "new" .. i, false)
    end
  end

  love.graphics.setColor(C.textDim)
  love.graphics.setFont(config.mainFont)
  love.graphics.printf(config.useChinese and "ESC 返回 · ↑↓ 选择 · 回车 确认" or "ESC back · ↑↓ select · Enter confirm",
                       0, 522, 1060, "center")
  love.graphics.pop()
end

-- ========== 模组管理 ==========

local MOD_LIST_X, MOD_LIST_Y, MOD_LIST_W, MOD_LIST_H = 40, 112, 400, 320
local MOD_ROW_H = 26
local MOD_ROWS = math.floor(MOD_LIST_H / MOD_ROW_H)

local function reselectByFile(file)
  for i, m in ipairs(modloader.mods) do
    if m.file == file then Menu.selection = i; return end
  end
  Menu.selection = 1
end

function Menu.drawModMenu()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  title(config.useChinese and "模组管理" or "Mod Manager", 38)

  local mods = (modloader and modloader.mods) or {}
  local n = #mods

  -- 左：模组列表
  love.graphics.setColor(C.textDim)
  love.graphics.print(config.useChinese and ("已安装模组 (" .. n .. ")") or ("Mods installed (" .. n .. ")"), MOD_LIST_X, 88)

  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", MOD_LIST_X, MOD_LIST_Y, MOD_LIST_W, MOD_LIST_H)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", MOD_LIST_X, MOD_LIST_Y, MOD_LIST_W, MOD_LIST_H)

  Menu.modScroll = clamp(Menu.modScroll, 0, math.max(0, n - MOD_ROWS))
  for i = 1, MOD_ROWS do
    local idx = Menu.modScroll + i
    local m = mods[idx]
    if m then
      local ry = MOD_LIST_Y + (i - 1) * MOD_ROW_H
      local hl = Menu.selection == idx
      love.graphics.setColor(hl and C.cardHover or C.card)
      love.graphics.rectangle("fill", MOD_LIST_X + 2, ry, MOD_LIST_W - 4, MOD_ROW_H - 2)
      if m.error then
        love.graphics.setColor(C.danger)
        love.graphics.rectangle("line", MOD_LIST_X + 2, ry, MOD_LIST_W - 4, MOD_ROW_H - 2)
      end
      -- 勾选框
      love.graphics.setColor(m.enabled and C.primary or C.surfaceAlt)
      love.graphics.rectangle("fill", MOD_LIST_X + 8, ry + 4, 16, 16)
      love.graphics.setColor(C.surfaceAlt)
      love.graphics.rectangle("line", MOD_LIST_X + 8, ry + 4, 16, 16)
      if m.enabled then
        love.graphics.setColor(C.textDark)
        love.graphics.rectangle("fill", MOD_LIST_X + 12, ry + 8, 8, 8)
      end
      -- 名称
      love.graphics.setColor(hl and C.text or (m.enabled and C.textDim or C.textDim))
      love.graphics.print(clipText(m.name or m.file, 220), MOD_LIST_X + 30, ry + 4)
      -- 版本
      love.graphics.setColor(C.secondary)
      love.graphics.print("v" .. m.version, MOD_LIST_X + MOD_LIST_W - 95, ry + 4)
      -- 错误标识
      if m.error then
        love.graphics.setColor(C.danger)
        love.graphics.printf("!", MOD_LIST_X + MOD_LIST_W - 22, ry + 3, 18, "center")
      end
    end
  end

  -- 滚动条
  if n > MOD_ROWS then
    local barH = MOD_LIST_H * MOD_ROWS / n
    local barY = MOD_LIST_Y + (MOD_LIST_H - barH) * (Menu.modScroll / (n - MOD_ROWS))
    love.graphics.setColor(C.surfaceAlt)
    love.graphics.rectangle("fill", MOD_LIST_X + MOD_LIST_W - 4, barY, 3, barH)
  end

  love.graphics.setColor(C.textDim)
  love.graphics.print(config.useChinese and ("已加载 " .. modloader:enabledCount() .. "/" .. n .. " 个 · 错误 " .. modloader:errorCount() .. " 个")
      or ("Enabled " .. modloader:enabledCount() .. "/" .. n .. " · Errors " .. modloader:errorCount()), MOD_LIST_X, 446)

  -- 按钮行
  local modBtns = {
    { config.useChinese and "启用/禁用" or "Toggle" },
    { config.useChinese and "全部启用" or "Enable All" },
    { config.useChinese and "全部禁用" or "Disable All" },
    { config.useChinese and "重新加载" or "Reload" },
    { config.useChinese and "模组文件夹" or "Mod Folder" },
    { config.useChinese and "存档文件夹" or "Save Folder" },
  }
  for i, b in ipairs(modBtns) do
    local bx = 40 + (i - 1) * 168
    btnCenter(b[1], bx, 468, 160, 30, Menu.hoverItem == "mb" .. i and C.secondary or C.card,
              Menu.hoverItem == "mb" .. i)
  end

  -- 目录路径
  love.graphics.setColor(C.textDim)
  love.graphics.print((config.useChinese and "模组目录 " or "Mods dir ") .. clipText(modloader:folderPath("mods"), 900), 40, 504)
  love.graphics.print((config.useChinese and "存档目录 " or "Save dir ") .. clipText(modloader:folderPath("save"), 900), 40, 520)

  -- 右：详情面板
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", 460, 112, 560, 320)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", 460, 112, 560, 320)
  local m = mods[Menu.selection]
  if m then
    local name = m.name or m.file
    love.graphics.setColor(m.error and C.danger or (m.enabled and C.text or C.textDim))
    love.graphics.print(name, 478, 122)
    local tagW = math.max(48, config.mainFont:getWidth(m.tag) + 12)   -- 兼容 CAMPAIGN 等长标签
    love.graphics.setColor(m.tag == "DLC" and C.accent or C.secondary)
    love.graphics.rectangle("fill", 478 + config.mainFont:getWidth(name) + 10, 124, tagW, 20)
    love.graphics.setColor(C.textDark)
    love.graphics.printf(m.tag, 478 + config.mainFont:getWidth(name) + 10, 125, tagW, "center")

    love.graphics.setColor(C.textDim)
    love.graphics.print(config.useChinese and ("版本 v" .. m.version .. " · 作者 " .. (m.author ~= "" and m.author or "未知"))
        or ("v" .. m.version .. " · by " .. (m.author ~= "" and m.author or "unknown")), 478, 152)

    if m.error then
      love.graphics.setColor(C.danger)
      love.graphics.print(config.useChinese and "加载失败" or "Failed", 478, 176)
    elseif m.enabled then
      love.graphics.setColor(C.success)
      love.graphics.print(config.useChinese and "已启用" or "Enabled", 478, 176)
    else
      love.graphics.setColor(C.textDim)
      love.graphics.print(config.useChinese and "已禁用" or "Disabled", 478, 176)
    end

    local uc = 0
    if m.units then for _ in pairs(m.units) do uc = uc + 1 end end
    local cc = type(m.campaign) == "table" and 1 or 0   -- P3：模组可提供战役
    love.graphics.setColor(C.textDim)
    local provideLine = config.useChinese and ("提供单位: " .. uc .. " 个") or ("Units: " .. uc)
    if cc > 0 then
      provideLine = provideLine .. (config.useChinese and (" · 提供战役: " .. cc .. " 个") or (" · Campaigns: " .. cc))
    end
    love.graphics.print(provideLine, 478, 200)

    love.graphics.setColor(C.surfaceAlt)
    love.graphics.rectangle("fill", 478, 222, 524, 1)
    love.graphics.setColor(C.textDim)
    love.graphics.print(config.useChinese and "描述" or "Description", 478, 230)
    love.graphics.setColor(C.text)
    local descLines = wrapText(m.description ~= "" and m.description
        or (config.useChinese and "（无描述）" or "(no description)"), 524)
    for li, line in ipairs(descLines) do
      if 250 + (li - 1) * 18 <= 428 then love.graphics.print(line, 478, 250 + (li - 1) * 18) end
    end

    local wy = 250 + math.min(#descLines, 7) * 18
    if m.error then
      love.graphics.setColor(C.danger)
      local errLines = wrapText(m.error, 524)
      for _, line in ipairs(errLines) do
        if wy <= 428 then
          love.graphics.print("[!] " .. line, 478, wy)
          wy = wy + 16
        end
      end
    else
      love.graphics.setColor(C.accent)
      for _, wmsg in ipairs(m.warnings) do
        if wy <= 428 then
          love.graphics.print("[!] " .. wmsg, 478, wy)
          wy = wy + 16
        end
      end
    end
  else
    love.graphics.setColor(C.textDim)
    love.graphics.printf(config.useChinese and "选择左侧模组查看详情" or "Select a mod on the left", 460, 210, 560, "center")
  end

  -- 提示与气泡
  love.graphics.setColor(C.textDim)
  love.graphics.printf(config.useChinese and "↑↓ 选择 · 空格 启用/禁用 · E 全部启用 · D 全部禁用 · R 重新加载 · ESC 返回"
      or "↑↓ select · Space toggle · E all on · D all off · R reload · ESC back", 0, 544, 1060, "center")
  if Menu.modToast and love.timer.getTime() < Menu.modToastUntil then
    drawToast(Menu.modToast, 442)
  else
    Menu.modToast = nil
  end

  love.graphics.pop()
end

-- ========== 游戏内菜单 ==========

-- 游戏菜单选项：战役对局第二项为「放弃战斗」（战役走独立存档，不支持对局存档）
local function gameMenuOpts()
  if config.campaignMode then
    return config.useChinese and {"继续游戏", "放弃战斗", "设置", "返回主菜单"}
        or {"Continue", "Abandon Battle", "Settings", "Main Menu"}
  end
  return config.useChinese and {"继续游戏", "保存游戏", "设置", "返回主菜单"}
      or {"Continue", "Save Game", "Settings", "Main Menu"}
end

function Menu.drawGameMenu()
  local game = _G.game
  if game and game.map then UI.draw(game) end
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  love.graphics.setColor(0, 0, 0, 0.7)
  love.graphics.rectangle("fill", 0, 0, 1060, 560)

  local cx, cy = 530, 220
  local opts = gameMenuOpts()
  local bw, bh, gap = 200, 34, 6
  for i, text in ipairs(opts) do
    btnCenter(text, cx - bw / 2, cy + (i - 1) * (bh + gap), bw, bh,
              Menu.selection == i and C.primary or C.card,
              Menu.hoverItem == "p" .. i, Menu.selection == i)
  end
  love.graphics.pop()
end

-- ========== 联机大厅 ==========

function Menu.drawNetLobby()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  title(config.useChinese and "多人联机" or "Multiplayer", 34)
  love.graphics.setColor(C.primaryDim)
  love.graphics.printf(config.useChinese and "局域网战术指挥室" or "LAN COMMAND ROOM", 0, 70, 1060, "center")

  -- 左卡：连接设置
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", 60, 110, 450, 330)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", 60, 110, 450, 330)
  love.graphics.setColor(C.primary)
  love.graphics.print(config.useChinese and "连接设置" or "Connection", 76, 120)

  inputField(config.useChinese and "玩家名 " or "Name ", Menu.nameInput, 76, 156, 418, 24, Menu.inputTarget == "name")
  inputField(config.useChinese and "IP地址 " or "IP ", Menu.ipInput, 76, 190, 418, 24, Menu.inputTarget == "ip")
  inputField(config.useChinese and "端口 " or "Port ", Menu.portInput, 76, 224, 418, 24, Menu.inputTarget == "port")

  btnCenter(config.useChinese and "创建房间" or "Host", 76, 262, 200, 30,
            Menu.selection == 1 and C.primary or C.secondary, Menu.hoverItem == "l1", Menu.selection == 1)
  btnCenter(config.useChinese and "加入服务器" or "Join", 292, 262, 200, 30,
            Menu.selection == 2 and C.primary or C.secondary, Menu.hoverItem == "l2", Menu.selection == 2)
  btnCenter(config.useChinese and "测试连接" or "Test", 76, 302, 120, 26,
            Menu.selection == 3 and C.primary or C.secondary, Menu.hoverItem == "l3", Menu.selection == 3)
  btnCenter(config.useChinese and "返回" or "Back", 210, 302, 120, 26,
            Menu.selection == 4 and C.primary or C.secondary, Menu.hoverItem == "l4", Menu.selection == 4)

  -- 右卡：网络信息
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", 550, 110, 450, 330)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", 550, 110, 450, 330)
  love.graphics.setColor(C.primary)
  love.graphics.print(config.useChinese and "网络信息" or "Network", 566, 120)

  love.graphics.setColor(C.textDim)
  love.graphics.print(config.useChinese and "本机IP " or "Local IP ", 566, 160)
  love.graphics.setColor(C.secondary)
  love.graphics.print(config.localIP, 566 + config.mainFont:getWidth(config.useChinese and "本机IP " or "Local IP "), 160)
  btnCenter(config.useChinese and "复制IP" or "Copy IP", 884, 154, 90, 24, C.secondary, Menu.hoverItem == "lcopy")

  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("fill", 566, 190, 418, 1)
  love.graphics.setColor(C.textDim)
  love.graphics.print(config.useChinese and "对方需要输入你的 IP 与端口才能加入" or "Your IP and port are needed to join", 566, 200)

  love.graphics.setColor(C.primary)
  love.graphics.print(config.useChinese and "最近连接" or "Recent", 566, 230)
  for i = 1, 3 do
    local ip = Menu.netHistory[i]
    local hy = 254 + (i - 1) * 30
    if ip then
      love.graphics.setColor(Menu.hoverItem == ("lh" .. i) and C.cardHover or C.card)
      love.graphics.rectangle("fill", 566, hy, 418, 24)
      love.graphics.setColor(C.text)
      love.graphics.print(clipText(ip, 400), 572, hy + 3)
    end
  end

  love.graphics.setColor(C.primary)
  love.graphics.print(config.useChinese and "联机步骤" or "Steps", 566, 356)
  local steps = config.useChinese and {
    "1. 房主点「创建房间」，等待对方加入",
    "2. 对方输入房主 IP 和端口，点「加入服务器」",
    "3. 房间内双方点「准备」，将自动开始",
  } or {
    "1. Host clicks Create Room",
    "2. Join with host IP and port",
    "3. Both ready to auto-start",
  }
  love.graphics.setColor(C.textDim)
  for i, s in ipairs(steps) do
    love.graphics.print(s, 566, 378 + (i - 1) * 18)
  end

  love.graphics.setColor(C.textDim)
  love.graphics.printf(config.useChinese and "Tab 切换输入框 · ↑↓ 选择 · 回车确认 · ESC 返回"
      or "Tab: switch input · Arrows: select · Enter: confirm · ESC: back", 0, 466, 1060, "center")

  -- 错误弹窗
  if Menu.errorMsg then
    drawErrorPopup()
  end

  if Menu.netToast and love.timer.getTime() < Menu.netToastUntil then
    drawToast(Menu.netToast, 498)
  else
    Menu.netToast = nil
  end

  love.graphics.pop()
end

-- ========== 联机房间 ==========

function Menu.drawNetRoom()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  title(config.useChinese and "联机房间" or "Game Room", 24)

  -- 状态
  local connected = network.connected
  local stColor = connected and C.success or C.primary
  local stText
  if network.reconnecting then
    stColor = C.accent
    stText = string.format(
      (config.useChinese and "重连中 %d/%d..." or "Reconnecting %d/%d..."),
      network.reconnectCount or 0, network.RECONNECT_MAX or 3)
  elseif connected then
    stText = (config.useChinese and "已连接 · 延迟 " or "Connected · Ping ") .. network.ping .. "ms"
  elseif network.mode == "host" then
    stText = config.useChinese and "等待玩家加入..." or "Waiting for player..."
  else
    stText = config.useChinese and "正在连接..." or "Connecting..."
  end
  love.graphics.setColor(stColor)
  love.graphics.circle("fill", 300, 70, 4)
  love.graphics.setColor(C.textDim)
  love.graphics.print(stText, 312, 62)

  -- 房间地址
  local addrIp = (network.mode == "client" and network.lastIP ~= "" and network.lastIP) or config.localIP
  local addr = addrIp .. ":" .. (Menu.portInput ~= "" and Menu.portInput or tostring(network.lastPort or network.DEFAULT_PORT))
  love.graphics.setColor(C.textDim)
  love.graphics.print(config.useChinese and "房间 " or "Room ", 470, 62)
  love.graphics.setColor(C.secondary)
  love.graphics.print(addr, 470 + config.mainFont:getWidth(config.useChinese and "房间 " or "Room "), 62)
  btnCenter(config.useChinese and "复制" or "Copy", 764, 56, 60, 22, C.secondary, Menu.hoverItem == "rcopy")

  -- 地图选择（房主可换图；客户端显示房主同步的选择）
  local mapName = network.lobbyMapName
    or (network.lobbyMapChoice and Map.displayName(network.lobbyMapChoice))
    or Map.displayName(config.mapChoice or "classic")
  local mapLabel = config.useChinese and "地图 " or "Map "
  love.graphics.setColor(C.textDim)
  love.graphics.print(mapLabel, 300, 88)
  love.graphics.setColor(C.secondary)
  local mapClip = (network.mode == "host" and network.connected) and 110 or 200
  love.graphics.print(clipText(mapName, mapClip), 300 + config.mainFont:getWidth(mapLabel), 88)
  if network.mode == "host" and network.connected then
    btnCenter(config.useChinese and "换图" or "Map", 466, 83, 62, 20, C.secondary, Menu.hoverItem == "rmap")
  end

  -- 模组一致性（单位/规则/钩子签名）
  local modText, modColor
  if network.peerSignature and network.peerSignature ~= "" then
    if network.modMismatch then
      modText, modColor = config.useChinese and "不一致" or "differ", C.danger
    else
      modText, modColor = config.useChinese and "一致" or "match", C.success
    end
  else
    modText, modColor = config.useChinese and "检测中" or "checking", C.textDim
  end
  love.graphics.setColor(C.textDim)
  love.graphics.print(config.useChinese and "模组 " or "Mods ", 560, 88)
  love.graphics.setColor(modColor)
  love.graphics.print(modText, 560 + config.mainFont:getWidth(config.useChinese and "模组 " or "Mods "), 88)

  -- 玩家卡
  for id = 1, 2 do
    local px = 90 + (id - 1) * 310
    love.graphics.setColor(C.surface)
    love.graphics.rectangle("fill", px, 110, 300, 170)
    love.graphics.setColor(C.surfaceAlt)
    love.graphics.rectangle("line", px, 110, 300, 170)
    love.graphics.setColor(C.primary)
    love.graphics.print(config.useChinese and ("玩家 " .. id) or ("Player " .. id), px + 14, 120)
    local p = network.players[id]
    local sideChip = p and (p.side == 1 and C.p1 or C.p2) or (id == 1 and C.p1 or C.p2)
    love.graphics.setColor(sideChip)
    love.graphics.rectangle("fill", px + 220, 122, 14, 14)
    love.graphics.setColor(C.surfaceAlt)
    love.graphics.rectangle("line", px + 220, 122, 14, 14)
    if p and p.host then
      love.graphics.setColor(C.secondary)
      love.graphics.rectangle("fill", px + 242, 120, 46, 18)
      love.graphics.setColor(C.textDark)
      love.graphics.printf(config.useChinese and "房主" or "HOST", px + 242, 121, 46, "center")
    end
    if p then
      local me = id == network.myPlayerId
      love.graphics.setColor(me and C.primary or C.text)
      love.graphics.print(clipText(p.name, 180), px + 14, 150)
      if me then
        love.graphics.setColor(C.textDim)
        love.graphics.print(config.useChinese and "← 我" or "← Me", px + 14 + config.mainFont:getWidth(p.name) + 8, 150)
      end
      if network.ready[id] then
        love.graphics.setColor(C.success)
        love.graphics.print(config.useChinese and "✓ 已准备" or "✓ Ready", px + 14, 182)
      else
        love.graphics.setColor(C.textDim)
        love.graphics.print(config.useChinese and "○ 未准备" or "○ Not ready", px + 14, 182)
      end
    else
      love.graphics.setColor(C.textDim)
      love.graphics.printf(config.useChinese and "等待加入..." or "Waiting...", px, 155, 300, "center")
    end
  end

  -- 右侧操作
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", 730, 110, 240, 300)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", 730, 110, 240, 300)
  love.graphics.setColor(C.primary)
  love.graphics.print(config.useChinese and "房间操作" or "Actions", 746, 120)

  local selfReady = network.ready[network.myPlayerId]
  local bothReady = network.ready[1] and network.ready[2]
  local peerId = network:getPeerPlayerId()
  local btns = {}
  btns[#btns+1] = {
    text = config.useChinese and (selfReady and "取消准备" or "准备") or (selfReady and "Unready" or "Ready"),
    color = selfReady and C.success or C.secondary,
  }
  if network.mode == "host" then
    btns[#btns+1] = { text = config.useChinese and "交换阵营" or "Swap Side", color = C.secondary }
    btns[#btns+1] = { text = config.useChinese and "踢出玩家" or "Kick Player", color = C.dangerDim }
    btns[#btns+1] = { text = config.useChinese and "开始游戏" or "Start", color = bothReady and C.primary or C.secondary }
  end
  btns[#btns+1] = { text = config.useChinese and "退出房间" or "Leave", color = C.danger }

  local disabled = {}
  if network.mode == "host" then
    disabled[3] = not (network.connected and network.players[peerId])
    disabled[4] = not (network.connected and network.players[peerId])
  end
  for i, b in ipairs(btns) do
    local by = 144 + (i - 1) * 38
    local d = disabled[i]
    btnCenter(b.text, 744, by, 212, 30, d and C.card or b.color,
              Menu.hoverItem == "r" .. i, Menu.selection == i)
  end

  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("fill", 746, 340, 208, 1)
  love.graphics.setColor(C.textDim)
  love.graphics.print(config.useChinese and "对方: " or "Peer: ", 746, 350)
  love.graphics.setColor(network.remoteName ~= "" and C.text or C.textDim)
  love.graphics.print(clipText(network.remoteName ~= "" and network.remoteName or "暂无", 120),
                      746 + config.mainFont:getWidth(config.useChinese and "对方: " or "Peer: "), 350)
  love.graphics.setColor(C.textDim)
  love.graphics.print((config.useChinese and "延迟: " or "Ping: ") .. network.ping .. "ms", 746, 370)
  love.graphics.print(string.format(
      (config.useChinese and "协议 v%d · 收/发 %d/%d · 丢线 %d" or "Proto v%d · rx/tx %d/%d · drops %d"),
      network.PROTOCOL,
      network.stats and network.stats.recv or 0,
      network.stats and network.stats.sent or 0,
      network.stats and network.stats.drops or 0), 746, 390)

  -- 聊天
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", 90, 300, 610, 210)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", 90, 300, 610, 210)
  love.graphics.setColor(C.primary)
  love.graphics.print(config.useChinese and "聊天" or "Chat", 104, 308)
  love.graphics.setColor(C.textDim)
  love.graphics.print(config.useChinese and "回车发送" or "Enter to send", 560, 308)

  local log = network.chatLog
  local startIdx = math.max(1, #log - 5)
  love.graphics.setColor(0, 0, 0, 0.45)
  love.graphics.rectangle("fill", 104, 328, 582, 128)
  local ly = 331
  for i = startIdx, #log do
    local cm = log[i]
    if cm.system then
      love.graphics.setColor(C.secondary)
      love.graphics.print(clipText(cm.text, 560), 110, ly)
    else
      love.graphics.setColor(cm.me and C.primary or C.text)
      local label = (cm.name or "?") .. ": "
      love.graphics.print(label, 110, ly)
      love.graphics.setColor(C.text)
      love.graphics.print(clipText(cm.text, 470), 110 + config.mainFont:getWidth(label), ly)
    end
    ly = ly + 18
  end

  love.graphics.setColor(Menu.chatActive and C.cardHover or C.card)
  love.graphics.rectangle("fill", 104, 464, 500, 24)
  love.graphics.setColor(Menu.chatActive and C.primary or C.surfaceAlt)
  love.graphics.rectangle("line", 104, 464, 500, 24)
  love.graphics.setColor(Menu.chatActive and C.text or C.textDim)
  love.graphics.print((Menu.chatActive and (clipText(Menu.chatInput, 480) .. "|"))
      or (config.useChinese and "点击输入或按回车..." or "Click or press Enter..."), 110, 466)
  btnCenter(config.useChinese and "发送" or "Send", 616, 464, 70, 24, C.secondary, Menu.hoverItem == "rsend")

  love.graphics.setColor(C.textDim)
  love.graphics.printf(config.useChinese
      and "回车打开/发送聊天 · M 换图(房主) · ESC 退出房间"
      or "Enter: chat · M: change map (host) · ESC: leave", 0, 528, 1060, "center")

  if Menu.netToast and love.timer.getTime() < Menu.netToastUntil then
    drawToast(Menu.netToast, 498)
  else
    Menu.netToast = nil
  end

  love.graphics.pop()
end

-- ========== 等待 ==========

function Menu.drawNetWait()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  love.graphics.setColor(C.text)
  love.graphics.setFont(config.mainFont)
  local dots = string.rep(".", (math.floor(love.timer.getTime() * 2) % 3) + 1)
  if network and network.mode == "host" then
    love.graphics.printf(config.useChinese and ("等待对手连接" .. dots) or ("Waiting for opponent" .. dots),
                         0, 200, 1060, "center")
    love.graphics.setColor(C.secondary)
    love.graphics.print(config.useChinese and "本机IP: " or "Local IP: ", 360, 240)
    love.graphics.setColor(C.text)
    love.graphics.print(config.localIP, 360 + config.mainFont:getWidth(config.useChinese and "本机IP: " or "Local IP: "), 240)
    love.graphics.setColor(C.textDim)
    love.graphics.printf(config.useChinese and "把以上地址告诉对方即可加入" or "Share the address to join", 0, 268, 1060, "center")
    btnCenter(config.useChinese and "取消" or "Cancel", 480, 300, 100, 28, C.danger, Menu.hoverItem == "w")
  else
    love.graphics.printf(config.useChinese and ("正在连接" .. dots) or ("Connecting" .. dots), 0, 200, 1060, "center")
    love.graphics.setColor(C.textDim)
    local st = config.useChinese and "请稍候..." or "Please wait..."
    if network and network.remoteName ~= "" then
      st = config.useChinese and ("已连接 " .. network.remoteName) or ("Connected to " .. network.remoteName)
    end
    love.graphics.printf(st, 0, 240, 1060, "center")
    btnCenter(config.useChinese and "取消" or "Cancel", 480, 290, 100, 28, C.danger, Menu.hoverItem == "w")
  end

  love.graphics.setColor(C.textDim)
  love.graphics.setFont(config.mainFont)
  love.graphics.printf(config.useChinese and "按 ESC 取消" or "Press ESC to cancel", 0, 380, 1060, "center")

  if Menu.errorMsg then
    drawErrorPopup()
  end
  love.graphics.pop()
end

-- ========== 联机动作 ==========

function Menu.pushHistory(ip)
  ip = tostring(ip or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if ip == "" then return end
  for i = #Menu.netHistory, 1, -1 do
    if Menu.netHistory[i] == ip then table.remove(Menu.netHistory, i) end
  end
  table.insert(Menu.netHistory, 1, ip)
  while #Menu.netHistory > 5 do table.remove(Menu.netHistory) end
end

function Menu.saveProfile()
  network.saveProfile(Menu.nameInput, Menu.ipInput, tonumber(Menu.portInput) or network.DEFAULT_PORT, Menu.netHistory)
end

-- ========== 联机地图选择 ==========

function Menu.mapDisplayName(entry)
  if not entry then return "" end
  if config.useChinese then
    return entry.nameCN or entry.name or entry.nameEN or entry.key or ""
  end
  return entry.nameEN or entry.name or entry.nameCN or entry.key or ""
end

-- 联机可选地图：全部内置图 + 模组地图（房主选择后同步给客户端）
function Menu.buildNetMapList()
  local list = {}
  for _, m in ipairs(Map.builtinMaps()) do
    list[#list + 1] = { key = m.key, name = m.name, nameCN = m.nameCN, nameEN = m.nameEN }
  end
  for _, m in ipairs(modloader:getMapList()) do
    if m.mod then
      list[#list + 1] = { key = m.key, name = m.name, nameCN = m.nameCN, nameEN = m.nameEN }
    end
  end
  return list
end

function Menu.syncNetMap()
  local m = Menu.netMapList and Menu.netMapList[Menu.netMapIndex]
  if not m then return end
  network.lobbyMapChoice = m.key
  network.lobbyMapName = Menu.mapDisplayName(m)
  config.mapChoice = m.key
end

function Menu.initNetMapSelection()
  Menu.netMapList = Menu.buildNetMapList()
  Menu.netMapIndex = 1
  for i, m in ipairs(Menu.netMapList) do
    if m.key == config.mapChoice then Menu.netMapIndex = i; break end
  end
  Menu.syncNetMap()
end

function Menu.cycleNetMap(dir)
  if network.mode ~= "host" or not network.connected then return end
  local n = #(Menu.netMapList or {})
  if n == 0 then return end
  Menu.netMapIndex = ((Menu.netMapIndex or 1) - 1 + (dir or 1)) % n + 1
  Menu.syncNetMap()
  local name = Menu.mapDisplayName(Menu.netMapList[Menu.netMapIndex])
  network.send("MAP_CHOICE " .. network.encodeField(network.lobbyMapChoice)
      .. "|" .. network.encodeField(name), false)
  showToast("net", (config.useChinese and "地图: " or "Map: ") .. name)
end

function Menu.doHost()
  local port = tonumber(Menu.portInput) or network.DEFAULT_PORT
  port = clamp(port, 1, 65535)
  Menu.portInput = tostring(port)
  config.playerName = Menu.nameInput
  network.myName = config.playerName
  network.modSignature = modloader:signature()
  local ok, err = network.host(port)
  local autoPort = nil
  if not ok and (network.lastErrCode == "E_PORT_BUSY" or network.lastErrCode == "E_NO_PERMISSION") then
    -- 默认端口可能落在 Windows 保留区或被占用：自动向后寻找可用端口
    local alt = network.findFreePort(port + 1, 30)
    if alt then
      port = alt
      Menu.portInput = tostring(port)
      ok, err = network.host(port)
      autoPort = port
    end
  end
  if ok then
    Menu.inRoom = true
    Menu.chatActive = false
    Menu.chatInput = ""
    Menu.inputTarget = nil
    Menu.errorMsg = nil
    Menu.clearIME()
    Menu.initNetMapSelection()
    Menu.pushHistory(Menu.ipInput)
    Menu.saveProfile()
    config:setState(config.GameState.NET_LOBBY)
    if autoPort then
      showToast("net", (config.useChinese and "端口已自动切换为 " or "Port switched to ") .. autoPort)
    end
  else
    Menu.errorMsg = (config.useChinese and "创建房间失败: " or "Host failed: ") .. tostring(err or "[" .. (network.lastErrCode or "E_UNKNOWN") .. "]")
  end
end

function Menu.doJoin()
  local ip = tostring(Menu.ipInput):gsub("^%s+", ""):gsub("%s+$", "")
  if ip == "" then Menu.errorMsg = config.useChinese and "请输入IP地址" or "Enter IP address"; return end
  local port = tonumber(Menu.portInput) or network.DEFAULT_PORT
  port = clamp(port, 1, 65535)
  Menu.portInput = tostring(port)
  -- 只接受数字 IPv4：主机名会触发阻塞式 DNS 解析，卡住窗口（未响应）
  if not network.isIPAddress(ip) then
    Menu.errorMsg = config.useChinese and "IP 地址格式无效（示例：192.168.1.10）"
                                   or "Invalid IP address (e.g. 192.168.1.10)"
    return
  end
  config.playerName = Menu.nameInput
  network.myName = config.playerName
  network.modSignature = modloader:signature()
  local ok, err = network.connect(ip, port)
  if ok then
    -- 非阻塞连接可能仍在进行：先进入等待/加载页，收到房主 HELO 后再由
    -- Game:update 转入联机房间（避免停在尚未连上的房间里无从反馈）
    Menu.inRoom = false
    Menu.chatActive = false
    Menu.chatInput = ""
    Menu.inputTarget = nil
    Menu.errorMsg = nil
    Menu.clearIME()
    Menu.netMapList = nil
    Menu.netMapIndex = 1
    Menu.pushHistory(ip)
    Menu.saveProfile()
    config:setState(config.GameState.NET_WAIT)
  else
    Menu.errorMsg = (config.useChinese and "连接失败: " or "Connect failed: ") .. tostring(err or "[" .. (network.lastErrCode or "E_UNKNOWN") .. "]")
  end
end

function Menu.doTest()
  local ip = tostring(Menu.ipInput):gsub("^%s+", ""):gsub("%s+$", "")
  if ip == "" then showToast("net", config.useChinese and "请先输入IP地址" or "Enter an IP first"); return end
  if not network.isIPAddress(ip) then
    showToast("net", config.useChinese and "IP 地址格式无效（示例：192.168.1.10）"
                                or "Invalid IP address (e.g. 192.168.1.10)")
    return
  end
  local port = tonumber(Menu.portInput) or network.DEFAULT_PORT
  local r, err = network.testConnection(ip, port)
  if r == nil then
    showToast("net", config.useChinese and "正在测试..." or "Testing...")
  elseif r then
    local lat = network.testLatency and (" · " .. network.testLatency .. "ms") or ""
    showToast("net", (config.useChinese and "连接成功" or "Connection OK") .. lat)
  else
    showToast("net", (config.useChinese and "连接失败: " or "Failed: ") .. tostring(err or "?"))
  end
end

function Menu.doBack()
  Menu.saveProfile()
  network.stop()
  Menu.inRoom = false
  Menu.chatActive = false
  Menu.chatInput = ""
  Menu.clearIME()
  config:setState(config.GameState.MENU)
  Menu.selection = 1
end

function Menu.doLeave()
  if network.connected then network.send("LEAVE", false) end
  network.stop()
  Menu.inRoom = false
  Menu.chatActive = false
  Menu.chatInput = ""
  Menu.saveProfile()
  Menu.clearIME()
  config:setState(config.GameState.MENU)
  Menu.selection = 1
end

function Menu.sendChat()
  local text = Menu.chatInput:gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return end
  network.sendChat(text)
  Menu.chatInput = ""
  Menu.clearIME()
end

function Menu.activateRoomButton(i)
  local last = (network.mode == "host") and 5 or 2
  if i == 1 then
    if network.connected then
      network.setReady(not network.ready[network.myPlayerId])
      if network.ready[network.myPlayerId] then
        network:addSystem(config.useChinese and "你已准备" or "You are ready")
      end
    end
  elseif network.mode == "host" and i == 2 then
    network.switchSide()
  elseif network.mode == "host" and i == 3 then
    local peerId = network:getPeerPlayerId()
    if network.connected and network.players[peerId] then
      network.kickPlayer(peerId)
      network:addSystem(config.useChinese and "已踢出玩家" or "Player kicked")
    end
  elseif network.mode == "host" and i == 4 then
    local g = _G.game
    if g then g:hostStart() end
  elseif i == last then
    Menu.doLeave()
  end
end

-- ========== 鼠标按下 ==========

function Menu.mousepressedMain(mx, my, button)
  if button ~= 1 then return end
  if Menu.errorMsg then
    local sx, sy = mx / config.SCALE, my / config.SCALE
    local b = errorPopupButtons()
    if sx >= b.copy.x and sx <= b.copy.x + b.copy.w and sy >= b.copy.y and sy <= b.copy.y + b.copy.h then
      Menu.copyError()
    else
      Menu.errorMsg = nil
    end
    return
  end
  local cx, cy, bw, bh, gap = 530, 180, 220, 36, 8
  local sx, sy = mx / config.SCALE, my / config.SCALE
  local opts = getMain()
  for i = 1, #opts do
    local by = cy + (i - 1) * (bh + gap)
    if sx >= cx - bw / 2 and sx <= cx + bw / 2 and sy >= by and sy <= by + bh then
      Menu.selection = i; Audio.play("click"); Menu.keypressedMain("return"); return
    end
  end
end

-- 设置页点击（几何来自 layout，与绘制严格一致；触屏目标同步放大）
function Menu.mousepressedSettings(mx, my, button)
  if button ~= 1 then return end
  local sx, sy = mx / config.SCALE, my / config.SCALE
  local L = settingsLayout()
  -- 语言
  if hitRect(L.langBtn, sx, sy) then
    config:setLanguage(not config.useChinese)
    love.graphics.setFont(config.mainFont)
    Audio.play("click")
    Menu.selection = 1
    return
  end
  -- 对战规模
  for _, b in ipairs(L.scaleBtns) do
    if hitRect(b, sx, sy) then
      config:setGameScale(b.scale)
      Audio.play("click")
      return
    end
  end
  -- 显示开关（含触屏模式）
  for _, it in ipairs(L.dispItems) do
    if hitRect(it.btn, sx, sy) then
      config:setToggle(it.key, not config[it.key])
      Audio.play("click")
      return
    end
  end
  -- BOT 速度
  for _, b in ipairs(L.botBtns) do
    if hitRect(b, sx, sy) then
      config.aiDelay = b.delay
      config:saveSettings()
      Audio.play("click")
      return
    end
  end
end

function Menu.mousepressedModMenu(mx, my, button)
  if button ~= 1 then return end
  local sx, sy = mx / config.SCALE, my / config.SCALE
  local mods = modloader.mods

  -- 列表
  if sx >= MOD_LIST_X and sx <= MOD_LIST_X + MOD_LIST_W and sy >= MOD_LIST_Y and sy <= MOD_LIST_Y + MOD_LIST_H then
    local idx = Menu.modScroll + math.floor((sy - MOD_LIST_Y) / MOD_ROW_H) + 1
    if idx >= 1 and idx <= #mods then
      Menu.selection = idx
      local m = mods[idx]
      local itemTop = MOD_LIST_Y + (idx - Menu.modScroll - 1) * MOD_ROW_H
      -- 点勾选框 -> 切换
      if sx <= MOD_LIST_X + 30 and sy <= itemTop + MOD_ROW_H - 2 then
        modloader:setEnabled(m, not m.enabled)
        reselectByFile(m.file)
        showToast("mod", (m.enabled and "已启用 " or "已禁用 ") .. (m.name or m.file))
      end
    end
    return
  end

  -- 按钮行
  for i = 1, 6 do
    local bx = 40 + (i - 1) * 168
    if sx >= bx and sx <= bx + 160 and sy >= 468 and sy <= 498 then
      local m = mods[Menu.selection]
      if i == 1 then
        if m then
          modloader:setEnabled(m, not m.enabled)
          reselectByFile(m.file)
          showToast("mod", (m.enabled and "已启用 " or "已禁用 ") .. (m.name or m.file))
        else
          showToast("mod", config.useChinese and "请先选择一个模组" or "Select a mod first")
        end
      elseif i == 2 then
        modloader:setAllEnabled(true); showToast("mod", config.useChinese and "已全部启用" or "All enabled")
      elseif i == 3 then
        modloader:setAllEnabled(false); showToast("mod", config.useChinese and "已全部禁用" or "All disabled")
      elseif i == 4 then
        modloader:reload()
        Menu.modScroll = 0
        Menu.selection = 1
        showToast("mod", config.useChinese and "已重新加载" or "Reloaded")
      elseif i == 5 then
        local ok, err = modloader:openFolder("mods")
        showToast("mod", ok and (config.useChinese and "已打开模组文件夹" or "Mod folder opened")
            or tostring(err or "打开失败"))
      elseif i == 6 then
        local ok, err = modloader:openFolder("save")
        showToast("mod", ok and (config.useChinese and "已打开存档文件夹" or "Save folder opened")
            or tostring(err or "打开失败"))
      end
      return
    end
  end
end

function Menu.mousepressedGameMenu(mx, my, button)
  if button ~= 1 then return end
  local cx, cy, bw, bh, gap = 530, 220, 200, 34, 6
  local sx, sy = mx / config.SCALE, my / config.SCALE
  local opts = gameMenuOpts()
  for i = 1, #opts do
    local by = cy + (i - 1) * (bh + gap)
    if sx >= cx - bw / 2 and sx <= cx + bw / 2 and sy >= by and sy <= by + bh then
      Menu.selection = i; Audio.play("click"); Menu.keypressedGameMenu("return"); return
    end
  end
end

-- IME 输入框矩形在下方定义：此处先声明，供前置的鼠标命中函数捕获
local IME_FIELDS

function Menu.mousepressedNetLobby(mx, my, button)
  if button ~= 1 then return end
  local sx, sy = mx / config.SCALE, my / config.SCALE

  if Menu.errorMsg then
    local sx, sy = mx / config.SCALE, my / config.SCALE
    local b = errorPopupButtons()
    if sx >= b.copy.x and sx <= b.copy.x + b.copy.w and sy >= b.copy.y and sy <= b.copy.y + b.copy.h then
      Menu.copyError()
    else
      Menu.errorMsg = nil
    end
    return
  end
  if Menu.inRoom then return end

  -- 输入框
  if sy >= 156 and sy <= 180 and sx >= 76 and sx <= 494 then Menu.inputTarget = "name"; Menu.setIME(unpack(IME_FIELDS.name)); return end
  if sy >= 190 and sy <= 214 and sx >= 76 and sx <= 494 then Menu.inputTarget = "ip"; Menu.setIME(unpack(IME_FIELDS.ip)); return end
  if sy >= 224 and sy <= 248 and sx >= 76 and sx <= 494 then Menu.inputTarget = "port"; Menu.setIME(unpack(IME_FIELDS.port)); return end
  Menu.inputTarget = nil
  Menu.clearIME()

  -- 按钮
  if sy >= 262 and sy <= 292 and sx >= 76 and sx <= 276 then Menu.selection = 1; Menu.doHost(); return end
  if sy >= 262 and sy <= 292 and sx >= 292 and sx <= 492 then Menu.selection = 2; Menu.doJoin(); return end
  if sy >= 302 and sy <= 328 and sx >= 76 and sx <= 196 then Menu.selection = 3; Menu.doTest(); return end
  if sy >= 302 and sy <= 328 and sx >= 210 and sx <= 330 then Menu.selection = 4; Menu.doBack(); return end

  -- 复制 IP
  if sy >= 154 and sy <= 178 and sx >= 884 and sx <= 974 then
    love.system.setClipboardText(config.localIP)
    showToast("net", config.useChinese and "IP 已复制" or "IP copied")
    return
  end

  -- 最近连接
  if sy >= 254 and sy <= 338 and sx >= 566 and sx <= 984 then
    local idx = math.floor((sy - 254) / 30) + 1
    if Menu.netHistory[idx] then
      Menu.ipInput = Menu.netHistory[idx]
      showToast("net", config.useChinese and "已填入地址" or "Address filled")
    end
    return
  end
end

function Menu.mousepressedNetRoom(mx, my, button)
  if button ~= 1 then return end
  local sx, sy = mx / config.SCALE, my / config.SCALE

  -- 复制地址
  if sx >= 764 and sx <= 824 and sy >= 56 and sy <= 78 then
    local addrIp = (network.mode == "client" and network.lastIP ~= "" and network.lastIP) or config.localIP
    love.system.setClipboardText(addrIp .. ":" .. tostring(Menu.portInput ~= "" and Menu.portInput or network.DEFAULT_PORT))
    showToast("net", config.useChinese and "房间地址已复制" or "Room address copied")
    return
  end

  -- 地图选择
  if sx >= 466 and sx <= 528 and sy >= 83 and sy <= 103 and network.mode == "host" then
    Menu.cycleNetMap(1)
    return
  end

  -- 聊天输入 / 发送
  if sx >= 104 and sx <= 604 and sy >= 464 and sy <= 488 then Menu.chatActive = true; Menu.setIME(104, 464, 500, 24); return end
  if sx >= 616 and sx <= 686 and sy >= 464 and sy <= 488 then Menu.sendChat(); return end

  -- 操作按钮
  -- 房主有 5 个操作按钮，客户端有“准备”和“退出房间”两个按钮。
  -- 这里不需要复用绘制用的文本表，但命中区域必须与绘制数量一致。
  local buttonCount = network.mode == "host" and 5 or 2
  for i = 1, buttonCount do
    local by = 144 + (i - 1) * 38
    if sx >= 744 and sx <= 956 and sy >= by and sy <= by + 30 then
      Menu.selection = i
      Menu.activateRoomButton(i)
      return
    end
  end
  Menu.chatActive = false
  Menu.clearIME()
end

function Menu.mousepressedNetWait(mx, my, button)
  if button ~= 1 then return end
  local sx, sy = mx / config.SCALE, my / config.SCALE
  if Menu.errorMsg then
    local b = errorPopupButtons()
    if sx >= b.copy.x and sx <= b.copy.x + b.copy.w and sy >= b.copy.y and sy <= b.copy.y + b.copy.h then
      Menu.copyError()
    else
      Menu.errorMsg = nil
    end
    return
  end
  if network.mode == "host" then
    if sx >= 480 and sx <= 580 and sy >= 300 and sy <= 328 then
      network.stop(); config:setState(config.GameState.MENU); Menu.selection = 1
    end
  else
    if sx >= 480 and sx <= 580 and sy >= 290 and sy <= 318 then
      network.stop(); config:setState(config.GameState.MENU); Menu.selection = 1
    end
  end
end

-- ========== 鼠标移动 ==========

local function hoverBtn(mx, my, items)
  local prev = Menu.hoverItem
  Menu.hoverItem = nil
  local sx, sy = mx / config.SCALE, my / config.SCALE
  for _, item in ipairs(items) do
    if sx >= item.x and sx <= item.x + item.w and sy >= item.y and sy <= item.y + item.h then
      Menu.hoverItem = item.id
      if item.sel then Menu.selection = item.sel end
      break
    end
  end
  Menu.playHover(prev)
end

-- 悬停项变化时播放音效（避免每帧噪音；触屏无悬停概念，不播放）
function Menu.playHover(prev)
  if config.touchUI then return end
  if Menu.hoverItem and Menu.hoverItem ~= prev then Audio.play("hover") end
end

function Menu.mousemovedMain(mx, my)
  if Menu.errorMsg then
    local sx, sy = mx / config.SCALE, my / config.SCALE
    local b = errorPopupButtons()
    Menu.hoverItem = (sx >= b.copy.x and sx <= b.copy.x + b.copy.w and sy >= b.copy.y and sy <= b.copy.y + b.copy.h)
        and "errc" or "err"
    return
  end
  local cx, cy, bw, bh, gap = 530, 180, 220, 36, 8
  local items = {}
  local opts = getMain()
  for i = 1, #opts do
    items[#items+1] = { id = "m" .. i, x = cx - bw / 2, y = cy + (i - 1) * (bh + gap), w = bw, h = bh, sel = i }
  end
  hoverBtn(mx, my, items)
end

function Menu.mousemovedSettings(mx, my)
  local prev = Menu.hoverItem
  Menu.hoverItem = nil
  local sx, sy = mx / config.SCALE, my / config.SCALE
  local L = settingsLayout()
  if hitRect(L.langBtn, sx, sy) then
    Menu.hoverItem = "lang"; Menu.playHover(prev); return
  end
  for i, b in ipairs(L.scaleBtns) do
    if hitRect(b, sx, sy) then
      Menu.hoverItem = "scale" .. i
      Menu.playHover(prev); return
    end
  end
  for _, it in ipairs(L.dispItems) do
    if hitRect(it.btn, sx, sy) then
      Menu.hoverItem = it.key
      Menu.playHover(prev); return
    end
  end
  for i, b in ipairs(L.botBtns) do
    if hitRect(b, sx, sy) then
      Menu.hoverItem = "ai" .. i
      Menu.playHover(prev); return
    end
  end
  Menu.playHover(prev)
end

function Menu.mousemovedModMenu(mx, my)
  local prev = Menu.hoverItem
  Menu.hoverItem = nil
  local sx, sy = mx / config.SCALE, my / config.SCALE
  local mods = modloader.mods
  -- 触屏拖拽滚动（模组列表区）
  local newScroll, dragging = touchDragScroll("modmenu", sx, sy, MOD_LIST_X, MOD_LIST_Y,
                                              MOD_LIST_W, MOD_LIST_H,
                                              Menu.modScroll, math.max(0, #mods - MOD_ROWS), MOD_ROW_H)
  if dragging then
    Menu.modScroll = newScroll
    Menu.hoverItem = nil
    return
  end
  if sx >= MOD_LIST_X and sx <= MOD_LIST_X + MOD_LIST_W and sy >= MOD_LIST_Y and sy <= MOD_LIST_Y + MOD_LIST_H then
    local idx = Menu.modScroll + math.floor((sy - MOD_LIST_Y) / MOD_ROW_H) + 1
    if idx >= 1 and idx <= #mods then
      Menu.hoverItem = "mod" .. idx
      Menu.selection = idx
    end
    Menu.playHover(prev)
    return
  end
  for i = 1, 6 do
    local bx = 40 + (i - 1) * 168
    if sx >= bx and sx <= bx + 160 and sy >= 468 and sy <= 498 then
      Menu.hoverItem = "mb" .. i
      Menu.playHover(prev)
      return
    end
  end
  Menu.playHover(prev)
end

function Menu.mousemovedGameMenu(mx, my)
  local cx, cy, bw, bh, gap = 530, 220, 200, 34, 6
  local items = {}
  local opts = gameMenuOpts()
  for i = 1, #opts do
    items[#items+1] = { id = "p" .. i, x = cx - bw / 2, y = cy + (i - 1) * (bh + gap), w = bw, h = bh, sel = i }
  end
  hoverBtn(mx, my, items)
end

function Menu.mousemovedNetLobby(mx, my)
  local prev = Menu.hoverItem
  Menu.hoverItem = nil
  local sx, sy = mx / config.SCALE, my / config.SCALE
  if Menu.errorMsg then
    local b = errorPopupButtons()
    Menu.hoverItem = (sx >= b.copy.x and sx <= b.copy.x + b.copy.w and sy >= b.copy.y and sy <= b.copy.y + b.copy.h)
        and "errc" or "err"
    Menu.playHover(prev)
    return
  end
  if sy >= 262 and sy <= 292 and sx >= 76 and sx <= 276 then Menu.hoverItem = "l1"; Menu.selection = 1; Menu.playHover(prev); return end
  if sy >= 262 and sy <= 292 and sx >= 292 and sx <= 492 then Menu.hoverItem = "l2"; Menu.selection = 2; Menu.playHover(prev); return end
  if sy >= 302 and sy <= 328 and sx >= 76 and sx <= 196 then Menu.hoverItem = "l3"; Menu.selection = 3; Menu.playHover(prev); return end
  if sy >= 302 and sy <= 328 and sx >= 210 and sx <= 330 then Menu.hoverItem = "l4"; Menu.selection = 4; Menu.playHover(prev); return end
  if sy >= 154 and sy <= 178 and sx >= 884 and sx <= 974 then Menu.hoverItem = "lcopy"; Menu.playHover(prev); return end
  if sy >= 254 and sy <= 338 and sx >= 566 and sx <= 984 then
    local idx = math.floor((sy - 254) / 30) + 1
    if Menu.netHistory[idx] then Menu.hoverItem = "lh" .. idx end
  end
  Menu.playHover(prev)
end

function Menu.mousemovedNetRoom(mx, my)
  local prev = Menu.hoverItem
  Menu.hoverItem = nil
  local sx, sy = mx / config.SCALE, my / config.SCALE
  if sx >= 764 and sx <= 824 and sy >= 56 and sy <= 78 then Menu.hoverItem = "rcopy"; Menu.playHover(prev); return end
  if sx >= 466 and sx <= 528 and sy >= 83 and sy <= 103 and network.mode == "host" then Menu.hoverItem = "rmap"; Menu.playHover(prev); return end
  if sx >= 104 and sx <= 604 and sy >= 464 and sy <= 488 then Menu.hoverItem = "rchat"; Menu.playHover(prev); return end
  if sx >= 616 and sx <= 686 and sy >= 464 and sy <= 488 then Menu.hoverItem = "rsend"; Menu.playHover(prev); return end
  local n = (network.mode == "host") and 5 or 2
  for i = 1, n do
    local by = 144 + (i - 1) * 38
    if sx >= 744 and sx <= 956 and sy >= by and sy <= by + 30 then
      Menu.hoverItem = "r" .. i
      Menu.selection = i
      Menu.playHover(prev)
      return
    end
  end
  Menu.playHover(prev)
end

function Menu.mousemovedNetWait(mx, my)
  local prev = Menu.hoverItem
  local sx, sy = mx / config.SCALE, my / config.SCALE
  Menu.hoverItem = nil
  if network.mode == "host" then
    if sx >= 480 and sx <= 580 and sy >= 300 and sy <= 328 then Menu.hoverItem = "w" end
  else
    if sx >= 480 and sx <= 580 and sy >= 290 and sy <= 318 then Menu.hoverItem = "w" end
  end
  Menu.playHover(prev)
end

function Menu.mousemovedGame(mx, my)
  local game = _G.game
  if not game then return end
  local sx, sy = mx / config.SCALE, my / config.SCALE
  -- 确认框按钮悬停（模态）
  if game.confirmDialog then
    local hit = UI.hitConfirmButton(sx, sy)
    UI.setHover(hit == "ok" and "confirm_ok" or (hit == "cancel" and "confirm_cancel" or nil))
    return
  end
  if sx > 800 then
    for _, btn in ipairs(UI.getPanelButtons(game)) do
      if sx >= btn.x and sx <= btn.x + btn.w and sy >= btn.y and sy <= btn.y + btn.h then
        UI.setHover(btn.name); return
      end
    end
    UI.setHover(nil)
  else
    UI.setHover(nil)
  end
end

-- ========== 键盘 ==========

function Menu.keypressedMain(key)
  if Menu.errorMsg then
    if key == "escape" or key == "return" or key == "space" then Menu.errorMsg = nil
    elseif key == "c" or key == "C" then Menu.copyError() end
    return
  end
  local n = #getMain()
  if key == "up" then Menu.selection = ((Menu.selection - 2 + n) % n) + 1
  elseif key == "down" then Menu.selection = (Menu.selection % n) + 1
  elseif key == "return" or key == "space" then
    local hasSave = hasSaveGame()
    local action
    if hasSave and Menu.selection == 1 then
      action = "continue"
    else
      action = mainActions()[Menu.selection - (hasSave and 1 or 0)]
    end
    if action == "continue" then
      Menu.doContinue()
    elseif action == "hotseat" then config.isBotGame = false; Menu.openMapSelect()
    elseif action == "bot" then config.isBotGame = true; Menu.openMapSelect()
    elseif action == "campaign" then
      config.isBotGame = false
      require("src.menu_campaign").openSelect()
    elseif action == "net" then config.isBotGame = false; config:setState(config.GameState.NET_LOBBY); Menu.selection = 1; Menu.errorMsg = nil; Menu.inRoom = false
    elseif action == "mods" then config:setState(config.GameState.MOD_MENU); Menu.selection = 1; Menu.modScroll = 0
    elseif action == "settings" then config.previousState = config.GameState.MENU; config:setState(config.GameState.SETTINGS)
    elseif action == "quit" then love.event.quit() end
  end
end

function Menu.keypressedSettings(key)
  if key == "escape" then config:setState(Menu.fromSettings or config.previousState or config.GameState.MENU); Menu.selection = 1; Menu.fromSettings = nil; Audio.play("menuClose")
  elseif key == "1" then config:setGameScale("small")
  elseif key == "2" then config:setGameScale("medium")
  elseif key == "3" then config:setGameScale("large")
  elseif key == "g" or key == "G" then config:setToggle("showGrid", not config.showGrid)
  elseif key == "m" or key == "M" then config:setToggle("showMoveRange", not config.showMoveRange)
  elseif key == "a" or key == "A" then config:setToggle("showAttackRange", not config.showAttackRange)
  elseif key == "f" or key == "F" then config:setToggle("showFPS", not config.showFPS)
  elseif key == "v" or key == "V" then config:setVsync(not config.vsync) end
end

function Menu.keypressedSaveMenu(key)
  if key == "escape" then config:setState(Menu.fromSettings or config.previousState or config.GameState.MENU); Menu.selection = 1; Menu.fromSettings = nil; Audio.play("menuClose")
  elseif key == "up" then Menu.selection = math.max(1, Menu.selection - 1)
  elseif key == "down" then Menu.selection = math.min(3, Menu.selection + 1)
  elseif key == "return" or key == "space" then
    local slots = _G.game and _G.game.getSaveSlots and _G.game:getSaveSlots() or { {exists=false}, {exists=false}, {exists=false} }
    local slot = slots[Menu.selection]
    if slot and slot.exists then
      -- 加载存档
      local g = _G.game
      if g and g.loadGame then
        if g:loadGame(Menu.selection) then
          config:setState(config.previousState or config.GameState.TURN)
          showToast("net", config.useChinese and "已加载" or "Loaded")
        else
          showToast("net", config.useChinese and "加载失败" or "Load failed")
        end
      end
    else
      -- 新建存档（进入游戏后保存）
      Menu.saveTargetSlot = Menu.selection
      config:setState(config.previousState or config.GameState.TURN)
      showToast("net", config.useChinese and "请在游戏中按 ESC 保存" or "Press ESC in game to save")
    end
  end
end

function Menu.mousepressedSaveMenu(mx, my, button)
  if button ~= 1 then return end
  local sx, sy = mx / config.SCALE, my / config.SCALE
  local slots = _G.game and _G.game.getSaveSlots and _G.game:getSaveSlots() or { {exists=false}, {exists=false}, {exists=false} }
  for i = 1, 3 do
    local y = 170 + (i - 1) * 110
    if sx >= 470 and sx <= 590 and sy >= y + 65 and sy <= y + 89 then
      Menu.selection = i
      Audio.play("click")
      if slots[i].exists then
        -- 加载
        local g = _G.game
        if g and g.loadGame then
          if g:loadGame(i) then
            config:setState(config.previousState or config.GameState.TURN)
            showToast("net", config.useChinese and "已加载" or "Loaded")
          else
            showToast("net", config.useChinese and "加载失败" or "Load failed")
          end
        end
      else
        -- 新建
        Menu.saveTargetSlot = i
        config:setState(config.previousState or config.GameState.TURN)
        showToast("net", config.useChinese and "请在游戏中按 ESC 保存" or "Press ESC in game to save")
      end
      return
    end
    if sx >= 610 and sx <= 730 and sy >= y + 65 and sy <= y + 89 and (slots[i] and slots[i].exists) then
      -- 删除存档
      Audio.play("click")
      love.filesystem.remove("savegame_" .. i .. ".txt")
      showToast("net", config.useChinese and "已删除" or "Deleted")
      return
    end
  end
end

function Menu.mousemovedSaveMenu(mx, my)
  Menu.hoverItem = nil
  local sx, sy = mx / config.SCALE, my / config.SCALE
  for i = 1, 3 do
    local y = 170 + (i - 1) * 110
    if sx >= 470 and sx <= 590 and sy >= y + 65 and sy <= y + 89 then
      Menu.hoverItem = "load" .. i; return
    end
    if sx >= 610 and sx <= 730 and sy >= y + 65 and sy <= y + 89 then
      Menu.hoverItem = "del" .. i; return
    end
  end
end
function Menu.keypressedModMenu(key)
  local n = #modloader.mods
  if key == "escape" then config:setState(config.GameState.MENU); Menu.selection = 1
  elseif key == "up" then Menu.selection = clamp(Menu.selection - 1, 1, math.max(1, n))
  elseif key == "down" then Menu.selection = clamp(Menu.selection + 1, 1, math.max(1, n))
  elseif key == "space" or key == "return" then
    local m = modloader.mods[Menu.selection]
    if m then
      modloader:setEnabled(m, not m.enabled)
      reselectByFile(m.file)
      showToast("mod", (m.enabled and "已启用 " or "已禁用 ") .. (m.name or m.file))
    end
  elseif key == "e" or key == "E" then
    modloader:setAllEnabled(true); showToast("mod", config.useChinese and "已全部启用" or "All enabled")
  elseif key == "d" or key == "D" then
    modloader:setAllEnabled(false); showToast("mod", config.useChinese and "已全部禁用" or "All disabled")
  elseif key == "r" or key == "R" then
    modloader:reload()
    Menu.modScroll = 0
    Menu.selection = 1
    showToast("mod", config.useChinese and "已重新加载" or "Reloaded")
  end
end
function Menu.keypressedModMenu(key)

  local n = #modloader.mods
  if key == "escape" then config:setState(config.GameState.MENU); Menu.selection = 1; Audio.play("menuClose")
  elseif key == "up" then Menu.selection = clamp(Menu.selection - 1, 1, math.max(1, n))
  elseif key == "down" then Menu.selection = clamp(Menu.selection + 1, 1, math.max(1, n))
  elseif key == "space" or key == "return" then
    local m = modloader.mods[Menu.selection]
    if m then
      modloader:setEnabled(m, not m.enabled)
      reselectByFile(m.file)
      showToast("mod", (m.enabled and "已启用 " or "已禁用 ") .. (m.name or m.file))
    end
  elseif key == "e" or key == "E" then
    modloader:setAllEnabled(true); showToast("mod", config.useChinese and "已全部启用" or "All enabled")
  elseif key == "d" or key == "D" then
    modloader:setAllEnabled(false); showToast("mod", config.useChinese and "已全部禁用" or "All disabled")
  elseif key == "r" or key == "R" then
    modloader:reload()
    Menu.modScroll = 0
    Menu.selection = 1
    showToast("mod", config.useChinese and "已重新加载" or "Reloaded")
  end
end
function Menu.keypressedGameMenu(key)
  local opts = gameMenuOpts()
  if key == "up" then Menu.selection = ((Menu.selection - 2 + #opts) % #opts) + 1
  elseif key == "down" then Menu.selection = (Menu.selection % #opts) + 1
  elseif key == "return" or key == "space" then
    if Menu.selection == 1 then config:setState(config.previousState or config.GameState.TURN)
    elseif Menu.selection == 2 then
      if config.campaignMode then
        require("src.menu_campaign").abandonBattle()
      else
        Menu.fromSettings = nil; config.previousState = config.currentState; config:setState(config.GameState.SAVE_MENU); Menu.selection = 1
      end
    elseif Menu.selection == 3 then Menu.fromSettings = config.GameState.GAME_MENU; config:setState(config.GameState.SETTINGS); Menu.selection = 1
    elseif Menu.selection == 4 then
      if network.connected then network.send("LEAVE", false); network.stop() end
      if config.campaignMode then require("src.menu_campaign").quitBattleToMenu() end
      local g = _G.game
      if g then g.winner = nil; g.state = nil end
      config:setState(config.GameState.MENU)
      Menu.init()
    end
  elseif key == "escape" then config:setState(config.previousState or config.GameState.TURN); Menu.fromSettings = nil; Audio.play("menuClose") end
end

function Menu.keypressedNetLobby(key)
  if Menu.errorMsg then
    if key == "escape" or key == "return" or key == "space" then Menu.errorMsg = nil
    elseif key == "c" or key == "C" then Menu.copyError() end
    return
  end
  if Menu.inRoom then return end

  if Menu.inputTarget then
    if key == "v" and (love.keyboard.isScancodeDown("lctrl") or love.keyboard.isScancodeDown("rctrl")) then
      local clip = love.system.getClipboardText() or ""
      local filtered = sanitizeText(clip)
      if Menu.inputTarget == "name" then Menu.nameInput = (Menu.nameInput .. filtered):sub(1, 24)
      elseif Menu.inputTarget == "ip" then Menu.ipInput = (Menu.ipInput .. filtered):sub(1, 60)
      elseif Menu.inputTarget == "port" then Menu.portInput = (Menu.portInput .. filtered:gsub("%D", "")):sub(1, 5) end
      return
    end
    if key == "backspace" then
      if Menu.inputTarget == "name" then Menu.nameInput = utf8RemoveLastChar(Menu.nameInput)
      elseif Menu.inputTarget == "ip" then Menu.ipInput = utf8RemoveLastChar(Menu.ipInput)
      elseif Menu.inputTarget == "port" then Menu.portInput = utf8RemoveLastChar(Menu.portInput) end
      return
    elseif key == "tab" then
      local order = { name = "ip", ip = "port", port = "name" }
      Menu.inputTarget = order[Menu.inputTarget]
      local rect = IME_FIELDS[Menu.inputTarget]
      if rect then Menu.setIME(unpack(rect)) end
      return
    elseif key == "up" or key == "down" or key == "return" or key == "space" then
      Menu.inputTarget = nil
      Menu.clearIME()
      return
    end
    return
  end

  if key == "up" then Menu.selection = ((Menu.selection - 2 + 4) % 4) + 1
  elseif key == "down" then Menu.selection = (Menu.selection % 4) + 1
  elseif key == "return" or key == "space" then
    if Menu.selection == 1 then Menu.doHost()
    elseif Menu.selection == 2 then Menu.doJoin()
    elseif Menu.selection == 3 then Menu.doTest()
    elseif Menu.selection == 4 then Menu.doBack() end
  elseif key == "escape" then Menu.doBack() end
end

function Menu.keypressedNetRoom(key)
  if Menu.chatActive then
    if key == "escape" then Menu.chatActive = false; Menu.chatInput = ""; Menu.clearIME()
    elseif key == "return" then Menu.sendChat()
    elseif key == "backspace" then Menu.chatInput = utf8RemoveLastChar(Menu.chatInput) end
    return
  end
  if key == "return" then Menu.chatActive = true; Menu.setIME(104, 464, 500, 24); return end
  if (key == "m" or key == "M") and network.mode == "host" then Menu.cycleNetMap(1); return end
  local n = (network.mode == "host") and 5 or 2
  if key == "up" then Menu.selection = ((Menu.selection - 2 + n) % n) + 1
  elseif key == "down" then Menu.selection = (Menu.selection % n) + 1
  elseif key == "space" then Menu.activateRoomButton(Menu.selection)
  elseif key == "escape" then Menu.doLeave() end
end

function Menu.keypressedNetWait(key)
  if Menu.errorMsg then
    if key == "escape" or key == "return" or key == "space" then Menu.errorMsg = nil
    elseif key == "c" or key == "C" then Menu.copyError() end
    return
  end
  if key == "escape" then network.stop(); config:setState(config.GameState.MENU); Menu.selection = 1 end
end

-- ========== IME 输入法 ==========

-- 在指定输入框位置激活系统输入法（候选框跟随光标），兼容不支持定位的旧版
function Menu.setIME(x, y, w, h)
  if not love.keyboard.setTextInput then return end
  local s = config.SCALE or 1
  local ox, oy = config.OFFSET_X or 0, config.OFFSET_Y or 0
  local ok = pcall(love.keyboard.setTextInput, true, x * s + ox, y * s + oy, w * s, h * s)
  if not ok then pcall(love.keyboard.setTextInput, true) end
end

function Menu.clearIME()
  if not love.keyboard.setTextInput then return end
  pcall(love.keyboard.setTextInput, false)
end

IME_FIELDS = {
  name = { 76, 156, 418, 24 },
  ip   = { 76, 190, 418, 24 },
  port = { 76, 224, 418, 24 },
}

-- ========== 文本输入 ==========

function Menu.textinput(t)
  local state = config.currentState
  if state == config.GameState.NET_LOBBY then
    if Menu.errorMsg then return end
    if Menu.inRoom then
      if Menu.chatActive then
        local filtered = sanitizeText(t)
        if #Menu.chatInput + #filtered <= 120 then Menu.chatInput = Menu.chatInput .. filtered end
      end
      return
    end
    local filtered = sanitizeText(t)
    if filtered == "" then return end
    if Menu.inputTarget == "name" then Menu.nameInput = (Menu.nameInput .. filtered):sub(1, 24)
    elseif Menu.inputTarget == "ip" then Menu.ipInput = (Menu.ipInput .. filtered):sub(1, 60)
    elseif Menu.inputTarget == "port" then
      local digits = filtered:gsub("[^%d]", "")
      if digits ~= "" then Menu.portInput = (Menu.portInput .. digits):sub(1, 5) end
    end
  end
end

-- ========== 滚轮 ==========

function Menu.wheelmovedModMenu(dy)
  local n = #modloader.mods
  if n == 0 then return end
  Menu.modScroll = clamp(Menu.modScroll - (dy > 0 and 1 or -1), 0, math.max(0, n - MOD_ROWS))
end

-- ========== 初始化 ==========

function Menu.init()
  Menu.selection = 1
  Menu.selectedMod = nil
  Menu.modList = {}
  Menu.modScroll = 0
  if modloader.mods then
    for _, m in ipairs(modloader.mods) do
      table.insert(Menu.modList, m.file)
    end
  end
  local prof = network.loadProfile()
  Menu.nameInput = prof.name ~= "" and prof.name or (config.playerName or "Player")
  Menu.ipInput = prof.ip or ""
  Menu.portInput = tostring(prof.port or network.DEFAULT_PORT)
  -- 旧版本默认 12345 可能落在 Windows 保留端口段：自动迁移到新默认端口
  if tonumber(Menu.portInput) == 12345 then Menu.portInput = tostring(network.DEFAULT_PORT) end
  Menu.netHistory = prof.history or {}
  Menu.inputTarget = nil
  Menu.errorMsg = nil
  Menu.inRoom = false
  Menu.hoverItem = nil
  Menu.chatActive = false
  Menu.chatInput = ""
  Menu.fromSettings = nil
  Menu.netMapList = nil
  Menu.netMapIndex = 1
  Menu._dragCursor, Menu._dragLastY, Menu._dragAcc = nil, nil, nil
  Menu.clearIME()
end

function Menu.updateNetLobby(dt)
  -- 异步连接测试结果
  if network.testDone then
    local ok, err = network.testResult, network.testErr
    network.testDone = nil
    if ok then
      local lat = network.testLatency and (" · " .. network.testLatency .. "ms") or ""
      showToast("net", (config.useChinese and "连接成功" or "Connection OK") .. lat)
    else
      local code = network.lastErrCode or "E_UNKNOWN"
      showToast("net", (config.useChinese and "连接失败: " or "Failed: ") .. "[" .. code .. "] " .. tostring(err or "?"))
    end
  end
end

return Menu
