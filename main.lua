love.filesystem.setIdentity("NapoleonWar")
package.path = package.path .. ";src/?.lua;mods/?.lua;dlc/?.lua"

local config = require("src.config")
local modloader = require("src.modloader")
local game = require("src.game")

function love.load()
    config:init()
    modloader:loadAll()
    game:start()
end

function love.update(dt) end
function love.draw() game:draw() end
function love.mousepressed(x,y,b) game:mousepressed(x,y,b) end
function love.keypressed(key) game:keypressed(key) end