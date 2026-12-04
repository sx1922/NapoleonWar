-- src/config.lua : 全局配置（现代化主题色、状态机、缩放）
local Config = {
    TILE_SIZE = 40,
    MAP_W = 20,
    MAP_H = 14,
    UI_PANEL_WIDTH = 260,
    WINDOW_W = 1060,
    WINDOW_H = 560,

    -- 现代化主题色
    Color = {
        bg          = {0.045, 0.055, 0.065},
        surface     = {0.09, 0.105, 0.115},
        surfaceAlt  = {0.145, 0.155, 0.15},
        card        = {0.115, 0.125, 0.13},
        cardHover   = {0.18, 0.185, 0.17},
        primary     = {0.78, 0.61, 0.30},
        primaryDim  = {0.48, 0.37, 0.19},
        secondary   = {0.31, 0.46, 0.54},
        secondaryDim= {0.2, 0.31, 0.37},
        accent      = {0.88, 0.70, 0.36},
        success     = {0.22, 0.72, 0.32},
        danger      = {0.9, 0.28, 0.22},
        dangerDim   = {0.65, 0.2, 0.16},
        text        = {0.90, 0.87, 0.78},
        textDim     = {0.58, 0.59, 0.56},
        textDark    = {0.08, 0.09, 0.09},
        p1          = {0.3, 0.6, 1.0},
        p1Dim       = {0.2, 0.4, 0.7},
        p2          = {1.0, 0.3, 0.3},
        p2Dim       = {0.7, 0.2, 0.2},
        tileGrass   = {0.22, 0.52, 0.18},
        tileGrassAlt= {0.25, 0.55, 0.2},
        tileWater   = {0.25, 0.45, 0.75},
        tileBuilding= {0.5, 0.32, 0.14},
        tileBuildingAlt={0.55, 0.35, 0.15},
        moveHighlight = {0.2, 0.9, 0.25, 0.3},
        attackRange = {0.95, 0.25, 0.2, 0.2},
        selection   = {0.95, 0.85, 0.15},
        shadow      = {0, 0, 0, 0.35},
    },

    GameState = {
        MENU = 0, BUY_P1 = 1, BUY_P2 = 2, TURN = 3,
        GAMEOVER = 4, SETTINGS = 5, MOD_MENU = 6,
        GAME_MENU = 7, NET_LOBBY = 8, NET_WAIT = 9, NET_PLAY = 10,
        MAP_SELECT = 11, SAVE_MENU = 12,
        CAMPAIGN_MAP = 13, CAMPAIGN_BRIEF = 14, CAMPAIGN_RESULT = 15,
        CAMPAIGN_ROSTER = 16, CAMPAIGN_SELECT = 17,
        SPLASH = 18,                 -- 开屏动画（启动时短暂显示，可跳过）
        CAMPAIGN_INTRO = 19,         -- 战役序章（首次进入某章时的叙述页）
    },
    TurnPhase = { MOVE = 1, ATTACK = 2 },

    gameScale = "small",
    startFunds = 300,
    mapChoice = "classic",       -- 地图标识：内置 key（classic / river_crossing / village / desert / fortress）或 "模组文件:地图key"
    mainFont = nil,
    useChinese = false,
    currentState = nil,
    previousState = nil,
    isBotGame = false,
    isMobile = false,            -- 移动端（Android / iOS，启动时自动检测）
    touchUI = false,             -- 触屏交互模式（移动端自动开启；可在设置文件用 touchui=1/0 覆盖）
    campaignMode = false,        -- 战役对战进行中（运行时标志，不写入设置文件）

    -- 显示 / 性能选项（设置页可调）
    showGrid = true,             -- 显示地图网格
    showMoveRange = true,        -- 显示移动范围高亮
    showAttackRange = true,      -- 显示攻击范围高亮
    showFPS = false,             -- 右上角显示 FPS
    vsync = true,                -- 垂直同步
    aiDelay = 0.5,               -- BOT 每个动作间隔秒数（快 0.25 / 中 0.5 / 慢 1.0）
    animSpeed = 3,               -- 单位移动动画速度（格/秒）
    confirmAttack = true,        -- 攻击前弹出确认框（含伤害/反击预览）

    playerName = "Player",
    netInput = "",
    netSubState = nil,
    NetState = { CREATE = 1, JOIN = 2, NAME_INPUT = 3 },
    localIP = "获取中...",

    VERSION = "v1.9.0",
    DEVELOPER_NAME = "sx1922",   -- 开屏动画中的开发者署名（改这一处即可）
    SPLASH_DURATION = 2.5,       -- 开屏总时长（秒）；点击 / 按键可提前跳过
    SCALE = 1.0,
    mapScale = 1.0,
    mapOffsetX = 0,
    mapOffsetY = 0,

    -- 战场相机（Phase 3：触屏缩放 / 平移；大地图桌面/触屏均启用）
    -- 单一来源：绘制端（ui.lua 的地图块）与命中端（screenToMap/screenToTile）共用同一变换，
    -- 避免"绘制一套、命中共一套"导致的坐标漂移（本项目历史教训）
    camZoom = 1.0,               -- 缩放倍数；默认取 zoomFit()（整图适配；小地图恒为 1）
    camX = 400, camY = 280,      -- 视口中心对应的地图空间坐标（像素）
    CAM_ZOOM_MAX = 3.0,          -- 缩放上限（绝对倍数；大地图可放大查看局部）
    CAM_VIEW_W = 800,            -- 地图视口（逻辑坐标）——右侧面板自 800 起，不参与缩放
    CAM_VIEW_H = 560,
}

