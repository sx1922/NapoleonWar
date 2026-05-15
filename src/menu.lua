-- src/menu.lua
local config = require("src.config")
local UI = require("src.ui")   -- 用于游戏菜单中绘制底层画面
local Menu = {}

Menu.selection = 1
Menu.modList = {}
Menu.selectedMod = nil

-- 主菜单选项
local mainOptions = nil
local function getMainOptions()
    if not mainOptions then
        mainOptions = config.useChinese and
            {"本地热座", "在线多人（未开放）", "模组管理", "设置", "退出"} or
            {"Local Hotseat", "Online Multiplayer (WIP)", "Mod Manager", "Settings", "Quit"}
    end
    return mainOptions
end

-- 游戏菜单选项
local gameMenuOptions = nil
local function getGameMenuOptions()
    if not gameMenuOptions then
        gameMenuOptions = config.useChinese and
            {"继续游戏", "设置", "返回主菜单"} or
            {"Continue", "Settings", "Main Menu"}
    end
    return gameMenuOptions
end

function Menu.init()
    Menu.selection = 1
    Menu.selectedMod = nil
    Menu.modList = {}
    local function scanDir(dir)
        local items = love.filesystem.getDirectoryItems(dir) or {}
        for _, file in ipairs(items) do
            if file:match("%.lua$") then
                table.insert(Menu.modList, dir .. "/" .. file)
            end
        end
    end
    scanDir("mods")
    scanDir("dlc")
    mainOptions = nil
    gameMenuOptions = nil
end

-- ================= 主菜单 =================
function Menu.drawMain()
    love.graphics.clear(0.1, 0.1, 0.3)
    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("Napoleon War", 0, 80, config.WINDOW_W, "center")

    local options = getMainOptions()
    for i, text in ipairs(options) do
        local y = 200 + (i-1) * 50
        if i == Menu.selection then
            love.graphics.setColor(1, 1, 0)
        else
            love.graphics.setColor(1, 1, 1)
        end
        love.graphics.printf(text, 0, y, config.WINDOW_W, "center")
    end
end

-- ================= 设置菜单 =================
function Menu.drawSettings()
    love.graphics.clear(0.1, 0.2, 0.1)
    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("Settings", 0, 80, config.WINDOW_W, "center")
    local langText = config.useChinese and "当前语言: 中文" or "Current Language: English"
    love.graphics.print(langText, 200, 200)
    love.graphics.print("点击此处切换语言 / Click to switch language", 200, 240)
    love.graphics.printf("按 ESC 返回 / Press ESC to return", 0, 350, config.WINDOW_W, "center")
end

-- ================= 模组菜单 =================
function Menu.drawModMenu()
    love.graphics.clear(0.2, 0.1, 0.2)
    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("Mod Manager", 0, 80, config.WINDOW_W, "center")
    if #Menu.modList == 0 then
        love.graphics.printf("没有安装模组 / No mods installed", 0, 200, config.WINDOW_W, "center")
    else
        for i, file in ipairs(Menu.modList) do
            local y = 160 + i * 30
            if i == Menu.selection then
                love.graphics.setColor(1, 1, 0)
            else
                love.graphics.setColor(1, 1, 1)
            end
            love.graphics.print(file, 200, y)
        end
    end
    love.graphics.printf("按 ESC 返回 / Press ESC to return", 0, 400, config.WINDOW_W, "center")
end

-- ================= 游戏内菜单 =================
function Menu.drawGameMenu()
    -- 先绘制底层游戏画面
    local game = _G.game
    if game and game.map then
        UI.draw(game)
    end
    -- 半透明遮罩
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", 0, 0, config.WINDOW_W, config.WINDOW_H)
    -- 选项
    love.graphics.setFont(config.mainFont)
    local options = getGameMenuOptions()
    for i, text in ipairs(options) do
        local y = 250 + (i-1) * 50
        if i == Menu.selection then
            love.graphics.setColor(1, 1, 0)
        else
            love.graphics.setColor(1, 1, 1)
        end
        love.graphics.printf(text, 0, y, config.WINDOW_W, "center")
    end
end

