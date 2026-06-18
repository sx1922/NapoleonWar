-- src/menu.lua : 菜单系统（已适配窗口缩放、IP空白输入、连接失败弹窗、复制错误代码）
local config = require("src.config")
local UI = require("src.ui")
local network = _G.network
local Menu = {}

Menu.selection = 1
Menu.modList = {}
Menu.selectedMod = nil

-- 联机大厅输入相关
Menu.inputTarget = "ip"       -- 当前编辑目标: "name" 或 "ip"
Menu.nameInput = ""
Menu.ipInput = ""             -- 默认空白，不再预设 IP
Menu.errorMsg = nil           -- 联机错误消息（用于弹窗）

-- UTF-8 安全删除最后一个字符
local function utf8RemoveLastChar(str)
    if #str == 0 then return str end
    local i = #str
    while i > 0 do
        local b = str:byte(i)
        if b < 0x80 or b >= 0xC0 then break end
        i = i - 1
    end
    return str:sub(1, i - 1)
end

-- 主菜单选项
local mainOptions = nil
local function getMainOptions()
    if not mainOptions then
        mainOptions = config.useChinese and
            {"本地热座", "BOT模式", "多人联机", "模组管理", "设置", "退出"} or
            {"Local Hotseat", "Bot Game", "Multiplayer", "Mod Manager", "Settings", "Quit"}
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
    if _G.LoadedMods then
        for _, mod in ipairs(_G.LoadedMods) do
            table.insert(Menu.modList, mod.name or mod.path or "unknown")
        end
    end
    mainOptions = nil
    gameMenuOptions = nil
    Menu.nameInput = config.playerName or "Player"
    Menu.ipInput = ""
    Menu.inputTarget = "ip"
    Menu.errorMsg = nil
end

---------------------------------------------------------------
-- 所有绘制函数的最外层都应用全局 SCALE 缩放
---------------------------------------------------------------

-- ================= 主菜单 =================
function Menu.drawMain()
    love.graphics.clear(0.1, 0.1, 0.3)
    love.graphics.push()
    love.graphics.scale(config.SCALE, config.SCALE)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("Napoleon War", 0, 80, 1060, "center")   -- 设计宽度 1060
    local options = getMainOptions()
    for i, text in ipairs(options) do
        local y = 200 + (i-1) * 50
        if i == Menu.selection then
            love.graphics.setColor(1, 1, 0)
        else
            love.graphics.setColor(1, 1, 1)
        end
        love.graphics.printf(text, 0, y, 1060, "center")
    end

    -- 右下角版本号（设计坐标 1000, 540）
    love.graphics.setColor(1, 1, 1, 0.6)
    love.graphics.print(config.VERSION, 1000, 540)

    love.graphics.pop()
end

-- ================= 设置菜单 =================
function Menu.drawSettings()
    love.graphics.clear(0.1, 0.2, 0.1)
    love.graphics.push()
    love.graphics.scale(config.SCALE, config.SCALE)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("Settings", 0, 80, 1060, "center")
    local langText = config.useChinese and "当前语言: 中文" or "Current Language: English"
    love.graphics.print(langText, 200, 200)
    love.graphics.print("点击此处切换语言 / Click to switch language", 200, 240)
    love.graphics.printf("按 ESC 返回 / Press ESC to return", 0, 350, 1060, "center")

    love.graphics.pop()
end

-- ================= 模组菜单 =================
function Menu.drawModMenu()
    love.graphics.clear(0.2, 0.1, 0.2)
    love.graphics.push()
    love.graphics.scale(config.SCALE, config.SCALE)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("Mod Manager", 0, 80, 1060, "center")
    love.graphics.setColor(0.8, 0.8, 0.8)
    local saveDir = love.filesystem.getSaveDirectory()
    love.graphics.print("模组文件夹：" .. saveDir .. "/mods", 50, 120)
    love.graphics.print(saveDir .. "/dlc", 50, 140)
    love.graphics.setColor(1, 1, 1)
    if #Menu.modList == 0 then
        love.graphics.printf("没有安装模组 / No mods installed", 0, 200, 1060, "center")
    else
        for i, file in ipairs(Menu.modList) do
            local y = 200 + i * 30
            if i == Menu.selection then
                love.graphics.setColor(1, 1, 0)
            else
                love.graphics.setColor(1, 1, 1)
            end
            love.graphics.print(file, 200, y)
        end
    end
    love.graphics.printf("按 ESC 返回 / Press ESC to return", 0, 450, 1060, "center")

    love.graphics.pop()