function Config:setState(state)
  self.currentState = state
end

-- ========== 设置存档（settings.txt，保存在存档目录） ==========

function Config:saveSettings()
  local lines = {
    "language=" .. (self.useChinese and "zh" or "en"),
    "scale=" .. tostring(self.gameScale),
    "grid=" .. (self.showGrid and "1" or "0"),
    "moverange=" .. (self.showMoveRange and "1" or "0"),
    "attackrange=" .. (self.showAttackRange and "1" or "0"),
    "fps=" .. (self.showFPS and "1" or "0"),
    "vsync=" .. (self.vsync and "1" or "0"),
    "ai=" .. tostring(self.aiDelay),
    "animspeed=" .. tostring(self.animSpeed),
    "confirmattack=" .. (self.confirmAttack and "1" or "0"),
    "touchui=" .. (self.touchUI and "1" or "0"),
  }
  return pcall(love.filesystem.write, "settings.txt", table.concat(lines, "\n"))
end

function Config:loadSettings()
  local ok, data = pcall(love.filesystem.read, "settings.txt")
  if ok and data then
    for line in data:gmatch("[^\n]+") do
      local k, v = line:match("^(.-)=(.*)$")
      if k == "language" and v == "zh" then self.useChinese = true
      elseif k == "language" and v == "en" then self.useChinese = false
      elseif k == "scale" and (v == "small" or v == "medium" or v == "large") then self.gameScale = v
      elseif k == "grid" then self.showGrid = v == "1"
      elseif k == "moverange" then self.showMoveRange = v == "1"
      elseif k == "attackrange" then self.showAttackRange = v == "1"
      elseif k == "fps" then self.showFPS = v == "1"
      elseif k == "vsync" then self.vsync = v == "1"
      elseif k == "ai" and (v == "0.25" or v == "0.5" or v == "1") then self.aiDelay = tonumber(v)
      elseif k == "animspeed" then
        local n = tonumber(v)
        if n and n >= 1 and n <= 10 then self.animSpeed = n end
      elseif k == "confirmattack" then
        self.confirmAttack = v == "1"
      elseif k == "touchui" then
        self.touchUI = v == "1"
      end
    end
  end
end

function Config:setGameScale(s)
  self.gameScale = s
  self:saveSettings()
end

function Config:setLanguage(zh)
  self.useChinese = zh
  self:saveSettings()
end

-- 设置页通用开关（保存并持久化）
function Config:setToggle(key, on)
  self[key] = on
  self:saveSettings()
end

-- 切换垂直同步（需要重建窗口）
function Config:setVsync(on)
  self.vsync = on
  local w, h = love.graphics.getDimensions()
  pcall(love.window.setMode, w, h, {
    resizable = true,
    minwidth = 800,
    minheight = 450,
    usedpiscale = true,
    vsync = on,
  })
  self:updateScale()
  self:saveSettings()
end

function Config:startGame()
  self:setState(self.GameState.BUY_P1)
end

