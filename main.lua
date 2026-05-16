-- main.lua : 主入口，加载顺序确保 network 先于 menu 被设置
love.filesystem.setIdentity("NapoleonWar")
package.path = package.path .. ";src/?.lua;mods/?.lua;dlc/?.lua"

local config = require("src.config")
local modloader = require("src.modloader")

-- 提前加载网络模块并设为全局，防止 menu.lua 中引用为 nil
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

function love.mousepressed(x, y, button)
    game:mousepressed(x, y, button)
end

function love.keypressed(key)
    game:keypressed(key)
end

function love.textinput(t)
    game:textinput(t)
end