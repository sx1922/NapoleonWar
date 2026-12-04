-- src/modloader.lua : 功能丰富的模组加载器
-- 特性：
--   * 自动扫描 mods/ 与 dlc/ 目录下的 .lua 文件（源码目录 + 存档目录合并，空目录不抢占）
--   * 支持模组元信息：name / version / author / description / apiVersion / requires（依赖）
--   * 支持返回表中声明 units（自动合并进 UnitDefs）、rules（规则覆盖）、
--     maps（自定义地图）、ai（自定义AI）与 hooks（onLoad/onUnload/onGameStart/onTurnEnd/onTurnStart/onBuy/onUnitKilled/onUnitMove/onUnitAttack/onBuildingCapture/onPhaseChange/onVictory/onDefeat/onChat/onUnitCreate/onUnitDelete）
--   * 启用/禁用持久化（mods_enabled.txt 保存在存档目录，重启后保留）
--   * 热重载：无需重启即可卸载/重新合并单位
--   * 错误隔离：单个模组出错不影响其他模组与游戏本体
--   * 冲突检测：多个模组提供同名单位时给出警告
--   * 依赖版本范围支持（如 "modname >= 1.0.0 < 2.0.0"）
--   * 模组 API 版本控制（兼容性检查）
--   * 模组配置系统（默认配置 + 用户覆盖）
--   * 模组资源管理（图片、音效、数据文件）
--   * 模组间通信机制（事件总线）
--   * 脚本热重载（不需重启游戏）
--   * 沙箱隔离（限制模组可访问的 API）
--   * 详细的错误报告与日志
--   * 模组 API 版本兼容性检查
--   * 模组配置界面自动生成支持
local ModLoader = {}

ModLoader.mods = {}              -- 模组描述符数组（保留加载顺序）
ModLoader.modIndex = {}          -- file -> 描述符
ModLoader.enabledFile = "mods_enabled.txt"
ModLoader.configFile = "mods_config.txt"
ModLoader.apiVersion = "1.0.0"   -- 当前模组 API 版本
ModLoader.loadGen = 0            -- 加载代次（每次 loadAll +1；战役列表等外部缓存据此失效）

-- 默认规则（游戏本体行为；模组可通过 rules 表覆盖）
ModLoader.rules = {
  startFunds = nil,          -- 初始资金（nil = 按对战规模默认：300/800/1500）
  incomePerTurn = 0,         -- 每回合收入
  maxUnits = nil,            -- 每名玩家单位上限（nil = 不限）
  buildingCover = 10,        -- 建筑掩体减伤
  guardRiverBonus = 10,      -- 近卫军站在河边的近战加成
  lineOfSight = true,        -- 远程直射判定（路径上有单位则无法攻击）
  riverBlocksRanged = true,  -- 站在河流中不能远程攻击
  riverCost = 2,             -- 过河移动力消耗
  turnLimit = nil,           -- 回合上限（nil = 不限；超过后按双方剩余总 HP 判定胜负）
}

local baseUnits = {}             -- 被模组覆盖的基础单位备份
local unitSource = {}            -- 单位key -> 提供该单位的模组文件
local modConfigs = {}            -- 模组配置缓存
local eventBus = {}              -- 事件总线
local sandboxEnv = nil           -- 沙箱环境

-- 版本号解析与比较
local function parseVersion(ver)
  if not ver then return {0,0,0} end
  local major, minor, patch = ver:match("(%d+)%.(%d+)%.(%d+)")
  return {tonumber(major) or 0, tonumber(minor) or 0, tonumber(patch) or 0}
end

local function compareVersion(v1, op, v2)
  local a = parseVersion(v1)
  local b = parseVersion(v2)
  if op == "==" then return a[1]==b[1] and a[2]==b[2] and a[3]==b[3] end
  if op == "!=" then return not (a[1]==b[1] and a[2]==b[2] and a[3]==b[3]) end
  if op == ">" then return a[1]>b[1] or (a[1]==b[1] and a[2]>b[2]) or (a[1]==b[1] and a[2]==b[2] and a[3]>b[3]) end
  if op == ">=" then return a[1]>b[1] or (a[1]==b[1] and a[2]>b[2]) or (a[1]==b[1] and a[2]==b[2] and a[3]>=b[3]) end
  if op == "<" then return a[1]<b[1] or (a[1]==b[1] and a[2]<b[2]) or (a[1]==b[1] and a[2]==b[2] and a[3]<b[3]) end
  if op == "<=" then return a[1]<b[1] or (a[1]==b[1] and a[2]<b[2]) or (a[1]==b[1] and a[2]==b[2] and a[3]<=b[3]) end
  return false