function Config:init()
    self:refreshPlatform()
    if not self.isMobile then
        -- 桌面端固定基准窗口；移动端由系统全屏接管（main.lua 里 setFullscreen）
        love.window.setMode(self.WINDOW_W, self.WINDOW_H, {
            resizable = true,
            minwidth = 800,
            minheight = 450,
            usedpiscale = true,
        })
    end
    love.window.setTitle("Napoleon War")

    local ok, font = pcall(love.graphics.newFont, "SourceHanSansSC-Regular.ttf", 14)
    if not ok then
        for _, f in ipairs({"cn.ttf","msyh.ttf","simhei.ttf","NotoSansSC-Regular.ttf"}) do
            ok, font = pcall(love.graphics.newFont, f, 14)
            if ok then break end
        end
    end
    if ok then
        self.mainFont = font
        self.useChinese = true
    else
        self.mainFont = love.graphics.getFont()
        self.useChinese = false
    end
    love.graphics.setFont(self.mainFont)

    self.localIP = "127.0.0.1"
    local s = require("socket")
    local ok, sock = pcall(s.udp)
    if ok then
        pcall(function()
            sock:setpeername("8.8.8.8", 80)
            local ip, _ = sock:getsockname()
            if ip then self.localIP = ip end
        end)
        sock:close()
    end

    self:updateScale()
    self:loadSettings()
    self.currentState = self.GameState.MENU
end

-- 平台检测：移动端自动启用触屏交互模式（设置文件可用 touchui=0/1 手动覆盖）
function Config:refreshPlatform()
    local ok, osName = pcall(function() return love.system.getOS() end)
    self.isMobile = ok and (osName == "Android" or osName == "iOS") or false
    if self.isMobile then
        self.touchUI = true
        -- 移动端性能与电量默认值（Phase 3b）：关闭 FPS 显示、保持垂直同步；
        -- loadSettings 随后执行，用户在设置页的选择仍可覆盖
        self.showFPS = false
        self.vsync = true
    end
end

-- 竖屏检测：移动端要求横屏游玩（竖屏时显示提示并屏蔽输入）
function Config:isPortrait()
    if not self.isMobile then return false end
    local w, h = love.graphics.getDimensions()
    return w < h
end

function Config:updateScale()
    local w, h = love.graphics.getDimensions()
    -- 移动端安全区（刘海 / 手势条）：以安全区为可用区域计算缩放与居中偏移，
    -- 保证右侧面板与触屏按钮不会被挖孔或系统手势条遮挡（桌面端与不支持时退化为全窗口）
    local ax, ay, aw, ah = 0, 0, w, h
    if self.isMobile and love.window and love.window.getSafeArea then
        local ok, sx, sy, sw, sh = pcall(love.window.getSafeArea)
        if ok and sw and sh and sw > 0 and sh > 0 then
            ax, ay, aw, ah = sx, sy, sw, sh
        end
    end
    self.SCALE = math.min(aw / 1060, ah / 560)
    -- 画布居中偏移：窗口宽高比与设计基准(1060x560)不一致时，将逻辑画布整体居中
    -- （绘制端在 Game:draw 顶层 translate；输入端在 main.lua 反向扣除）
    self.OFFSET_X = ax + math.floor((aw - 1060 * self.SCALE) / 2)
    self.OFFSET_Y = ay + math.floor((ah - 560 * self.SCALE) / 2)
    self.WINDOW_W = w
    self.WINDOW_H = h
end

-- ========== 战场相机（Phase 3：触屏缩放 / 平移） ==========
-- 变换约定：地图空间坐标 ——（以视口中心为锚）——> 逻辑屏幕坐标
--   screen = (map - cam) * zoom + 视口中心
-- 恒等条件：zoom = zoomFit() 且 cam = 内容中心（标准 20×14 图即 zoom=1，桌面端行为不变）
-- 绘制端在 ui.lua 用同一组参数做 translate/scale；命中端用 screenToMap 反变换，
-- 二者共用本模块的状态与公式，杜绝两处手算漂移。

function Config:cameraActive()
    -- 触屏恒启用；桌面端仅当地图超出视口（大地图）时启用，小地图维持零变化的恒等绘制
    if self.touchUI then return true end
    local _, _, w, h = self:mapContentRect()
    return w > self.CAM_VIEW_W or h > self.CAM_VIEW_H
end

-- 地图内容矩形（像素）：画布居中后的地图外框
function Config:mapContentRect()
    local x0 = self.mapOffsetX or 0
    local y0 = self.mapOffsetY or 0
    return x0, y0, (self.MAP_W or 20) * self.TILE_SIZE, (self.MAP_H or 14) * self.TILE_SIZE
