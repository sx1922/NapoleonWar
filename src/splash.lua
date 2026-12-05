-- src/splash.lua : 开屏动画（游戏图标 + 标题 + 开发者署名）
-- 约 2.5 秒淡入淡出，点击 / 按键可跳过（前 0.35 秒忽略，避免误触）；
-- 只读 config 与 assets，不改动战斗 / 战役任何逻辑
local config = require("src.config")

local Splash = {}

Splash.DURATION = 2.5          -- 总时长（秒）；可在 config.SPLASH_DURATION 覆盖
Splash.SKIP_GRACE = 0.35       -- 跳过保护期（秒）
Splash.FADE = 0.45             -- 结尾淡出时长（秒）
Splash.t = 0                   -- 已播放时间
Splash.done = false            -- 已结束（防止重复切状态）
Splash.guardUntil = 0          -- 跳过后的鼠标事件抑制截止时间（避免触摸跳过时穿透到主菜单）
Splash.icon = nil
Splash.iconW, Splash.iconH = 256, 256
Splash.fonts = {}

local FONT_FILES = {
  "SourceHanSansSC-Regular.ttf", "cn.ttf", "msyh.ttf", "simhei.ttf", "NotoSansSC-Regular.ttf",
}

-- 与 config:init 相同的字体候选链；失败回退正文字体（不报错）
local function makeFont(size)
  for _, f in ipairs(FONT_FILES) do
    local ok, font = pcall(love.graphics.newFont, f, size)
    if ok then return font end
  end
  return config.mainFont
end

local function clamp01(v)
  if v < 0 then return 0 end
  if v > 1 then return 1 end
  return v
end

local function easeOutCubic(x)
  local n = 1 - x
  return 1 - n * n * n
end

-- 轻微过冲，让图标"弹出"但不夸张
local function easeOutBack(x)
  local c1, c3 = 1.70158, 2.70158
  local n = x - 1
  return 1 + c3 * n * n * n + c1 * n * n
end

function Splash.init()
  Splash.t = 0
  Splash.done = false
  Splash.guardUntil = 0
  Splash.fonts.title = makeFont(38)
  Splash.fonts.sub = makeFont(18)
  Splash.fonts.dev = makeFont(15)
  Splash.fonts.small = makeFont(12)
  Splash.fonts.emblem = makeFont(64)
  local ok, img = pcall(love.graphics.newImage, "assets/icon.png")
  Splash.icon = ok and img or nil
  if Splash.icon then
    local iw, ih = Splash.icon:getDimensions()
    Splash.iconW, Splash.iconH = iw or 256, ih or 256
  end
end

-- 结束开屏：切到主菜单（菜单已在 game:start 初始化，这里只切状态）
function Splash.finish()
  if Splash.done then return end
  Splash.done = true
  config:setState(config.GameState.MENU)
  local ok, Audio = pcall(require, "src.audio")
  if ok and Audio.play then Audio.play("click") end
end

function Splash.update(dt)
  -- ① 启动首帧 dt 可能包含加载耗时（中文字体图集 / 贴图预载 / 模组扫描），
  --    不限幅会让开屏在慢机上一帧内播完（表现为"根本没看到"）；
  -- ② 窗口未获得焦点时暂停计时（切到后台 / 启动时尚未聚焦都不吃动画）。
  if love.window and love.window.hasFocus and not love.window.hasFocus() then return end
  Splash.t = Splash.t + math.min(dt or 0, 0.1)
  if Splash.t >= (config.SPLASH_DURATION or Splash.DURATION) then Splash.finish() end
end

-- 点击 / 按键跳过（保护期内无效）
function Splash.skip()
  if Splash.done then return end
  if Splash.t < Splash.SKIP_GRACE then return end
  Splash.finish()
  -- 移动端同一次触摸会再合成一个鼠标事件：短暂抑制，避免"跳过开屏"直接点中主菜单
  Splash.guardUntil = (love.timer and love.timer.getTime() or 0) + 0.3
end