end

-- ================= 游戏内菜单 =================
function Menu.drawGameMenu()
    -- 游戏画面已经缩放，这里只需叠加半透明遮罩和选项，选项也要缩放
    local game = _G.game
    if game and game.map then
        UI.draw(game)
    end
    love.graphics.push()
    love.graphics.scale(config.SCALE, config.SCALE)

    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", 0, 0, 1060, 560)
    love.graphics.setFont(config.mainFont)
    local options = getGameMenuOptions()
    for i, text in ipairs(options) do
        local y = 250 + (i-1) * 50
        if i == Menu.selection then
            love.graphics.setColor(1, 1, 0)
        else
            love.graphics.setColor(1, 1, 1)
        end
        love.graphics.printf(text, 0, y, 1060, "center")
    end

    love.graphics.pop()
end

-- ================= 联机大厅 =================
function Menu.drawNetLobby()
    love.graphics.clear(0.1, 0.15, 0.25)
    love.graphics.push()
    love.graphics.scale(config.SCALE, config.SCALE)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("局域网联机", 0, 60, 1060, "center")
    love.graphics.print("本机IP: " .. config.localIP, 200, 100)

    -- 玩家名输入行
    local nameText = config.useChinese and "玩家名: " or "Name: "
    love.graphics.setColor(0.8, 0.8, 0.8)
    love.graphics.print(nameText, 200, 140)
    love.graphics.setColor(1, 1, 1)
    if Menu.inputTarget == "name" then
        love.graphics.setColor(1, 1, 0)
        love.graphics.print(Menu.nameInput .. "_", 340, 140)
    else
        love.graphics.print(Menu.nameInput, 340, 140)
    end

    -- IP 输入行
    local ipText = config.useChinese and "输入IP: " or "IP: "
    love.graphics.setColor(0.8, 0.8, 0.8)
    love.graphics.print(ipText, 200, 170)
    love.graphics.setColor(1, 1, 1)
    if Menu.inputTarget == "ip" then
        love.graphics.setColor(1, 1, 0)
        love.graphics.print((#Menu.ipInput > 0 and Menu.ipInput or "") .. "_", 340, 170)
    else
        love.graphics.print(Menu.ipInput, 340, 170)
    end

    -- 操作选项
    love.graphics.setColor(1, 1, 1)
    local options = config.useChinese and {"创建房间", "加入房间", "返回"} or {"Create Room", "Join Room", "Back"}
    local y = 230
    for i, text in ipairs(options) do
        if i == Menu.selection then
            love.graphics.setColor(1, 1, 0)
        else
            love.graphics.setColor(1, 1, 1)
        end
        love.graphics.print(text, 300, y + (i-1)*50)
    end

    -- 错误弹窗
    if Menu.errorMsg then
        love.graphics.setColor(0, 0, 0, 0.7)
        love.graphics.rectangle("fill", 0, 0, 1060, 560)
        local popupW, popupH = 600, 200
        local popupX = (1060 - popupW) / 2
        local popupY = (560 - popupH) / 2
        love.graphics.setColor(0.2, 0.2, 0.2)
        love.graphics.rectangle("fill", popupX, popupY, popupW, popupH)
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("line", popupX, popupY, popupW, popupH)

        love.graphics.setColor(1, 0.3, 0.3)
        love.graphics.printf("连接失败 / Connection Failed", popupX, popupY + 20, popupW, "center")
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(Menu.errorMsg, popupX + 20, popupY + 60, popupW - 40, "center")

        local btnW, btnH = 160, 30
        local btnX = popupX + (popupW - btnW) / 2
        local btnY = popupY + popupH - 50
        love.graphics.setColor(0.4, 0.4, 0.8)
        love.graphics.rectangle("fill", btnX, btnY, btnW, btnH)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("复制错误代码", btnX, btnY + 5, btnW, "center")

        love.graphics.setColor(0.7, 0.7, 0.7)
        love.graphics.printf("点击任意处关闭 / Click anywhere to close", popupX, popupY + popupH + 10, popupW, "center")
    else
        love.graphics.setColor(0.7, 0.7, 0.7)
        love.graphics.printf("输入玩家名和对方IP后选择操作", 0, 400, 1060, "center")
    end

    love.graphics.pop()
end

-- ================= 等待界面 =================
function Menu.drawNetWait()
    love.graphics.clear(0.1, 0.15, 0.25)
    love.graphics.push()
    love.graphics.scale(config.SCALE, config.SCALE)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    if network and network.mode == "host" then
        love.graphics.printf("等待对手连接...", 0, 200, 1060, "center")
        love.graphics.print("本机IP: " .. config.localIP, 300, 260)
    else
        love.graphics.printf("正在连接...", 0, 200, 1060, "center")
    end
    love.graphics.printf("按 ESC 取消", 0, 400, 1060, "center")

    love.graphics.pop()
end

-- ================= 键盘处理 =================
-- （保持不变，与之前版本完全一致）
function Menu.keypressedMain(key)
    if key == "up" then
        Menu.selection = Menu.selection - 1
        if Menu.selection < 1 then Menu.selection = 6 end
    elseif key == "down" then
        Menu.selection = Menu.selection + 1
        if Menu.selection > 6 then Menu.selection = 1 end
    elseif key == "return" or key == "space" then
        if Menu.selection == 1 then
            config.isBotGame = false
            local g = _G.game
            if g then g:initGame() end
            config:startGame()
        elseif Menu.selection == 2 then
            config.isBotGame = true
            local g = _G.game
            if g then g:initBotGame() end
            config:startGame()
        elseif Menu.selection == 3 then
            config.isBotGame = false
            config:setState(config.GameState.NET_LOBBY)
            Menu.selection = 1
            Menu.nameInput = config.playerName or "Player"
            Menu.ipInput = ""
            Menu.inputTarget = "ip"
            Menu.errorMsg = nil
        elseif Menu.selection == 4 then
            config:setState(config.GameState.MOD_MENU)
            Menu.selection = 1
        elseif Menu.selection == 5 then
            config.previousState = config.GameState.MENU
            config:setState(config.GameState.SETTINGS)
        elseif Menu.selection == 6 then
            love.event.quit()
        end
    end
end

function Menu.keypressedSettings(key)
    if key == "escape" then
        config:setState(config.previousState or config.GameState.MENU)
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
            local game = _G.game
            if game then config:setState(game.state) end
        elseif Menu.selection == 2 then
            config.previousState = config.GameState.GAME_MENU
            config:setState(config.GameState.SETTINGS)
            Menu.selection = 1
        elseif Menu.selection == 3 then
            local game = _G.game
            if game then game.winner = nil; game.state = nil end
            config:setState(config.GameState.MENU)
            Menu.init()
        end
    elseif key == "escape" then
        local game = _G.game
        if game then config:setState(game.state) end
    end
end

function Menu.keypressedNetLobby(key)
    if Menu.errorMsg then
        if key == "escape" then
            Menu.errorMsg = nil
            return
        end
        Menu.errorMsg = nil
        return
    end

    if Menu.inputTarget then
        if key == "v" and (love.keyboard.isScancodeDown("lctrl") or love.keyboard.isScancodeDown("rctrl")) then
            local clip = love.system.getClipboardText()
            if clip then
                local filtered = clip:gsub("[^%z\1-\127]", "")
                if filtered ~= "" then
                    if Menu.inputTarget == "name" then
                        Menu.nameInput = Menu.nameInput .. filtered
                    elseif Menu.inputTarget == "ip" then
                        Menu.ipInput = Menu.ipInput .. filtered
                    end
                end
            end
            return
        end

        if key == "backspace" then
            if Menu.inputTarget == "name" then
                Menu.nameInput = utf8RemoveLastChar(Menu.nameInput)
            else
                Menu.ipInput = utf8RemoveLastChar(Menu.ipInput)
            end
            return
        elseif key == "tab" then
            Menu.inputTarget = (Menu.inputTarget == "name") and "ip" or "name"
            return
        elseif key == "return" or key == "space" then
            Menu.inputTarget = nil
            return
        end
    end

    if key == "up" then
        Menu.selection = Menu.selection - 1
        if Menu.selection < 1 then Menu.selection = 3 end
    elseif key == "down" then
        Menu.selection = Menu.selection + 1
        if Menu.selection > 3 then Menu.selection = 1 end
    elseif key == "return" or key == "space" then
        if Menu.selection == 1 then
            config.playerName = Menu.nameInput
            network.myName = config.playerName
            local ok, err = network.host(12345)
            if ok then
                config:setState(config.GameState.NET_WAIT)
                Menu.errorMsg = nil
            else
                Menu.errorMsg = "创建房间失败：" .. (err or "未知错误")
            end
        elseif Menu.selection == 2 then
            if #Menu.ipInput == 0 then
                Menu.errorMsg = "请先输入对方IP地址"
                return
            end
            config.playerName = Menu.nameInput
            network.myName = config.playerName
            local ok, err = network.connect(Menu.ipInput, 12345)
            if ok then
                config:setState(config.GameState.NET_WAIT)
                Menu.errorMsg = nil
            else
                Menu.errorMsg = "加入房间失败：" .. (err or "未知错误")
            end
        elseif Menu.selection == 3 then
            config:setState(config.GameState.MENU)
            Menu.selection = 1
        end
    elseif key == "escape" then
        config:setState(config.GameState.MENU)
        Menu.selection = 1
    end
end

function Menu.keypressedNetWait(key)
    if key == "escape" then
        network.stop()
        config:setState(config.GameState.MENU)
        Menu.selection = 1
    end
end

-- ================= 鼠标处理（所有坐标均转换为设计坐标） =================

local function toDesign(mx, my)
    return mx / config.SCALE, my / config.SCALE
end

function Menu.mousepressedMain(mx, my, button)
    if button ~= 1 then return end
    mx, my = toDesign(mx, my)
    local options = getMainOptions()
    local font = config.mainFont
    local startY = 200
    local itemHeight = 50
    for i, text in ipairs(options) do
        local y = startY + (i-1) * itemHeight
        local textWidth = font:getWidth(text)
        local left = (1060 - textWidth) / 2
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
    mx, my = toDesign(mx, my)
    if mx >= 200 and mx <= 500 and my >= 200 and my <= 280 then
        config.useChinese = not config.useChinese
        love.graphics.setFont(config.mainFont)
        mainOptions = nil
        gameMenuOptions = nil
    end
end

function Menu.mousepressedModMenu(mx, my, button) end

function Menu.mousepressedGameMenu(mx, my, button)
    if button ~= 1 then return end
    mx, my = toDesign(mx, my)
    local options = getGameMenuOptions()
    local font = config.mainFont
    local startY = 250
    local itemHeight = 50
    for i, text in ipairs(options) do
        local y = startY + (i-1) * itemHeight
        local textWidth = font:getWidth(text)
        local left = (1060 - textWidth) / 2
        local right = left + textWidth
        if my >= y and my <= y + itemHeight and mx >= left and mx <= right then
            Menu.selection = i
            Menu.keypressedGameMenu("return")
            return
        end
    end
end

function Menu.mousepressedNetLobby(mx, my, button)
    if button ~= 1 then return end
    mx, my = toDesign(mx, my)

    if Menu.errorMsg then
        local popupW, popupH = 600, 200
        local popupX = (1060 - popupW) / 2
        local popupY = (560 - popupH) / 2
        local btnW, btnH = 160, 30
        local btnX = popupX + (popupW - btnW) / 2
        local btnY = popupY + popupH - 50
        if mx >= btnX and mx <= btnX + btnW and my >= btnY and my <= btnY + btnH then
            love.system.setClipboardText(Menu.errorMsg)
            Menu.errorMsg = nil
            return
        end
        Menu.errorMsg = nil
        return
    end

    -- 点击玩家名行
    if my >= 135 and my <= 160 and mx >= 200 and mx <= 600 then
        Menu.inputTarget = "name"
        return
    end
    -- 点击 IP 行
    if my >= 165 and my <= 190 and mx >= 200 and mx <= 600 then
        Menu.inputTarget = "ip"
        return
    end
    -- 点击选项按钮
    local y = 230
    for i = 1, 3 do
        local by = y + (i-1) * 50
        if my >= by and my <= by + 30 and mx >= 280 and mx <= 500 then
            Menu.selection = i
            Menu.keypressedNetLobby("return")
            return
        end
    end
end

function Menu.mousepressedNetWait(mx, my, button)
    if button == 1 then
        mx, my = toDesign(mx, my)
        if my >= 380 and my <= 420 then
            network.stop()
            config:setState(config.GameState.MENU)
            Menu.selection = 1
        end
    end
end

-- 文字输入处理
function Menu.textinput(t)
    if config.currentState == config.GameState.NET_LOBBY and not Menu.errorMsg then
        local filtered = t:gsub("[^%z\1-\127]", "")
        if filtered == "" then return end
        if Menu.inputTarget == "name" then
            Menu.nameInput = Menu.nameInput .. filtered
        elseif Menu.inputTarget == "ip" then
            Menu.ipInput = Menu.ipInput .. filtered
        end
    end
end

return Menu