-- src/audio.lua : 简单音效管理器（纯 Lua 生成基础波形，无外部文件依赖）
local config = require("src.config")
local Audio = {}

-- 音效缓存
local sources = {}
local bgmSource = nil
local masterVolume = 1.0
local sfxVolume = 1.0
local bgmVolume = 0.5

-- 生成简单方波/正弦波音效（纯 Lua，无需外部文件）
local function generateTone(frequency, duration, waveType, volume)
    waveType = waveType or "sine"
    volume = volume or 1.0
    local sampleRate = 44100
    local samples = math.floor(sampleRate * duration)
    local soundData = love.sound.newSoundData(samples, sampleRate, 16, 1)
    for i = 0, samples - 1 do
        local t = i / sampleRate
        local val = 0
        if waveType == "sine" then
            val = math.sin(2 * math.pi * frequency * t)
        elseif waveType == "square" then
            val = math.sin(2 * math.pi * frequency * t) >= 0 and 1 or -1
        elseif waveType == "triangle" then
            val = 2 * math.asin(math.sin(2 * math.pi * frequency * t)) / math.pi
        elseif waveType == "sawtooth" then
            val = 2 * (frequency * t - math.floor(0.5 + frequency * t))
        end
        -- 添加包络（淡入淡出避免爆音）
        local attack = 0.01
        local release = 0.05
        local env = 1
        if t < attack then env = t / attack
        elseif t > duration - release then env = (duration - t) / release end
        val = val * env * volume
        soundData:setSample(i, val)
    end
    return love.audio.newSource(soundData, "static")
end

-- 预生成常用音效
function Audio.init()
    -- UI 点击
    sources.click = generateTone(800, 0.08, "sine", 0.6)
    sources.hover = generateTone(1200, 0.04, "sine", 0.3)
    -- 买单位
    sources.buy = generateTone(400, 0.15, "triangle", 0.7)
    -- 移动
    sources.move = generateTone(600, 0.1, "sine", 0.5)
    -- 攻击
    sources.attack = generateTone(200, 0.2, "square", 0.8)
    -- 伤害/受击
    sources.hit = generateTone(150, 0.15, "sawtooth", 0.7)
    -- 单位死亡
    sources.death = generateTone(100, 0.3, "sawtooth", 0.8)
    -- 回合结束
    sources.turnEnd = generateTone(500, 0.2, "sine", 0.6)
    -- 购买阶段结束
    sources.buyDone = generateTone(600, 0.15, "triangle", 0.6)
    -- 错误/拒绝
    sources.error = generateTone(180, 0.2, "sawtooth", 0.7)
    -- 存档/读档
    sources.save = generateTone(700, 0.15, "sine", 0.6)
    -- 菜单打开/关闭
    sources.menuOpen = generateTone(550, 0.1, "sine", 0.5)
    sources.menuClose = generateTone(450, 0.1, "sine", 0.5)
    -- 聊天消息
    sources.chat = generateTone(880, 0.08, "sine", 0.5)
    -- 胜利/失败
    sources.victory = generateTone(523.25, 0.5, "sine", 0.8)  -- C5
    sources.defeat = generateTone(261.63, 0.5, "sawtooth", 0.8)  -- C4

    -- 尝试加载背景音乐（可选外部文件）
    local ok, src = pcall(love.audio.newSource, "assets/bgm.ogg", "stream")
    if ok then bgmSource = src; bgmSource:setLooping(true); bgmSource:setVolume(bgmVolume) end
end

-- 移动端触觉反馈：仅 Android / iOS 且触屏模式开启时生效（LÖVE 11.4+）
local hapticMap = {
    buy = 0.02, buyDone = 0.02, attack = 0.035, hit = 0.025,
    death = 0.05, victory = 0.06, defeat = 0.06, error = 0.03,
}

function Audio.haptic(ms)
    if not config.touchUI then return end
    if love and love.system and love.system.vibrate then
        pcall(love.system.vibrate, ms or 0.02)
    end
end

-- 播放音效
function Audio.play(name, vol)
    local src = sources[name]
    if src then
        src:setVolume((vol or 1) * sfxVolume * masterVolume)
        src:play()
    end
    if hapticMap[name] then Audio.haptic(hapticMap[name]) end
end

-- 停止音效
function Audio.stop(name)
    local src = sources[name]
    if src then src:stop() end
end

-- 背景音乐控制
function Audio.playBGM()
    if bgmSource then
        bgmSource:setVolume(bgmVolume * masterVolume)
        bgmSource:play()
    end
end

function Audio.stopBGM()
    if bgmSource then bgmSource:stop() end
end

function Audio.pauseBGM()
    if bgmSource then bgmSource:pause() end
end

-- 音量控制
function Audio.setMasterVolume(v) masterVolume = math.max(0, math.min(1, v)) end
function Audio.setSfxVolume(v) sfxVolume = math.max(0, math.min(1, v)) end
function Audio.setBgmVolume(v) bgmVolume = math.max(0, math.min(1, v)); if bgmSource then bgmSource:setVolume(bgmVolume * masterVolume) end end

function Audio.getMasterVolume() return masterVolume end
function Audio.getSfxVolume() return sfxVolume end
function Audio.getBgmVolume() return bgmVolume end

return Audio