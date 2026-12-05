-- src/menu_campaign.lua : 战役界面（P0：战役选择 / 战役地图 / 关卡简报 / 战后结算）
-- 遵循既有 UI 规范：btnCenter 卡片风格、悬停音效（触屏节流）、中英双语、键鼠 + 触屏
local config = require("src.config")
local UnitDefs = require("src.unitdefs")
local Audio = require("src.audio")
local Campaign = require("src.campaign")
local Scenario = require("src.scenario")
local Menu = require("src.menu")          -- 复用 Menu.touchDragScroll（列表拖拽滚动，单一来源）
local C = config.Color

local MC = {}

MC.campaignId = nil      -- 当前选中的战役
MC.selectIndex = 1       -- 战役选择页选中项
MC.selectScroll = 0      -- 战役选择页滚动行（模组战役可超过一屏）
MC.nodeIndex = 1         -- 战役地图页选中节点
MC.mapScroll = 0         -- 战役地图滚动行（关卡数超过可视区时）
MC.confirmRestart = false
MC.hover = nil

-- 评级配色（金 / 银 / 铜）
local RANK_COLOR = {
  gold   = { 0.95, 0.78, 0.25 },
  silver = { 0.76, 0.79, 0.84 },
  bronze = { 0.82, 0.53, 0.28 },
}

local function game()
  return _G.game
end

local function t(zh, en)
  return config.useChinese and zh or en
end

-- ===== 通用绘制 =====

local function drawTitle(text, sub)
  love.graphics.setColor(C.primary)
  love.graphics.setFont(config.mainFont)
  love.graphics.printf(text, 0, 40, 1060, "center")
  if sub then
    love.graphics.setColor(C.textDim)
    love.graphics.printf(sub, 0, 68, 1060, "center")
  end
end

local function btn(text, x, y, w, h, color, hovered, selected)
  love.graphics.setColor(C.shadow)
  love.graphics.rectangle("fill", x + 2, y + 2, w, h)
  local c = (hovered or selected) and { color[1] * 1.2, color[2] * 1.2, color[3] * 1.2 } or color
  love.graphics.setColor(c)
  love.graphics.rectangle("fill", x, y, w, h)
  love.graphics.setColor(C.textDark)
  love.graphics.printf(text, x, y + (h - config.mainFont:getHeight()) / 2, w, "center")
end

