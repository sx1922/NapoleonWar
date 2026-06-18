-- src/modloader.lua
-- Simple mod loader: safely attempt to load any .lua files in mods/ and dlc/ directories.
local ModLoader = {}

local function safeDirItems(dir)
    if not love or not love.filesystem or not love.filesystem.getDirectoryItems then return nil end
    local ok, items = pcall(love.filesystem.getDirectoryItems, dir)
    if not ok then return nil end
    return items
end

function ModLoader:loadAll()
    -- Try to load mods/*.lua and dlc/*.lua if present. Failures are non-fatal.
    local function tryLoad(dir)
        local items = safeDirItems(dir)
        if not items then return end
        for _, f in ipairs(items) do
            if f:match("%.lua$") then
                local name = f:gsub("%.lua$", "")
                -- require will search package.path which already contains mods/?.lua and dlc/?.lua
                pcall(require, name)
            end
        end
    end

    tryLoad("mods")
    tryLoad("dlc")
end

return ModLoader
