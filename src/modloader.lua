-- src/modloader.lua
-- src/modloader.lua
local UnitDefs = require("src.unitdefs")
local modloader = {}

-- 从指定挂载点加载所有 .lua 文件，并合并单位
local function loadFromMountPoint(mountPoint)
    local items = love.filesystem.getDirectoryItems(mountPoint) or {}
    for _, file in ipairs(items) do
        if file:match("%.lua$") then
            local fullPath = mountPoint .. "/" .. file
            local chunk, err = love.filesystem.load(fullPath)
            if chunk then
                local ok, mod = pcall(chunk)
                if ok and type(mod) == "table" and mod.units then
                    for k, v in pairs(mod.units) do
                        UnitDefs[k] = v
                    end
                end
            end
        end
    end
end

function modloader:loadAll()
    -- 1. 加载游戏内置的 mods/ 和 dlc/（require 方式，因为它们在 package.path 中）
    local function loadBuiltin(dir)
        local items = love.filesystem.getDirectoryItems(dir) or {}
        for _, file in ipairs(items) do
            if file:match("%.lua$") then
                local moduleName = dir .. "." .. file:gsub("%.lua$","")
                local ok, mod = pcall(require, moduleName)
                if ok and type(mod) == "table" and mod.units then
                    for k, v in pairs(mod.units) do
                        UnitDefs[k] = v
                    end
                end
            end
        end
    end
    loadBuiltin("mods")
    loadBuiltin("dlc")

    -- 2. 加载存档目录下的 mods 和 dlc（%appdata%/NapoleonWar/）
    local function loadFromSaveDir(subdir)
        -- 确保目录存在
        love.filesystem.createDirectory(subdir)
        loadFromMountPoint(subdir)
    end
    loadFromSaveDir("mods")
    loadFromSaveDir("dlc")

    -- 3. 加载 exe 同目录下的 mods 和 dlc（挂载外部文件夹）
    local function mountAndLoadExternal(dirName)
        local basePath = love.filesystem.getSourceBaseDirectory()
        if not basePath then return end
        local fullPath = basePath .. "/" .. dirName
        -- 尝试挂载到虚拟目录 /ext_mods 和 /ext_dlc
        local mountPoint = "/ext_" .. dirName
        local ok, err = love.filesystem.mount(fullPath, mountPoint)
        if ok then
            loadFromMountPoint(mountPoint)
            -- 挂载后不用卸载，保持可读
        end
    end
    mountAndLoadExternal("mods")
    mountAndLoadExternal("dlc")
end

return modloader