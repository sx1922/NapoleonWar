-- src/menu.lua : 菜单系统（完整版，联机大厅/房间分离，适配安全网络）
local config = require("src.config")
local UI = require("src.ui")
local network = _G.network
local Menu = {}

Menu.selection = 1
Menu.modList = {}
Menu.selectedMod = nil

-- 联机大厅输入相关
Menu.inputTarget = "ip"       -- 默认编辑 IP
Menu.nameInput = ""
Menu.ipInput = ""
Menu.errorMsg = nil
Menu.inRoom = false           -- 是否已进入联机房间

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

local mainOptions = nil
local function getMainOptions()
    if not mainOptions then
        mainOptions = config.useChinese and
            {"本地热座", "BOT模式", "多人联机", "模组管理", "设置", "退出"} or
            {"Local Hotseat", "Bot Game", "Multiplayer", "Mod Manager", "Settings", "Quit"}
    end
    return mainOptions
end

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
    Menu.inputTarget = nil
    Menu.errorMsg = nil
    Menu.inRoom = false
end

-- ================= 主菜单 =================
function Menu.drawMain()
    love.graphics.clear(0.1, 0.1, 0.3)
    love.graphics.push(); love.graphics.scale(config.SCALE, config.SCALE)
    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("Napoleon War", 0, 80, 1060, "center")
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
    love.graphics.setColor(1, 1, 1, 0.6)
    love.graphics.print(config.VERSION, 1000, 540)
    love.graphics.pop()
end

-- ================= 设置菜单 =================
function Menu.drawSettings()
    love.graphics.clear(0.1, 0.2, 0.1)
    love.graphics.push(); love.graphics.scale(config.SCALE, config.SCALE)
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
    love.graphics.push(); love.graphics.scale(config.SCALE, config.SCALE)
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
    local game = _G.game
    if game and game.map then
        UI.draw(game)
    end
    love.graphics.push(); love.graphics.scale(config.SCALE, config.SCALE)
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

-- ================= 联机大厅（修复焦点、弹窗） =================
function Menu.drawNetLobby()
    love.graphics.clear(0.1, 0.15, 0.25)
    love.graphics.push(); love.graphics.scale(config.SCALE, config.SCALE)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("局域网联机", 0, 50, 1060, "center")
    love.graphics.print("本机IP: " .. config.localIP, 200, 90)

    -- 玩家名输入行（高亮当前编辑项）
    love.graphics.print("玩家名: ", 200, 120)
    love.graphics.setColor(Menu.inputTarget == "name" and {1,1,0} or {1,1,1})
    love.graphics.print(Menu.nameInput .. (Menu.inputTarget == "name" and "_" or ""), 300, 120)

    -- IP输入行
    love.graphics.print("输入IP: ", 200, 150)
    love.graphics.setColor(Menu.inputTarget == "ip" and {1,1,0} or {1,1,1})
    love.graphics.print(Menu.ipInput .. (Menu.inputTarget == "ip" and "_" or ""), 300, 150)

    -- 操作按钮
    local opts = {"创建房间", "加入服务器", "返回"}
    local optY = 440
    for i, text in ipairs(opts) do
        love.graphics.setColor(Menu.selection == i and {1,1,0} or {1,1,1})
        love.graphics.print(text, 200 + (i-1)*200, optY)
    end

    -- 错误弹窗
    if Menu.errorMsg then
        love.graphics.setColor(0, 0, 0, 0.7)
        love.graphics.rectangle("fill", 0, 0, 1060, 560)
        local popupW, popupH = 600, 260
        local popupX = (1060 - popupW) / 2
        local popupY = (560 - popupH) / 2
        love.graphics.setColor(0.2, 0.2, 0.2)
        love.graphics.rectangle("fill", popupX, popupY, popupW, popupH)
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("line", popupX, popupY, popupW, popupH)
        love.graphics.setColor(1, 0.3, 0.3)
        love.graphics.printf("连接失败", popupX, popupY + 20, popupW, "center")
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(Menu.errorMsg, popupX + 20, popupY + 55, popupW - 40, "center")
        local btnW, btnH = 160, 30
        local btnX = popupX + (popupW - btnW) / 2
        local btnY = popupY + popupH - 55
        love.graphics.setColor(0.4, 0.4, 0.8)
        love.graphics.rectangle("fill", btnX, btnY, btnW, btnH)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("复制错误代码", btnX, btnY + 5, btnW, "center")
        love.graphics.setColor(0.7, 0.7, 0.7)
        love.graphics.printf("点击任意处关闭", popupX, popupY + popupH + 10, popupW, "center")
    end

    love.graphics.pop()
