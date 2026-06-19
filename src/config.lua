-- src/config.lua : 全局配置模块（窗口自适应、地图缩放、联机/BOT等）
local Config = {
    ---------------------------------------------------------------
    -- 地图与UI基础参数（基于1060x560设计分辨率）
    ---------------------------------------------------------------
    TILE_SIZE = 40,             -- 每个地图格子的设计大小（像素）
    MAP_W = 20,                 -- 地图宽度（格子数）
    MAP_H = 14,                 -- 地图高度（格子数）
    UI_PANEL_WIDTH = 260,       -- 右侧信息面板设计宽度
    WINDOW_W = 1060,            -- 窗口宽度（动态更新）
    WINDOW_H = 560,             -- 窗口高度（动态更新）

    ---------------------------------------------------------------
    -- 游戏状态机与阶段定义
    ---------------------------------------------------------------
    GameState = {
        MENU = 0,               -- 主菜单
        BUY_P1 = 1,             -- 玩家1购买阶段
        BUY_P2 = 2,             -- 玩家2购买阶段
        TURN = 3,               -- 对战回合阶段
        GAMEOVER = 4,           -- 游戏结束
        SETTINGS = 5,           -- 设置界面
        MOD_MENU = 6,           -- 模组管理界面
        GAME_MENU = 7,          -- 游戏内ESC菜单
        NET_LOBBY = 8,          -- 联机大厅
        NET_WAIT = 9,           -- 等待对手连接
        NET_PLAY = 10,          -- 联机对战中
    },
    TurnPhase = {
        MOVE = 1,               -- 移动阶段
        ATTACK = 2,             -- 攻击阶段
    },

    ---------------------------------------------------------------
    -- 游戏基本设置
    ---------------------------------------------------------------
    gameScale = "small",        -- 当前资金规模（"small", "medium", "large"）
    startFunds = 300,           -- 当前规模对应的初始资金（动态变化）
    mainFont = nil,             -- 主字体对象（在init中加载）
    useChinese = false,         -- 是否使用中文界面（由字体加载结果决定）
    currentState = nil,         -- 当前顶层状态（用于菜单分发）
    previousState = nil,        -- 前一个状态（用于返回）
    isBotGame = false,          -- 是否处于BOT对战模式

    ---------------------------------------------------------------
    -- 联机相关字段
    ---------------------------------------------------------------
    playerName = "Player",      -- 默认玩家名（英文，避免UTF-8问题）
    netInput = "",              -- 联机输入缓存（未使用）
    netSubState = nil,          -- 联机子状态（如创建/加入）
    NetState = {
        CREATE = 1,             -- 创建房间子状态
        JOIN = 2,               -- 加入房间子状态
        NAME_INPUT = 3,         -- 输入玩家名子状态
    },
    localIP = "获取中...",      -- 本机局域网IP（在init中获取）

    ---------------------------------------------------------------
    -- 界面自适应与地图缩放/平移
    ---------------------------------------------------------------
    VERSION = "v1.0.0",         -- 游戏版本号（显示在主菜单右下角）
    SCALE = 1.0,                -- 全局UI缩放系数（根据窗口大小动态计算）
    mapScale = 1.0,             -- 地图独立缩放系数（滚轮调节，范围0.5~2.0）
    mapOffsetX = 0,             -- 地图视口X偏移（设计坐标，右键拖拽改变）
    mapOffsetY = 0,             -- 地图视口Y偏移（设计坐标，右键拖拽改变）
}

---------------------------------------------------------------
-- 设置当前顶层状态
---------------------------------------------------------------
function Config:setState(state)
    self.currentState = state
end

---------------------------------------------------------------
-- 进入购买阶段（玩家1先操作）
---------------------------------------------------------------
function Config:startGame()
    self:setState(self.GameState.BUY_P1)
end

---------------------------------------------------------------
-- 初始化配置（窗口、字体、IP、缩放）
---------------------------------------------------------------
function Config:init()
    -- 关键：必须显式传入 resizable 标志，否则 conf.lua 的设置会被覆盖
    love.window.setMode(self.WINDOW_W, self.WINDOW_H, {
        resizable = true,       -- 允许窗口缩放
        minwidth = 800,         -- 最小宽度
        minheight = 450,        -- 最小高度
        usedpiscale = true      -- 高分屏适配
    })
    love.window.setTitle("Napoleon War")

    -- 加载中文字体（优先思源黑体，失败则尝试其他常见字体）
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

    -- 获取本机局域网IP（用于联机大厅显示）
    self.localIP = "127.0.0.1"
    local socket = require("socket")
    local ok, s = pcall(socket.udp)
    if ok then
        pcall(function()
            s:setpeername("8.8.8.8", 80)
            local ip, _ = s:getsockname()
            if ip then self.localIP = ip end
        end)
        s:close()
    end

    -- 根据当前窗口大小计算全局缩放系数
    self:updateScale()

    -- 初始状态为主菜单
    self.currentState = self.GameState.MENU
end

---------------------------------------------------------------
-- 动态更新UI缩放系数（窗口大小变化时调用）
---------------------------------------------------------------
function Config:updateScale()
    local w, h = love.graphics.getDimensions()
    -- SCALE 取宽高缩放比中较小的一个，保证内容完全可见
    self.SCALE = math.min(w / 1060, h / 560)
    self.WINDOW_W = w
    self.WINDOW_H = h
end

return Config