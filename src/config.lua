-- src/config.lua
local Config = {
    TILE_SIZE = 40,
    MAP_W = 20,
    MAP_H = 14,
    UI_PANEL_WIDTH = 260,
    WINDOW_W = 20 * 40 + 260,
    WINDOW_H = 14 * 40,

    GameState = {
        MENU = 0,
        BUY_P1 = 1,
        BUY_P2 = 2,
        TURN = 3,
        GAMEOVER = 4,
        SETTINGS = 5,
        MOD_MENU = 6,
        GAME_MENU = 7,      -- 游戏内 ESC 菜单
    },
    TurnPhase = { MOVE = 1, ATTACK = 2 },

    gameScale = "small",
    startFunds = 300,
    mainFont = nil,
    useChinese = false,
    currentState = nil,
    previousState = nil,   -- 用于返回上一个状态（设置/游戏菜单）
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

    self.currentState = self.GameState.MENU
end

return Config