end

-- ================= 联机房间界面 =================
function Menu.drawNetRoom()
    love.graphics.clear(0.1, 0.15, 0.25)
    love.graphics.push(); love.graphics.scale(config.SCALE, config.SCALE)

    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(config.mainFont)
    love.graphics.printf("联机房间", 0, 50, 1060, "center")
    love.graphics.print("本机IP: " .. config.localIP, 200, 90)
    love.graphics.print("玩家名: " .. Menu.nameInput, 200, 120)

    -- 房间玩家列表
    if network.players then
        love.graphics.setColor(1,1,0)
        love.graphics.printf("房间玩家:", 0, 170, 1060, "center")
        local py = 200
        for id, player in pairs(network.players) do
            love.graphics.print(player.name .. " (阵营" .. player.side .. ")", 250, py)
            py = py + 30
        end
    end

    -- 房主管理按钮
    if network.mode == "host" then
        love.graphics.setColor(1,1,1)
        love.graphics.rectangle("line", 400, 320, 100, 22); love.graphics.print("踢出玩家", 405, 324)
        love.graphics.rectangle("line", 550, 320, 100, 22); love.graphics.print("交换阵营", 555, 324)
        love.graphics.rectangle("line", 475, 370, 120, 22); love.graphics.print("开始游戏", 485, 374)
    end

    -- 退出房间按钮
    love.graphics.setColor(1,1,1)
    love.graphics.rectangle("line", 475, 420, 120, 22)
    love.graphics.print("退出房间", 485, 424)

    love.graphics.pop()
end

-- ================= 等待界面 =================
function Menu.drawNetWait()
    love.graphics.clear(0.1, 0.15, 0.25)
    love.graphics.push(); love.graphics.scale(config.SCALE, config.SCALE)
    love.graphics.setColor(1,1,1); love.graphics.setFont(config.mainFont)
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
            local g = _G.game; if g then g:initGame() end
            config:startGame()
        elseif Menu.selection == 2 then
            config.isBotGame = true
            local g = _G.game; if g then g:initBotGame() end
            config:startGame()
        elseif Menu.selection == 3 then
            config.isBotGame = false
            config:setState(config.GameState.NET_LOBBY)
            Menu.selection = 1
            Menu.nameInput = config.playerName or "Player"
            Menu.ipInput = ""
            Menu.inputTarget = nil
            Menu.errorMsg = nil
            Menu.inRoom = false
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
            config:setState(config.previousState or config.GameState.TURN)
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
        config:setState(config.previousState or config.GameState.TURN)
    end
end

-- 联机大厅键盘
function Menu.keypressedNetLobby(key)
    if Menu.errorMsg then
        if key == "escape" then Menu.errorMsg = nil return end
        Menu.errorMsg = nil
        return
    end

    if Menu.inputTarget then
        if key == "v" and (love.keyboard.isScancodeDown("lctrl") or love.keyboard.isScancodeDown("rctrl")) then
            local clip = love.system.getClipboardText()
            if clip then
                local filtered = clip:gsub("[^%z\1-\127]", "")
                if filtered ~= "" then
                    if Menu.inputTarget == "name" then Menu.nameInput = Menu.nameInput .. filtered
                    elseif Menu.inputTarget == "ip" then Menu.ipInput = Menu.ipInput .. filtered end
                end
            end
            return
        end
        if key == "backspace" then
            if Menu.inputTarget == "name" then Menu.nameInput = utf8RemoveLastChar(Menu.nameInput)
            else Menu.ipInput = utf8RemoveLastChar(Menu.ipInput) end
            return
        elseif key == "tab" then
            Menu.inputTarget = (Menu.inputTarget == "name") and "ip" or "name"
            return
        elseif key == "up" or key == "down" or key == "return" or key == "space" then
            Menu.inputTarget = nil
            -- fall through to button selection below
        else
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
                Menu.inRoom = true
                config:setState(config.GameState.NET_LOBBY)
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
                Menu.inRoom = true
                config:setState(config.GameState.NET_LOBBY)
                Menu.errorMsg = nil
            else
                Menu.errorMsg = "加入失败：" .. (err or "未知错误") ..
                    "\n可能原因：\n1. 主机未创建房间\n2. IP地址错误\n3. 防火墙阻止\n" ..
                    "解决办法：检查主机状态、关闭防火墙再试"
            end
        elseif Menu.selection == 3 then
            config:setState(config.GameState.MENU)
            Menu.selection = 1
            network.stop()
            Menu.inRoom = false
        end
    elseif key == "escape" then
        config:setState(config.GameState.MENU)
        network.stop()
        Menu.inRoom = false
        Menu.selection = 1
    end