end

-- 解析依赖版本范围（支持 "modname >= 1.0.0 < 2.0.0" 格式）
local function parseDependency(dep)
  if type(dep) == "string" then
    dep = dep:gsub("^%s+", ""):gsub("%s+$", "")
    local opPos = dep:find("[><=!]")
    local name = opPos and dep:sub(1, opPos - 1) or nil
    local constraints = {}
    for op, ver in dep:gmatch("([><=!]+)%s*([%d%.]+)") do
      constraints[#constraints + 1] = {op = op, version = ver}
    end
    if name and #constraints > 0 then
      return {
        name = name:gsub("%s+$", ""),
        op = constraints[1].op,
        version = constraints[1].version,
        constraints = constraints,
      }
    end
    return {name = dep, op = nil, version = nil}
  end
  if type(dep) == "table" and type(dep.name) == "string" then
    return {
      name = dep.name,
      op = dep.op,
      version = dep.version,
      constraints = dep.constraints,
    }
  end
  return {name = tostring(dep or ""), op = nil, version = nil}
end

local function findMod(name)
  if type(name) ~= "string" then return nil end
  local m = ModLoader.modIndex[name]
  if m then return m end
  m = ModLoader.modIndex[name .. ".lua"]
  if m then return m end
  for _, candidate in ipairs(ModLoader.mods) do
    if candidate.name == name or candidate.file:gsub("%.lua$", "") == name then
      return candidate
    end
  end
  return nil
end

-- 检查依赖是否满足
local function checkDependency(depInfo)
  local depMod = findMod(depInfo.name)
  if not depMod then return false, "缺少依赖模组: " .. depInfo.name end
  if not depMod.enabled then return false, "依赖模组未启用: " .. depInfo.name end
  if not depMod.loaded then return false, "依赖模组未加载: " .. depInfo.name end
  if depMod.error then return false, "依赖模组有错误: " .. depInfo.name end
  local constraints = depInfo.constraints or {{op = depInfo.op, version = depInfo.version}}
  for _, constraint in ipairs(constraints) do
    if constraint.op and constraint.version and not compareVersion(depMod.version, constraint.op, constraint.version) then
      return false, "依赖版本不满足: " .. depInfo.name .. " " .. constraint.op .. " " .. constraint.version .. " (当前: " .. depMod.version .. ")"
    end
  end
  return true
end

-- 沙箱环境：限制模组可访问的 API
local function createSandbox(mod)
  local env = {
    -- 安全的全局函数
    print = print,
    error = error,
    assert = assert,
    type = type,
    pairs = pairs,
    ipairs = ipairs,
    next = next,
    tonumber = tonumber,
    tostring = tostring,
    math = {
      abs = math.abs, ceil = math.ceil, floor = math.floor,
      max = math.max, min = math.min, random = math.random,
      sqrt = math.sqrt, sin = math.sin, cos = math.cos,
      rad = math.rad, deg = math.deg, pi = math.pi,
      huge = math.huge, randomseed = math.randomseed
    },
    string = {
      format = string.format, gmatch = string.gmatch,
      gsub = string.gsub, find = string.find, sub = string.sub,
      len = string.len, lower = string.lower, upper = string.upper,
      match = string.match, rep = string.rep, reverse = string.reverse
    },
    table = {
      insert = table.insert, remove = table.remove,
      sort = table.sort, concat = table.concat,
      unpack = table.unpack or unpack
    },
    os = {
      time = os.time, date = os.date, difftime = os.difftime
    },
    -- 模组专用 API
    mod = {
      name = mod.name,
      file = mod.file,
      version = mod.version,
      author = mod.author,
      config = mod.config or {},
      getConfig = function(key, default)
        return mod.config[key] ~= nil and mod.config[key] or default
      end,
      setConfig = function(key, value)
        mod.config[key] = value
        ModLoader:saveModConfig(mod.file)
      end,
      -- 事件系统
      on = function(event, callback)
        eventBus[event] = eventBus[event] or {}
        table.insert(eventBus[event], callback)
      end,
      emit = function(event, ...)
        if eventBus[event] then
          for _, cb in ipairs(eventBus[event]) do
            pcall(cb, ...)
          end
        end
      end,
      -- 资源加载
      loadImage = function(path) return ModLoader:loadModResource(mod.file, path, "image") end,
      loadSound = function(path) return ModLoader:loadModResource(mod.file, path, "sound") end,
      loadData = function(path) return ModLoader:loadModResource(mod.file, path, "data") end,
      -- 日志
      log = function(...) print("[MOD:" .. mod.name .. "] ", ...) end,
      warn = function(...) print("[MOD:" .. mod.name .. " WARN] ", ...) end,
      error = function(...) error("[MOD:" .. mod.name .. "] " .. table.concat({...}, " ")) end,
    }
  }
  -- 禁止访问危险功能
  env._G = env
  env.loadfile = nil
  env.dofile = nil
  env.load = nil
  env.require = nil
  env.module = nil
  env.package = nil
  env.io = nil
  env.os.execute = nil
  env.os.remove = nil
  env.os.rename = nil
  env.os.exit = nil
  env.debug = nil
  -- coroutine 没有暴露给模组；不能直接访问 env.coroutine，
  -- 否则创建沙箱时会因给 nil 建字段而让整个加载器崩溃。
  return env
end

-- 收集 LÖVE 虚拟目录下的 .lua 文件。
-- getDirectoryItems/load 使用的是虚拟路径，不能传 getSaveDirectory 或
-- getSourceBaseDirectory 返回的 Windows 绝对路径。
local function collectLuaDir(dir)
  if not dir or dir == "" then return nil end
  if not love or not love.filesystem or not love.filesystem.getDirectoryItems then return nil end
  local ok, items = pcall(love.filesystem.getDirectoryItems, dir)
  if not ok then return nil end
  local out = {}
  for _, f in ipairs(items) do
    if f:match("%.lua$") then out[#out + 1] = f end
  end
  if #out == 0 then return nil end
  table.sort(out)
  return out
end

-- 读取启停配置（file -> true/false），缺失的模组默认启用
local function loadEnabledMap()
  local map = {}
  local ok, data = pcall(love.filesystem.read, ModLoader.enabledFile)
  if ok and data then
    for line in data:gmatch("[^\n]+") do
      local f, v = line:match("^(.-)=(%d+)$")
      if f then map[f] = (v == "1") end
    end
  end
  return map
end

local function parseConfigValue(value)
  if value == "true" then return true end
  if value == "false" then return false end
  if tonumber(value) then return tonumber(value) end
  if value:match("^%[") and loadstring then
    local chunk = loadstring("return " .. value)
    if chunk then
      local ok, result = pcall(chunk)
      if ok then return result end
    end
  end
  return value
end

function ModLoader:saveEnabled()
  local lines = {}
  for _, m in ipairs(self.mods) do
    lines[#lines + 1] = m.file .. "=" .. (m.enabled and "1" or "0")
  end
  return pcall(love.filesystem.write, self.enabledFile, table.concat(lines, "\n"))
end

-- 加载模组配置
function ModLoader:loadModConfigs()
  local ok, data = pcall(love.filesystem.read, self.configFile)
  if ok and data then
    for line in data:gmatch("[^\n]+") do
      local file, key, value = line:match("^(.-)=(.+)=(.+)$")
      if file and key and value then
        modConfigs[file] = modConfigs[file] or {}
        modConfigs[file][key] = parseConfigValue(value)
      end
    end
  end
  -- 合并到模组
  for _, m in ipairs(self.mods) do
    if modConfigs[m.file] then
      m.config = modConfigs[m.file]
    end
  end
end

function ModLoader:saveModConfig(file)
  if not modConfigs[file] then return end
  local lines = {}
  for file, config in pairs(modConfigs) do
    for key, value in pairs(config) do
      local str = tostring(value)
      if type(value) == "table" then
        str = "[" .. table.concat(value, ",") .. "]" -- 简化处理
      elseif type(value) == "boolean" then
        str = value and "true" or "false"
      end
      lines[#lines + 1] = file .. "=" .. key .. "=" .. str
    end
  end
  return pcall(love.filesystem.write, self.configFile, table.concat(lines, "\n"))
end

function ModLoader:saveModConfigAll()
  local lines = {}
  for _, m in ipairs(self.mods) do
    if m.config then
      for key, value in pairs(m.config) do
        local str = tostring(value)
        if type(value) == "table" then str = "[" .. table.concat(value, ",") .. "]"
        elseif type(value) == "boolean" then str = value and "true" or "false" end
        lines[#lines + 1] = m.file .. "=" .. key .. "=" .. str
      end
    end
  end
  return pcall(love.filesystem.write, self.configFile, table.concat(lines, "\n"))
end

-- 扫描目录，构建模组描述符（只扫描实际有模组的目录，空目录不抢占源码模组）
function ModLoader:scan()
  local enabledMap = loadEnabledMap()
  self.mods = {}
  self.modIndex = {}
  self.activeModsDir = nil
  self.activeDlcDir = nil
  local seen = {}
  local function addDir(dir, tag)
    local items = collectLuaDir(dir)
    if not items then return end
    for _, f in ipairs(items) do
      if not seen[f] then
        seen[f] = true
        local m = {
          file = f,
          path = dir .. "/" .. f,
          dir = dir,
          tag = tag,
          name = f:gsub("%.lua$", ""),
          version = "1.0.0",
          author = "",
          description = "",
          apiVersion = "1.0.0",           -- 模组声明兼容的 API 版本
          units = nil,
          hooks = nil,
          maps = nil,
          ai = nil,
          rules = nil,
          campaign = nil,                 -- 战役数据（P3：战役模组；深度校验见 src/campaign.lua）
          requires = {},                  -- 依赖列表：{ "modname" } 或 { "modname >= 1.0.0" }
          configSchema = nil,             -- 配置模式定义（用于生成配置 UI）
          defaultConfig = {},             -- 默认配置
          config = {},                    -- 用户配置（加载后填充）
          resources = {},                 -- 资源文件列表
          error = nil,
          warnings = {},
          unitKeys = {},
          loaded = false,
          enabled = true,
          sandboxEnv = nil,               -- 沙箱环境缓存
        }
        if enabledMap[f] ~= nil then m.enabled = enabledMap[f] end
        table.insert(self.mods, m)
        self.modIndex[f] = m
      end
    end
  end
  -- LÖVE 会把存档目录挂载在虚拟根目录，写目录中的文件会覆盖源码目录
  -- 中的同名文件，因此这里只使用虚拟路径即可同时支持源码和已安装模组。
  self.activeModsDir = "mods"
  self.activeDlcDir = "dlc"
  self.activeCampaignsDir = "campaigns"     -- P3：战役模组目录（与 mods/dlc 同级）
  local saveDir = love.filesystem.getSaveDirectory and love.filesystem.getSaveDirectory() or ""
  self.activeModsPath = saveDir ~= "" and (saveDir .. "\\mods") or self.activeModsDir
  self.activeDlcPath = saveDir ~= "" and (saveDir .. "\\dlc") or self.activeDlcDir
  self.activeCampaignsPath = saveDir ~= "" and (saveDir .. "\\campaigns") or self.activeCampaignsDir
  addDir(self.activeModsDir, "MOD")
  addDir(self.activeDlcDir, "DLC")
  addDir(self.activeCampaignsDir, "CAMPAIGN")
  self:loadModConfigs()  -- 加载配置
end

-- 执行单个模组文件（捕获错误并提取元信息）
local function loadModFile(m)
  m.error = nil
  m.loaded = false
  m.unitKeys = {}
  local loadOk, chunk, err = pcall(love.filesystem.load, m.path)
  if not loadOk or not chunk then
    m.error = tostring(loadOk and (err or "未知错误") or chunk)
    m.loaded = false
    return
  end
  -- 创建沙箱环境
  local sandboxOk, sandbox = pcall(createSandbox, m)
  if not sandboxOk then
    m.error = "创建沙箱失败: " .. tostring(sandbox)
    return
  end
  m.sandboxEnv = sandbox
  local envOk, envErr = pcall(setfenv, chunk, m.sandboxEnv)
  if not envOk then
    m.error = "设置模组环境失败: " .. tostring(envErr)
    return
  end
  local ok, result = pcall(chunk)
  if not ok then
    m.error = tostring(result or "执行出错")
    m.loaded = false
    return
  end
  m.loaded = true
  m.error = nil
  m.warnings = {}
  m.requires = {}
  m.maps = nil
  m.ai = nil
  m.rules = nil
  m.campaign = nil
  if type(result) == "table" then
    if type(result.name) == "string" and result.name ~= "" then m.name = result.name end
    if result.version ~= nil then m.version = tostring(result.version) end
    if type(result.author) == "string" then m.author = result.author end
    if type(result.description) == "string" then m.description = result.description end
    if type(result.apiVersion) == "string" then m.apiVersion = result.apiVersion end
    if type(result.units) == "table" then m.units = result.units else m.units = nil end
    if type(result.hooks) == "table" then m.hooks = result.hooks else m.hooks = nil end
    if type(result.maps) == "table" then m.maps = result.maps else m.maps = nil end
    if type(result.rules) == "table" then m.rules = result.rules else m.rules = nil end
    if type(result.ai) == "function" or type(result.ai) == "table" then m.ai = result.ai else m.ai = nil end
    -- campaign 字段（P3 战役模组）：仅校验 id + scenarios 的存在性，
    -- 深度校验与规范化在 src/campaign.lua（缺字段回退 / 冲突忽略 / 坏数据不装载）
    if type(result.campaign) == "table" then
      if type(result.campaign.id) == "string" and result.campaign.id ~= ""
        and type(result.campaign.scenarios) == "table" then
        m.campaign = result.campaign
      else
        m.warnings = m.warnings or {}
        table.insert(m.warnings, "campaign 字段无效（需 string id + scenarios 表），已忽略")
        m.campaign = nil
      end
    else
      m.campaign = nil
    end
    if type(result.requires) == "table" then
      m.requires = {}
      for _, r in ipairs(result.requires) do
        m.requires[#m.requires + 1] = parseDependency(r)
      end
    end
    if type(result.configSchema) == "table" then m.configSchema = result.configSchema end
    if type(result.defaultConfig) == "table" then
      m.defaultConfig = result.defaultConfig
      -- 合并默认配置与用户配置
      m.config = m.config or {}
      for k, v in pairs(result.defaultConfig) do
        if m.config[k] == nil then m.config[k] = v end
      end
    end
    if type(result.config) == "table" then
      for k, v in pairs(result.config) do m.config[k] = v end
    end
    if type(result.resources) == "table" then m.resources = result.resources end
  else
    m.units = nil
    m.hooks = nil
    m.maps = nil
    m.ai = nil
    m.rules = nil
    m.campaign = nil
    m.requires = {}
  end
  -- 验证 API 版本兼容性
  if m.apiVersion and m.apiVersion ~= ModLoader.apiVersion then
    m.warnings = m.warnings or {}
    table.insert(m.warnings, "模组 API 版本 (" .. m.apiVersion .. ") 与当前版本 (" .. ModLoader.apiVersion .. ") 不匹配，可能存在兼容性问题")
  end
  -- 保存配置
  modConfigs[m.file] = m.config
end

-- 拓扑排序：依赖的模组先应用
local function resolveOrder(mods)
  local order, visited, temp = {}, {}, {}
  local function visit(m)
    if visited[m.file] then return true end
    if temp[m.file] then
      m.error = "依赖循环: " .. m.file
      return false
    end
    temp[m.file] = true
    local ok = true
    for _, dep in ipairs(m.requires or {}) do
      local dm = findMod(dep.name)
      if not dm then
        m.error = m.error or ("缺少依赖模组: " .. dep.name)
        ok = false
      elseif not dm.enabled then
        m.error = m.error or ("依赖模组未启用: " .. dep.name)
        ok = false
      elseif not dm.loaded then
        m.error = m.error or ("依赖模组未加载: " .. dep.name)
        ok = false
      elseif dm.error then
        m.error = m.error or ("依赖模组有错误: " .. dep.name)
        ok = false
      elseif not visit(dm) then
        ok = false
      end
    end
    temp[m.file] = nil
    if not ok then
      m.error = m.error or "依赖循环"
      return false
    end
    visited[m.file] = true
    order[#order + 1] = m
    return true
  end
  for _, m in ipairs(mods) do
    if m.enabled and m.loaded and not m.error then visit(m) end
  end
  return order
end

-- 把模组单位合并进 UnitDefs（记录来源以便卸载/冲突检测）
local function mergeUnits(m)
  local UnitDefs = require("src.unitdefs")
  m.unitKeys = m.unitKeys or {}
  if not m.units then return end
  for key, def in pairs(m.units) do
    if UnitDefs[key] and UnitDefs[key] ~= def then
      if not baseUnits[key] then baseUnits[key] = UnitDefs[key] end
      m.warnings = m.warnings or {}
      table.insert(m.warnings, "单位 " .. key .. " 覆盖了基础单位/其他模组单位")
    end
    UnitDefs[key] = def
    m.unitKeys[#m.unitKeys + 1] = key
    unitSource[key] = m.file
  end
end

function ModLoader:unloadAll()
  local UnitDefs = require("src.unitdefs")
  for _, m in ipairs(self.mods) do
    if m.loaded and m.hooks and m.hooks.onUnload then
      pcall(function()
        if m.sandboxEnv then setfenv(m.hooks.onUnload, m.sandboxEnv) end
        m.hooks.onUnload()
      end)
    end
  end
  for key, file in pairs(unitSource) do
    if baseUnits[key] then
      UnitDefs[key] = baseUnits[key]
    else
      UnitDefs[key] = nil
    end
  end
  baseUnits = {}
  unitSource = {}
  -- 清理事件总线
  eventBus = {}
  self:resetRules()
end

-- 恢复默认规则
function ModLoader:resetRules()
  self.rules = {
    startFunds = nil,
    incomePerTurn = 0,
    maxUnits = nil,
    buildingCover = 10,
    guardRiverBonus = 10,
    lineOfSight = true,
    riverBlocksRanged = true,
    riverCost = 2,
    turnLimit = nil,
  }
end

ModLoader:resetRules()

-- 依赖检查：缺失或未启用的依赖 -> 标记错误并跳过该模组
local function validateDeps(m)
  for _, dep in ipairs(m.requires or {}) do
    local ok, msg = checkDependency(dep)
    if not ok then
      m.error = msg
      return false
    end
  end
  return true
end

-- 合并启用模组的规则（后加载的模组可覆盖先加载的规则）
function ModLoader:applyRules(order)
  self:resetRules()
  for _, m in ipairs(order) do
    for k, v in pairs(m.rules or {}) do
      self.rules[k] = v
    end
  end
end

function ModLoader:applyMods()
  local order = {}
  for _, m in ipairs(self.mods) do
    if m.enabled and m.loaded and validateDeps(m) then
      order[#order + 1] = m
    end
  end
  order = resolveOrder(order)
  for _, m in ipairs(order) do
    if m.units then mergeUnits(m) end
  end
  for _, m in ipairs(order) do
    if m.hooks and m.hooks.onLoad then
      -- 在沙箱中运行 hook
      local ok, err = pcall(function()
        if m.sandboxEnv then
          setfenv(m.hooks.onLoad, m.sandboxEnv)
        end
        m.hooks.onLoad()
      end)
      if not ok then
        m.error = "onLoad 钩子执行失败: " .. tostring(err)
        m.hooks.onLoad = nil
      end
    end
  end
  self:applyRules(order)
end

function ModLoader:loadAll()
  self.loadGen = (self.loadGen or 0) + 1   -- 加载代次：供战役列表等外部缓存判断失效
  self:scan()
  for _, m in ipairs(self.mods) do loadModFile(m) end
  self:applyMods()
  self:saveModConfigAll()
  _G.LoadedMods = self.mods
  return self.mods
end

-- 战役列表（P3）：启用且加载成功的模组提供的 campaign 字段
-- 返回 { { mod = 描述符, campaign = 战役原始数据 }, ... }；id 冲突与坏数据由 src/campaign.lua 处理
function ModLoader:getCampaignList()
  local out = {}
  for _, m in ipairs(self.mods) do
    if m.enabled and m.loaded and not m.error and m.campaign then
      out[#out + 1] = { mod = m, campaign = m.campaign }
    end
  end
  return out
end

-- 规范化模组地图数据（二维数字数组 或 字符串行数组），非法返回 nil
local function normalizeMapData(data)
  if type(data) ~= "table" then return nil end
  local out = {}
  for _, row in ipairs(data) do
    if type(row) == "string" then
      local r = {}
      for i = 1, #row do
        local b = row:byte(i) - 48
        if b < 0 or b > 2 then return nil end
        r[i] = b
      end
      out[#out + 1] = r
    elseif type(row) == "table" then
      local r = {}
      for i, v in ipairs(row) do
        if type(v) ~= "number" or v ~= math.floor(v) or v < 0 or v > 2 then return nil end
        r[i] = v
      end
      out[#out + 1] = r
    else
      return nil
    end
  end
  if #out == 0 then return nil end
  local cols = #out[1]
  if cols < 4 then return nil end
  for _, r in ipairs(out) do
    if #r ~= cols then return nil end
  end
  return out
end

-- 地图列表（含内置经典图）：{ key, name, author, cols, rows, mod }
function ModLoader:getMapList()
  local list = {
    { key = "classic", name = "Classic", author = "NapoleonWar", cols = 20, rows = 14, mod = nil },
  }
  for _, m in ipairs(self.mods) do
    if m.enabled and m.loaded and not m.error and m.maps then
      for key, mp in pairs(m.maps) do
        if type(mp) == "table" and (mp.data or mp.generate) then
          list[#list + 1] = {
            key = m.file .. ":" .. key,
            name = (type(mp.name) == "string" and mp.name ~= "") and mp.name or key,
            nameCN = type(mp.nameCN) == "string" and mp.nameCN or nil,
            nameEN = type(mp.nameEN) == "string" and mp.nameEN or nil,
            author = (type(mp.author) == "string" and mp.author ~= "") and mp.author or m.name,
            cols = tonumber(mp.cols) or 20,
            rows = tonumber(mp.rows) or 14,
            deploy = mp.deploy,           -- 自定义部署区（可选）
            mod = m.file,
          }
        end
      end
    end
  end
  table.sort(list, function(a, b)
    if (a.mod == nil) ~= (b.mod == nil) then return a.mod == nil end
    return a.key < b.key
  end)
  return list
end

-- 生成指定地图网格；"classic" 或无此地图返回 nil
function ModLoader:getMapData(mapChoice)
  if not mapChoice or mapChoice == "classic" then return nil end
  local file, key = mapChoice:match("^(.-):(.+)$")
  local m = file and self.modIndex[file]
  if not m or not m.enabled or not m.loaded or m.error then return nil end
  local mp = m and m.maps and m.maps[key]
  if not mp or not (mp.data or mp.generate) then return nil end
  local ok, grid = pcall(function()
    local raw
    if mp.data then
      raw = mp.data
    else
      raw = mp.generate(tonumber(mp.cols) or 20, tonumber(mp.rows) or 14)
    end
    return normalizeMapData(raw)
  end)
  if not ok then return nil end
  return grid
end

-- 模组地图自定义部署区：返回 { [1]={x1,x2}, [2]={x1,x2} } 或 nil
-- deploy 支持两种写法：{ x1=, x2= } / { x1, x2 }（双方共用）或 { [1]={x1,x2}, [2]={x1,x2} }
function ModLoader:getMapDeploy(mapChoice)
  if not mapChoice then return nil end
  local file, key = mapChoice:match("^(.-):(.+)$")
  local m = file and self.modIndex[file]
  if not m or not m.enabled or not m.loaded or m.error then return nil end
  local mp = m.maps and m.maps[key]
  local d = type(mp) == "table" and mp.deploy or nil
  if type(d) ~= "table" then return nil end
  local function pair(v)
    if type(v) ~= "table" then return nil end
    local a = tonumber(v[1] or v.x1)
    local b = tonumber(v[2] or v.x2)
    if not a or not b then return nil end
    a, b = math.floor(a), math.floor(b)
    if a > b then a, b = b, a end
    if a < 1 then a = 1 end
    return { a, b }
  end
  local p1, p2
  if type(d[1]) == "table" or type(d[2]) == "table" then
    p1, p2 = pair(d[1]), pair(d[2])
  else
    p1 = pair(d)
    p2 = p1 and { p1[1], p1[2] } or nil
  end
  if not p1 and not p2 then return nil end
  return { p1, p2 }
end

-- 联机模组签名：只统计会影响对局结果的内容（单位 / 规则 / 钩子）。
-- 地图不会进入签名——房主开局会把实际地图网格同步给客户端，因此"只装地图模组"
-- 的玩家仍可加入原版房间；但单位数值/规则/钩子不一致会导致双方计算分叉，必须拦截。
function ModLoader:signature()
  local parts = {}
  for _, m in ipairs(self.mods) do
    if m.enabled and m.loaded and not m.error and (m.units or m.rules or m.hooks) then
      parts[#parts + 1] = m.file .. "@" .. tostring(m.version or "0")
    end
  end
  table.sort(parts)
  local text = table.concat(parts, ";")
  local h = 5381
  for i = 1, #text do
    h = (h * 33 + text:byte(i)) % 4294967296
  end
  return string.format("%08x", h), text
end

-- 运行钩子：遍历启用且加载的模组，捕获错误并返回成功结果列表
function ModLoader:runHook(name, ...)
  local args = {...}
  local results = {}
  for _, m in ipairs(self.mods) do
    if m.enabled and m.loaded and not m.error and m.hooks and m.hooks[name] then
      local ok, res = pcall(function()
        if m.sandboxEnv then setfenv(m.hooks[name], m.sandboxEnv) end
        return m.hooks[name](unpack(args))
      end)
      if not ok then
        m.error = tostring(res or ("钩子 " .. name .. " 出错"))
        m.hooks[name] = nil
      else
        results[#results + 1] = res
      end
    end
  end
  return results
end

-- 自定义 AI：第一个提供 ai 字段的启用模组（函数 或 {update = fn}）
function ModLoader:getCustomAI()
  for _, m in ipairs(self.mods) do
    if m.enabled and m.loaded and not m.error and m.ai then return m.ai end
  end
  return nil
end

-- 热重载：卸载旧单位 -> 重新扫描/执行/合并
function ModLoader:reload()
  self:unloadAll()
  return self:loadAll()
end

function ModLoader:setEnabled(mod, enabled)
  -- 支持传文件名或描述符；通过文件名解析最新描述符（reload 后旧引用可能失效）
  local key = type(mod) == "string" and mod or (mod and mod.file)
  local m = self.modIndex[key] or mod
  if not m then return end
  m.enabled = enabled
  self:saveEnabled()
  self:reload()
end

function ModLoader:enabledCount()
  local count = 0
  for _, m in ipairs(self.mods) do if m.enabled then count = count + 1 end end
  return count
end

function ModLoader:errorCount()
  local count = 0
  for _, m in ipairs(self.mods) do if m.error then count = count + 1 end end
  return count
end

function ModLoader:setAllEnabled(enabled)
  for _, m in ipairs(self.mods) do
    m.enabled = enabled
  end
  self:saveEnabled()
  self:reload()
end

function ModLoader:folderPath(folderType)
  if folderType == "mods" then return self.activeModsPath or self.activeModsDir or "" end
  if folderType == "dlc" then return self.activeDlcPath or self.activeDlcDir or "" end
  if folderType == "campaigns" then return self.activeCampaignsPath or self.activeCampaignsDir or "" end
  if folderType == "save" then return love.filesystem.getSaveDirectory() or "" end
  return ""
end

function ModLoader:openFolder(folderType)
  if folderType == "mods" then
    return love.system.openURL("file://" .. (self.activeModsPath or self.activeModsDir or ""))
  elseif folderType == "dlc" then
    return love.system.openURL("file://" .. (self.activeDlcPath or self.activeDlcDir or ""))
  elseif folderType == "campaigns" then
    return love.system.openURL("file://" .. (self.activeCampaignsPath or self.activeCampaignsDir or ""))
  elseif folderType == "save" then
    return love.system.openURL("file://" .. (love.filesystem.getSaveDirectory() or ""))
  end
end

-- 加载模组资源（图片、音效、数据文件）
function ModLoader:loadModResource(modFile, path, resType)
  local m = self.modIndex[modFile]
  if not m then return nil end
  local fullPath = m.dir .. "/" .. path
  local info = love.filesystem.getInfo(fullPath)
  if not info then return nil end
  if resType == "image" then
    return love.graphics.newImage(fullPath)
  elseif resType == "sound" then
    return love.audio.newSource(fullPath, "static")
  elseif resType == "data" then
    local chunk = love.filesystem.load(fullPath)
    if chunk then
      local ok, result = pcall(chunk)
      if ok then return result end
    end
    return love.filesystem.read(fullPath)
  end
  return nil
end

-- 事件系统：模组间通信
function ModLoader:emitEvent(event, ...)
  local args = {...}
  if eventBus[event] then
    for _, cb in ipairs(eventBus[event]) do
      pcall(cb, unpack(args))
    end
  end
end

function ModLoader:onEvent(event, callback)
  eventBus[event] = eventBus[event] or {}
  table.insert(eventBus[event], callback)
end

function ModLoader:offEvent(event, callback)
  if eventBus[event] then
    for i = #eventBus[event], 1, -1 do
      if eventBus[event][i] == callback then
        table.remove(eventBus[event], i)
      end
    end
  end
end

-- 获取模组信息（用于 UI 显示）
function ModLoader:getModInfo(file)
  return self.modIndex[file]
end

function ModLoader:getAllMods()
  return self.mods
end

-- 验证模组 API 版本兼容性
function ModLoader:checkApiCompatibility(mod)
  if not mod.apiVersion then return true, "无版本声明" end
  if mod.apiVersion == self.apiVersion then return true, "兼容" end
  local mVer = parseVersion(mod.apiVersion)
  local cVer = parseVersion(self.apiVersion)
  if mVer[1] == cVer[1] then return true, "主版本一致，可能兼容" end
  return false, "API 主版本不匹配 (模组: " .. mod.apiVersion .. ", 当前: " .. self.apiVersion .. ")"
end

-- 模组热重载（不重启游戏，仅重载脚本）
function ModLoader:hotReload(modFile)
  local m = self.modIndex[modFile]
  if not m then return false, "模组不存在" end
  if not m.loaded then return false, "模组未加载" end
  -- 统一走完整卸载/加载流程，避免重新应用其他模组时重复登记单位、
  -- 叠加规则或留下旧事件回调。
  self:reload()
  local current = self.modIndex[modFile]
  if current and current.loaded and not current.error then return true end
  return false, current and current.error or "模组重新加载失败"
end

return ModLoader