function Splash.draw()
  local C = config.Color
  local primary, text, textDim, accent = C.primary, C.text, C.textDim, C.accent
  local W, H = 1060, 560
  local total = config.SPLASH_DURATION or Splash.DURATION
  local t = Splash.t
  local outro = clamp01((t - (total - Splash.FADE)) / Splash.FADE)
  local sceneA = 1 - outro

  love.graphics.clear(0.030, 0.038, 0.048, 1)
  love.graphics.push()
  love.graphics.scale(config.SCALE, config.SCALE)

  local cx, cy = W / 2, 200

  -- 背景光晕：中心金色同心圆 + 缓慢呼吸；再叠少量漂浮尘埃，避免静止呆板
  local glowA = clamp01(t / 0.5) * sceneA
  local pulse = 1 + 0.012 * math.sin(t * 2.4)
  for i = 1, 26 do
    local r = (34 + i * 8.5) * pulse
    love.graphics.setColor(primary[1], primary[2], primary[3], 0.017 * glowA)
    love.graphics.circle("fill", cx, cy + math.sin(t * 0.9) * 2, r, 48)
  end
  for i = 1, 16 do
    local px = 40 + (i * 97) % 980
    local py = 70 + (i * 53) % 420
    local a = 0.045 + 0.035 * math.sin(t * 1.4 + i * 1.7)
    love.graphics.setColor(0.92, 0.84, 0.62, math.max(0, a) * glowA)
    love.graphics.circle("fill", px + math.sin(t * 0.5 + i) * 12,
      py + math.sin(t * 0.4 + i * 0.7) * 8, 1.4, 8)
  end

  -- 图标：淡入 + 轻微过冲缩放 + 缓慢浮动
  local iconA = clamp01((t - 0.05) / 0.40) * sceneA
  local iconT = easeOutBack(clamp01((t - 0.05) / 0.70))
  local baseSize = 150
  local scale = baseSize * (0.84 + 0.16 * iconT) / math.max(Splash.iconW, Splash.iconH)
  local iw, ih = Splash.iconW * scale, Splash.iconH * scale
  local floatY = math.sin(t * 1.15) * 3
  if Splash.icon then
    love.graphics.setColor(1, 1, 1, iconA)
    -- 先按目标尺寸居中，再以 scale 缩放贴图（贴图原始尺寸 256x256）
    love.graphics.draw(Splash.icon, cx - iw / 2, cy - ih / 2 + floatY, 0, scale, scale)
  else
    -- 回退：图标缺失时画金色圆徽 + 字母 N
    love.graphics.setColor(primary[1], primary[2], primary[3], 0.18 * iconA)
    love.graphics.circle("fill", cx, cy + floatY, iw * 0.52, 64)
    love.graphics.setColor(primary[1], primary[2], primary[3], 0.9 * iconA)
    love.graphics.setLineWidth(2)
    love.graphics.circle("line", cx, cy + floatY, iw * 0.52, 64)
    love.graphics.setLineWidth(1)
    love.graphics.setFont(Splash.fonts.emblem)
    love.graphics.setColor(primary[1], primary[2], primary[3], iconA)
    love.graphics.printf("N", 0, cy + floatY - 40, W, "center")
  end

  -- 标题：上浮淡入 + 金色分隔线由中心展开
  local titleT = clamp01((t - 0.50) / 0.50)
  local titleEase = easeOutCubic(titleT)
  local ty = 316 + (1 - titleEase) * 14
  love.graphics.setFont(Splash.fonts.title)
  love.graphics.setColor(primary[1], primary[2], primary[3], titleT * sceneA)
  love.graphics.printf("NAPOLEON WAR", 0, ty, W, "center")

  local ruleT = easeOutCubic(clamp01((t - 0.65) / 0.45))
  local rw = 300 * ruleT
  love.graphics.setColor(primary[1], primary[2], primary[3], 0.55 * ruleT * sceneA)
  love.graphics.rectangle("fill", cx - rw / 2, ty + 50, rw, 1)

  -- 副标题（中文模式显示中文原名）
  local subT = clamp01((t - 0.85) / 0.40)
  love.graphics.setFont(Splash.fonts.sub)
  love.graphics.setColor(text[1], text[2], text[3], 0.82 * subT * sceneA)
  love.graphics.printf(config.useChinese and "拿破仑战争" or "A Napoleonic Tactical Game",
    0, ty + 60, W, "center")

  -- 开发者署名
  local devT = clamp01((t - 1.12) / 0.45)
  love.graphics.setFont(Splash.fonts.dev)
  local label = config.useChinese and "开 发 者" or "DEVELOPED BY"
  love.graphics.setColor(textDim[1], textDim[2], textDim[3], 0.85 * devT * sceneA)
  love.graphics.printf(label, 0, 432, W, "center")
  love.graphics.setColor(accent[1], accent[2], accent[3], devT * sceneA)
  love.graphics.printf(config.DEVELOPER_NAME or "sx1922", 0, 454, W, "center")

  -- 跳过提示（桌面 / 触屏不同措辞）
  local hintT = clamp01((t - 0.90) / 0.40)
  love.graphics.setFont(Splash.fonts.small)
  love.graphics.setColor(0.56, 0.57, 0.55, 0.7 * hintT * sceneA)
  local hint
  if config.touchUI then
    hint = config.useChinese and "轻触屏幕跳过" or "Tap to skip"
  else
    hint = config.useChinese and "点击 / 按键跳过" or "Click or press any key to skip"
  end
  love.graphics.printf(hint, 0, 524, W, "center")

  -- 版本号（右下角，弱化）
  love.graphics.setColor(0.56, 0.57, 0.55, 0.35 * sceneA)
  love.graphics.printf(config.VERSION or "", 0, 540, 1030, "right")

  -- 结尾淡出到主菜单底色（与 clear 同色，平滑无闪白）
  if outro > 0 then
    love.graphics.setColor(0.030, 0.038, 0.048, outro)
    love.graphics.rectangle("fill", 0, 0, W, H)
  end
  love.graphics.pop()
end

return Splash