end

-- 适配缩放：整张地图完整落入视口所需的最大缩放（≤1；小地图/标准图恒为 1）
function Config:zoomFit()
    local _, _, w, h = self:mapContentRect()
    return math.min(1.0, self.CAM_VIEW_W / w, self.CAM_VIEW_H / h)
end

-- 相机是否处于默认（适配缩放、已居中）
function Config:cameraAtDefault()
    local x0, y0, w, h = self:mapContentRect()
    return math.abs((self.camZoom or 1) - self:zoomFit()) < 1e-6
        and math.abs(self.camX - (x0 + w / 2)) < 0.5
        and math.abs(self.camY - (y0 + h / 2)) < 0.5
end

-- 复位：缩放取整图适配、居中到地图内容
function Config:resetCamera()
    self.camZoom = self:zoomFit()
    local x0, y0, w, h = self:mapContentRect()
    self.camX = x0 + w / 2
    self.camY = y0 + h / 2
    self:clampCamera()
end

-- 夹取：视野不越出地图内容；内容小于视野时强制居中
function Config:clampCamera()
    local minZ = self:zoomFit()
    local z = math.max(minZ, math.min(self.CAM_ZOOM_MAX, self.camZoom or 1))
    self.camZoom = z
    local halfW = self.CAM_VIEW_W / (2 * z)
    local halfH = self.CAM_VIEW_H / (2 * z)
    local x0, y0, w, h = self:mapContentRect()
    if w >= halfW * 2 then
        self.camX = math.max(x0 + halfW, math.min(x0 + w - halfW, self.camX))
    else
        self.camX = x0 + w / 2
    end
    if h >= halfH * 2 then
        self.camY = math.max(y0 + halfH, math.min(y0 + h - halfH, self.camY))
    else
        self.camY = y0 + h / 2
    end
end

-- 逻辑屏幕坐标 → 地图空间坐标（相机逆变换）
function Config:screenToMap(px, py)
    local z = self.camZoom or 1
    return self.camX + (px - self.CAM_VIEW_W / 2) / z,
           self.camY + (py - self.CAM_VIEW_H / 2) / z
end

-- 地图空间坐标 → 逻辑屏幕坐标（相机正变换）
function Config:mapToScreen(mx, my)
    local z = self.camZoom or 1
    return (mx - self.camX) * z + self.CAM_VIEW_W / 2,
           (my - self.camY) * z + self.CAM_VIEW_H / 2
end

-- 以逻辑屏幕点 (px,py) 为锚缩放：该点下方的地图内容保持不动（触屏捏合 / 滚轮）
function Config:zoomAround(px, py, factor)
    local old = self.camZoom or 1
    local z = math.max(self:zoomFit(), math.min(self.CAM_ZOOM_MAX, old * (factor or 1)))
    if math.abs(z - old) < 1e-6 then return false end
    local mx, my = self:screenToMap(px, py)
    self.camZoom = z
    self.camX = mx - (px - self.CAM_VIEW_W / 2) / z
    self.camY = my - (py - self.CAM_VIEW_H / 2) / z
    self:clampCamera()
    return true
end

-- 平移：dx/dy 为逻辑屏幕像素位移（手指拖动方向，内容跟随手指）
function Config:panBy(dx, dy)
    local z = self.camZoom or 1
    self.camX = self.camX - (dx or 0) / z
    self.camY = self.camY - (dy or 0) / z
    self:clampCamera()
end

-- 保证地图点 (mx,my) 落在视口内（键盘光标跟随；默认缩放时不动）
-- dx/dy 为"手指拖动量"：需要把内容右移时手指右拖（与 panBy 同向）
function Config:ensureVisible(mx, my, margin)
    if not self:cameraActive() or (self.camZoom or 1) <= self:zoomFit() + 1e-4 then return false end
    margin = margin or 28
    local sx, sy = self:mapToScreen(mx, my)
    local dx, dy = 0, 0
    if sx < margin then dx = margin - sx
    elseif sx > self.CAM_VIEW_W - margin then dx = (self.CAM_VIEW_W - margin) - sx end
    if sy < margin then dy = margin - sy
    elseif sy > self.CAM_VIEW_H - margin then dy = (self.CAM_VIEW_H - margin) - sy end
    if dx ~= 0 or dy ~= 0 then
        self:panBy(dx, dy)
        return true
    end
    return false
end

return Config
