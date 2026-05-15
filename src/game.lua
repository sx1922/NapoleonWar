-- src/game.lua
local config = require("src.config")
local Map = require("src.map")
local Unit = require("src.unit")
local UnitDefs = require("src.unitdefs")
local Combat = require("src.combat")
local Move = require("src.move")
local UI = require("src.ui")
local Input = require("src.input")
local Menu = require("src.menu")

local Game = {}

Game.state = nil
Game.currentPlayer = 1
Game.turnPhase = config.TurnPhase.MOVE
Game.funds = {0, 0}
Game.units = {}
Game.selectedUnit = nil
Game.selectedDef = nil
Game.map = nil
Game.logText = ""
Game.movableTiles = {}
Game.moveCosts = {}
Game.winner = nil

function Game:start()
    Menu.init()
end

function Game:initGame()
    if config.gameScale == "small" then config.startFunds = 300
    elseif config.gameScale == "medium" then config.startFunds = 800
    else config.startFunds = 1500 end
    self.funds = {config.startFunds, config.startFunds}
    self.units = {}
    self.selectedUnit = nil
    self.selectedDef = nil
    self.map = Map.generate()
    self.state = config.GameState.BUY_P1
    self.currentPlayer = 1
    self.turnPhase = config.TurnPhase.MOVE
    self.logText = config.useChinese and "玩家1 购买阶段，点击单位并放置在左侧出生区" or "Player 1 Buy Phase, click unit then place on left zone"
    self.winner = nil
    config:setState(config.GameState.BUY_P1)
end

function Game:getUnitAt(x, y)
    for _, u in ipairs(self.units) do
        if u.x == x and u.y == y then return u end
    end
    return nil
end

function Game:buyUnit(defKey, x, y)
    local def = UnitDefs[defKey]
    if not def then return false end
    if self.funds[self.currentPlayer] < def.cost then return false end
    if not Map.isStartZone(x, y, self.currentPlayer) then return false end
    if self:getUnitAt(x, y) then return false end
    if Map.getTerrain(self.map, x, y) == 2 and def.class ~= "infantry" then return false end
    self.funds[self.currentPlayer] = self.funds[self.currentPlayer] - def.cost
    local u = Unit.new(def, self.currentPlayer, x, y)
    u.map = self.map
    if Map.getTerrain(self.map, x, y) == 2 then u.isInBuilding = true end
    table.insert(self.units, u)
    self.logText = string.format("P%d bought %s", self.currentPlayer, config.useChinese and def.nameCN or def.nameEN)
    return true
end

function Game:switchPlayer()
    self.currentPlayer = self.currentPlayer == 1 and 2 or 1
    self.selectedUnit = nil
    self.movableTiles = {}
    self.moveCosts = {}
    self.turnPhase = config.TurnPhase.MOVE
    for _, u in ipairs(self.units) do
        if u.owner == self.currentPlayer then u:resetRound() end
    end
    self.logText = string.format("Player %d turn, Move phase", self.currentPlayer)
end

function Game:checkVictory()
    local p1, p2 = false, false
    for _, u in ipairs(self.units) do
        if u.owner == 1 then p1 = true
        elseif u.owner == 2 then p2 = true end
    end
    if not p1 then return 2
    elseif not p2 then return 1 end
    return nil
end

function Game:draw()
    local state = config.currentState
    if state == config.GameState.MENU then
        Menu.drawMain()
    elseif state == config.GameState.SETTINGS then
        Menu.drawSettings()
    elseif state == config.GameState.MOD_MENU then
        Menu.drawModMenu()
    elseif state == config.GameState.GAME_MENU then
        Menu.drawGameMenu()
    elseif state == config.GameState.BUY_P1 or state == config.GameState.BUY_P2 or
           state == config.GameState.TURN or state == config.GameState.GAMEOVER then
        UI.draw(self)
    end
end

function Game:mousepressed(mx, my, button)
    local state = config.currentState
    if state == config.GameState.MENU then
        Menu.mousepressedMain(mx, my, button)
    elseif state == config.GameState.SETTINGS then
        Menu.mousepressedSettings(mx, my, button)
    elseif state == config.GameState.MOD_MENU then
        Menu.mousepressedModMenu(mx, my, button)
    elseif state == config.GameState.GAME_MENU then
        Menu.mousepressedGameMenu(mx, my, button)
    else
        Input.mousepressed(self, mx, my, button)
    end
end

function Game:keypressed(key)
    local state = config.currentState
    if state == config.GameState.MENU then
        Menu.keypressedMain(key)
    elseif state == config.GameState.SETTINGS then
        Menu.keypressedSettings(key)
    elseif state == config.GameState.MOD_MENU then
        Menu.keypressedModMenu(key)
    elseif state == config.GameState.GAME_MENU then
        Menu.keypressedGameMenu(key)
    else
        -- 游戏进行中，按 ESC 弹出游戏菜单
        if key == "escape" then
            Menu.selection = 1
            config:setState(config.GameState.GAME_MENU)
        else
            Input.keypressed(self, key)
        end
    end
end

return Game