-- 逐字换行（中英混排，按像素宽度）
local function wrapText(text, maxPx)
  local out = {}
  local i, n = 1, #text
  local line = ""
  while i <= n do
    local b = text:byte(i)
    local len = 1
    if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
    local ch = text:sub(i, i + len - 1)
    i = i + len
    if ch == "\n" then
      out[#out + 1] = line; line = ""
    else
      local nxt = line .. ch
      if config.mainFont:getWidth(nxt) > maxPx and line ~= "" then
        out[#out + 1] = line
        line = ch
      else
        line = nxt
      end
    end
  end
  if line ~= "" then out[#out + 1] = line end
  return out
end

-- 单行文本限宽（超宽截断并加省略号；UTF-8 安全，复用 wrapText 的分字逻辑）
local function clipLine(text, maxPx)
  local lines = wrapText(text, maxPx)
  if #lines <= 1 then return lines[1] or "" end
  return lines[1] .. "…"
end

-- 逐行文本块；maxLines 限高（超出截断并加省略号，避免长简报/长文本溢出面板）
local function drawTextBlock(text, x, y, maxPx, lineH, color, maxLines)
  love.graphics.setColor(color or C.text)
  local lines = wrapText(text, maxPx)
  if maxLines and #lines > maxLines then
    lines[maxLines] = lines[maxLines] .. "…"
    for i = #lines, maxLines + 1, -1 do lines[i] = nil end
  end
  for i, line in ipairs(lines) do
    love.graphics.print(line, x, y + (i - 1) * (lineH or 20))
  end
  return #lines
end

local function setHover(name)
  if MC.hover ~= name then
    MC.hover = name
    if name and not config.touchUI then Audio.play("hover") end
  end
end

local function hit(x, y, w, h, mx, my)
  return mx >= x and mx <= x + w and my >= y and my <= y + h
end

-- 鼠标事件入口与 menu.lua 一致：先除以 SCALE 得到逻辑坐标
local function toLogical(mx, my)
  return mx / config.SCALE, my / config.SCALE
end

local function goMainMenu()
  Campaign.save()
  config:setState(config.GameState.MENU)
  local Menu = require("src.menu")
  Menu.init()
end

-- ===== 战役选择 =====

function MC.openSelect()
  MC.selectIndex = 1
  MC.selectScroll = 0
  MC.confirmRestart = false
  config:setState(config.GameState.CAMPAIGN_SELECT)
end

-- 战役选择页布局（单一来源：绘制 / 命中 / 悬停 / 滚动共用）：
--   卡片随章节数自适应高度（下限 60），列表区放不下时启用滚动（拖拽 / 滚轮 / 键盘跟随），
--   按钮区固定在列表下方，保证 3 章及以上不越出 560 画布
local SELECT_CX, SELECT_W = 530, 460
local SELECT_TOP, SELECT_BOTTOM = 150, 424      -- 卡片列表可用区间
local SELECT_MIN_CARD = 60
function MC.selectLayout(n)
  n = math.max(1, n or 1)
  local gap = n >= 4 and 6 or (n >= 3 and 10 or 14)
  local h = math.min(96, math.max(SELECT_MIN_CARD,
    math.floor((SELECT_BOTTOM - SELECT_TOP - gap * (n - 1)) / n)))
  local visible = math.max(1, math.floor((SELECT_BOTTOM - SELECT_TOP + gap) / (h + gap)))
  local maxScroll = math.max(0, n - visible)
  local scroll = math.max(0, math.min(MC.selectScroll, maxScroll))
  MC.selectScroll = scroll
  local pitch = h + gap
  return {
    cx = SELECT_CX, w = SELECT_W, h = h, gap = gap, top = SELECT_TOP, bottom = SELECT_BOTTOM,
    visible = visible, maxScroll = maxScroll, scroll = scroll, pitch = pitch,
    btnY = SELECT_BOTTOM + 8,
    backH = config.touchUI and 40 or 36,
    cardY = function(i) return SELECT_TOP + (i - 1 - scroll) * pitch end,
    -- 列表区 y → 行号（只返回完整落在列表区内的行，与绘制裁剪条件一致）
    rowAt = function(y)
      if y < SELECT_TOP or y > SELECT_BOTTOM then return nil end
      local i = scroll + math.floor((y - SELECT_TOP) / pitch) + 1
      if i < 1 or i > n then return nil end
      local ry = SELECT_TOP + (i - 1 - scroll) * pitch
      if y > ry + h or ry < SELECT_TOP or ry + h > SELECT_BOTTOM then return nil end
      return i
    end,
  }
end

-- 键盘选中项滚动跟随
function MC.selectEnsureVisible(n)
  local L = MC.selectLayout(n or #Campaign.list())
  if MC.selectIndex - L.scroll > L.visible then MC.selectScroll = MC.selectIndex - L.visible end
  if MC.selectIndex - L.scroll < 1 then MC.selectScroll = MC.selectIndex - 1 end
end

-- 滚轮（桌面）：逐行滚动
function MC.wheelmovedSelect(dy)
  local L = MC.selectLayout(#Campaign.list())
  if L.maxScroll <= 0 then return end
  MC.selectScroll = math.max(0, math.min(L.maxScroll, MC.selectScroll - (dy > 0 and 1 or -1)))
end

function MC.drawSelect()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)
  drawTitle(t("战役模式", "Campaign"), t("单人连贯作战：从意大利到滑铁卢", "A single-player historical campaign"))

  local list = Campaign.list()
  local L = MC.selectLayout(#list)
  for i, c in ipairs(list) do
    local y = L.cardY(i)
    if y >= L.top and y + L.h <= L.bottom then   -- 滚动时只绘制完整可见行（其余裁掉）
      local sel = (i == MC.selectIndex)
      love.graphics.setColor(sel and C.surfaceAlt or C.card)
      love.graphics.rectangle("fill", L.cx - L.w / 2, y, L.w, L.h)
      if sel then
        love.graphics.setColor(C.primary)
        love.graphics.rectangle("line", L.cx - L.w / 2, y, L.w, L.h)
      end
      local title = config.useChinese and c.titleCN or c.titleEN
      local prog = string.format(t("进度 %d/%d", "Progress %d/%d"), c.done, c.total)
      love.graphics.setColor(C.text)
      if L.h >= 76 then
        love.graphics.print(title, L.cx - L.w / 2 + 16, y + 12)
        love.graphics.setColor(C.textDim)
        love.graphics.print(c.year, L.cx - L.w / 2 + 16, y + 36)
        love.graphics.printf(prog, L.cx - L.w / 2 + 16, y + 60, L.w - 32, "right")
      elseif L.h >= 52 then
        love.graphics.print(title, L.cx - L.w / 2 + 16, y + (L.h - 28) / 2)
        love.graphics.setColor(C.textDim)
        love.graphics.printf(prog, L.cx - L.w / 2 + 16, y + (L.h - 28) / 2 + 18, L.w - 32, "right")
      else
        love.graphics.print(title .. "   " .. c.year .. "   " .. prog,
          L.cx - L.w / 2 + 16, y + (L.h - config.mainFont:getHeight()) / 2)
      end
    end
  end

  -- 滚动指示条（模组战役超过一屏时）
  if L.maxScroll > 0 then
    local trackH = L.bottom - L.top
    local thumbH = math.max(24, trackH * L.visible / #list)
    local thumbY = L.top + (trackH - thumbH) * (L.scroll / L.maxScroll)
    love.graphics.setColor(C.surfaceAlt)
    love.graphics.rectangle("fill", L.cx + L.w / 2 - 8, thumbY, 4, thumbH)
  end

  local sel = list[MC.selectIndex]
  local bx, by = L.cx - L.w / 2, L.btnY
  if sel then
    btn(sel.done > 0 and t("继续战役", "Continue") or t("开始战役", "Start"),
        bx, by, 210, 40, C.primary, MC.hover == "enter", true)
    btn(MC.confirmRestart and t("确认重新开始？", "Confirm restart?") or t("重新开始", "Restart"),
        bx + L.w - 210, by, 210, 40, MC.confirmRestart and C.danger or C.secondary,
        MC.hover == "restart")
  end
  btn(t("返回", "Back"), L.cx - 100, by + 52, 200, L.backH, C.secondary, MC.hover == "back")

  love.graphics.setColor(C.textDim)
  local hint
  if config.touchUI then
    hint = t("点击章节进入 · 返回键返回", "Tap a chapter · Back to return")
    if L.maxScroll > 0 then
      hint = hint .. t(" · 拖动列表滚动", " · Drag to scroll")
    end
  else
    hint = t("↑↓ 选择 · 回车 进入 · ESC 返回", "Arrows: select · Enter: enter · ESC: back")
    if L.maxScroll > 0 then
      hint = hint .. t(" · 滚轮 / 拖动滚动", " · Wheel/drag to scroll")
    end
  end
  love.graphics.printf(hint, 0, 536, 1060, "center")
  love.graphics.pop()
end

function MC.keypressedSelect(key)
  local list = Campaign.list()
  if key == "escape" then
    MC.confirmRestart = false
    config:setState(config.GameState.MENU)
    Audio.play("menuClose")
  elseif key == "up" then
    MC.selectIndex = math.max(1, MC.selectIndex - 1)
    MC.selectEnsureVisible(#list)
    Audio.play("hover")
  elseif key == "down" then
    MC.selectIndex = math.min(#list, MC.selectIndex + 1)
    MC.selectEnsureVisible(#list)
    Audio.play("hover")
  elseif key == "return" or key == "space" then
    local c = list[MC.selectIndex]
    if c then MC.enter(c.id) end
  end
end

function MC.mousepressedSelect(mx, my, button)
  if button ~= 1 then return end
  mx, my = toLogical(mx, my)
  local list = Campaign.list()
  local L = MC.selectLayout(#list)
  local row = L.rowAt(my)                       -- 命中与绘制同源（滚动后仍对齐）
  if row then
    MC.selectIndex = row; MC.confirmRestart = false; Audio.play("click"); return
  end
  local sel = list[MC.selectIndex]
  local bx, by = L.cx - L.w / 2, L.btnY
  if sel and hit(bx, by, 210, 40, mx, my) then
    Audio.play("click"); MC.enter(sel.id); return
  end
  if sel and hit(bx + L.w - 210, by, 210, 40, mx, my) then
    if MC.confirmRestart then
      Campaign.restart(sel.id)
      MC.confirmRestart = false
      Audio.play("buyDone")
    else
      MC.confirmRestart = true
      Audio.play("click")
    end
    return
  end
  if hit(L.cx - 100, by + 52, 200, L.backH, mx, my) then
    Audio.play("menuClose"); config:setState(config.GameState.MENU); return
  end
end

function MC.mousemovedSelect(mx, my)
  mx, my = toLogical(mx, my)
  local list = Campaign.list()
  local L = MC.selectLayout(#list)
  -- 触屏拖拽滚动（列表区；松手自动复位拖拽态）
  local newScroll, dragging = Menu.touchDragScroll("campaignselect", mx, my,
    L.cx - L.w / 2, L.top, L.w, L.bottom - L.top, MC.selectScroll, L.maxScroll, L.pitch)
  if dragging then
    MC.selectScroll = newScroll
    MC.hover = nil
    return
  end
  if list[MC.selectIndex] then
    local bx, by = L.cx - L.w / 2, L.btnY
    if hit(bx, by, 210, 40, mx, my) then setHover("enter")
    elseif hit(bx + L.w - 210, by, 210, 40, mx, my) then setHover("restart")
    elseif hit(L.cx - 100, by + 52, 200, L.backH, mx, my) then setHover("back")
    else setHover(nil) end
  else
    setHover(nil)
  end
end

-- 进入战役（读档或新建）
function MC.enter(id)
  Campaign.enter(id)
  MC.campaignId = id
  MC.nodeIndex = 1
  MC.mapScroll = 0
  local c = Campaign.campaignOf(id)
  if c and Campaign.state and Campaign.state.current then
    for i, sid in ipairs(c.order) do
      if sid == Campaign.state.current then MC.nodeIndex = i; break end
    end
  end
  if c then MC.mapEnsureVisible(#c.order) end
  Audio.play("click")
  -- 首次进入章节：先播序章页；已看过（或旧存档有进度）直接进战役地图
  if Campaign.state and not Campaign.state.introSeen then
    config:setState(config.GameState.CAMPAIGN_INTRO)
  else
    config:setState(config.GameState.CAMPAIGN_MAP)
  end
end

-- ===== 战役序章（首次进入章节时的叙述页） =====
-- nodesOf 在下方定义：此处先声明，供序章页捕获（否则会解析为全局 nil）
local nodesOf

local INTRO_GO   = { x = 320, y = 468, w = 220, h = 44 }
local INTRO_BACK = { x = 560, y = 468, w = 180, h = 44 }

-- 序章确认：标记已看过并写入存档，然后进入战役地图
function MC.introNext()
  if Campaign.state then
    Campaign.state.introSeen = true
    Campaign.save()
  end
  Audio.play("click")
  config:setState(config.GameState.CAMPAIGN_MAP)
end

function MC.drawIntro()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)
  local c = nodesOf()
  if not c then love.graphics.pop(); return end

  -- 眉标 + 章节标题
  love.graphics.setColor(C.primaryDim)
  love.graphics.printf(t("战 役 序 章   ·   P R O L O G U E", "P R O L O G U E"), 0, 46, 1060, "center")
  love.graphics.setColor(C.primary)
  love.graphics.printf(config.useChinese and (c.titleCN or c.id) or (c.titleEN or c.id),
                       0, 72, 1060, "center")
  love.graphics.setColor(C.textDim)
  love.graphics.printf(c.year or "", 0, 104, 1060, "center")

  local text = config.useChinese and (c.introCN or "") or (c.introEN or "")
  local lines = wrapText(text, 740)
  local n = math.min(#lines, 7)
  -- 面板高度随正文行数收缩（避免短序章留下大片空白）
  local panelH = math.max(120, n * 24 + 60)
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", 120, 140, 820, panelH)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", 120, 140, 820, panelH)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("fill", 120, 140, 3, panelH)
  for i = 1, n do
    love.graphics.setColor(C.text)
    love.graphics.printf(lines[i], 150, 168 + (i - 1) * 24, 760, "center")
  end

  -- 历史名言（可选；紧随面板下方）
  local qCN, qEN = c.introQuoteCN, c.introQuoteEN
  local quote = config.useChinese and qCN or qEN
  if quote and quote ~= "" then
    local ql = wrapText("“" .. quote .. "”", 700)
    local qn = math.min(#ql, 2)
    local qy = 140 + panelH + 22
    for i = 1, qn do
      love.graphics.setColor(C.textDim)
      love.graphics.printf(ql[i], 180, qy + (i - 1) * 20, 700, "center")
    end
    local by = config.useChinese and c.introQuoteByCN or c.introQuoteByEN
    if by and by ~= "" then
      love.graphics.setColor(C.primaryDim)
      love.graphics.printf("—— " .. by, 180, qy + qn * 20 + 2, 700, "center")
    end
  end

  btn(t("开始战役", "Begin campaign"), INTRO_GO.x, INTRO_GO.y, INTRO_GO.w, INTRO_GO.h,
      C.primary, MC.hover == "intro_go", true)
  btn(t("返回", "Back"), INTRO_BACK.x, INTRO_BACK.y, INTRO_BACK.w, INTRO_BACK.h,
      C.secondary, MC.hover == "intro_back")
  love.graphics.setColor(C.textDim)
  if config.touchUI then
    love.graphics.printf(t("点击开始战役 · 返回键返回", "Tap begin · Back to return"), 0, 526, 1060, "center")
  else
    love.graphics.printf(t("回车 开始 · ESC 返回", "Enter: begin · ESC: back"), 0, 526, 1060, "center")
  end
  love.graphics.pop()
end

function MC.keypressedIntro(key)
  if key == "escape" then
    Audio.play("menuClose")
    config:setState(config.GameState.CAMPAIGN_SELECT)
  elseif key == "return" or key == "space" then
    MC.introNext()
  end
end

function MC.mousepressedIntro(mx, my, button)
  if button ~= 1 then return end
  mx, my = toLogical(mx, my)
  if hit(INTRO_GO.x, INTRO_GO.y, INTRO_GO.w, INTRO_GO.h, mx, my) then
    MC.introNext(); return
  end
  if hit(INTRO_BACK.x, INTRO_BACK.y, INTRO_BACK.w, INTRO_BACK.h, mx, my) then
    Audio.play("menuClose")
    config:setState(config.GameState.CAMPAIGN_SELECT)
  end
end

function MC.mousemovedIntro(mx, my)
  mx, my = toLogical(mx, my)
  if hit(INTRO_GO.x, INTRO_GO.y, INTRO_GO.w, INTRO_GO.h, mx, my) then setHover("intro_go")
  elseif hit(INTRO_BACK.x, INTRO_BACK.y, INTRO_BACK.w, INTRO_BACK.h, mx, my) then setHover("intro_back")
  else setHover(nil) end
end

-- ===== 战役地图（节点列表） =====

nodesOf = function()
  local c = Campaign.campaignOf(MC.campaignId or (Campaign.state and Campaign.state.id) or "")
  return c
end

-- 战役地图节点布局（单一来源：绘制 / 命中 / 滚动共用）：
--   关卡数超过可视区（模组战役可多于 5 关）时启用滚动（拖拽 / 滚轮 / 键盘跟随）
local MAP_X0, MAP_W = 300, 460
local MAP_ROW_H, MAP_GAP = 58, 8
local MAP_TOP, MAP_BOTTOM = 130, 462
function MC.mapLayout(n)
  n = math.max(1, n or 1)
  local pitch = MAP_ROW_H + MAP_GAP
  local visible = math.max(1, math.floor((MAP_BOTTOM - MAP_TOP + MAP_GAP) / pitch))
  local maxScroll = math.max(0, n - visible)
  local scroll = math.max(0, math.min(MC.mapScroll, maxScroll))
  MC.mapScroll = scroll
  return {
    x0 = MAP_X0, w = MAP_W, h = MAP_ROW_H, gap = MAP_GAP, top = MAP_TOP, bottom = MAP_BOTTOM,
    visible = visible, maxScroll = maxScroll, scroll = scroll, pitch = pitch,
    nodeY = function(i) return MAP_TOP + (i - 1 - scroll) * pitch end,
    -- 列表区 y → 行号（只返回完整落在列表区内的行，与绘制裁剪条件一致）
    rowAt = function(y)
      if y < MAP_TOP or y > MAP_BOTTOM then return nil end
      local i = scroll + math.floor((y - MAP_TOP) / pitch) + 1
      if i < 1 or i > n then return nil end
      local ry = MAP_TOP + (i - 1 - scroll) * pitch
      if y > ry + MAP_ROW_H or ry < MAP_TOP or ry + MAP_ROW_H > MAP_BOTTOM then return nil end
      return i
    end,
  }
end

-- 键盘选中节点滚动跟随
function MC.mapEnsureVisible(n)
  local L = MC.mapLayout(n or 1)
  if MC.nodeIndex - L.scroll > L.visible then MC.mapScroll = MC.nodeIndex - L.visible end
  if MC.nodeIndex - L.scroll < 1 then MC.mapScroll = MC.nodeIndex - 1 end
end

-- 滚轮（桌面）：逐行滚动
function MC.wheelmovedMap(dy)
  local c = nodesOf()
  local L = MC.mapLayout(c and #c.order or 1)
  if L.maxScroll <= 0 then return end
  MC.mapScroll = math.max(0, math.min(L.maxScroll, MC.mapScroll - (dy > 0 and 1 or -1)))
end

function MC.drawMap()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)
  local c = nodesOf()
  if not c then
    drawTitle(t("战役数据缺失", "Campaign data missing"))
    love.graphics.pop()
    return
  end
  drawTitle(config.useChinese and c.titleCN or c.titleEN, c.year)

  local L = MC.mapLayout(#c.order)
  local x0, w, h = L.x0, L.w, L.h
  for i, sid in ipairs(c.order) do
    local y = L.nodeY(i)
    if y >= L.top and y + h <= L.bottom then   -- 滚动时只绘制完整可见行（其余裁掉）
      local scen = c.scenarios[sid]
      local st = Campaign.status(sid)
      local sel = (i == MC.nodeIndex)
      love.graphics.setColor(sel and C.surfaceAlt or C.card)
      love.graphics.rectangle("fill", x0, y, w, h)
      love.graphics.setColor(st == "current" and C.primary or C.surfaceAlt)
      love.graphics.rectangle("line", x0, y, w, h)
      love.graphics.setColor(C.text)
      love.graphics.print(scen.year, x0 + 12, y + 8)
      love.graphics.printf(config.useChinese and (scen.nameCN or sid) or (scen.nameEN or sid), x0 + 74, y + 8, 200, "left")
      love.graphics.setColor(st == "done" and C.success or (st == "current" and C.primary or C.textDim))
      love.graphics.printf(st == "done" and t("已完成 ✓", "Done ✓")
          or (st == "current" and t("可出击 ▶", "Ready ▶") or t("未解锁", "Locked")),
        x0 + w - 170, y + 8, 158, "right")
      love.graphics.setColor(C.textDim)
      love.graphics.print(st == "done" and t("可重打刷评级", "Replay for rank") or t("主目标：见简报", "Primary: see brief"),
        x0 + 74, y + 32)
      local rank = Campaign.state and Campaign.state.ranks and Campaign.state.ranks[sid]
      if rank then
        local rn = Campaign.rankName(rank)
        love.graphics.setColor(RANK_COLOR[rank] or C.text)
        love.graphics.printf((config.useChinese and "评级 " or "Rank ") .. (config.useChinese and rn.zh or rn.en),
          x0 + w - 170, y + 32, 158, "right")
      end
    end
  end

  -- 滚动指示条（关卡数超过可视区时）
  if L.maxScroll > 0 then
    local trackH = L.bottom - L.top
    local thumbH = math.max(24, trackH * L.visible / #c.order)
    local thumbY = L.top + (trackH - thumbH) * (L.scroll / L.maxScroll)
    love.graphics.setColor(C.surfaceAlt)
    love.graphics.rectangle("fill", x0 + w - 6, thumbY, 4, thumbH)
  end

  local st = Campaign.state
  love.graphics.setColor(C.textDim)
  love.graphics.printf(string.format(t("战役军费余额 %d（结余按 50%% 结转） · 核心单位 %d 支（携带 %d）",
    "Campaign funds %d (carry capped 50%%) · %d core units (%d deployed)"),
    st and st.funds or 0, #Campaign.roster(), #Campaign.deployRoster(nil)), 0, 470, 1060, "center")

  local by = 498
  local promoTip = #Campaign.promotions() > 0 and (" (" .. #Campaign.promotions() .. ")") or ""
  if Campaign.isComplete() then
    love.graphics.setColor(C.success)
    love.graphics.printf(t("战役全部完成！", "Campaign complete!"), 0, 470, 1060, "center")
    btn(t("部队整备", "Troops") .. promoTip, 330, by, 180, 40, C.secondary, MC.hover == "roster")
    btn(t("返回主菜单", "Main Menu"), 550, by, 180, 40, C.primary, MC.hover == "menu", true)
  else
    btn(t("出击", "Deploy"), 230, by, 180, 40, C.primary, MC.hover == "go", true)
    btn(t("部队整备", "Troops") .. promoTip, 440, by, 180, 40, C.secondary, MC.hover == "roster")
    btn(t("返回", "Back"), 650, by, 180, 40, C.secondary, MC.hover == "back")
  end
  love.graphics.setColor(C.textDim)
  local hint
  if config.touchUI then
    hint = t("点击关卡出击 · 返回键返回", "Tap a battle · Back to return")
    if L.maxScroll > 0 then
      hint = hint .. t(" · 拖动列表滚动", " · Drag to scroll")
    end
  else
    hint = t("↑↓ 选择 · 回车 出击 · ESC 返回", "Arrows: select · Enter: deploy · ESC: back")
    if L.maxScroll > 0 then
      hint = hint .. t(" · 滚轮 / 拖动滚动", " · Wheel/drag to scroll")
    end
  end
  love.graphics.printf(hint, 0, 540, 1060, "center")
  love.graphics.pop()
end

function MC.keypressedMap(key)
  local c = nodesOf()
  if not c then config:setState(config.GameState.CAMPAIGN_SELECT); return end
  if key == "escape" then
    config:setState(config.GameState.CAMPAIGN_SELECT)
    Audio.play("menuClose")
  elseif key == "up" then
    MC.nodeIndex = math.max(1, MC.nodeIndex - 1)
    MC.mapEnsureVisible(#c.order)
    Audio.play("hover")
  elseif key == "down" then
    MC.nodeIndex = math.min(#c.order, MC.nodeIndex + 1)
    MC.mapEnsureVisible(#c.order)
    Audio.play("hover")
  elseif key == "return" or key == "space" then
    MC.openBrief()
  end
end

function MC.mousepressedMap(mx, my, button)
  if button ~= 1 then return end
  mx, my = toLogical(mx, my)
  local c = nodesOf()
  if not c then return end
  local L = MC.mapLayout(#c.order)
  local row = L.rowAt(my)                       -- 命中与绘制同源（滚动后仍对齐）
  if row then
    MC.nodeIndex = row; Audio.play("click"); return
  end
  if Campaign.isComplete() then
    if hit(330, 498, 180, 40, mx, my) then MC.openRoster(); return end
    if hit(550, 498, 180, 40, mx, my) then Audio.play("menuClose"); goMainMenu() end
    return
  end
  if hit(230, 498, 180, 40, mx, my) then Audio.play("click"); MC.openBrief(); return end
  if hit(440, 498, 180, 40, mx, my) then MC.openRoster(); return end
  if hit(650, 498, 180, 40, mx, my) then Audio.play("menuClose"); config:setState(config.GameState.CAMPAIGN_SELECT); return end
end

function MC.mousemovedMap(mx, my)
  mx, my = toLogical(mx, my)
  local c = nodesOf()
  if c then
    -- 触屏拖拽滚动（节点列表区；松手自动复位拖拽态）
    local L = MC.mapLayout(#c.order)
    local newScroll, dragging = Menu.touchDragScroll("campaignmap", mx, my,
      L.x0, L.top, L.w, L.bottom - L.top, MC.mapScroll, L.maxScroll, L.pitch)
    if dragging then
      MC.mapScroll = newScroll
      MC.hover = nil
      return
    end
  end
  if Campaign.isComplete() then
    if hit(330, 498, 180, 40, mx, my) then setHover("roster")
    elseif hit(550, 498, 180, 40, mx, my) then setHover("menu")
    else setHover(nil) end
    return
  end
  if hit(230, 498, 180, 40, mx, my) then setHover("go")
  elseif hit(440, 498, 180, 40, mx, my) then setHover("roster")
  elseif hit(650, 498, 180, 40, mx, my) then setHover("back")
  else setHover(nil) end
end

-- ===== 关卡简报 =====

-- 当前选中的关卡（战役地图节点）
function MC.selectedScenario()
  local c = nodesOf()
  if not c then return nil end
  local sid = c.order[MC.nodeIndex]
  return sid, c.scenarios[sid]
end

function MC.openBrief()
  local sid, scen = MC.selectedScenario()
  if not sid or not scen then return end
  if Campaign.status(sid) == "locked" then
    Audio.play("error")
    return
  end
  Audio.play("click")
  config:setState(config.GameState.CAMPAIGN_BRIEF)
end

function MC.drawBrief()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)
  local sid, scen = MC.selectedScenario()
  if not scen then love.graphics.pop(); return end
  drawTitle((config.useChinese and (scen.nameCN or sid) or (scen.nameEN or sid)) .. "  ·  " .. (scen.year or ""),
            config.useChinese and "战役要继续了，将军。" or "The campaign awaits, General.")

  -- 左：简报
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", 90, 110, 500, 320)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", 90, 110, 500, 320)
  love.graphics.setColor(C.primary)
  love.graphics.print(t("历史背景 / 任务", "Briefing"), 106, 122)
  -- 我方将领（章节专属，显示在标题行右侧，不占垂直空间）
  local cgen = Campaign.campaignOf(MC.campaignId or (Campaign.state and Campaign.state.id) or "")
  local gen = cgen and cgen.general
  if gen then
    local gname = config.useChinese and (gen.nameCN or "") or (gen.nameEN or "")
    local gskill = config.useChinese and (gen.skillNameCN or "激励") or (gen.skillNameEN or "Inspire")
    love.graphics.setColor(C.secondary)
    love.graphics.printf("★ " .. t("将领：", "General: ") .. gname .. " · " .. gskill,
                         300, 122, 280, "right")
  end
  -- 叙事简报（story 字段）：历史背景 / 战场态势 / 历史名言三段排版；
  -- 模组关卡无 story 时退回单段简报（限 11 行，面板下缘 430 内，超长截断）
  local story = scen.story
  if story then
    local zh = config.useChinese
    local by = 148
    -- 历史背景
    love.graphics.setColor(C.secondary)
    love.graphics.print(t("历史背景", "Background"), 106, by)
    local n1 = drawTextBlock(zh and story.backgroundCN or story.backgroundEN,
                             106, by + 17, 468, 17, C.text, 3)
    by = by + 17 + n1 * 17 + 10
    -- 战场态势
    love.graphics.setColor(C.secondary)
    love.graphics.print(t("战场态势", "Situation"), 106, by)
    local n2 = drawTextBlock(zh and story.situationCN or story.situationEN,
                             106, by + 17, 468, 17, C.text, 3)
    by = by + 17 + n2 * 17 + 10
    -- 本次任务（保留原 brief 的任务提示）
    local brief = zh and (scen.briefCN or "") or (scen.briefEN or "")
    if brief ~= "" then
      love.graphics.setColor(C.secondary)
      love.graphics.print(t("本次任务", "Mission"), 106, by)
      local n3 = drawTextBlock(brief, 106, by + 17, 468, 17, C.textDim, 2)
      by = by + 17 + n3 * 17 + 8
    end
    -- 历史名言（底部；空间不足时省略出处）
    local quote = zh and story.quoteCN or story.quoteEN
    if quote and quote ~= "" and by + 20 <= 422 then
      local ql = wrapText("“" .. quote .. "”", 440)
      local qn = math.min(#ql, 2)
      for i = 1, qn do
        love.graphics.setColor(C.textDim)
        love.graphics.print(ql[i], 106, by + (i - 1) * 17)
      end
      local qby = zh and story.quoteByCN or story.quoteByEN
      if qby and qby ~= "" and by + qn * 17 + 17 <= 422 then
        love.graphics.setColor(C.primaryDim)
        love.graphics.print("—— " .. qby, 106, by + qn * 17 + 1)
      end
    end
  else
    drawTextBlock(config.useChinese and (scen.briefCN or "") or (scen.briefEN or ""),
                  106, 152, 468, 22, nil, 11)
  end

  -- 右：目标 + 情报
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", 620, 110, 350, 320)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", 620, 110, 350, 320)
  love.graphics.setColor(C.primary)
  love.graphics.print(t("目标", "Objectives"), 636, 122)
  -- 目标区限高：为下方「敌军情报 / 军费 / 评级条件」留出空间；
  -- 模组关卡目标过多时折叠为省略行，避免把后续信息挤出面板（面板下缘 430）
  local PANEL_BOTTOM = 430
  local OBJ_BOTTOM = 246
  local objTruncated = false
  local ly = 150
  for _, o in ipairs(scen.objectives or {}) do
    if o.type ~= "score" then
      local lines = wrapText(config.useChinese and (o.descCN or o.type) or (o.descEN or o.type), 280)
      local need = math.max(1, #lines) * 18 + 6
      if ly + need > OBJ_BOTTOM then objTruncated = true; break end
      local color = o.primary and C.danger or C.secondary
      love.graphics.setColor(color)
      love.graphics.print(o.primary and t("[主]", "[Primary]") or t("[奖]", "[Bonus]"), 636, ly)
      love.graphics.setColor(C.text)
      for i, line in ipairs(lines) do love.graphics.print(line, 692, ly + (i - 1) * 18) end
      ly = ly + need
    end
  end
  if objTruncated then
    love.graphics.setColor(C.textDim)
    love.graphics.print("…", 636, ly)
    ly = ly + 18
  end
  ly = ly + 6
  love.graphics.setColor(C.textDim)
  local counts = {}
  for _, e in ipairs((scen.enemy and scen.enemy.units) or {}) do
    local def = UnitDefs[e.key]
    local name = def and (config.useChinese and def.nameCN or def.nameEN) or e.key
    counts[name] = (counts[name] or 0) + 1
  end
  local enemyText = {}
  for name, n in pairs(counts) do enemyText[#enemyText + 1] = name .. "×" .. n end
  table.sort(enemyText)
  -- 兵种很多（模组关卡）时限宽为单行，避免越过面板右缘
  love.graphics.print(clipLine(t("敌军情报：", "Enemy: ") .. table.concat(enemyText, "  "), 320), 636, ly)
  ly = ly + 20
  -- 援军波次（阿尔科莱 / 里沃利）：标注入场回合，便于提前布防
  local waves = scen.enemy and scen.enemy.reinforcements
  if waves and #waves > 0 then
    local turns = {}
    for _, w in ipairs(waves) do turns[#turns + 1] = tostring(w.turn or 1) end
    love.graphics.print(clipLine(t("敌军援军：第 " .. table.concat(turns, "、") .. " 回合抵达",
                                  "Enemy waves: turn " .. table.concat(turns, " & ")), 320), 636, ly)
    ly = ly + 20
  end
  love.graphics.print(string.format(t("我方军费：%d（含结转）", "Our funds: %d (with carry)"),
    Campaign.fundsFor(scen)), 636, ly)

  -- 评级条件与最佳评级（P2）
  local sc = nil
  for _, o in ipairs(scen.objectives or {}) do if o.type == "score" then sc = o end end
  local rank = Campaign.state and Campaign.state.ranks and Campaign.state.ranks[sid]
  local cy2 = ly + 24
  if sc then
    local g, s = sc.gold or {}, sc.silver or {}
    love.graphics.setColor(C.text)
    love.graphics.print(t("评级条件", "Rank criteria"), 636, cy2)
    love.graphics.setColor(C.textDim)
    love.graphics.print(string.format(t("金：完成全部目标 · 回合 ≤ %d · 损失 ≤ %d",
                                       "Gold: all objectives · turns <= %d · losses <= %d"),
      g.turns or 0, g.losses or 0), 636, cy2 + 20)
    love.graphics.print(string.format(t("银：完成全部目标 · 回合 ≤ %d（或损失达标）",
                                       "Silver: all objectives · turns <= %d (or loss target)"),
      s.turns or 0), 636, cy2 + 40)
    cy2 = cy2 + 62
  end
  if rank and cy2 + 20 <= PANEL_BOTTOM then
    local rn = Campaign.rankName(rank)
    love.graphics.setColor(RANK_COLOR[rank] or C.text)
    love.graphics.print(t("最佳评级：", "Best rank: ") .. (config.useChinese and rn.zh or rn.en), 636, cy2)
    cy2 = cy2 + 20
  end
  if Campaign.status(sid) == "done" and cy2 + 20 <= PANEL_BOTTOM then
    love.graphics.setColor(C.textDim)
    love.graphics.print(t("重打：仅刷新评级，军费与部队养成不变",
                          "Replay: rating only — funds and troops unchanged"), 636, cy2)
  end

  btn(t("出击", "Deploy"), 330, 460, 180, 44, C.primary, MC.hover == "go", true)
  btn(t("返回", "Back"), 550, 460, 180, 44, C.secondary, MC.hover == "back")
  love.graphics.setColor(C.textDim)
  if config.touchUI then
    love.graphics.printf(t("点击出击 · 返回键返回", "Tap deploy · Back to return"), 0, 522, 1060, "center")
  else
    love.graphics.printf(t("回车 出击 · ESC 返回", "Enter: deploy · ESC: back"), 0, 522, 1060, "center")
  end
  love.graphics.pop()
end

function MC.keypressedBrief(key)
  if key == "escape" then
    config:setState(config.GameState.CAMPAIGN_MAP); Audio.play("menuClose")
  elseif key == "return" or key == "space" then
    MC.launch()
  end
end

function MC.mousepressedBrief(mx, my, button)
  if button ~= 1 then return end
  mx, my = toLogical(mx, my)
  if hit(330, 460, 180, 44, mx, my) then Audio.play("click"); MC.launch(); return end
  if hit(550, 460, 180, 44, mx, my) then Audio.play("menuClose"); config:setState(config.GameState.CAMPAIGN_MAP) end
end

function MC.mousemovedBrief(mx, my)
  mx, my = toLogical(mx, my)
  if hit(330, 460, 180, 44, mx, my) then setHover("go")
  elseif hit(550, 460, 180, 44, mx, my) then setHover("back")
  else setHover(nil) end
end

-- 出击：装载关卡进入战斗（已通关卡可重打刷评级）
function MC.launch()
  local sid = MC.selectedScenario()
  if not sid or not Campaign.state then return end
  if Campaign.status(sid) == "locked" then Audio.play("error"); return end
  local g = game()
  if not g or not Scenario.start(g, Campaign.state, sid) then
    Audio.play("error")
    return
  end
  MC.hover = nil
end

-- ===== 部队整备（核心单位名册：P1） =====

MC.rosterIndex = 1
MC.rosterScroll = 0

-- 整备页布局（单一来源：绘制 / 命中 / 悬停 / 滚动 / 键盘跟随共用；触屏放大按钮）
--   名册卡片 + 转正区串成一个可滚动列表（像素滚动，容纳两种行高）：
--   核心单位多 / 募兵转正后超出可视区时，滚轮 / 触屏拖拽 / ↑↓ 跟随均可用
local ROSTER_TOP, ROSTER_BOTTOM = 112, 486
local PROMO_PITCH = 42                 -- 转正行高（含间距）
function MC.rosterLayout()
  local touch = config.touchUI
  local cardH = touch and 84 or 76
  local btnH = touch and 34 or 26
  local btnY = math.floor((cardH - btnH) / 2) + 6
  local pitch = cardH + 8
  local n = #Campaign.roster()
  local m = #Campaign.promotions()
  local viewH = ROSTER_BOTTOM - ROSTER_TOP
  local promoExtra = m > 0 and (22 + m * PROMO_PITCH + 4) or 0   -- 转正区：标题 + 行 + 间隙
  local contentH = n * pitch + promoExtra
  local maxScroll = math.max(0, contentH - viewH)
  local scroll = math.max(0, math.min(MC.rosterScroll, maxScroll))
  MC.rosterScroll = scroll
  local rows = {}
  for i = 1, n do
    local y = ROSTER_TOP + (i - 1) * pitch - scroll
    rows[i] = {
      y = y, h = cardH, pitch = pitch,
      refit = { x = 520, y = y + btnY, w = 140, h = btnH },
      carry = { x = 672, y = y + btnY, w = 148, h = btnH },
      -- 行完整落在可视区才绘制 / 命中（滚动途中被切掉的行不显示也不可点按）
      shown = (y >= ROSTER_TOP and y + cardH <= ROSTER_BOTTOM),
    }
  end
  local promo = nil
  if m > 0 then
    local y0 = ROSTER_TOP + n * pitch - scroll
    promo = { y0 = y0, shown = (y0 >= ROSTER_TOP and y0 + 20 <= ROSTER_BOTTOM), rows = {} }
    for i = 1, m do
      local y = y0 + 22 + (i - 1) * PROMO_PITCH
      promo.rows[i] = {
        y = y, h = 38,
        btn = { x = 700, y = y + 4, w = 120, h = 30 },
        shown = (y >= ROSTER_TOP and y + 38 <= ROSTER_BOTTOM),
      }
    end
  end
  return {
    rows = rows, promo = promo, back = { x = 430, y = 498, w = 200, h = 40 },
    cardH = cardH, btnH = btnH, pitch = pitch,
    top = ROSTER_TOP, bottom = ROSTER_BOTTOM,
    visible = math.max(1, math.floor(viewH / pitch)),
    maxScroll = maxScroll, scroll = scroll,
  }
end

-- 键盘选中项滚动跟随（仅名册卡片；转正用 P 键固定取第一项）
function MC.rosterEnsureVisible()
  local L = MC.rosterLayout()
  local row = L.rows[MC.rosterIndex]
  if row then
    if row.y + row.h > L.bottom then MC.rosterScroll = MC.rosterScroll + (row.y + row.h - L.bottom) end
    if row.y < L.top then MC.rosterScroll = MC.rosterScroll + (row.y - L.top) end
    MC.rosterScroll = math.max(0, math.min(MC.rosterScroll, L.maxScroll))
  end
end

-- 滚轮（桌面）：按卡片行距滚动
function MC.wheelmovedRoster(dy)
  local L = MC.rosterLayout()
  if L.maxScroll <= 0 then return end
  MC.rosterScroll = math.max(0, math.min(L.maxScroll,
    MC.rosterScroll - (dy > 0 and 1 or -1) * L.pitch))
end

function MC.openRoster()
  MC.rosterIndex = math.max(1, math.min(MC.rosterIndex, math.max(1, #Campaign.roster())))
  MC.rosterScroll = 0
  MC.rosterEnsureVisible()
  Audio.play("click")
  config:setState(config.GameState.CAMPAIGN_ROSTER)
end

local function bar(x, y, w, h, ratio, color, bg)
  love.graphics.setColor(bg or {0, 0, 0, 0.55})
  love.graphics.rectangle("fill", x, y, w, h)
  love.graphics.setColor(color)
  love.graphics.rectangle("fill", x + 1, y + 1, math.max(1, (w - 2) * math.max(0, math.min(1, ratio))), h - 2)
end

function MC.drawRoster()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)
  local st = Campaign.state
  drawTitle(t("部队整备", "Troops"),
    string.format(t("军费余额 %d · 补充费 = 缺失 HP × 单位成本 2%%",
                    "Funds %d · Refit = missing HP x 2%% of unit cost"), st and st.funds or 0))

  local L = MC.rosterLayout()
  local roster = Campaign.roster()
  if #roster == 0 then
    love.graphics.setColor(C.textDim)
    love.graphics.printf(t("暂无核心单位", "No core units"), 0, 200, 1060, "center")
  end
  for i, entry in ipairs(roster) do
    local row = L.rows[i]
    if row and row.shown then
      local def = UnitDefs[entry.key]
      local lv = Campaign.levelOf(entry.exp)
      local maxHp = Campaign.maxHpOf(entry)
      local hp = math.min(entry.hp or maxHp, maxHp)
      local sel = (i == MC.rosterIndex)
      love.graphics.setColor(sel and C.surfaceAlt or C.card)
      love.graphics.rectangle("fill", 230, row.y, 600, row.h)
      if sel then
        love.graphics.setColor(C.primary)
        love.graphics.rectangle("line", 230, row.y, 600, row.h)
      end
      -- 名称 + 等级
      love.graphics.setColor(C.text)
      love.graphics.print(Campaign.rosterName(entry), 244, row.y + 8)
      love.graphics.setColor(lv.star > 0 and C.accent or C.textDim)
      local stars = lv.star > 0 and string.rep("*", lv.star) or ""
      love.graphics.printf((config.useChinese and lv.nameCN or lv.nameEN) .. " " .. stars,
        630, row.y + 8, 186, "right")
      -- HP
      love.graphics.setColor(C.textDim)
      love.graphics.print("HP", 244, row.y + 30)
      bar(268, row.y + 32, 130, 8, hp / maxHp, hp < maxHp * 0.35 and C.danger or C.success)
      love.graphics.setColor(C.text)
      love.graphics.print(hp .. "/" .. maxHp, 404, row.y + 28)
      -- 经验
      local nextExp = Campaign.nextLevelExp(entry.exp)
      love.graphics.setColor(C.textDim)
      if nextExp then
        love.graphics.print(string.format(t("经验 %d / %d", "EXP %d / %d"), entry.exp or 0, nextExp), 244, row.y + 50)
        bar(360, row.y + 52, 90, 8, ((entry.exp or 0) - lv.exp) / math.max(1, nextExp - lv.exp), C.secondary)
      else
        love.graphics.print(string.format(t("经验 %d（满级）", "EXP %d (max)"), entry.exp or 0), 244, row.y + 50)
      end
      -- 兵种
      love.graphics.setColor(C.textDim)
      love.graphics.print(def and (config.useChinese and def.nameCN or def.nameEN) or entry.key, 468, row.y + 50)
      -- 按钮：补充 / 携带
      local cost = Campaign.refitCost(entry)
      local afford = (st and st.funds or 0) >= cost
      local refitLabel = cost <= 0 and t("满员", "Full")
          or (cost .. (config.useChinese and " 补充" or " Refit"))
      btn(refitLabel, row.refit.x, row.refit.y, row.refit.w, row.refit.h,
          cost <= 0 and C.surfaceAlt or (afford and C.secondary or C.dangerDim),
          MC.hover == ("refit" .. i))
      btn(entry.reserve and t("待命", "Reserve") or t("携带", "Deploy"),
          row.carry.x, row.carry.y, row.carry.w, row.carry.h,
          entry.reserve and C.surfaceAlt or C.primary, MC.hover == ("carry" .. i))
    end
  end

  -- 名册滚动指示条（核心单位超过可视区时）
  if L.maxScroll > 0 then
    local trackH = L.bottom - L.top
    local thumbH = math.max(24, trackH * L.visible / math.max(1, #roster))
    local thumbY = L.top + (trackH - thumbH) * (L.scroll / L.maxScroll)
    love.graphics.setColor(C.surfaceAlt)
    love.graphics.rectangle("fill", 836, thumbY, 4, thumbH)
  end

  btn(t("返回", "Back"), L.back.x, L.back.y, L.back.w, L.back.h, C.secondary, MC.hover == "back")

  -- 可转正募兵（P2：募兵转核心；与名册同一列表并随滚动）
  if L.promo then
    local promos = Campaign.promotions()
    if L.promo.shown then
      love.graphics.setColor(C.primary)
      love.graphics.print(t("可转正募兵（费用 = 单位成本 50%）", "Promotable auxiliaries (50% of unit cost)"), 230, L.promo.y0)
    end
    for i, p in ipairs(promos) do
      local row = L.promo.rows[i]
      if row and row.shown then
        local def = UnitDefs[p.key]
        local cost = Campaign.promotionCost(p)
        local afford = (st and st.funds or 0) >= cost
        love.graphics.setColor(C.card)
        love.graphics.rectangle("fill", 230, row.y, 600, row.h)
        love.graphics.setColor(C.text)
        love.graphics.print((def and (config.useChinese and def.nameCN or def.nameEN) or p.key)
          .. "   HP " .. tostring(p.hp or "?"), 244, row.y + 8)
        btn(string.format(t("转正 $%d", "Promote $%d"), cost),
            row.btn.x, row.btn.y, row.btn.w, row.btn.h,
            afford and C.primary or C.dangerDim, MC.hover == ("promo" .. i))
      end
    end
  end

  love.graphics.setColor(C.textDim)
  local hint
  if config.touchUI then
    hint = t("点击卡片按钮操作 · 拖动列表滚动 · 返回键返回", "Tap card buttons · Drag to scroll · Back to return")
  else
    hint = t("↑↓ 选择 · 回车 补充 · T 携带/待命 · P 转正 · ESC 返回",
             "Arrows: select · Enter: refit · T: deploy/reserve · P: promote · ESC: back")
  end
  if L.maxScroll > 0 then
    hint = hint .. t(" · 滚轮 / 拖动滚动", " · Wheel/drag to scroll")
  end
  love.graphics.printf(hint, 0, 540, 1060, "center")
  love.graphics.pop()
end

-- 补充（成功/失败反馈）
local function tryRefit(idx)
  local ok, info = Campaign.refit(idx)
  if ok then
    Audio.play("buy")
  elseif info == "full" then
    Audio.play("error")
  elseif info == "funds" then
    Audio.play("error")
  else
    Audio.play("error")
  end
end

local function toggleCarry(idx)
  local entry = Campaign.roster()[idx]
  if not entry then return end
  if Campaign.setReserve(idx, not entry.reserve) then
    Campaign.save()
    Audio.play("click")
  else
    Audio.play("error")     -- 达到携带上限
  end
end

-- 转正（成功 / 资金不足反馈）
local function tryPromote(idx)
  local ok = Campaign.promote(idx)
  Audio.play(ok and "buy" or "error")
  return ok
end

function MC.keypressedRoster(key)
  local roster = Campaign.roster()
  if key == "escape" then
    Audio.play("menuClose")
    config:setState(config.GameState.CAMPAIGN_MAP)
  elseif key == "up" then
    MC.rosterIndex = math.max(1, MC.rosterIndex - 1); MC.rosterEnsureVisible(); Audio.play("hover")
  elseif key == "down" then
    MC.rosterIndex = math.min(math.max(1, #roster), MC.rosterIndex + 1); MC.rosterEnsureVisible(); Audio.play("hover")
  elseif key == "return" or key == "space" then
    tryRefit(MC.rosterIndex)
  elseif key == "t" or key == "T" then
    toggleCarry(MC.rosterIndex)
  elseif key == "p" or key == "P" then
    if #Campaign.promotions() > 0 then tryPromote(1) else Audio.play("error") end
  end
end

function MC.mousepressedRoster(mx, my, button)
  if button ~= 1 then return end
  mx, my = toLogical(mx, my)
  local L = MC.rosterLayout()
  for i, row in ipairs(L.rows) do
    if row.shown then
      if hit(row.refit.x, row.refit.y, row.refit.w, row.refit.h, mx, my) then
        MC.rosterIndex = i; tryRefit(i); return
      end
      if hit(row.carry.x, row.carry.y, row.carry.w, row.carry.h, mx, my) then
        MC.rosterIndex = i; toggleCarry(i); return
      end
      if hit(230, row.y, 600, row.h, mx, my) then
        MC.rosterIndex = i; Audio.play("click"); return
      end
    end
  end
  if hit(L.back.x, L.back.y, L.back.w, L.back.h, mx, my) then
    Audio.play("menuClose"); config:setState(config.GameState.CAMPAIGN_MAP); return
  end
  -- 转正按钮（与名册同一滚动列表）
  if L.promo then
    for i, row in ipairs(L.promo.rows) do
      if row.shown and hit(row.btn.x, row.btn.y, row.btn.w, row.btn.h, mx, my) then
        tryPromote(i); return
      end
    end
  end
end

function MC.mousemovedRoster(mx, my)
  mx, my = toLogical(mx, my)
  local L = MC.rosterLayout()
  -- 触屏拖拽滚动（名册卡片区；松手自动复位拖拽态）
  -- 拖拽助手按「行」累计，这里以卡片行距换算像素滚动（保持小数避免起拖跳变）
  local newRows, dragging = Menu.touchDragScroll("campaignroster", mx, my,
    230, L.top, 600, L.bottom - L.top,
    MC.rosterScroll / L.pitch, L.maxScroll / L.pitch, L.pitch)
  if dragging then
    MC.rosterScroll = math.max(0, math.min(L.maxScroll, newRows * L.pitch))
    MC.hover = nil
    return
  end
  for i, row in ipairs(L.rows) do
    if row.shown then
      if hit(row.refit.x, row.refit.y, row.refit.w, row.refit.h, mx, my) then setHover("refit" .. i); return end
      if hit(row.carry.x, row.carry.y, row.carry.w, row.carry.h, mx, my) then setHover("carry" .. i); return end
    end
  end
  if L.promo then
    for i, row in ipairs(L.promo.rows) do
      if row.shown and hit(row.btn.x, row.btn.y, row.btn.w, row.btn.h, mx, my) then setHover("promo" .. i); return end
    end
  end
  if hit(L.back.x, L.back.y, L.back.w, L.back.h, mx, my) then setHover("back") else setHover(nil) end
end

-- ===== 战后结算 =====

-- 结算内容行（目标 / 军费 / 名册养成），供绘制与动态居中
local function resultLines(res)
  local objLines, fundLines, rosterLines = {}, {}, {}
  for _, line in ipairs(res.lines or {}) do
    local mark = line.done and "[v]" or (line.failed and "[x]" or "[ ]")
    objLines[#objLines + 1] = {
      mark = mark,
      text = (line.primary and t("主目标 ", "Primary ") or t("奖励目标 ", "Bonus ")) .. line.desc,
      progress = line.progress or "",
      color = line.done and C.success or (line.failed and C.danger or C.textDim),
      textColor = C.text,
    }
  end
  if res.replay then
    fundLines[#fundLines + 1] = { text = t("重打：仅刷新评级，军费与部队养成不变。",
                                          "Replay: rating only — funds and troops unchanged."), color = C.textDim }
    fundLines[#fundLines + 1] = { text = string.format(t("可用军费 %d", "Available funds %d"), res.fundsAfter or 0), color = C.accent }
  elseif res.win then
    fundLines[#fundLines + 1] = { text = string.format(t("战利军费 +%d", "Reward funds +%d"), res.reward or 0), color = C.text }
    if (res.bonus or 0) > 0 then
      fundLines[#fundLines + 1] = { text = string.format(t("奖励目标奖金 +%d", "Bonus objectives +%d"), res.bonus), color = C.text }
    end
    fundLines[#fundLines + 1] = { text = string.format(t("未用军费结转 +%d", "Unspent funds carried +%d"), res.leftover or 0), color = C.text }
    if (res.chapterBonus or 0) > 0 then
      fundLines[#fundLines + 1] = { text = string.format(t("★ 章节通关奖励 +%d", "★ Chapter completion bonus +%d"), res.chapterBonus), color = C.primary }
    end
    fundLines[#fundLines + 1] = { text = string.format(t("战役军费余额 %d", "Campaign funds %d"), res.fundsAfter or 0), color = C.accent }
  else
    fundLines[#fundLines + 1] = { text = t("本关未通过，可从战役地图再次出击（进度与名册不受影响）。",
                                          "Not passed. Deploy again from the campaign map (progress and troops are kept)."), color = C.textDim }
    fundLines[#fundLines + 1] = { text = string.format(t("可用军费 %d", "Available funds %d"), res.fundsAfter or 0), color = C.accent }
  end
  local r = res.roster or {}
  for _, e in ipairs(r.entries or {}) do
    local extra = (e.kills or 0) > 0 and string.format(t("（击杀 %d）", " (%d kills)"), e.kills) or ""
    rosterLines[#rosterLines + 1] = {
      text = string.format(t("%s 经验 +%d%s", "%s exp +%d%s"), e.name, e.gain or 0, extra),
      color = C.text,
    }
    if e.levelUp then
      rosterLines[#rosterLines + 1] = {
        text = t("★ 晋升 ", "★ Promoted: ") .. (config.useChinese and e.levelUp.nameCN or e.levelUp.nameEN),
        color = C.primary,
      }
    end
  end
  for _, f in ipairs(r.fallen or {}) do
    rosterLines[#rosterLines + 1] = {
      text = t("阵亡（永久损失）：", "Fallen (permanent): ") .. f.name,
      color = C.danger,
    }
  end
  return objLines, fundLines, rosterLines
end

-- 结算卡片顶部 Y（有评级行 / 史实结果行时下移）
local function resultCardY(res)
  local y = res.rank and 122 or 92
  local aftermath = config.useChinese and res.aftermathCN or res.aftermathEN
  if aftermath and aftermath ~= "" then y = y + 22 end
  return y
end

-- 结算页按钮 Y（绘制与命中共用）
local function resultButtonY(res)
  local objLines, fundLines, rosterLines = resultLines(res)
  local contentH = 24 + #objLines * 24 + 14 + #fundLines * 20 + #rosterLines * 20
  local cardH = math.max(190, math.min(330, contentH))
  local y = resultCardY(res) + cardH + 14
  if res.campaignDone then y = y + 22 end
  return y
end

-- 结算页按钮矩形（绘制与命中共用；供测试与 UI 复用）
function MC.resultButtonRect(res)
  return { x = 430, y = resultButtonY(res), w = 200, h = 44 }
end

function MC.drawResult()
  love.graphics.clear(C.bg)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)
  local g = game()
  local res = g and g.campaignResult
  local sid, scen = MC.selectedScenario()
  if not res then
    love.graphics.pop()
    return
  end
  love.graphics.setColor(res.win and C.success or C.danger)
  love.graphics.setFont(config.mainFont)
  love.graphics.printf(res.win and t("战斗胜利", "Victory") or t("战斗失败", "Defeat"),
    0, 30, 1060, "center")
  if scen then
    love.graphics.setColor(C.textDim)
    love.graphics.printf((config.useChinese and (scen.nameCN or sid) or (scen.nameEN or sid)) .. "  ·  " .. (scen.year or ""),
      0, 54, 1060, "center")
  end
  -- 评级（P2）：金 / 银 / 铜 + 新纪录标记
  if res.rank then
    local rn = Campaign.rankName(res.rank)
    local runRn = res.runRank and Campaign.rankName(res.runRank)
    love.graphics.setColor(RANK_COLOR[res.rank] or C.primary)
    love.graphics.printf(string.format(t("评级：%s", "Rank: %s"),
        config.useChinese and rn.zh or rn.en)
      .. (res.newRank and t("　★ 新纪录！", "  ★ New best!") or "")
      .. (runRn and res.runRank ~= res.rank
          and string.format(t("（本次 %s）", " (this run: %s)"), config.useChinese and runRn.zh or runRn.en) or ""),
      0, 78, 1060, "center")
  end

  local objLines, fundLines, rosterLines = resultLines(res)
  local contentH = 24 + #objLines * 24 + 14 + #fundLines * 20 + #rosterLines * 20
  local cardH = math.max(190, math.min(330, contentH))
  local cardY = resultCardY(res)
  -- 战后历史结果（一行史实，限宽省略；卡片已为其下移 22）
  local aftermath = config.useChinese and res.aftermathCN or res.aftermathEN
  if aftermath and aftermath ~= "" then
    love.graphics.setColor(C.textDim)
    love.graphics.printf(clipLine(t("史实：" .. aftermath, "Historically: " .. aftermath), 900),
                         0, cardY - 24, 1060, "center")
  end
  love.graphics.setColor(C.surface)
  love.graphics.rectangle("fill", 230, cardY, 600, cardH)
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("line", 230, cardY, 600, cardH)

  local ly = cardY + 16
  for _, line in ipairs(objLines) do
    love.graphics.setColor(line.color)
    love.graphics.print(line.mark, 250, ly)
    love.graphics.setColor(line.textColor)
    love.graphics.print(line.text, 284, ly)
    love.graphics.setColor(C.textDim)
    love.graphics.printf(line.progress, 690, ly, 120, "right")
    ly = ly + 24
  end

  ly = ly + 6
  love.graphics.setColor(C.surfaceAlt)
  love.graphics.rectangle("fill", 244, ly, 572, 1)
  ly = ly + 10
  for _, line in ipairs(fundLines) do
    love.graphics.setColor(line.color)
    love.graphics.print(line.text, 250, ly)
    ly = ly + 20
  end
  -- 战报行数超出卡片高度上限时截断（长名册 / 激烈战斗不溢出到按钮）
  local cardBottom = cardY + cardH - 8
  local headerDrawn, truncated = false, false
  for _, line in ipairs(rosterLines) do
    if not headerDrawn then
      if ly + 20 > cardBottom then truncated = true; break end
      ly = ly + 4
      love.graphics.setColor(C.textDim)
      love.graphics.print(t("部队战报", "After-action"), 250, ly)
      ly = ly + 20
      headerDrawn = true
    end
    if ly + 20 > cardBottom then truncated = true; break end
    love.graphics.setColor(line.color)
    love.graphics.print(line.text, 250, ly)
    ly = ly + 20
  end
  if truncated then
    love.graphics.setColor(C.textDim)
    love.graphics.print("…", 250, math.min(ly, cardBottom - 14))
  end

  local btnY = resultButtonY(res)
  if res.campaignDone then
    love.graphics.setColor(C.success)
    love.graphics.printf(t("★ 战役全部完成 ★", "★ Campaign complete ★"), 0, btnY - 16, 1060, "center")
  end

  local br = MC.resultButtonRect(res)
  btn(t("返回战役地图", "Back to campaign map"), br.x, br.y, br.w, br.h, C.primary, MC.hover == "back", true)
  love.graphics.setColor(C.textDim)
  if config.touchUI then
    love.graphics.printf(t("点击返回战役地图 · 返回键返回", "Tap to return · Back to return"), 0, math.min(546, btnY + 54), 1060, "center")
  else
    love.graphics.printf(t("回车 / ESC 返回", "Enter / ESC: back"), 0, math.min(546, btnY + 54), 1060, "center")
  end
  love.graphics.pop()
end

function MC.keypressedResult(key)
  if key == "escape" or key == "return" or key == "space" then
    MC.backToMap()
  end
end

function MC.mousepressedResult(mx, my, button)
  if button ~= 1 then return end
  mx, my = toLogical(mx, my)
  local g = game()
  local res = g and g.campaignResult
  if not res then return end
  local br = MC.resultButtonRect(res)
  if hit(br.x, br.y, br.w, br.h, mx, my) then
    Audio.play("click"); MC.backToMap()
  end
end

function MC.mousemovedResult(mx, my)
  mx, my = toLogical(mx, my)
  local g = game()
  local res = g and g.campaignResult
  if not res then setHover(nil); return end
  local br = MC.resultButtonRect(res)
  setHover(hit(br.x, br.y, br.w, br.h, mx, my) and "back" or nil)
end

function MC.backToMap()
  local c = nodesOf()
  if c and Campaign.state and Campaign.state.current then
    for i, sid in ipairs(c.order) do
      if sid == Campaign.state.current then MC.nodeIndex = i; break end
    end
  end
  if c then MC.mapEnsureVisible(#c.order) end
  Audio.play("menuClose")
  config:setState(config.GameState.CAMPAIGN_MAP)
end

-- ===== 战斗内退出（游戏菜单共用入口） =====

-- 放弃当前战斗：结束战斗态（不记录进度、不消耗军费），回到战役地图
function MC.abandonBattle()
  local g = game()
  if g and g.campaign then
    g.campaignResult = nil
    Scenario.finish(g)
    g.objectives = nil
    g.winner = nil
    g.state = nil
    g.hoverPreview = nil
    g.confirmDialog = nil
    g:clearKeyboardCursor()
  end
  Audio.play("menuClose")
  config:setState(config.GameState.CAMPAIGN_MAP)
end

-- 战役战斗中返回主菜单（先结束战斗态；进度以存档为准）
function MC.quitBattleToMenu()
  local g = game()
  if g and g.campaign then
    Scenario.finish(g)
    g.objectives = nil
  end
end

return MC