end

-- 房间界面键盘
function Menu.keypressedNetRoom(key)
    if key == "escape" then
        network.stop()
        Menu.inRoom = false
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

-- ================= 鼠标处理 =================
function Menu.mousepressedMain(mx, my, button)
    if button ~= 1 then return end
    mx, my = mx / config.SCALE, my / config.SCALE
    local options = getMainOptions()
    local font = config.mainFont
    local startY = 200; local itemHeight = 50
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
    mx, my = mx / config.SCALE, my / config.SCALE
    if mx >= 200 and mx <= 500 and my >= 200 and my <= 280 then
        config.useChinese = not config.useChinese
        love.graphics.setFont(config.mainFont)
        mainOptions = nil; gameMenuOptions = nil
    end
end

function Menu.mousepressedModMenu(mx, my, button) end

function Menu.mousepressedGameMenu(mx, my, button)
    if button ~= 1 then return end
    mx, my = mx / config.SCALE, my / config.SCALE
    local options = getGameMenuOptions()
    local font = config.mainFont
    local startY = 250; local itemHeight = 50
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

-- 联机大厅鼠标（修复按钮点击范围，支持鼠标悬停高亮）
function Menu.mousepressedNetLobby(mx, my, button)
    if button ~= 1 then return end
    mx, my = mx / config.SCALE, my / config.SCALE

    if Menu.errorMsg then
        local popupW, popupH = 600, 260
        local popupX = (1060 - popupW) / 2
        local popupY = (560 - popupH) / 2
        local btnW, btnH = 160, 30
        local btnX = popupX + (popupW - btnW) / 2
        local btnY = popupY + popupH - 55
        if mx >= btnX and mx <= btnX + btnW and my >= btnY and my <= btnY + btnH then
            love.system.setClipboardText(Menu.errorMsg)
            Menu.errorMsg = nil
        else
            Menu.errorMsg = nil
        end
        return
    end

    -- 输入框点击
    if mx >= 200 and mx <= 500 then
        if my >= 115 and my <= 140 then
            Menu.inputTarget = "name"
            return
        end
        if my >= 145 and my <= 170 then
            Menu.inputTarget = "ip"
            return
        end
    end

    -- 操作按钮：检测范围覆盖文字完整渲染区域
    local font = config.mainFont or love.graphics.getFont()
    local fh = font:getHeight() + 4
    local optY = 440 - fh - 4
    local optH = 2 * fh + 4

    if my >= optY and my <= optY + optH then
        local btnX = {200, 400, 600}
        local btnW = {120, 120, 100}
        for i = 1, 3 do
            if mx >= btnX[i] and mx <= btnX[i] + btnW[i] then
                Menu.selection = i
                Menu.inputTarget = nil
                if i == 1 then  -- 创建房间
                    config.playerName = Menu.nameInput
                    network.myName = config.playerName
                    local ok, err = network.host(12345)
                    if ok then
                        Menu.inRoom = true
                        config:setState(config.GameState.NET_LOBBY)
                        Menu.errorMsg = nil
                    else
                        Menu.errorMsg = "创建房间失败：" .. (err or "未知错误")
                    end
                elseif i == 2 then  -- 加入服务器
                    if #Menu.ipInput == 0 then
                        Menu.errorMsg = "请先输入对方IP地址"
                        return
                    end
                    config.playerName = Menu.nameInput
                    network.myName = config.playerName
                    local ok, err = network.connect(Menu.ipInput, 12345)
                    if ok then
                        Menu.inRoom = true
                        config:setState(config.GameState.NET_LOBBY)
                        Menu.errorMsg = nil
                    else
                        Menu.errorMsg = "加入失败：" .. (err or "未知错误") ..
                            "\n可能原因：\n1. 主机未创建房间\n2. IP地址错误\n3. 防火墙阻止\n" ..
                            "解决办法：检查主机状态、关闭防火墙再试"
                    end
                elseif i == 3 then  -- 返回
                    config:setState(config.GameState.MENU)
                    Menu.selection = 1
                    network.stop()
                    Menu.inRoom = false
                end
                return
            end
        end
    end