-- ================= 键盘处理 =================
function Menu.keypressedMain(key)
    if key == "up" then
        Menu.selection = Menu.selection - 1
        if Menu.selection < 1 then Menu.selection = #getMainOptions() end
    elseif key == "down" then
        Menu.selection = Menu.selection + 1
        if Menu.selection > #getMainOptions() then Menu.selection = 1 end
    elseif key == "return" or key == "space" then
        if Menu.selection == 1 then
            local g = _G.game
            if g then g:initGame() end
            config:startGame()
        elseif Menu.selection == 2 then
            -- 预留
        elseif Menu.selection == 3 then
            config:setState(config.GameState.MOD_MENU)
            Menu.selection = 1
        elseif Menu.selection == 4 then
            config.previousState = config.GameState.MENU   -- 记录来源
            config:setState(config.GameState.SETTINGS)
        elseif Menu.selection == 5 then
            love.event.quit()
        end
    end
end

function Menu.keypressedSettings(key)
    if key == "escape" then
        config:setState(config.previousState)   -- 返回进入前的状态（主菜单或游戏菜单）
        Menu.selection = 1
    end
end

function Menu.keypressedModMenu(key)
    if key == "escape" then
        config:setState(config.GameState.MENU)
        Menu.selection = 1
    elseif key == "up" then
        if #Menu.modList > 0 then
            Menu.selection = Menu.selection - 1
            if Menu.selection < 1 then Menu.selection = #Menu.modList end
        end
    elseif key == "down" then
        if #Menu.modList > 0 then
            Menu.selection = Menu.selection + 1
            if Menu.selection > #Menu.modList then Menu.selection = 1 end
        end
    end
end

function Menu.keypressedGameMenu(key)
    local options = getGameMenuOptions()
    if key == "up" then
        Menu.selection = Menu.selection - 1
        if Menu.selection < 1 then Menu.selection = #options end
    elseif key == "down" then
        Menu.selection = Menu.selection + 1
        if Menu.selection > #options then Menu.selection = 1 end
    elseif key == "return" or key == "space" then
        if Menu.selection == 1 then
            -- 继续游戏：恢复到原来的游戏状态
            local game = _G.game
            if game then
                config:setState(game.state)
            end
        elseif Menu.selection == 2 then
            -- 设置
            config.previousState = config.GameState.GAME_MENU   -- 记录来源，以便设置中按 ESC 返回游戏菜单
            config:setState(config.GameState.SETTINGS)
            Menu.selection = 1
        elseif Menu.selection == 3 then
            -- 返回主菜单
            local game = _G.game
            if game then game.winner = nil; game.state = nil end
            config:setState(config.GameState.MENU)
            Menu.init()
        end
    elseif key == "escape" then
        -- ESC 等同于继续游戏
        local game = _G.game
        if game then config:setState(game.state) end
    end
end

-- ================= 鼠标处理 =================
function Menu.mousepressedMain(mx, my, button)
    if button ~= 1 then return end
    local options = getMainOptions()
    local font = config.mainFont
    local startY = 200
    local itemHeight = 50
    for i, text in ipairs(options) do
        local y = startY + (i-1) * itemHeight
        local textWidth = font:getWidth(text)
        local left = (config.WINDOW_W - textWidth) / 2
        local right = left + textWidth
        if my >= y and my <= y + itemHeight and mx >= left and mx <= right then
            Menu.selection = i
            Menu.keypressedMain("return")
            return
        end
    end
end

function Menu.mousepressedSettings(mx, my, button)
    if button ~= 1 then return end
    if mx >= 200 and mx <= 500 and my >= 200 and my <= 280 then
        config.useChinese = not config.useChinese
        love.graphics.setFont(config.mainFont)
        mainOptions = nil
        gameMenuOptions = nil
    end
end

function Menu.mousepressedModMenu(mx, my, button)
    -- 暂用键盘
end

function Menu.mousepressedGameMenu(mx, my, button)
    if button ~= 1 then return end
    local options = getGameMenuOptions()
    local font = config.mainFont
    local startY = 250
    local itemHeight = 50
    for i, text in ipairs(options) do
        local y = startY + (i-1) * itemHeight
        local textWidth = font:getWidth(text)
        local left = (config.WINDOW_W - textWidth) / 2
        local right = left + textWidth
        if my >= y and my <= y + itemHeight and mx >= left and mx <= right then
            Menu.selection = i
            Menu.keypressedGameMenu("return")
            return
        end
    end
end

return Menu