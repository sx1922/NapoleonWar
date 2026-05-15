-- main.lua : Napoleon War 主入口
love.filesystem.setIdentity("NapoleonWar")
package.path = package.path .. ";src/?.lua;mods/?.lua;dlc/?.lua"

local config = require("src.config")
local modloader = require("src.modloader")
local game = require("src.game")

_G.game = game

function love.load()
    config:init()
    modloader:loadAll()
    game:start()
end

function love.update(dt) end

function love.draw()
    game:draw()
end

function love.mousepressed(x, y, button)
    game:mousepressed(x, y, button)
end

function love.keypressed(key)
    game:keypressed(key)
end