-- src/config.lua : 全局配置，增加 BOT 标志和联机字段
local Config = {
    TILE_SIZE = 40,
    MAP_W = 20, MAP_H = 14,
    UI_PANEL_WIDTH = 260,
    WINDOW_W = 20 * 40 + 260,
    WINDOW_H = 14 * 40,

    GameState = {
        MENU = 0,
        BUY_P1 = 1, BUY_P2 = 2,
        TURN = 3, GAMEOVER = 4,
        SETTINGS = 5, MOD_MENU = 6,
        GAME_MENU = 7,
        NET_LOBBY = 8,      -- 联机大厅
        NET_WAIT = 9,       -- 等待对方
        NET_PLAY = 10,      -- 联机对战中
    },
    TurnPhase = { MOVE = 1, ATTACK = 2 },

    gameScale = "small",
    startFunds = 300,
    mainFont = nil,
    useChinese = false,
    currentState = nil,
    previousState = nil,
    isBotGame = false,      -- 是否为BOT对战模式

    -- 联机相关字段
    playerName = "Player",  -- 默认玩家名（英文，避免 UTF-8 错误）
    netInput = "",
    netSubState = nil,
    NetState = { CREATE = 1, JOIN = 2, NAME_INPUT = 3 },
    localIP = "获取中...",
}

function Config:setState(state)
    self.currentState = state
end

function Config:startGame()
    self:setState(self.GameState.BUY_P1)
end

function Config:init()
    love.window.setMode(self.WINDOW_W, self.WINDOW_H)
    love.window.setTitle("Napoleon War")

    -- 字体加载（优先使用思源黑体）
    local ok, font = pcall(love.graphics.newFont, "SourceHanSansSC-Regular.ttf", 14)
    if not ok then
        local fonts = {"cn.ttf", "msyh.ttf", "simhei.ttf", "NotoSansSC-Regular.ttf"}
        for _, fname in ipairs(fonts) do
            ok, font = pcall(love.graphics.newFont, fname, 14)
            if ok then break end
        end
    end
    if ok then
        self.mainFont = font
        self.useChinese = true
    else
        self.mainFont = love.graphics.getFont()
        self.useChinese = false
    end
    love.graphics.setFont(self.mainFont)

    -- 获取本机局域网 IP（用于联机显示）
    self.localIP = "127.0.0.1"
    local socket = require("socket")
    local s = socket.udp()
    s:setpeername("8.8.8.8", 80)
    local ip, _ = s:getsockname()
    if ip then self.localIP = ip end
    s:close()

    -- 重置 BOT 标志
    self.isBotGame = false
    self.currentState = self.GameState.MENU
end

return Config