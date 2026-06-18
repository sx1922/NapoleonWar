-- main.lua : 主入口，负责初始化和主循环，其他模块通过 require 引入
love.filesystem.setIdentity("NapoleonWar")
package.path = package.path .. ";src/?.lua;mods/?.lua;dlc/?.lua"

local config = require("src.config")
local modloader = require("src.modloader")
local network = require("src.network")
_G.network = network
local game = require("src.game")
_G.game = game

function love.load()
    config:init()
    modloader:loadAll()
    game:start()
end

function love.update(dt)
    game:update(dt)
end

function love.draw()
    game:draw()
end

-- 窗口大小变化时重新计算 UI 缩放
function love.resize(w, h)
    config:updateScale()
end

-- 鼠标事件：只处理左键，不再处理右键拖拽
function love.mousepressed(x, y, button)
    game:mousepressed(x, y, button)
end

-- 移除 mousemoved / mousereleased / wheelmoved

function love.keypressed(key)
    game:keypressed(key)
end

function love.textinput(t)
    game:textinput(t)
end