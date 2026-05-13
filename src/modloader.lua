-- src/modloader.lua
local UnitDefs = require("src.unitdefs")
local modloader = {}

function modloader:loadAll()
    -- 加载 mods 文件夹（如果不存在，getDirectoryItems 会返回 nil，改为空表）
    local mods = love.filesystem.getDirectoryItems("mods") or {}
    for _, file in ipairs(mods) do
        if file:match("%.lua$") then
            local moduleName = "mods." .. file:gsub("%.lua$","")
            local ok, mod = pcall(require, moduleName)
            -- 只处理成功加载且返回值为 table 的模块
            if ok and type(mod) == "table" and mod.units then
                for k, v in pairs(mod.units) do
                    UnitDefs[k] = v
                end
            end
        end
    end

    -- 加载 dlc 文件夹
    local dlc = love.filesystem.getDirectoryItems("dlc") or {}
    for _, file in ipairs(dlc) do
        if file:match("%.lua$") then
            local moduleName = "dlc." .. file:gsub("%.lua$","")
            local ok, d = pcall(require, moduleName)
            if ok and type(d) == "table" and d.units then
                for k, v in pairs(d.units) do
                    UnitDefs[k] = v
                end
            end
        end
    end
end

return modloader