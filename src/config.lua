-- src/config.lua
local Config = {
    TILE_SIZE = 40,
    MAP_W = 20,  MAP_H = 14,
    UI_PANEL_WIDTH = 260,
    WINDOW_W = 20 * 40 + 260,
    WINDOW_H = 14 * 40,

    GameState = { BUY_P1=1, BUY_P2=2, TURN=3, GAMEOVER=4 },
    TurnPhase = { MOVE=1, ATTACK=2 },

    gameScale = "small",
    startFunds = 300,

    mainFont = nil,
    useChinese = false,
}

function Config:init()
    love.window.setMode(self.WINDOW_W, self.WINDOW_H)
    love.window.setTitle("Napoleon War")

    -- 优先加载 SourceHanSansSC-Regular.ttf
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
end

return Config