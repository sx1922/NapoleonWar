-- src/unit.lua : 单位类，添加 isMoving 标志和唯一 ID
local config = require("src.config")
local Unit = {}
Unit.__index = Unit

local nextId = 1   -- 全局递增 ID

function Unit.new(def, owner, x, y)
    local u = setmetatable({}, Unit)
    u.def = def
    u.owner = owner
    u.x, u.y = x, y
    u.hp = def.hp
    u.maxHp = def.hp
    u.melee = def.melee
    u.rangeDmgTable = def.rangeDmg or {}
    u.range = def.range or 0
    u.speed = def.speed
    u.movePoints = def.speed
    u.hasAttacked = false
    u.isInBuilding = false
    u.id = nextId       -- 唯一标识
    nextId = nextId + 1
    u.isMoving = false  -- 是否正在执行移动动画
    return u
end

function Unit:canMove()
    -- 必须还有移动力且不在动画中
    return self.movePoints > 0 and not self.isMoving
end

function Unit:resetRound()
    self.movePoints = self.speed
    self.hasAttacked = false
end

return Unit