end

-- 房间界面鼠标（直接使用矩形绘制坐标作为检测范围）
function Menu.mousepressedNetRoom(mx, my, button)
    if button ~= 1 then return end
    mx, my = mx / config.SCALE, my / config.SCALE

    if network.mode == "host" then
        -- 踢出玩家（rectangle("line", 400, 320, 100, 22)）
        if mx >= 400 and mx <= 500 and my >= 320 and my <= 342 then
            network.kickPlayer(2)
            return
        end
        -- 交换阵营（rectangle("line", 550, 320, 100, 22)）
        if mx >= 550 and mx <= 650 and my >= 320 and my <= 342 then
            network.switchSide()
            return
        end
        -- 开始游戏（rectangle("line", 475, 370, 120, 22)）
        if mx >= 475 and mx <= 595 and my >= 370 and my <= 392 then
            network.send("START_GAME", true)
            local g = _G.game
            if g then g:startNetGame() end
            return
        end
    end

    -- 退出房间（rectangle("line", 475, 420, 120, 22)）
    if mx >= 475 and mx <= 595 and my >= 420 and my <= 442 then
        network.stop()
        Menu.inRoom = false
        config:setState(config.GameState.MENU)
        Menu.selection = 1
    end
end

-- 联机大厅/房间鼠标移动（悬停高亮）
function Menu.mousemoved(mx, my)
    if config.currentState ~= config.GameState.NET_LOBBY then return end
    mx, my = mx / config.SCALE, my / config.SCALE

    local font = config.mainFont or love.graphics.getFont()
    local fh = font:getHeight() + 4

    if not Menu.inRoom then
        -- 大厅按钮悬停
        local optY = 440 - fh - 4
        local optH = 2 * fh + 4
        if my >= optY and my <= optY + optH then
            local btnX = {200, 400, 600}
            local btnW = {120, 120, 100}
            for i = 1, 3 do
                if mx >= btnX[i] and mx <= btnX[i] + btnW[i] then
                    Menu.selection = i
                    return
                end
            end
        end
    else
        -- 房间按钮悬停
        if network.mode == "host" then
            if mx >= 400 and mx <= 500 and my >= 320 and my <= 342 then
                Menu.selection = 1
                return
            end
            if mx >= 550 and mx <= 650 and my >= 320 and my <= 342 then
                Menu.selection = 2
                return
            end
            if mx >= 475 and mx <= 595 and my >= 370 and my <= 392 then
                Menu.selection = 3
                return
            end
        end
        if mx >= 475 and mx <= 595 and my >= 420 and my <= 442 then
            Menu.selection = 4
            return
        end
    end
end

function Menu.mousepressedNetWait(mx, my, button)
    if button == 1 then
        mx, my = mx / config.SCALE, my / config.SCALE
        if my >= 380 and my <= 420 then
            network.stop()
            config:setState(config.GameState.MENU)
            Menu.selection = 1
        end
    end
end

-- 文字输入处理
function Menu.textinput(t)
    if config.currentState == config.GameState.NET_LOBBY and not Menu.inRoom and not Menu.errorMsg then
        local filtered = t:gsub("[^%z\1-\127]", "")
        if filtered == "" then return end
        if Menu.inputTarget == "name" then
            Menu.nameInput = Menu.nameInput .. filtered
        elseif Menu.inputTarget == "ip" then
            Menu.ipInput = Menu.ipInput .. filtered
        end
    end
end

function Menu.updateNetLobby(dt) end

return Menu