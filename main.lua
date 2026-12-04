-- main.lua : 主入口，负责初始化和主循环
love.filesystem.setIdentity("NapoleonWar")
package.path = package.path .. ";src/?.lua;mods/?.lua;dlc/?.lua"

local config = require("src.config")
local modloader = require("src.modloader")
local network = require("src.network")
_G.network = network
local UI = require("src.ui")
local game = require("src.game")
local Splash = require("src.splash")
_G.game = game

function love.load()
    config:init()
    -- 移动端：进入系统全屏（横屏方向由打包配置决定）
    if config.isMobile then
        pcall(love.window.setFullscreen, true, "desktop")
        config:updateScale()
    end
    modloader:loadAll()
    UI.preloadImages()   -- 预加载贴图
    game:start()
    -- 开屏动画（图标 + 开发者署名）；点击 / 按键跳过，结束后进入主菜单
    Splash.init()
    config:setState(config.GameState.SPLASH)
end

function love.update(dt)
    game:update(dt)
end

function love.draw()
    game:draw()
end

-- 窗口大小变化时重新计算 UI 缩放（旋转 / 全屏切换同样到达这里）
function love.resize(w, h)
    config:updateScale()
    game:clearTouchState()   -- 尺寸变化后清理触屏手势残留（旧触点/待定点按不穿越到新布局）
end

-- 原始屏幕坐标 → 去居中偏移（下游统一除以 SCALE 得到逻辑坐标）
local function toVirtual(x, y)
    return x - (config.OFFSET_X or 0), y - (config.OFFSET_Y or 0)
end

-- 鼠标事件（移动端由触摸自动映射为鼠标事件）
function love.mousepressed(x, y, button)
    if config:isPortrait() then return end
    local vx, vy = toVirtual(x, y)
    game:mousepressed(vx, vy, button)
end

function love.mousemoved(x, y, dx, dy)
    if config:isPortrait() then return end
    local vx, vy = toVirtual(x, y)
    game:mousemoved(vx, vy, dx, dy)
end

-- 鼠标松手（触屏点按的延迟结算入口；桌面端为空操作）
function love.mousereleased(x, y, button)
    if config:isPortrait() then return end
    local vx, vy = toVirtual(x, y)
    game:mousereleased(vx, vy, button)
end

-- 触摸事件（Phase 3：双指捏合缩放 / 双指拖动平移；单指点按走上面的鼠标映射链）
function love.touchpressed(id, x, y, dx, dy, pressure)
    if config:isPortrait() then return end
    local vx, vy = toVirtual(x, y)
    game:touchpressed(id, vx, vy)
end

function love.touchmoved(id, x, y, dx, dy, pressure)
    if config:isPortrait() then return end
    local vx, vy = toVirtual(x, y)
    game:touchmoved(id, vx, vy)
end

function love.touchreleased(id, x, y, dx, dy, pressure)
    if config:isPortrait() then return end
    local vx, vy = toVirtual(x, y)
    game:touchreleased(id, vx, vy)
end

function love.keypressed(key)
    if config:isPortrait() then return end
    game:keypressed(key)
end

function love.textinput(t)
    if config:isPortrait() then return end
    game:textinput(t)
end

function love.wheelmoved(x, y)
    game:wheelmoved(x, y)
end