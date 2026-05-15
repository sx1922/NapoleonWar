-- src/modloader.lua
local UnitDefs = require("src.unitdefs")
local modloader = {}

_G.LoadedMods = _G.LoadedMods or {}
_G.ModLoaderDebug = ""

local function loadFromDirectory(dir)
    local items = love.filesystem.getDirectoryItems(dir) or {}
    for _, file in ipairs(items) do
        if file:match("%.lua$") then
            local fullPath = dir .. "/" .. file
            local chunk, err = love.filesystem.load(fullPath)
            if chunk then
                local ok, mod = pcall(chunk)
                if ok and type(mod) == "table" and mod.units then
                    for k, v in pairs(mod.units) do
                        UnitDefs[k] = v
                    end
                    table.insert(_G.LoadedMods, { name = file, path = fullPath })
                    _G.ModLoaderDebug = _G.ModLoaderDebug .. "✅ " .. file .. "\n"
                else
                    _G.ModLoaderDebug = _G.ModLoaderDebug .. "⚠️ " .. file .. " 格式无效\n"
                end
            else
                _G.ModLoaderDebug = _G.ModLoaderDebug .. "❌ " .. file .. " 语法错误\n"
            end
        end
    end
end

function modloader:loadAll()
    _G.ModLoaderDebug = ""

    -- 1. 内置模组（游戏包内的 mods/ 和 dlc/）
    if love.filesystem.getInfo("mods", "directory") then
        _G.ModLoaderDebug = _G.ModLoaderDebug .. "📦 内置 mods\n"
        loadFromDirectory("mods")
    end
    if love.filesystem.getInfo("dlc", "directory") then
        _G.ModLoaderDebug = _G.ModLoaderDebug .. "📦 内置 dlc\n"
        loadFromDirectory("dlc")
    end

    -- 2. 外部模组（存档目录，自动创建文件夹）
    local function loadExternal(subdir)
        love.filesystem.createDirectory(subdir)   -- 自动创建，如果已存在则忽略
        local items = love.filesystem.getDirectoryItems(subdir) or {}
        if #items > 0 then
            _G.ModLoaderDebug = _G.ModLoaderDebug .. "📂 外部 " .. subdir .. "\n"
            loadFromDirectory(subdir)
        end
    end
    loadExternal("mods")
    loadExternal("dlc")
end

return modloader